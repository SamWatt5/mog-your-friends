-- gd_punch "Bag Combo": a heavy bag swings side to side. The target on it
-- GLOWS while the bag passes through the middle - PUNCH right then. Each
-- clean hit grows the combo and the bag swings faster; 8 hits = K.O.
-- Punching while it's dark is a whiff (breaks the combo). One verb: punch.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local TIME_LIMIT = 8
local INTRO_SECONDS = 1.1
local HITS_FOR_KO = 8
local SWING_AMPLITUDE = 0.25 -- of the area width, from the middle
local PERIOD_START = 1.6 -- seconds per full swing
local PERIOD_END = 1.05 -- at max combo
local LIT_RANGE = 0.075 -- bag centre this close to the middle = glowing
local HIT_RANGE = 0.095 -- a little slack beyond the glow
local PERFECT_RANGE = 0.035
local WHIFF_PENALTY = 0.3 -- in hit-values

local BAG_TOP = 0.16
local BAG_WIDTH = 0.2
local BAG_HEIGHT = 0.52

local SUNSET_TOP = Color3.fromRGB(196, 86, 52)
local SUNSET_MID = Color3.fromRGB(96, 34, 72)
local SUNSET_LOW = Color3.fromRGB(20, 14, 28)
local BAG_COLOR = Color3.fromRGB(150, 36, 44)
local BLACK = Color3.new(0, 0, 0)
local WHITE = Color3.new(1, 1, 1)

local IMPACT_WORDS = { "POW!", "BAM!", "WHAM!", "SMACK!", "BOOM!", "CRACK!" }

local BagCombo = {}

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
		Position = UDim2.fromScale(0.5, 0.5),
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

function BagCombo.run(ctx): number
	local area = ctx.area
	backdrop(area, 0.86)

	-- Hit zone strip in the middle ------------------------------------------------
	local zone = Kit.new("Frame", {
		Name = "HitZone",
		Size = UDim2.fromScale(BAG_WIDTH + LIT_RANGE * 2, 0.8),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.08),
		BackgroundColor3 = UITheme.Colors.Gold,
		BackgroundTransparency = 0.88,
		BorderSizePixel = 0,
		ZIndex = 2,
		Parent = area,
	})
	Kit.corner(zone, 12)
	local zoneStroke = Kit.stroke(zone, UITheme.Colors.Gold, 2, 0.55)
	Kit.label({
		Size = UDim2.fromScale(0.3, 0.06),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.88),
		Text = "▲ HIT ZONE ▲",
		TextScaled = true,
		TextColor3 = UITheme.Colors.Gold,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0,
		ZIndex = 3,
		Parent = area,
	})

	-- Ceiling mount + chain --------------------------------------------------------
	local mount = Kit.new("Frame", {
		Size = UDim2.fromScale(0.14, 0.03),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		BackgroundColor3 = Color3.fromRGB(60, 56, 70),
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = area,
	})
	Kit.corner(mount, 4)
	local chain = Kit.new("Frame", {
		Name = "Chain",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = Color3.fromRGB(170, 170, 184),
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = area,
	})

	-- The bag ------------------------------------------------------------------------
	local bag = Kit.new("Frame", {
		Name = "Bag",
		Size = UDim2.fromScale(BAG_WIDTH, BAG_HEIGHT),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, BAG_TOP),
		BackgroundColor3 = BAG_COLOR,
		BorderSizePixel = 0,
		ZIndex = 4,
		Parent = area,
	})
	Kit.corner(bag, 22)
	Kit.stroke(bag, BLACK, 3, 0.1)
	Kit.new("UIGradient", {
		Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(120, 110, 110)),
		Rotation = 0,
		Parent = bag,
	})
	for _, y in { 0.12, 0.88 } do -- straps
		Kit.new("Frame", {
			Size = UDim2.fromScale(1, 0.05),
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0, y),
			BackgroundColor3 = Color3.fromRGB(40, 30, 34),
			BorderSizePixel = 0,
			ZIndex = 5,
			Parent = bag,
		})
	end

	local target = Kit.new("Frame", {
		Name = "Target",
		Size = UDim2.fromScale(0.7, 0.7),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = Color3.fromRGB(90, 80, 90),
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		ZIndex = 6,
		Parent = bag,
	})
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 1, DominantAxis = Enum.DominantAxis.Width, Parent = target })
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = target })
	local targetStroke = Kit.stroke(target, WHITE, 3, 0.5)
	local bullseye = Kit.new("Frame", {
		Size = UDim2.fromScale(0.4, 0.4),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = Color3.fromRGB(60, 50, 60),
		BorderSizePixel = 0,
		ZIndex = 7,
		Parent = target,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = bullseye })

	-- Gloves --------------------------------------------------------------------------
	local gloveHome = { UDim2.fromScale(0.16, 0.8), UDim2.fromScale(0.84, 0.8) }
	local gloves = {}
	for i, home in gloveHome do
		local glove = Kit.label({
			Name = "Glove" .. i,
			Size = UDim2.fromScale(0.2, 0.22),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = home,
			Rotation = if i == 1 then -20 else 20,
			Text = "🥊",
			TextScaled = true,
			ZIndex = 9,
			Parent = area,
		})
		Kit.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = glove })
		gloves[i] = glove
	end

	-- Combo counter ----------------------------------------------------------------------
	local comboLabel = Kit.label({
		Size = UDim2.fromScale(0.3, 0.1),
		AnchorPoint = Vector2.new(0, 0),
		Position = UDim2.fromScale(0.03, 0.04),
		Text = "",
		TextScaled = true,
		TextColor3 = UITheme.Colors.Gold,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 10,
		Parent = area,
	})
	local hitsLabel = Kit.label({
		Size = UDim2.fromScale(0.3, 0.07),
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.97, 0.05),
		Text = ("🥊 0/%d"):format(HITS_FOR_KO),
		TextScaled = true,
		TextColor3 = UITheme.Colors.TextPrimary,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 10,
		Parent = area,
	})
	local prompt = Kit.label({
		Size = UDim2.fromScale(0.9, 0.06),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.935),
		Text = ("%s when the target GLOWS"):format(ctx.pressWord),
		TextScaled = true,
		TextColor3 = UITheme.Colors.TextPrimary,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0.2,
		ZIndex = 10,
		Parent = area,
	})
	Kit.new("UITextSizeConstraint", { MaxTextSize = 20, Parent = prompt })

	showIntro(ctx, "PUNCH when it GLOWS! 🥊", ("%s as the bag swings through the middle"):format(ctx.pressWord))

	-- State --------------------------------------------------------------------------------
	local phase = math.pi / 2 -- start at the right edge, swinging in
	local bagX = 0.5
	local recoil = 0 -- extra tilt after a hit, decays
	local hits = 0
	local total = 0
	local whiffs = 0
	local combo = 0
	local bestCombo = 0
	local crossing = 0 -- increments every time the bag enters the zone
	local hitCrossing = -1 -- crossing that's already been punched
	local inZone = false
	local nextGlove = 1
	local elapsed = 0

	local function throwGlove(): GuiObject
		local glove = gloves[nextGlove]
		local home = gloveHome[nextGlove]
		nextGlove = 3 - nextGlove
		local strike = TweenService:Create(glove, TweenInfo.new(0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = UDim2.fromScale(bagX + (home.X.Scale - 0.5) * 0.25, 0.48),
		})
		strike:Play()
		strike.Completed:Connect(function()
			TweenService:Create(glove, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
				Position = home,
			}):Play()
		end)
		return glove
	end

	local function setCombo(value: number)
		combo = value
		bestCombo = math.max(bestCombo, combo)
		comboLabel.Text = if combo >= 2 then ("COMBO x%d"):format(combo) else ""
		if combo >= 2 then
			Kit.pop(comboLabel, 0.6)
		end
		ctx.setStatus(("COMBO %d"):format(combo))
	end

	ctx.onPress(function()
		if ctx.cancelled or hits >= HITS_FOR_KO then
			return
		end
		throwGlove()
		local offset = math.abs(bagX - 0.5)
		local targetPos = target.AbsolutePosition + target.AbsoluteSize / 2 - area.AbsolutePosition
		local view = area.AbsoluteSize
		local burstAt = UDim2.fromScale(targetPos.X / math.max(view.X, 1), targetPos.Y / math.max(view.Y, 1))
		if offset <= HIT_RANGE and hitCrossing ~= crossing then
			hitCrossing = crossing
			hits += 1
			local perfect = offset <= PERFECT_RANGE
			local value = if perfect then 1 else 0.75
			total += value
			setCombo(combo + 1)
			hitsLabel.Text = ("🥊 %d/%d"):format(hits, HITS_FOR_KO)
			Kit.pop(hitsLabel, 0.7)

			recoil += (if phase % (2 * math.pi) < math.pi then -1 else 1) * 8
			Kit.pop(bag, 1.18)
			ctx.shake(7 + math.min(combo, 8), 0.22)
			ctx.flash(WHITE, if perfect then 0.4 else 0.2)
			ctx.burst(burstAt, if perfect then UITheme.Colors.Gold else WHITE, if perfect then 14 else 8)
			Sound.play(if perfect then "reward" else "pop")
			local word = IMPACT_WORDS[ctx.rng:NextInteger(1, #IMPACT_WORDS)]
			ctx.feedback(
				if perfect then ("PERFECT %s"):format(word) else word,
				if perfect then UITheme.Colors.Gold else UITheme.Colors.TextPrimary,
				UDim2.fromScale(0.5, 0.2),
				if perfect then 40 else 34
			)
			-- Move the target to a fresh spot on the bag.
			target.Position = UDim2.fromScale(0.5, ctx.rng:NextNumber(0.3, 0.7))
			Kit.pop(target, 0.5)
		else
			whiffs += 1
			if combo > 0 then
				ctx.feedback("COMBO BROKEN", UITheme.Colors.Danger, UDim2.fromScale(0.5, 0.2), 28)
			else
				ctx.feedback("WHIFF", UITheme.Colors.Danger, UDim2.fromScale(0.5, 0.2), 28)
			end
			setCombo(0)
			Sound.play("error")
			ctx.shake(3, 0.12)
		end
	end)

	setCombo(0)
	target.Position = UDim2.fromScale(0.5, ctx.rng:NextNumber(0.3, 0.7))
	while not ctx.cancelled do
		local dt = math.min(ctx.step(), 0.1)
		elapsed += dt
		if elapsed >= TIME_LIMIT or hits >= HITS_FOR_KO then
			break
		end
		ctx.setProgress(1 - elapsed / TIME_LIMIT)

		local speedUp = math.min(hits / (HITS_FOR_KO - 1), 1)
		local period = PERIOD_START + (PERIOD_END - PERIOD_START) * speedUp
		phase += dt * 2 * math.pi / period
		bagX = 0.5 + SWING_AMPLITUDE * math.sin(phase)
		recoil *= math.max(0, 1 - 6 * dt)

		local offset = math.abs(bagX - 0.5)
		local nowInZone = offset <= HIT_RANGE
		if nowInZone and not inZone then
			crossing += 1
		elseif inZone and not nowInZone and hitCrossing ~= crossing and combo > 0 then
			-- Let it swing through without punching: the combo drops.
			setCombo(0)
			ctx.feedback("TOO SLOW", UITheme.Colors.Danger, UDim2.fromScale(0.5, 0.2), 26)
		end
		inZone = nowInZone

		local lit = offset <= LIT_RANGE and hitCrossing ~= crossing
		target.BackgroundColor3 = if lit then UITheme.Colors.Gold else Color3.fromRGB(90, 80, 90)
		target.BackgroundTransparency = if lit then 0 else 0.3
		bullseye.BackgroundColor3 = if lit then WHITE else Color3.fromRGB(60, 50, 60)
		targetStroke.Color = if lit then WHITE else Color3.fromRGB(180, 170, 180)
		targetStroke.Thickness = if lit then 6 + math.sin(elapsed * 40) * 2 else 3
		targetStroke.Transparency = if lit then 0 else 0.5
		zone.BackgroundTransparency = if lit then 0.7 else 0.88
		zoneStroke.Transparency = if lit then 0 else 0.55

		-- Pendulum: bag leans with the swing, chain follows the top of the bag.
		local swingAngle = (bagX - 0.5) * -40
		bag.Position = UDim2.fromScale(bagX, BAG_TOP)
		bag.Rotation = swingAngle * 0.4 + recoil
		local view = area.AbsoluteSize
		local topPx = Vector2.new(bagX * view.X, BAG_TOP * view.Y + 6)
		local pivotPx = Vector2.new(0.5 * view.X, 0.02 * view.Y)
		local delta = topPx - pivotPx
		local mid = (topPx + pivotPx) / 2
		chain.Size = UDim2.fromOffset(5, math.max(delta.Magnitude, 1))
		chain.Position = UDim2.fromOffset(mid.X, mid.Y)
		chain.Rotation = -math.deg(math.atan2(delta.X, delta.Y))
	end
	if ctx.cancelled then
		return 0
	end

	local score = math.clamp((total - whiffs * WHIFF_PENALTY) / HITS_FOR_KO, 0, 1)
	local ko = score >= 0.6
	if ko then
		Sound.play("battleWin")
		ctx.shake(16, 0.45)
		ctx.flash(UITheme.Colors.Gold, 0.5)
		ctx.burst(UDim2.fromScale(0.5, 0.45), UITheme.Colors.Gold, 18)
		TweenService:Create(bag, TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Rotation = if bagX >= 0.5 then 35 else -35,
		}):Play()
	else
		Sound.play("notify")
	end
	local banner = Kit.label({
		Size = UDim2.fromScale(0.8, 0.24),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Rotation = -6,
		Text = if ko then "K.O.!" elseif hits >= HITS_FOR_KO then "SLOPPY K.O." else "TIME!",
		TextScaled = true,
		TextColor3 = if ko then UITheme.Colors.Gold else UITheme.Colors.TextPrimary,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0,
		ZIndex = 20,
		Parent = area,
	})
	Kit.new("UITextSizeConstraint", { MaxTextSize = 90, Parent = banner })
	Kit.pop(banner, 2)
	ctx.wait(0.6)
	return score
end

return BagCombo
