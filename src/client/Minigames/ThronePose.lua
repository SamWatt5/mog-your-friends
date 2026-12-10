-- sm_throne "Throne Pose": the photographer calls a pose (left card). Your
-- pose reel spins on the throne; press to stop it with the called pose in
-- the gold centre slot before the camera FLASHES. 4 rounds; the reel spins
-- faster and the flash comes sooner each round. Score = matched poses.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local INTRO_SECONDS = 1.1
local ROUNDS = 4
local REEL_SPEED = { 3.0, 3.8, 4.6, 5.4 } -- poses per second
local FLASH_TIME = { 2.3, 2.05, 1.85, 1.65 } -- seconds before the camera fires
local SNAP_SECONDS = 0.12
local REST_SECONDS = 0.55
local SLOT_HEIGHT = 1 / 3 -- of the reel window

local NIGHT_TOP = Color3.fromRGB(16, 26, 62)
local NIGHT_BOTTOM = Color3.fromRGB(58, 32, 104)
local ICE = Color3.fromRGB(150, 225, 255)
local PURPLE = Color3.fromRGB(160, 110, 255)
local GOLD = Color3.fromRGB(255, 205, 80)
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local POSES = {
	{ "🗿", "MOG STARE" },
	{ "💪", "FLEX" },
	{ "🤫", "MEWING" },
	{ "👑", "KING" },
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

local ThronePose = {}

function ThronePose.run(ctx): number
	local area = ctx.area
	backdrop(area)

	-- Target card (left) -------------------------------------------------------
	local target = Kit.new("Frame", {
		Name = "Target",
		Size = UDim2.fromScale(0.27, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.16, 0.46),
		BackgroundColor3 = Color3.fromRGB(22, 26, 56),
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = area,
	})
	Kit.corner(target, 16)
	local targetStroke = Kit.stroke(target, ICE, 3)
	Kit.label({
		Size = UDim2.fromScale(0.9, 0.16),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.04),
		Text = "STRIKE:",
		TextScaled = true,
		TextColor3 = ICE,
		TextStrokeTransparency = 0,
		ZIndex = 4,
		Parent = target,
	})
	local targetIcon = Kit.label({
		Size = UDim2.fromScale(0.9, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Text = "❔",
		TextScaled = true,
		ZIndex = 4,
		Parent = target,
	})
	local targetName = Kit.label({
		Size = UDim2.fromScale(0.94, 0.16),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.96),
		Text = "",
		TextScaled = true,
		TextColor3 = WHITE,
		TextStrokeTransparency = 0,
		ZIndex = 4,
		Parent = target,
	})

	-- Throne + pose reel (middle) ---------------------------------------------
	local throne = Kit.new("Frame", {
		Name = "Throne",
		Size = UDim2.fromScale(0.36, 0.74),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.55, 0.5),
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		ZIndex = 2,
		Parent = area,
	})
	Kit.corner(throne, 20)
	Kit.stroke(throne, GOLD, 4)
	Kit.new("UIGradient", {
		Color = ColorSequence.new(Color3.fromRGB(110, 70, 200), Color3.fromRGB(40, 22, 90)),
		Rotation = 90,
		Parent = throne,
	})
	Kit.label({
		Size = UDim2.fromScale(0.5, 0.2),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0),
		Text = "👑",
		TextScaled = true,
		ZIndex = 8,
		Parent = throne,
	})
	local reel = Kit.new("Frame", {
		Name = "Reel",
		Size = UDim2.fromScale(0.84, 0.86),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		BackgroundColor3 = Color3.fromRGB(12, 12, 30),
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 3,
		Parent = throne,
	})
	Kit.corner(reel, 14)
	-- Top/bottom slots are dimmed so the centre one reads as "the pose".
	for _, y in { 0, 1 } do
		local shade = Kit.new("Frame", {
			Size = UDim2.fromScale(1, SLOT_HEIGHT),
			AnchorPoint = Vector2.new(0, y),
			Position = UDim2.fromScale(0, y),
			BackgroundColor3 = BLACK,
			BackgroundTransparency = 0.3,
			BorderSizePixel = 0,
			ZIndex = 6,
			Parent = reel,
		})
		shade:SetAttribute("Shade", true)
	end
	local slots: { TextLabel } = {}
	for _ = -2, 2 do
		table.insert(
			slots,
			Kit.label({
				Size = UDim2.fromScale(0.9, SLOT_HEIGHT * 0.92),
				AnchorPoint = Vector2.new(0.5, 0.5),
				Text = "",
				TextScaled = true,
				ZIndex = 5,
				Parent = reel,
			})
		)
	end
	local band = Kit.new("Frame", {
		Name = "Band",
		Size = UDim2.new(1.04, 0, SLOT_HEIGHT * 0.86, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		BackgroundTransparency = 1,
		ZIndex = 7,
		Parent = throne,
	})
	Kit.corner(band, 10)
	local bandStroke = Kit.stroke(band, GOLD, 4)

	-- Camera + flash timer (right) ----------------------------------------------
	local camera = Kit.label({
		Name = "Camera",
		Size = UDim2.fromScale(0.18, 0.2),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.88, 0.28),
		Text = "📸",
		TextScaled = true,
		ZIndex = 3,
		Parent = area,
	})
	local fuseBack = Kit.new("Frame", {
		Name = "Fuse",
		Size = UDim2.fromScale(0.06, 0.4),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.88, 0.42),
		BackgroundColor3 = Color3.fromRGB(20, 22, 44),
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = area,
	})
	Kit.corner(fuseBack, 8)
	Kit.stroke(fuseBack, PURPLE, 2, 0.2)
	local fuse = Kit.new("Frame", {
		Size = UDim2.fromScale(1, 1),
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		BackgroundColor3 = ICE,
		BorderSizePixel = 0,
		ZIndex = 4,
		Parent = fuseBack,
	})
	Kit.corner(fuse, 8)
	Kit.label({
		Size = UDim2.fromScale(0.16, 0.06),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.88, 0.84),
		Text = "FLASH",
		TextScaled = true,
		TextColor3 = WHITE,
		TextStrokeTransparency = 0,
		ZIndex = 4,
		Parent = area,
	})
	Kit.label({
		Size = UDim2.fromScale(0.9, 0.07),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.995),
		Text = ("%s to stop the reel on the called pose"):format(ctx.pressWord),
		TextScaled = true,
		ZIndex = 4,
		Parent = area,
	}, UITheme.Tags.SubtleLabel)

	intro(area, ("%s to STOP on the matching pose\nbefore the 📸 FLASH"):format(ctx.pressWord), UDim2.fromScale(0.5, 0.5))

	-- Reel state ------------------------------------------------------------------
	local pos = ctx.rng:NextNumber(0, #POSES)
	local function poseAt(index: number)
		return POSES[(index % #POSES) + 1]
	end
	local function drawReel()
		local base = math.floor(pos)
		for k = -2, 2 do
			local j = base + k
			local label = slots[k + 3]
			label.Text = poseAt(j)[1]
			label.Position = UDim2.fromScale(0.5, 0.5 + (pos - j) * SLOT_HEIGHT)
		end
	end
	local function centrePose(): number
		return (math.floor(pos + 0.5) % #POSES) + 1
	end

	local pressQueued = false
	ctx.onPress(function()
		pressQueued = true
	end)

	local elapsed = 0
	local function frame(): number
		local dt = math.min(ctx.step(), 0.1)
		elapsed += dt
		return dt
	end

	-- Intro: the reel idles slowly; no target yet.
	while not ctx.cancelled and elapsed < INTRO_SECONDS + 0.2 do
		pos += frame() * 1.5
		drawReel()
	end
	pressQueued = false

	local total = 0
	local lastTarget = 0
	for round = 1, ROUNDS do
		if ctx.cancelled then
			break
		end
		ctx.setStatus(("POSE %d/%d"):format(round, ROUNDS))
		local want = ctx.rng:NextInteger(1, #POSES - 1)
		if want >= lastTarget and lastTarget > 0 then
			want += 1
		end
		lastTarget = want
		targetIcon.Text = POSES[want][1]
		targetName.Text = POSES[want][2]
		targetStroke.Color = ICE
		Kit.pop(target, 0.7)
		Sound.play("notify")

		-- Spin until the press or the flash.
		local roundStart = elapsed
		local speed = REEL_SPEED[round]
		local stopped = false
		pressQueued = false
		while not ctx.cancelled do
			local dt = frame()
			local t = elapsed - roundStart
			if pressQueued then
				pressQueued = false
				stopped = true
				break
			end
			if t >= FLASH_TIME[round] then
				break
			end
			pos += speed * dt
			drawReel()
			local left = 1 - t / FLASH_TIME[round]
			fuse.Size = UDim2.fromScale(1, left)
			fuse.BackgroundColor3 = if left < 0.3 then UITheme.Colors.Danger else ICE
			camera.Rotation = if left < 0.3 then math.sin(elapsed * 40) * 8 else 0
			local matching = centrePose() == want
			bandStroke.Color = if matching then UITheme.Colors.Success else GOLD
			ctx.setProgress(1 - ((round - 1) + math.min(t / FLASH_TIME[round], 1)) / ROUNDS)
		end
		if ctx.cancelled then
			break
		end

		-- Snap the reel onto the nearest pose.
		if stopped then
			Sound.play("click")
			local from = pos
			local to = math.floor(pos + 0.5)
			local snapStart = elapsed
			while not ctx.cancelled and elapsed - snapStart < SNAP_SECONDS do
				frame()
				local a = math.min((elapsed - snapStart) / SNAP_SECONDS, 1)
				pos = from + (to - from) * a
				drawReel()
			end
			pos = to
			drawReel()
			Kit.pop(slots[3], 0.7)
		end
		if ctx.cancelled then
			break
		end

		-- FLASH.
		camera.Rotation = 0
		ctx.flash(WHITE, 0.85)
		Kit.pop(camera, 1.3)
		local got = centrePose()
		local at = UDim2.fromScale(0.55, 0.1)
		if stopped and got == want then
			total += 1
			Sound.play("reward")
			ctx.shake(7, 0.2)
			ctx.burst(UDim2.fromScale(0.55, 0.5), GOLD, 16)
			ctx.feedback(if round == ROUNDS then "SIGMA SHOT 👑" else "MOGGED THE PIC", GOLD, at, 30)
			bandStroke.Color = UITheme.Colors.Success
			targetStroke.Color = UITheme.Colors.Success
		else
			Sound.play("error")
			ctx.shake(10, 0.3)
			ctx.feedback(if stopped then "WRONG POSE 💀" else "BLURRY 📸", UITheme.Colors.Danger, at, 30)
			bandStroke.Color = UITheme.Colors.Danger
			targetStroke.Color = UITheme.Colors.Danger
		end
		fuse.Size = UDim2.fromScale(1, 0)
		if not ctx.wait(REST_SECONDS) then
			break
		end
		fuse.Size = UDim2.fromScale(1, 1)
		fuse.BackgroundColor3 = ICE
		bandStroke.Color = GOLD
	end

	return math.clamp(total / ROUNDS, 0, 1)
end

return ThronePose
