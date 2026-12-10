-- Builds the zone content for WorldBuilder:
--   * ZoneBuilder.stations  the five grind stations (hub or zone copies)
--   * ZoneBuilder.gate      a hub gate to a locked/unlocked zone
--   * ZoneBuilder.pad       a teleport pad (ProximityPrompt TeleportZone)
--   * ZoneBuilder.buildZone a whole themed zone (terrain ground, stations,
--                           decor, "Back to Plaza" pad, welcome sign):
--       gym    gritty sunset street: asphalt, IRON TEMPLE brick gym,
--              warehouse graffiti, chain-link fences, steam vents, fire barrels
--       spa    pink bathhouse garden: onsen + rose milk bath, sakura,
--              stone lanterns, sheet-mask easels, falling petals
--       summit night peak: terrain rock/snow mountain + distant peaks,
--              throne dais, ice crystals, aurora beams, snowfall
--
-- Station ProximityPrompts carry attributes TaskId and ZoneId. Gate
-- barriers are tagged "ZoneBarrier" (attribute ZoneId) and are CanCollide
-- for everyone; the client turns its own copy non-collidable once the
-- server confirms the unlock (client/World/ZoneClient). ZoneService does
-- the server-side checks (portal entry, trespassing, pad teleports).

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Format = require(ReplicatedStorage.Shared.Format)
local TaskConfig = require(ReplicatedStorage.Shared.Config.TaskConfig)
local ZoneConfig = require(ReplicatedStorage.Shared.Config.ZoneConfig)

local WorldKit = require(script.Parent.WorldKit)
local ZoneService = require(script.Parent.ZoneService)
local ModelLoader = require(script.Parent.ModelLoader)

local part, decor, disc = WorldKit.part, WorldKit.decor, WorldKit.disc
local label, billboard, spin = WorldKit.label, WorldKit.billboard, WorldKit.spin

local ZoneBuilder = {}

ZoneBuilder.TASK_ORDER = { "jaw_reps", "mewing", "skincare", "gym", "sleep_schedule" }

-- Ring colours for area tasks, by hotbar position.
ZoneBuilder.STATION_PALETTE = {
	Color3.fromRGB(255, 120, 60),
	Color3.fromRGB(120, 200, 255),
	Color3.fromRGB(110, 240, 170),
	Color3.fromRGB(255, 80, 110),
	Color3.fromRGB(170, 120, 255),
}

ZoneBuilder.STATION_COLORS = {
	jaw_reps = Color3.fromRGB(255, 120, 60),
	mewing = Color3.fromRGB(120, 200, 255),
	skincare = Color3.fromRGB(110, 240, 170),
	gym = Color3.fromRGB(255, 80, 110),
	sleep_schedule = Color3.fromRGB(170, 120, 255),
}

local STATION_RING = 46
local ZONE_FLOOR_THICKNESS = 2

local function polar(center: Vector3, radius: number, degrees: number, y: number?): Vector3
	local a = math.rad(degrees)
	return Vector3.new(center.X + math.cos(a) * radius, y or center.Y, center.Z + math.sin(a) * radius)
end

local function emitter(parent: Instance, props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.LightEmission = 1
	for key, value in props do
		(e :: any)[key] = value
	end
	e.Parent = parent
	return e
end

-- Big invisible box that rains ambient particles over an area.
local function ambience(parent: Instance, center: Vector3, size: Vector3, color: ColorSequence, rate: number, props: { [string]: any }?)
	local box = decor({
		Name = "Ambience",
		Size = size,
		CFrame = CFrame.new(center),
		Transparency = 1,
		CanQuery = false,
		Parent = parent,
	})
	local e = emitter(box, {
		Color = color,
		Rate = rate,
		Lifetime = NumberRange.new(4, 7),
		Speed = NumberRange.new(0.5, 2),
		SpreadAngle = Vector2.new(180, 180),
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.2, 0.5),
			NumberSequenceKeypoint.new(1, 0),
		}),
		Transparency = NumberSequence.new(0.2),
		Shape = Enum.ParticleEmitterShape.Box,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
		LightInfluence = 0,
	})
	if props then
		for key, value in props do
			(e :: any)[key] = value
		end
	end
	return box
end
ZoneBuilder.ambience = ambience

-- Stations ----------------------------------------------------------------------

-- Five stations in an arc across the north half around `center` (whose Y
-- is the floor top). `zone` decides the ZoneId attribute and the payout
-- line on the billboard.
function ZoneBuilder.stations(parent: Instance, zone: ZoneConfig.ZoneDef, center: Vector3)
	local taskIds = TaskConfig.forZone(zone.id)
	local count = #taskIds
	-- Terrain paving can sit ~2 studs above the nominal floor; lift the
	-- whole station so its glowing ring is never buried (it's the "walk up
	-- here" marker players look for).
	local floorY = center.Y + 2
	for index, taskId in taskIds do
		local def = TaskConfig[taskId]
		local color = ZoneBuilder.STATION_COLORS[taskId] or ZoneBuilder.STATION_PALETTE[index] or zone.accent
		local angle = -150 + (index - 1) * (120 / (count - 1))
		local position = polar(center, STATION_RING, angle, floorY)
		local facing = CFrame.lookAt(position, Vector3.new(center.X, floorY, center.Z))

		local model = Instance.new("Model")
		model.Name = "Station_" .. taskId

		part({
			Name = "Base",
			ClassName = "Part",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(1.4, 16, 16),
			CFrame = CFrame.new(position + Vector3.new(0, 0.7, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color = zone.stone,
			Material = zone.stoneMaterial,
			Parent = model,
		})
		part({
			Name = "Glow",
			ClassName = "Part",
			Shape = Enum.PartType.Cylinder,
			-- Wide neon ring around the plinth: the "walk up here" marker.
			Size = Vector3.new(1.2, 19.5, 19.5),
			CFrame = CFrame.new(position + Vector3.new(0, 0.55, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color = if zone.id == ZoneConfig.HUB then color else zone.accent,
			Material = Enum.Material.Neon,
			CastShadow = false,
			Parent = model,
		})
		local pedestal = part({
			Name = "Pedestal",
			Size = Vector3.new(5, 4, 5),
			CFrame = facing.Rotation + position + Vector3.new(0, 3.4, 0),
			Color = zone.stone,
			Material = zone.stoneMaterial,
			Parent = model,
		})
		local gem = decor({
			Name = "Gem",
			Size = Vector3.new(2.6, 2.6, 2.6),
			CFrame = CFrame.new(position + Vector3.new(0, 8.2, 0)) * CFrame.Angles(math.rad(45), 0, math.rad(45)),
			Color = color,
			Material = Enum.Material.Neon,
			Parent = model,
		})
		spin(gem, 1.2, 0.6)
		WorldKit.light(gem, color, 20, 2)
		emitter(gem, {
			Color = ColorSequence.new(color),
			Rate = 6,
			Lifetime = NumberRange.new(1, 2),
			Speed = NumberRange.new(1, 3),
			SpreadAngle = Vector2.new(180, 180),
			Size = NumberSequence.new(0.4, 0),
		})

		local gui = billboard(pedestal, UDim2.fromScale(9, 4.5), Vector3.new(0, 9, 0), 90)
		label(gui, def.icon, UDim2.fromScale(1, 0.45), UDim2.new(), Color3.new(1, 1, 1))
		label(gui, def.name, UDim2.fromScale(1, 0.3), UDim2.fromScale(0, 0.45), color)
		local payout = if zone.zoneMultiplier > 1
			then ("x%s ZONE PAY · %ds"):format(tostring(zone.zoneMultiplier), def.cooldownSeconds)
			else ("+%d Mog · %ds"):format(def.mogScoreReward, def.cooldownSeconds)
		label(
			gui,
			payout,
			UDim2.fromScale(1, 0.22),
			UDim2.fromScale(0, 0.76),
			if zone.zoneMultiplier > 1 then zone.accent2 else Color3.fromRGB(230, 225, 240),
			Enum.Font.FredokaOne
		)

		local p = WorldKit.prompt(pedestal, def.name, def.icon .. " Grind", 0)
		p:SetAttribute("TaskId", taskId)
		p:SetAttribute("ZoneId", zone.id)

		model.PrimaryPart = pedestal
		model.Parent = parent
		ZoneService.registerStation(zone.id, taskId, position)
	end
end

-- Teleport pad ------------------------------------------------------------------

-- A glowing pad whose ProximityPrompt (attribute TeleportZone = target)
-- asks ZoneService to teleport. `position` is on the floor.
function ZoneBuilder.pad(parent: Instance, name: string, position: Vector3, target: ZoneConfig.ZoneDef, color: Color3, title: string, subtitle: string, home: ZoneConfig.ZoneDef?)
	-- `home` = the zone the pad stands in (its stone); defaults to the hub.
	local here = home or (ZoneConfig.get(ZoneConfig.HUB) :: ZoneConfig.ZoneDef)
	local model = Instance.new("Model")
	model.Name = name
	disc("Base", position, 5.5, 1, position.Y + 0.6, {
		Color = here.stone,
		Material = here.stoneMaterial,
		Parent = model,
	})
	disc("Glow", position, 6.2, 0.8, position.Y + 0.45, {
		Color = color,
		Material = Enum.Material.Neon,
		CastShadow = false,
		Parent = model,
	})
	local ring = decor({
		Name = "Ring",
		ClassName = "Part",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.4, 9, 9),
		CFrame = CFrame.new(position + Vector3.new(0, 4, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = color,
		Material = Enum.Material.ForceField,
		Parent = model,
	})
	spin(ring, 0.8, 0.6)
	local core = part({
		Name = "PadCore",
		Size = Vector3.new(4, 5, 4),
		CFrame = CFrame.new(position + Vector3.new(0, 3, 0)),
		Transparency = 1,
		CanCollide = false,
		CanTouch = false,
		Parent = model,
	})
	WorldKit.light(core, color, 16, 1.5)
	emitter(core, {
		Color = ColorSequence.new(color),
		Rate = 10,
		Lifetime = NumberRange.new(1, 1.8),
		Speed = NumberRange.new(4, 7),
		SpreadAngle = Vector2.new(8, 8),
		EmissionDirection = Enum.NormalId.Top,
		Size = NumberSequence.new(0.5, 0),
	})
	local gui = billboard(core, UDim2.fromScale(11, 3.6), Vector3.new(0, 6.5, 0), 140)
	label(gui, title, UDim2.fromScale(1, 0.6), UDim2.new(), color)
	label(gui, subtitle, UDim2.fromScale(1, 0.4), UDim2.fromScale(0, 0.6), Color3.fromRGB(235, 230, 245))

	local p = WorldKit.prompt(core, "Teleport", target.icon .. " " .. target.name, 0)
	p:SetAttribute("TeleportZone", target.id)
	CollectionService:AddTag(p, "ZoneTeleportPrompt")

	model.PrimaryPart = core
	model.Parent = parent
	ZoneService.registerPad(target.id, position)
	return model
end

-- Gate --------------------------------------------------------------------------

-- A gate on the hub's edge. `cframe` sits on the floor at the gate's
-- centre with LookVector pointing at the plaza.
function ZoneBuilder.gate(parent: Instance, zone: ZoneConfig.ZoneDef, cframe: CFrame)
	local model = Instance.new("Model")
	model.Name = "Gate_" .. zone.id
	-- Pillars and lintel are dressed in the destination's material (brick
	-- for the gym, pink marble for the spa, slate for the summit).
	local stone = zone.gateColor
	local hub = ZoneConfig.get(ZoneConfig.HUB) :: ZoneConfig.ZoneDef

	part({
		Name = "Platform",
		Size = Vector3.new(30, 1, 14),
		CFrame = cframe * CFrame.new(0, -0.5, 1),
		Color = hub.stone,
		Material = hub.stoneMaterial,
		Parent = model,
	})
	for _, side in { -1, 1 } do
		part({
			Name = "Pillar",
			Size = Vector3.new(4, 28, 4),
			CFrame = cframe * CFrame.new(side * 11, 14, 0),
			Color = stone,
			Material = zone.gateMaterial,
			Parent = model,
		})
		for _, y in { 3, 25 } do
			decor({
				Name = "PillarGlow",
				Size = Vector3.new(4.4, 1, 4.4),
				CFrame = cframe * CFrame.new(side * 11, y, 0),
				Color = zone.accent,
				Material = Enum.Material.Neon,
				Parent = model,
			})
		end
		local orb = decor({
			Name = "Orb",
			ClassName = "Part",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(3, 3, 3),
			CFrame = cframe * CFrame.new(side * 11, 35.5, 0),
			Color = zone.accent2,
			Material = Enum.Material.Neon,
			Parent = model,
		})
		spin(orb, 0, 0.7)
		WorldKit.light(orb, zone.accent2, 18, 1.5)
	end
	local lintel = part({
		Name = "Lintel",
		Size = Vector3.new(30, 5, 5),
		CFrame = cframe * CFrame.new(0, 30.5, 0),
		Color = stone,
		Material = zone.gateMaterial,
		Parent = model,
	})
	decor({
		Name = "LintelGlow",
		Size = Vector3.new(30.4, 1, 5.4),
		CFrame = cframe * CFrame.new(0, 27.6, 0),
		Color = zone.accent,
		Material = Enum.Material.Neon,
		Parent = model,
	})
	-- Zone name on the lintel (Front = the plaza-facing side).
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local gui = Instance.new("SurfaceGui")
		gui.Face = face
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 20
		gui.LightInfluence = 0
		gui.Brightness = 1.5
		gui.Parent = lintel
		local title = label(gui, ("%s %s"):format(zone.icon, string.upper(zone.name)), UDim2.fromScale(0.96, 0.9), UDim2.fromScale(0.02, 0.05), zone.accent)
		title.TextStrokeColor3 = Color3.new(0, 0, 0)
		title.TextStrokeTransparency = 0
	end

	-- The swirling portal (walk into it once unlocked).
	local portal = decor({
		Name = "Portal",
		Size = Vector3.new(18, 26, 0.6),
		CFrame = cframe * CFrame.new(0, 14, 0.5),
		Color = zone.accent,
		Material = Enum.Material.ForceField,
		CanQuery = false,
		Parent = model,
	})
	decor({
		Name = "PortalGlow",
		Size = Vector3.new(18, 26, 0.2),
		CFrame = cframe * CFrame.new(0, 14, 1.2),
		Color = zone.accent2,
		Material = Enum.Material.Neon,
		Transparency = 0.55,
		CanQuery = false,
		Parent = model,
	})
	emitter(portal, {
		Color = ColorSequence.new(zone.accent, zone.accent2),
		Rate = 25,
		Lifetime = NumberRange.new(1.2, 2),
		Speed = NumberRange.new(1, 3),
		SpreadAngle = Vector2.new(180, 180),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 0) }),
		Shape = Enum.ParticleEmitterShape.Box,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
		LightInfluence = 0,
	})
	WorldKit.light(portal, zone.accent, 30, 2.5)

	-- Locked barrier: collides for everyone until the client hears from the
	-- server that this player unlocked the zone.
	local barrier = part({
		Name = "Barrier",
		Size = Vector3.new(18.5, 27, 1),
		CFrame = cframe * CFrame.new(0, 14, -2.5),
		Color = Color3.fromRGB(255, 90, 120),
		Material = Enum.Material.ForceField,
		CanCollide = true,
		CanTouch = false,
		CastShadow = false,
		Parent = model,
	})
	barrier:SetAttribute("ZoneId", zone.id)
	CollectionService:AddTag(barrier, "ZoneBarrier")
	local gui = billboard(barrier, UDim2.fromScale(20, 6), Vector3.new(0, 5, 0), 160)
	gui.Name = "LockGui"
	local lockLabel = label(
		gui,
		("🔒 Reach %s to enter"):format(zone.requiredTier or "?"),
		UDim2.fromScale(1, 0.55),
		UDim2.new(),
		Color3.fromRGB(255, 255, 255)
	)
	lockLabel.Name = "LockLabel"
	lockLabel.TextStrokeColor3 = Color3.new(0, 0, 0)
	lockLabel.TextStrokeTransparency = 0
	local subLabel = label(
		gui,
		("%s Mog needed · stations pay x%s"):format(Format.abbreviate(ZoneConfig.requiredScore(zone)), tostring(zone.zoneMultiplier)),
		UDim2.fromScale(1, 0.32),
		UDim2.fromScale(0, 0.6),
		zone.accent
	)
	subLabel.Name = "SubLabel"

	model.Parent = parent

	local returnPosition = (cframe * CFrame.new(0, 3, -14)).Position
	ZoneService.registerGate(zone.id, cframe, CFrame.lookAt(returnPosition, Vector3.new(0, returnPosition.Y, 0)))
	return model
end

-- Zone themes -------------------------------------------------------------------

local function giantDumbbell(parent: Instance, cframe: CFrame, color: Color3)
	local model = Instance.new("Model")
	model.Name = "GiantDumbbell"
	part({
		Name = "Bar",
		ClassName = "Part",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(18, 1.6, 1.6),
		CFrame = cframe * CFrame.new(0, 4.5, 0),
		Color = Color3.fromRGB(200, 205, 215),
		Material = Enum.Material.Metal,
		Parent = model,
	})
	for _, side in { -1, 1 } do
		for i, x in { 6.5, 8.3 } do
			part({
				Name = "Plate",
				ClassName = "Part",
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(1.6, 9 - i * 1.2, 9 - i * 1.2),
				CFrame = cframe * CFrame.new(side * x, 4.5, 0),
				Color = if i == 1 then Color3.fromRGB(25, 25, 30) else color,
				Material = if i == 1 then Enum.Material.SmoothPlastic else Enum.Material.Neon,
				Parent = model,
			})
		end
	end
	model.Parent = parent
end

local function proteinShaker(parent: Instance, base: Vector3, zone)
	local model = Instance.new("Model")
	model.Name = "ProteinShaker"
	local function cyl(name, radius, height, bottom, props)
		props.Name = name
		props.ClassName = "Part"
		props.Shape = Enum.PartType.Cylinder
		props.Size = Vector3.new(height, radius * 2, radius * 2)
		props.CFrame = CFrame.new(base + Vector3.new(0, bottom + height / 2, 0)) * CFrame.Angles(0, 0, math.rad(90))
		props.Parent = model
		return part(props)
	end
	cyl("Plinth", 11, 2, 0, { Color = Color3.fromRGB(30, 34, 40), Material = Enum.Material.DiamondPlate })
	cyl("PlinthGlow", 11.6, 1.2, 0.2, { Color = zone.accent, Material = Enum.Material.Neon })
	cyl("Bottle", 7, 22, 2, { Color = Color3.fromRGB(230, 240, 255), Material = Enum.Material.Glass, Transparency = 0.45 })
	local shake = cyl("Shake", 6.3, 13, 2.4, { Color = Color3.fromRGB(255, 150, 200), Material = Enum.Material.SmoothPlastic, CanCollide = false })
	cyl("Lid", 7.5, 4, 24, { Color = Color3.fromRGB(255, 77, 180), Material = Enum.Material.SmoothPlastic })
	cyl("Spout", 2, 3.5, 28, { Color = Color3.fromRGB(255, 77, 180), Material = Enum.Material.SmoothPlastic })
	cyl("Cap", 2.4, 1, 31.2, { Color = zone.accent, Material = Enum.Material.Neon })
	WorldKit.light(shake, Color3.fromRGB(255, 150, 200), 22, 2)
	local gui = billboard(shake, UDim2.fromScale(26, 7), Vector3.new(0, 26, 0), 250)
	label(gui, "🥤 PROTEIN", UDim2.fromScale(1, 0.62), UDim2.new(), zone.accent)
	label(gui, "strawberry sigma flavour · 0% natty", UDim2.fromScale(1, 0.38), UDim2.fromScale(0, 0.62), Color3.fromRGB(255, 220, 240))
	model.Parent = parent
end

local M = Enum.Material

-- A plain box building whose facade sits at `front` (ground level, centre
-- of the facade, LookVector pointing out at the street). Returns the model.
local function building(parent: Instance, name: string, front: CFrame, width: number, height: number, depth: number, color: Color3, material: Enum.Material, trim: Color3): Model
	local model = Instance.new("Model")
	model.Name = name
	part({ Name = "Block", Size = Vector3.new(width, height, depth), CFrame = front * CFrame.new(0, height / 2, depth / 2), Color = color, Material = material, Parent = model })
	part({ Name = "Parapet", Size = Vector3.new(width + 1, 1.6, depth + 1), CFrame = front * CFrame.new(0, height + 0.8, depth / 2), Color = trim, Material = Enum.Material.Concrete, Parent = model })
	model.Parent = parent
	return model
end

local GRAFFITI: WorldKit.SignStyle = {
	board = Color3.fromRGB(128, 64, 52),
	material = Enum.Material.Brick,
	font = Enum.Font.PermanentMarker,
	frame = false,
	stroke = Color3.fromRGB(0, 0, 0),
	subColor = Color3.fromRGB(255, 240, 220),
}

-- Chain-link fence along an arc (posts + see-through mesh panels).
local CHAIN_LINK = "rbxassetid://168093286" -- Creator Store "Chain Link Fence Texture" (decal 168093288)
local function fenceArc(parent: Instance, c: Vector3, radius: number, fromAngle: number, toAngle: number)
	local model = Instance.new("Model")
	model.Name = "ChainLinkFence"
	local step = math.deg(16 / radius)
	local count = math.max(1, math.floor((toAngle - fromAngle) / step + 0.5))
	step = (toAngle - fromAngle) / count
	for i = 0, count do
		local a = fromAngle + i * step
		local p = polar(c, radius, a, c.Y)
		part({ Name = "Post", ClassName = "Part", Shape = Enum.PartType.Cylinder, Size = Vector3.new(10, 0.6, 0.6), CFrame = CFrame.new(p + Vector3.new(0, 5, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = Color3.fromRGB(150, 152, 158), Material = Enum.Material.Metal, CastShadow = false, Parent = model })
		if i < count then
			local q = polar(c, radius, a + step, c.Y)
			local mid = (p + q) / 2 + Vector3.new(0, 5, 0)
			local panel = part({
				Name = "Mesh",
				Size = Vector3.new((q - p).Magnitude, 9.4, 0.1),
				CFrame = CFrame.lookAt(mid, mid + (q - p)) * CFrame.Angles(0, math.rad(90), 0),
				Transparency = 1,
				CanTouch = false,
				CastShadow = false,
				Parent = model,
			})
			for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
				local tex = Instance.new("Texture")
				tex.Texture = CHAIN_LINK
				tex.Face = face
				tex.StudsPerTileU = 6
				tex.StudsPerTileV = 6
				tex.Color3 = Color3.fromRGB(190, 192, 200)
				tex.Parent = panel
			end
			decor({ Name = "Rail", Size = Vector3.new(0.3, 0.3, (q - p).Magnitude), CFrame = CFrame.lookAt(mid + Vector3.new(0, 4.7, 0), mid + Vector3.new(0, 4.7, 0) + (q - p)), Color = Color3.fromRGB(150, 152, 158), Material = Enum.Material.Metal, Parent = model })
		end
	end
	model.Parent = parent
end

local function fireBarrel(parent: Instance, position: Vector3)
	local barrel = part({
		Name = "FireBarrel",
		ClassName = "Part",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(3.6, 2.8, 2.8),
		CFrame = CFrame.new(position + Vector3.new(0, 1.8, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(112, 66, 46),
		Material = Enum.Material.CorrodedMetal,
		Parent = parent,
	})
	local flame = decor({ Name = "Flame", Size = Vector3.new(2, 0.4, 2), CFrame = CFrame.new(position + Vector3.new(0, 3.8, 0)), Transparency = 1, CanQuery = false, Parent = parent })
	emitter(flame, {
		Texture = "rbxasset://textures/particles/fire_main.dds",
		Color = ColorSequence.new(Color3.fromRGB(255, 200, 90), Color3.fromRGB(255, 70, 30)),
		Rate = 28,
		Lifetime = NumberRange.new(0.5, 0.9),
		Speed = NumberRange.new(3, 5),
		SpreadAngle = Vector2.new(12, 12),
		Acceleration = Vector3.new(0, 4, 0),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.6), NumberSequenceKeypoint.new(1, 0.2) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) }),
		EmissionDirection = Enum.NormalId.Top,
	})
	WorldKit.light(flame, Color3.fromRGB(255, 140, 60), 18, 2)
	return barrel
end

local function dumpster(parent: Instance, cframe: CFrame)
	part({ Name = "Dumpster", Size = Vector3.new(10, 5, 5), CFrame = cframe * CFrame.new(0, 2.5, 0), Color = Color3.fromRGB(46, 92, 64), Material = Enum.Material.Metal, Parent = parent })
	decor({ Name = "DumpsterLid", Size = Vector3.new(10.4, 0.5, 5.6), CFrame = cframe * CFrame.new(0, 5.3, 0.2) * CFrame.Angles(math.rad(-6), 0, 0), Color = Color3.fromRGB(34, 64, 46), Material = Enum.Material.Metal, Parent = parent })
end

local function steamVent(parent: Instance, position: Vector3)
	local grate = decor({ Name = "SteamVent", Size = Vector3.new(5, 0.4, 5), CFrame = CFrame.new(position + Vector3.new(0, 0.15, 0)), Color = Color3.fromRGB(70, 70, 76), Material = Enum.Material.DiamondPlate, Parent = parent })
	WorldKit.steam(grate, 7, Color3.fromRGB(235, 230, 225))
end

-- Gym District: a gritty street at sunset in front of the IRON TEMPLE.
local function buildGym(folder: Folder, zone)
	local c = zone.center + Vector3.new(0, 1, 0) -- floor top

	-- Ground: an asphalt square with a raised concrete sidewalk around it.
	WorldKit.slab(M.Concrete, c, 420, 420, -12, 1.5)
	WorldKit.column(M.Air, c, 112, 1, 8)
	WorldKit.column(M.Asphalt, c, 112, -12, 1)

	-- Zebra crossing where you arrive from the plaza.
	for i = -3, 3 do
		decor({ Name = "Crossing", Size = Vector3.new(2.6, 0.2, 12), CFrame = CFrame.new(c + Vector3.new(i * 6, 0.08, 100)), Color = Color3.fromRGB(235, 232, 220), Material = Enum.Material.SmoothPlastic, Parent = folder })
	end
	-- Painted ring around the protein shaker.
	disc("ShakerPaintOuter", c, 17, 0.2, c.Y + 0.08, { Color = Color3.fromRGB(255, 200, 40), Material = Enum.Material.SmoothPlastic, CastShadow = false, CanCollide = false, Parent = folder })
	disc("ShakerPaintInner", c, 15.8, 0.2, c.Y + 0.1, { Color = Color3.fromRGB(62, 62, 68), Material = Enum.Material.Asphalt, CastShadow = false, CanCollide = false, Parent = folder })

	proteinShaker(folder, c, zone)

	-- IRON TEMPLE: the brick gym building behind the stations.
	local templeFront = CFrame.lookAt(c + Vector3.new(0, 0, -92), c)
	local temple = building(folder, "IronTemple", templeFront, 110, 34, 34, Color3.fromRGB(150, 74, 58), Enum.Material.Brick, Color3.fromRGB(120, 116, 112))
	part({ Name = "RollerDoor", Size = Vector3.new(24, 18, 0.6), CFrame = templeFront * CFrame.new(0, 9, -0.3), Color = Color3.fromRGB(122, 126, 132), Material = Enum.Material.CorrodedMetal, Parent = temple })
	decor({ Name = "DoorGlow", Size = Vector3.new(26, 0.8, 0.8), CFrame = templeFront * CFrame.new(0, 18.8, -0.6), Color = zone.accent2, Material = Enum.Material.Neon, Parent = temple })
	for _, x in { -44, -30, 30, 44 } do
		for row, y in { 9, 24 } do
			decor({
				Name = "Window",
				Size = Vector3.new(9, 7, 0.4),
				CFrame = templeFront * CFrame.new(x, y, -0.2),
				Color = if row == 2 then Color3.fromRGB(255, 176, 96) else Color3.fromRGB(44, 48, 56),
				Material = if row == 2 then Enum.Material.Neon else Enum.Material.Glass,
				Reflectance = if row == 2 then 0 else 0.25,
				Parent = temple,
			})
		end
	end
	WorldKit.sign(temple, "IRON TEMPLE", templeFront * CFrame.new(0, 29.5, -1.2), Vector2.new(50, 8), zone.accent2, "EST. DAY ONE · NO DAYS OFF", { font = Enum.Font.Bangers })
	-- Rooftop water tank + AC units for the skyline.
	local tankBase = templeFront * CFrame.new(-34, 35.6, 20)
	for _, o in { Vector3.new(-3.5, 0, -3.5), Vector3.new(3.5, 0, -3.5), Vector3.new(-3.5, 0, 3.5), Vector3.new(3.5, 0, 3.5) } do
		decor({ Name = "TankLeg", Size = Vector3.new(0.8, 5, 0.8), CFrame = tankBase * CFrame.new(o + Vector3.new(0, 2.5, 0)), Color = Color3.fromRGB(60, 50, 44), Material = Enum.Material.Metal, Parent = temple })
	end
	part({ Name = "WaterTank", ClassName = "Part", Shape = Enum.PartType.Cylinder, Size = Vector3.new(10, 11, 11), CFrame = tankBase * CFrame.new(0, 10, 0) * CFrame.Angles(0, 0, math.rad(90)), Color = Color3.fromRGB(120, 84, 60), Material = Enum.Material.WoodPlanks, Parent = temple })
	for i, o in { Vector3.new(18, 0, 12), Vector3.new(32, 0, 22) } do
		part({ Name = "ACUnit", Size = Vector3.new(7, 4, 6), CFrame = templeFront * CFrame.new(o + Vector3.new(0, 36.4 + 2, 0)) * CFrame.Angles(0, math.rad(i * 10), 0), Color = Color3.fromRGB(170, 170, 168), Material = Enum.Material.Metal, Parent = temple })
	end

	-- West warehouse (graffiti wall) and east supplement shop.
	local westFront = CFrame.lookAt(c + Vector3.new(-118, 0, -8), c + Vector3.new(0, 0, -8))
	local warehouse = building(folder, "Warehouse", westFront, 64, 24, 36, Color3.fromRGB(112, 62, 52), Enum.Material.Brick, Color3.fromRGB(96, 92, 90))
	part({ Name = "RollerDoor", Size = Vector3.new(16, 14, 0.6), CFrame = westFront * CFrame.new(-18, 7, -0.3), Color = Color3.fromRGB(96, 100, 108), Material = Enum.Material.CorrodedMetal, Parent = warehouse })
	WorldKit.sign(warehouse, "NO PAIN NO MOG", westFront * CFrame.new(10, 13, -0.5), Vector2.new(30, 10), zone.accent, "certified gym district rule #1", GRAFFITI)
	dumpster(folder, CFrame.lookAt(c + Vector3.new(-110, 0, 18), c + Vector3.new(0, 0, 18)))

	local eastFront = CFrame.lookAt(c + Vector3.new(118, 0, -8), c + Vector3.new(0, 0, -8))
	local shop = building(folder, "SuppShop", eastFront, 56, 20, 32, Color3.fromRGB(132, 130, 126), Enum.Material.Concrete, Color3.fromRGB(90, 88, 86))
	decor({ Name = "ShopWindow", Size = Vector3.new(30, 9, 0.4), CFrame = eastFront * CFrame.new(6, 6.5, -0.2), Color = Color3.fromRGB(255, 222, 160), Material = Enum.Material.Neon, Transparency = 0.15, Parent = shop })
	part({ Name = "ShopDoor", Size = Vector3.new(8, 11, 0.4), CFrame = eastFront * CFrame.new(-18, 5.5, -0.2), Color = Color3.fromRGB(40, 44, 52), Material = Enum.Material.Glass, Reflectance = 0.3, Parent = shop })
	decor({ Name = "Awning", Size = Vector3.new(54, 0.6, 7), CFrame = eastFront * CFrame.new(0, 13, -3.2) * CFrame.Angles(math.rad(-15), 0, 0), Color = zone.accent2, Material = Enum.Material.Fabric, Parent = shop })
	WorldKit.sign(shop, "SUPPS 24/7", eastFront * CFrame.new(0, 17.2, -0.8), Vector2.new(30, 4.6), zone.accent, nil)
	dumpster(folder, CFrame.lookAt(c + Vector3.new(112, 0, 28), c + Vector3.new(0, 0, 28)))

	-- Free-standing graffiti walls.
	for i, g in { { "LEG DAY?", "never heard of her", 208 }, { "NATTY OR NOT? 🤔", "don't answer that", -28 } } do
		local p = polar(c, 96, g[3], c.Y + 5)
		WorldKit.sign(folder, g[1], CFrame.lookAt(p, Vector3.new(c.X, p.Y, c.Z)), Vector2.new(26, 10), if i == 1 then Color3.fromRGB(255, 90, 200) else zone.accent2, g[2], GRAFFITI)
	end

	-- Chain-link fences along the south-east and south-west curbs.
	fenceArc(folder, c, 110, 24, 70)
	fenceArc(folder, c, 110, 110, 156)

	-- Gym gear (WorldAssets) in front of the temple and around the street.
	local equipment = {
		{ "SitPress", 10 },
		{ "BenchPress", 7 },
		{ "PunchingBag", 12 },
		{ "DumbbellRack", 6 },
	}
	local angles = { -170, -125, -55, -10, 10, 30, 150, 170, -100, -80, 140, 40 }
	for i, angle in angles do
		local item = equipment[(i - 1) % #equipment + 1]
		local radius = if angle < 0 and angle > -150 then 78 else 74
		local position = polar(c, radius, angle, c.Y)
		local facing = CFrame.lookAt(position, Vector3.new(c.X, c.Y, c.Z))
		local placed = WorldKit.asset(item[1], facing, folder, { height = item[2], collide = true, shadows = true })
		if not placed then
			giantDumbbell(folder, facing, zone.accent2)
		end
	end
	for i, angle in { 38, 142 } do
		local p = polar(c, 54, angle, c.Y)
		giantDumbbell(folder, CFrame.lookAt(p, Vector3.new(c.X, c.Y, c.Z)), if i == 1 then zone.accent else zone.accent2)
	end

	-- Street lamps (none in front of the temple facade).
	for i = 1, 8 do
		local angle = i * 45 + 22.5
		if angle > 230 and angle < 310 then
			continue
		end
		local position = polar(c, 98, angle, c.Y)
		local lamp = WorldKit.asset("StreetLamp", CFrame.lookAt(position, Vector3.new(c.X, c.Y, c.Z)), folder, { height = 24, collide = true })
		if not lamp then
			local pole = part({ Name = "LampPole", Size = Vector3.new(1.2, 22, 1.2), CFrame = CFrame.new(position + Vector3.new(0, 11, 0)), Color = Color3.fromRGB(40, 40, 50), Parent = folder })
			local bulb = decor({ Name = "LampBulb", Size = Vector3.new(3, 1.5, 3), CFrame = CFrame.new(position + Vector3.new(0, 22.5, 0)), Color = zone.accent2, Material = Enum.Material.Neon, Parent = folder })
			WorldKit.light(bulb, zone.accent2, 30, 2)
			pole.CastShadow = true
		end
	end

	-- Steam vents and burning barrels.
	for _, v in { { 62, 20 }, { 62, 160 }, { 88, 45 }, { 88, 135 }, { 32, 60 }, { 32, 120 } } do
		steamVent(folder, polar(c, v[1], v[2], c.Y))
	end
	for _, a in { 190, -10, 125 } do
		fireBarrel(folder, polar(c, 100, a, c.Y))
	end

	-- Drifting embers.
	ambience(folder, c + Vector3.new(0, 10, 0), Vector3.new(200, 20, 200), ColorSequence.new(Color3.fromRGB(255, 170, 60), Color3.fromRGB(255, 90, 40)), 26, {
		Acceleration = Vector3.new(0, 1.5, 0),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.2, 0.3), NumberSequenceKeypoint.new(1, 0) }),
	})
end

local function bubble(parent: Instance, position: Vector3, size: number, color: Color3)
	local b = decor({
		Name = "Bubble",
		ClassName = "Part",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(size, size, size),
		CFrame = CFrame.new(position),
		Color = color,
		Material = Enum.Material.Glass,
		Transparency = 0.55,
		Reflectance = 0.25,
		Parent = parent,
	})
	spin(b, 0.3, 1.2 + size * 0.1)
end

local PETAL = "rbxassetid://243344623" -- Creator Store "Sakura Petal" (decal 243344624)

-- Japanese stone lantern (toro) with a glowing firebox.
local function stoneLantern(parent: Instance, position: Vector3)
	local model = Instance.new("Model")
	model.Name = "StoneLantern"
	local stone = Color3.fromRGB(214, 212, 220)
	part({ Name = "Base", Size = Vector3.new(3.2, 1, 3.2), CFrame = CFrame.new(position + Vector3.new(0, 0.5, 0)), Color = stone, Material = Enum.Material.Slate, Parent = model })
	part({ Name = "Post", ClassName = "Part", Shape = Enum.PartType.Cylinder, Size = Vector3.new(3.6, 1.5, 1.5), CFrame = CFrame.new(position + Vector3.new(0, 2.8, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = stone, Material = Enum.Material.Slate, Parent = model })
	decor({ Name = "Firebox", Size = Vector3.new(2.6, 2.2, 2.6), CFrame = CFrame.new(position + Vector3.new(0, 5.7, 0)), Color = Color3.fromRGB(255, 214, 160), Material = Enum.Material.Neon, Parent = model })
	decor({ Name = "Roof", Size = Vector3.new(4.4, 0.9, 4.4), CFrame = CFrame.new(position + Vector3.new(0, 7.2, 0)), Color = stone, Material = Enum.Material.Slate, Parent = model })
	decor({ Name = "Finial", ClassName = "Part", Shape = Enum.PartType.Ball, Size = Vector3.new(1.1, 1.1, 1.1), CFrame = CFrame.new(position + Vector3.new(0, 8.1, 0)), Color = stone, Material = Enum.Material.Slate, Parent = model })
	model.Parent = parent
end

-- Giant sheet face mask on an easel, cucumber slices for eyes.
local function faceMask(parent: Instance, cframe: CFrame, zone)
	local model = Instance.new("Model")
	model.Name = "SheetMask"
	for _, side in { -1, 1 } do
		decor({ Name = "EaselLeg", Size = Vector3.new(0.6, 16, 0.6), CFrame = cframe * CFrame.new(side * 3.5, 8, 1.5) * CFrame.Angles(math.rad(8), 0, math.rad(side * 6)), Color = Color3.fromRGB(150, 104, 70), Material = Enum.Material.Wood, Parent = model })
	end
	local mask = decor({ Name = "Mask", Size = Vector3.new(10, 13, 0.8), CFrame = cframe * CFrame.new(0, 10, 0), Color = Color3.fromRGB(252, 250, 250), Material = Enum.Material.SmoothPlastic, Parent = model })
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = mask
	for _, side in { -1, 1 } do
		local eye = cframe * CFrame.new(side * 2.3, 11.6, -0.5) * CFrame.Angles(0, math.rad(90), 0)
		decor({ Name = "CucumberEye", ClassName = "Part", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, 3.4, 3.4), CFrame = eye, Color = Color3.fromRGB(100, 180, 80), Material = Enum.Material.SmoothPlastic, Parent = model })
		decor({ Name = "CucumberCore", ClassName = "Part", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.5, 2.7, 2.7), CFrame = eye, Color = Color3.fromRGB(214, 242, 176), Material = Enum.Material.SmoothPlastic, Parent = model })
	end
	decor({ Name = "Smile", Size = Vector3.new(3, 0.7, 0.4), CFrame = cframe * CFrame.new(0, 7, -0.45), Color = zone.accent, Material = Enum.Material.SmoothPlastic, Parent = model })
	model.Parent = parent
	return mask
end

-- Glow-Up Spa: a pink bathhouse garden with onsen pools and cherry blossom.
local function buildSpa(folder: Folder, zone)
	local c = zone.center + Vector3.new(0, 1, 0)
	local M = Enum.Material

	-- Ground: lawn, a pink-stone courtyard and the path to the arrival pad.
	WorldKit.slab(M.Grass, c, 420, 420, -12, 1)
	WorldKit.column(M.Salt, c, 62, -6, 1.15)
	WorldKit.path(M.Salt, c + Vector3.new(0, 0, 56), c + Vector3.new(0, 0, 112), 16, 1.15)

	-- West: steaming onsen (terrain water in a slate basin, rock rim).
	local onsen = c + Vector3.new(-74, 0, 20)
	WorldKit.column(M.Slate, onsen, 18, -8, 1.3)
	WorldKit.column(M.Air, onsen, 14.5, 0, 8)
	WorldKit.column(M.Water, onsen, 14.5, -4, 0)
	local rng = Random.new(9)
	for i = 1, 14 do
		local a = i * (360 / 14) + rng:NextNumber(-8, 8)
		WorldKit.ball(M.Rock, polar(onsen, 17.5, a, c.Y), rng:NextNumber(3.6, 5))
	end
	local steamPart = decor({ Name = "OnsenSteam", Size = Vector3.new(22, 0.5, 22), CFrame = CFrame.new(onsen.X, c.Y - 0.4, onsen.Z), Transparency = 1, CanQuery = false, Parent = folder })
	WorldKit.steam(steamPart, 8)
	local tubSign = billboard(steamPart, UDim2.fromScale(16, 3), Vector3.new(0, 9, 0), 120)
	label(tubSign, "♨️ JACUZZI OF JAWLINES", UDim2.fromScale(1, 1), UDim2.new(), zone.accent)

	-- East: rose milk bath (a raised marble tub of pink milk).
	local bath = c + Vector3.new(74, 0, 20)
	disc("MilkBathRim", bath, 15, 3, c.Y + 2.6, { Color = Color3.fromRGB(255, 255, 255), Material = Enum.Material.Marble, Parent = folder })
	local milk = disc("MilkBath", bath, 13, 0.4, c.Y + 2.75, { Color = Color3.fromRGB(255, 196, 218), Material = Enum.Material.SmoothPlastic, CanCollide = false, Parent = folder })
	WorldKit.steam(milk, 8, Color3.fromRGB(255, 225, 240))
	local bathSign = billboard(milk, UDim2.fromScale(16, 3), Vector3.new(0, 8, 0), 120)
	label(bathSign, "🌸 ROSE MILK BATH", UDim2.fromScale(1, 1), UDim2.new(), zone.accent)

	-- The bathhouse: white plaster, pink tiled gable roof, wooden veranda.
	local front = CFrame.lookAt(c + Vector3.new(0, 0, -92), c)
	local house = Instance.new("Model")
	house.Name = "Bathhouse"
	part({ Name = "Walls", Size = Vector3.new(96, 16, 28), CFrame = front * CFrame.new(0, 8, 14), Color = Color3.fromRGB(255, 248, 244), Material = Enum.Material.Plaster, Parent = house })
	part({ Name = "Veranda", Size = Vector3.new(100, 1.2, 9), CFrame = front * CFrame.new(0, 0.6, -4.5), Color = Color3.fromRGB(176, 120, 82), Material = Enum.Material.WoodPlanks, Parent = house })
	local roofColor = Color3.fromRGB(255, 150, 186)
	part({ ClassName = "WedgePart", Name = "RoofFront", Size = Vector3.new(106, 9, 21), CFrame = front * CFrame.new(0, 20.5, 0.5), Color = roofColor, Material = Enum.Material.ClayRoofTiles, Parent = house })
	part({ ClassName = "WedgePart", Name = "RoofBack", Size = Vector3.new(106, 9, 21), CFrame = front * CFrame.new(0, 20.5, 21.5) * CFrame.Angles(0, math.rad(180), 0), Color = roofColor, Material = Enum.Material.ClayRoofTiles, Parent = house })
	decor({ Name = "Ridge", Size = Vector3.new(107, 1.2, 1.8), CFrame = front * CFrame.new(0, 25.4, 11), Color = Color3.fromRGB(220, 110, 150), Material = Enum.Material.SmoothPlastic, Parent = house })
	for _, x in { -45, -30, -15, 15, 30, 45 } do
		part({ Name = "Post", Size = Vector3.new(1.4, 15, 1.4), CFrame = front * CFrame.new(x, 8.7, -8.5), Color = Color3.fromRGB(120, 76, 56), Material = Enum.Material.Wood, Parent = house })
	end
	part({ Name = "Door", Size = Vector3.new(14, 11, 0.4), CFrame = front * CFrame.new(0, 6.7, -0.2), Color = Color3.fromRGB(110, 72, 52), Material = Enum.Material.Wood, Parent = house })
	local noren = decor({ Name = "Noren", Size = Vector3.new(14, 4.5, 0.3), CFrame = front * CFrame.new(0, 10.4, -0.6), Color = zone.accent, Material = Enum.Material.Fabric, Parent = house })
	local norenGui = Instance.new("SurfaceGui")
	norenGui.Face = Enum.NormalId.Front
	norenGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	norenGui.PixelsPerStud = 24
	norenGui.LightInfluence = 0.4
	norenGui.Parent = noren
	label(norenGui, "♨️ ゆ ♨️", UDim2.fromScale(0.9, 0.8), UDim2.fromScale(0.05, 0.1), Color3.fromRGB(255, 255, 255))
	for _, x in { -38, -22, 22, 38 } do
		decor({ Name = "ShojiFrame", Size = Vector3.new(11, 8, 0.2), CFrame = front * CFrame.new(x, 8, -0.15), Color = Color3.fromRGB(120, 76, 56), Material = Enum.Material.Wood, Parent = house })
		decor({ Name = "Shoji", Size = Vector3.new(10, 7, 0.2), CFrame = front * CFrame.new(x, 8, -0.3), Color = Color3.fromRGB(255, 240, 220), Material = Enum.Material.SmoothPlastic, Parent = house })
	end
	WorldKit.sign(house, "GLOW-UP BATHHOUSE", front * CFrame.new(0, 13.8, -9.4), Vector2.new(34, 4.4), Color3.fromRGB(235, 80, 150), nil, {
		board = Color3.fromRGB(255, 246, 250),
		material = Enum.Material.Marble,
		stroke = Color3.fromRGB(255, 255, 255),
		frameColor = zone.accent,
	})
	WorldKit.stringLights(house, (front * CFrame.new(-50, 16.2, -10)).Position, (front * CFrame.new(50, 16.2, -10)).Position, 1.4, 14, { zone.accent, Color3.fromRGB(255, 255, 255) })
	house.Parent = folder

	-- Giant mirror: "mirror mirror on the wall".
	local mirrorCF = CFrame.lookAt(c + Vector3.new(0, 15, -4), c + Vector3.new(0, 15, 60))
	part({ Name = "MirrorBack", Size = Vector3.new(16, 26, 1.2), CFrame = mirrorCF * CFrame.new(0, 0, 0.6), Color = Color3.fromRGB(255, 215, 94), Material = Enum.Material.SmoothPlastic, Parent = folder })
	part({ Name = "MirrorGlass", Size = Vector3.new(13.5, 23.5, 0.4), CFrame = mirrorCF * CFrame.new(0, 0, -0.2), Color = Color3.fromRGB(210, 235, 255), Material = Enum.Material.Glass, Reflectance = 0.6, Transparency = 0.1, Parent = folder })
	local crest = decor({ Name = "MirrorCrest", ClassName = "Part", Shape = Enum.PartType.Ball, Size = Vector3.new(5, 5, 5), CFrame = mirrorCF * CFrame.new(0, 14.5, 0), Color = zone.accent, Material = Enum.Material.Neon, Parent = folder })
	WorldKit.light(crest, zone.accent, 26, 2)
	disc("MirrorBase", c + Vector3.new(0, 0, -4), 9, 1.2, c.Y + 1.2, { Color = Color3.fromRGB(255, 255, 255), Material = Enum.Material.Marble, Parent = folder })
	local mirrorGui = billboard(crest, UDim2.fromScale(30, 7), Vector3.new(0, 6, 0), 220)
	label(mirrorGui, "🪞 MIRROR MIRROR", UDim2.fromScale(1, 0.6), UDim2.new(), zone.accent)
	label(mirrorGui, "who's the moggest of them all?", UDim2.fromScale(1, 0.4), UDim2.fromScale(0, 0.6), Color3.fromRGB(255, 255, 255))

	-- Cherry blossom: over the pools, round the lawn, a ring behind.
	for _, angle in { 22.5, 157.5, 202.5, 337.5 } do
		WorldKit.tree("Sakura", polar(c, 94, angle, c.Y), folder, 34, nil, angle)
	end
	for i, angle in { 0, 45, 135, 180, 225, 250, 290, 315 } do
		WorldKit.tree("Sakura", polar(c, if angle > 240 and angle < 300 then 136 else 128, angle, c.Y), folder, 30 + (i % 3) * 4, nil, i * 50)
	end

	-- Stone lanterns along the path and by the pools; paper lanterns across the path.
	for _, z in { 72, 100 } do
		for _, x in { -12, 12 } do
			stoneLantern(folder, c + Vector3.new(x, 0.1, z))
		end
		WorldKit.stringLights(folder, c + Vector3.new(-12, 8.4, z), c + Vector3.new(12, 8.4, z), 1.6, 7, { zone.accent, Color3.fromRGB(255, 255, 255), zone.accent2 })
	end
	for _, dz in { -22, 22 } do
		stoneLantern(folder, onsen + Vector3.new(-6, 0, dz))
		stoneLantern(folder, bath + Vector3.new(6, 0, dz))
	end

	-- Towel stacks and cucumber stepping slices.
	local pastel = { Color3.fromRGB(255, 190, 220), Color3.fromRGB(180, 235, 255), Color3.fromRGB(255, 255, 255), Color3.fromRGB(210, 190, 255) }
	for i, angle in { -170, -10, 160, 20 } do
		local p = polar(c, 66, angle, c.Y)
		for level = 0, 3 do
			decor({
				Name = "Towel",
				Size = Vector3.new(5, 1.2, 3.4),
				CFrame = CFrame.new(p + Vector3.new(0, 0.6 + level * 1.2, 0)) * CFrame.Angles(0, math.rad(level * 9 + i * 20), 0),
				Color = pastel[(level + i) % #pastel + 1],
				Material = Enum.Material.Fabric,
				CanCollide = true,
				Parent = folder,
			})
		end
	end
	for i = 1, 6 do
		local p = polar(c, 30 + (i % 2) * 6, 70 + i * 7, c.Y)
		disc("Cucumber", p, 3, 0.5, c.Y + 0.4, { Color = Color3.fromRGB(110, 190, 90), Material = Enum.Material.SmoothPlastic, Parent = folder })
		disc("CucumberCore", p, 2.4, 0.55, c.Y + 0.43, { Color = Color3.fromRGB(210, 240, 170), Material = Enum.Material.SmoothPlastic, CanCollide = false, Parent = folder })
	end

	-- Sheet-mask easels flanking the path.
	for i, angle in { 70, 110 } do
		local p = polar(c, 92, angle, c.Y)
		local mask = faceMask(folder, CFrame.lookAt(p, Vector3.new(c.X, c.Y, c.Z)), zone)
		if i == 1 then
			local gui = billboard(mask, UDim2.fromScale(16, 3), Vector3.new(0, 9, 0), 120)
			label(gui, "🧖 SHEET MASK SZN", UDim2.fromScale(1, 1), UDim2.new(), zone.accent)
		end
	end

	local bubbleColors = { zone.accent, zone.accent2, Color3.fromRGB(255, 255, 255) }
	for i = 1, 10 do
		local p = polar(c, rng:NextNumber(20, 90), rng:NextNumber(0, 360), c.Y + rng:NextNumber(10, 30))
		bubble(folder, p, rng:NextNumber(2.5, 6), bubbleColors[i % #bubbleColors + 1])
	end

	local signs = {
		{ "GLOW UP OR GIVE UP", "spa rule #1", 200, 90 },
		{ "SKIN SO CLEAR", "it has wifi", -20, 90 },
	}
	for i, s in signs do
		local position = polar(c, s[4], s[3], c.Y + 13)
		WorldKit.sign(folder, s[1], CFrame.lookAt(position, Vector3.new(c.X, position.Y, c.Z)), Vector2.new(24, 8), if i % 2 == 0 then Color3.fromRGB(80, 170, 230) else Color3.fromRGB(235, 80, 150), s[2], {
			board = Color3.fromRGB(255, 246, 250),
			material = Enum.Material.Marble,
			stroke = Color3.fromRGB(255, 255, 255),
			subColor = Color3.fromRGB(120, 90, 110),
			frameColor = if i % 2 == 0 then zone.accent2 else zone.accent,
		})
		part({ Name = "SignPost", Size = Vector3.new(1.5, 9, 1.5), CFrame = CFrame.new(position - Vector3.new(0, 8.5, 0)), Color = Color3.fromRGB(255, 255, 255), Material = Enum.Material.Marble, Parent = folder })
	end

	ModelLoader.placeDecor("mewing", CFrame.lookAt(polar(c, 64, 135, c.Y), Vector3.new(c.X, c.Y, c.Z)), 18, folder)
	ModelLoader.placeDecor("skincare", CFrame.lookAt(polar(c, 64, 45, c.Y), Vector3.new(c.X, c.Y, c.Z)), 16, folder)

	-- Falling cherry petals over the whole garden, plus a little sparkle.
	ambience(folder, c + Vector3.new(0, 24, 0), Vector3.new(230, 26, 230), ColorSequence.new(Color3.fromRGB(255, 190, 215), Color3.fromRGB(255, 150, 190)), 70, {
		Texture = PETAL,
		LightEmission = 0,
		LightInfluence = 1,
		Lifetime = NumberRange.new(8, 11),
		Speed = NumberRange.new(0.5, 1.5),
		Acceleration = Vector3.new(1.4, -2.2, 0.6),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-90, 90),
		Size = NumberSequence.new(0.6),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.1, 0), NumberSequenceKeypoint.new(0.85, 0), NumberSequenceKeypoint.new(1, 1) }),
	})
	ambience(folder, c + Vector3.new(0, 10, 0), Vector3.new(160, 14, 160), ColorSequence.new(zone.accent, zone.accent2), 14, {
		Speed = NumberRange.new(1, 3),
		Acceleration = Vector3.new(0, 1.5, 0),
	})
end

-- Sigma Summit's mountain: terrain rock with snow on the upper slopes, a
-- flat snowy plateau on top and a ring of jagged peaks around it.
local function buildMountain(folder: Folder, zone)
	local M = Enum.Material
	local top = zone.center.Y -- plateau surface is top + 1
	local base = Vector3.new(zone.center.X, 0, zone.center.Z)

	local function radiusAt(y: number): number
		local t = math.clamp((y + 8) / (top + 8), 0, 1)
		return 192 - 82 * t ^ 1.3
	end
	for y = -8, top - 4, 4 do
		WorldKit.column(if y >= 56 then M.Snow else M.Rock, base, radiusAt(y), y, y + 4)
	end
	WorldKit.column(M.Snow, base, 108, top - 8, top + 1)

	local rng = Random.new(7)
	-- Rock outcrops breaking through the snow, crags round the foot.
	for i = 1, 16 do
		local y = rng:NextNumber(20, top - 6)
		WorldKit.ball(M.Rock, polar(base, radiusAt(y) + 1, i * 22.5 + rng:NextNumber(-8, 8), y), rng:NextNumber(7, 13))
	end
	for i = 1, 14 do
		local angle = i * (360 / 14) + rng:NextNumber(-8, 8)
		WorldKit.ball(if i % 3 == 0 then M.Slate else M.Rock, polar(base, rng:NextNumber(176, 205), angle, rng:NextNumber(0, 16)), rng:NextNumber(22, 36))
	end

	-- Plateau dressing: a slate court round the throne, a dark path from
	-- the arrival pad, glacier-ice boulders near the rim.
	local c = Vector3.new(zone.center.X, top + 1, zone.center.Z)
	WorldKit.column(M.Slate, c, 22, top - 4, top + 1.1)
	WorldKit.path(M.Basalt, c + Vector3.new(0, 0, 24), c + Vector3.new(0, 0, 100), 12, top + 1.1)
	for i, angle in { 20, 40, 140, 160, 200, 230, 310, 340 } do
		WorldKit.ball(M.Glacier, polar(c, 84 + (i % 2) * 6, angle, top), 4 + (i % 3) * 1.5)
	end

	-- Distant peaks (none towards the hub, +Z).
	for i, angle in { 150, 185, 220, 255, 290, 325, 0, 30 } do
		local center = polar(base, rng:NextNumber(290, 360), angle + rng:NextNumber(-8, 8), 0)
		local height = rng:NextNumber(170, 250)
		local baseRadius = rng:NextNumber(100, 140)
		for y = -10, height, 6 do
			local t = (y + 10) / (height + 10)
			local r = baseRadius * (1 - t) ^ 1.15 + 5
			WorldKit.column(if t > 0.55 then M.Snow else M.Rock, center + Vector3.new(rng:NextNumber(-2, 2), 0, rng:NextNumber(-2, 2)), r, y, y + 6)
		end
		if i % 2 == 0 then
			WorldKit.ball(M.Rock, center + Vector3.new(baseRadius * 0.4, height * 0.35, 0), baseRadius * 0.35)
		end
	end

	-- Jagged spires poking above the plateau edge.
	for i = 1, 10 do
		local angle = i * 36 + 18
		if angle > 60 and angle < 120 then
			continue
		end
		local p = polar(base, 114, angle, top - 12)
		local height = 40 + (i % 3) * 18
		if not WorldKit.asset("RockSpire", CFrame.new(p) * CFrame.Angles(0, math.rad(i * 50), 0), folder, { height = height, collide = true, tint = Color3.fromRGB(104, 110, 128), shadows = true }) then
			part({ Name = "Spire", Size = Vector3.new(12, height, 12), CFrame = CFrame.new(p + Vector3.new(0, height / 2, 0)) * CFrame.Angles(0, math.rad(i * 50), math.rad(4)), Color = Color3.fromRGB(104, 110, 128), Material = Enum.Material.Rock, Parent = folder })
		end
	end
end

-- Aurora: a few wide glowing ribbons (Beams) arcing across the north sky.
local function aurora(folder: Folder, c: Vector3)
	local anchor = decor({ Name = "AuroraAnchor", Size = Vector3.new(1, 1, 1), CFrame = CFrame.new(c + Vector3.new(0, 150, -150)), Transparency = 1, CanQuery = false, Parent = folder })
	local palettes = {
		{ Color3.fromRGB(80, 255, 170), Color3.fromRGB(80, 210, 255), Color3.fromRGB(170, 110, 255) },
		{ Color3.fromRGB(120, 255, 200), Color3.fromRGB(110, 170, 255), Color3.fromRGB(80, 255, 170) },
		{ Color3.fromRGB(170, 110, 255), Color3.fromRGB(80, 230, 220), Color3.fromRGB(120, 255, 160) },
		{ Color3.fromRGB(90, 220, 255), Color3.fromRGB(150, 255, 190), Color3.fromRGB(190, 120, 255) },
	}
	for k = 1, 4 do
		local a0 = Instance.new("Attachment")
		a0.Axis = Vector3.new(0, 0, 1)
		a0.SecondaryAxis = Vector3.new(0, 1, 0)
		a0.Parent = anchor
		local a1 = Instance.new("Attachment")
		a1.Axis = Vector3.new(0, 0, 1)
		a1.SecondaryAxis = Vector3.new(0, 1, 0)
		a1.Parent = anchor
		-- World positions only mean something once parented to the anchor.
		a0.WorldPosition = c + Vector3.new(-420, 140 + k * 20, -140 - k * 55)
		a1.WorldPosition = c + Vector3.new(420, 160 + k * 12, -200 - k * 40)
		local p = palettes[k]
		local beam = Instance.new("Beam")
		beam.Name = "Aurora"
		beam.Attachment0, beam.Attachment1 = a0, a1
		beam.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, p[1]), ColorSequenceKeypoint.new(0.5, p[2]), ColorSequenceKeypoint.new(1, p[3]) })
		beam.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.2, 0.78),
			NumberSequenceKeypoint.new(0.5, 0.66),
			NumberSequenceKeypoint.new(0.8, 0.8),
			NumberSequenceKeypoint.new(1, 1),
		})
		beam.Width0 = 50 + k * 12
		beam.Width1 = 70 + k * 8
		beam.CurveSize0 = 140 * (if k % 2 == 0 then 1 else -1)
		beam.CurveSize1 = 120 * (if k % 2 == 0 then -1 else 1)
		beam.Segments = 40
		beam.LightEmission = 1
		beam.LightInfluence = 0
		beam.Brightness = 2
		beam.FaceCamera = true
		beam.Parent = anchor
	end
end

local function buildSummit(folder: Folder, zone)
	buildMountain(folder, zone)
	local c = zone.center + Vector3.new(0, 1, 0)
	local ice = Color3.fromRGB(140, 220, 255)

	-- Invisible wall so nobody tumbles off the peak (icy rail marks it).
	local segments = 28
	for i = 1, segments do
		local angle = i * (360 / segments)
		local p = polar(c, zone.radius + 1, angle, c.Y + 7)
		local cf = CFrame.lookAt(p, Vector3.new(c.X, p.Y, c.Z))
		part({ Name = "EdgeWall", Size = Vector3.new(2 * math.pi * (zone.radius + 1) / segments + 1, 14, 1), CFrame = cf, Transparency = 1, CanTouch = false, CastShadow = false, Parent = folder })
		decor({ Name = "EdgeRail", Size = Vector3.new(2 * math.pi * (zone.radius + 1) / segments + 0.4, 0.5, 0.5), CFrame = cf * CFrame.new(0, -4.5, 0), Color = ice, Material = Enum.Material.Neon, Parent = folder })
	end

	-- Throne dais facing the arrival point (south).
	local dais = c + Vector3.new(0, 0, -6)
	disc("Dais1", dais, 15, 2, c.Y + 2, { Color = Color3.fromRGB(72, 80, 104), Material = Enum.Material.Slate, Parent = folder })
	disc("Dais1Glow", dais, 15.6, 1.4, c.Y + 1.6, { Color = ice, Material = Enum.Material.Neon, Parent = folder })
	disc("Dais2", dais, 10, 2, c.Y + 4, { Color = Color3.fromRGB(96, 106, 132), Material = Enum.Material.Slate, Parent = folder })
	disc("Dais2Glow", dais, 10.5, 1.4, c.Y + 3.6, { Color = zone.accent, Material = Enum.Material.Neon, Parent = folder })
	local throneCF = CFrame.lookAt(dais + Vector3.new(0, 4, 0), dais + Vector3.new(0, 4, -50)) -- the asset faces its +Z
	local throne = WorldKit.asset("Throne", throneCF, folder, { height = 15, collide = true, shadows = true, name = "SigmaThrone" })
	if not throne then
		part({ Name = "ThroneSeat", Size = Vector3.new(8, 3, 7), CFrame = throneCF * CFrame.new(0, 1.5, 0), Color = Color3.fromRGB(120, 40, 160), Material = Enum.Material.Fabric, Parent = folder })
		part({ Name = "ThroneBack", Size = Vector3.new(8, 14, 1.5), CFrame = throneCF * CFrame.new(0, 7, -3), Color = Color3.fromRGB(255, 215, 94), Material = Enum.Material.Metal, Parent = folder })
	end
	local crown = decor({
		Name = "Crown",
		ClassName = "Part",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(4, 4, 4),
		CFrame = CFrame.new(dais + Vector3.new(0, 24, 0)),
		Color = zone.accent2,
		Material = Enum.Material.Neon,
		Parent = folder,
	})
	spin(crown, 1, 1)
	WorldKit.light(crown, Color3.fromRGB(170, 210, 255), 44, 3)
	emitter(crown, {
		Color = ColorSequence.new(zone.accent2, ice),
		Rate = 20,
		Lifetime = NumberRange.new(1, 2),
		Speed = NumberRange.new(2, 5),
		SpreadAngle = Vector2.new(180, 180),
		Size = NumberSequence.new(0.8, 0),
	})
	local throneGui = billboard(crown, UDim2.fromScale(28, 7), Vector3.new(0, 5, 0), 260)
	label(throneGui, "👑 THE SIGMA THRONE", UDim2.fromScale(1, 0.6), UDim2.new(), zone.accent2)
	label(throneGui, "sit only if you are HIM", UDim2.fromScale(1, 0.4), UDim2.fromScale(0, 0.6), Color3.fromRGB(225, 235, 255))

	-- Ice crystals.
	for i, angle in { -170, -120, -60, -10, 20, 160, 140, 40 } do
		local p = polar(c, if i % 2 == 0 then 80 else 72, angle, c.Y)
		local big = i % 2 == 1
		local tint = if i % 3 == 0 then zone.accent else ice
		local placed = WorldKit.asset(if big then "CrystalBig" else "Crystals", CFrame.new(p) * CFrame.Angles(0, math.rad(i * 37), 0), folder, {
			height = if big then 14 else 7,
			tint = tint,
			collide = big,
		})
		if placed then
			for _, d in placed:GetDescendants() do
				if d:IsA("BasePart") then
					d.Material = Enum.Material.Neon
					d.Transparency = 0.15
				end
			end
		else
			decor({ Name = "Crystal", Size = Vector3.new(4, 12, 4), CFrame = CFrame.new(p + Vector3.new(0, 5, 0)) * CFrame.Angles(math.rad(15), math.rad(i * 37), math.rad(10)), Color = tint, Material = Enum.Material.Neon, Parent = folder })
		end
	end

	-- Giant jawline busts flanking the throne, carved in ice.
	ModelLoader.placeDecor("mewing", CFrame.lookAt(polar(c, 30, -60, c.Y), Vector3.new(c.X, c.Y, c.Z + 60)), 22, folder, Color3.fromRGB(205, 228, 250))
	ModelLoader.placeDecor("mewing", CFrame.lookAt(polar(c, 30, -120, c.Y), Vector3.new(c.X, c.Y, c.Z + 60)), 22, folder, Color3.fromRGB(205, 228, 250))

	local signs = {
		{ "THE GRINDSET NEVER SLEEPS", "and neither do you", 200, 90 },
		{ "ALTITUDE: TOO HIGH FOR MIDS", "🗿", -20, 90 },
	}
	for i, s in signs do
		local position = polar(c, s[4], s[3], c.Y + 12)
		WorldKit.sign(folder, s[1], CFrame.lookAt(position, Vector3.new(c.X, position.Y, c.Z)), Vector2.new(26, 8), if i % 2 == 0 then zone.accent2 else ice, s[2], {
			board = Color3.fromRGB(30, 34, 48),
			frameColor = if i % 2 == 0 then zone.accent2 else ice,
		})
		part({ Name = "SignPost", Size = Vector3.new(1.5, 8, 1.5), CFrame = CFrame.new(position - Vector3.new(0, 8, 0)), Color = Color3.fromRGB(70, 76, 96), Material = Enum.Material.Slate, Parent = folder })
	end

	aurora(folder, c)

	-- Snowfall.
	ambience(folder, c + Vector3.new(0, 34, 0), Vector3.new(230, 40, 230), ColorSequence.new(Color3.fromRGB(255, 255, 255)), 90, {
		LightEmission = 0.3,
		LightInfluence = 0.6,
		Lifetime = NumberRange.new(6, 9),
		Speed = NumberRange.new(1, 2),
		Acceleration = Vector3.new(1.5, -4, 0.5),
		Size = NumberSequence.new(0.35),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.1, 0.1), NumberSequenceKeypoint.new(0.9, 0.1), NumberSequenceKeypoint.new(1, 1) }),
	})
end

local THEMES = {
	gym = buildGym,
	spa = buildSpa,
	summit = buildSummit,
}

-- Whole zone ----------------------------------------------------------------------

local WELCOME_STYLES: { [string]: WorldKit.SignStyle } = {
	gym = GRAFFITI,
	spa = { board = Color3.fromRGB(255, 246, 250), material = Enum.Material.Marble, textColor = Color3.fromRGB(235, 80, 150), stroke = Color3.fromRGB(255, 255, 255), subColor = Color3.fromRGB(120, 90, 110) },
	summit = { board = Color3.fromRGB(30, 34, 48) },
}

function ZoneBuilder.buildZone(world: Instance, zone: ZoneConfig.ZoneDef): Folder
	local folder = Instance.new("Folder")
	folder.Name = "Zone_" .. zone.id

	local floorTop = zone.center.Y + 1
	local c = Vector3.new(zone.center.X, floorTop, zone.center.Z)
	local theme = THEMES[zone.id]
	if not theme then
		-- Themed zones paint their own terrain ground; others get a disc.
		disc("Floor", c, zone.radius, ZONE_FLOOR_THICKNESS, floorTop, {
			Color = zone.floorColor,
			Material = zone.floorMaterial,
			Parent = folder,
		})
		disc("FloorRim", c, zone.radius + 2, ZONE_FLOOR_THICKNESS - 0.2, floorTop - 0.1, {
			Color = zone.accent,
			Material = Enum.Material.Neon,
			CastShadow = false,
			Parent = folder,
		})
	end

	ZoneBuilder.stations(folder, zone, c)

	-- Arrival + way back.
	local arrival = c + Vector3.new(0, 3, 64)
	ZoneService.registerArrival(zone.id, CFrame.lookAt(arrival, Vector3.new(c.X, arrival.Y, c.Z)))
	local hub = ZoneConfig.get(ZoneConfig.HUB) :: ZoneConfig.ZoneDef
	ZoneBuilder.pad(folder, "BackPad", c + Vector3.new(0, 0, 86), hub, hub.accent, "BACK TO PLAZA", "✨ Looksmax Plaza", zone)

	local welcome = c + Vector3.new(-38, 12, 42)
	WorldKit.sign(
		folder,
		("%s %s"):format(zone.icon, string.upper(zone.name)),
		CFrame.lookAt(welcome, welcome + Vector3.new(0.45, 0, 1)),
		Vector2.new(24, 8),
		zone.accent,
		("%s · stations pay x%s"):format(zone.tagline, tostring(zone.zoneMultiplier)),
		WELCOME_STYLES[zone.id]
	)
	part({ Name = "SignPost", Size = Vector3.new(1.5, 8, 1.5), CFrame = CFrame.new(welcome - Vector3.new(0, 8, 0)), Color = zone.stone, Material = zone.stoneMaterial, Parent = folder })

	if theme then
		theme(folder, zone)
	end

	folder.Parent = world
	ModelLoader.load(folder)
	return folder
end

return ZoneBuilder
