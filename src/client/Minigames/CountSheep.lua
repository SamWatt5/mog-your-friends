-- sleep_schedule variant "Count the Sheep": sheep trot across the night
-- and hop the fence. Press (tap anywhere / Space / Ⓐ) while a sheep in
-- SUNGLASSES is over the fence to count it; pressing on a normie sheep is
-- a penalty. Peak-of-the-jump presses count as Perfect.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local SHEEP_COUNT = 9
local COOL_COUNT = 4
local SPEED = 0.55 -- stage widths / second
local START_X = -0.1
local FENCE_X = 0.5
local ZONE_HALF = 0.14 -- press window around the fence (x distance)
local APEX_HALF = 0.05 -- this close to the fence = perfect
local JUMP_HALF = 0.18 -- jump arc half-width
local JUMP_HEIGHT = 0.26
local GROUND_Y = 0.8 -- sheep center line
local NORMIE_PENALTY = 0.5

local SKY_TOP = Color3.fromRGB(20, 18, 52)
local SKY_BOTTOM = Color3.fromRGB(58, 40, 110)
local GRASS = Color3.fromRGB(40, 110, 70)
local WOOD = Color3.fromRGB(150, 98, 52)

type Sheep = {
	label: TextLabel,
	cool: boolean,
	spawnAt: number,
	resolved: boolean, -- counted, penalised, or passed
	wasInZone: boolean,
}

local CountSheep = {}
CountSheep.title = "Count the Sheep"
CountSheep.hint = "Only count sheep wearing shades 😎 - tap as they jump the fence!"

local function rect(parent: Instance, props: { [string]: any }): Frame
	props.BorderSizePixel = 0
	props.Parent = parent
	return Kit.new("Frame", props)
end

function CountSheep.run(ctx): number
	local area = ctx.area

	local sky = rect(area, {
		Name = "Sky",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		ClipsDescendants = true,
	})
	Kit.corner(sky, 14)
	Kit.new("UIGradient", { Color = ColorSequence.new(SKY_TOP, SKY_BOTTOM), Rotation = 90, Parent = sky })

	Kit.label({
		Size = UDim2.fromScale(0.14, 0.18),
		Position = UDim2.fromScale(0.82, 0.04),
		Text = "🌙",
		TextScaled = true,
		ZIndex = 2,
		Parent = sky,
	})
	for i = 1, 14 do
		local s = ctx.rng:NextInteger(3, 6)
		local star = rect(sky, {
			Size = UDim2.fromOffset(s, s),
			Position = UDim2.fromScale(ctx.rng:NextNumber(0.02, 0.95), ctx.rng:NextNumber(0.03, 0.5)),
			BackgroundColor3 = Color3.fromRGB(255, 250, 220),
			BackgroundTransparency = if i % 3 == 0 then 0.5 else 0.1,
			ZIndex = 2,
		})
		Kit.corner(star, s)
	end

	local counter = Kit.label({
		Size = UDim2.fromScale(0.7, 0.1),
		Position = UDim2.fromScale(0.04, 0.05),
		Text = "🐑 0",
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 3,
		Parent = sky,
	}, UITheme.Tags.Title)
	Kit.new("UITextSizeConstraint", { MaxTextSize = 34, Parent = counter })

	rect(sky, {
		Name = "Grass",
		Size = UDim2.fromScale(1, 1 - GROUND_Y - 0.03),
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		BackgroundColor3 = GRASS,
		ZIndex = 2,
	})

	-- Fence: two posts and two rails; the glow ring shows the press window.
	local fence = rect(sky, {
		Name = "Fence",
		Size = UDim2.fromScale(0.1, 0.17),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(FENCE_X, GROUND_Y + 0.06),
		BackgroundTransparency = 1,
		ZIndex = 4,
	})
	for _, x in { 0, 0.82 } do
		rect(fence, { Size = UDim2.fromScale(0.18, 1), Position = UDim2.fromScale(x, 0), BackgroundColor3 = WOOD, ZIndex = 4 })
	end
	for _, y in { 0.18, 0.58 } do
		rect(fence, { Size = UDim2.fromScale(1, 0.16), Position = UDim2.fromScale(0, y), BackgroundColor3 = WOOD, ZIndex = 4 })
	end
	local zone = rect(sky, {
		Name = "Zone",
		Size = UDim2.fromScale(ZONE_HALF * 2, GROUND_Y - 0.2),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(FENCE_X, 0.2),
		BackgroundColor3 = UITheme.Colors.Gold,
		BackgroundTransparency = 0.92,
		ZIndex = 2,
	})
	Kit.corner(zone, 12)
	local zoneStroke = Kit.stroke(zone, UITheme.Colors.Gold, 2, 0.6)

	-- Schedule (seeded): spawn times and which sheep are cool.
	local sheep: { Sheep } = {}
	local t = 0.15
	for _ = 1, SHEEP_COUNT do
		table.insert(sheep, { label = nil :: any, cool = false, spawnAt = t, resolved = false, wasInZone = false })
		t += ctx.rng:NextNumber(0.46, 0.66)
	end
	local cool = 0
	while cool < COOL_COUNT do
		local index = ctx.rng:NextInteger(1, SHEEP_COUNT)
		if not sheep[index].cool then
			sheep[index].cool = true
			cool += 1
		end
	end
	local lastZoneExit = sheep[SHEEP_COUNT].spawnAt + (FENCE_X + ZONE_HALF - START_X) / SPEED
	local endTime = lastZoneExit + 0.35

	local function xOf(s: Sheep, now: number): number
		return START_X + (now - s.spawnAt) * SPEED
	end

	local function spawn(s: Sheep)
		local label = Kit.label({
			Name = if s.cool then "CoolSheep" else "Sheep",
			Size = UDim2.fromScale(0.16, 0.16),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(START_X, GROUND_Y),
			Text = "🐑",
			TextScaled = true,
			ZIndex = 6,
			Parent = sky,
		})
		Kit.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = label })
		if s.cool then
			Kit.label({
				Size = UDim2.fromScale(0.62, 0.42),
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.3, 0.3),
				Text = "🕶️",
				TextScaled = true,
				ZIndex = 7,
				Parent = label,
			})
		end
		s.label = label
	end

	local score = 0
	local counted = 0
	local penalties = 0

	local function setCounter()
		counter.Text = ("🐑 %d"):format(counted)
		ctx.setStatus(("COOL SHEEP %d/%d"):format(counted, COOL_COUNT))
	end
	setCounter()

	local startClock = os.clock()
	ctx.onPress(function()
		local now = os.clock() - startClock
		local best: Sheep? = nil
		local bestDist = math.huge
		for _, s in sheep do
			if s.label and not s.resolved then
				local d = math.abs(xOf(s, now) - FENCE_X)
				if d <= ZONE_HALF and d < bestDist then
					best, bestDist = s, d
				end
			end
		end
		if not best then
			return -- empty press: harmless, but no sheep for you
		end
		best.resolved = true
		local pos = best.label.Position
		if best.cool then
			counted += 1
			if bestDist <= APEX_HALF then
				score += 1
				Sound.play("reward")
				ctx.flash(UITheme.Colors.Gold, 0.2)
				ctx.burst(pos, UITheme.Colors.Gold, 12)
				ctx.feedback("SHEEPMAXXED", UITheme.Colors.Gold, UDim2.fromScale(FENCE_X, 0.3), 30)
			else
				score += 0.8
				Sound.play("pop")
				ctx.burst(pos, UITheme.Colors.TextPrimary, 7)
				ctx.feedback("COUNTED", UITheme.Colors.Success, UDim2.fromScale(FENCE_X, 0.3), 28)
			end
			Kit.pop(counter, 0.8)
			Kit.pop(best.label, 1.3)
		else
			penalties += 1
			Sound.play("error")
			ctx.shake(7, 0.25)
			ctx.flash(UITheme.Colors.Danger, 0.25)
			ctx.feedback("NORMIE SHEEP", UITheme.Colors.Danger, UDim2.fromScale(FENCE_X, 0.3), 28)
			best.label.TextTransparency = 0.5
		end
		setCounter()
	end)

	local nextSpawn = 1
	while not ctx.cancelled do
		ctx.step()
		local now = os.clock() - startClock
		if now >= endTime then
			break
		end
		ctx.setProgress(1 - now / endTime)

		while nextSpawn <= SHEEP_COUNT and now >= sheep[nextSpawn].spawnAt do
			spawn(sheep[nextSpawn])
			nextSpawn += 1
		end

		local coolInZone = false
		for _, s in sheep do
			local label = s.label
			if not label then
				continue
			end
			local x = xOf(s, now)
			if x > 1.2 then
				if label.Parent then
					label:Destroy()
				end
				continue
			end
			local k = (x - FENCE_X) / JUMP_HALF
			local lift = if math.abs(k) < 1 then JUMP_HEIGHT * (1 - k * k) else 0
			local bob = if lift == 0 then math.abs(math.sin(now * 14 + s.spawnAt * 5)) * 0.02 else 0
			label.Position = UDim2.fromScale(x, GROUND_Y - lift - bob)
			label.Rotation = if math.abs(k) < 1 then -k * 18 else 0

			local inZone = math.abs(x - FENCE_X) <= ZONE_HALF
			if inZone and s.cool and not s.resolved then
				coolInZone = true
			end
			if s.wasInZone and not inZone and not s.resolved then
				s.resolved = true
				if s.cool then
					Sound.play("error")
					ctx.feedback("MISSED ONE", UITheme.Colors.Danger, UDim2.fromScale(0.78, 0.36), 24)
				end
			end
			s.wasInZone = inZone
		end
		zone.BackgroundTransparency = if coolInZone then 0.75 else 0.92
		zoneStroke.Transparency = if coolInZone then 0 else 0.6
	end

	if ctx.cancelled then
		return 0
	end
	if counted == COOL_COUNT and penalties == 0 then
		counter.Text = "🐑 💤 SLEEPMAXXED"
		Kit.pop(counter, 0.7)
		Sound.play("reward")
		ctx.wait(0.3)
	end
	return math.clamp((score - penalties * NORMIE_PENALTY) / COOL_COUNT, 0, 1)
end

return CountSheep
