-- gym "PR Attempt": a needle sweeps a power meter; press while it's in the
-- green zone to lift. 4 reps; each rep the zone shrinks and the needle
-- speeds up. The gold center of the zone is a Perfect rep.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local REPS = 4
local ZONE_WIDTHS = { 0.3, 0.24, 0.18, 0.13 }
local NEEDLE_SPEEDS = { 0.85, 1.1, 1.4, 1.75 } -- meter-widths per second
local GOLD_SHARE = 0.3 -- gold sweet spot width as a share of the green zone
local REP_TIMEOUT = 3.2
local REST_SECONDS = 0.5
local START_WEIGHT = 225
local WEIGHT_STEP = 20

local PRAttempt = {}

function PRAttempt.run(ctx): number
	local area = ctx.area

	local barbellHome = UDim2.fromScale(0.5, 0.3)
	local barbell = Kit.icon({
		Name = "Barbell",
		Size = UDim2.fromScale(0.62, 0.36),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = barbellHome,
		TextScaled = true,
		Parent = area,
	}, ctx.art("barbell"), "🏋️")
	local weightLabel = Kit.label({
		Size = UDim2.fromScale(0.5, 0.1),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.55),
		Text = ("%d LB"):format(START_WEIGHT),
		TextScaled = true,
		TextStrokeTransparency = 0.3,
		Parent = area,
	}, UITheme.Tags.Title)

	local meter = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Meter",
		Size = UDim2.fromScale(0.9, 0.13),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.76),
		BackgroundColor3 = UITheme.Colors.BackgroundLight,
		ClipsDescendants = false,
		Parent = area,
	})
	Kit.corner(meter, 10)
	Kit.stroke(meter, UITheme.Colors.Violet, 3, 0.2)
	Kit.new("UIGradient", {
		Color = ColorSequence.new(Color3.fromRGB(120, 120, 140), Color3.fromRGB(255, 255, 255)),
		Rotation = 90,
		Parent = meter,
	})

	local zone = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Zone",
		AnchorPoint = Vector2.new(0.5, 0),
		BackgroundColor3 = UITheme.Colors.Success,
		ZIndex = 2,
		Parent = meter,
	})
	Kit.corner(zone, 6)
	local gold = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Gold",
		Size = UDim2.fromScale(GOLD_SHARE, 1),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		BackgroundColor3 = UITheme.Colors.Gold,
		ZIndex = 3,
		Parent = zone,
	})
	Kit.corner(gold, 4)

	local needle = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Needle",
		Size = UDim2.new(0, 6, 1.5, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = UITheme.Colors.TextPrimary,
		ZIndex = 5,
		Parent = meter,
	})
	Kit.stroke(needle, Color3.new(0, 0, 0), 2)
	Kit.label({
		Size = UDim2.fromOffset(30, 24),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0),
		Text = "▼",
		TextSize = 22,
		ZIndex = 5,
		Parent = needle,
	})
	Kit.label({
		Size = UDim2.fromScale(0.9, 0.07),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.88),
		Text = ("%s when the needle is in the green"):format(ctx.pressWord),
		TextScaled = true,
		Parent = area,
	}, UITheme.Tags.SubtleLabel)

	local pressed = false
	local waiting = false
	ctx.onPress(function()
		if waiting then
			pressed = true
		end
	end)

	local function lift(success: boolean)
		local offset = if success then UDim2.fromScale(0, -0.14) else UDim2.fromScale(0, 0.05)
		local up = TweenService:Create(barbell, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = barbellHome + offset,
		})
		up:Play()
		up.Completed:Connect(function()
			TweenService:Create(barbell, TweenInfo.new(0.3, Enum.EasingStyle.Bounce, Enum.EasingDirection.Out), {
				Position = barbellHome,
			}):Play()
		end)
	end

	local total = 0
	local weight = START_WEIGHT
	for rep = 1, REPS do
		if ctx.cancelled then
			break
		end
		local zoneWidth = ZONE_WIDTHS[rep]
		local speed = NEEDLE_SPEEDS[rep]
		local zoneCenter = ctx.rng:NextNumber(math.max(0.4, zoneWidth / 2 + 0.02), 0.98 - zoneWidth / 2)
		zone.Size = UDim2.fromScale(zoneWidth, 1)
		zone.Position = UDim2.fromScale(zoneCenter, 0)
		Kit.pop(zone, 0.5)
		ctx.setStatus(("REP %d/%d"):format(rep, REPS))

		local x = 0
		local direction = 1
		local repElapsed = 0
		pressed = false
		waiting = true
		local value = 0
		while not ctx.cancelled do
			local dt = math.min(ctx.step(), 0.1)
			repElapsed += dt
			x += direction * speed * dt
			if x >= 1 then
				x, direction = 1, -1
			elseif x <= 0 then
				x, direction = 0, 1
			end
			needle.Position = UDim2.fromScale(x, 0.5)
			ctx.setProgress(1 - ((rep - 1) + math.min(repElapsed / REP_TIMEOUT, 1)) / REPS)

			if pressed or repElapsed >= REP_TIMEOUT then
				break
			end
		end
		waiting = false
		if ctx.cancelled then
			break
		end

		local distance = math.abs(x - zoneCenter)
		local feedbackPos = UDim2.fromScale(0.5, 0.12)
		if pressed and distance <= zoneWidth * GOLD_SHARE / 2 then
			value = 1
			weight += WEIGHT_STEP
			Sound.play("reward")
			ctx.flash(UITheme.Colors.Gold, 0.3)
			ctx.shake(6, 0.2)
			ctx.burst(UDim2.fromScale(x * 0.9 + 0.05, 0.76), UITheme.Colors.Gold, 12)
			ctx.feedback("PERFECT REP!", UITheme.Colors.Gold, feedbackPos, 34)
			lift(true)
		elseif pressed and distance <= zoneWidth / 2 then
			value = 0.7
			weight += WEIGHT_STEP
			Sound.play("pop")
			ctx.burst(UDim2.fromScale(x * 0.9 + 0.05, 0.76), UITheme.Colors.Success, 8)
			ctx.feedback("GOOD LIFT", UITheme.Colors.Success, feedbackPos, 30)
			lift(true)
		else
			Sound.play("error")
			ctx.shake(10, 0.3)
			ctx.flash(UITheme.Colors.Danger, 0.25)
			ctx.feedback(if pressed then "FAILED REP" else "TOO SLOW", UITheme.Colors.Danger, feedbackPos, 30)
			lift(false)
		end
		total += value
		weightLabel.Text = ("%d LB"):format(weight)
		Kit.pop(weightLabel, 0.7)

		if not ctx.wait(REST_SECONDS) then
			break
		end
	end

	return total / REPS
end

return PRAttempt
