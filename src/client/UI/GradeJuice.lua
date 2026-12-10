-- Big "you crushed it" moment after a Great/Perfect task grade, layered on
-- top of the minigame's own result card (it waits for that window to
-- close so the two beats don't overlap):
--   * screen-edge glow pulse in the grade color
--   * "PERFECT!!" / "GREAT!" stamp that slams in rotated, then shakes
--   * a burst of Clout coins that fly into the HUD's Clout counter
--   * a 3D sparkle burst from the character (Attachment + ParticleEmitter:Emit)
--   * a streak fire next to the TaskBar streak pill that grows with the streak
--
-- Listens to TaskCompleted(taskId, mogGain, cloutGain, gradeId, streak) and
-- TaskStreak(streak). Purely cosmetic.
--
--   GradeJuice.init(screenGui)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local TaskConfig = require(ReplicatedStorage.Shared.Config.TaskConfig)

local Kit = require(script.Parent.Kit)
local Art = require(script.Parent.Art)
local Sound = require(script.Parent.Parent.Sound)

local Z_GLOW = 86
local Z_STAMP = 94
local Z_COIN = 95

local SPARKLE_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"

local GradeJuice = {}

local screenGui: ScreenGui? = nil
local edges: { Frame } = {}
local fire: TextLabel? = nil
local fireHome: Frame? = nil
local streak = 0
local playing = false

-- Lazy requires (avoid load-order coupling with HUD / Minigames).
local function cloutAnchor(): GuiObject?
	local ok, HUD = pcall(require, script.Parent.HUD)
	if ok and type(HUD) == "table" and typeof(HUD.cloutAnchor) == "Instance" then
		return HUD.cloutAnchor
	end
	return nil
end

local function minigameActive(): boolean
	local module = script.Parent.Parent:FindFirstChild("Minigames")
	if not module then
		return false
	end
	local ok, Minigames = pcall(require, module)
	return ok and type(Minigames) == "table" and type(Minigames.isActive) == "function" and Minigames.isActive()
end

------------------------------------------------------------------------
-- Edge glow
------------------------------------------------------------------------

local function buildEdges(gui: ScreenGui)
	-- side, size, position, gradient rotation (transparent toward the center)
	local specs = {
		{ UDim2.new(1, 0, 0.16, 0), UDim2.fromScale(0, 0), 90 },
		{ UDim2.new(1, 0, 0.16, 0), UDim2.fromScale(0, 0.84), -90 },
		{ UDim2.new(0.12, 0, 1, 0), UDim2.fromScale(0, 0), 0 },
		{ UDim2.new(0.12, 0, 1, 0), UDim2.fromScale(0.88, 0), 180 },
	}
	for i, spec in specs do
		local edge = Kit.new("Frame", {
			Name = "GradeGlow" .. i,
			Size = spec[1],
			Position = spec[2],
			BackgroundColor3 = UITheme.Colors.Gold,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Active = false,
			ZIndex = Z_GLOW,
			Parent = gui,
		})
		Kit.new("UIGradient", {
			Rotation = spec[3],
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Parent = edge,
		})
		table.insert(edges, edge)
	end
end

local function pulseEdges(color: Color3, pulses: number)
	for _, edge in edges do
		edge.BackgroundColor3 = color
	end
	task.spawn(function()
		for _ = 1, pulses do
			for _, edge in edges do
				edge.BackgroundTransparency = 0.05
				TweenService:Create(edge, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					BackgroundTransparency = 1,
				}):Play()
			end
			task.wait(0.42)
		end
	end)
end

------------------------------------------------------------------------
-- Stamp
------------------------------------------------------------------------

local function stamp(text: string, color: Color3, big: boolean)
	local gui = screenGui
	if not gui then
		return
	end
	local holder = Kit.new("Frame", {
		Name = "GradeStamp",
		Size = UDim2.fromScale(if big then 0.7 else 0.5, if big then 0.2 else 0.14),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.4),
		BackgroundTransparency = 1,
		Rotation = -28,
		ZIndex = Z_STAMP,
		Parent = gui,
	})
	local label = Kit.label({
		Size = UDim2.fromScale(1, 1),
		Text = text,
		TextScaled = true,
		Font = UITheme.Fonts.Display,
		TextColor3 = color,
		TextTransparency = 1,
		ZIndex = Z_STAMP,
		Parent = holder,
	})
	Kit.new("UITextSizeConstraint", { MaxTextSize = if big then 120 else 84, Parent = label })
	local stroke = Kit.textStroke(label, if big then 6 else 4, UITheme.Colors.Outline)
	local scale = Kit.new("UIScale", { Scale = 3.2, Parent = holder })

	-- Slam in.
	local slam = TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	TweenService:Create(scale, slam, { Scale = 1 }):Play()
	TweenService:Create(holder, slam, { Rotation = -8 }):Play()
	TweenService:Create(label, TweenInfo.new(0.12), { TextTransparency = 0 }):Play()
	task.wait(0.2)
	Sound.play("shake")

	-- Impact shake, then a gentle wobble while it holds.
	local home = holder.Position
	local endsAt = os.clock() + (if big then 0.45 else 0.25)
	local intensity = if big then 14 else 7
	while os.clock() < endsAt and holder.Parent do
		local k = (endsAt - os.clock()) / 0.45
		holder.Position = home + UDim2.fromOffset(math.random(-10, 10) / 10 * intensity * k, math.random(-10, 10) / 10 * intensity * k)
		RunService.Heartbeat:Wait()
	end
	holder.Position = home
	local wobble = TweenService:Create(holder, TweenInfo.new(0.25, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
		Rotation = -3,
	})
	wobble:Play()
	task.wait(if big then 0.75 else 0.5)
	wobble:Cancel()

	-- Out: fly up and fade.
	local out = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	TweenService:Create(holder, out, { Position = home - UDim2.fromScale(0, 0.08) }):Play()
	TweenService:Create(label, out, { TextTransparency = 1 }):Play()
	if stroke then
		TweenService:Create(stroke, out, { Transparency = 1 }):Play()
	end
	TweenService:Create(scale, out, { Scale = 0.8 }):Play()
	task.delay(0.32, function()
		holder:Destroy()
	end)
end

------------------------------------------------------------------------
-- Coins -> Clout counter
------------------------------------------------------------------------

local function coinBurst(count: number, amount: number)
	local gui = screenGui
	if not gui then
		return
	end
	local view = gui.AbsoluteSize
	if view.X < 1 then
		return
	end
	local origin = Vector2.new(view.X * 0.5, view.Y * 0.48)
	local anchor = cloutAnchor()
	local target = if anchor and anchor.Parent
		then anchor.AbsolutePosition + Vector2.new(30, anchor.AbsoluteSize.Y / 2)
		else Vector2.new(view.X * 0.5, 40)
	local image = Art.get("currency", "Clout")
	local coinSize = math.clamp(math.floor(math.min(view.X, view.Y) * 0.07), 28, 56)
	local lastSound = 0

	for i = 1, count do
		local coin = Kit.icon({
			Name = "JuiceCoin",
			Size = UDim2.fromOffset(coinSize, coinSize),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(origin.X, origin.Y),
			TextScaled = true,
			ZIndex = Z_COIN,
			Parent = gui,
		}, image, "💰")
		local angle = (i / count) * math.pi * 2 + math.random() * 0.5
		local reach = coinSize * (2 + math.random() * 2.5)
		local spread = origin + Vector2.new(math.cos(angle), math.sin(angle)) * reach
		Kit.pop(coin, 0.3)
		task.spawn(function()
			local out = TweenService:Create(coin, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Position = UDim2.fromOffset(spread.X, spread.Y),
				Rotation = math.random(-40, 40),
			})
			out:Play()
			task.wait(0.28 + i * 0.035)
			local fly = TweenService:Create(coin, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Position = UDim2.fromOffset(target.X, target.Y),
				Size = UDim2.fromOffset(coinSize * 0.6, coinSize * 0.6),
			})
			fly:Play()
			fly.Completed:Wait()
			coin:Destroy()
			if os.clock() - lastSound > 0.07 then
				lastSound = os.clock()
				Sound.play("coin")
			end
			if anchor and anchor.Parent then
				Kit.pop(anchor, 1.12)
			end
		end)
	end

	-- "+N" tag riding along with the burst.
	if amount > 0 then
		local tag = Kit.label({
			Size = UDim2.fromOffset(240, 44),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(origin.X, origin.Y + coinSize * 1.6),
			Text = ("+%d CLOUT"):format(amount),
			TextScaled = true,
			Font = UITheme.Fonts.Display,
			TextColor3 = UITheme.Colors.Gold,
			ZIndex = Z_COIN,
			Parent = gui,
		})
		Kit.textStroke(tag, 4, UITheme.Colors.Outline)
		Kit.pop(tag, 0.4)
		task.delay(0.6, function()
			local fly = TweenService:Create(tag, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Position = UDim2.fromOffset(target.X, target.Y + 30),
				TextTransparency = 1,
			})
			fly:Play()
			fly.Completed:Wait()
			tag:Destroy()
		end)
	end
end

------------------------------------------------------------------------
-- 3D sparkles from the character
------------------------------------------------------------------------

local function sparkles(color: Color3, amount: number)
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return
	end
	local attachment = Instance.new("Attachment")
	attachment.Name = "GradeJuiceSparkles"
	attachment.Position = Vector3.new(0, 0.5, 0)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = SPARKLE_TEXTURE
	emitter.Color = ColorSequence.new(color, Color3.new(1, 1, 1))
	emitter.LightEmission = 1
	emitter.LightInfluence = 0
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.6),
		NumberSequenceKeypoint.new(0.5, 0.9),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.8, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Lifetime = NumberRange.new(0.8, 1.4)
	emitter.Speed = NumberRange.new(10, 20)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Acceleration = Vector3.new(0, -14, 0)
	emitter.Drag = 2
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-200, 200)
	emitter.Enabled = false
	emitter.Parent = attachment
	attachment.Parent = root
	emitter:Emit(amount)
	task.delay(0.25, function()
		if emitter.Parent then
			emitter:Emit(math.floor(amount / 2))
		end
	end)
	task.delay(2, function()
		attachment:Destroy()
	end)
end

------------------------------------------------------------------------
-- Streak fire
------------------------------------------------------------------------

local function ensureFire(): TextLabel?
	local gui = screenGui
	if not gui then
		return nil
	end
	local pill = gui:FindFirstChild("StreakPill")
	if fire and fire.Parent and fireHome == pill then
		return fire
	end
	if fire then
		fire:Destroy()
	end
	local label = Kit.label({
		Name = "StreakFire",
		Size = UDim2.fromOffset(40, 40),
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(0, -2, 1, 4),
		Text = "🔥",
		TextScaled = true,
		ZIndex = 12,
		Visible = false,
	})
	if pill and pill:IsA("GuiObject") then
		label.Parent = pill
		fireHome = pill
	else
		-- No TaskBar pill: sit bottom-right instead.
		label.AnchorPoint = Vector2.new(1, 1)
		label.Position = UDim2.new(1, -16, 1, -150)
		label.Parent = gui
		fireHome = nil
	end
	fire = label
	return label
end

local function refreshFire(grew: boolean)
	local label = ensureFire()
	if not label then
		return
	end
	if streak <= 0 then
		label.Visible = false
		return
	end
	local capped = math.min(streak, TaskConfig.STREAK_CAP)
	local size = 30 + capped * 3.2 -- 33px at x1 -> 94px at the cap
	label.Visible = true
	label.Size = UDim2.fromOffset(size, size)
	label.TextColor3 = if streak >= TaskConfig.STREAK_CAP then UITheme.Colors.Gold else UITheme.Colors.TextPrimary
	if grew then
		Kit.pop(label, 1.5)
	end
end

------------------------------------------------------------------------

local function celebrate(gradeId: string, cloutGain: number)
	local grade = TaskConfig.findGrade(gradeId)
	if not grade then
		return
	end
	local perfect = gradeId == "Perfect"
	pulseEdges(grade.color, if perfect then 3 else 1)
	sparkles(grade.color, if perfect then 60 else 28)
	task.spawn(coinBurst, if perfect then 14 else 7, cloutGain)
	stamp(if perfect then "PERFECT!!" else "GREAT!", grade.color, perfect)
end

local function onCompleted(_taskId: any, _mog: any, clout: any, gradeId: any, newStreak: any)
	if type(newStreak) == "number" then
		local previous = streak
		streak = math.max(0, math.floor(newStreak))
		refreshFire(streak > previous)
	end
	if gradeId ~= "Perfect" and gradeId ~= "Great" then
		return
	end
	if playing then
		return -- one celebration at a time
	end
	playing = true
	task.spawn(function()
		-- Let the minigame's own result card finish first.
		local deadline = os.clock() + 3
		while minigameActive() and os.clock() < deadline do
			task.wait(0.05)
		end
		local ok, err = pcall(celebrate, gradeId, if type(clout) == "number" then math.floor(clout) else 0)
		if not ok then
			warn("[GradeJuice]", err)
		end
		playing = false
	end)
end

function GradeJuice.init(gui: ScreenGui)
	screenGui = gui
	buildEdges(gui)
	Net.get("TaskCompleted").OnClientEvent:Connect(onCompleted)
	Net.get("TaskStreak").OnClientEvent:Connect(function(value: any)
		if type(value) == "number" then
			local previous = streak
			streak = math.max(0, math.floor(value))
			refreshFire(streak > previous)
		end
	end)
	-- Flicker the fire while it's lit.
	task.spawn(function()
		while true do
			local label = fire
			if label and label.Visible then
				local t = os.clock()
				label.Rotation = math.sin(t * 9) * 6
			end
			task.wait(0.05)
		end
	end)
end

-- Studio testing: GradeJuice.debug("Perfect", 250, 7)
function GradeJuice.debug(gradeId: string, clout: number?, newStreak: number?)
	onCompleted("debug", 0, clout or 100, gradeId, newStreak or streak + 1)
end

return GradeJuice
