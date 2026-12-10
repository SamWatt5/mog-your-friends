-- sm_stare "Thousand-Yard Stare": a staring contest with a stone-faced
-- rival. Distractions keep popping up (nails, DMs, lil bro staring...) to
-- bait you into pressing; a press is a blink. Press ONLY when the rival's
-- eyes shut ("HE BLINKED!"), before they open again. The blink window gets
-- shorter each time. Score = caught blinks, minus half a point per false
-- blink.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local INTRO_SECONDS = 1.2
local BLINKS = 4
local FIRST_BLINK = { 0.5, 1.0 } -- after the intro
local BLINK_GAP = { 1.0, 1.6 } -- between one window closing and the next blink
local WINDOW_START = 0.85 -- seconds the rival's eyes stay shut
local WINDOW_END = 0.55
local OUTRO_SECONDS = 0.45
local DISTRACTION_GAP = { 0.5, 0.9 }
local DISTRACTION_LIFETIME = 1.1
local FALSE_BLINK_PENALTY = 0.5
local FALSE_BLINK_COOLDOWN = 0.3 -- mashing counts as one blink, not five
local INSTANT_REACTION = 0.35

local NIGHT_TOP = Color3.fromRGB(16, 26, 62)
local NIGHT_BOTTOM = Color3.fromRGB(58, 32, 104)
local ICE = Color3.fromRGB(150, 225, 255)
local PURPLE = Color3.fromRGB(160, 110, 255)
local STONE = Color3.fromRGB(126, 130, 150)
local STONE_DARK = Color3.fromRGB(74, 76, 96)
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local DISTRACTIONS = {
	{ "💅", "fresh mani??" },
	{ "📱", "ping! 1 new DM" },
	{ "👀", "lil bro is staring" },
	{ "🍕", "FREE PIZZA" },
	{ "😳", "is that ur crush?" },
	{ "🔔", "ding ding ding" },
	{ "🐦", "a bird. look." },
	{ "📸", "someone's filming" },
}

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

type Eye = { frame: Frame, lid: Frame, iris: Frame }

-- An almond eye: white sclera, iris + pupil, and a lid that drops over it.
local function makeEye(parent: GuiObject, position: UDim2, width: number, irisColor: Color3, lidColor: Color3): Eye
	local frame = Kit.new("Frame", {
		Name = "Eye",
		Size = UDim2.fromScale(width, width),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = position,
		BackgroundColor3 = Color3.fromRGB(245, 245, 255),
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 5,
		Parent = parent,
	})
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 1.8, Parent = frame })
	Kit.corner(frame, 9999)
	Kit.stroke(frame, BLACK, 3)
	local iris = Kit.new("Frame", {
		Name = "Iris",
		Size = UDim2.fromScale(0.78, 0.78),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = irisColor,
		BorderSizePixel = 0,
		ZIndex = 6,
		Parent = frame,
	})
	Kit.new("UIAspectRatioConstraint", { DominantAxis = Enum.DominantAxis.Height, Parent = iris })
	Kit.corner(iris, 9999)
	local pupil = Kit.new("Frame", {
		Size = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = Color3.fromRGB(8, 8, 16),
		BorderSizePixel = 0,
		ZIndex = 7,
		Parent = iris,
	})
	Kit.corner(pupil, 9999)
	local shine = Kit.new("Frame", {
		Size = UDim2.fromScale(0.22, 0.22),
		Position = UDim2.fromScale(0.58, 0.2),
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		ZIndex = 8,
		Parent = iris,
	})
	Kit.corner(shine, 9999)
	local lid = Kit.new("Frame", {
		Name = "Lid",
		Size = UDim2.fromScale(1, 0),
		BackgroundColor3 = lidColor,
		BorderSizePixel = 0,
		ZIndex = 9,
		Parent = frame,
	})
	-- Rounded like the eye, with a dark lash line along its edge.
	Kit.corner(lid, 9999)
	Kit.stroke(lid, BLACK, 3)
	return { frame = frame, lid = lid, iris = iris }
end

local LID_INFO = TweenInfo.new(0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local function setLid(eye: Eye, closed: number)
	TweenService:Create(eye.lid, LID_INFO, { Size = UDim2.fromScale(1, closed) }):Play()
end

local StareDown = {}

function StareDown.run(ctx): number
	local area = ctx.area
	backdrop(area)

	-- Rival: a stone-faced head with two big eyes --------------------------
	local head = Kit.new("Frame", {
		Name = "Rival",
		Size = UDim2.fromScale(0.66, 0.4),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.06),
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = area,
	})
	Kit.corner(head, 22)
	Kit.stroke(head, BLACK, 3)
	Kit.new("UIGradient", { Color = ColorSequence.new(STONE, STONE_DARK), Rotation = 90, Parent = head })
	local tag = Kit.label({
		Size = UDim2.fromScale(0.5, 0.2),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0),
		BackgroundColor3 = Color3.fromRGB(20, 20, 40),
		BackgroundTransparency = 0,
		Text = "🗿 RIVAL",
		TextScaled = true,
		TextColor3 = WHITE,
		TextStrokeTransparency = 0,
		ZIndex = 6,
		Parent = head,
	})
	Kit.corner(tag, 8)
	local rivalEyes = {
		makeEye(head, UDim2.fromScale(0.28, 0.5), 0.34, PURPLE, STONE),
		makeEye(head, UDim2.fromScale(0.72, 0.5), 0.34, PURPLE, STONE),
	}
	for i, x in { 0.28, 0.72 } do
		Kit.new("Frame", {
			Name = "Brow",
			Size = UDim2.fromScale(0.34, 0.07),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(x, 0.2),
			Rotation = if i == 1 then 10 else -10, -- furrowed
			BackgroundColor3 = Color3.fromRGB(30, 30, 40),
			BorderSizePixel = 0,
			ZIndex = 6,
			Parent = head,
		})
	end
	Kit.new("Frame", {
		Name = "Mouth",
		Size = UDim2.fromScale(0.22, 0.04),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.86),
		BackgroundColor3 = Color3.fromRGB(30, 30, 40),
		BorderSizePixel = 0,
		ZIndex = 6,
		Parent = head,
	})

	local cue = Kit.label({
		Name = "Cue",
		Size = UDim2.fromScale(0.9, 0.13),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.55),
		Text = "HE BLINKED! NOW!",
		TextScaled = true,
		TextColor3 = UITheme.Colors.Gold,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 0,
		Visible = false,
		ZIndex = 25,
		Parent = area,
	})

	-- You: one eye at the bottom -------------------------------------------
	local you = Kit.new("Frame", {
		Name = "You",
		Size = UDim2.fromScale(0.34, 0.2),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.9),
		BackgroundColor3 = Color3.fromRGB(20, 22, 46),
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = area,
	})
	Kit.corner(you, 14)
	Kit.stroke(you, ICE, 2, 0.3)
	local myEye = makeEye(you, UDim2.fromScale(0.62, 0.5), 0.6, ICE, Color3.fromRGB(205, 160, 130))
	Kit.label({
		Size = UDim2.fromScale(0.3, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.17, 0.5),
		Text = "YOU",
		TextScaled = true,
		TextColor3 = WHITE,
		TextStrokeTransparency = 0,
		ZIndex = 5,
		Parent = you,
	})
	Kit.label({
		Size = UDim2.fromScale(0.8, 0.07),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.995),
		Text = ("%s only when HE BLINKS"):format(ctx.pressWord),
		TextScaled = true,
		ZIndex = 4,
		Parent = area,
	}, UITheme.Tags.SubtleLabel)

	intro(area, ("DON'T BLINK 👁️\n%s ONLY when HE blinks"):format(ctx.pressWord), UDim2.fromScale(0.5, 0.58))

	-- Schedule ------------------------------------------------------------
	local blinkTimes = {}
	local windows = {}
	do
		local t = INTRO_SECONDS + ctx.rng:NextNumber(FIRST_BLINK[1], FIRST_BLINK[2])
		for i = 1, BLINKS do
			local window = WINDOW_START + (WINDOW_END - WINDOW_START) * (i - 1) / math.max(BLINKS - 1, 1)
			blinkTimes[i] = t
			windows[i] = window
			t += window + ctx.rng:NextNumber(BLINK_GAP[1], BLINK_GAP[2])
		end
	end
	local duration = blinkTimes[BLINKS] + windows[BLINKS] + OUTRO_SECONDS

	local elapsed = 0
	local blinkIndex = 0 -- latest blink that has started
	local blinkOpen = false -- rival's eyes are shut right now and not yet caught
	local rivalClosed = false
	local hits = 0
	local falses = 0
	local lastFalseAt = -math.huge
	local lookAt = Vector2.new(0, 0) -- where your iris drifts (toward distractions)

	local function updateStatus()
		ctx.setStatus(if falses > 0 then ("MOGGED %d/%d · 😭 %d"):format(hits, BLINKS, falses) else ("MOGGED %d/%d"):format(hits, BLINKS))
	end
	updateStatus()

	local function myBlink()
		setLid(myEye, 1)
		task.delay(0.16, function()
			if myEye.lid.Parent then
				setLid(myEye, 0)
			end
		end)
	end

	ctx.onPress(function()
		if ctx.cancelled then
			return
		end
		myBlink()
		if blinkOpen then
			blinkOpen = false
			hits += 1
			local reaction = elapsed - blinkTimes[blinkIndex]
			local instant = reaction <= INSTANT_REACTION
			Sound.play("reward")
			ctx.flash(UITheme.Colors.Gold, 0.3)
			ctx.shake(6, 0.2)
			ctx.burst(UDim2.fromScale(0.5, 0.26), UITheme.Colors.Gold, 14)
			ctx.feedback(if instant then "INSTANT MOG! 🗿" else "MOGGED! 🗿", UITheme.Colors.Gold, UDim2.fromScale(0.5, 0.55), 34)
			cue.Visible = false
			Kit.pop(head, 0.9)
		elseif elapsed - lastFalseAt >= FALSE_BLINK_COOLDOWN then
			lastFalseAt = elapsed
			falses += 1
			Sound.play("error")
			ctx.flash(UITheme.Colors.Danger, 0.3)
			ctx.shake(9, 0.25)
			ctx.feedback("YOU BLINKED 😭", UITheme.Colors.Danger, UDim2.fromScale(0.5, 0.55), 32)
		end
		updateStatus()
	end)

	local nextDistractionAt = INTRO_SECONDS * 0.8
	local lastSide = 1
	local function spawnDistraction()
		local pick = DISTRACTIONS[ctx.rng:NextInteger(1, #DISTRACTIONS)]
		lastSide = -lastSide
		local x = 0.5 + lastSide * ctx.rng:NextNumber(0.2, 0.3)
		local y = ctx.rng:NextNumber(0.5, 0.7)
		local card = Kit.new("Frame", {
			Name = "Distraction",
			Size = UDim2.fromScale(0.4, 0.13),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(x, y),
			Rotation = ctx.rng:NextNumber(-8, 8),
			BackgroundColor3 = Color3.fromRGB(70, 50, 120),
			BorderSizePixel = 0,
			ZIndex = 12,
			Parent = area,
		})
		Kit.corner(card, 12)
		Kit.stroke(card, UITheme.Colors.Magenta, 2, 0.2)
		Kit.label({
			Size = UDim2.fromScale(0.26, 0.9),
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.02, 0.5),
			Text = pick[1],
			TextScaled = true,
			ZIndex = 13,
			Parent = card,
		})
		local text = Kit.label({
			Size = UDim2.fromScale(0.7, 0.8),
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.28, 0.5),
			Text = pick[2],
			TextScaled = true,
			TextWrapped = true,
			TextColor3 = WHITE,
			TextStrokeTransparency = 0.3,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 13,
			Parent = card,
		})
		Kit.pop(card, 0.4)
		Sound.play("notify")
		lookAt = Vector2.new(lastSide * 0.18, (y - 0.6) * 0.5)
		task.delay(DISTRACTION_LIFETIME, function()
			if not card.Parent then
				return
			end
			local info = TweenInfo.new(0.2)
			TweenService:Create(card, info, { BackgroundTransparency = 1 }):Play()
			TweenService:Create(text, info, { TextTransparency = 1 }):Play()
			task.delay(0.2, function()
				card:Destroy()
			end)
		end)
	end

	while not ctx.cancelled and elapsed < duration do
		local dt = math.min(ctx.step(), 0.1)
		elapsed += dt
		ctx.setProgress(1 - elapsed / duration)

		-- Rival blinks
		local nextBlink = blinkTimes[blinkIndex + 1]
		if nextBlink and elapsed >= nextBlink then
			blinkIndex += 1
			blinkOpen = true
			rivalClosed = true
			for _, eye in rivalEyes do
				setLid(eye, 1)
			end
			cue.Visible = true
			Kit.pop(cue, 0.6)
			-- Clear the stage so the cue is unmissable.
			for _, child in area:GetChildren() do
				if child.Name == "Distraction" then
					child:Destroy()
				end
			end
			Sound.play("shake")
		end
		local current = blinkTimes[blinkIndex]
		if current and elapsed >= current + windows[blinkIndex] and rivalClosed then
			rivalClosed = false
			for _, eye in rivalEyes do
				setLid(eye, 0)
			end
			cue.Visible = false
			if blinkOpen then
				blinkOpen = false
				Sound.play("click")
				ctx.feedback("TOO SLOW", UITheme.Colors.Danger, UDim2.fromScale(0.5, 0.55), 30)
			end
		end
		if cue.Visible then
			cue.Rotation = math.sin(elapsed * 30) * 4
		end

		-- Distractions (not while the window is open, so the cue stays clear)
		if elapsed >= nextDistractionAt and elapsed < duration - 0.6 then
			if not blinkOpen then
				spawnDistraction()
			end
			nextDistractionAt = elapsed + ctx.rng:NextNumber(DISTRACTION_GAP[1], DISTRACTION_GAP[2])
		end

		-- Irises: the rival's are locked on you (tiny tremor); yours get pulled.
		for _, eye in rivalEyes do
			eye.iris.Position = UDim2.fromScale(0.5 + math.sin(elapsed * 23) * 0.01, 0.55)
		end
		lookAt *= math.max(1 - dt * 1.5, 0)
		myEye.iris.Position = UDim2.fromScale(0.5 + lookAt.X, 0.5 + lookAt.Y)
	end

	return math.clamp((hits - falses * FALSE_BLINK_PENALTY) / BLINKS, 0, 1)
end

return StareDown
