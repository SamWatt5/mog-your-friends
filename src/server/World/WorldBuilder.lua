-- Builds the whole world at server start, entirely from code so it lives
-- in git (Creator Store decor is cloned from ServerStorage.WorldAssets,
-- with primitive fallbacks when an asset is missing):
--   * golden-hour "main character" lighting: bloom, atmosphere, grading
--   * zone 1, Looksmax Plaza: neon spawn plaza, five grind stations
--     (ProximityPrompts with TaskId + ZoneId), capsule machine and
--     reward/ascend pads (OpenPanel), three zone gates, teleport pads,
--     big leaderboards, trees, lamps, meme signs, clouds, fireflies
--   * zones 2-4 (ZoneConfig): Gym District, Glow-Up Spa, Sigma Summit,
--     each with its own stations paying x zoneMultiplier (ZoneBuilder)
--
-- Prompts are handled on the client (WorldPrompts) so walking up to a
-- station and clicking the TaskBar card share one cooldown and one code
-- path into the server's CompleteTask validation. Zone unlocks, gates
-- and teleports are server-authoritative (ZoneService).

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ZoneConfig = require(ReplicatedStorage.Shared.Config.ZoneConfig)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

local ModelLoader = require(script.Parent.ModelLoader)
local WorldKit = require(script.Parent.WorldKit)
local ZoneService = require(script.Parent.ZoneService)
local ZoneBuilder = require(script.Parent.ZoneBuilder)
require(script.Parent.WorldLeaderboards)

local part, decor, disc = WorldKit.part, WorldKit.decor, WorldKit.disc
local label, billboard, spin = WorldKit.label, WorldKit.billboard, WorldKit.spin

local WorldBuilder = {}

local PLAZA_RADIUS = 70
local OUTER_RADIUS = 132
local GATE_RADIUS = 86
local PLAZA_TOP = 1

-- Hub gate per zone: angle in degrees around the plaza (0 = +X east,
-- 90 = +Z south, -90 = north, behind the stations).
local GATE_ANGLES = {
	gym = 180,
	spa = 0,
	summit = -90,
}

local function polar(radius: number, degrees: number, y: number): Vector3
	local a = math.rad(degrees)
	return Vector3.new(math.cos(a) * radius, y, math.sin(a) * radius)
end

local function setupLighting()
	Lighting.ClockTime = 16.9 -- golden hour: warm, long shadows, still bright
	Lighting.Brightness = 3
	Lighting.Ambient = Color3.fromRGB(90, 70, 110)
	Lighting.OutdoorAmbient = Color3.fromRGB(150, 120, 170)
	Lighting.EnvironmentDiffuseScale = 0.6
	Lighting.EnvironmentSpecularScale = 0.8
	Lighting.GlobalShadows = true

	for _, child in Lighting:GetChildren() do
		if child:IsA("PostEffect") or child:IsA("Atmosphere") or child:IsA("Sky") then
			child:Destroy()
		end
	end

	local atmosphere = Instance.new("Atmosphere")
	atmosphere.Density = 0.28
	atmosphere.Offset = 0.15
	atmosphere.Color = Color3.fromRGB(200, 150, 230)
	atmosphere.Decay = Color3.fromRGB(110, 60, 140)
	atmosphere.Glare = 0.4
	atmosphere.Haze = 1.2
	atmosphere.Parent = Lighting

	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.5
	bloom.Size = 28
	bloom.Threshold = 1.6
	bloom.Parent = Lighting

	local grade = Instance.new("ColorCorrectionEffect")
	grade.Saturation = 0.18
	grade.Contrast = 0.08
	grade.Brightness = 0.02
	grade.TintColor = Color3.fromRGB(255, 240, 255)
	grade.Parent = Lighting

	local rays = Instance.new("SunRaysEffect")
	rays.Intensity = 0.06
	rays.Spread = 0.6
	rays.Parent = Lighting
end

local function buildGround(world: Folder)
	local baseplate = workspace:FindFirstChild("Baseplate")
	if baseplate and baseplate:IsA("BasePart") then
		baseplate.Color = Color3.fromRGB(34, 26, 46)
		baseplate.Material = Enum.Material.Slate
		for _, child in baseplate:GetChildren() do
			if child:IsA("Texture") or child:IsA("Decal") then
				child:Destroy()
			end
		end
	end

	-- Outer promenade ring (gates, boards, trees sit on it).
	disc("Promenade", Vector3.zero, OUTER_RADIUS, 1, 0.5, {
		Color = Color3.fromRGB(38, 30, 52),
		Material = Enum.Material.Slate,
		Parent = world,
	})
	disc("PromenadeRim", Vector3.zero, OUTER_RADIUS + 1.5, 0.8, 0.35, {
		Color = UITheme.Colors.Violet,
		Material = Enum.Material.Neon,
		CastShadow = false,
		Parent = world,
	})

	-- Plaza disc + neon rim.
	disc("Plaza", Vector3.zero, PLAZA_RADIUS, 1, PLAZA_TOP, {
		Color = Color3.fromRGB(48, 38, 66),
		Material = Enum.Material.Marble,
		Parent = world,
	})
	disc("PlazaRim", Vector3.zero, PLAZA_RADIUS + 1.5, 0.9, PLAZA_TOP - 0.15, {
		Color = UITheme.Colors.Magenta,
		Material = Enum.Material.Neon,
		CastShadow = false,
		Parent = world,
	})
	-- Inner spawn circle.
	disc("SpawnRing", Vector3.zero, 13, 1.1, PLAZA_TOP + 0.05, {
		Color = UITheme.Colors.Violet,
		Material = Enum.Material.Neon,
		CastShadow = false,
		Parent = world,
	})
	disc("SpawnPad", Vector3.zero, 11.5, 1.2, PLAZA_TOP + 0.1, {
		Color = Color3.fromRGB(30, 24, 42),
		Material = Enum.Material.Glass,
		Parent = world,
	})

	local spawn = workspace:FindFirstChildOfClass("SpawnLocation")
	if spawn then
		spawn.Transparency = 1
		spawn.CanCollide = false
		spawn.Position = Vector3.new(0, 1.3, 0)
		for _, child in spawn:GetChildren() do
			if child:IsA("Decal") then
				child:Destroy() -- the default spawn decal is what spammed "Asset type does not match"
			end
		end
	end

	-- Neon pillars around the rim with floating orbs (offset half a step so
	-- none stands in front of a gate).
	local pillarCount = 12
	for i = 1, pillarCount do
		local angle = (i / pillarCount) * 360 + 15
		local position = polar(PLAZA_RADIUS - 3, angle, 0)
		local color = i % 2 == 0 and UITheme.Colors.Magenta or UITheme.Colors.Violet
		part({
			Name = "Pillar",
			Size = Vector3.new(3, 16, 3),
			CFrame = CFrame.new(position + Vector3.new(0, 8, 0)),
			Color = Color3.fromRGB(40, 32, 56),
			Material = Enum.Material.Slate,
			Parent = world,
		})
		decor({
			Name = "PillarStrip",
			Size = Vector3.new(3.2, 0.6, 3.2),
			CFrame = CFrame.new(position + Vector3.new(0, 15.2, 0)),
			Color = color,
			Material = Enum.Material.Neon,
			Parent = world,
		})
		local orb = decor({
			ClassName = "Part",
			Shape = Enum.PartType.Ball,
			Name = "Orb",
			Size = Vector3.new(2.4, 2.4, 2.4),
			CFrame = CFrame.new(position + Vector3.new(0, 19, 0)),
			Color = color,
			Material = Enum.Material.Neon,
			Parent = world,
		})
		WorldKit.light(orb, color, 18, 1.5)
		spin(orb, 0, 0.8 + (i % 3) * 0.2)
	end
end

local function buildTitle(world: Folder)
	local anchor = part({
		Name = "TitleAnchor",
		Size = Vector3.new(1, 1, 1),
		CFrame = CFrame.new(0, 56, -PLAZA_RADIUS - 14),
		Transparency = 1,
		CanCollide = false,
		CanTouch = false,
		CanQuery = false,
		Parent = world,
	})
	local gui = billboard(anchor, UDim2.fromScale(80, 16), Vector3.zero, 600)
	gui.LightInfluence = 0
	local title = label(gui, "MOG YOUR FRIENDS", UDim2.fromScale(1, 0.7), UDim2.new(), Color3.new(1, 1, 1), Enum.Font.FredokaOne)
	title.TextStrokeColor3 = UITheme.Colors.Magenta
	title.TextStrokeTransparency = 0
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new(UITheme.Colors.Gold, UITheme.Colors.Magenta)
	gradient.Rotation = 90
	gradient.Parent = title
	label(gui, "grind · hatch · mog", UDim2.fromScale(1, 0.3), UDim2.fromScale(0, 0.7), UITheme.Colors.TextSecondary, Enum.Font.FredokaOne)
end

local function buildPanelPad(world: Folder, name: string, panel: string, labelText: string, sub: string, color: Color3, position: Vector3, actionText: string)
	local model = Instance.new("Model")
	model.Name = name

	part({
		Name = "Base",
		ClassName = "Part",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.4, 20, 20),
		CFrame = CFrame.new(position + Vector3.new(0, 1, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(36, 28, 50),
		Material = Enum.Material.SmoothPlastic,
		Parent = model,
	})
	part({
		Name = "Glow",
		ClassName = "Part",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.3, 21, 21),
		CFrame = CFrame.new(position + Vector3.new(0, 0.9, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = color,
		Material = Enum.Material.Neon,
		CastShadow = false,
		Parent = model,
	})
	local body = part({
		Name = "Body",
		Size = Vector3.new(8, 9, 8),
		CFrame = CFrame.lookAt(position, Vector3.zero).Rotation + position + Vector3.new(0, 6.2, 0),
		Color = Color3.fromRGB(52, 42, 72),
		Material = Enum.Material.Marble,
		Parent = model,
	})
	local dome = part({
		Name = "Dome",
		ClassName = "Part",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(8, 8, 8),
		CFrame = CFrame.new(position + Vector3.new(0, 13.5, 0)),
		Color = color,
		Material = Enum.Material.Glass,
		Transparency = 0.35,
		CanCollide = false,
		Parent = model,
	})
	local core = decor({
		Name = "Core",
		ClassName = "Part",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(3.5, 3.5, 3.5),
		CFrame = CFrame.new(position + Vector3.new(0, 13.5, 0)),
		Color = color,
		Material = Enum.Material.Neon,
		Parent = model,
	})
	spin(core, 0, 0.5)
	WorldKit.light(core, color, 26, 2.5)

	local gui = billboard(dome, UDim2.fromScale(12, 4), Vector3.new(0, 7, 0), 150)
	label(gui, labelText, UDim2.fromScale(1, 0.62), UDim2.new(), color)
	label(gui, sub, UDim2.fromScale(1, 0.38), UDim2.fromScale(0, 0.62), Color3.fromRGB(230, 225, 240))

	local p = WorldKit.prompt(body, actionText, labelText, 0)
	p:SetAttribute("OpenPanel", panel)

	model.PrimaryPart = body
	model.Parent = world
end

-- Gates, walkways and the matching teleport pads.
local function buildGates(world: Folder)
	for _, zoneId in ZoneConfig.order do
		local angle = GATE_ANGLES[zoneId]
		local zone = ZoneConfig.get(zoneId)
		if not angle or not zone then
			continue
		end
		local gatePos = polar(GATE_RADIUS, angle, PLAZA_TOP)
		local cframe = CFrame.lookAt(gatePos, Vector3.new(0, PLAZA_TOP, 0))
		ZoneBuilder.gate(world, zone, cframe)

		-- Walkway from the plaza rim to the gate.
		local mid = polar((PLAZA_RADIUS + GATE_RADIUS) / 2, angle, PLAZA_TOP - 0.5)
		part({
			Name = "Walkway",
			Size = Vector3.new(16, 1, GATE_RADIUS - PLAZA_RADIUS + 4),
			CFrame = CFrame.lookAt(mid, Vector3.new(0, mid.Y, 0)),
			Color = Color3.fromRGB(44, 36, 60),
			Material = Enum.Material.Marble,
			Parent = world,
		})
		for _, side in { -1, 1 } do
			decor({
				Name = "WalkwayGlow",
				Size = Vector3.new(0.6, 0.3, GATE_RADIUS - PLAZA_RADIUS + 4),
				CFrame = CFrame.lookAt(mid, Vector3.new(0, mid.Y, 0)) * CFrame.new(side * 8.2, 0.45, 0),
				Color = zone.accent,
				Material = Enum.Material.Neon,
				Parent = world,
			})
		end

		-- Teleport pad just inside the plaza, beside the gate.
		local padPos = polar(58, angle + 18, PLAZA_TOP)
		ZoneBuilder.pad(world, "TeleportPad_" .. zoneId, padPos, zone, zone.accent, ("%s %s"):format(zone.icon, string.upper(zone.name)), ("x%s pay · %s+"):format(tostring(zone.zoneMultiplier), zone.requiredTier or ""))
	end
end

-- Leaderboard boards (rendered client-side by client/World/WorldBoards).
local BOARDS = {
	{ stat = "mog", title = "🗿 TOP MOG SCORE", angle = 90, color = UITheme.Colors.Magenta },
	{ stat = "clout", title = "💰 TOP CLOUT", angle = 62, color = UITheme.Colors.Gold },
	{ stat = "ascensions", title = "🌌 TOP ASCENSIONS", angle = 118, color = UITheme.Colors.Violet },
}

local function buildLeaderboards(world: Folder)
	for _, def in BOARDS do
		local base = polar(104, def.angle, 0.5)
		local center = base + Vector3.new(0, 21, 0)
		local cframe = CFrame.lookAt(center, Vector3.new(0, center.Y, 0))
		local model = Instance.new("Model")
		model.Name = "Leaderboard_" .. def.stat

		local board = part({
			Name = "Board",
			Size = Vector3.new(26, 34, 1),
			CFrame = cframe,
			Color = Color3.fromRGB(16, 12, 26),
			Material = Enum.Material.SmoothPlastic,
			CanTouch = false,
			Parent = model,
		})
		board:SetAttribute("Stat", def.stat)
		board:SetAttribute("Title", def.title)
		board:SetAttribute("Accent", def.color)
		board:SetAttribute("Entries", "[]")
		game:GetService("CollectionService"):AddTag(board, "WorldLeaderboard")

		WorldKit.frame(model, cframe, Vector2.new(26, 34), 0.8, 1.4, def.color)
		for _, side in { -1, 1 } do
			part({
				Name = "Leg",
				Size = Vector3.new(2, 5, 2),
				CFrame = cframe * CFrame.new(side * 9, -19.5, 0.5),
				Color = Color3.fromRGB(40, 32, 56),
				Material = Enum.Material.Metal,
				Parent = model,
			})
		end
		local crown = decor({
			Name = "Topper",
			ClassName = "Part",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(3, 3, 3),
			CFrame = cframe * CFrame.new(0, 20, 0.5),
			Color = def.color,
			Material = Enum.Material.Neon,
			Parent = model,
		})
		spin(crown, 0, 0.6)
		WorldKit.light(board, def.color, 24, 1.2)
		model.Parent = world
	end
end

local function cloud(world: Folder, center: Vector3, scale: number)
	local offsets = { Vector3.new(0, 0, 0), Vector3.new(9, -2, 3), Vector3.new(-9, -2, -2), Vector3.new(3, 3, -4) }
	for i, offset in offsets do
		local size = (if i == 1 then 18 else 12) * scale
		decor({
			Name = "Cloud",
			ClassName = "Part",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(size, size * 0.7, size),
			CFrame = CFrame.new(center + offset * scale),
			Color = Color3.fromRGB(255, 235, 250),
			Material = Enum.Material.SmoothPlastic,
			Transparency = 0.15,
			CanQuery = false,
			Parent = world,
		})
	end
end

local function nearAny(angle: number, list: { number }, within: number): boolean
	for _, a in list do
		local diff = math.abs(((angle - a) + 180) % 360 - 180)
		if diff < within then
			return true
		end
	end
	return false
end

local function buildHubDecor(world: Folder)
	-- Trees around the promenade (skip gates and the leaderboard arc).
	local gateAngles = { 180, 0, 270 }
	local trees = { "TreeA", "TreeB", "TreeC", "TreeD" }
	local canopies = { Color3.fromRGB(255, 140, 210), Color3.fromRGB(190, 140, 255), Color3.fromRGB(255, 190, 120) }
	local index = 0
	local signAngles = { 315, 225, 145, 35 }
	for angle = 7.5, 352.5, 15 do
		if nearAny(angle, gateAngles, 18) or nearAny(angle, signAngles, 9) or (angle > 45 and angle < 135) then
			continue
		end
		index += 1
		local position = polar(120, angle, 0.5)
		local placed = WorldKit.tree(trees[index % #trees + 1], position, world, 26 + (index % 3) * 5, canopies[index % #canopies + 1], index * 47)
		if not placed then
			part({ Name = "TreeTrunk", Size = Vector3.new(2.5, 14, 2.5), CFrame = CFrame.new(position + Vector3.new(0, 7, 0)), Color = Color3.fromRGB(90, 60, 50), Material = Enum.Material.Wood, Parent = world })
			decor({ Name = "TreeTop", ClassName = "Part", Shape = Enum.PartType.Ball, Size = Vector3.new(14, 12, 14), CFrame = CFrame.new(position + Vector3.new(0, 17, 0)), Color = canopies[index % #canopies + 1], Material = Enum.Material.Grass, CastShadow = true, Parent = world })
		end
	end

	-- Lamps between pillars.
	for _, angle in { 30, 150, 210, 330, 240, 300 } do
		local position = polar(78, angle, 0.5)
		local lamp = WorldKit.asset("StreetLamp", CFrame.lookAt(position, Vector3.new(0, 0.5, 0)), world, { height = 20, collide = true })
		if not lamp then
			part({ Name = "LampPole", Size = Vector3.new(1, 18, 1), CFrame = CFrame.new(position + Vector3.new(0, 9, 0)), Color = Color3.fromRGB(40, 32, 56), Material = Enum.Material.Metal, Parent = world })
			local bulb = decor({ Name = "LampBulb", ClassName = "Part", Shape = Enum.PartType.Ball, Size = Vector3.new(2.5, 2.5, 2.5), CFrame = CFrame.new(position + Vector3.new(0, 19, 0)), Color = UITheme.Colors.Gold, Material = Enum.Material.Neon, Parent = world })
			WorldKit.light(bulb, UITheme.Colors.Gold, 22, 1.5)
		end
	end

	-- Meme signs.
	local signs = {
		{ "CERTIFIED MOG ZONE", "mewing is mandatory beyond this point", -45 },
		{ "NO MIDS ALLOWED", "(gates open as your Mog tier rises)", -135 },
		{ "RATIO'D? GRIND HARDER", "the stations don't judge. we do.", 145 },
		{ "LOOKSMAX OR RELAX", "you can't do both", 35 },
	}
	for i, s in signs do
		local position = polar(110, s[3], 13)
		WorldKit.sign(world, s[1], CFrame.lookAt(position, Vector3.new(0, position.Y, 0)), Vector2.new(24, 8), if i % 2 == 0 then UITheme.Colors.Gold else UITheme.Colors.Magenta, s[2])
		part({ Name = "SignPost", Size = Vector3.new(1.5, 8.5, 1.5), CFrame = CFrame.new(position - Vector3.new(0, 8.5, 0)), Color = Color3.fromRGB(40, 32, 56), Material = Enum.Material.Metal, Parent = world })
	end

	-- A few crystals by the title.
	for i, x in { -40, 40 } do
		local placed = WorldKit.asset("CrystalBig", CFrame.new(x, 0.5, -112) * CFrame.Angles(0, math.rad(i * 70), 0), world, {
			height = 16,
			tint = if i == 1 then UITheme.Colors.Magenta else UITheme.Colors.Violet,
			collide = true,
		})
		if placed then
			for _, d in placed:GetDescendants() do
				if d:IsA("BasePart") then
					d.Material = Enum.Material.Neon
					d.Transparency = 0.1
				end
			end
		end
	end

	-- Clouds drifting high around the hub.
	local rng = Random.new(11)
	for i = 1, 9 do
		local position = polar(rng:NextNumber(170, 300), i * 40 + rng:NextNumber(-10, 10), rng:NextNumber(70, 120))
		cloud(world, position, rng:NextNumber(0.9, 1.6))
	end

	-- Golden fireflies over the plaza.
	ZoneBuilder.ambience(world, Vector3.new(0, 12, 0), Vector3.new(230, 18, 230), ColorSequence.new(UITheme.Colors.Gold, UITheme.Colors.Magenta), 45)
end

function WorldBuilder.build()
	local existing = workspace:FindFirstChild("World")
	if existing then
		existing:Destroy()
	end
	ZoneService.reset()
	local world = Instance.new("Folder")
	world.Name = "World"

	setupLighting()
	buildGround(world)
	buildTitle(world)

	local hub = ZoneConfig.get(ZoneConfig.HUB) :: ZoneConfig.ZoneDef
	ZoneBuilder.stations(world, hub, Vector3.new(0, PLAZA_TOP, 0))
	ZoneService.registerArrival(hub.id, CFrame.new(0, 4, 0))

	-- South side: the machines that open menus.
	buildPanelPad(world, "CapsuleMachine", "Capsules", "CAPSULES", "hatch Auras", UITheme.Colors.Magenta, Vector3.new(0, 0, 44), "Open Capsules")
	buildPanelPad(world, "RewardPad", "Rewards", "FREE GIFTS", "daily + playtime", UITheme.Colors.Success, Vector3.new(-34, 0, 30), "Claim Rewards")
	buildPanelPad(world, "AscendAltar", "Ascend", "ASCEND", "rebirth for x income", UITheme.Colors.Gold, Vector3.new(34, 0, 30), "Ascend")

	buildGates(world)
	buildLeaderboards(world)
	buildHubDecor(world)

	world.Parent = workspace

	-- Swap placeholders for the ForgeGUI props (async; keeps primitives on failure).
	ModelLoader.load(world)

	-- The other zones, far from the hub so streaming only loads where you are.
	for _, zoneId in ZoneConfig.order do
		if zoneId ~= ZoneConfig.HUB then
			local zone = ZoneConfig.get(zoneId)
			if zone then
				local ok, err = pcall(ZoneBuilder.buildZone, world, zone)
				if not ok then
					warn(("[WorldBuilder] zone %s failed: %s"):format(zoneId, tostring(err)))
				end
			end
		end
	end
end

WorldBuilder.build()

return WorldBuilder
