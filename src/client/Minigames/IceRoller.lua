-- sp_iceroller "Ice Roller": a skin-temperature dial. HOLD (screen / Space /
-- Ⓐ) to roll the ice roller and swing the needle toward COLD; release and
-- the skin warms back toward HOT. Keep the needle inside the green "chill
-- zone" on the dial, which drifts around and shrinks over the round.
-- Score = share of the round spent in the zone (90%+ = Perfect).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local DURATION = 6.5 -- play time after the intro
local INTRO_SECONDS = 1.1 -- needle waits (and the card shows) until this or the first press
local COOL_ACCEL = 2.6 -- dial-widths / s^2 while held
local WARM_ACCEL = 2.1
local MAX_SPEED = 1.0
local ZONE_START_WIDTH = 0.32
local ZONE_END_WIDTH = 0.2
local ZONE_START_SPEED = 0.2
local ZONE_END_SPEED = 0.42
local SCORE_FLOOR = 0.1
local SCORE_SPAN = 0.8

local DIAL_X, DIAL_Y, DIAL_R = 0.5, 0.6, 0.44
local ARC_DEG = 80 -- dial spans -80deg (cold) .. +80deg (hot)
local DOTS = 29
local COLD = Color3.fromRGB(90, 190, 255)
local HOT = Color3.fromRGB(255, 90, 90)

-- Big "how to play" card over the play area; returns a dismiss function.
local function showIntro(ctx, title: string, sub: string): () -> ()
	local card = Kit.new("Frame", {
		Name = "HowTo",
		Size = UDim2.fromScale(0.92, 0.26),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		ZIndex = 30,
		Parent = ctx.area,
	})
	Kit.corner(card, 16)
	Kit.stroke(card, UITheme.Colors.Magenta, 3, 0.1)
	local big = Kit.label({
		Size = UDim2.fromScale(0.94, 0.6),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.06),
		Text = title,
		TextScaled = true,
		TextColor3 = UITheme.Colors.Gold,
		TextStrokeTransparency = 0,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		ZIndex = 31,
		Parent = card,
	}, UITheme.Tags.Title)
	Kit.new("UITextSizeConstraint", { MaxTextSize = 56, Parent = big })
	local small = Kit.label({
		Size = UDim2.fromScale(0.94, 0.28),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.95),
		Text = sub,
		TextScaled = true,
		TextColor3 = UITheme.Colors.TextPrimary,
		TextStrokeTransparency = 0,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		ZIndex = 31,
		Parent = card,
	})
	Kit.new("UITextSizeConstraint", { MaxTextSize = 26, Parent = small })
	Kit.pop(card, 0.5)
	local gone = false
	return function()
		if gone then
			return
		end
		gone = true
		local scale = card:FindFirstChildOfClass("UIScale")
		if scale then
			TweenService:Create(scale, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.In), { Scale = 0 }):Play()
		end
		task.delay(0.2, function()
			card:Destroy()
		end)
	end
end

local IceRoller = {}

function IceRoller.run(ctx): number
	local area = ctx.area

	local stage = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Stage",
		Size = UDim2.fromScale(1, 0.92),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.46),
		BackgroundTransparency = 1,
		Parent = area,
	})
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = stage })

	local function toArea(x: number, y: number): UDim2
		local a, s = area.AbsoluteSize, stage.AbsoluteSize
		if a.X < 1 or a.Y < 1 then
			return UDim2.fromScale(x, y)
		end
		local offset = stage.AbsolutePosition - area.AbsolutePosition
		return UDim2.fromScale((offset.X + s.X * x) / a.X, (offset.Y + s.Y * y) / a.Y)
	end

	-- Dial: a ring of dots from COLD (left) to HOT (right) -------------------
	local dots: { Frame } = {}
	local dotStrokes: { UIStroke } = {}
	local dotColors: { Color3 } = {}
	for i = 1, DOTS do
		local v = (i - 1) / (DOTS - 1)
		local angle = math.rad(-ARC_DEG + 2 * ARC_DEG * v)
		local color = COLD:Lerp(Color3.fromRGB(240, 240, 255), math.clamp(v * 2, 0, 1))
		if v > 0.5 then
			color = Color3.fromRGB(240, 240, 255):Lerp(HOT, (v - 0.5) * 2)
		end
		local dot = Kit.new("Frame", {
			BorderSizePixel = 0,
			Size = UDim2.fromScale(0.045, 0.045),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(DIAL_X + math.sin(angle) * DIAL_R, DIAL_Y - math.cos(angle) * DIAL_R),
			BackgroundColor3 = color,
			ZIndex = 2,
			Parent = stage,
		})
		Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = dot })
		dotStrokes[i] = Kit.stroke(dot, UITheme.Colors.Success, 3, 1)
		dots[i] = dot
		dotColors[i] = color
	end
	local function endLabel(text: string, x: number, color: Color3)
		Kit.label({
			Size = UDim2.fromScale(0.24, 0.08),
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(x, DIAL_Y - math.cos(math.rad(ARC_DEG)) * DIAL_R + 0.05),
			Text = text,
			TextScaled = true,
			TextColor3 = color,
			TextStrokeTransparency = 0,
			ZIndex = 3,
			Parent = stage,
		}, UITheme.Tags.Title)
	end
	endLabel("❄️ COLD", DIAL_X - math.sin(math.rad(ARC_DEG)) * DIAL_R, COLD)
	endLabel("HOT 🔥", DIAL_X + math.sin(math.rad(ARC_DEG)) * DIAL_R, HOT)

	local zoneLabel = Kit.label({
		Size = UDim2.fromScale(0.3, 0.07),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.15),
		Text = "CHILL ZONE",
		TextScaled = true,
		TextColor3 = UITheme.Colors.Success,
		TextStrokeTransparency = 0,
		ZIndex = 3,
		Parent = stage,
	}, UITheme.Tags.Title)

	-- Needle: a square holder centered on the pivot, rotated as a whole.
	local holder = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Needle",
		Size = UDim2.fromScale(DIAL_R * 2, DIAL_R * 2),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(DIAL_X, DIAL_Y),
		BackgroundTransparency = 1,
		ZIndex = 4,
		Parent = stage,
	})
	local needle = Kit.new("Frame", {
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0.04, 0.44),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = UITheme.Colors.TextPrimary,
		ZIndex = 5,
		Parent = holder,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = needle })
	Kit.stroke(needle, Color3.new(0, 0, 0), 2, 0.2)
	local hub = Kit.new("Frame", {
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0.07, 0.07),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(DIAL_X, DIAL_Y),
		BackgroundColor3 = UITheme.Colors.Violet,
		ZIndex = 6,
		Parent = stage,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = hub })
	Kit.stroke(hub, UITheme.Colors.TextPrimary, 3)

	-- Face + roller + meter ---------------------------------------------------
	local face = Kit.label({
		Name = "Face",
		Size = UDim2.fromScale(0.24, 0.24),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.83),
		Text = "😌",
		TextScaled = true,
		ZIndex = 3,
		Parent = stage,
	})
	local roller = Kit.label({
		Name = "Roller",
		Size = UDim2.fromScale(0.12, 0.12),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.66, 0.83),
		Text = "🧊",
		TextScaled = true,
		ZIndex = 4,
		Parent = stage,
	})
	local percent = Kit.label({
		Size = UDim2.fromScale(0.26, 0.07),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.16, 0.8),
		Text = "CHILL 0%",
		TextScaled = true,
		ZIndex = 3,
		Parent = stage,
	}, UITheme.Tags.SectionLabel)
	local meterBack = Kit.new("Frame", {
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0.26, 0.035),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.16, 0.85),
		BackgroundColor3 = UITheme.Colors.BackgroundLight,
		ZIndex = 3,
		Parent = stage,
	})
	Kit.corner(meterBack, 6)
	local meterFill = Kit.new("Frame", {
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = UITheme.Colors.Success,
		ZIndex = 4,
		Parent = meterBack,
	})
	Kit.corner(meterFill, 6)
	Kit.label({
		Size = UDim2.new(1, 0, 0.07, 0),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Text = if ctx.input == "touch" then "HOLD the screen = colder  ·  LET GO = warmer"
			else ("HOLD %s = colder  ·  LET GO = warmer"):format(ctx.pressWord),
		TextScaled = true,
		TextStrokeTransparency = 0.2,
		ZIndex = 20,
		Parent = area,
	}, UITheme.Tags.SubtleLabel)

	-- State -------------------------------------------------------------------
	local temp = 0.5 -- 0 = cold, 1 = hot
	local velocity = 0
	local zoneCenter = 0.5
	local zoneTarget = 0.5
	local retargetAt = 0.8
	local timeIn = 0
	local wasIn = true
	local outSince = 0
	local nextTick = 1
	local frostAt = 0

	local started = false
	local dismissIntro = showIntro(ctx, "HOLD TO COOL!", "Keep the needle in the GREEN zone")
	ctx.onPress(function()
		if not started then
			started = true
			dismissIntro()
		end
	end)

	local introClock = 0
	while not ctx.cancelled and not started do
		introClock += ctx.step()
		if introClock >= INTRO_SECONDS then
			started = true
		end
		-- Idle wobble so the needle reads as live.
		holder.Rotation = -ARC_DEG + 2 * ARC_DEG * (temp + math.sin(introClock * 6) * 0.01)
		ctx.setProgress(1)
	end
	dismissIntro()

	ctx.setStatus("")
	local elapsed = 0
	while not ctx.cancelled and elapsed < DURATION do
		local dt = math.min(ctx.step(), 0.1)
		elapsed += dt
		local alpha = elapsed / DURATION
		local held = ctx.isHeld()

		-- Needle physics: holding cools (left), releasing warms (right).
		if held then
			velocity -= COOL_ACCEL * dt
		else
			velocity += WARM_ACCEL * dt
		end
		velocity = math.clamp(velocity, -MAX_SPEED, MAX_SPEED)
		temp += velocity * dt
		if temp <= 0 then
			temp = 0
			velocity = math.max(velocity, 0) * 0.3
		elseif temp >= 1 then
			temp = 1
			velocity = math.min(velocity, 0) * 0.3
		end

		-- Zone drifts to a new spot every ~second, faster and narrower later.
		local zoneWidth = ZONE_START_WIDTH + (ZONE_END_WIDTH - ZONE_START_WIDTH) * alpha
		local zoneSpeed = ZONE_START_SPEED + (ZONE_END_SPEED - ZONE_START_SPEED) * alpha
		if elapsed >= retargetAt then
			zoneTarget = ctx.rng:NextNumber(zoneWidth / 2 + 0.03, 1 - zoneWidth / 2 - 0.03)
			retargetAt = elapsed + ctx.rng:NextNumber(0.7, 1.3)
		end
		local stepSize = zoneSpeed * dt
		zoneCenter += math.clamp(zoneTarget - zoneCenter, -stepSize, stepSize)

		local diff = temp - zoneCenter
		local inZone = math.abs(diff) <= zoneWidth / 2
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
				ctx.feedback("+1s CHILL", UITheme.Colors.Success, toArea(0.5, 0.42), 24)
			end
		end

		-- Frost puffs on the face while rolling.
		if held and elapsed >= frostAt then
			frostAt = elapsed + 0.18
			ctx.burst(toArea(0.58, 0.83), COLD, 2)
		end

		-- Visuals -------------------------------------------------------------
		for i, dot in dots do
			local v = (i - 1) / (DOTS - 1)
			local inside = math.abs(v - zoneCenter) <= zoneWidth / 2
			dot.Size = if inside then UDim2.fromScale(0.07, 0.07) else UDim2.fromScale(0.045, 0.045)
			dot.BackgroundColor3 = if inside then UITheme.Colors.Success else dotColors[i]
			dot.BackgroundTransparency = if inside then 0 else 0.45
			dotStrokes[i].Transparency = if inside then (if inZone then 0 else 0.5) else 1
			dotStrokes[i].Color = if inZone then UITheme.Colors.TextPrimary else UITheme.Colors.Success
		end
		local zoneAngle = math.rad(-ARC_DEG + 2 * ARC_DEG * zoneCenter)
		zoneLabel.Position = UDim2.fromScale(
			DIAL_X + math.sin(zoneAngle) * (DIAL_R + 0.07),
			DIAL_Y - math.cos(zoneAngle) * (DIAL_R + 0.07)
		)
		zoneLabel.Rotation = math.deg(zoneAngle) * 0.5

		holder.Rotation = -ARC_DEG + 2 * ARC_DEG * temp
		needle.BackgroundColor3 = if inZone then UITheme.Colors.Gold else UITheme.Colors.TextPrimary
		face.Text = if inZone then "😌" elseif diff < 0 then "🥶" else "🥵"
		roller.Position = UDim2.fromScale(0.66, 0.83 + (if held then math.sin(elapsed * 22) * 0.03 else 0))
		roller.Rotation = if held then math.sin(elapsed * 22) * 12 else 0

		local share = timeIn / DURATION
		meterFill.Size = UDim2.fromScale(math.min(share / (SCORE_FLOOR + SCORE_SPAN), 1), 1)
		percent.Text = ("CHILL %d%%"):format(math.floor(timeIn / math.max(elapsed, 0.001) * 100))
		ctx.setProgress(1 - alpha)
		ctx.setStatus(if inZone then "CHILLED" elseif diff < 0 then "TOO COLD" else "TOO HOT")
	end

	return math.clamp((timeIn / DURATION - SCORE_FLOOR) / SCORE_SPAN, 0, 1)
end

return IceRoller
