-- gd_sprint "Treadmill Sprint": the belt drags your runner toward the back;
-- every press is a step forward. MASH to stay in the green front half while
-- the belt keeps speeding up. Fall off the back = WIPEOUT (and a penalty).
-- One verb: mash. A pace meter shows if you're out-running the belt.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local DURATION = 7
local INTRO_SECONDS = 1.1
local GRACE = 0.8 -- seconds before scoring starts (intro card)
local START_POS = 0.6 -- 1 = front of the belt, 0 = falling off the back
local STRIDE = 0.05 -- position gained per press
local BELT_START = 0.13 -- position lost per second (~2.5 presses/s)
local BELT_END = 0.28 -- by the end (~5 presses/s; phone-friendly)
local GREEN_FROM = 0.5 -- front zone that scores
local DANGER_TO = 0.15 -- back zone shown red
local FALL_PENALTY = 0.12
local STUN_SECONDS = 0.7
local PACE_WINDOW = 0.8 -- seconds of presses counted for the pace meter

local BELT_LEFT = 0.1
local BELT_RIGHT = 0.92
local BELT_Y = 0.72
local RUNNER_FRONT_X = 0.2
local RUNNER_BACK_X = 0.86

local SUNSET_TOP = Color3.fromRGB(196, 86, 52)
local SUNSET_MID = Color3.fromRGB(96, 34, 72)
local SUNSET_LOW = Color3.fromRGB(20, 14, 28)
local BLACK = Color3.new(0, 0, 0)

local TreadmillSprint = {}

local function backdrop(area: Frame, floorY: number)
	local sky = Kit.new("Frame", {
		Name = "Backdrop",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = 1,
		Parent = area,
	})
	Kit.corner(sky, 14)
	Kit.new("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, SUNSET_TOP),
			ColorSequenceKeypoint.new(0.5, SUNSET_MID),
			ColorSequenceKeypoint.new(1, SUNSET_LOW),
		}),
		Rotation = 90,
		Parent = sky,
	})
	local sun = Kit.new("Frame", {
		Name = "Sun",
		Size = UDim2.fromScale(0.42, 0.42),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, floorY),
		BackgroundColor3 = Color3.fromRGB(255, 170, 80),
		BackgroundTransparency = 0.72,
		BorderSizePixel = 0,
		ZIndex = 1,
		Parent = sky,
	})
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = sun })
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = sun })
	local floor = Kit.new("Frame", {
		Name = "Floor",
		Size = UDim2.fromScale(1, 1 - floorY),
		Position = UDim2.fromScale(0, floorY),
		BackgroundColor3 = Color3.fromRGB(34, 30, 38),
		BorderSizePixel = 0,
		ZIndex = 1,
		Parent = sky,
	})
	Kit.new("Frame", {
		Size = UDim2.new(1, 0, 0, 3),
		BackgroundColor3 = Color3.fromRGB(255, 150, 70),
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
		ZIndex = 1,
		Parent = floor,
	})
	return sky
end

local function showIntro(ctx, text: string, sub: string)
	local card = Kit.new("Frame", {
		Name = "Intro",
		Size = UDim2.fromScale(0.86, 0.26),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.42),
		BackgroundColor3 = BLACK,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		ZIndex = 30,
		Parent = ctx.area,
	})
	Kit.corner(card, 16)
	local big = Kit.label({
		Size = UDim2.fromScale(0.94, 0.62),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.05),
		Text = text,
		TextScaled = true,
		TextColor3 = UITheme.Colors.Gold,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0,
		ZIndex = 31,
		Parent = card,
	})
	Kit.new("UITextSizeConstraint", { MaxTextSize = 56, Parent = big })
	local small = Kit.label({
		Size = UDim2.fromScale(0.94, 0.28),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.67),
		Text = sub,
		TextScaled = true,
		TextColor3 = UITheme.Colors.TextPrimary,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0.2,
		ZIndex = 31,
		Parent = card,
	})
	Kit.new("UITextSizeConstraint", { MaxTextSize = 24, Parent = small })
	Kit.pop(card, 0.5)
	task.delay(INTRO_SECONDS, function()
		if not card.Parent then
			return
		end
		local info = TweenInfo.new(0.3)
		TweenService:Create(card, info, { BackgroundTransparency = 1 }):Play()
		for _, label in { big, small } do
			TweenService:Create(label, info, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		end
		task.delay(0.32, function()
			card:Destroy()
		end)
	end)
end

local function runnerX(position: number): number
	return RUNNER_BACK_X + (RUNNER_FRONT_X - RUNNER_BACK_X) * position
end

function TreadmillSprint.run(ctx): number
	local area = ctx.area
	backdrop(area, 0.86)

	-- Treadmill ------------------------------------------------------------------------
	local beltWidth = BELT_RIGHT - BELT_LEFT
	local deck = Kit.new("Frame", {
		Name = "Deck",
		Size = UDim2.fromScale(beltWidth + 0.04, 0.16),
		AnchorPoint = Vector2.new(0, 0),
		Position = UDim2.fromScale(BELT_LEFT - 0.02, BELT_Y - 0.02),
		BackgroundColor3 = Color3.fromRGB(70, 66, 80),
		BorderSizePixel = 0,
		ZIndex = 2,
		Parent = area,
	})
	Kit.corner(deck, 12)
	Kit.stroke(deck, BLACK, 3, 0.1)
	local belt = Kit.new("Frame", {
		Name = "Belt",
		Size = UDim2.fromScale(beltWidth, 0.09),
		Position = UDim2.fromScale(BELT_LEFT, BELT_Y),
		BackgroundColor3 = Color3.fromRGB(26, 24, 30),
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 3,
		Parent = area,
	})
	Kit.corner(belt, 8)
	-- Zones painted on the belt edge: green front, red back.
	local greenLeft = runnerX(1) - 0.04
	local greenRight = runnerX(GREEN_FROM)
	local greenZone = Kit.new("Frame", {
		Name = "Green",
		Size = UDim2.fromScale((greenRight - greenLeft) / beltWidth, 1),
		Position = UDim2.fromScale((greenLeft - BELT_LEFT) / beltWidth, 0),
		BackgroundColor3 = UITheme.Colors.Success,
		BackgroundTransparency = 0.6,
		BorderSizePixel = 0,
		ZIndex = 5,
		Parent = belt,
	})
	local dangerLeft = runnerX(DANGER_TO)
	Kit.new("Frame", {
		Name = "Danger",
		Size = UDim2.fromScale((BELT_RIGHT - dangerLeft) / beltWidth, 1),
		Position = UDim2.fromScale((dangerLeft - BELT_LEFT) / beltWidth, 0),
		BackgroundColor3 = UITheme.Colors.Danger,
		BackgroundTransparency = 0.55,
		BorderSizePixel = 0,
		ZIndex = 5,
		Parent = belt,
	})
	Kit.label({
		Size = UDim2.fromScale(0.1, 0.08),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale((dangerLeft + BELT_RIGHT) / 2, BELT_Y + 0.15),
		Text = "⚠️",
		TextScaled = true,
		ZIndex = 6,
		Parent = area,
	})
	Kit.label({
		Size = UDim2.fromScale(0.3, 0.06),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale((greenLeft + greenRight) / 2, BELT_Y + 0.155),
		Text = "STAY HERE",
		TextScaled = true,
		TextColor3 = UITheme.Colors.Success,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0,
		ZIndex = 6,
		Parent = area,
	})

	local stripes: { Frame } = {}
	local STRIPES = 9
	for i = 1, STRIPES do
		stripes[i] = Kit.new("Frame", {
			Size = UDim2.new(0, 4, 1, 0),
			AnchorPoint = Vector2.new(0.5, 0),
			BackgroundColor3 = Color3.fromRGB(90, 86, 100),
			BorderSizePixel = 0,
			ZIndex = 4,
			Parent = belt,
		})
	end
	-- Console + handrail at the front
	local rail = Kit.new("Frame", {
		Size = UDim2.new(0, 8, 0.36, 0),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(BELT_LEFT + 0.01, BELT_Y),
		BackgroundColor3 = Color3.fromRGB(90, 86, 100),
		BorderSizePixel = 0,
		ZIndex = 2,
		Parent = area,
	})
	Kit.corner(rail, 4)
	local console = Kit.new("Frame", {
		Size = UDim2.fromScale(0.2, 0.1),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(BELT_LEFT + 0.05, BELT_Y - 0.34),
		BackgroundColor3 = Color3.fromRGB(20, 18, 26),
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = area,
	})
	Kit.corner(console, 8)
	Kit.stroke(console, Color3.fromRGB(90, 86, 100), 3)
	local speedLabel = Kit.label({
		Size = UDim2.fromScale(0.92, 0.8),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Text = "8 km/h",
		TextScaled = true,
		TextColor3 = Color3.fromRGB(120, 255, 160),
		ZIndex = 4,
		Parent = console,
	})

	-- Runner -------------------------------------------------------------------------------
	local runner = Kit.label({
		Name = "Runner",
		Size = UDim2.fromScale(0.2, 0.26),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(runnerX(START_POS), BELT_Y + 0.01),
		Text = "🏃",
		TextScaled = true,
		ZIndex = 8,
		Parent = area,
	})
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = runner })
	local dust = Kit.label({
		Size = UDim2.fromScale(0.1, 0.1),
		AnchorPoint = Vector2.new(0, 1),
		Text = "💨",
		TextScaled = true,
		TextTransparency = 1,
		ZIndex = 7,
		Parent = area,
	})
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = dust })

	-- Pace meter ---------------------------------------------------------------------------------
	local meter = Kit.new("Frame", {
		Name = "Pace",
		Size = UDim2.fromScale(0.56, 0.07),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.58, 0.12),
		BackgroundColor3 = Color3.fromRGB(24, 20, 32),
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 4,
		Parent = area,
	})
	Kit.corner(meter, 8)
	local meterStroke = Kit.stroke(meter, BLACK, 3, 0.1)
	local paceFill = Kit.new("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = UITheme.Colors.Danger,
		BorderSizePixel = 0,
		ZIndex = 5,
		Parent = meter,
	})
	Kit.corner(paceFill, 8)
	Kit.new("Frame", {
		Name = "BeltMark",
		Size = UDim2.new(0, 4, 1, 0),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		BackgroundColor3 = UITheme.Colors.TextPrimary,
		BorderSizePixel = 0,
		ZIndex = 6,
		Parent = meter,
	})
	Kit.label({
		Size = UDim2.fromScale(0.22, 0.07),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(0.29, 0.12),
		Text = "PACE",
		TextScaled = true,
		TextColor3 = UITheme.Colors.TextPrimary,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0,
		ZIndex = 6,
		Parent = area,
	})
	Kit.label({
		Size = UDim2.fromScale(0.3, 0.045),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.58, 0.16),
		Text = "▲ belt speed",
		TextScaled = true,
		TextColor3 = UITheme.Colors.TextSecondary,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0.3,
		ZIndex = 6,
		Parent = area,
	})
	local prompt = Kit.label({
		Size = UDim2.fromScale(0.9, 0.06),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.935),
		Text = ("MASH %s to keep up with the belt!"):format(ctx.pressWord),
		TextScaled = true,
		TextColor3 = UITheme.Colors.TextPrimary,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0.2,
		ZIndex = 10,
		Parent = area,
	})
	Kit.new("UITextSizeConstraint", { MaxTextSize = 20, Parent = prompt })

	showIntro(ctx, "MASH to run! 🏃", ("%s %s %s - don't slide off the back!"):format(ctx.pressWord, ctx.pressWord, ctx.pressWord))

	-- State -----------------------------------------------------------------------------------------
	local position = START_POS
	local pending = 0 -- stride distance still to be applied (smooths each step)
	local pressTimes: { number } = {}
	local stunnedUntil = 0
	local falls = 0
	local greenTime = 0
	local elapsed = 0
	local stripeOffset = 0
	local stepFoot = 1
	local lastSpeedCall = 0

	ctx.onPress(function()
		if ctx.cancelled or elapsed < stunnedUntil then
			return
		end
		pending += STRIDE
		table.insert(pressTimes, elapsed)
		stepFoot = -stepFoot
		runner.Rotation = stepFoot * 7
		Kit.pop(runner, 0.9)
		Sound.play("click")
	end)

	local function wipeout()
		falls += 1
		stunnedUntil = elapsed + STUN_SECONDS
		pending = 0
		Sound.play("error")
		ctx.shake(12, 0.35)
		ctx.flash(UITheme.Colors.Danger, 0.35)
		ctx.feedback("WIPEOUT!", UITheme.Colors.Danger, UDim2.fromScale(0.55, 0.34), 44)
		runner.Text = "🤸"
		TweenService:Create(runner, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = UDim2.fromScale(0.98, BELT_Y + 0.12),
			Rotation = 120,
		}):Play()
		task.delay(STUN_SECONDS, function()
			if ctx.cancelled or not runner.Parent then
				return
			end
			position = 0.5
			runner.Text = "🏃"
			runner.Rotation = 0
			runner.Position = UDim2.fromScale(runnerX(position), BELT_Y + 0.01)
			Kit.pop(runner, 0.4)
			Sound.play("pop")
		end)
	end

	ctx.setStatus("0 falls")
	while not ctx.cancelled do
		local dt = math.min(ctx.step(), 0.1)
		elapsed += dt
		if elapsed >= DURATION then
			break
		end
		ctx.setProgress(1 - elapsed / DURATION)

		local ramp = math.clamp(elapsed / DURATION, 0, 1)
		local calm = math.clamp(elapsed / GRACE, 0.3, 1)
		local beltSpeed = (BELT_START + (BELT_END - BELT_START) * ramp) * calm
		local kmh = 8 + beltSpeed * 60
		speedLabel.Text = ("%d km/h"):format(math.floor(kmh))
		if elapsed - lastSpeedCall >= 2 and elapsed > GRACE + 1 then
			lastSpeedCall = elapsed
			ctx.feedback("SPEED UP! ⏫", UITheme.Colors.Gold, UDim2.fromScale(0.2, 0.26), 24)
			Kit.pop(console, 0.7)
			Sound.play("notify")
		end

		-- Belt stripes scroll toward the back.
		stripeOffset = (stripeOffset + beltSpeed * dt * 2.4) % 1
		for i, stripe in stripes do
			stripe.Position = UDim2.fromScale(((i - 1) / STRIPES + stripeOffset) % 1, 0)
		end

		local stunned = elapsed < stunnedUntil
		if not stunned then
			local applied = pending * math.min(1, 14 * dt)
			pending -= applied
			position = math.min(1, position + applied - beltSpeed * dt)
			if position <= 0 then
				position = 0
				wipeout()
				ctx.setStatus(("%d fall%s"):format(falls, if falls == 1 then "" else "s"))
			else
				runner.Position = UDim2.fromScale(runnerX(position), BELT_Y + 0.01)
				runner.Rotation *= math.max(0, 1 - 10 * dt)
			end
		end

		-- Pace: presses in the last window vs the belt.
		while pressTimes[1] and pressTimes[1] < elapsed - PACE_WINDOW do
			table.remove(pressTimes, 1)
		end
		local runSpeed = #pressTimes / PACE_WINDOW * STRIDE
		local ratio = runSpeed / math.max(beltSpeed, 0.01)
		local fill = math.clamp(ratio / 2, 0, 1)
		paceFill.Size = UDim2.fromScale(fill, 1)
		local keepingUp = ratio >= 1
		paceFill.BackgroundColor3 = if keepingUp then UITheme.Colors.Success
			elseif ratio >= 0.7 then UITheme.Colors.Gold
			else UITheme.Colors.Danger
		meterStroke.Color = if keepingUp then UITheme.Colors.Success else BLACK

		dust.Position = UDim2.fromScale(runnerX(position) + 0.07, BELT_Y)
		dust.TextTransparency = if keepingUp and not stunned then 0.1 else 1

		local inGreen = not stunned and position >= GREEN_FROM
		greenZone.BackgroundTransparency = if inGreen then 0.3 else 0.65
		if elapsed >= GRACE and inGreen then
			greenTime += dt
		end
		if elapsed >= stunnedUntil then
			runner.Text = if position < DANGER_TO + 0.05 then "😱" else "🏃"
		end
	end
	if ctx.cancelled then
		return 0
	end

	local scored = math.max(DURATION - GRACE, 0.01)
	local score = math.clamp(greenTime / scored - FALL_PENALTY * falls, 0, 1)
	if score >= 0.6 then
		Sound.play("battleWin")
		ctx.flash(UITheme.Colors.Gold, 0.35)
		ctx.shake(8, 0.3)
		ctx.burst(runner.Position - UDim2.fromScale(0, 0.12), UITheme.Colors.Gold, 14)
		ctx.feedback("FINISH! 🏁", UITheme.Colors.Gold, UDim2.fromScale(0.5, 0.4), 46)
	else
		ctx.feedback("GASSED 🥵", UITheme.Colors.Danger, UDim2.fromScale(0.5, 0.4), 42)
	end
	ctx.wait(0.5)
	return score
end

return TreadmillSprint
