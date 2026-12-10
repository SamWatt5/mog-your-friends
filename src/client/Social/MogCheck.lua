-- Client side of Mog Check (server/Social/MogCheckService):
--   * a local "Mog Check" ProximityPrompt (F / gamepad Y) on every OTHER
--     player's HumanoidRootPart -> MogCheckRequest(userId)
--   * the Accept/Decline invite card with an 8s countdown
--   * the stare-down cutscene: letterbox bars, camera swings to frame both
--     faces and slowly zooms in, both scores count up, then the verdict
--   * the "MOGGED 🗿" stamp billboard over the loser (everyone nearby sees it)
--
-- The camera is ALWAYS restored: by the cutscene's own timer, by a safety
-- timeout, and on respawn -- even if the other player leaves mid-cutscene.
-- Runs on require; needs the MogUI ScreenGui to exist for hiding the HUD
-- (optional -- it's skipped if missing).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Format)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)
local TaskAnimator = require(script.Parent.Parent.Animations.TaskAnimator)

local MogCheck = {}

local PROMPT_NAME = "MogCheckPrompt"
local PROMPT_DISTANCE = 12
local REQUEST_COOLDOWN = 2
local BIND_NAME = "MogCheckCamera"
local LETTERBOX = 0.13 -- fraction of screen height per bar
local FOV_WIDE = 70
local FOV_CLOSE = 40
local SWING_SECONDS = 0.6

local requestRemote = Net.get("MogCheckRequest")
local inviteRemote = Net.get("MogCheckInvite")
local respondRemote = Net.get("MogCheckRespond")
local startRemote = Net.get("MogCheckStart")
local stampRemote = Net.get("MogCheckStamp")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")
local camera = workspace.CurrentCamera

local inCutscene = false
local lastRequest = 0

---------------------------------------------------------------- helpers

local function headOf(player: Player?): BasePart?
	local character = player and player.Character
	local head = character and character:FindFirstChild("Head")
	return if head and head:IsA("BasePart") then head else nil
end

local function rootOf(player: Player?): BasePart?
	local character = player and player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function tween(instance: Instance, seconds: number, props, style: Enum.EasingStyle?, direction: Enum.EasingDirection?): Tween
	local t = TweenService:Create(instance, TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out), props)
	t:Play()
	return t
end

local function smooth(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

---------------------------------------------------------------- screen gui

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "MogCheckUI"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.DisplayOrder = 20
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = playerGui
UITheme.apply(screenGui)

---------------------------------------------------------------- prompts

local function attachPrompt(player: Player, character: Model)
	if player == localPlayer then
		return
	end
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if not root or root:FindFirstChild(PROMPT_NAME) then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = PROMPT_NAME
	prompt.ActionText = "🗿 Mog Check"
	prompt.ObjectText = player.DisplayName
	prompt.KeyboardKeyCode = Enum.KeyCode.F -- E is the battle/trade "Interact" prompt
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonY
	prompt.HoldDuration = 0.25
	prompt.MaxActivationDistance = PROMPT_DISTANCE
	prompt.RequiresLineOfSight = false
	prompt.UIOffset = Vector2.new(0, 60) -- don't sit exactly on top of the Interact prompt
	prompt.Triggered:Connect(function()
		if inCutscene or os.clock() - lastRequest < REQUEST_COOLDOWN then
			return
		end
		lastRequest = os.clock()
		Sound.play("click")
		requestRemote:FireServer(player.UserId)
	end)
	prompt.Parent = root
end

local function onPlayer(player: Player)
	if player == localPlayer then
		return
	end
	player.CharacterAdded:Connect(function(character)
		attachPrompt(player, character)
	end)
	if player.Character then
		task.spawn(attachPrompt, player, player.Character)
	end
end

for _, player in Players:GetPlayers() do
	onPlayer(player)
end
Players.PlayerAdded:Connect(onPlayer)

-- The server gives every character a "MogInteract" prompt (battle/trade),
-- including ours. Our own one is always the nearest prompt and shares E with
-- the station prompts, and ProximityPrompts show one per key, so it hid
-- every station. Disable it locally (Enabled is per-client for display).
local function hideOwnInteract(character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if not root then
		return
	end
	local function check(child: Instance)
		if child:IsA("ProximityPrompt") and child.Name == "MogInteract" then
			child.Enabled = false
		end
	end
	for _, child in root:GetChildren() do
		check(child)
	end
	root.ChildAdded:Connect(check)
end
localPlayer.CharacterAdded:Connect(hideOwnInteract)
if localPlayer.Character then
	task.spawn(hideOwnInteract, localPlayer.Character)
end

---------------------------------------------------------------- invite card

local inviteCard: Frame? = nil
local inviteToken = 0

local function closeInvite()
	inviteToken += 1
	if inviteCard then
		inviteCard:Destroy()
		inviteCard = nil
	end
end

local function showInvite(fromUserId: number, seconds: number)
	closeInvite()
	local token = inviteToken
	local from = Players:GetPlayerByUserId(fromUserId)
	local fromName = from and from.DisplayName or "Someone"

	local card = Kit.new("Frame", {
		Name = "MogCheckInvite",
		Size = UDim2.fromOffset(380, 150),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 150),
		ZIndex = 50,
		Parent = screenGui,
	}, UITheme.Tags.Panel)
	inviteCard = card

	Kit.label({
		Size = UDim2.new(1, -20, 0, 34),
		Position = UDim2.fromOffset(10, 10),
		Text = "🗿 MOG CHECK 🗿",
		TextSize = 28,
		TextColor3 = UITheme.Colors.Gold,
		ZIndex = 51,
		Parent = card,
	})
	Kit.label({
		Size = UDim2.new(1, -20, 0, 26),
		Position = UDim2.fromOffset(10, 44),
		Text = ("%s wants to compare Mog Scores!"):format(fromName),
		TextSize = 18,
		TextWrapped = true,
		ZIndex = 51,
		Parent = card,
	})

	local function answer(accepted: boolean)
		if token ~= inviteToken then
			return
		end
		respondRemote:FireServer(fromUserId, accepted)
		Sound.play(if accepted then "pop" else "goodbye") -- on top of Kit.button's press reaction
		closeInvite()
	end

	Kit.button({
		Size = UDim2.fromOffset(160, 42),
		Position = UDim2.new(0, 20, 1, -62),
		Text = "😤 Accept",
		TextSize = 20,
		ZIndex = 51,
		Parent = card,
	}, UITheme.Tags.PrimaryButton, function()
		answer(true)
	end)
	Kit.button({
		Size = UDim2.fromOffset(160, 42),
		Position = UDim2.new(1, -180, 1, -62),
		Text = "🙈 Decline",
		TextSize = 20,
		ZIndex = 51,
		Parent = card,
	}, UITheme.Tags.DangerButton, function()
		answer(false)
	end)

	-- Draining countdown bar along the bottom edge.
	local track = Kit.new("Frame", {
		Size = UDim2.new(1, -40, 0, 6),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -10),
		BackgroundColor3 = UITheme.Colors.BackgroundLight,
		BorderSizePixel = 0,
		ZIndex = 51,
		Parent = card,
	})
	Kit.corner(track, 3)
	local fill = Kit.new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = UITheme.Colors.Gold,
		BorderSizePixel = 0,
		ZIndex = 52,
		Parent = track,
	})
	Kit.corner(fill, 3)
	tween(fill, seconds, { Size = UDim2.fromScale(0, 1) }, Enum.EasingStyle.Linear)

	Kit.pop(card, 0.5)
	Sound.play("notify")
	task.delay(seconds, function()
		if token == inviteToken then
			closeInvite() -- server treats silence as a decline
		end
	end)
end

inviteRemote.OnClientEvent:Connect(function(fromUserId: number, seconds: number)
	if type(fromUserId) == "number" and not inCutscene then
		showInvite(fromUserId, if type(seconds) == "number" then seconds else 8)
	end
end)

---------------------------------------------------------------- cutscene

type Saved = {
	cameraType: Enum.CameraType,
	subject: Instance?,
	fov: number,
	root: BasePart?,
	rootWasAnchored: boolean,
	mogUi: ScreenGui?,
	mogUiEnabled: boolean,
}

local cutsceneToken = 0
local saved: Saved? = nil
local cutsceneGui: Frame? = nil

local function restore()
	local s = saved
	saved = nil
	inCutscene = false
	pcall(RunService.UnbindFromRenderStep, RunService, BIND_NAME)
	if cutsceneGui then
		local gui = cutsceneGui
		cutsceneGui = nil
		local top, bottom = gui:FindFirstChild("TopBar"), gui:FindFirstChild("BottomBar")
		if top and bottom then
			tween(top, 0.3, { Position = UDim2.fromScale(0, -LETTERBOX) })
			tween(bottom, 0.3, { Position = UDim2.fromScale(0, 1) })
			for _, child in gui:GetChildren() do
				if child ~= top and child ~= bottom then
					child:Destroy()
				end
			end
			task.delay(0.35, function()
				gui:Destroy()
			end)
		else
			gui:Destroy()
		end
	end
	if not s then
		return
	end
	local humanoid = localPlayer.Character and localPlayer.Character:FindFirstChildOfClass("Humanoid")
	camera.CameraType = if s.cameraType == Enum.CameraType.Scriptable then Enum.CameraType.Custom else s.cameraType
	camera.CameraSubject = humanoid or (if s.subject and s.subject.Parent then s.subject else nil)
	camera.FieldOfView = if s.fov > 1 and s.fov < 120 then s.fov else FOV_WIDE
	if s.root and s.root.Parent and not s.rootWasAnchored then
		s.root.Anchored = false
	end
	if s.mogUi then
		s.mogUi.Enabled = s.mogUiEnabled
	end
end

-- Respawning mid-cutscene: drop it instantly.
localPlayer.CharacterAdded:Connect(function()
	if saved then
		cutsceneToken += 1
		restore()
	end
end)

local function scoreCard(parent: Instance, player: Player?, fallbackName: string, isLeft: boolean): (Frame, TextLabel)
	local card = Kit.new("Frame", {
		Size = UDim2.fromOffset(260, 110),
		AnchorPoint = Vector2.new(if isLeft then 0 else 1, 1),
		Position = UDim2.new(if isLeft then 0 else 1, if isLeft then 40 else -40, 1 - LETTERBOX, -16),
		ZIndex = 61,
		Visible = false,
		Parent = parent,
	}, UITheme.Tags.Panel)
	local tierColor = player and player:GetAttribute("TierColor")
	Kit.stroke(card, if typeof(tierColor) == "Color3" then tierColor else UITheme.Colors.Violet, 3)
	Kit.label({
		Size = UDim2.new(1, -20, 0, 30),
		Position = UDim2.fromOffset(10, 8),
		Text = player and player.DisplayName or fallbackName,
		TextSize = 24,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 62,
		Parent = card,
	})
	local tierName = player and player:GetAttribute("TierName")
	Kit.label({
		Size = UDim2.new(1, -20, 0, 20),
		Position = UDim2.fromOffset(10, 38),
		Text = if type(tierName) == "string" then string.upper(tierName) else "",
		TextSize = 16,
		TextColor3 = if typeof(tierColor) == "Color3" then tierColor else UITheme.Colors.TextSecondary,
		ZIndex = 62,
		Parent = card,
	})
	local score = Kit.label({
		Size = UDim2.new(1, -20, 0, 40),
		Position = UDim2.fromOffset(10, 60),
		Text = "💎 ???",
		TextSize = 34,
		TextColor3 = UITheme.Colors.Gold,
		ZIndex = 62,
		Parent = card,
	})
	Kit.textStroke(score, 3)
	return card, score
end

local function countUp(label: TextLabel, target: number, seconds: number, token: number)
	task.spawn(function()
		local started = os.clock()
		while token == cutsceneToken do
			local alpha = math.clamp((os.clock() - started) / seconds, 0, 1)
			label.Text = "💎 " .. Format.abbreviate(math.floor(target * (1 - (1 - alpha) ^ 3)))
			if alpha >= 1 then
				break
			end
			task.wait()
		end
	end)
end

local function runCutscene(other: Player?, myScore: number, theirScore: number, result: string, duration: number)
	cutsceneToken += 1
	local token = cutsceneToken
	if saved then
		restore() -- a previous cutscene somehow still running
	end
	closeInvite()
	inCutscene = true

	-- Another cutscene (crate/egg hatch) owns the camera and has MogUI hidden:
	-- wait for it to restore first, or we'd save "hidden" as the normal state.
	local mogUi = playerGui:FindFirstChild("MogUI")
	local waited = 0
	while waited < 8 and (camera.CameraType == Enum.CameraType.Scriptable or (mogUi and mogUi:IsA("ScreenGui") and not mogUi.Enabled)) do
		waited += task.wait(0.1)
	end
	if token ~= cutsceneToken then
		return
	end
	local myRoot = rootOf(localPlayer)
	saved = {
		cameraType = camera.CameraType,
		subject = camera.CameraSubject,
		fov = camera.FieldOfView,
		root = myRoot,
		rootWasAnchored = myRoot ~= nil and myRoot.Anchored,
		mogUi = if mogUi and mogUi:IsA("ScreenGui") then mogUi else nil,
		mogUiEnabled = if mogUi and mogUi:IsA("ScreenGui") then mogUi.Enabled else true,
	}
	-- Safety net: whatever happens below, the camera comes back.
	task.delay(duration + 2, function()
		if token == cutsceneToken and saved then
			restore()
		end
	end)

	local ok, err = pcall(function()
		-- Face the opponent and hold still for the stare-down.
		local theirRoot = rootOf(other)
		if myRoot and theirRoot then
			local target = Vector3.new(theirRoot.Position.X, myRoot.Position.Y, theirRoot.Position.Z)
			if (target - myRoot.Position).Magnitude > 0.5 then
				myRoot.CFrame = CFrame.lookAt(myRoot.Position, target)
			end
			myRoot.Anchored = true
		end
		if saved and saved.mogUi then
			saved.mogUi.Enabled = false
		end

		-- Letterbox + title
		local gui = Kit.new("Frame", {
			Name = "Cutscene",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			ZIndex = 60,
			Parent = screenGui,
		})
		cutsceneGui = gui
		local top = Kit.new("Frame", {
			Name = "TopBar",
			Size = UDim2.fromScale(1, LETTERBOX),
			Position = UDim2.fromScale(0, -LETTERBOX),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BorderSizePixel = 0,
			ZIndex = 60,
			Parent = gui,
		})
		local bottom = Kit.new("Frame", {
			Name = "BottomBar",
			Size = UDim2.fromScale(1, LETTERBOX),
			Position = UDim2.fromScale(0, 1),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BorderSizePixel = 0,
			ZIndex = 60,
			Parent = gui,
		})
		tween(top, 0.35, { Position = UDim2.fromScale(0, 0) })
		tween(bottom, 0.35, { Position = UDim2.fromScale(0, 1 - LETTERBOX) })
		local title = Kit.label({
			Size = UDim2.fromScale(1, 0.8),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Text = "🗿 MOG CHECK 🗿",
			TextScaled = true,
			TextColor3 = UITheme.Colors.Gold,
			ZIndex = 61,
			Parent = top,
		})
		Kit.new("UITextSizeConstraint", { MaxTextSize = 48, Parent = title })
		Sound.play("shake")

		local myCard, myLabel = scoreCard(gui, localPlayer, "You", true)
		local theirCard, theirLabel = scoreCard(gui, other, "???", false)

		-- Camera: swing to a side-on two-shot, then a slow dramatic push-in.
		local startCf = camera.CFrame
		local myHead, theirHead = headOf(localPlayer), headOf(other)
		local lastA = if myHead then myHead.Position else startCf.Position + startCf.LookVector * 5
		local lastB = if theirHead then theirHead.Position else lastA + startCf.RightVector * 6
		local sideSign = 1
		do
			local flat = (lastB - lastA) * Vector3.new(1, 0, 1)
			if flat.Magnitude > 0.1 then
				local side = flat.Unit:Cross(Vector3.yAxis)
				local mid = (lastA + lastB) / 2
				-- stay on the side the camera already is, so the swing is short
				sideSign = if (startCf.Position - (mid + side)).Magnitude <= (startCf.Position - (mid - side)).Magnitude then 1 else -1
			end
		end
		camera.CameraType = Enum.CameraType.Scriptable
		local startedAt = os.clock()
		local zoomEnd = duration - 0.5

		RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value + 1, function()
			local t = os.clock() - startedAt
			local headA, headB = headOf(localPlayer), headOf(other)
			if headA then
				lastA = headA.Position
			end
			if headB then
				lastB = headB.Position
			end
			local mid = (lastA + lastB) / 2
			local flat = (lastB - lastA) * Vector3.new(1, 0, 1)
			local side = if flat.Magnitude > 0.1 then flat.Unit:Cross(Vector3.yAxis) * sideSign else Vector3.xAxis
			local separation = (lastB - lastA).Magnitude
			local wide = math.max(separation * 0.9 + 5, 8)
			local zoom = smooth((t - SWING_SECONDS) / math.max(zoomEnd - SWING_SECONDS, 0.1))
			local dist = wide * (1 - 0.3 * zoom)
			local shot = CFrame.lookAt(mid + side * dist + Vector3.new(0, 0.8, 0), mid)
			if t < SWING_SECONDS then
				shot = startCf:Lerp(shot, smooth(t / SWING_SECONDS))
			end
			camera.FieldOfView = FOV_WIDE + (FOV_CLOSE - FOV_WIDE) * zoom
			camera.CFrame = shot
		end)

		-- Score reveals
		task.delay(0.8, function()
			if token ~= cutsceneToken then
				return
			end
			myCard.Visible = true
			Kit.pop(myCard, 0.4)
			Sound.play("pop")
			countUp(myLabel, myScore, 0.6, token)
		end)
		task.delay(1.4, function()
			if token ~= cutsceneToken then
				return
			end
			theirCard.Visible = true
			Kit.pop(theirCard, 0.4)
			Sound.play("pop")
			countUp(theirLabel, theirScore, 0.6, token)
		end)

		-- Verdict
		task.delay(2.3, function()
			if token ~= cutsceneToken then
				return
			end
			Sound.play("legendary")
			local text, color
			if result == "win" then
				text, color = "YOU MOGGED THEM 🗿", UITheme.Colors.Success
				Sound.play("battleWin")
				TaskAnimator.emote("emote_mog")
				Kit.pop(myCard, 1.25)
				theirCard.BackgroundTransparency = 0.5
			elseif result == "lose" then
				text, color = "YOU GOT MOGGED 💀", UITheme.Colors.Danger
				Sound.play("battleLose")
				TaskAnimator.emote("emote_mogged")
				Kit.pop(theirCard, 1.25)
				myCard.BackgroundTransparency = 0.5
			else
				text, color = "DEAD EVEN 🤝", UITheme.Colors.Gold
			end
			local verdict = Kit.label({
				Size = UDim2.fromOffset(900, 110),
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.42),
				Text = text,
				TextSize = 80,
				TextColor3 = color,
				Rotation = -4,
				ZIndex = 63,
				Parent = gui,
			})
			Kit.textStroke(verdict, 6, UITheme.Colors.Outline)
			Kit.pop(verdict, 2.2)
		end)
	end)
	if not ok then
		warn("[MogCheck] cutscene failed: " .. tostring(err))
		restore()
		return
	end

	task.delay(duration, function()
		if token == cutsceneToken then
			restore()
		end
	end)
end

startRemote.OnClientEvent:Connect(function(otherUserId: number, myScore: number, theirScore: number, result: string, duration: number)
	if type(myScore) ~= "number" or type(theirScore) ~= "number" then
		return
	end
	local other = if type(otherUserId) == "number" then Players:GetPlayerByUserId(otherUserId) else nil
	runCutscene(other, myScore, theirScore, result, if type(duration) == "number" then math.clamp(duration, 1, 8) else 3.6)
end)

---------------------------------------------------------------- world stamp

local function worldLabel(head: BasePart, text: string, color: Color3, size: UDim2, offset: Vector3, seconds: number, slam: number)
	local gui = Instance.new("BillboardGui")
	gui.Name = "MogCheckStamp"
	gui.Adornee = head
	gui.Size = size
	gui.StudsOffset = offset
	gui.MaxDistance = 120
	gui.AlwaysOnTop = false
	gui.LightInfluence = 0
	gui.ResetOnSpawn = false

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = UITheme.Fonts.Display
	label.TextScaled = true
	label.Text = text
	label.TextColor3 = color
	label.Rotation = -8
	label.Parent = gui
	local stroke = Instance.new("UIStroke")
	stroke.Color = UITheme.Colors.Outline
	stroke.Thickness = 4
	stroke.Parent = label
	local scale = Instance.new("UIScale")
	scale.Scale = slam
	scale.Parent = label

	gui.Parent = playerGui
	tween(scale, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)
	task.delay(seconds - 0.5, function()
		tween(label, 0.5, { TextTransparency = 1 })
		tween(stroke, 0.5, { Transparency = 1 })
		task.wait(0.55)
		gui:Destroy()
	end)
end

stampRemote.OnClientEvent:Connect(function(loserUserId: number, winnerUserId: number, seconds: number)
	seconds = if type(seconds) == "number" then math.clamp(seconds, 1, 20) else 8
	local loserHead = headOf(Players:GetPlayerByUserId(loserUserId))
	local winnerHead = headOf(Players:GetPlayerByUserId(winnerUserId))
	if loserHead then
		worldLabel(loserHead, "MOGGED 🗿", UITheme.Colors.Danger, UDim2.fromScale(9, 3), Vector3.new(0, 6.6, 0), seconds, 3)
	end
	if winnerHead then
		worldLabel(winnerHead, "👑 MOGGER", UITheme.Colors.Gold, UDim2.fromScale(6, 1.8), Vector3.new(0, 6, 0), seconds, 2)
	end
end)

return MogCheck
