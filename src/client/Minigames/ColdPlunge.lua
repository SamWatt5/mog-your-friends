-- sm_plunge "Cold Plunge": box breathing in an ice bath. A big breathing
-- circle GROWS (inhale: HOLD) and SHRINKS (exhale: LET GO); phases get a bit
-- shorter and less regular as you go. Out of sync, the panic meter climbs and
-- frost creeps in from the screen edges; maxing it out is a panic attack.
-- Score = share of the counted time spent in sync, minus panic attacks.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local INTRO_SECONDS = 1.1 -- circle idles while the how-to banner shows
local DURATION = 8 -- including the intro
local PHASE_START = 1.5 -- seconds per inhale/exhale at the start
local PHASE_END = 0.95 -- ...and at the end
local PHASE_JITTER = 0.2
local REACTION_GRACE = 0.22 -- right after a switch, nothing counts
local PANIC_RISE = 1.1 -- per second out of sync
local PANIC_FALL = 0.45 -- per second in sync
local PANIC_RESET = 0.35
local ATTACK_PENALTY = 0.1
local MIN_SIZE = 0.34
local MAX_SIZE = 0.86 -- circle diameter as a share of the area height

-- Raw sync share -> score: ~92%+ in sync is a Perfect.
local SCORE_FLOOR = 0.2
local SCORE_SPAN = 0.72

local NIGHT_TOP = Color3.fromRGB(16, 26, 62)
local NIGHT_BOTTOM = Color3.fromRGB(58, 32, 104)
local ICE = Color3.fromRGB(150, 225, 255)
local ICE_DEEP = Color3.fromRGB(70, 150, 235)
local PURPLE = Color3.fromRGB(160, 110, 255)
local FROST = Color3.fromRGB(215, 240, 255)
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

------------------------------------------------------------------------
-- Shared summit dressing (snowy night sky + how-to banner)
------------------------------------------------------------------------

local function backdrop(area: Frame)
	local sky = Kit.new("Frame", {
		Name = "Sky",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		ZIndex = 1,
		Parent = area,
	})
	Kit.corner(sky, 12)
	Kit.new("UIGradient", { Color = ColorSequence.new(NIGHT_TOP, NIGHT_BOTTOM), Rotation = 90, Parent = sky })
	local flakes = {}
	for _ = 1, 16 do
		local size = math.random(3, 6)
		local flake = Kit.new("Frame", {
			Size = UDim2.fromOffset(size, size),
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = WHITE,
			BackgroundTransparency = math.random(20, 60) / 100,
			BorderSizePixel = 0,
			ZIndex = 1,
			Parent = sky,
		})
		Kit.corner(flake, size)
		table.insert(flakes, {
			frame = flake,
			x = math.random(),
			y = math.random(),
			speed = 0.05 + math.random() * 0.08,
			phase = math.random() * 6,
		})
	end
	local connection
	connection = RunService.Heartbeat:Connect(function(dt)
		if not sky.Parent then
			connection:Disconnect()
			return
		end
		for _, flake in flakes do
			flake.y += flake.speed * dt
			if flake.y > 1.03 then
				flake.y = -0.03
				flake.x = math.random()
			end
			flake.phase += dt
			flake.frame.Position = UDim2.fromScale(flake.x + math.sin(flake.phase) * 0.015, flake.y)
		end
	end)
	return sky
end

local function intro(area: Frame, text: string, position: UDim2)
	local banner = Kit.new("Frame", {
		Name = "HowTo",
		Size = UDim2.fromScale(0.94, 0.2),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = position,
		BackgroundColor3 = Color3.fromRGB(10, 12, 32),
		BackgroundTransparency = 0.12,
		BorderSizePixel = 0,
		ZIndex = 30,
		Parent = area,
	})
	Kit.corner(banner, 14)
	local stroke = Kit.stroke(banner, ICE, 3)
	local label = Kit.label({
		Size = UDim2.fromScale(0.94, 0.86),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Text = text,
		TextScaled = true,
		TextWrapped = true,
		TextColor3 = WHITE,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0,
		ZIndex = 31,
		Parent = banner,
	})
	Kit.pop(banner, 0.6)
	task.delay(INTRO_SECONDS + 0.25, function()
		if not banner.Parent then
			return
		end
		local info = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		local out = TweenService:Create(banner, info, {
			BackgroundTransparency = 1,
			Position = position - UDim2.fromScale(0, 0.08),
		})
		TweenService:Create(label, info, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		TweenService:Create(stroke, info, { Transparency = 1 }):Play()
		out:Play()
		out.Completed:Connect(function()
			banner:Destroy()
		end)
	end)
end

------------------------------------------------------------------------

local ColdPlunge = {}

function ColdPlunge.run(ctx): number
	local area = ctx.area
	backdrop(area)

	-- Ice bath + you, on the left ---------------------------------------
	local tub = Kit.new("Frame", {
		Name = "Tub",
		Size = UDim2.fromScale(0.26, 0.3),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.15, 0.94),
		BackgroundColor3 = ICE_DEEP,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = area,
	})
	Kit.corner(tub, 14)
	Kit.stroke(tub, ICE, 3)
	Kit.new("UIGradient", {
		Color = ColorSequence.new(Color3.fromRGB(170, 230, 255), Color3.fromRGB(40, 90, 200)),
		Rotation = 90,
		Parent = tub,
	})
	for i, x in { 0.2, 0.5, 0.8 } do
		Kit.label({
			Size = UDim2.fromScale(0.3, 0.35),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(x, 0.15 + (i % 2) * 0.08),
			Text = "🧊",
			TextScaled = true,
			Rotation = (i - 2) * 18,
			ZIndex = 5,
			Parent = tub,
		})
	end
	local face = Kit.label({
		Name = "Face",
		Size = UDim2.fromScale(0.22, 0.26),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.15, 0.72),
		Text = "😐",
		TextScaled = true,
		ZIndex = 4,
		Parent = area,
	})

	-- Breathing circle ----------------------------------------------------
	local center = UDim2.fromScale(0.53, 0.55)
	local guide = Kit.new("Frame", {
		Name = "Guide",
		Size = UDim2.fromScale(MAX_SIZE, MAX_SIZE),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = center,
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = area,
	})
	Kit.new("UIAspectRatioConstraint", { DominantAxis = Enum.DominantAxis.Height, Parent = guide })
	Kit.corner(guide, 9999)
	Kit.stroke(guide, ICE, 2, 0.6)

	local circle = Kit.new("Frame", {
		Name = "Breath",
		Size = UDim2.fromScale(MIN_SIZE, MIN_SIZE),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = center,
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = area,
	})
	Kit.new("UIAspectRatioConstraint", { DominantAxis = Enum.DominantAxis.Height, Parent = circle })
	Kit.corner(circle, 9999)
	local circleGradient = Kit.new("UIGradient", {
		Color = ColorSequence.new(ICE, ICE_DEEP),
		Rotation = 90,
		Parent = circle,
	})
	local ring = Kit.stroke(circle, WHITE, 6)
	local phaseLabel = Kit.label({
		Name = "Phase",
		Size = UDim2.fromScale(0.86, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Text = "GET READY",
		TextScaled = true,
		TextWrapped = true,
		TextColor3 = WHITE,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0,
		ZIndex = 6,
		Parent = circle,
	})

	-- Panic meter on the right -------------------------------------------
	local meter = Kit.new("Frame", {
		Name = "Panic",
		Size = UDim2.fromScale(0.07, 0.62),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.92, 0.9),
		BackgroundColor3 = Color3.fromRGB(20, 22, 44),
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = area,
	})
	Kit.corner(meter, 10)
	Kit.stroke(meter, PURPLE, 3, 0.1)
	local meterFill = Kit.new("Frame", {
		Size = UDim2.fromScale(1, 0),
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		BackgroundColor3 = UITheme.Colors.Success,
		BorderSizePixel = 0,
		ZIndex = 4,
		Parent = meter,
	})
	Kit.corner(meterFill, 10)
	local panicIcon = Kit.label({
		Size = UDim2.fromScale(0.12, 0.12),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.92, 0.27),
		Text = "😱",
		TextScaled = true,
		ZIndex = 4,
		Parent = area,
	})
	Kit.label({
		Size = UDim2.fromScale(0.16, 0.06),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.92, 0.91),
		Text = "PANIC",
		TextScaled = true,
		TextColor3 = WHITE,
		TextStrokeTransparency = 0,
		ZIndex = 4,
		Parent = area,
	})

	Kit.label({
		Size = UDim2.fromScale(0.6, 0.06),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.53, 0.995),
		Text = if ctx.input == "touch"
			then "HOLD the screen while it GROWS"
			else ("HOLD %s while it GROWS"):format(ctx.pressWord),
		TextScaled = true,
		ZIndex = 4,
		Parent = area,
	}, UITheme.Tags.SubtleLabel)

	-- Frost creeping in from every edge -----------------------------------
	local frostFrames = {}
	local edges = {
		{ UDim2.fromScale(1, 0.32), UDim2.fromScale(0, 0), 90 },
		{ UDim2.fromScale(1, 0.32), UDim2.fromScale(0, 0.68), -90 },
		{ UDim2.fromScale(0.3, 1), UDim2.fromScale(0, 0), 0 },
		{ UDim2.fromScale(0.3, 1), UDim2.fromScale(0.7, 0), 180 },
	}
	for _, edge in edges do
		local frost = Kit.new("Frame", {
			Name = "Frost",
			Size = edge[1],
			Position = edge[2],
			BackgroundColor3 = FROST,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 20,
			Parent = area,
		})
		Kit.new("UIGradient", {
			Rotation = edge[3],
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(0.5, 0.6),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Parent = frost,
		})
		table.insert(frostFrames, frost)
	end
	local frostFlakes = {}
	for _, spot in { Vector2.new(0.05, 0.08), Vector2.new(0.95, 0.08), Vector2.new(0.05, 0.9), Vector2.new(0.95, 0.92), Vector2.new(0.5, 0.04) } do
		table.insert(
			frostFlakes,
			Kit.label({
				Size = UDim2.fromScale(0.12, 0.12),
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(spot.X, spot.Y),
				Text = "❄️",
				TextScaled = true,
				TextTransparency = 1,
				Rotation = math.random(-30, 30),
				ZIndex = 21,
				Parent = area,
			})
		)
	end

	intro(area, ("HOLD when it GROWS\nLET GO when it SHRINKS"), UDim2.fromScale(0.5, 0.15))

	-- Breathing plan: alternating inhale/exhale, shorter toward the end.
	local phases: { { inhale: boolean, start: number, length: number } } = {}
	do
		local t = INTRO_SECONDS
		local inhale = true
		while t < DURATION - 0.3 do
			local alpha = (t - INTRO_SECONDS) / (DURATION - INTRO_SECONDS)
			local length = PHASE_START + (PHASE_END - PHASE_START) * alpha
			length *= 1 + ctx.rng:NextNumber(-PHASE_JITTER, PHASE_JITTER)
			length = math.min(length, DURATION - t)
			table.insert(phases, { inhale = inhale, start = t, length = length })
			t += length
			inhale = not inhale
		end
	end

	local elapsed = 0
	local phaseIndex = 0
	local phaseSync, phaseCounted = 0, 0
	local syncTime, countedTime = 0, 0
	local panic, frost = 0, 0
	local attacks = 0
	local size = MIN_SIZE

	local function endPhase()
		if phaseCounted <= 0.2 then
			return
		end
		local share = phaseSync / phaseCounted
		local at = UDim2.fromScale(0.53, 0.2)
		if share >= 0.85 then
			Sound.play("pop")
			ctx.burst(center, ICE, 10)
			ctx.feedback(if phases[phaseIndex].inhale then "DEEP BREATH 🧘" else "SMOOTH 🧘", ICE, at, 28)
		elseif share < 0.45 then
			ctx.feedback("GASP!", UITheme.Colors.Danger, at, 28)
		end
	end

	while not ctx.cancelled and elapsed < DURATION do
		local dt = math.min(ctx.step(), 0.1)
		elapsed += dt
		ctx.setProgress(1 - elapsed / DURATION)

		-- Which phase are we in?
		local current = phases[phaseIndex]
		local nextPhase = phases[phaseIndex + 1]
		if nextPhase and elapsed >= nextPhase.start then
			if current then
				endPhase()
			end
			phaseIndex += 1
			current = nextPhase
			phaseSync, phaseCounted = 0, 0
			Sound.play("click")
			phaseLabel.Text = if current.inhale then "INHALE\nHOLD" else "EXHALE\nLET GO"
			circleGradient.Color = if current.inhale
				then ColorSequence.new(ICE, ICE_DEEP)
				else ColorSequence.new(PURPLE, Color3.fromRGB(80, 50, 170))
			Kit.pop(phaseLabel, 0.7)
		end

		local held = ctx.isHeld()
		if current then
			local t = math.clamp((elapsed - current.start) / current.length, 0, 1)
			local eased = (1 - math.cos(t * math.pi)) / 2
			size = if current.inhale
				then MIN_SIZE + (MAX_SIZE - MIN_SIZE) * eased
				else MAX_SIZE - (MAX_SIZE - MIN_SIZE) * eased

			local inSync = held == current.inhale
			if elapsed - current.start >= REACTION_GRACE then
				phaseCounted += dt
				countedTime += dt
				if inSync then
					phaseSync += dt
					syncTime += dt
					panic = math.max(panic - PANIC_FALL * dt, 0)
				else
					panic = math.min(panic + PANIC_RISE * dt, 1)
				end
			end
			ring.Color = if inSync then UITheme.Colors.Success else UITheme.Colors.Danger
			face.Text = if not inSync then "🥶" elseif panic < 0.3 then "😌" else "😬"
		else
			-- Intro: a gentle idle pulse.
			size = MIN_SIZE + math.sin(elapsed * 4) * 0.02
			ring.Color = WHITE
		end

		if panic >= 1 then
			attacks += 1
			panic = PANIC_RESET
			Sound.play("error")
			ctx.shake(12, 0.35)
			ctx.flash(FROST, 0.5)
			ctx.feedback("PANIC ATTACK! 🥶", UITheme.Colors.Danger, UDim2.fromScale(0.5, 0.4), 32)
		end

		-- Visuals
		circle.Size = UDim2.fromScale(size, size)
		frost += (panic - frost) * math.min(dt * 6, 1)
		for _, frame in frostFrames do
			frame.BackgroundTransparency = 1 - frost * 0.85
		end
		for _, flake in frostFlakes do
			flake.TextTransparency = 1 - math.clamp(frost * 1.4, 0, 1)
		end
		meterFill.Size = UDim2.fromScale(1, panic)
		meterFill.BackgroundColor3 = UITheme.Colors.Success:Lerp(UITheme.Colors.Danger, panic)
		panicIcon.Rotation = if panic > 0.6 then math.sin(elapsed * 40) * 12 * panic else 0
		local calm = if countedTime > 0 then syncTime / countedTime else 1
		ctx.setStatus(("CALM %d%%"):format(math.floor(calm * 100 + 0.5)))
	end
	if not ctx.cancelled and phases[phaseIndex] then
		endPhase()
	end

	if countedTime <= 0 then
		return 0
	end
	local share = syncTime / countedTime
	return math.clamp((share - SCORE_FLOOR) / SCORE_SPAN - attacks * ATTACK_PENALTY, 0, 1)
end

return ColdPlunge
