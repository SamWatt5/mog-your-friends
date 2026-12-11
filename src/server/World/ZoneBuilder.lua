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
local Voxel = require(ReplicatedStorage.Shared.Voxel)
local TaskConfig = require(ReplicatedStorage.Shared.Config.TaskConfig)
local ZoneConfig = require(ReplicatedStorage.Shared.Config.ZoneConfig)

local WorldKit = require(script.Parent.WorldKit)
local ZoneService = require(script.Parent.ZoneService)
local ModelLoader = require(script.Parent.ModelLoader)

local part, decor = WorldKit.part, WorldKit.decor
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

-- Voxel helpers -----------------------------------------------------------------
-- Every solid shape in the zones is voxel art built with Shared.Voxel: fill
-- a grid, then build() greedy-merges it into a few boxes.

local NEON = Enum.Material.Neon
local GLASS = Enum.Material.Glass

local function pal(color: Color3, material: Enum.Material?, extra: { [string]: any }?): Voxel.PaletteEntry
	local e: { [string]: any } = { color = color, material = material }
	if extra then
		for k, v in extra do
			e[k] = v
		end
	end
	if material == NEON and e.jitter == nil then
		e.jitter = 0
	end
	return e :: any
end

export type VoxOptions = {
	into: Model?, -- build straight into this model (parts become its children)
	collide: boolean?,
	shadow: boolean?,
	centered: boolean?,
	seed: number?,
}

-- Builds `g` and tidies the parts: nothing needs Touched, neon never casts
-- a shadow. Returns the model and its parts.
local function vox(g, parent: Instance, name: string, origin: CFrame, unit: number, palette, opts: VoxOptions?): (Model, { BasePart })
	local o = opts or {}
	local model, parts = g:build({
		parent = if o.into then nil else parent,
		model = o.into,
		name = name,
		unit = unit,
		origin = origin,
		palette = palette,
		collide = o.collide,
		castShadow = o.shadow,
		centered = o.centered,
		seed = o.seed,
	})
	for _, p in parts do
		p.CanTouch = false
		if p.Material == NEON then
			p.CastShadow = false
		end
	end
	return model, parts
end

-- Flat annulus (rIn exclusive, rOut inclusive) of vertical columns.
local function ring(g, cx: number, cz: number, y0: number, y1: number, rIn: number, rOut: number, key: string?)
	for x = math.floor(cx - rOut), math.ceil(cx + rOut) do
		for z = math.floor(cz - rOut), math.ceil(cz + rOut) do
			local d2 = (x - cx) ^ 2 + (z - cz) ^ 2
			if d2 <= rOut * rOut and d2 > rIn * rIn then
				g:box(x, y0, z, x, y1, z, key)
			end
		end
	end
end

-- Disc in the YZ plane (an axle-aligned wheel/plate) from x0 to x1.
local function diskX(g, x0: number, x1: number, cy: number, cz: number, r: number, key: string?)
	for y = math.floor(cy - r), math.ceil(cy + r) do
		for z = math.floor(cz - r), math.ceil(cz + r) do
			if (y - cy) ^ 2 + (z - cz) ^ 2 <= r * r then
				g:box(x0, y, z, x1, y, z, key)
			end
		end
	end
end

-- Disc in the XY plane (a face-on slice) from z0 to z1.
local function diskZ(g, cx: number, cy: number, z0: number, z1: number, r: number, key: string?)
	for x = math.floor(cx - r), math.ceil(cx + r) do
		for y = math.floor(cy - r), math.ceil(cy + r) do
			if (x - cx) ^ 2 + (y - cy) ^ 2 <= r * r then
				g:box(x, y, z0, x, y, z1, key)
			end
		end
	end
end

-- Squash freshly built ground paint to `thickness` with its top at `topY`.
local function flatten(parts: { BasePart }, topY: number, thickness: number)
	for _, p in parts do
		p.Size = Vector3.new(p.Size.X, thickness, p.Size.Z)
		p.Position = Vector3.new(p.Position.X, topY - thickness / 2, p.Position.Z)
	end
end

-- Invisible anchor part for lights, emitters, billboards and prompts.
local function anchorPart(parent: Instance, name: string, cframe: CFrame, size: Vector3): BasePart
	return decor({
		Name = name,
		Size = size,
		CFrame = cframe,
		Transparency = 1,
		CanQuery = false,
		Parent = parent,
	})
end

-- Chunky square sign post: flared foot, shaft, cap. `bottom` is on the floor.
local function signPost(parent: Instance, bottom: Vector3, height: number, color: Color3)
	local g = Voxel.grid()
	local top = math.max(2, math.floor(height / 0.5) - 1)
	g:box(-2, 0, -2, 1, 0, 1, "foot")
	g:box(-1, 1, -1, 0, top - 1, 0, "post")
	g:box(-2, top, -2, 1, top, 1, "foot")
	return vox(g, parent, "SignPost", CFrame.new(bottom), 0.5, {
		post = pal(color),
		foot = pal(Voxel.shade(color, 0.22)),
	})
end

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

		-- Stepped voxel plinth: a dark skirt, the neon "walk up here" ring
		-- and a stone top at floorY + 1.4 (cells are 1 stud, the grid starts
		-- at floorY - 2.6 so the skirt reaches down into the ground).
		local g = Voxel.grid()
		g:cylinder(0, 0, 0, 1, 9.6, "skirt")
		g:cylinder(0, 0, 2, 2, 9.6, "glow")
		g:cylinder(0, 0, 3, 3, 8, "stone")
		vox(g, model, "Plinth", CFrame.new(position.X - 0.5, floorY - 2.6, position.Z - 0.5), 1, {
			skirt = pal(Voxel.shade(zone.stone, 0.2), nil, { name = "Plinth" }),
			stone = pal(zone.stone, nil, { name = "Plinth" }),
			glow = pal(if zone.id == ZoneConfig.HUB then color else zone.accent, NEON, { name = "Glow" }),
		}, { into = model, seed = index })
		-- "Base" is what ModelLoader seats the station prop on (top =
		-- Position.Y + Size.X / 2): an invisible cube flush with the plinth.
		part({
			Name = "Base",
			Size = Vector3.new(1.4, 1.4, 1.4),
			CFrame = CFrame.new(position + Vector3.new(0, 0.7, 0)),
			Transparency = 1,
			CanCollide = false,
			CanTouch = false,
			CanQuery = false,
			Parent = model,
		})
		local pedestal = part({
			Name = "Pedestal",
			Size = Vector3.new(5, 4, 5),
			CFrame = facing.Rotation + position + Vector3.new(0, 3.4, 0),
			Color = zone.stone,
			Material = Enum.Material.SmoothPlastic,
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

	-- Voxel pad: dark skirt, stone ring with a neon rim, glowing centre.
	-- Top at position.Y + 0.6.
	local g = Voxel.grid()
	g:cylinder(0, 0, 0, 0, 6.6, "skirt")
	g:cylinder(0, 0, 1, 1, 5, "stone")
	ring(g, 0, 0, 1, 1, 5, 6.6, "glow")
	g:cylinder(0, 0, 1, 1, 2.2, "core")
	vox(g, model, "PadBase", CFrame.new(position.X - 0.5, position.Y - 1.4, position.Z - 0.5), 1, {
		skirt = pal(Voxel.shade(here.stone, 0.22), nil, { name = "Base" }),
		stone = pal(here.stone, nil, { name = "Base" }),
		glow = pal(color, NEON, { name = "Glow" }),
		core = pal(color, NEON, { name = "Glow", transparency = 0.2 }),
	}, { into = model })
	-- Four floating neon blocks orbit-mark the pad.
	for k = 0, 3 do
		local cube = decor({
			Name = "Ring",
			Size = Vector3.new(1.2, 1.2, 1.2),
			CFrame = CFrame.new(polar(position, 5.6, 45 + k * 90, position.Y + 4.5)),
			Color = color,
			Material = Enum.Material.Neon,
			Parent = model,
		})
		spin(cube, 0.8 + k * 0.1, 0.6)
	end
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
	-- Pillars and lintel are dressed in the destination's colours (brick
	-- red for the gym, pink marble for the spa, slate for the summit).
	local stone = zone.gateColor
	local hub = ZoneConfig.get(ZoneConfig.HUB) :: ZoneConfig.ZoneDef

	-- Platform (30 x 14, top on the floor) with a darker outline.
	local pg = Voxel.grid()
	pg:box(0, 0, 0, 29, 0, 13, "edge")
	pg:box(1, 0, 1, 28, 0, 12, "floor")
	vox(pg, model, "Platform", cframe * CFrame.new(-15, -1, -6), 1, {
		floor = pal(hub.stone, nil, { name = "Platform" }),
		edge = pal(Voxel.shade(hub.stone, 0.15), nil, { name = "Platform" }),
	}, { into = model })

	-- Pillars: banded blocks, a wide foot, neon collars, a capital and
	-- crenellations over the lintel. Cells: x 0..29 = local -15..15,
	-- z 0..3 = local -2..2.
	local g = Voxel.grid()
	for _, x0 in { 2, 24 } do
		g:box(x0, 0, 0, x0 + 3, 27, 3, "stone")
		for y = 5, 23, 4 do
			g:box(x0, y, 0, x0 + 3, y, 3, "band")
		end
		g:box(x0 - 1, 0, -1, x0 + 4, 1, 4, "dark") -- foot
		g:box(x0 - 1, 26, -1, x0 + 4, 26, 4, "dark") -- capital
		for _, y in { 3, 25 } do
			g:box(x0 - 1, y, -1, x0 + 4, y, 4, "glow")
		end
	end
	g:box(0, 27, -1, 29, 27, 4, "glow") -- underside of the lintel
	for x = 0, 27, 3 do
		g:box(x, 33, 0, x + 1, 33, 3, "dark") -- crenels on top
	end
	vox(g, model, "Pillars", cframe * CFrame.new(-15, 0, -2), 1, {
		stone = pal(stone, nil, { name = "Pillar" }),
		band = pal(Voxel.shade(stone, 0.14), nil, { name = "Pillar" }),
		dark = pal(Voxel.shade(stone, 0.3), nil, { name = "Pillar" }),
		glow = pal(zone.accent, NEON, { name = "PillarGlow" }),
	}, { into = model })
	for _, side in { -1, 1 } do
		local orb = decor({
			Name = "Orb",
			Size = Vector3.new(3, 3, 3),
			CFrame = cframe * CFrame.new(side * 11, 36, 0),
			Color = zone.accent2,
			Material = Enum.Material.Neon,
			Parent = model,
		})
		spin(orb, 0.8, 0.7)
		WorldKit.light(orb, zone.accent2, 18, 1.5)
	end
	-- The lintel stays one block (its faces carry the zone name).
	local lintel = part({
		Name = "Lintel",
		Size = Vector3.new(30, 5, 5),
		CFrame = cframe * CFrame.new(0, 30.5, 0),
		Color = stone,
		Material = Enum.Material.SmoothPlastic,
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

local M = Enum.Material

local function giantDumbbell(parent: Instance, cframe: CFrame, color: Color3)
	-- Along the cframe's X; 0.8-stud cells centred on the bar at y 4.5.
	local g = Voxel.grid()
	g:box(-11, -1, -1, 10, 0, 0, "bar")
	for _, s in { { 7, 8, 9, 10 }, { -9, -8, -11, -10 } } do
		diskX(g, s[1], s[2], -0.5, -0.5, 4.75, "plate")
		diskX(g, s[3], s[4], -0.5, -0.5, 4.1, "glow")
	end
	vox(g, parent, "GiantDumbbell", cframe * CFrame.new(0, 4.5, 0), 0.8, {
		bar = pal(Color3.fromRGB(200, 205, 215)),
		plate = pal(Color3.fromRGB(32, 32, 38)),
		glow = pal(color, NEON),
	})
end

local function proteinShaker(parent: Instance, base: Vector3, zone)
	local model = Instance.new("Model")
	model.Name = "ProteinShaker"
	local g = Voxel.grid()
	g:cylinder(0, 0, 0, 0, 12, "glow")
	g:cylinder(0, 0, 1, 1, 11, "plinth")
	g:cylinder(0, 0, 2, 23, 7, "bottle")
	g:cylinder(0, 0, 2, 14, 6, "shake")
	g:cylinder(0, 0, 15, 23, 6, nil)
	g:cylinder(0, 0, 24, 27, 7.5, "lid")
	g:cylinder(0, 0, 28, 31, 2, "lid")
	g:cylinder(0, 0, 32, 32, 2.4, "glow")
	-- Strawberry bits floating in the shake.
	for _, b in { { 3, 6, 2 }, { -4, 9, -1 }, { 1, 12, -4 }, { -2, 4, 4 } } do
		g:set(b[1], b[2], b[3], "berry")
	end
	vox(g, model, "ShakerVoxels", CFrame.new(base.X - 0.5, base.Y, base.Z - 0.5), 1, {
		plinth = pal(Color3.fromRGB(34, 38, 46)),
		glow = pal(zone.accent, NEON),
		bottle = pal(Color3.fromRGB(220, 236, 255), nil, { transparency = 0.45, reflectance = 0.1, jitter = 0 }),
		shake = pal(Color3.fromRGB(255, 150, 200)),
		berry = pal(Color3.fromRGB(230, 50, 90)),
		lid = pal(Color3.fromRGB(255, 77, 180)),
	}, { into = model })
	local shake = anchorPart(model, "Shake", CFrame.new(base + Vector3.new(0, 8.9, 0)), Vector3.new(1, 1, 1))
	WorldKit.light(shake, Color3.fromRGB(255, 150, 200), 22, 2)
	local gui = billboard(shake, UDim2.fromScale(26, 7), Vector3.new(0, 26, 0), 250)
	label(gui, "🥤 PROTEIN", UDim2.fromScale(1, 0.62), UDim2.new(), zone.accent)
	label(gui, "strawberry sigma flavour · 0% natty", UDim2.fromScale(1, 0.38), UDim2.fromScale(0, 0.62), Color3.fromRGB(255, 220, 240))
	model.Parent = parent
end

-- Voxel building whose facade sits at `front` (ground level, centre of the
-- facade, LookVector pointing out at the street). Solid block with mortar
-- bands, corner pilasters, a roof slab + parapet and recessed openings.
-- `palette` needs wall / band / trim plus every opening key; `extra(g, w, h, d)`
-- adds more cells (facade x 0..w-1, y up, z 0 = facade, -1 = in front).
type Opening = { x: number, y: number, w: number, h: number, key: string, sill: boolean?, stripes: string? }
local function building(parent: Instance, name: string, front: CFrame, w: number, h: number, d: number, palette, openings: { Opening }, extra: ((any, number, number, number) -> ())?, seed: number?): Model
	local g = Voxel.grid()
	g:box(0, 0, 0, w - 1, h - 1, d - 1, "wall")
	for y = 3, h - 3, 4 do
		g:box(0, y, 0, w - 1, y, d - 1, "band")
	end
	g:box(0, 0, -1, 1, h - 1, -1, "trim")
	g:box(w - 2, 0, -1, w - 1, h - 1, -1, "trim")
	g:box(0, 0, -1, w - 1, 0, -1, "trim") -- curb skirt
	g:box(-1, h, -1, w, h, d, "trim") -- roof slab
	g:box(-1, h + 1, -1, w, h + 1, -1, "trim") -- parapet
	g:box(-1, h + 1, d, w, h + 1, d, "trim")
	g:box(-1, h + 1, 0, -1, h + 1, d - 1, "trim")
	g:box(w, h + 1, 0, w, h + 1, d - 1, "trim")
	for _, o in openings do
		local x0 = math.floor(w / 2 + o.x - o.w / 2 + 0.5)
		local x1 = x0 + o.w - 1
		local y0, y1 = o.y, o.y + o.h - 1
		g:box(x0, y0, -1, x1, y1, 0, nil)
		g:box(x0, y0, 1, x1, y1, 1, o.key)
		if o.stripes then
			for y = y0 + 1, y1, 2 do
				g:box(x0, y, 1, x1, y, 1, o.stripes)
			end
		end
		if o.sill then
			g:box(x0 - 1, y0 - 1, -1, x1 + 1, y0 - 1, -1, "trim")
		end
	end
	if extra then
		extra(g, w, h, d)
	end
	return (vox(g, parent, name, front * CFrame.new(-w / 2, 0, 0), 1, palette, { seed = seed }))
end

local GRAFFITI: WorldKit.SignStyle = {
	board = Color3.fromRGB(128, 64, 52),
	material = Enum.Material.SmoothPlastic,
	font = Enum.Font.PermanentMarker,
	frame = false,
	stroke = Color3.fromRGB(0, 0, 0),
	subColor = Color3.fromRGB(255, 240, 220),
}

local BRICK_PALETTE = function(wall: Color3, trim: Color3, glow: Color3)
	return {
		wall = pal(wall),
		band = pal(Voxel.shade(wall, 0.16)),
		trim = pal(trim),
		window = pal(Color3.fromRGB(44, 48, 56), GLASS, { reflectance = 0.25 }),
		windowLit = pal(Color3.fromRGB(255, 176, 96), NEON),
		door = pal(Color3.fromRGB(122, 126, 132)),
		doorDark = pal(Color3.fromRGB(92, 96, 102)),
		glow = pal(glow, NEON),
		shopGlow = pal(Color3.fromRGB(255, 222, 160), NEON),
		glass = pal(Color3.fromRGB(40, 44, 52), GLASS, { reflectance = 0.3 }),
		stripeA = pal(glow),
		stripeB = pal(Color3.fromRGB(250, 246, 236)),
		metal = pal(Color3.fromRGB(170, 170, 168)),
		metalDark = pal(Color3.fromRGB(70, 72, 78)),
		wood = pal(Color3.fromRGB(120, 84, 60)),
		woodDark = pal(Color3.fromRGB(84, 58, 42)),
	}
end

-- Chain-link fence along an arc: chunky voxel posts and rails per segment
-- with a see-through chain-link panel between them.
local CHAIN_LINK = "rbxassetid://168093286" -- Creator Store "Chain Link Fence Texture" (decal 168093288)
local FENCE_PALETTE = {
	post = pal(Color3.fromRGB(150, 152, 158)),
	cap = pal(Color3.fromRGB(110, 112, 118)),
}
local function fenceArc(parent: Instance, c: Vector3, radius: number, fromAngle: number, toAngle: number)
	local model = Instance.new("Model")
	model.Name = "ChainLinkFence"
	local step = math.deg(16 / radius)
	local count = math.max(1, math.floor((toAngle - fromAngle) / step + 0.5))
	step = (toAngle - fromAngle) / count
	for i = 0, count - 1 do
		local a = fromAngle + i * step
		local p = polar(c, radius, a, c.Y)
		local q = polar(c, radius, a + step, c.Y)
		local len = (q - p).Magnitude
		-- Segment frame: X runs from p to q.
		local seg = CFrame.lookAt(p, q) * CFrame.Angles(0, math.rad(90), 0)
		local cells = math.floor(len / 0.5 + 0.5)
		local g = Voxel.grid()
		g:box(-1, 0, -1, 0, 19, 0, "post")
		g:box(-1, 20, -1, 0, 20, 0, "cap")
		if i == count - 1 then
			g:box(cells - 1, 0, -1, cells, 19, 0, "post")
			g:box(cells - 1, 20, -1, cells, 20, 0, "cap")
		end
		g:box(1, 18, -1, cells - 2, 18, -1, "post") -- top rail
		g:box(1, 1, -1, cells - 2, 1, -1, "post") -- bottom rail
		vox(g, model, "FenceSegment", seg, 0.5, FENCE_PALETTE, { into = model, shadow = false })
		local mid = (p + q) / 2 + Vector3.new(0, 5, 0)
		local panel = part({
			Name = "Mesh",
			Size = Vector3.new(len, 8.4, 0.1),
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
	end
	model.Parent = parent
end

local function fireBarrel(parent: Instance, position: Vector3)
	local g = Voxel.grid()
	g:cylinder(0, 0, 0, 6, 2.6, "barrel")
	ring(g, 0, 0, 1, 1, 1.6, 2.6, "rust")
	g:cylinder(0, 0, 6, 6, 1.6, "coal")
	local barrel = vox(g, parent, "FireBarrel", CFrame.new(position.X - 0.25, position.Y, position.Z - 0.25), 0.5, {
		barrel = pal(Color3.fromRGB(112, 66, 46)),
		rust = pal(Color3.fromRGB(76, 44, 32)),
		coal = pal(Color3.fromRGB(255, 120, 40), NEON),
	})
	local flame = decor({ Name = "Flame", Size = Vector3.new(2, 0.4, 2), CFrame = CFrame.new(position + Vector3.new(0, 3.8, 0)), Transparency = 1, CanQuery = false, Parent = barrel })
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
	-- 0.5-stud cells, 10 x 5.5 x 5 studs, centred on the cframe.
	local g = Voxel.grid()
	g:box(0, 1, 0, 19, 9, 9, "body")
	g:box(0, 4, -1, 19, 4, -1, "body") -- side rib
	g:box(-1, 10, -1, 20, 10, 10, "lid")
	g:box(-1, 11, 4, 20, 11, 10, "lid") -- half-open back flap
	for _, x in { 1, 17 } do
		for _, z in { 1, 7 } do
			g:box(x, 0, z, x + 1, 0, z + 1, "wheel")
		end
	end
	vox(g, parent, "Dumpster", cframe * CFrame.new(-5, 0, -2.5), 0.5, {
		body = pal(Color3.fromRGB(46, 92, 64)),
		lid = pal(Color3.fromRGB(34, 64, 46)),
		wheel = pal(Color3.fromRGB(30, 30, 34)),
	})
end

local function steamVent(parent: Instance, position: Vector3)
	local g = Voxel.grid()
	g:box(0, 0, 0, 9, 0, 9, "frame")
	g:box(1, 0, 1, 8, 0, 8, "slot")
	g:box(4, 0, 1, 5, 0, 8, "frame")
	local model = vox(g, parent, "SteamVent", CFrame.new(position.X - 2.5, position.Y - 0.3, position.Z - 2.5), 0.5, {
		frame = pal(Color3.fromRGB(90, 90, 96)),
		slot = pal(Color3.fromRGB(28, 28, 32)),
	}, { collide = false, shadow = false })
	local grate = anchorPart(model, "Steam", CFrame.new(position + Vector3.new(0, 0.15, 0)), Vector3.new(5, 0.4, 5))
	WorldKit.steam(grate, 7, Color3.fromRGB(235, 230, 225))
end

local function voxelLamp(parent: Instance, position: Vector3, color: Color3)
	local g = Voxel.grid()
	g:box(-1, 0, -1, 1, 0, 1, "pole")
	g:box(0, 1, 0, 0, 21, 0, "pole")
	g:box(-1, 22, -1, 1, 22, 1, "pole")
	g:box(-1, 23, -1, 1, 23, 1, "bulb")
	g:box(-2, 24, -2, 2, 24, 2, "pole")
	local model = vox(g, parent, "StreetLampVoxel", CFrame.new(position.X - 0.5, position.Y, position.Z - 0.5), 1, {
		pole = pal(Color3.fromRGB(40, 40, 50)),
		bulb = pal(color, NEON),
	})
	local bulb = anchorPart(model, "LampBulb", CFrame.new(position + Vector3.new(0, 23.5, 0)), Vector3.new(1, 1, 1))
	WorldKit.light(bulb, color, 30, 2)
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
		decor({ Name = "Crossing", Size = Vector3.new(3, 0.2, 12), CFrame = CFrame.new(c + Vector3.new(i * 6, 0.08, 100)), Color = Color3.fromRGB(235, 232, 220), Material = Enum.Material.SmoothPlastic, Parent = folder })
	end
	-- Painted stepped ring around the protein shaker.
	local paint = Voxel.grid()
	ring(paint, 0, 0, 0, 0, 7.6, 8.6, "paint")
	local _, paintParts = vox(paint, folder, "ShakerPaint", CFrame.new(c.X - 1, c.Y, c.Z - 1), 2, {
		paint = pal(Color3.fromRGB(255, 200, 40), nil, { jitter = 0 }),
	}, { collide = false, shadow = false })
	flatten(paintParts, c.Y + 0.15, 0.2)

	proteinShaker(folder, c, zone)

	local brickPal = BRICK_PALETTE(Color3.fromRGB(150, 74, 58), Color3.fromRGB(120, 116, 112), zone.accent2)

	-- IRON TEMPLE: the brick gym building behind the stations.
	local templeFront = CFrame.lookAt(c + Vector3.new(0, 0, -92), c)
	local openings: { Opening } = {
		{ x = 0, y = 0, w = 24, h = 18, key = "door", stripes = "doorDark" },
	}
	for _, x in { -44, -30, 30, 44 } do
		table.insert(openings, { x = x, y = 6, w = 9, h = 7, key = "window", sill = true })
		table.insert(openings, { x = x, y = 21, w = 9, h = 7, key = "windowLit", sill = true })
	end
	local temple = building(folder, "IronTemple", templeFront, 110, 34, 34, brickPal, openings, function(g, w)
		g:box(w / 2 - 13, 18, -1, w / 2 + 12, 18, -1, "glow") -- door glow strip
	end, 1)
	WorldKit.sign(temple, "IRON TEMPLE", templeFront * CFrame.new(0, 29, -1.9), Vector2.new(50, 7), zone.accent2, "EST. DAY ONE · NO DAYS OFF", { font = Enum.Font.Bangers })
	-- Rooftop water tank + AC units for the skyline (roof top at y 35).
	local tank = Voxel.grid()
	for _, o in { { 1, 1 }, { 8, 1 }, { 1, 8 }, { 8, 8 } } do
		tank:box(o[1], 0, o[2], o[1], 4, o[2], "metalDark")
	end
	tank:cylinder(4.5, 4.5, 5, 14, 5, "wood")
	for _, y in { 7, 12 } do
		ring(tank, 4.5, 4.5, y, y, 4, 5, "woodDark")
	end
	tank:cylinder(4.5, 4.5, 15, 15, 4, "woodDark")
	tank:cylinder(4.5, 4.5, 16, 16, 2.5, "woodDark")
	tank:cylinder(4.5, 4.5, 17, 17, 1, "woodDark")
	vox(tank, temple, "WaterTank", templeFront * CFrame.new(-39, 35, 15), 1, brickPal, { into = temple :: Model })
	for _, o in { Vector3.new(18, 0, 12), Vector3.new(32, 0, 22) } do
		local ac = Voxel.grid()
		ac:box(0, 0, 0, 6, 3, 5, "metal")
		ac:box(1, 4, 1, 5, 4, 4, "metalDark")
		ac:box(2, 4, 2, 4, 4, 3, "metal")
		vox(ac, temple, "ACUnit", templeFront * CFrame.new(o.X - 3.5, 35, o.Z - 3), 1, brickPal, { into = temple :: Model })
	end

	-- West warehouse (graffiti wall) and east supplement shop.
	local westFront = CFrame.lookAt(c + Vector3.new(-118, 0, -8), c + Vector3.new(0, 0, -8))
	local warePal = BRICK_PALETTE(Color3.fromRGB(112, 62, 52), Color3.fromRGB(96, 92, 90), zone.accent)
	local warehouse = building(folder, "Warehouse", westFront, 64, 24, 36, warePal, {
		{ x = -18, y = 0, w = 16, h = 14, key = "door", stripes = "doorDark" },
		{ x = -18, y = 17, w = 6, h = 4, key = "window", sill = true },
		{ x = 22, y = 17, w = 6, h = 4, key = "windowLit", sill = true },
	}, nil, 2)
	WorldKit.sign(warehouse, "NO PAIN NO MOG", westFront * CFrame.new(10, 9, -0.5), Vector2.new(30, 10), zone.accent, "certified gym district rule #1", GRAFFITI)
	dumpster(folder, CFrame.lookAt(c + Vector3.new(-110, 0, 18), c + Vector3.new(0, 0, 18)))

	local eastFront = CFrame.lookAt(c + Vector3.new(118, 0, -8), c + Vector3.new(0, 0, -8))
	local shopPal = BRICK_PALETTE(Color3.fromRGB(132, 130, 126), Color3.fromRGB(90, 88, 86), zone.accent2)
	local shop = building(folder, "SuppShop", eastFront, 56, 20, 32, shopPal, {
		{ x = 6, y = 2, w = 30, h = 9, key = "shopGlow" },
		{ x = -18, y = 0, w = 8, h = 11, key = "glass" },
	}, function(g, w)
		-- Striped stepped awning over the windows.
		for x = 1, w - 2 do
			local key = if math.floor((x - 1) / 4) % 2 == 0 then "stripeA" else "stripeB"
			g:box(x, 14, -2, x, 14, -1, key)
			g:box(x, 13, -4, x, 13, -3, key)
			g:box(x, 12, -6, x, 12, -5, key)
		end
	end, 3)
	WorldKit.sign(shop, "SUPPS 24/7", eastFront * CFrame.new(0, 17.6, -0.9), Vector2.new(30, 4.6), zone.accent, nil)
	dumpster(folder, CFrame.lookAt(c + Vector3.new(112, 0, 28), c + Vector3.new(0, 0, 28)))

	-- Free-standing graffiti walls: a voxel brick wall with the tag on it.
	for i, g in { { "LEG DAY?", "never heard of her", 208 }, { "NATTY OR NOT? 🤔", "don't answer that", -28 } } do
		local p = polar(c, 96, g[3], c.Y + 5)
		local signCF = CFrame.lookAt(p, Vector3.new(c.X, p.Y, c.Z))
		local wall = Voxel.grid()
		wall:box(0, 0, 0, 27, 10, 1, "wall")
		for y = 2, 10, 3 do
			wall:box(0, y, 0, 27, y, 1, "band")
		end
		wall:box(-1, 0, -1, 0, 12, 2, "trim")
		wall:box(27, 0, -1, 28, 12, 2, "trim")
		wall:box(-1, 11, 0, 28, 11, 1, "trim")
		vox(wall, folder, "GraffitiWall", signCF * CFrame.new(-14, -5, 0.4), 1, brickPal, { seed = 10 + i })
		WorldKit.sign(folder, g[1], signCF, Vector2.new(26, 10), if i == 1 then Color3.fromRGB(255, 90, 200) else zone.accent2, g[2], GRAFFITI)
	end

	-- Chain-link fences along the south-east and south-west curbs.
	fenceArc(folder, c, 110, 24, 70)
	fenceArc(folder, c, 110, 110, 156)

	-- Gym gear (VoxelProps / WorldAssets) in front of the temple and around the street.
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
			voxelLamp(folder, position, zone.accent2)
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
		Size = Vector3.new(size, size, size),
		CFrame = CFrame.new(position) * CFrame.Angles(math.rad(20), math.rad(35), 0),
		Color = color,
		Material = Enum.Material.Glass,
		Transparency = 0.5,
		Reflectance = 0.25,
		Parent = parent,
	})
	spin(b, 0.3, 1.2 + size * 0.1)
end

local PETAL = "rbxassetid://243344623" -- Creator Store "Sakura Petal" (decal 243344624)

local LANTERN_PALETTE = {
	stone = pal(Color3.fromRGB(214, 212, 220)),
	dark = pal(Color3.fromRGB(170, 166, 180)),
	fire = pal(Color3.fromRGB(255, 170, 110), NEON),
}

-- Japanese stone lantern (toro) with a glowing firebox, 0.5-stud cells.
local function stoneLantern(parent: Instance, position: Vector3)
	local g = Voxel.grid()
	g:box(-3, 0, -3, 3, 1, 3, "dark")
	g:box(-1, 2, -1, 1, 8, 1, "stone")
	g:box(-3, 9, -3, 3, 9, 3, "stone")
	g:box(-2, 10, -2, 2, 13, 2, "fire")
	for _, x in { -2, 2 } do
		for _, z in { -2, 2 } do
			g:box(x, 10, z, x, 13, z, "stone")
		end
	end
	g:box(-4, 14, -4, 4, 14, 4, "dark")
	g:box(-3, 15, -3, 3, 15, 3, "stone")
	for _, x in { -4, 4 } do
		for _, z in { -4, 4 } do
			g:set(x, 15, z, "dark") -- upturned roof corners
		end
	end
	g:box(-1, 16, -1, 1, 16, 1, "stone")
	g:set(0, 17, 0, "stone")
	vox(g, parent, "StoneLantern", CFrame.new(position.X - 0.25, position.Y, position.Z - 0.25), 0.5, LANTERN_PALETTE)
end

-- Giant sheet face mask on an easel, cucumber slices for eyes. `cframe` is
-- on the floor, LookVector towards the viewer. Returns an anchor at the
-- mask's centre.
local function faceMask(parent: Instance, cframe: CFrame, zone)
	local g = Voxel.grid()
	for x = -10, 9 do
		for y = 7, 32 do
			local dx, dy = (x + 0.5) / 10, (y - 19.5) / 13
			if dx * dx + dy * dy <= 1 then
				g:box(x, y, -1, x, y, 0, "mask")
			end
		end
	end
	for _, cx in { 4.1, -5.1 } do
		diskZ(g, cx, 22.7, -2, -2, 3.4, "rind")
		diskZ(g, cx, 22.7, -2, -2, 2.6, "cuke")
	end
	g:box(-3, 13, -2, 2, 13, -2, "smile")
	g:set(-4, 14, -2, "smile")
	g:set(3, 14, -2, "smile")
	g:box(-8, 0, 1, -7, 33, 2, "wood")
	g:box(6, 0, 1, 7, 33, 2, "wood")
	g:box(-1, 0, 5, 0, 29, 6, "wood")
	g:box(-1, 30, 3, 0, 30, 4, "wood")
	g:box(-9, 6, -3, 8, 6, 2, "wood") -- tray
	local model = vox(g, parent, "SheetMask", cframe, 0.5, {
		mask = pal(Color3.fromRGB(252, 250, 250)),
		rind = pal(Color3.fromRGB(80, 160, 70)),
		cuke = pal(Color3.fromRGB(214, 242, 176)),
		smile = pal(zone.accent),
		wood = pal(Color3.fromRGB(150, 104, 70)),
	})
	return anchorPart(model, "Mask", cframe * CFrame.new(0, 10, 0), Vector3.new(1, 1, 1))
end

-- Glow-Up Spa: a pink bathhouse garden with onsen pools and cherry blossom.
local function buildSpa(folder: Folder, zone)
	local c = zone.center + Vector3.new(0, 1, 0)

	-- Ground: lawn, a pink-stone courtyard and the path to the arrival pad.
	WorldKit.slab(M.Grass, c, 420, 420, -12, 1)
	WorldKit.column(M.Salt, c, 62, -6, 1.15)
	WorldKit.path(M.Salt, c + Vector3.new(0, 0, 56), c + Vector3.new(0, 0, 112), 16, 1.15)

	-- West: steaming onsen (water in a slate basin, rock rim).
	local onsen = c + Vector3.new(-74, 0, 20)
	WorldKit.column(M.Slate, onsen, 18, -8, 1.3)
	WorldKit.column(M.Air, onsen, 14.5, 0, 8)
	WorldKit.column(M.Water, onsen, 14.5, -4, 0)
	local rng = Random.new(9)
	for i = 1, 14 do
		local a = i * (360 / 14) + rng:NextNumber(-8, 8)
		WorldKit.ball(M.Rock, polar(onsen, 17.5, a, c.Y), rng:NextNumber(3.6, 5))
	end
	local steamPart = anchorPart(folder, "OnsenSteam", CFrame.new(onsen.X, c.Y - 0.4, onsen.Z), Vector3.new(22, 0.5, 22))
	WorldKit.steam(steamPart, 8)
	local tubSign = billboard(steamPart, UDim2.fromScale(16, 3), Vector3.new(0, 9, 0), 120)
	label(tubSign, "♨️ JACUZZI OF JAWLINES", UDim2.fromScale(1, 1), UDim2.new(), zone.accent)

	-- East: rose milk bath (a raised marble tub of pink milk, petals afloat).
	local bath = c + Vector3.new(74, 0, 20)
	local bg = Voxel.grid()
	ring(bg, 0, 0, 0, 3, 13, 15, "marble")
	bg:cylinder(0, 0, 0, 1, 13, "marble")
	bg:cylinder(0, 0, 2, 2, 13, "milk")
	for _, p in { { 4, 3 }, { -6, 2 }, { 1, -7 }, { -3, 8 }, { 8, -4 }, { -9, -3 }, { 6, 8 } } do
		bg:set(p[1], 3, p[2], "petal")
	end
	local _, bathParts = vox(bg, folder, "MilkBathTub", CFrame.new(bath.X - 0.5, c.Y - 0.4, bath.Z - 0.5), 1, {
		marble = pal(Color3.fromRGB(255, 255, 255)),
		milk = pal(Color3.fromRGB(255, 196, 218), nil, { name = "Milk" }),
		petal = pal(Color3.fromRGB(240, 90, 140), nil, { name = "Petal" }),
	})
	for _, p in bathParts do
		if p.Name == "Milk" or p.Name == "Petal" then
			p.CanCollide = false
			if p.Name == "Petal" then
				p.Size = Vector3.new(p.Size.X, 0.3, p.Size.Z)
				p.Position -= Vector3.new(0, 0.35, 0)
			end
		end
	end
	local milk = anchorPart(folder, "MilkBath", CFrame.new(bath.X, c.Y + 2.6, bath.Z), Vector3.new(26, 0.4, 26))
	WorldKit.steam(milk, 8, Color3.fromRGB(255, 225, 240))
	local bathSign = billboard(milk, UDim2.fromScale(16, 3), Vector3.new(0, 8, 0), 120)
	label(bathSign, "🌸 ROSE MILK BATH", UDim2.fromScale(1, 1), UDim2.new(), zone.accent)

	-- The bathhouse: white plaster, stepped pink gable roof, wooden veranda.
	-- Cells: x 0..99 = local -50..50, z k = local k - 10 (facade at z 10).
	local front = CFrame.lookAt(c + Vector3.new(0, 0, -92), c)
	local house = Instance.new("Model")
	house.Name = "Bathhouse"
	local hg = Voxel.grid()
	hg:box(2, 0, 10, 97, 15, 37, "plaster")
	hg:box(2, 0, 10, 97, 0, 37, "beam") -- sill
	hg:box(1, 15, 9, 98, 15, 9, "beam") -- eave beam
	for z = 1, 9 do
		hg:box(1, 0, z, 98, 0, z, if z % 2 == 0 then "deck" else "deckDark")
	end
	for _, x in { -45, -30, -15, 15, 30, 45 } do
		hg:box(50 + x, 1, 1, 50 + x, 15, 1, "beam")
	end
	hg:box(43, 1, 10, 56, 11, 10, nil) -- door recess
	hg:box(43, 1, 11, 56, 11, 11, "door")
	for _, x in { -38, -22, 22, 38 } do
		local x0, x1 = 50 + x - 5, 50 + x + 5
		hg:box(x0, 4, 10, x1, 11, 10, "beam")
		hg:box(x0 + 1, 5, 10, x1 - 1, 10, 10, "shoji")
		hg:box(50 + x, 5, 10, 50 + x, 10, 10, "beam")
		hg:box(x0 + 1, 7, 10, x1 - 1, 7, 10, "beam")
	end
	for k = 0, 9 do
		local inset = math.floor(k * 2.1)
		hg:box(-3, 16 + k, inset, 102, 16 + k, 41 - inset, if k == 0 then "roofEdge" elseif k == 9 then "ridge" else "roof")
	end
	hg:box(-4, 26, 20, 103, 26, 21, "ridge")
	vox(hg, folder, "BathhouseVoxels", front * CFrame.new(-50, 0, -10), 1, {
		plaster = pal(Color3.fromRGB(255, 248, 244)),
		beam = pal(Color3.fromRGB(120, 76, 56)),
		deck = pal(Color3.fromRGB(176, 120, 82)),
		deckDark = pal(Color3.fromRGB(150, 100, 68)),
		door = pal(Color3.fromRGB(110, 72, 52)),
		shoji = pal(Color3.fromRGB(255, 240, 220)),
		roof = pal(Color3.fromRGB(255, 150, 186)),
		roofEdge = pal(Color3.fromRGB(220, 110, 150)),
		ridge = pal(Color3.fromRGB(200, 90, 135)),
	}, { into = house, seed = 4 })
	local noren = decor({ Name = "Noren", Size = Vector3.new(14, 4.5, 0.3), CFrame = front * CFrame.new(0, 10.4, -0.6), Color = zone.accent, Material = Enum.Material.Fabric, Parent = house })
	local norenGui = Instance.new("SurfaceGui")
	norenGui.Face = Enum.NormalId.Front
	norenGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	norenGui.PixelsPerStud = 24
	norenGui.LightInfluence = 0.4
	norenGui.Parent = noren
	label(norenGui, "♨️ ゆ ♨️", UDim2.fromScale(0.9, 0.8), UDim2.fromScale(0.05, 0.1), Color3.fromRGB(255, 255, 255))
	WorldKit.sign(house, "GLOW-UP BATHHOUSE", front * CFrame.new(0, 13.6, -9.6), Vector2.new(34, 4.4), Color3.fromRGB(235, 80, 150), nil, {
		board = Color3.fromRGB(255, 246, 250),
		material = Enum.Material.SmoothPlastic,
		stroke = Color3.fromRGB(255, 255, 255),
		frameColor = zone.accent,
	})
	WorldKit.stringLights(house, (front * CFrame.new(-50, 15.8, -10.4)).Position, (front * CFrame.new(50, 15.8, -10.4)).Position, 1.4, 14, { zone.accent, Color3.fromRGB(255, 255, 255) })
	house.Parent = folder

	-- Giant mirror: "mirror mirror on the wall". Gold voxel frame with a
	-- stepped arch, glass pane, a neon heart crest.
	local mirrorCF = CFrame.lookAt(c + Vector3.new(0, 15, -4), c + Vector3.new(0, 15, 60))
	local mg = Voxel.grid()
	mg:box(0, 0, 0, 15, 25, 0, "gold")
	mg:box(0, 0, -1, 1, 25, -1, "gold")
	mg:box(14, 0, -1, 15, 25, -1, "gold")
	mg:box(0, 0, -1, 15, 1, -1, "gold")
	mg:box(0, 24, -1, 15, 25, -1, "gold")
	for y = 22, 25 do
		local n = y - 22
		mg:box(0, y, -1, n, y, 0, nil)
		mg:box(15 - n, y, -1, 15, y, 0, nil)
	end
	for _, j in { { 7, 25 }, { 8, 25 }, { 0, 12 }, { 15, 12 }, { 7, 0 }, { 8, 0 } } do
		mg:set(j[1], j[2], -2, "jewel")
	end
	mg:box(1, -1, -1, 3, -1, 0, "goldDark")
	mg:box(12, -1, -1, 14, -1, 0, "goldDark")
	local heart = { " XX.XX ", "XXXXXXX", "XXXXXXX", " XXXXX ", "  XXX  ", "   X   " }
	for r, row in heart do
		for col = 1, #row do
			if string.sub(row, col, col) == "X" then
				mg:box(4 + col, 32 - r, -1, 4 + col, 32 - r, 0, "crest")
			end
		end
	end
	local mirrorModel = vox(mg, folder, "Mirror", mirrorCF * CFrame.new(-8, -13, 0), 1, {
		gold = pal(Color3.fromRGB(255, 215, 94)),
		goldDark = pal(Color3.fromRGB(210, 160, 60)),
		jewel = pal(zone.accent2, NEON),
		crest = pal(zone.accent, NEON),
	})
	part({ Name = "MirrorGlass", Size = Vector3.new(12, 22, 0.4), CFrame = mirrorCF * CFrame.new(0, 0, -0.2), Color = Color3.fromRGB(210, 235, 255), Material = Enum.Material.Glass, Reflectance = 0.6, Transparency = 0.1, Parent = mirrorModel })
	local crest = anchorPart(mirrorModel, "MirrorCrest", mirrorCF * CFrame.new(0, 15.5, -0.5), Vector3.new(1, 1, 1))
	WorldKit.light(crest, zone.accent, 26, 2)
	local base = Voxel.grid()
	base:cylinder(0, 0, 0, 0, 9.5, "lip")
	base:cylinder(0, 0, 1, 1, 8, "marble")
	vox(base, folder, "MirrorBase", CFrame.new(c.X - 0.5, c.Y - 0.8, c.Z - 4.5), 1, {
		marble = pal(Color3.fromRGB(255, 255, 255)),
		lip = pal(zone.accent),
	})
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
	local towelPalette = { t1 = pal(pastel[1]), t2 = pal(pastel[2]), t3 = pal(pastel[3]), t4 = pal(pastel[4]) }
	for i, angle in { -170, -10, 160, 20 } do
		local p = polar(c, 66, angle, c.Y)
		local g = Voxel.grid()
		for level = 0, 3 do
			local dx = (level + i) % 2
			local dz = if level == 2 then 1 else 0
			g:box(-5 + dx, level * 2, -3 + dz, 4 + dx, level * 2 + 1, 3 + dz, "t" .. ((level + i) % 4 + 1))
		end
		vox(g, folder, "Towels", CFrame.new(p.X, p.Y, p.Z) * CFrame.Angles(0, math.rad(i * 20), 0), 0.5, towelPalette)
	end
	local cukePalette = {
		rind = pal(Color3.fromRGB(110, 190, 90)),
		core = pal(Color3.fromRGB(210, 240, 170)),
		seed = pal(Color3.fromRGB(170, 210, 120)),
	}
	for i = 1, 6 do
		local p = polar(c, 30 + (i % 2) * 6, 70 + i * 7, c.Y)
		local g = Voxel.grid()
		g:cylinder(0, 0, 0, 0, 2.6, "rind")
		g:cylinder(0, 0, 0, 0, 1.6, "core")
		g:set(0, 0, 0, "seed")
		local _, parts = vox(g, folder, "Cucumber", CFrame.new(p.X - 0.5, p.Y, p.Z - 0.5), 1, cukePalette, { shadow = false })
		flatten(parts, c.Y + 0.4, 0.5)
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
		bubble(folder, p, rng:NextNumber(2.5, 5), bubbleColors[i % #bubbleColors + 1])
	end

	local signs = {
		{ "GLOW UP OR GIVE UP", "spa rule #1", 200, 90 },
		{ "SKIN SO CLEAR", "it has wifi", -20, 90 },
	}
	for i, s in signs do
		local position = polar(c, s[4], s[3], c.Y + 13)
		WorldKit.sign(folder, s[1], CFrame.lookAt(position, Vector3.new(c.X, position.Y, c.Z)), Vector2.new(24, 8), if i % 2 == 0 then Color3.fromRGB(80, 170, 230) else Color3.fromRGB(235, 80, 150), s[2], {
			board = Color3.fromRGB(255, 246, 250),
			material = Enum.Material.SmoothPlastic,
			stroke = Color3.fromRGB(255, 255, 255),
			subColor = Color3.fromRGB(120, 90, 110),
			frameColor = if i % 2 == 0 then zone.accent2 else zone.accent,
		})
		signPost(folder, position - Vector3.new(0, 13, 0), 9, Color3.fromRGB(255, 255, 255))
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

-- Voxel rock spire (fallback when VoxelProps/WorldAssets has no RockSpire):
-- stacked shrinking blocks with a snowy tip.
local function voxelSpire(parent: Instance, base: Vector3, height: number, color: Color3, seed: number)
	local rng = Random.new(seed)
	local g = Voxel.grid()
	local cells = math.floor(height / 2)
	local ox, oz = 0, 0
	for y = 0, cells - 1 do
		local t = y / cells
		local r = math.max(1, math.floor(4 * (1 - t) + 0.5))
		if y % 4 == 3 then
			ox = math.clamp(ox + rng:NextInteger(-1, 1), -1, 1)
			oz = math.clamp(oz + rng:NextInteger(-1, 1), -1, 1)
		end
		g:box(ox - r, y, oz - r, ox + r - 1, y, oz + r - 1, if t > 0.8 then "snow" elseif y % 5 == 0 then "dark" else "rock")
	end
	vox(g, parent, "Spire", CFrame.new(base), 2, {
		rock = pal(color),
		dark = pal(Voxel.shade(color, 0.2)),
		snow = pal(Color3.fromRGB(238, 244, 255)),
	})
end

-- Voxel ice crystal cluster (fallback when Crystals/CrystalBig are missing).
local function voxelCrystals(parent: Instance, base: Vector3, height: number, tint: Color3, collide: boolean)
	local g = Voxel.grid()
	local h = math.max(3, math.floor(height))
	g:box(0, 0, 0, 1, h - 2, 1, "c")
	g:box(0, h - 1, 0, 0, h - 1, 0, "c")
	g:box(2, 0, 0, 2, math.floor(h * 0.6), 0, "c")
	g:box(-1, 0, 1, -1, math.floor(h * 0.45), 1, "c")
	g:box(1, 0, -1, 1, math.floor(h * 0.35), -1, "c")
	local model = vox(g, parent, "Crystal", CFrame.new(base.X - 0.5, base.Y, base.Z - 0.5), 1, {
		c = pal(tint, NEON, { transparency = 0.15 }),
	}, { collide = collide, shadow = false })
	return model
end

-- Sigma Summit's mountain: rock with snow on the upper slopes, a flat snowy
-- plateau on top and a ring of jagged peaks around it (ground via WorldKit).
local function buildMountain(folder: Folder, zone)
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
			voxelSpire(folder, p, height, Color3.fromRGB(104, 110, 128), i)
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

	-- Invisible wall so nobody tumbles off the peak; a chunky voxel ice
	-- fence (snow-capped posts + glowing rail) marks it.
	local segments = 28
	local segLen = 2 * math.pi * (zone.radius + 1) / segments
	local fencePalette = {
		ice = pal(Color3.fromRGB(170, 225, 255)),
		snow = pal(Color3.fromRGB(240, 246, 255)),
		rail = pal(ice, NEON),
	}
	local fence = Instance.new("Model")
	fence.Name = "IceFence"
	local half = math.floor(segLen / 2 / 0.5 + 0.5)
	for i = 1, segments do
		local angle = i * (360 / segments)
		local p = polar(c, zone.radius + 1, angle, c.Y + 7)
		local cf = CFrame.lookAt(p, Vector3.new(c.X, p.Y, c.Z))
		part({ Name = "EdgeWall", Size = Vector3.new(segLen + 1, 14, 1), CFrame = cf, Transparency = 1, CanTouch = false, CastShadow = false, Parent = folder })
		local g = Voxel.grid()
		g:box(-half - 1, 0, -1, -half, 6, 0, "ice")
		g:box(-half - 2, 7, -2, -half + 1, 7, 1, "snow")
		g:box(-half + 1, 4, -1, half - 2, 4, 0, "rail")
		vox(g, fence, "EdgeRail", cf * CFrame.new(0, -7, 0), 0.5, fencePalette, { into = fence, collide = false, shadow = false })
	end
	fence.Parent = folder

	-- Throne dais facing the arrival point (south): two stepped voxel tiers
	-- with neon rims; top at c.Y + 4.
	local dais = c + Vector3.new(0, 0, -6)
	local dg = Voxel.grid()
	dg:cylinder(0, 0, 0, 0, 16.5, "slate")
	dg:cylinder(0, 0, 1, 1, 16.5, "iceGlow")
	dg:cylinder(0, 0, 2, 2, 15, "slate")
	dg:cylinder(0, 0, 3, 3, 11, "accentGlow")
	dg:cylinder(0, 0, 4, 4, 10, "slate2")
	vox(dg, folder, "Dais", CFrame.new(dais.X - 0.5, c.Y - 1, dais.Z - 0.5), 1, {
		slate = pal(Color3.fromRGB(72, 80, 104)),
		slate2 = pal(Color3.fromRGB(96, 106, 132)),
		iceGlow = pal(ice, NEON),
		accentGlow = pal(zone.accent, NEON),
	})
	-- Props face -Z (VoxelProps convention): look south at the arrival pad.
	local throneCF = CFrame.lookAt(dais + Vector3.new(0, 4, 0), dais + Vector3.new(0, 4, 50))
	local throne = WorldKit.asset("Throne", throneCF, folder, { height = 15, collide = true, shadows = true, name = "SigmaThrone" })
	if not throne then
		local tg = Voxel.grid()
		tg:box(-4, 0, -3, 3, 2, 3, "seat")
		tg:box(-4, 3, 2, 3, 14, 3, "gold")
		tg:box(-5, 0, -3, -5, 5, 3, "gold")
		tg:box(4, 0, -3, 4, 5, 3, "gold")
		for x = -4, 3, 2 do
			tg:set(x, 15, 2, "gold")
		end
		vox(tg, folder, "SigmaThrone", throneCF * CFrame.new(0.5, 0, 0), 1, {
			seat = pal(Color3.fromRGB(120, 40, 160)),
			gold = pal(Color3.fromRGB(255, 215, 94)),
		})
	end
	local crown = decor({
		Name = "Crown",
		Size = Vector3.new(3.4, 3.4, 3.4),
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
			voxelCrystals(folder, p, if big then 14 else 7, tint, big)
		end
	end

	-- Giant jawline busts carved in ice, standing behind the station arc
	-- (stations sit at radius 46, -150..-30 deg) so they frame the back of
	-- the peak without blocking the walk from the throne to any station.
	-- Muted blue-grey tint: near-white glowed under the night bloom.
	local bustTint = Color3.fromRGB(120, 142, 176)
	ModelLoader.placeDecor("mewing", CFrame.lookAt(polar(c, 70, -105, c.Y), Vector3.new(c.X, c.Y, c.Z + 60)), 22, folder, bustTint)
	ModelLoader.placeDecor("mewing", CFrame.lookAt(polar(c, 70, -75, c.Y), Vector3.new(c.X, c.Y, c.Z + 60)), 22, folder, bustTint)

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
		signPost(folder, position - Vector3.new(0, 12, 0), 8, Color3.fromRGB(70, 76, 96))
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
	spa = { board = Color3.fromRGB(255, 246, 250), material = Enum.Material.SmoothPlastic, textColor = Color3.fromRGB(235, 80, 150), stroke = Color3.fromRGB(255, 255, 255), subColor = Color3.fromRGB(120, 90, 110) },
	summit = { board = Color3.fromRGB(30, 34, 48) },
}

function ZoneBuilder.buildZone(world: Instance, zone: ZoneConfig.ZoneDef): Folder
	local folder = Instance.new("Folder")
	folder.Name = "Zone_" .. zone.id

	local floorTop = zone.center.Y + 1
	local c = Vector3.new(zone.center.X, floorTop, zone.center.Z)
	local theme = THEMES[zone.id]
	if not theme then
		-- Themed zones lay their own ground; others get a stepped voxel disc
		-- (2-stud cells) with a neon rim.
		local g = Voxel.grid()
		local r = zone.radius / 2
		g:cylinder(0, 0, 0, 0, r, "floor")
		ring(g, 0, 0, 0, 0, r, r + 1, "rim")
		vox(g, folder, "Floor", CFrame.new(c.X - 1, floorTop - ZONE_FLOOR_THICKNESS, c.Z - 1), 2, {
			floor = pal(zone.floorColor),
			rim = pal(zone.accent, NEON),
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
	signPost(folder, welcome - Vector3.new(0, 12, 0), 8, zone.stone)

	if theme then
		theme(folder, zone)
	end

	folder.Parent = world
	ModelLoader.load(folder)
	return folder
end

return ZoneBuilder
