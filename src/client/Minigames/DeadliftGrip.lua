-- gd_deadlift "Deadlift Grip": the bar rises on its own while it stays
-- LEVEL, but it keeps tipping to one side. TAP to push the sagging end
-- back up (a ⬆️ arrow sits over the low end). Tap too much and you
-- overshoot to the other side, and tapping a bar that's already level
-- makes it wobble (so spamming doesn't work). Keep the tilt in the green until the bar
-- reaches LOCKOUT. One verb: tap to level.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local TIME_LIMIT = 8
local INTRO_SECONDS = 1.1
local MAX_TILT = 35 -- degrees, the bar can't tip further
local SAFE_TILT = 12 -- degrees, the green zone
local DAMPING = 2.5 -- per second, keeps it from swinging forever
local INSTABILITY = 2.5 -- tilt feeds itself: the further it leans, the faster it goes
local PUSH_BASE = 38 -- deg/s^2 drift, grows as the bar gets higher
local PUSH_GROWTH = 30
local TAP_IMPULSE = 38 -- deg/s toward level per tap (~15 degrees of correction)
local RISE_SPEED = 0.25 -- lift fraction per second while level (~4 s to lock out)
local SLIP_SPEED = 0.08 -- lost per second while out of the green
local CALM_SECONDS = 0.9 -- no drift while the intro is up
local LEVEL_TILT = 5 -- tapping a bar that's already this level makes it wobble
local WOBBLE_KICK = 60 -- deg/s, random direction
local WOBBLE_LIFT_LOSS = 0.07 -- the bar sinks a bit too

local BAR_LOW_Y = 0.74
local BAR_HIGH_Y = 0.3
local LOCKOUT_Y = 0.26
local BAR_WIDTH = 0.72

local SUNSET_TOP = Color3.fromRGB(196, 86, 52)
local SUNSET_MID = Color3.fromRGB(96, 34, 72)
local SUNSET_LOW = Color3.fromRGB(20, 14, 28)
local PLATE = Color3.fromRGB(190, 40, 52)
local STEEL = Color3.fromRGB(200, 204, 214)
local BLACK = Color3.new(0, 0, 0)

local DeadliftGrip = {}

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

function DeadliftGrip.run(ctx): number
	local area = ctx.area
	backdrop(area, 0.84)

	-- Rack posts + lockout line ---------------------------------------------------
	for _, x in { 0.1, 0.9 } do
		local post = Kit.new("Frame", {
			Size = UDim2.new(0, 8, 0.62, 0),
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(x, 0.84),
			BackgroundColor3 = Color3.fromRGB(70, 64, 82),
			BorderSizePixel = 0,
			ZIndex = 2,
			Parent = area,
		})
		Kit.corner(post, 4)
	end
	local lockLine = Kit.new("Frame", {
		Name = "Lockout",
		Size = UDim2.new(0.8, 0, 0, 4),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, LOCKOUT_Y - 0.06),
		BackgroundColor3 = UITheme.Colors.Gold,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		ZIndex = 2,
		Parent = area,
	})
	Kit.label({
		Size = UDim2.fromScale(0.4, 0.07),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, LOCKOUT_Y - 0.065),
		Text = "🔒 LOCKOUT",
		TextScaled = true,
		TextColor3 = UITheme.Colors.Gold,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0,
		ZIndex = 3,
		Parent = area,
	})

	-- Lifter face (under the middle of the bar) -----------------------------------
	local face = Kit.label({
		Name = "Face",
		Size = UDim2.fromScale(0.16, 0.18),
		AnchorPoint = Vector2.new(0.5, 0),
		Text = "😤",
		TextScaled = true,
		ZIndex = 3,
		Parent = area,
	})
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = face })

	-- The bar (rotates with the tilt) ---------------------------------------------
	local bar = Kit.new("Frame", {
		Name = "Bar",
		Size = UDim2.fromScale(BAR_WIDTH, 0.2),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, BAR_LOW_Y),
		BackgroundTransparency = 1,
		ZIndex = 4,
		Parent = area,
	})
	local rod = Kit.new("Frame", {
		Size = UDim2.fromScale(1, 0.12),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = STEEL,
		BorderSizePixel = 0,
		ZIndex = 4,
		Parent = bar,
	})
	Kit.corner(rod, 4)
	local rodStroke = Kit.stroke(rod, BLACK, 2, 0.3)
	for _, side in { 0, 1 } do
		for i, inset in { 0.04, 0.115 } do
			local plate = Kit.new("Frame", {
				Size = UDim2.fromScale(0.065, if i == 1 then 1 else 0.8),
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(if side == 0 then inset else 1 - inset, 0.5),
				BackgroundColor3 = if i == 1 then PLATE else Color3.fromRGB(40, 40, 48),
				BorderSizePixel = 0,
				ZIndex = 5,
				Parent = bar,
			})
			Kit.corner(plate, 6)
			Kit.stroke(plate, BLACK, 2, 0.2)
		end
	end
	for _, x in { 0.42, 0.58 } do -- hands
		Kit.label({
			Size = UDim2.fromScale(0.09, 0.7),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(x, 0.5),
			Text = "✊",
			TextScaled = true,
			ZIndex = 6,
			Parent = bar,
		})
	end

	-- Arrow over the low end: "tap pushes this side up" ---------------------------
	local arrow = Kit.label({
		Name = "Arrow",
		Size = UDim2.fromScale(0.14, 0.16),
		AnchorPoint = Vector2.new(0.5, 1),
		Text = "⬆️",
		TextScaled = true,
		ZIndex = 8,
		Parent = area,
	})
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = arrow })

	-- Tilt meter along the bottom ------------------------------------------------
	local meter = Kit.new("Frame", {
		Name = "TiltMeter",
		Size = UDim2.fromScale(0.64, 0.06),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.905),
		BackgroundColor3 = UITheme.Colors.DangerDim,
		BorderSizePixel = 0,
		ZIndex = 4,
		Parent = area,
	})
	Kit.corner(meter, 8)
	local meterStroke = Kit.stroke(meter, BLACK, 3, 0.1)
	local safeShare = SAFE_TILT / MAX_TILT
	local safe = Kit.new("Frame", {
		Size = UDim2.fromScale(safeShare, 1),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		BackgroundColor3 = UITheme.Colors.Success,
		BorderSizePixel = 0,
		ZIndex = 5,
		Parent = meter,
	})
	Kit.corner(safe, 6)
	local needle = Kit.new("Frame", {
		Size = UDim2.new(0, 6, 1.6, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = UITheme.Colors.TextPrimary,
		BorderSizePixel = 0,
		ZIndex = 6,
		Parent = meter,
	})
	Kit.stroke(needle, BLACK, 2)
	Kit.label({
		Size = UDim2.fromScale(0.16, 0.06),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(0.17, 0.905),
		Text = "TILT",
		TextScaled = true,
		TextColor3 = UITheme.Colors.TextPrimary,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0,
		ZIndex = 6,
		Parent = area,
	})
	local liftLabel = Kit.label({
		Size = UDim2.fromScale(0.16, 0.06),
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.83, 0.905),
		Text = "0%",
		TextScaled = true,
		TextColor3 = UITheme.Colors.Gold,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0,
		ZIndex = 6,
		Parent = area,
	})
	local prompt = Kit.label({
		Size = UDim2.fromScale(0.9, 0.06),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.94),
		Text = ("%s when ⬆️ shows · keep it GREEN"):format(ctx.pressWord),
		TextScaled = true,
		TextColor3 = UITheme.Colors.TextPrimary,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0.2,
		ZIndex = 6,
		Parent = area,
	})
	Kit.new("UITextSizeConstraint", { MaxTextSize = 20, Parent = prompt })

	showIntro(ctx, "TAP to keep it LEVEL! 🏋️", ("%s when the ⬆️ shows · stay in the GREEN"):format(ctx.pressWord))

	-- Simulation --------------------------------------------------------------------
	local tilt = ctx.rng:NextNumber(-3, 3)
	local spin = 0
	local side = if ctx.rng:NextNumber() < 0.5 then -1 else 1
	local nextFlip = ctx.rng:NextNumber(1.4, 2)
	local lift = 0
	local elapsed = 0
	local safeTime = 0
	local wasSafe = true
	local slipCooldown = 0

	ctx.onPress(function()
		if ctx.cancelled then
			return
		end
		if math.abs(tilt) <= LEVEL_TILT then
			-- Already level: yanking it anyway makes the bar wobble.
			spin += (if ctx.rng:NextNumber() < 0.5 then -1 else 1) * WOBBLE_KICK
			lift = math.max(0, lift - WOBBLE_LIFT_LOSS)
			Sound.play("error")
			ctx.shake(4, 0.12)
			ctx.feedback("WOBBLE! wait for ⬆️", UITheme.Colors.Danger, UDim2.fromScale(0.5, 0.14), 26)
			return
		end
		local direction = if tilt > 0 then -1 else 1
		spin += direction * TAP_IMPULSE
		Sound.play("click")
		Kit.pop(arrow, 0.6)
		Kit.pop(face, 0.85)
		ctx.shake(2, 0.08)
	end)

	ctx.setStatus("LIFT 0%")
	local locked = false
	while not ctx.cancelled do
		local dt = math.min(ctx.step(), 0.1)
		elapsed += dt
		if elapsed >= TIME_LIMIT then
			break
		end
		ctx.setProgress(1 - elapsed / TIME_LIMIT)

		-- Drift: a sideways push that flips every second or so, plus the bar's
		-- own lean feeding itself. Calm while the "how to play" card is up.
		nextFlip -= dt
		if nextFlip <= 0 then
			side = -side
			nextFlip = ctx.rng:NextNumber(1.3, 2.2)
		end
		local calm = math.clamp((elapsed - CALM_SECONDS * 0.5) / CALM_SECONDS, 0, 1)
		local push = (PUSH_BASE + PUSH_GROWTH * lift) * side * calm
		spin += (push + tilt * INSTABILITY) * dt
		spin *= math.max(0, 1 - DAMPING * dt)
		tilt += spin * dt
		if math.abs(tilt) >= MAX_TILT then
			tilt = math.sign(tilt) * MAX_TILT
			spin = 0
		end

		local isSafe = math.abs(tilt) <= SAFE_TILT
		if isSafe then
			safeTime += dt
			lift = math.min(1, lift + RISE_SPEED * dt)
		else
			lift = math.max(0, lift - SLIP_SPEED * dt)
		end
		slipCooldown -= dt
		if wasSafe and not isSafe and slipCooldown <= 0 then
			slipCooldown = 0.8
			Sound.play("error")
			ctx.shake(5, 0.15)
			ctx.feedback("SLIPPING!", UITheme.Colors.Danger, UDim2.fromScale(0.5, 0.14), 30)
		end
		wasSafe = isSafe

		-- Visuals
		local barY = BAR_LOW_Y + (BAR_HIGH_Y - BAR_LOW_Y) * lift
		bar.Position = UDim2.fromScale(0.5, barY)
		bar.Rotation = tilt
		rodStroke.Color = if isSafe then BLACK else UITheme.Colors.Danger
		face.Position = UDim2.fromScale(0.5, barY + 0.05)
		face.Text = if not isSafe then "😫" elseif lift > 0.7 then "😤" else "😠"
		needle.Position = UDim2.fromScale(0.5 + 0.5 * tilt / MAX_TILT, 0.5)
		needle.BackgroundColor3 = if isSafe then UITheme.Colors.TextPrimary else UITheme.Colors.Danger
		meterStroke.Color = if isSafe then BLACK else UITheme.Colors.Danger

		local view = area.AbsoluteSize
		local halfPx = BAR_WIDTH * view.X * 0.42
		local lowSide = if tilt >= 0 then 1 else -1
		local radians = math.rad(tilt)
		local endX = 0.5 + (lowSide * math.cos(radians) * halfPx) / math.max(view.X, 1)
		local endY = barY + (lowSide * math.sin(radians) * halfPx) / math.max(view.Y, 1)
		arrow.Position = UDim2.fromScale(endX, endY - 0.07)
		local urgency = math.abs(tilt) / SAFE_TILT
		arrow.Visible = math.abs(tilt) > LEVEL_TILT
		arrow.Rotation = math.sin(elapsed * 20) * (if isSafe then 0 else 8)
		arrow.TextTransparency = if urgency > 0.5 then 0 else 0.5

		local percent = math.floor(lift * 100)
		liftLabel.Text = ("%d%%"):format(percent)
		ctx.setStatus(("LIFT %d%%"):format(percent))

		if lift >= 1 then
			locked = true
			break
		end
	end
	if ctx.cancelled then
		return 0
	end

	local safeRatio = safeTime / math.max(elapsed, 0.01)
	arrow.Visible = false
	if locked then
		bar.Rotation = 0
		face.Text = "😎"
		lockLine.BackgroundColor3 = Color3.new(1, 1, 1)
		Sound.play("reward")
		ctx.flash(UITheme.Colors.Gold, 0.4)
		ctx.shake(10, 0.35)
		ctx.burst(UDim2.fromScale(0.5, BAR_HIGH_Y), UITheme.Colors.Gold, 16)
		ctx.feedback("LOCKED OUT! 🔒", UITheme.Colors.Gold, UDim2.fromScale(0.5, 0.5), 44)
		ctx.wait(0.5)
		return math.clamp(0.5 + 0.5 * safeRatio, 0, 1)
	end
	face.Text = "💀"
	Sound.play("error")
	ctx.shake(12, 0.35)
	ctx.flash(UITheme.Colors.Danger, 0.3)
	TweenService:Create(bar, TweenInfo.new(0.35, Enum.EasingStyle.Bounce, Enum.EasingDirection.Out), {
		Position = UDim2.fromScale(0.5, BAR_LOW_Y),
	}):Play()
	ctx.feedback("DROPPED IT", UITheme.Colors.Danger, UDim2.fromScale(0.5, 0.5), 40)
	ctx.wait(0.5)
	return math.clamp(0.3 * lift, 0, 0.3)
end

return DeadliftGrip
