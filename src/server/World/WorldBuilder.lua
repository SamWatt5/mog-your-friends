-- Builds the whole world at server start, entirely from code so it lives
-- in git. Everything is voxel art: props come from VoxelProps (via
-- WorldKit.asset, with WorldAssets / primitive fallbacks), solid shapes are
-- Shared.Voxel builds or stepped voxel discs:
--   * sunny daytime lighting (summer sky, soft haze, light bloom); zones
--     tween their own look on the client (client/World/ZoneClient)
--   * all ground as blocky 4-stud voxel tiles (WorldKit ground: the old
--     Terrain helpers paint a column grid, WorldKit.flushGround merges it
--     into parts in workspace.World.Ground): lawns, terraced hills, cobbled
--     paths, flower beds, the fountain pond
--   * zone 1, Looksmax Plaza: white-stone plaza with a colonnade and string
--     lights, five grind stations (ProximityPrompts with TaskId + ZoneId),
--     capsule machine and reward/ascend pads (OpenPanel), three zone gates,
--     teleport pads, the LOOKSMAX PLAZA arch over the leaderboard court,
--     a GIGACHAD statue, trees, flower beds, benches, lamps, meme signs.
--     Neon is kept to accents: station rings, gate frames, signage.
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
local ZFight = require(ReplicatedStorage.Shared.ZFight)
local ZoneService = require(script.Parent.ZoneService)
local ZoneBuilder = require(script.Parent.ZoneBuilder)
local Voxel = require(ReplicatedStorage.Shared.Voxel)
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
	-- Bright, sunny early afternoon: warm sun, light haze, clean colours.
	-- Kept fairly dark on purpose: brighter ambient/haze looked washed out.
	-- Zones tween away from this on the client (client/World/ZoneClient) and
	-- back to whatever is set here when the player returns.
	Lighting.ClockTime = 13.6
	Lighting.GeographicLatitude = 28
	Lighting.Brightness = 2
	Lighting.Ambient = Color3.fromRGB(75, 75, 85)
	Lighting.OutdoorAmbient = Color3.fromRGB(115, 115, 125)
	Lighting.ColorShift_Top = Color3.fromRGB(255, 238, 212)
	Lighting.ColorShift_Bottom = Color3.fromRGB(0, 0, 0)
	Lighting.EnvironmentDiffuseScale = 1
	Lighting.EnvironmentSpecularScale = 1
	Lighting.GlobalShadows = true
	Lighting.ExposureCompensation = -0.5

	for _, child in Lighting:GetChildren() do
		if child:IsA("PostEffect") or child:IsA("Atmosphere") or child:IsA("Sky") then
			child:Destroy()
		end
	end

	-- Creator Store "Bright Summer Clouds Sky" (112383421988700).
	local sky = Instance.new("Sky")
	sky.SkyboxBk = "rbxassetid://100404819070018"
	sky.SkyboxDn = "rbxassetid://140604699121682"
	sky.SkyboxFt = "rbxassetid://137547820179465"
	sky.SkyboxLf = "rbxassetid://76153339593105"
	sky.SkyboxRt = "rbxassetid://134913686735939"
	sky.SkyboxUp = "rbxassetid://104788747162401"
	sky.StarCount = 3000
	sky.CelestialBodiesShown = true
	sky.SunAngularSize = 11
	sky.Parent = Lighting

	local atmosphere = Instance.new("Atmosphere")
	atmosphere.Density = 0.28
	atmosphere.Offset = 0.25
	atmosphere.Color = Color3.fromRGB(205, 225, 255)
	atmosphere.Decay = Color3.fromRGB(130, 170, 220)
	atmosphere.Glare = 0
	atmosphere.Haze = 0.2
	atmosphere.Parent = Lighting

	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.25
	bloom.Size = 24
	bloom.Threshold = 2.3
	bloom.Parent = Lighting

	local grade = Instance.new("ColorCorrectionEffect")
	grade.Saturation = 0.15
	grade.Contrast = 0.15
	grade.Brightness = 0
	grade.TintColor = Color3.fromRGB(255, 250, 242)
	grade.Parent = Lighting

	local rays = Instance.new("SunRaysEffect")
	rays.Intensity = 0.06
	rays.Spread = 0.5
	rays.Parent = Lighting
end

-- Plaza palette: warm white stone, rose-quartz accents, gold trim.
local STONE = Color3.fromRGB(246, 240, 232)
local PAVING = Color3.fromRGB(226, 214, 200)
local ROSE = Color3.fromRGB(255, 196, 214)
local GOLD = Color3.fromRGB(255, 205, 90)
local HEDGE = Color3.fromRGB(70, 140, 62)
local BLOSSOMS = {
	Color3.fromRGB(255, 160, 205),
	Color3.fromRGB(255, 255, 255),
	Color3.fromRGB(255, 214, 110),
	Color3.fromRGB(205, 160, 255),
	Color3.fromRGB(255, 120, 150),
}
local M = Enum.Material
local GROUND_TOP = 0.6 -- grass sits a little below the plaza paving (PLAZA_TOP)

local POND_CENTER = polar(102, -40, 0)
local STATUE_CENTER = polar(100, -140, 0)

-- Voxel ground: lawns, hills, cobbled paths, flower beds and the fountain pond.
local function buildHubTerrain()
	-- One grass sheet under the whole map (zones paint their own ground on
	-- top), so the old Baseplate is never seen.
	WorldKit.slab(M.Grass, Vector3.new(0, 0, -300), 1700, 1260, -12, GROUND_TOP)

	-- Rolling hills on the horizon (a gap to the north keeps the view of
	-- Sigma Summit's mountain open).
	-- Fewer, broader hills than the Terrain version: as 16-stud voxel
	-- terraces each one costs ~35 parts.
	local rng = Random.new(5)
	for i = 1, 11 do
		local angle = i * (360 / 11) + rng:NextNumber(-6, 6)
		if angle > 248 and angle < 292 then
			continue
		end
		local r = rng:NextNumber(265, 330)
		WorldKit.ball(M.Grass, polar(r, angle, rng:NextNumber(-52, -36)), rng:NextNumber(62, 84))
	end

	-- Cobbled apron around the plaza and paths out to the features.
	WorldKit.column(M.Cobblestone, Vector3.zero, 79, -6, 0.85)
	for _, angle in GATE_ANGLES do
		WorldKit.path(M.Cobblestone, polar(70, angle, 0), polar(104, angle, 0), 18, 0.85)
	end
	WorldKit.path(M.Cobblestone, polar(70, -40, 0), polar(86, -40, 0), 10, 0.85)
	WorldKit.path(M.Cobblestone, polar(70, -140, 0), polar(92, -140, 0), 10, 0.85)
	-- Leaderboard court behind the LOOKSMAX PLAZA arch.
	WorldKit.slab(M.Cobblestone, Vector3.new(0, 0, 94), 124, 48, -6, 0.85)

	-- Flower beds (soil), planted with bushes in buildHubDecor.
	for _, angle in { 30, 150 } do
		WorldKit.column(M.Ground, polar(95, angle, 0), 10, -4, 0.75)
	end
	WorldKit.column(M.Ground, STATUE_CENTER, 15, -4, 0.75)

	-- Fountain pond: limestone rim, water a little below the lawn.
	WorldKit.column(M.Limestone, POND_CENTER, 20, -8, 1.4)
	-- Same radius for bed, air and water: the bed's surfaceFill clears the
	-- [-4, 0) layer, so a wider bed left a floating rim ring over a gap.
	local POND_R = 16.5
	WorldKit.column(M.Slate, POND_CENTER, POND_R, -12, -4) -- dark bed so the water reads
	WorldKit.column(M.Air, POND_CENTER, POND_R, 0, 6)
	WorldKit.column(M.Water, POND_CENTER, POND_R, -4, 0)
end

local function buildGround(world: Folder)
	local baseplate = workspace:FindFirstChild("Baseplate")
	if baseplate and baseplate:IsA("BasePart") then
		-- Kept as a safety floor under the terrain; grass-coloured in case a
		-- corner ever peeks out past the terrain sheet.
		baseplate.Color = Color3.fromRGB(104, 178, 76)
		baseplate.Material = Enum.Material.Grass
		for _, child in baseplate:GetChildren() do
			if child:IsA("Texture") or child:IsA("Decal") then
				child:Destroy()
			end
		end
	end

	buildHubTerrain()

	-- Plaza paving: a voxel circle of 4-stud tiles laid as 8-stud paving
	-- slabs in three warm stone shades, a rose-quartz curb, a rose ring
	-- inlay and a gold four-point star (diagonal staircases) round the spawn.
	do
		local g = Voxel.grid()
		local rng = Random.new(17)
		local n = math.ceil((PLAZA_RADIUS + 4) / 4)
		local slabShade = {}
		for i = -n, n - 1 do
			for j = -n, n - 1 do
				local x, z = (i + 0.5) * 4, (j + 0.5) * 4
				local d = math.sqrt(x * x + z * z)
				local key: string? = nil
				if d <= PLAZA_RADIUS - 4 then
					local tile = (i // 2) * 1000 + (j // 2)
					slabShade[tile] = slabShade[tile] or (if rng:NextNumber() < 0.55 then "pave1" else "pave" .. rng:NextInteger(2, 3))
					key = slabShade[tile]
					if d > 27 and d <= 31 then
						key = "rose"
					elseif d <= 30 and i == j or d <= 30 and i == -j - 1 then
						key = "gold"
					end
				elseif d <= PLAZA_RADIUS + 1.6 then
					key = "curb"
				end
				if key then
					g:set(i, 0, j, key)
				end
			end
		end
		local _, parts = g:build({
			parent = world,
			name = "Plaza",
			unit = 4,
			origin = CFrame.new(0, PLAZA_TOP - 4, 0),
			palette = {
				pave1 = PAVING,
				pave2 = Voxel.shade(PAVING, 0.05),
				pave3 = Voxel.shade(PAVING, -0.04),
				rose = { color = ROSE, jitter = 0.02 },
				curb = { color = Voxel.shade(ROSE, 0.08), jitter = 0.02 },
				gold = { color = GOLD, jitter = 0 },
			},
			jitter = 0.015,
		})
		for _, p in parts do
			p.CanTouch = false
		end
	end
	-- Spawn circle: white stone pad with a neon ring (accent).
	disc("SpawnRing", Vector3.zero, 13, 1.1, PLAZA_TOP + 0.15, {
		Color = UITheme.Colors.Magenta,
		Material = Enum.Material.Neon,
		CastShadow = false,
		Parent = world,
	})
	disc("SpawnPad", Vector3.zero, 11.5, 1.2, PLAZA_TOP + 0.2, {
		Color = STONE,
		Material = Enum.Material.SmoothPlastic,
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

	-- Colonnade: white columns topped with flower urns, joined by string
	-- lights (offset half a step so none stands in front of a gate).
	local columnCount = 12
	local tops = {}
	for i = 1, columnCount do
		local angle = (i / columnCount) * 360 + 15
		local position = polar(PLAZA_RADIUS - 2.5, angle, PLAZA_TOP)
		-- Voxel column (1-stud cells): plinth, square shaft, gold band,
		-- capital and a rounded rose urn on top.
		local g = Voxel.grid()
		g:box(-2, 0, -2, 2, 0, 2, "stone")
		g:box(-1, 1, -1, 1, 14, 1, "stone")
		g:box(-1, 1, -1, 1, 1, 1, "stoneDark")
		g:box(-2, 15, -2, 2, 15, 2, "gold")
		g:box(-2, 16, -2, 2, 16, 2, "stone")
		g:cylinder(0, 0, 17, 18, 2.3, "urn")
		g:box(-1, 18, -1, 1, 18, 1, "soil")
		local model = g:build({
			name = "Column",
			unit = 1,
			centered = true,
			origin = CFrame.new(position),
			palette = {
				stone = STONE,
				stoneDark = Voxel.shade(STONE, 0.12),
				gold = { color = GOLD, jitter = 0 },
				urn = ROSE,
				soil = Color3.fromRGB(112, 80, 56),
			},
		})
		WorldKit.asset(if i % 2 == 0 then "BushA" else "BushB", CFrame.new(position + Vector3.new(0, 19, 0)) * CFrame.Angles(0, math.rad(i * 40), 0), model, {
			height = 4.5,
			canopy = BLOSSOMS[i % #BLOSSOMS + 1],
			shadows = false,
		})
		model.Parent = world
		table.insert(tops, position + Vector3.new(0, 15.6, 0))
	end
	local bulbColors = { Color3.fromRGB(255, 240, 200), Color3.fromRGB(255, 150, 205), GOLD }
	for i, top in tops do
		local nextTop = tops[i % #tops + 1]
		WorldKit.stringLights(world, top, nextTop, 2.6, 7, bulbColors)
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

	-- Voxel discs; Base keeps the lying-cylinder convention (Size.X =
	-- thickness) that ModelLoader uses to find the disc top.
	disc("Base", position, 10, 1.4, position.Y + 1.7, {
		Color = STONE,
		Material = Enum.Material.SmoothPlastic,
		Parent = model,
	})
	disc("Glow", position, 11.5, 1.2, position.Y + 1.45, {
		Color = color,
		Material = Enum.Material.Neon,
		CastShadow = false,
		Parent = model,
	})
	local body = part({
		Name = "Body",
		Size = Vector3.new(8, 9, 8),
		Material = Enum.Material.SmoothPlastic,
		CFrame = CFrame.lookAt(position, Vector3.zero).Rotation + position + Vector3.new(0, 6.2, 0),
		Color = STONE,
		Parent = model,
	})
	local dome = WorldKit.blob("Dome", position + Vector3.new(0, 13.5, 0), Vector3.new(4, 4, 4), 1, {
		Color = color,
		Material = Enum.Material.Glass,
		Transparency = 0.35,
		CanCollide = false,
		CanTouch = false,
		Parent = model,
	})
	local core = decor({
		Name = "Core",
		Size = Vector3.new(2.6, 2.6, 2.6),
		CFrame = CFrame.new(position + Vector3.new(0, 13.5, 0)) * CFrame.Angles(math.rad(45), 0, math.rad(45)),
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

		-- Walkway (cobbled voxel ground, buildHubTerrain) with neon edge strips.
		local mid = polar((PLAZA_RADIUS + GATE_RADIUS) / 2, angle, PLAZA_TOP)
		local along = CFrame.lookAt(mid, Vector3.new(0, mid.Y, 0))
		for _, side in { -1, 1 } do
			decor({
				Name = "WalkwayGlow",
				Size = Vector3.new(0.6, 0.3, GATE_RADIUS - PLAZA_RADIUS + 2),
				CFrame = along * CFrame.new(side * 8.6, 0, 0),
				Color = zone.accent,
				Material = Enum.Material.Neon,
				Parent = world,
			})
			-- Garden-wall hedges running sideways off the gate pillars.
			part({
				Name = "Hedge",
				Size = Vector3.new(24, 3.6, 2.6),
				CFrame = CFrame.lookAt(polar(GATE_RADIUS, angle, GROUND_TOP + 1.6), Vector3.new(0, GROUND_TOP + 1.6, 0)) * CFrame.new(side * 28, 0, 0),
				Color = HEDGE,
				Material = Enum.Material.SmoothPlastic,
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
				Size = Vector3.new(2.4, 5, 2.4),
				CFrame = cframe * CFrame.new(side * 9, -19.5, 0.5),
				Color = STONE,
				Material = Enum.Material.SmoothPlastic,
				Parent = model,
			})
		end
		part({
			Name = "Plinth",
			Size = Vector3.new(28, 1.6, 5),
			CFrame = cframe * CFrame.new(0, -21.4, 0.5),
			Color = ROSE,
			Material = Enum.Material.SmoothPlastic,
			Parent = model,
		})
		local crown = decor({
			Name = "Topper",
			Size = Vector3.new(2.6, 2.6, 2.6),
			CFrame = cframe * CFrame.new(0, 20, 0.5) * CFrame.Angles(math.rad(45), 0, math.rad(45)),
			Color = def.color,
			Material = Enum.Material.Neon,
			Parent = model,
		})
		spin(crown, 0, 0.6)
		WorldKit.light(board, def.color, 24, 1.2)
		model.Parent = world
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

-- Flowering bush (WorldAssets BushA/BushB) with a primitive fallback.
local function bush(world: Instance, position: Vector3, height: number, blossom: Color3?, seed: number)
	local placed = WorldKit.asset(if seed % 2 == 0 then "BushA" else "BushB", CFrame.new(position) * CFrame.Angles(0, math.rad(seed * 53), 0), world, {
		height = height,
		canopy = blossom,
		shadows = false,
	})
	if not placed then
		WorldKit.blob("Bush", position + Vector3.new(0, height * 0.5, 0), Vector3.new(height * 0.65, height * 0.5, height * 0.65), 1, { Color = blossom or HEDGE, Material = Enum.Material.SmoothPlastic, CanCollide = false, CanTouch = false, CastShadow = false, Parent = world })
	end
end

-- "LOOKSMAX PLAZA" arch over the south court, framing the leaderboards.
local function buildArch(world: Folder)
	local model = Instance.new("Model")
	model.Name = "LooksmaxArch"
	local base = CFrame.lookAt(Vector3.new(0, 0.6, 76), Vector3.new(0, 0.6, 0)) -- front faces the plaza
	for _, side in { -1, 1 } do
		part({ Name = "Plinth", Size = Vector3.new(7.5, 2, 7.5), CFrame = base * CFrame.new(side * 25, 1, 0), Color = STONE, Material = Enum.Material.SmoothPlastic, Parent = model })
		part({ Name = "Pier", Size = Vector3.new(5.5, 32, 5.5), CFrame = base * CFrame.new(side * 25, 18, 0), Color = STONE, Material = Enum.Material.SmoothPlastic, Parent = model })
		decor({ Name = "PierBand", Size = Vector3.new(5.9, 1, 5.9), CFrame = base * CFrame.new(side * 25, 8, 0), Color = ROSE, Material = Enum.Material.SmoothPlastic, Parent = model })
		decor({ Name = "Capital", Size = Vector3.new(7.5, 2, 7.5), CFrame = base * CFrame.new(side * 25, 35, 0), Color = STONE, Material = Enum.Material.SmoothPlastic, Parent = model })
		-- Planters at the feet of the arch.
		for _, f in { -1, 1 } do
			local p = (base * CFrame.new(side * 25 + f * 6, 0, -5)).Position
			decor({ Name = "Planter", Size = Vector3.new(4, 2.4, 4), CFrame = CFrame.new(p + Vector3.new(0, 1.2, 0)), Color = ROSE, Material = Enum.Material.SmoothPlastic, CanCollide = true, Parent = model })
			bush(model, p + Vector3.new(0, 2.2, 0), 4.5, BLOSSOMS[(side + f + 4) % #BLOSSOMS + 1], side * 3 + f)
		end
	end
	local lintel = part({ Name = "Lintel", Size = Vector3.new(60, 7, 6), CFrame = base * CFrame.new(0, 39.5, 0), Color = STONE, Material = Enum.Material.SmoothPlastic, Parent = model })
	decor({ Name = "LintelTrim", Size = Vector3.new(60.4, 1, 6.4), CFrame = base * CFrame.new(0, 36.4, 0), Color = GOLD, Material = Enum.Material.Neon, Parent = model })
	decor({ Name = "Cornice", Size = Vector3.new(62, 1.4, 7.4), CFrame = base * CFrame.new(0, 43.7, 0), Color = ROSE, Material = Enum.Material.SmoothPlastic, Parent = model })
	local crest = decor({
		Name = "Crest",
		Size = Vector3.new(4, 4, 4),
		CFrame = base * CFrame.new(0, 48, 0) * CFrame.Angles(math.rad(45), 0, math.rad(45)),
		Color = GOLD,
		Material = Enum.Material.Neon,
		Parent = model,
	})
	spin(crest, 0.8, 0.5)
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local gui = Instance.new("SurfaceGui")
		gui.Face = face
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 20
		gui.LightInfluence = 0
		gui.MaxDistance = 400
		gui.Parent = lintel
		local text = label(gui, "✨ LOOKSMAX PLAZA ✨", UDim2.fromScale(0.96, 0.84), UDim2.fromScale(0.02, 0.08), Color3.fromRGB(240, 70, 160), Enum.Font.FredokaOne)
		text.TextStrokeColor3 = Color3.fromRGB(255, 255, 255)
		text.TextStrokeTransparency = 0
	end
	model.Parent = world
end

-- Golden "GIGACHAD" statue on a marble plinth (NW lawn).
local function buildStatue(world: Folder)
	local model = Instance.new("Model")
	model.Name = "GigachadStatue"
	local c = STATUE_CENTER
	local facing = CFrame.lookAt(Vector3.new(c.X, 0, c.Z), Vector3.new(0, 0, 0))
	disc("StatueStep", c, 8.5, 1.6, 1.8, { Color = STONE, Material = Enum.Material.SmoothPlastic, Parent = model })
	disc("StatueStep2", c, 6.5, 1.6, 3.4, { Color = ROSE, Material = Enum.Material.SmoothPlastic, Parent = model })
	local block = part({ Name = "StatueBlock", Size = Vector3.new(7, 8, 7), CFrame = facing.Rotation + Vector3.new(c.X, 7.4, c.Z), Color = STONE, Material = Enum.Material.SmoothPlastic, Parent = model })
	decor({ Name = "StatueCap", Size = Vector3.new(8, 1, 8), CFrame = facing.Rotation + Vector3.new(c.X, 11.9, c.Z), Color = GOLD, Material = Enum.Material.Metal, Parent = model })
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 30
	gui.LightInfluence = 0.3
	gui.Parent = block
	local title = label(gui, "GIGACHAD", UDim2.fromScale(0.9, 0.3), UDim2.fromScale(0.05, 0.15), GOLD, Enum.Font.FredokaOne)
	title.TextStrokeColor3 = Color3.fromRGB(90, 60, 20)
	title.TextStrokeTransparency = 0
	local sub = label(gui, "founder of mewing\n(probably)", UDim2.fromScale(0.9, 0.3), UDim2.fromScale(0.05, 0.5), Color3.fromRGB(120, 100, 90), Enum.Font.FredokaOne)
	sub.TextStrokeTransparency = 1
	model.Parent = world
	-- The jawline bust (ForgeGUI prop) cast in gold; async, skipped on failure.
	ModelLoader.placeDecor("mewing", CFrame.new(c.X, 12.4, c.Z) * facing.Rotation, 15, model, GOLD)
	for i = 1, 8 do
		local a = i * 45 + 22.5
		bush(world, polar(12, a, 0.6) + Vector3.new(c.X, 0, c.Z), 3.5 + (i % 2), BLOSSOMS[i % #BLOSSOMS + 1], i)
	end
end

-- Fountain pond (NE lawn): the water is terrain; the fountain is WorldAssets.
local function buildPond(world: Folder)
	local c = POND_CENTER
	if not WorldKit.asset("Fountain", CFrame.new(c.X, -0.6, c.Z), world, { height = 13, collide = true, shadows = true }) then
		disc("FountainBowl", c, 6, 3, 2.5, { Color = STONE, Material = Enum.Material.SmoothPlastic, Parent = world })
	end
	local spray = decor({ Name = "FountainSpray", Size = Vector3.new(2, 1, 2), CFrame = CFrame.new(c.X, 13, c.Z), Transparency = 1, CanQuery = false, Parent = world })
	WorldKit.emitter(spray, {
		Name = "Spray",
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(Color3.fromRGB(220, 245, 255)),
		LightEmission = 0.4,
		Rate = 30,
		Lifetime = NumberRange.new(1.2, 1.8),
		Speed = NumberRange.new(10, 14),
		SpreadAngle = Vector2.new(18, 18),
		Acceleration = Vector3.new(0, -24, 0),
		Size = NumberSequence.new(0.5, 0.2),
		Transparency = NumberSequence.new(0.2, 0.8),
		EmissionDirection = Enum.NormalId.Top,
	})
	for i, a in { 150, 200, 250 } do
		local p = polar(24, a, 0) + Vector3.new(c.X, GROUND_TOP, c.Z)
		WorldKit.bench(world, CFrame.lookAt(p, Vector3.new(c.X, p.Y, c.Z)))
		if i < 3 then
			bush(world, polar(24, a + 25, 0) + Vector3.new(c.X, GROUND_TOP, c.Z), 4, BLOSSOMS[i], i)
		end
	end
end

local function buildHubDecor(world: Folder)
	buildArch(world)
	buildStatue(world)
	buildPond(world)

	-- Trees: an inner ring around the lawn and a looser outer wood.
	local gateAngles = { 180, 0, 270 }
	local signAngles = { -62, -118, 145, 35 }
	local featureAngles = { -40, -140 }
	local trees = { "TreeA", "TreeB", "TreeC", "TreeD" }
	local greens = { Color3.fromRGB(92, 170, 70), Color3.fromRGB(120, 190, 80), Color3.fromRGB(76, 150, 72) }
	local index = 0
	for angle = 6, 354, 12 do
		if nearAny(angle, gateAngles, 18) or nearAny(angle, signAngles, 8) or nearAny(angle, featureAngles, 14) then
			continue
		end
		index += 1
		-- Behind the leaderboards the ring steps back so the boards stay clear.
		local r = if angle > 48 and angle < 132 then 134 else 122
		local position = polar(r, angle, GROUND_TOP)
		-- Mostly green, every fourth tree in pink blossom.
		local canopy = if index % 4 == 0 then BLOSSOMS[1] else greens[index % #greens + 1]
		local placed = WorldKit.tree(trees[index % #trees + 1], position, world, 28 + (index % 3) * 5, canopy, index * 47)
		if not placed then
			part({ Name = "TreeTrunk", Size = Vector3.new(2.5, 14, 2.5), CFrame = CFrame.new(position + Vector3.new(0, 7, 0)), Color = Color3.fromRGB(120, 84, 60), Material = Enum.Material.Wood, Parent = world })
			decor({ Name = "TreeTop", Size = Vector3.new(12, 10, 12), CFrame = CFrame.new(position + Vector3.new(0, 18, 0)), Color = canopy, Material = Enum.Material.SmoothPlastic, CastShadow = true, Parent = world })
		end
	end
	local rng = Random.new(23)
	for i = 1, 17 do
		local angle = i * (360 / 17) + rng:NextNumber(-6, 6)
		if nearAny(angle, gateAngles, 14) then
			continue
		end
		local position = polar(rng:NextNumber(168, 215), angle, GROUND_TOP)
		WorldKit.tree(if i % 3 == 0 then "TreeTall" else trees[i % #trees + 1], position, world, rng:NextNumber(34, 48), greens[i % #greens + 1], i * 31)
	end

	-- Lamps around the cobbled apron, each with a bench either side.
	for _, angle in { 30, 150, 210, 330, 240, 300 } do
		local position = polar(78, angle, GROUND_TOP)
		local lamp = WorldKit.asset("StreetLamp", CFrame.lookAt(position, Vector3.new(0, GROUND_TOP, 0)), world, { height = 20, collide = true })
		if not lamp then
			part({ Name = "LampPole", Size = Vector3.new(1, 18, 1), CFrame = CFrame.new(position + Vector3.new(0, 9, 0)), Color = Color3.fromRGB(60, 56, 64), Material = Enum.Material.Metal, Parent = world })
			local bulb = decor({ Name = "LampBulb", Size = Vector3.new(2.2, 2.2, 2.2), CFrame = CFrame.new(position + Vector3.new(0, 19, 0)), Color = UITheme.Colors.Gold, Material = Enum.Material.Neon, Parent = world })
			WorldKit.light(bulb, UITheme.Colors.Gold, 22, 1.5)
		end
		for _, offset in { -7, 7 } do
			local p = polar(77, angle + offset, GROUND_TOP + 0.25)
			WorldKit.bench(world, CFrame.lookAt(p, Vector3.new(0, p.Y, 0)))
		end
	end

	-- Flower beds (terrain soil) planted with blossoming bushes.
	for b, angle in { 30, 150 } do
		local center = polar(95, angle, GROUND_TOP)
		for i = 1, 6 do
			local a = i * 60 + b * 20
			local r = if i % 2 == 0 then 5.5 else 3
			bush(world, center + Vector3.new(math.cos(math.rad(a)) * r, 0, math.sin(math.rad(a)) * r), 3.5 + (i % 3), BLOSSOMS[(i + b) % #BLOSSOMS + 1], i + b)
		end
	end
	-- Low bushes dotted along the plaza curb, between the lamps.
	for i, angle in { 60, 120, 165, 195, 225, 255, 285, 315, 345, 15 } do
		bush(world, polar(76, angle + 8, GROUND_TOP), 3.2, if i % 3 == 0 then BLOSSOMS[(i % #BLOSSOMS) + 1] else nil, i)
	end

	-- Meme signs: white boards, bright lettering.
	local signs = {
		{ "CERTIFIED MOG ZONE", "mewing is mandatory beyond this point", -62 },
		{ "NO MIDS ALLOWED", "(gates open as your Mog tier rises)", -118 },
		{ "RATIO'D? GRIND HARDER", "the stations don't judge. we do.", 145 },
		{ "LOOKSMAX OR RELAX", "you can't do both", 35 },
	}
	for i, s in signs do
		local position = polar(112, s[3], 13)
		local color = if i % 2 == 0 then Color3.fromRGB(140, 80, 235) else Color3.fromRGB(240, 70, 160)
		WorldKit.sign(world, s[1], CFrame.lookAt(position, Vector3.new(0, position.Y, 0)), Vector2.new(24, 8), color, s[2], {
			board = STONE,
			material = Enum.Material.SmoothPlastic,
			stroke = Color3.fromRGB(255, 255, 255),
			subColor = Color3.fromRGB(80, 70, 96),
		})
		part({ Name = "SignPost", Size = Vector3.new(1.5, 8.5, 1.5), CFrame = CFrame.new(position - Vector3.new(0, 8.5, 0)), Color = STONE, Material = Enum.Material.SmoothPlastic, Parent = world })
	end

	-- Drifting golden pollen over the plaza.
	ZoneBuilder.ambience(world, Vector3.new(0, 12, 0), Vector3.new(230, 18, 230), ColorSequence.new(UITheme.Colors.Gold, Color3.fromRGB(255, 255, 255)), 22)
end

function WorldBuilder.build()
	local existing = workspace:FindFirstChild("World")
	if existing then
		existing:Destroy()
	end
	ZoneService.reset()
	local t0 = os.clock()
	local world = Instance.new("Folder")
	world.Name = "World"

	setupLighting()
	WorldKit.resetTerrain(world) -- wipes Terrain + the voxel ground; zones paint after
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
	local tHub = os.clock()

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

	local tZones = os.clock()

	-- Coplanar overlapping faces flicker: nudge the smaller part 0.1 studs.
	local moved = ZFight.fix(world)
	if moved > 0 then
		print(("[WorldBuilder] z-fighting: nudged %d parts"):format(moved))
	end

	-- The voxel ground last (after ZFight: its tiles only touch edge to
	-- edge, and thousands of coplanar tops would make ZFight's per-plane
	-- pair test slow). Lives in workspace.World.Ground.
	local tZFight = os.clock()
	local groundParts = WorldKit.flushGround()
	local tGround = os.clock()
	print(("[WorldBuilder] voxel ground: %d parts"):format(groundParts))

	-- Perf flags (CanTouch/CanQuery on decor, Atomic streaming for stations,
	-- pads, gates and boards); looks and gameplay unchanged.
	WorldKit.tidy(world)
	local tEnd = os.clock()
	print(("[WorldBuilder] built in %.2fs (hub %.2f, zones %.2f, ZFight %.2f, ground %.2f, tidy %.2f)"):format(
		tEnd - t0, tHub - t0, tZones - tHub, tZFight - tZones, tGround - tZFight, tEnd - tGround))
end

WorldBuilder.build()

return WorldBuilder
