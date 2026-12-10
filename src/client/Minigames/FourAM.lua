-- sm_wake "4AM Wake-Up": three alarm clocks by the bed. Each round a few of
-- them ring one after another: purple 😴 SNOOZE alarms are bait, the gold
-- ⏰ 4:00 AM alarm is the real one. Press ONLY while the real one rings.
-- Pressing on a snooze (or on silence) costs you; rings get shorter every
-- round. Score = average round value (fast hit 1, slow hit 0.8).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local INTRO_SECONDS = 1.1
local ROUNDS = 4
local REAL_RING = { 1.0, 0.85, 0.72, 0.6 } -- seconds the real alarm rings, per round
local DECOY_RING = { 0.6, 0.55, 0.5, 0.45 }
local DECOYS = { { 0, 1 }, { 1, 2 }, { 1, 2 }, { 1, 3 } } -- min/max snoozes before the real one
local GAP = { 0.3, 0.25, 0.2, 0.16 } -- silence between rings
local REST_SECONDS = 0.45
local FAST_REACTION = 0.45
local SLOW_VALUE = 0.8
local EARLY_PENALTY = 0.25
local EARLY_COOLDOWN = 0.3

local NIGHT_TOP = Color3.fromRGB(16, 26, 62)
local NIGHT_BOTTOM = Color3.fromRGB(58, 32, 104)
local ICE = Color3.fromRGB(150, 225, 255)
local PURPLE = Color3.fromRGB(160, 110, 255)
local IDLE_CARD = Color3.fromRGB(30, 34, 66)
local DECOY_CARD = Color3.fromRGB(96, 62, 180)
local REAL_CARD = Color3.fromRGB(230, 170, 40)
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local CLOCK_X = { 0.2, 0.5, 0.8 }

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
	task.delay(INTRO_SECONDS + 0.1, function()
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

type Clock = {
	card: Frame,
	stroke: UIStroke,
	icon: TextLabel,
	time: TextLabel,
	bells: { TextLabel },
}

local FourAM = {}

function FourAM.run(ctx): number
	local area = ctx.area
	backdrop(area)

	-- Moon over the window + the bed you're in ------------------------------
	Kit.label({
		Size = UDim2.fromScale(0.12, 0.14),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.9, 0.1),
		Text = "🌙",
		TextScaled = true,
		ZIndex = 1,
		Parent = area,
	})
	Kit.label({
		Size = UDim2.fromScale(0.14, 0.14),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.1, 0.1),
		Text = "🏔️",
		TextScaled = true,
		ZIndex = 1,
		Parent = area,
	})
	local bed = Kit.label({
		Size = UDim2.fromScale(0.4, 0.2),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.94),
		Text = "🛏️",
		TextScaled = true,
		ZIndex = 2,
		Parent = area,
	})
	local face = Kit.label({
		Size = UDim2.fromScale(0.13, 0.13),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.83),
		Text = "😴",
		TextScaled = true,
		ZIndex = 3,
		Parent = area,
	})
	Kit.label({
		Size = UDim2.fromScale(0.9, 0.07),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.995),
		Text = ("%s only on the ⏰ 4:00 AM alarm"):format(ctx.pressWord),
		TextScaled = true,
		ZIndex = 4,
		Parent = area,
	}, UITheme.Tags.SubtleLabel)

	-- Clocks -----------------------------------------------------------------
	local clocks: { Clock } = {}
	for _, x in CLOCK_X do
		local card = Kit.new("Frame", {
			Name = "Clock",
			Size = UDim2.fromScale(0.26, 0.4),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(x, 0.42),
			BackgroundColor3 = IDLE_CARD,
			BorderSizePixel = 0,
			ZIndex = 5,
			Parent = area,
		})
		Kit.corner(card, 18)
		local stroke = Kit.stroke(card, PURPLE, 3, 0.3)
		local icon = Kit.label({
			Size = UDim2.fromScale(0.8, 0.56),
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.06),
			Text = "🕓",
			TextScaled = true,
			TextTransparency = 0.4,
			ZIndex = 6,
			Parent = card,
		})
		local time = Kit.label({
			Size = UDim2.fromScale(0.9, 0.28),
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(0.5, 0.95),
			Text = "3:59",
			TextScaled = true,
			TextColor3 = Color3.fromRGB(150, 150, 190),
			TextStrokeTransparency = 0,
			ZIndex = 6,
			Parent = card,
		})
		local bells = {}
		for side = -1, 1, 2 do
			table.insert(
				bells,
				Kit.label({
					Size = UDim2.fromScale(0.36, 0.26),
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5 + side * 0.48, 0.02),
					Text = "🔔",
					TextScaled = true,
					Visible = false,
					ZIndex = 7,
					Parent = card,
				})
			)
		end
		table.insert(clocks, { card = card, stroke = stroke, icon = icon, time = time, bells = bells })
	end

	local function setClock(clock: Clock, mode: string)
		local ringing = mode == "real" or mode == "decoy"
		clock.card.BackgroundColor3 = if mode == "real" then REAL_CARD elseif mode == "decoy" then DECOY_CARD else IDLE_CARD
		clock.stroke.Color = if mode == "real" then WHITE elseif mode == "decoy" then PURPLE else PURPLE
		clock.stroke.Thickness = if ringing then 5 else 3
		clock.stroke.Transparency = if ringing then 0 else 0.3
		clock.icon.Text = if mode == "real" then "⏰" elseif mode == "decoy" then "😴" else "🕓"
		clock.icon.TextTransparency = if ringing then 0 else 0.4
		clock.time.Text = if mode == "real" then "4:00 AM" elseif mode == "decoy" then "SNOOZE" else "3:59"
		clock.time.TextColor3 = if ringing then WHITE else Color3.fromRGB(150, 150, 190)
		for _, bell in clock.bells do
			bell.Visible = ringing
		end
		if not ringing then
			clock.card.Rotation = 0
		else
			Kit.pop(clock.card, 0.8)
		end
	end

	intro(area, ("%s ONLY on ⏰ 4:00 AM\nNOT on 😴 SNOOZE"):format(ctx.pressWord), UDim2.fromScale(0.5, 0.42))

	-- Input: the handler just records the press; the loop below judges it.
	local pressQueued = false
	ctx.onPress(function()
		pressQueued = true
	end)

	local elapsed = 0
	local ringingClock: Clock? = nil
	local function frame(progress: number): boolean
		local dt = math.min(ctx.step(), 0.1)
		elapsed += dt
		ctx.setProgress(1 - progress)
		if ringingClock then
			ringingClock.card.Rotation = math.sin(elapsed * 55) * 7
			for i, bell in ringingClock.bells do
				bell.Rotation = math.sin(elapsed * 60 + i) * 25
			end
		end
		face.Rotation = if ringingClock then math.sin(elapsed * 30) * 5 else 0
		return not ctx.cancelled
	end

	-- Intro: nothing rings yet; presses are ignored.
	while elapsed < INTRO_SECONDS + 0.3 and frame(0) do
	end
	pressQueued = false

	local total = 0
	local lastEarlyAt = -math.huge
	local lastClock = 0
	for round = 1, ROUNDS do
		if ctx.cancelled then
			break
		end
		ctx.setStatus(("ROUND %d/%d"):format(round, ROUNDS))
		face.Text = "😴"
		local decoys = ctx.rng:NextInteger(DECOYS[round][1], DECOYS[round][2])
		local rings = decoys + 1
		local value = 0
		local penalty = 0
		local roundOver = false

		for ringIndex = 1, rings do
			if roundOver or ctx.cancelled then
				break
			end
			local isReal = ringIndex == rings
			local function progressAt(fraction: number): number
				return ((round - 1) + ((ringIndex - 1) + fraction) / rings) / ROUNDS
			end

			-- Silence: pressing now is jumping the gun.
			local gapStart = elapsed
			while elapsed - gapStart < GAP[round] and frame(progressAt(0)) do
				if pressQueued then
					pressQueued = false
					if elapsed - lastEarlyAt >= EARLY_COOLDOWN then
						lastEarlyAt = elapsed
						penalty += EARLY_PENALTY
						Sound.play("click")
						ctx.feedback("TOO EARLY", UITheme.Colors.TextSecondary, UDim2.fromScale(0.5, 0.12), 26)
					end
				end
			end
			if ctx.cancelled then
				break
			end

			-- Ring a different clock than last time.
			local index = ctx.rng:NextInteger(1, #clocks - 1)
			if index >= lastClock then
				index += 1
			end
			lastClock = index
			local clock = clocks[index]
			setClock(clock, if isReal then "real" else "decoy")
			ringingClock = clock
			Sound.play(if isReal then "notify" else "click")
			if isReal then
				ctx.shake(4, 0.15)
			end
			local ringLength = if isReal then REAL_RING[round] else DECOY_RING[round]
			local ringStart = elapsed
			pressQueued = false
			local outcome = "none"
			while frame(progressAt((elapsed - ringStart) / ringLength)) do
				if pressQueued then
					pressQueued = false
					outcome = "pressed"
					break
				end
				if elapsed - ringStart >= ringLength then
					break
				end
			end
			ringingClock = nil
			if ctx.cancelled then
				setClock(clock, "idle")
				break
			end

			local at = UDim2.fromScale(CLOCK_X[index], 0.12)
			if isReal and outcome == "pressed" then
				local reaction = elapsed - ringStart
				value = if reaction <= FAST_REACTION then 1 else SLOW_VALUE
				Sound.play("reward")
				ctx.flash(UITheme.Colors.Gold, 0.35)
				ctx.shake(7, 0.2)
				ctx.burst(clock.card.Position, UITheme.Colors.Gold, 14)
				ctx.feedback(if value >= 1 then "UP AT 4AM 💪" else "UP... barely", UITheme.Colors.Gold, at, 30)
				face.Text = "😤"
				Kit.pop(face, 0.6)
			elseif isReal then
				Sound.play("error")
				ctx.flash(UITheme.Colors.Danger, 0.3)
				ctx.feedback("OVERSLEPT 😴", UITheme.Colors.Danger, at, 30)
				face.Text = "😪"
			elseif outcome == "pressed" then
				-- Hit snooze: round lost.
				Sound.play("error")
				ctx.flash(DECOY_CARD, 0.4)
				ctx.shake(10, 0.3)
				ctx.feedback("SNOOZED 💀", UITheme.Colors.Danger, at, 32)
				face.Text = "💀"
				roundOver = true
			end
			setClock(clock, "idle")
		end
		total += math.max(value - penalty, 0)
		Kit.pop(bed, 0.9)
		if not ctx.wait(REST_SECONDS) then
			break
		end
		pressQueued = false
	end

	return math.clamp(total / ROUNDS, 0, 1)
end

return FourAM
