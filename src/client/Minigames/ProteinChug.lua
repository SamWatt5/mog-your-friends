-- gd_protein "Protein Chug": HOLD to chug a shaker into your GAINS gauge,
-- LET GO while the level sits in the green band. Past the top = BURP
-- (overflow, zero). 3 shakers; each one pours faster and the band shrinks.
-- One verb: hold, then let go.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local SHAKERS = 3
local FILL_SPEEDS = { 0.42, 0.55, 0.7 } -- gauge-heights per second while held
local ACCEL = 0.35 -- extra speed per second of holding (the chug speeds up)
local BAND_SIZES = { 0.2, 0.16, 0.13 }
local START_TIMEOUT = 3 -- seconds to start chugging before it counts as a miss
local REST_SECONDS = 0.55
local INTRO_SECONDS = 1.1
local GULP_EVERY = 0.36

local SUNSET_TOP = Color3.fromRGB(196, 86, 52)
local SUNSET_MID = Color3.fromRGB(96, 34, 72)
local SUNSET_LOW = Color3.fromRGB(20, 14, 28)
local SHAKE_COLOR = Color3.fromRGB(150, 98, 66) -- chocolate protein
local SHAKE_FOAM = Color3.fromRGB(228, 196, 160)
local BLACK = Color3.new(0, 0, 0)

local ProteinChug = {}

-- Gritty sunset gym backdrop shared look (sky gradient, low sun, concrete floor).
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

-- Big "how to play" card for the first second; fades on its own.
local function showIntro(ctx, text: string, sub: string)
	local card = Kit.new("Frame", {
		Name = "Intro",
		Size = UDim2.fromScale(0.86, 0.26),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.4),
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

local function holdWords(ctx): string
	if ctx.input == "touch" then
		return "Hold the screen  ·  let go in the GREEN"
	elseif ctx.input == "gamepad" then
		return "Hold Ⓐ  ·  let go in the GREEN"
	end
	return "Hold SPACE or click  ·  let go in the GREEN"
end

function ProteinChug.run(ctx): number
	local area = ctx.area
	backdrop(area, 0.84)

	-- Shaker (left): a bottle whose liquid drains as you chug -----------------
	local shaker = Kit.new("Frame", {
		Name = "Shaker",
		Size = UDim2.fromScale(0.2, 0.58),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.2, 0.84),
		BackgroundColor3 = Color3.fromRGB(60, 56, 72),
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 3,
		Parent = area,
	})
	Kit.corner(shaker, 14)
	Kit.stroke(shaker, UITheme.Colors.TextPrimary, 3, 0.1)
	local shakerLiquid = Kit.new("Frame", {
		Name = "Liquid",
		Size = UDim2.fromScale(1, 0.92),
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		BackgroundColor3 = SHAKE_COLOR,
		BorderSizePixel = 0,
		ZIndex = 4,
		Parent = shaker,
	})
	Kit.new("Frame", {
		Size = UDim2.new(1, 0, 0, 6),
		BackgroundColor3 = SHAKE_FOAM,
		BorderSizePixel = 0,
		ZIndex = 5,
		Parent = shakerLiquid,
	})
	local shakerCap = Kit.new("Frame", {
		Name = "Cap",
		Size = UDim2.fromScale(0.16, 0.07),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.2, 0.26),
		BackgroundColor3 = UITheme.Colors.Magenta,
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = area,
	})
	Kit.corner(shakerCap, 6)
	local shakerTag = Kit.label({
		Size = UDim2.fromScale(0.8, 0.3),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.55),
		Text = "🥤",
		TextScaled = true,
		ZIndex = 6,
		Parent = shaker,
	})
	local shakerCount = Kit.label({
		Size = UDim2.fromScale(0.3, 0.08),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.2, 0.86),
		Text = "SHAKER 1/3",
		TextScaled = true,
		TextColor3 = UITheme.Colors.Gold,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0,
		ZIndex = 6,
		Parent = area,
	})

	-- Face (middle): reacts to the chug -----------------------------------------
	local face = Kit.label({
		Name = "Face",
		Size = UDim2.fromScale(0.26, 0.3),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.55),
		Text = "😐",
		TextScaled = true,
		ZIndex = 4,
		Parent = area,
	})
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = face })
	local stream = Kit.new("Frame", {
		Name = "Stream",
		Size = UDim2.fromScale(0.16, 0.035),
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.3, 0.42),
		Rotation = 18,
		BackgroundColor3 = SHAKE_COLOR,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 3,
		Parent = area,
	})
	Kit.corner(stream, 6)

	-- Gauge (right): GAINS tube with the green band ------------------------------
	local gaugeTop, gaugeBottom = 0.14, 0.84
	local gauge = Kit.new("Frame", {
		Name = "Gauge",
		Size = UDim2.fromScale(0.16, gaugeBottom - gaugeTop),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.8, gaugeTop),
		BackgroundColor3 = Color3.fromRGB(24, 20, 32),
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 3,
		Parent = area,
	})
	Kit.corner(gauge, 12)
	local gaugeStroke = Kit.stroke(gauge, UITheme.Colors.TextPrimary, 4)
	local band = Kit.new("Frame", {
		Name = "Band",
		AnchorPoint = Vector2.new(0, 0.5),
		BackgroundColor3 = UITheme.Colors.Success,
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		ZIndex = 8,
		Parent = gauge,
	})
	local bandStroke = Kit.stroke(band, Color3.fromRGB(190, 255, 210), 3, 0.1)
	local bandGold = Kit.new("Frame", {
		Name = "Gold",
		Size = UDim2.new(1, 0, 0, 4),
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		BackgroundColor3 = UITheme.Colors.Gold,
		BorderSizePixel = 0,
		ZIndex = 9,
		Parent = band,
	})
	local level = Kit.new("Frame", {
		Name = "Level",
		Size = UDim2.fromScale(1, 0),
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		BackgroundColor3 = SHAKE_COLOR,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		ZIndex = 6,
		Parent = gauge,
	})
	Kit.new("Frame", {
		Size = UDim2.new(1, 0, 0, 5),
		BackgroundColor3 = SHAKE_FOAM,
		BorderSizePixel = 0,
		ZIndex = 7,
		Parent = level,
	})
	Kit.label({
		Size = UDim2.fromScale(0.3, 0.08),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.8, gaugeTop - 0.01),
		Text = "GAINS 💪",
		TextScaled = true,
		TextColor3 = UITheme.Colors.TextPrimary,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0,
		ZIndex = 6,
		Parent = area,
	})
	local maxStrip = Kit.new("Frame", {
		Name = "Max",
		Size = UDim2.fromScale(1, 0.07),
		BackgroundColor3 = UITheme.Colors.Danger,
		BorderSizePixel = 0,
		ZIndex = 9,
		Parent = gauge,
	})
	Kit.label({
		Size = UDim2.fromScale(1, 1),
		Text = "MAX",
		TextScaled = true,
		TextColor3 = UITheme.Colors.TextPrimary,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0,
		ZIndex = 10,
		Parent = maxStrip,
	})
	local bandArrow = Kit.label({
		Size = UDim2.fromScale(0.1, 0.09),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(0.71, 0.5),
		Text = "▶",
		TextScaled = true,
		TextColor3 = UITheme.Colors.Success,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0,
		ZIndex = 6,
		Parent = area,
	})

	local prompt = Kit.label({
		Size = UDim2.fromScale(0.94, 0.08),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.91),
		Text = "HOLD to chug · LET GO in the green",
		TextScaled = true,
		TextColor3 = UITheme.Colors.TextPrimary,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0.2,
		ZIndex = 6,
		Parent = area,
	})
	Kit.new("UITextSizeConstraint", { MaxTextSize = 24, Parent = prompt })

	showIntro(ctx, "HOLD to chug! 🥤", holdWords(ctx))

	local function gaugeY(fraction: number): number
		return gaugeBottom - (gaugeBottom - gaugeTop) * fraction
	end

	local total = 0
	local feedbackPos = UDim2.fromScale(0.46, 0.2)
	for round = 1, SHAKERS do
		if ctx.cancelled then
			break
		end
		ctx.setStatus(("SHAKER %d/%d"):format(round, SHAKERS))
		shakerCount.Text = ("SHAKER %d/%d"):format(round, SHAKERS)
		Kit.pop(shakerCount, 0.7)

		-- Fresh shaker, empty gauge, new band.
		local bandSize = BAND_SIZES[round]
		local bandCenter = ctx.rng:NextNumber(0.55, 0.88 - bandSize / 2)
		band.Size = UDim2.fromScale(1, bandSize)
		band.Position = UDim2.fromScale(0, 1 - bandCenter)
		bandArrow.Position = UDim2.fromScale(0.71, gaugeY(bandCenter))
		Kit.pop(band, 0.4)
		level.Size = UDim2.fromScale(1, 0)
		level.BackgroundColor3 = SHAKE_COLOR
		shakerLiquid.Size = UDim2.fromScale(1, 0.92)
		shaker.Rotation = 0
		face.Text = "😐"
		Kit.pop(shaker, 0.6)

		-- A held button from the last shaker doesn't count: wait for a release.
		while ctx.isHeld() and not ctx.cancelled do
			prompt.Text = "LET GO..."
			ctx.step()
		end
		prompt.Text = "HOLD to chug · LET GO in the green"

		local speed = FILL_SPEEDS[round]
		local fill = 0
		local waited = 0
		local holding = 0
		local gulpTimer = 0
		local started = false
		local outcome: string? = nil -- "release" | "overflow" | "timeout"
		local roundStart = os.clock()
		local roundBudget = START_TIMEOUT + 1 / speed + 0.5 -- for the timer bar only

		while not ctx.cancelled do
			local dt = math.min(ctx.step(), 0.1)
			local held = ctx.isHeld()
			ctx.setProgress(1 - ((round - 1) + math.min((os.clock() - roundStart) / roundBudget, 1)) / SHAKERS)

			if held then
				if not started then
					started = true
					Sound.play("pop")
				end
				holding += dt
				fill += (speed + ACCEL * holding) * dt
				gulpTimer += dt
				if gulpTimer >= GULP_EVERY then
					gulpTimer = 0
					Sound.play("click")
					ctx.feedback(
						if ctx.rng:NextInteger(1, 3) == 1 then "GLUG" else "GULP",
						SHAKE_FOAM,
						UDim2.fromScale(if math.floor(holding / GULP_EVERY) % 2 == 0 then 0.42 else 0.58, 0.36),
						22
					)
					Kit.pop(face, 0.88)
				end
				shaker.Rotation = -20 + math.sin(os.clock() * 30) * 3
				shakerCap.Visible = false
				stream.Visible = true
				face.Text = if fill > bandCenter + bandSize / 2 then "😵" elseif fill > 0.4 then "😤" else "😋"
				shakerLiquid.Size = UDim2.fromScale(1, math.max(0.92 * (1 - fill), 0))
				if fill >= 1 then
					outcome = "overflow"
					break
				end
			else
				shaker.Rotation = 0
				stream.Visible = false
				if started then
					outcome = "release"
					break
				end
				waited += dt
				if waited >= START_TIMEOUT then
					outcome = "timeout"
					break
				end
			end

			level.Size = UDim2.fromScale(1, math.min(fill, 1))
			local inBand = math.abs(fill - bandCenter) <= bandSize / 2
			gaugeStroke.Color = if inBand then UITheme.Colors.Success elseif fill > bandCenter then UITheme.Colors.Danger else UITheme.Colors.TextPrimary
			gaugeStroke.Thickness = if inBand then 7 else 4
			bandStroke.Transparency = if inBand then 0 else 0.1
			band.BackgroundTransparency = if inBand then 0.15 else 0.45
			bandGold.BackgroundColor3 = if inBand then Color3.new(1, 1, 1) else UITheme.Colors.Gold
		end
		shaker.Rotation = 0
		shakerCap.Visible = true
		stream.Visible = false
		gaugeStroke.Thickness = 4
		gaugeStroke.Color = UITheme.Colors.TextPrimary
		if ctx.cancelled then
			break
		end

		local value = 0
		local markerPos = UDim2.fromScale(0.8, gaugeY(math.min(fill, 1)))
		if outcome == "overflow" then
			level.Size = UDim2.fromScale(1, 1)
			level.BackgroundColor3 = Color3.fromRGB(150, 200, 90)
			face.Text = "🤢"
			Sound.play("error")
			ctx.shake(14, 0.4)
			ctx.flash(Color3.fromRGB(150, 220, 90), 0.4)
			ctx.burst(UDim2.fromScale(0.8, gaugeTop), SHAKE_FOAM, 16)
			ctx.feedback("BURP! 🤮", Color3.fromRGB(170, 240, 100), feedbackPos, 46)
		elseif outcome == "timeout" then
			face.Text = "😴"
			Sound.play("error")
			ctx.shake(5, 0.2)
			ctx.feedback("TOO SLOW", UITheme.Colors.Danger, feedbackPos, 34)
		else
			local distance = math.abs(fill - bandCenter)
			if distance <= bandSize * 0.2 then
				value = 1
				face.Text = "😎"
				Sound.play("reward")
				ctx.flash(UITheme.Colors.Gold, 0.3)
				ctx.shake(6, 0.2)
				ctx.burst(markerPos, UITheme.Colors.Gold, 14)
				ctx.feedback("PERFECT CHUG!", UITheme.Colors.Gold, feedbackPos, 38)
			elseif distance <= bandSize / 2 then
				value = 0.75
				face.Text = "💪"
				Sound.play("coin")
				ctx.burst(markerPos, UITheme.Colors.Success, 10)
				ctx.feedback("GAINS!", UITheme.Colors.Success, feedbackPos, 36)
			elseif fill < bandCenter then
				-- Partial credit for getting close from below.
				value = math.clamp(0.4 - (bandCenter - bandSize / 2 - fill) * 2, 0, 0.4)
				face.Text = "😕"
				Sound.play("error")
				ctx.feedback("WEAK SIP", UITheme.Colors.Danger, feedbackPos, 34)
			else
				value = 0.2
				face.Text = "🥴"
				Sound.play("error")
				ctx.shake(6, 0.2)
				ctx.feedback("TOO MUCH", UITheme.Colors.Danger, feedbackPos, 34)
			end
		end
		Kit.pop(face, 0.6)
		total += value
		shakerTag.Text = if value >= 0.75 then "✅" elseif value > 0 then "🥤" else "❌"

		if not ctx.wait(REST_SECONDS) then
			break
		end
		shakerTag.Text = "🥤"
	end

	return total / SHAKERS
end

return ProteinChug
