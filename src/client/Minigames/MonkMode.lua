-- sm_monk "Monk Mode": a conveyor of temptations slides past the meditating
-- monk. GRAB the grind (books, weights - green cards) and IGNORE the
-- distractions (phone, junk food - red cards). Touch/mouse: tap the good
-- items directly. Keyboard/gamepad: press while a good item is inside the
-- gold GRAB box in the middle. Score = good items grabbed, minus bad grabs
-- and empty presses.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local INTRO_SECONDS = 1.1
local DURATION = 7.5
local SPEED_START = 0.4 -- area widths per second
local SPEED_END = 0.62
local INTERVAL_START = 0.85
local INTERVAL_END = 0.56
local GOOD_CHANCE = 0.55
local LANE_Y = 0.58
local ITEM_HEIGHT = 0.22 -- share of the area height
local ZONE_WIDTH = 0.24
local ZONE_REACH = 0.13 -- item centre this close to the middle = in the box
local START_X = 1.12
local END_X = -0.12
local BAD_PENALTY = 1
local WHIFF_PENALTY = 0.25
local WHIFF_COOLDOWN = 0.25

local NIGHT_TOP = Color3.fromRGB(16, 26, 62)
local NIGHT_BOTTOM = Color3.fromRGB(58, 32, 104)
local ICE = Color3.fromRGB(150, 225, 255)
local PURPLE = Color3.fromRGB(160, 110, 255)
local GOOD_CARD = Color3.fromRGB(28, 96, 78)
local BAD_CARD = Color3.fromRGB(110, 32, 58)
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local GOOD_ITEMS = { { "📚", "BOOKS" }, { "🏋️", "LIFT" }, { "📖", "STUDY" }, { "🥦", "GREENS" } }
local BAD_ITEMS = { { "📱", "DMs" }, { "🍔", "JUNK" }, { "🎮", "1 MORE GAME" }, { "🍩", "DONUT" }, { "🔔", "NOTIF" } }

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

type Item = {
	button: ImageButton,
	good: boolean,
	x: number,
	speed: number,
	done: boolean,
}

local MonkMode = {}

function MonkMode.run(ctx): number
	ctx.setPadEnabled(false)
	local area = ctx.area
	backdrop(area)
	local touch = ctx.input == "touch"

	-- Monk + aura at the top ------------------------------------------------
	local aura = Kit.new("Frame", {
		Name = "Aura",
		Size = UDim2.fromScale(0.3, 0.3),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.2),
		BackgroundColor3 = ICE,
		BackgroundTransparency = 0.85,
		BorderSizePixel = 0,
		ZIndex = 2,
		Parent = area,
	})
	Kit.new("UIAspectRatioConstraint", { DominantAxis = Enum.DominantAxis.Height, Parent = aura })
	Kit.corner(aura, 9999)
	local auraStroke = Kit.stroke(aura, ICE, 3, 0.5)
	local monk = Kit.label({
		Name = "Monk",
		Size = UDim2.fromScale(0.3, 0.26),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.2),
		Text = "🧘",
		TextScaled = true,
		ZIndex = 3,
		Parent = area,
	})

	-- Conveyor + grab box ----------------------------------------------------
	local track = Kit.new("Frame", {
		Name = "Track",
		Size = UDim2.new(1, 0, ITEM_HEIGHT + 0.06, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, LANE_Y),
		BackgroundColor3 = Color3.fromRGB(16, 18, 40),
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		ZIndex = 2,
		Parent = area,
	})
	Kit.stroke(track, PURPLE, 2, 0.4)
	local zone = Kit.new("Frame", {
		Name = "GrabZone",
		Size = UDim2.fromScale(ZONE_WIDTH, ITEM_HEIGHT + 0.12),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, LANE_Y),
		BackgroundColor3 = UITheme.Colors.Gold,
		BackgroundTransparency = 0.88,
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = area,
	})
	Kit.corner(zone, 12)
	local zoneStroke = Kit.stroke(zone, UITheme.Colors.Gold, 4, 0.1)
	zone.Visible = not touch -- touch taps the cards themselves
	Kit.label({
		Size = UDim2.fromScale(0.5, 0.07),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, LANE_Y + (ITEM_HEIGHT + 0.12) / 2 + 0.01),
		Text = if touch then "TAP THE GREEN CARDS" else ("%s IN THE BOX"):format(ctx.pressWord),
		TextScaled = true,
		TextColor3 = UITheme.Colors.Gold,
		TextStrokeTransparency = 0,
		ZIndex = 4,
		Parent = area,
	})
	Kit.label({
		Size = UDim2.fromScale(0.9, 0.07),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.995),
		Text = "GRAB 📚🏋️  ·  IGNORE 📱🍔",
		TextScaled = true,
		ZIndex = 4,
		Parent = area,
	}, UITheme.Tags.SubtleLabel)

	intro(
		area,
		if touch then "TAP 📚🏋️  ·  IGNORE 📱🍔" else ("GRAB 📚🏋️  ·  IGNORE 📱🍔\n%s or click when it's in the box"):format(ctx.pressWord),
		UDim2.fromScale(0.5, 0.86)
	)

	local items: { Item } = {}
	local spawnedCount = 0
	local grabbed = 0
	local missed = 0
	local badGrabs = 0
	local whiffs = 0
	local streak = 0
	local lastWhiffAt = -math.huge
	local elapsed = 0

	local function updateStatus()
		ctx.setStatus(("GRIND %d · 📱 %d"):format(grabbed, badGrabs))
	end
	updateStatus()

	local function grab(item: Item)
		if item.done or ctx.cancelled then
			return
		end
		item.done = true
		local button = item.button
		local at = UDim2.fromScale(item.x, LANE_Y)
		if item.good then
			grabbed += 1
			streak += 1
			Sound.play("pop")
			ctx.burst(at, UITheme.Colors.Success, 10)
			ctx.feedback(if streak >= 3 then "LOCKED IN 🔒" else "+GRIND", UITheme.Colors.Success, UDim2.fromScale(item.x, LANE_Y - 0.2), 28)
			Kit.pop(monk, 0.8)
			local fly = TweenService:Create(button, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Position = UDim2.fromScale(0.5, 0.2),
				Size = UDim2.fromScale(ITEM_HEIGHT * 0.3, ITEM_HEIGHT * 0.3),
				BackgroundTransparency = 1,
			})
			fly:Play()
			fly.Completed:Connect(function()
				button:Destroy()
			end)
		else
			badGrabs += 1
			streak = 0
			Sound.play("error")
			ctx.flash(UITheme.Colors.Danger, 0.3)
			ctx.shake(9, 0.25)
			ctx.feedback("DISTRACTED 📱", UITheme.Colors.Danger, UDim2.fromScale(0.5, LANE_Y - 0.2), 30)
			local drop = TweenService:Create(button, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Position = UDim2.fromScale(item.x, 1.2),
				Rotation = 40,
			})
			drop:Play()
			drop.Completed:Connect(function()
				button:Destroy()
			end)
		end
		updateStatus()
	end

	local function spawnItem()
		spawnedCount += 1
		local good = spawnedCount == 1 or ctx.rng:NextNumber() < GOOD_CHANCE
		local list = if good then GOOD_ITEMS else BAD_ITEMS
		local pick = list[ctx.rng:NextInteger(1, #list)]
		local alpha = math.clamp(elapsed / DURATION, 0, 1)
		local button = Kit.new("ImageButton", {
			Name = if good then "Good" else "Bad",
			Size = UDim2.fromScale(ITEM_HEIGHT, ITEM_HEIGHT),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(START_X, LANE_Y),
			BackgroundColor3 = if good then GOOD_CARD else BAD_CARD,
			AutoButtonColor = false,
			Selectable = false,
			BorderSizePixel = 0,
			ZIndex = 6,
			Parent = area,
		})
		Kit.new("UIAspectRatioConstraint", { DominantAxis = Enum.DominantAxis.Height, Parent = button })
		Kit.corner(button, 14)
		Kit.stroke(button, if good then UITheme.Colors.Success else UITheme.Colors.Danger, 3)
		Kit.label({
			Size = UDim2.fromScale(0.8, 0.66),
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.04),
			Text = pick[1],
			TextScaled = true,
			ZIndex = 7,
			Parent = button,
		})
		Kit.label({
			Size = UDim2.fromScale(0.92, 0.26),
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(0.5, 0.97),
			Text = pick[2],
			TextScaled = true,
			TextColor3 = WHITE,
			TextStrokeTransparency = 0,
			ZIndex = 7,
			Parent = button,
		})
		local item: Item = {
			button = button,
			good = good,
			x = START_X,
			speed = SPEED_START + (SPEED_END - SPEED_START) * alpha,
			done = false,
		}
		button.Activated:Connect(function()
			grab(item)
		end)
		table.insert(items, item)
	end

	local function inZone(): Item?
		local best, bestDistance = nil, ZONE_REACH
		for _, item in items do
			if not item.done then
				local distance = math.abs(item.x - 0.5)
				if distance <= bestDistance then
					best, bestDistance = item, distance
				end
			end
		end
		return best
	end

	ctx.onPress(function()
		if ctx.cancelled then
			return
		end
		local item = inZone()
		if item then
			grab(item)
		elseif elapsed - lastWhiffAt >= WHIFF_COOLDOWN then
			lastWhiffAt = elapsed
			whiffs += 1
			streak = 0
			Sound.play("click")
			Kit.pop(zone, 1.15)
			ctx.feedback("EMPTY BOX", UITheme.Colors.TextSecondary, UDim2.fromScale(0.5, LANE_Y - 0.2), 24)
		end
	end)

	-- Stop spawning in time for the last item to clear the box.
	local spawnUntil = DURATION - (START_X - (0.5 - ZONE_REACH)) / SPEED_END
	local nextSpawnAt = 0
	while not ctx.cancelled and elapsed < DURATION do
		local dt = math.min(ctx.step(), 0.1)
		elapsed += dt
		local alpha = elapsed / DURATION
		ctx.setProgress(1 - alpha)

		if elapsed >= nextSpawnAt and elapsed <= spawnUntil then
			spawnItem()
			local interval = INTERVAL_START + (INTERVAL_END - INTERVAL_START) * alpha
			nextSpawnAt = elapsed + interval * ctx.rng:NextNumber(0.9, 1.15)
		end

		for i = #items, 1, -1 do
			local item = items[i]
			if item.done then
				table.remove(items, i)
				continue
			end
			item.x -= item.speed * dt
			item.button.Position = UDim2.fromScale(item.x, LANE_Y + math.sin(elapsed * 5 + i) * 0.01)
			if item.x <= END_X then
				item.done = true
				if item.good then
					missed += 1
					streak = 0
					Sound.play("click")
					ctx.feedback("MISSED", UITheme.Colors.Danger, UDim2.fromScale(0.15, LANE_Y - 0.2), 24)
				end
				item.button:Destroy()
				table.remove(items, i)
			end
		end

		local target = inZone()
		local hot = target ~= nil and not touch
		zoneStroke.Color = if hot and target.good
			then UITheme.Colors.Success
			elseif hot then UITheme.Colors.Danger
			else UITheme.Colors.Gold
		zoneStroke.Thickness = if hot then 6 else 4

		-- Aura glows with the streak.
		local glow = math.clamp(streak / 4, 0, 1)
		aura.BackgroundTransparency = 0.88 - glow * 0.4
		auraStroke.Transparency = 0.5 - glow * 0.5
		aura.Rotation = elapsed * 20
	end

	-- Good items already past the box at the end count as missed.
	if not ctx.cancelled then
		for _, item in items do
			if not item.done and item.good and item.x < 0.5 - ZONE_REACH then
				missed += 1
			end
		end
	end

	local total = grabbed + missed
	if total <= 0 then
		return 0
	end
	return math.clamp((grabbed - badGrabs * BAD_PENALTY - whiffs * WHIFF_PENALTY) / total, 0, 1)
end

return MonkMode
