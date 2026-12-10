-- Client side of the MOG OFF boss fight (server: Events/MogOffService).
-- Runs on require (needs UI/Effects initialised first, so require it after
-- client/UI). Builds its own ScreenGui "MogOffUI":
--   * boss HP bar + timer under the HUD, and a "CHAD: <taunt>" ticker
--   * top-contributor leaderboard (right side)
--   * a big MOG! button while near the boss (server rate-limits to 8/s)
-- and world VFX: name/HP billboard + speech bubble over the boss, flying
-- damage numbers, hit flash, idle bob/recoil, screen shake on big hits,
-- confetti on victory.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Format)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local TaskConfig = require(ReplicatedStorage.Shared.Config.TaskConfig)
local MogOffConfig = require(ReplicatedStorage.Shared.Config.MogOffConfig)

local Kit = require(script.Parent.Parent.UI.Kit)
local Effects = require(script.Parent.Parent.UI.Effects)
local Layout = require(script.Parent.Parent.UI.Layout)
local Sound = require(script.Parent.Parent.Sound)

local MogOff = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local stateRemote = Net.get("MogOffState")
local tickRemote = Net.get("MogOffTick")
local tauntRemote = Net.get("MogOffTaunt")
local resultRemote = Net.get("MogOffResult")
local clickRemote = Net.get("MogOffClick")

local COLORS = UITheme.Colors
local BAR_TOP_Y = 124 -- under the HUD (y 10..80) and the event pill (y 86..120)
local SHAKE_RANGE = 260
local MAX_NUMBERS = 28
local CLICK_MIN_GAP = 1 / 10 -- client-side cap; the server enforces 8/s anyway

local state: { [string]: any } = { phase = nil, hp = 0, maxHp = 1, endsAt = 0 }
local boardHidden = false -- short screens (phones): no room for the contributor list
local BAR_HEIGHT = 84
local BAR_HEIGHT_COMPACT = 62 -- no taunt line

---------------------------------------------------------------------------
-- Screen UI
---------------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "MogOffUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = -1 -- below MogUI so open panels and minigames cover the fight UI
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Enabled = false
gui.Parent = playerGui
UITheme.apply(gui)

local bar = Kit.new("Frame", {
	Name = "BossBar",
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, BAR_TOP_Y),
	Size = UDim2.fromOffset(560, 84),
	BackgroundColor3 = COLORS.Background,
	Parent = gui,
}, UITheme.Tags.Panel)
Kit.corner(bar, 14)

local title = Kit.label({
	Name = "Title",
	Position = UDim2.fromOffset(16, 6),
	Size = UDim2.new(1, -130, 0, 26),
	Text = "💀 " .. MogOffConfig.BOSS_NAME .. " 💀",
	TextSize = 24,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextColor3 = COLORS.Magenta,
	ZIndex = 3,
	Parent = bar,
})
Kit.textStroke(title, 2)

local timerLabel = Kit.label({
	Name = "Timer",
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -16, 0, 6),
	Size = UDim2.fromOffset(120, 26),
	Text = "",
	TextSize = 24,
	TextXAlignment = Enum.TextXAlignment.Right,
	TextColor3 = COLORS.Gold,
	ZIndex = 3,
	Parent = bar,
})
Kit.textStroke(timerLabel, 2)

local track = Kit.new("Frame", {
	Name = "Track",
	Position = UDim2.fromOffset(14, 36),
	Size = UDim2.new(1, -28, 0, 28),
	BackgroundColor3 = COLORS.Outline,
	BorderSizePixel = 0,
	ClipsDescendants = true,
	ZIndex = 3,
	Parent = bar,
})
Kit.corner(track, 10)
Kit.stroke(track, COLORS.Outline, 3)
local trail = Kit.new("Frame", {
	Name = "Trail",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(1, 1, 1),
	BorderSizePixel = 0,
	ZIndex = 4,
	Parent = track,
})
Kit.corner(trail, 10)
local fill = Kit.new("Frame", {
	Name = "Fill",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(1, 1, 1),
	BorderSizePixel = 0,
	ZIndex = 5,
	Parent = track,
})
Kit.corner(fill, 10)
Kit.new("UIGradient", {
	Color = ColorSequence.new(COLORS.Danger, COLORS.Magenta),
	Parent = fill,
})
local hpLabel = Kit.label({
	Name = "HP",
	Size = UDim2.fromScale(1, 1),
	Text = "",
	TextSize = 20,
	ZIndex = 6,
	Parent = track,
})
Kit.textStroke(hpLabel, 2)

local tauntTicker = Kit.label({
	Name = "Taunt",
	Position = UDim2.new(0, 16, 1, -20),
	Size = UDim2.new(1, -32, 0, 16),
	Text = "",
	TextSize = 15,
	TextColor3 = COLORS.TextSecondary,
	TextTruncate = Enum.TextTruncate.AtEnd,
	ZIndex = 3,
	Parent = bar,
})

-- Leaderboard
local board = Kit.new("Frame", {
	Name = "TopMoggers",
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -14, 0, 230),
	Size = UDim2.fromOffset(230, 46 + MogOffConfig.LEADERBOARD_SIZE * 28),
	BackgroundColor3 = COLORS.Background,
	Parent = gui,
}, UITheme.Tags.Panel)
Kit.corner(board, 12)
local boardTitle = Kit.label({
	Position = UDim2.fromOffset(0, 6),
	Size = UDim2.new(1, 0, 0, 26),
	Text = "🏆 TOP MOGGERS",
	TextSize = 20,
	TextColor3 = COLORS.Gold,
	ZIndex = 3,
	Parent = board,
})
Kit.textStroke(boardTitle, 2)
local rows: { TextLabel } = {}
for i = 1, MogOffConfig.LEADERBOARD_SIZE do
	local row = Kit.label({
		Name = "Row" .. i,
		Position = UDim2.fromOffset(12, 36 + (i - 1) * 28),
		Size = UDim2.new(1, -24, 0, 26),
		Text = "",
		TextSize = 17,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 3,
		Parent = board,
	})
	Kit.textStroke(row, 2)
	rows[i] = row
end

-- MOG! button
local mogButton = Kit.new("TextButton", {
	Name = "MogButton",
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -36, 0.66, 0),
	Size = UDim2.fromOffset(150, 150),
	BackgroundColor3 = COLORS.Magenta,
	AutoButtonColor = false,
	Text = "MOG!",
	TextSize = 44,
	Font = UITheme.Fonts.Display,
	TextColor3 = Color3.new(1, 1, 1),
	Visible = false,
	ZIndex = 10,
	Parent = gui,
})
Kit.corner(mogButton, 75)
Kit.stroke(mogButton, COLORS.Outline, 5)
Kit.textStroke(mogButton, 4)
Kit.new("UIGradient", {
	Color = ColorSequence.new(COLORS.Magenta, COLORS.Violet),
	Rotation = 90,
	Parent = mogButton,
})
local mogHint = Kit.label({
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 1, 4),
	Size = UDim2.fromOffset(200, 20),
	Text = "spam it! (or E)",
	TextSize = 16,
	ZIndex = 10,
	Parent = mogButton,
})
Kit.textStroke(mogHint, 2)

---------------------------------------------------------------------------
-- World VFX
---------------------------------------------------------------------------

-- Local-only invisible anchor at the boss's feet for billboards / confetti.
local anchor = Instance.new("Part")
anchor.Name = "MogOffAnchor"
anchor.Size = Vector3.new(1, 1, 1)
anchor.Transparency = 1
anchor.Anchored = true
anchor.CanCollide = false
anchor.CanTouch = false
anchor.CanQuery = false
anchor.CFrame = CFrame.new(MogOffConfig.BOSS_POSITION)
anchor.Parent = workspace.CurrentCamera or workspace

local nameBoard = Instance.new("BillboardGui")
nameBoard.Name = "MogOffBossBoard"
nameBoard.Adornee = anchor
nameBoard.Size = UDim2.fromScale(34, 7)
nameBoard.StudsOffsetWorldSpace = Vector3.new(0, 64, 0)
nameBoard.LightInfluence = 0
nameBoard.MaxDistance = 700
nameBoard.Enabled = false
nameBoard.Parent = anchor
local nameLabel = Kit.label({
	Size = UDim2.fromScale(1, 0.5),
	Text = "💀 " .. MogOffConfig.BOSS_NAME .. " 💀",
	TextScaled = true,
	TextColor3 = COLORS.Gold,
	Parent = nameBoard,
})
Kit.textStroke(nameLabel, 3)
local worldTrack = Kit.new("Frame", {
	Position = UDim2.fromScale(0.05, 0.55),
	Size = UDim2.fromScale(0.9, 0.38),
	BackgroundColor3 = COLORS.Outline,
	BorderSizePixel = 0,
	Parent = nameBoard,
})
Kit.corner(worldTrack, 8)
local worldFill = Kit.new("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(1, 1, 1),
	BorderSizePixel = 0,
	Parent = worldTrack,
})
Kit.corner(worldFill, 8)
Kit.new("UIGradient", { Color = ColorSequence.new(COLORS.Danger, COLORS.Magenta), Parent = worldFill })

local bubble = Instance.new("BillboardGui")
bubble.Name = "MogOffTaunt"
bubble.Adornee = anchor
bubble.Size = UDim2.fromScale(30, 6)
bubble.StudsOffsetWorldSpace = Vector3.new(0, 74, 0)
bubble.LightInfluence = 0
bubble.MaxDistance = 400
bubble.Enabled = false
bubble.Parent = anchor
local bubbleFrame = Kit.new("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(1, 1, 1),
	Parent = bubble,
})
Kit.corner(bubbleFrame, 18)
Kit.stroke(bubbleFrame, COLORS.Outline, 4)
local bubbleText = Kit.label({
	Size = UDim2.fromScale(0.92, 0.8),
	Position = UDim2.fromScale(0.04, 0.1),
	Text = "",
	TextScaled = true,
	TextColor3 = COLORS.Outline,
	Parent = bubbleFrame,
})
local bubbleToken = 0

local function bossModel(): Model?
	local folder = workspace:FindFirstChild("MogOff")
	local model = folder and folder:FindFirstChild("FinalBossChad")
	return if model and model:IsA("Model") then model else nil
end

local function bossRoot(): BasePart?
	local model = bossModel()
	local root = model and model:FindFirstChild("Root")
	return if root and root:IsA("BasePart") then root else nil
end

local function bossCFrame(): CFrame
	local pos = state.position or MogOffConfig.BOSS_POSITION
	local facing = state.facing or MogOffConfig.BOSS_FACING
	return CFrame.lookAt(pos, Vector3.new(facing.X, pos.Y, facing.Z))
end

local function distanceToBoss(): number
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return math.huge
	end
	local offset = root.Position - (state.position or MogOffConfig.BOSS_POSITION)
	return Vector3.new(offset.X, 0, offset.Z).Magnitude
end

-- Screen shake: bound after the default camera so it adds on top.
local shake = 0
RunService:BindToRenderStep("MogOffShake", Enum.RenderPriority.Camera.Value + 1, function(dt)
	if shake <= 0.01 then
		shake = 0
		return
	end
	local camera = workspace.CurrentCamera
	if camera then
		local s = shake
		camera.CFrame *= CFrame.new(
			(math.random() - 0.5) * s,
			(math.random() - 0.5) * s,
			0
		) * CFrame.Angles(0, 0, math.rad((math.random() - 0.5) * s * 2))
	end
	shake = math.max(0, shake - dt * 4)
end)

local function addShake(amount: number)
	if distanceToBoss() <= SHAKE_RANGE then
		shake = math.min(3, shake + amount)
	end
end

-- Idle bob + hit recoil (client-local CFrame on the anchored Root; the
-- server only moves Root during the intro and the defeat exit).
local recoil = 0
RunService.RenderStepped:Connect(function(dt)
	if state.phase ~= "fight" then
		return
	end
	local root = bossRoot()
	if root then
		local t = os.clock()
		root.CFrame = bossCFrame() * CFrame.new(0, math.sin(t * 2) * 0.5, 0) * CFrame.Angles(math.rad(recoil), math.rad(math.sin(t * 0.7) * 3), 0)
	end
	recoil = math.max(0, recoil - dt * 20)
	local remaining = math.max(0, state.endsAt - workspace:GetServerTimeNow())
	timerLabel.Text = ("%d:%02d"):format(remaining // 60, math.floor(remaining) % 60)
end)

local flashToken = 0
local function flash(strength: number)
	local model = bossModel()
	local highlight = model and model:FindFirstChild("BossOutline")
	if not highlight or not highlight:IsA("Highlight") then
		return
	end
	flashToken += 1
	local token = flashToken
	highlight.FillColor = Color3.new(1, 1, 1)
	highlight.FillTransparency = 1 - math.clamp(strength, 0.2, 0.75)
	TweenService:Create(highlight, TweenInfo.new(0.25), { FillTransparency = 1 }):Play()
	task.delay(0.3, function()
		if token == flashToken and highlight.Parent then
			highlight.FillTransparency = 1
		end
	end)
end

local activeNumbers = 0
local function damageNumber(amount: number, color: Color3, big: boolean, mine: boolean)
	if activeNumbers >= MAX_NUMBERS then
		return
	end
	activeNumbers += 1
	local start = Vector3.new(math.random(-14, 14), math.random(28, 48), math.random(-6, 2))
	local drift = Vector3.new(math.random(-6, 6), math.random(10, 16), 0)
	local size = if big then 3 elseif mine then 2.2 else 1.5
	local billboard = Instance.new("BillboardGui")
	billboard.Adornee = anchor
	billboard.Size = UDim2.fromScale(10 * size, 3 * size)
	billboard.StudsOffsetWorldSpace = start
	billboard.LightInfluence = 0
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 400
	billboard.Parent = anchor
	local label = Kit.label({
		Size = UDim2.fromScale(1, 1),
		Text = "-" .. Format.abbreviate(amount) .. (if big then "!" else ""),
		TextScaled = true,
		TextColor3 = color,
		Parent = billboard,
	})
	local stroke = Kit.textStroke(label, 3)
	local progress = Instance.new("NumberValue")
	progress.Changed:Connect(function(alpha)
		billboard.StudsOffsetWorldSpace = start + drift * alpha
		local fade = math.clamp((alpha - 0.55) / 0.45, 0, 1)
		label.TextTransparency = fade
		if stroke then
			stroke.Transparency = fade
		end
	end)
	local tween = TweenService:Create(progress, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = 1 })
	tween.Completed:Connect(function()
		billboard:Destroy()
		progress:Destroy()
		activeNumbers -= 1
	end)
	tween:Play()
end

local function showTaunt(text: string)
	tauntTicker.Text = "CHAD: " .. text
	bubbleText.Text = text
	bubble.Enabled = state.phase ~= nil
	bubbleToken += 1
	local token = bubbleToken
	local scale = bubbleFrame:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
	scale.Parent = bubbleFrame
	scale.Scale = 0.6
	TweenService:Create(scale, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.delay(4, function()
		if token == bubbleToken then
			bubble.Enabled = false
		end
	end)
end

local function confetti()
	-- World burst
	local burst = Instance.new("Part")
	burst.Size = Vector3.new(1, 1, 1)
	burst.Transparency = 1
	burst.Anchored = true
	burst.CanCollide = false
	burst.CanTouch = false
	burst.CanQuery = false
	burst.CFrame = CFrame.new((state.position or MogOffConfig.BOSS_POSITION) + Vector3.new(0, 30, 0))
	burst.Parent = workspace.CurrentCamera or workspace
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	emitter.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, COLORS.Gold),
		ColorSequenceKeypoint.new(0.33, COLORS.Magenta),
		ColorSequenceKeypoint.new(0.66, COLORS.Success),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(80, 200, 255)),
	})
	emitter.LightEmission = 0.6
	emitter.Size = NumberSequence.new(3)
	emitter.Lifetime = NumberRange.new(2, 3.5)
	emitter.Speed = NumberRange.new(40, 80)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Acceleration = Vector3.new(0, -30, 0)
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-300, 300)
	emitter.Rate = 0
	emitter.Parent = burst
	emitter:Emit(220)
	task.delay(0.4, function()
		emitter:Emit(160)
	end)
	task.delay(5, function()
		burst:Destroy()
	end)

	-- Screen confetti
	local palette = { COLORS.Gold, COLORS.Magenta, COLORS.Success, COLORS.Violet, Color3.fromRGB(80, 200, 255) }
	for _ = 1, 90 do
		local piece = Kit.new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(math.random(), 0, 0, -20 - math.random(0, 200)),
			Size = UDim2.fromOffset(math.random(8, 14), math.random(14, 22)),
			Rotation = math.random(0, 360),
			BackgroundColor3 = palette[math.random(1, #palette)],
			BorderSizePixel = 0,
			ZIndex = 50,
			Parent = gui,
		})
		local duration = 2 + math.random() * 1.6
		local tween = TweenService:Create(piece, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Position = piece.Position + UDim2.new(math.random(-15, 15) / 100, 0, 1.2, 0),
			Rotation = piece.Rotation + math.random(-540, 540),
		})
		tween.Completed:Connect(function()
			piece:Destroy()
		end)
		tween:Play()
	end
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------

local function setHp(hp: number, maxHp: number, instant: boolean?)
	local fraction = if maxHp > 0 then math.clamp(hp / maxHp, 0, 1) else 0
	hpLabel.Text = ("%s / %s"):format(Format.abbreviate(math.ceil(hp)), Format.abbreviate(maxHp))
	local target = UDim2.fromScale(fraction, 1)
	if instant then
		fill.Size, trail.Size, worldFill.Size = target, target, target
		return
	end
	TweenService:Create(fill, TweenInfo.new(0.15), { Size = target }):Play()
	TweenService:Create(worldFill, TweenInfo.new(0.15), { Size = target }):Play()
	TweenService:Create(trail, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, 0.25), { Size = target }):Play()
end

local function setTop(top: { any }?)
	for i, row in rows do
		local entry = top and top[i]
		if entry then
			local mine = entry.u == player.UserId
			row.Text = ("%d. %s  %s"):format(i, tostring(entry.n), Format.abbreviate(tonumber(entry.d) or 0))
			row.TextColor3 = if mine then COLORS.Gold elseif i == 1 then COLORS.Magenta else COLORS.TextPrimary
		else
			row.Text = if i == 1 then "nobody yet... MOG HIM!" else ""
			row.TextColor3 = COLORS.TextSecondary
		end
	end
end

local lastPhase: string? = nil
stateRemote.OnClientEvent:Connect(function(payload)
	if type(payload) ~= "table" then
		return
	end
	state = payload
	state.hp = tonumber(payload.hp) or 0
	state.maxHp = math.max(1, tonumber(payload.maxHp) or 1)
	state.endsAt = tonumber(payload.endsAt) or 0
	local phase = payload.phase
	if typeof(payload.position) == "Vector3" then
		anchor.CFrame = CFrame.new(payload.position)
	end

	gui.Enabled = phase ~= nil
	nameBoard.Enabled = phase == "intro" or phase == "fight"
	if phase == nil then
		bubble.Enabled = false
	end
	board.Visible = (phase == "fight" or phase == "victory" or phase == "defeat") and not boardHidden
	setTop(payload.top)
	setHp(state.hp, state.maxHp, phase ~= lastPhase)

	if phase ~= lastPhase then
		if phase == "intro" then
			tauntTicker.Text = "something HUGE is falling on the plaza..."
			timerLabel.Text = "INCOMING"
			Sound.play("legendary")
			local slamAt = state.endsAt - MogOffConfig.INTRO_SECONDS + 3.2
			task.delay(math.max(0, slamAt - workspace:GetServerTimeNow()), function()
				if state.phase == "intro" then
					addShake(2.5)
					Sound.play("shake")
				end
			end)
		elseif phase == "fight" then
			Sound.play("notify")
			Effects.toast("💀 MOG OFF! Do tasks & smash MOG near the boss!", "reward")
		elseif phase == "victory" then
			timerLabel.Text = "MOGGED!"
			addShake(3)
			confetti()
			Effects.celebrate("BOSS MOGGED!", "the server out-mogged " .. MogOffConfig.BOSS_NAME, COLORS.Gold, "battleWin")
		elseif phase == "defeat" then
			timerLabel.Text = "L"
			Effects.celebrate("SERVER GOT MOGGED", "Chad laughs and leaves... see u in 20", COLORS.Danger, "battleLose")
		end
		lastPhase = phase
	end
end)

tickRemote.OnClientEvent:Connect(function(hp, hits, top)
	if state.phase ~= "fight" then
		return
	end
	state.hp = tonumber(hp) or state.hp
	setHp(state.hp, state.maxHp)
	setTop(top)
	if type(hits) ~= "table" then
		return
	end
	local strongest = 0
	for _, hit in hits do
		if type(hit) == "table" then
			local amount = tonumber(hit.d) or 0
			local mine = hit.u == player.UserId
			local grade = if type(hit.g) == "string" then TaskConfig.findGrade(hit.g) else nil
			local color = if grade then grade.color elseif mine then COLORS.Gold else Color3.new(1, 1, 1)
			damageNumber(amount, color, hit.big == true, mine)
			strongest = math.max(strongest, amount / state.maxHp)
			if hit.big then
				addShake(1.2)
				if mine then
					Sound.play("shake")
				end
			elseif mine and hit.k == "task" then
				Sound.play("pop")
			end
		end
	end
	if strongest > 0 then
		flash(0.25 + strongest * 10)
		recoil = math.min(10, recoil + 2 + strongest * 120)
	end
end)

tauntRemote.OnClientEvent:Connect(function(text)
	if type(text) == "string" then
		showTaunt(text)
	end
end)

resultRemote.OnClientEvent:Connect(function(result)
	if type(result) ~= "table" then
		return
	end
	local line = ("You dealt %s dmg (#%d of %d) · +%s Clout"):format(
		Format.abbreviate(tonumber(result.damage) or 0),
		tonumber(result.rank) or 0,
		tonumber(result.participants) or 0,
		Format.abbreviate(tonumber(result.clout) or 0)
	)
	if type(result.capsule) == "string" then
		line ..= " + a capsule!"
	end
	Effects.toast(line, if result.won then "reward" else "info")
	Sound.play("coin")
end)

---------------------------------------------------------------------------
-- MOG button
---------------------------------------------------------------------------

local lastClick = 0
mogButton.Activated:Connect(function()
	local now = os.clock()
	if state.phase ~= "fight" or now - lastClick < CLICK_MIN_GAP then
		return
	end
	lastClick = now
	clickRemote:FireServer()
	Sound.play("click")
	Kit.pop(mogButton, 0.85)
	local center = mogButton.AbsolutePosition + mogButton.AbsoluteSize / 2
	Effects.floatText(
		"MOG!",
		COLORS.Gold,
		UDim2.fromOffset(center.X + math.random(-30, 30), center.Y - mogButton.AbsoluteSize.Y * 0.55)
	)
end)

---------------------------------------------------------------------------
-- Responsive layout (UI/Layout): boss bar in the band under the HUD, the
-- contributor list left of the side buttons (hidden on phones), and the MOG
-- button bottom-right, clear of the SideMenu and TaskBar.
---------------------------------------------------------------------------

local barScale = Kit.new("UIScale", { Parent = bar })
local boardScale = Kit.new("UIScale", { Parent = board })
local mogCorner = mogButton:FindFirstChildOfClass("UICorner")
if mogCorner then
	mogCorner.CornerRadius = UDim.new(0.5, 0)
end
local mogHintSize = Kit.new("UITextSizeConstraint", { MaxTextSize = 16, Parent = mogHint })
mogHint.TextScaled = true

local function applyLayout(m: any)
	local compact = m.compact
	-- Boss bar
	local barHeight = if compact then BAR_HEIGHT_COMPACT else BAR_HEIGHT
	bar.Size = UDim2.fromOffset(560, barHeight)
	bar.Position = UDim2.new(0.5, 0, 0, m.band.y)
	barScale.Scale = m.band.scale
	bar:SetAttribute("BaseScale", m.band.scale)
	tauntTicker.Visible = not compact

	-- MOG button: left of the SideMenu. Beside the TaskBar at the very
	-- bottom when there's room (>= 56px), otherwise just above it (and below
	-- the boss bar).
	local right = m.side.x - m.side.width - 10
	local hintHeight = math.max(16, math.floor(20 * m.scale))
	local taskRight = m.width / 2 + m.taskBar.width / 2
	local beside = right - taskRight - 8
	local size, bottom
	if beside >= 56 then
		size = math.floor(math.min(math.clamp(150 * m.scale, 64, 150), beside))
		bottom = m.height - m.taskBar.margin - hintHeight - 4
	else
		bottom = m.streak.top - hintHeight - 6
		local room = bottom - (m.band.y + BAR_HEIGHT * m.band.scale) - 8
		size = math.floor(math.clamp(math.min(150 * m.scale, room), 56, 150))
	end
	mogButton.AnchorPoint = Vector2.new(1, 1)
	mogButton.Position = UDim2.fromOffset(right, bottom)
	mogButton.Size = UDim2.fromOffset(size, size)

	-- Contributor list: right column, under room for one toast and above
	-- the MOG button; hidden on phones or when it can't fit.
	local boardHeight = board.Size.Y.Offset * m.scale
	local boardTop = m.toasts.top + 60 * m.toasts.scale
	local limit = bottom - size - 8
	if boardTop + boardHeight > limit then
		boardTop = limit - boardHeight
	end
	boardHidden = compact or boardTop < m.toasts.top
	board.Visible = not boardHidden
		and (state.phase == "fight" or state.phase == "victory" or state.phase == "defeat")
	board.Position = UDim2.fromOffset(right, boardTop)
	boardScale.Scale = m.scale

	mogButton.TextSize = math.max(18, math.floor(44 * size / 150))
	mogHint.Size = UDim2.fromOffset(size + 24, hintHeight) -- TextScaled: shrinks rather than spill onto the SideMenu
	mogHint.TextSize = math.max(12, math.floor(16 * size / 150))
	mogHintSize.MaxTextSize = mogHint.TextSize
end

Layout.onChanged(applyLayout)

-- While the fight UI is up, reserve its band so toasts/panels sit below it.
local function reserveBand()
	if gui.Enabled then
		local m = Layout.get()
		Layout.setTopExtra(if m and m.compact then BAR_HEIGHT_COMPACT else BAR_HEIGHT)
	else
		Layout.setTopExtra(0)
	end
end
gui:GetPropertyChangedSignal("Enabled"):Connect(reserveBand)
Layout.onChanged(function(m)
	-- compact <-> normal flips the bar height (setTopExtra ignores no-ops)
	if gui.Enabled then
		Layout.setTopExtra(if m.compact then BAR_HEIGHT_COMPACT else BAR_HEIGHT)
	end
end)
reserveBand()

task.spawn(function()
	while true do
		task.wait(0.25)
		mogButton.Visible = state.phase == "fight" and distanceToBoss() <= MogOffConfig.CLICK_RANGE
	end
end)

return MogOff
