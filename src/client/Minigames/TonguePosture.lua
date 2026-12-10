-- mewing "Tongue Posture": fishing-minigame style. Hold to push the tongue
-- marker up, release to let it fall; keep it inside the drifting green
-- zone. Score = share of the round spent in the zone.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local DURATION = 6
local RISE_ACCEL = 2.8 -- bar-heights / s^2 while held
local FALL_ACCEL = 2.3
local MAX_SPEED = 1.1
local ZONE_START_HEIGHT = 0.32
local ZONE_END_HEIGHT = 0.2
local ZONE_START_SPEED = 0.22
local ZONE_END_SPEED = 0.45
local MARKER_HEIGHT = 0.05

-- Raw in-zone share -> score: 90%+ of the round in zone is a Perfect.
local SCORE_FLOOR = 0.1
local SCORE_SPAN = 0.8

local TonguePosture = {}

function TonguePosture.run(ctx): number
	local area = ctx.area

	local bar = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Bar",
		Size = UDim2.fromScale(0.13, 0.94),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.36, 0.5),
		BackgroundColor3 = UITheme.Colors.BackgroundLight,
		Parent = area,
	})
	Kit.corner(bar, 12)
	Kit.stroke(bar, UITheme.Colors.Violet, 3, 0.2)

	local zone = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Zone",
		Size = UDim2.fromScale(1, ZONE_START_HEIGHT),
		AnchorPoint = Vector2.new(0, 0.5),
		BackgroundColor3 = UITheme.Colors.Success,
		BackgroundTransparency = 0.3,
		ZIndex = 2,
		Parent = bar,
	})
	Kit.corner(zone, 10)
	local zoneStroke = Kit.stroke(zone, UITheme.Colors.Success, 3, 0.5)

	local marker = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Marker",
		Size = UDim2.fromScale(1.35, MARKER_HEIGHT),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = UITheme.Colors.TextPrimary,
		ZIndex = 4,
		Parent = bar,
	})
	Kit.corner(marker, 6)
	Kit.stroke(marker, Color3.new(0, 0, 0), 2, 0.3)
	local tongue = Kit.label({
		Size = UDim2.fromOffset(44, 44),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(0, -6, 0.5, 0),
		Text = "👅",
		TextSize = 34,
		ZIndex = 5,
		Parent = marker,
	})

	local face = Kit.label({
		Name = "Face",
		Size = UDim2.fromScale(0.34, 0.4),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.73, 0.36),
		Text = "😐",
		TextScaled = true,
		Parent = area,
	})
	local meterBack = Kit.new("Frame", {
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0.36, 0.06),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.73, 0.64),
		BackgroundColor3 = UITheme.Colors.BackgroundLight,
		Parent = area,
	})
	Kit.corner(meterBack, 8)
	local meterFill = Kit.new("Frame", {
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = UITheme.Colors.Success,
		Parent = meterBack,
	})
	Kit.corner(meterFill, 8)
	local percent = Kit.label({
		Size = UDim2.fromScale(0.36, 0.08),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.73, 0.72),
		Text = "POSTURE 0%",
		TextScaled = true,
		Parent = area,
	}, UITheme.Tags.SectionLabel)
	Kit.label({
		Size = UDim2.fromScale(0.4, 0.07),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.73, 0.82),
		Text = if ctx.input == "touch" then "HOLD the screen" else ("HOLD %s / mouse"):format(ctx.pressWord),
		TextScaled = true,
		Parent = area,
	}, UITheme.Tags.SubtleLabel)

	local pos = 0.5
	local velocity = 0
	local zoneCenter = 0.5
	local zoneTarget = 0.5
	local retargetAt = 0.6
	local timeIn = 0
	local wasIn = true
	local outSince = 0
	local nextTick = 1

	local elapsed = 0
	while not ctx.cancelled and elapsed < DURATION do
		local dt = math.min(ctx.step(), 0.1)
		elapsed += dt
		local alpha = elapsed / DURATION

		-- Marker physics
		if ctx.isHeld() then
			velocity += RISE_ACCEL * dt
		else
			velocity -= FALL_ACCEL * dt
		end
		velocity = math.clamp(velocity, -MAX_SPEED, MAX_SPEED)
		pos += velocity * dt
		if pos <= 0 then
			pos = 0
			velocity = math.max(velocity, 0) * 0.3
		elseif pos >= 1 then
			pos = 1
			velocity = math.min(velocity, 0) * 0.3
		end

		-- Zone drifts toward a new random height every ~second, faster later.
		local zoneHeight = ZONE_START_HEIGHT + (ZONE_END_HEIGHT - ZONE_START_HEIGHT) * alpha
		local zoneSpeed = ZONE_START_SPEED + (ZONE_END_SPEED - ZONE_START_SPEED) * alpha
		if elapsed >= retargetAt then
			zoneTarget = ctx.rng:NextNumber(zoneHeight / 2 + 0.02, 1 - zoneHeight / 2 - 0.02)
			retargetAt = elapsed + ctx.rng:NextNumber(0.7, 1.3)
		end
		local step = zoneSpeed * dt
		zoneCenter += math.clamp(zoneTarget - zoneCenter, -step, step)

		local inZone = math.abs(pos - zoneCenter) <= zoneHeight / 2
		if inZone then
			timeIn += dt
			if not wasIn and elapsed - outSince > 0.25 then
				Sound.play("click")
			end
		elseif wasIn then
			outSince = elapsed
		end
		wasIn = inZone

		if elapsed >= nextTick then
			nextTick += 1
			if inZone then
				ctx.feedback("+1s MEW", UITheme.Colors.Success, UDim2.fromScale(0.73, 0.12), 22)
			end
		end

		-- Visuals (Y is flipped: 1 = top of the bar)
		zone.Size = UDim2.fromScale(1, zoneHeight)
		zone.Position = UDim2.fromScale(0, 1 - zoneCenter)
		marker.Position = UDim2.fromScale(0.5, 1 - pos)
		marker.BackgroundColor3 = if inZone then UITheme.Colors.Gold else UITheme.Colors.TextPrimary
		zoneStroke.Transparency = if inZone then 0 else 0.6
		tongue.Rotation = if ctx.isHeld() then -15 else 10
		face.Text = if inZone then "🤫" else "😮"

		local share = timeIn / DURATION
		meterFill.Size = UDim2.fromScale(math.min(share / (SCORE_FLOOR + SCORE_SPAN), 1), 1)
		percent.Text = ("POSTURE %d%%"):format(math.floor(timeIn / math.max(elapsed, 0.001) * 100))
		ctx.setProgress(1 - alpha)
		ctx.setStatus(if inZone then "LOCKED IN" else "")
	end

	return math.clamp((timeIn / DURATION - SCORE_FLOOR) / SCORE_SPAN, 0, 1)
end

return TonguePosture
