-- Builds the zone content for WorldBuilder:
--   * ZoneBuilder.stations  the five grind stations (hub or zone copies)
--   * ZoneBuilder.gate      a hub gate to a locked/unlocked zone
--   * ZoneBuilder.pad       a teleport pad (ProximityPrompt TeleportZone)
--   * ZoneBuilder.buildZone a whole themed zone (floor, stations, decor,
--                           "Back to Plaza" pad, welcome sign)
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
	local count = #ZoneBuilder.TASK_ORDER
	local floorY = center.Y
	for index, taskId in ZoneBuilder.TASK_ORDER do
		local def = TaskConfig[taskId]
		local color = ZoneBuilder.STATION_COLORS[taskId]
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
			Color = Color3.fromRGB(36, 28, 50),
			Material = Enum.Material.SmoothPlastic,
			Parent = model,
		})
		part({
			Name = "Glow",
			ClassName = "Part",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(1.3, 17, 17),
			CFrame = CFrame.new(position + Vector3.new(0, 0.6, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color = if zone.id == ZoneConfig.HUB then color else zone.accent,
			Material = Enum.Material.Neon,
			CastShadow = false,
			Parent = model,
		})
		local pedestal = part({
			Name = "Pedestal",
			Size = Vector3.new(5, 4, 5),
			CFrame = facing.Rotation + position + Vector3.new(0, 3.4, 0),
			Color = Color3.fromRGB(52, 42, 72),
			Material = Enum.Material.Marble,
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
function ZoneBuilder.pad(parent: Instance, name: string, position: Vector3, target: ZoneConfig.ZoneDef, color: Color3, title: string, subtitle: string)
	local model = Instance.new("Model")
	model.Name = name
	disc("Base", position, 5.5, 1, position.Y + 0.6, {
		Color = Color3.fromRGB(30, 24, 42),
		Material = Enum.Material.SmoothPlastic,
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
	local stone = Color3.fromRGB(34, 28, 46)

	part({
		Name = "Platform",
		Size = Vector3.new(30, 1, 14),
		CFrame = cframe * CFrame.new(0, -0.5, 1),
		Color = Color3.fromRGB(40, 32, 56),
		Material = Enum.Material.Marble,
		Parent = model,
	})
	for _, side in { -1, 1 } do
		part({
			Name = "Pillar",
			Size = Vector3.new(4, 28, 4),
			CFrame = cframe * CFrame.new(side * 11, 14, 0),
			Color = stone,
			Material = Enum.Material.Slate,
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
		Material = Enum.Material.Slate,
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

local function buildGym(folder: Folder, zone)
	local c = zone.center + Vector3.new(0, 1, 0) -- floor top
	proteinShaker(folder, c, zone)

	-- Neon floor stripes.
	for _, rot in { 0, 90 } do
		decor({
			Name = "FloorStripe",
			Size = Vector3.new(200, 0.2, 2),
			CFrame = CFrame.new(c + Vector3.new(0, 0.05, 0)) * CFrame.Angles(0, math.rad(rot + 45), 0),
			Color = zone.accent,
			Material = Enum.Material.Neon,
			Parent = folder,
		})
	end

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

	for i = 1, 8 do
		local angle = i * 45 + 22.5
		local position = polar(c, 98, angle, c.Y)
		local lamp = WorldKit.asset("StreetLamp", CFrame.lookAt(position, Vector3.new(c.X, c.Y, c.Z)), folder, { height = 24, collide = true })
		if not lamp then
			local pole = part({ Name = "LampPole", Size = Vector3.new(1.2, 22, 1.2), CFrame = CFrame.new(position + Vector3.new(0, 11, 0)), Color = Color3.fromRGB(40, 40, 50), Parent = folder })
			local bulb = decor({ Name = "LampBulb", Size = Vector3.new(3, 1.5, 3), CFrame = CFrame.new(position + Vector3.new(0, 22.5, 0)), Color = zone.accent, Material = Enum.Material.Neon, Parent = folder })
			WorldKit.light(bulb, zone.accent, 30, 2)
			pole.CastShadow = true
		end
	end

	local signs = {
		{ "NO PAIN NO MOG", "certified gym district rule #1", -90, 92 },
		{ "LEG DAY?", "never heard of her", 200, 90 },
		{ "NATTY OR NOT? 🤔", "don't answer that", -20, 90 },
	}
	for i, s in signs do
		local position = polar(c, s[4], s[3], c.Y + 13)
		local color = if i % 2 == 0 then zone.accent2 else zone.accent
		WorldKit.sign(folder, s[1], CFrame.lookAt(position, Vector3.new(c.X, position.Y, c.Z)), Vector2.new(26, 9), color, s[2])
		part({ Name = "SignPost", Size = Vector3.new(1.5, 9, 1.5), CFrame = CFrame.new(position - Vector3.new(0, 8.5, 0)), Color = Color3.fromRGB(40, 40, 48), Material = Enum.Material.Metal, Parent = folder })
	end

	ambience(folder, c + Vector3.new(0, 14, 0), Vector3.new(180, 24, 180), ColorSequence.new(zone.accent, zone.accent2), 40)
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

local function buildSpa(folder: Folder, zone)
	local c = zone.center + Vector3.new(0, 1, 0)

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

	-- Hot tub.
	local tub = c + Vector3.new(-52, 0, 26)
	disc("TubRim", tub, 11, 3, c.Y + 3, { Color = Color3.fromRGB(255, 255, 255), Material = Enum.Material.Marble, Parent = folder })
	local water = disc("TubWater", tub, 9.6, 0.4, c.Y + 3.15, { Color = Color3.fromRGB(120, 230, 255), Material = Enum.Material.Neon, Transparency = 0.25, CanCollide = false, Parent = folder })
	emitter(water, {
		Color = ColorSequence.new(Color3.fromRGB(255, 255, 255)),
		Rate = 18,
		Lifetime = NumberRange.new(1, 2),
		Speed = NumberRange.new(1, 2),
		EmissionDirection = Enum.NormalId.Right, -- cylinder's X axis points up
		Size = NumberSequence.new(0.5, 0.1),
		Transparency = NumberSequence.new(0.3, 1),
	})
	local tubSign = billboard(water, UDim2.fromScale(16, 3), Vector3.new(0, 7, 0), 120)
	label(tubSign, "🛁 JACUZZI OF JAWLINES", UDim2.fromScale(1, 1), UDim2.new(), zone.accent2)

	-- Fountain (Creator Store) or a marble fallback.
	local fountainPos = c + Vector3.new(52, 0, 26)
	if not WorldKit.asset("Fountain", CFrame.new(fountainPos), folder, { height = 16, collide = true, shadows = true }) then
		disc("FountainBowl", fountainPos, 9, 3, c.Y + 3, { Color = Color3.fromRGB(255, 255, 255), Material = Enum.Material.Marble, Parent = folder })
	end

	for i = 1, 8 do
		local angle = i * 45 - 22.5
		if angle > 60 and angle < 120 then
			continue -- keep the arrival path clear
		end
		WorldKit.tree("Sakura", polar(c, 94, angle, c.Y), folder, 34, nil, i * 40)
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
		disc("Cucumber", p, 3, 0.5, c.Y + 0.3, { Color = Color3.fromRGB(110, 190, 90), Material = Enum.Material.SmoothPlastic, Parent = folder })
		disc("CucumberCore", p, 2.4, 0.55, c.Y + 0.33, { Color = Color3.fromRGB(210, 240, 170), Material = Enum.Material.SmoothPlastic, CanCollide = false, Parent = folder })
	end

	local bubbleColors = { zone.accent, zone.accent2, Color3.fromRGB(255, 255, 255) }
	local rng = Random.new(42)
	for i = 1, 12 do
		local p = polar(c, rng:NextNumber(20, 90), rng:NextNumber(0, 360), c.Y + rng:NextNumber(10, 30))
		bubble(folder, p, rng:NextNumber(2.5, 6), bubbleColors[i % #bubbleColors + 1])
	end

	local signs = {
		{ "GLOW UP OR GIVE UP", "spa rule #1", -90, 92 },
		{ "SKIN SO CLEAR", "it has wifi", 200, 90 },
		{ "CUCUMBERS", "limit 2 per eye", -20, 90 },
	}
	for i, s in signs do
		local position = polar(c, s[4], s[3], c.Y + 13)
		WorldKit.sign(folder, s[1], CFrame.lookAt(position, Vector3.new(c.X, position.Y, c.Z)), Vector2.new(24, 8), if i % 2 == 0 then zone.accent2 else zone.accent, s[2])
		part({ Name = "SignPost", Size = Vector3.new(1.5, 9, 1.5), CFrame = CFrame.new(position - Vector3.new(0, 8.5, 0)), Color = Color3.fromRGB(255, 255, 255), Material = Enum.Material.Marble, Parent = folder })
	end

	ModelLoader.placeDecor("mewing", CFrame.lookAt(polar(c, 64, 135, c.Y), Vector3.new(c.X, c.Y, c.Z)), 18, folder)
	ModelLoader.placeDecor("skincare", CFrame.lookAt(polar(c, 64, 45, c.Y), Vector3.new(c.X, c.Y, c.Z)), 16, folder)

	ambience(folder, c + Vector3.new(0, 12, 0), Vector3.new(180, 20, 180), ColorSequence.new(zone.accent, zone.accent2), 35, {
		Speed = NumberRange.new(1, 3),
		Acceleration = Vector3.new(0, 1.5, 0),
	})
end

local function buildMountain(folder: Folder, zone)
	local top = zone.center.Y -- plateau floor sits on top of this
	local base = Vector3.new(zone.center.X, 0, zone.center.Z)
	local rock = Color3.fromRGB(46, 40, 58)
	local tiers = { { 175, 0, 32 }, { 145, 32, 62 }, { 118, 62, top } }
	for i, tier in tiers do
		local radius, bottom, ceiling = tier[1], tier[2], tier[3]
		local height = ceiling - bottom
		part({
			Name = "MountainTier",
			ClassName = "Part",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(height, radius * 2, radius * 2),
			CFrame = CFrame.new(base + Vector3.new(0, bottom + height / 2, 0)) * CFrame.Angles(0, math.rad(i * 17), math.rad(90)),
			Color = rock,
			Material = Enum.Material.Rock,
			Parent = folder,
		})
	end
	-- Craggy boulders around the slopes.
	local rng = Random.new(7)
	for i = 1, 14 do
		local angle = i * (360 / 14) + rng:NextNumber(-8, 8)
		local radius = rng:NextNumber(128, 168)
		local size = Vector3.new(rng:NextNumber(30, 55), rng:NextNumber(40, 80), rng:NextNumber(30, 55))
		local p = polar(base, radius, angle, size.Y * 0.3)
		part({
			Name = "Crag",
			Size = size,
			CFrame = CFrame.new(p) * CFrame.Angles(math.rad(rng:NextNumber(-20, 20)), math.rad(rng:NextNumber(0, 360)), math.rad(rng:NextNumber(-20, 20))),
			Color = Color3.fromRGB(38, 33, 50),
			Material = Enum.Material.Slate,
			CanTouch = false,
			Parent = folder,
		})
	end
	-- Jagged spires poking above the plateau edge.
	for i = 1, 10 do
		local angle = i * 36 + 18
		if angle > 60 and angle < 120 then
			continue
		end
		local p = polar(base, 112, angle, top - 12)
		local height = 40 + (i % 3) * 18
		if not WorldKit.asset("RockSpire", CFrame.new(p) * CFrame.Angles(0, math.rad(i * 50), 0), folder, { height = height, collide = true, tint = Color3.fromRGB(52, 44, 66), shadows = true }) then
			part({ Name = "Spire", Size = Vector3.new(12, height, 12), CFrame = CFrame.new(p + Vector3.new(0, height / 2, 0)) * CFrame.Angles(0, math.rad(i * 50), math.rad(4)), Color = rock, Material = Enum.Material.Rock, Parent = folder })
		end
	end
end

local function buildSummit(folder: Folder, zone)
	buildMountain(folder, zone)
	local c = zone.center + Vector3.new(0, 1, 0)

	-- Invisible wall so nobody tumbles off the peak.
	local segments = 28
	for i = 1, segments do
		local angle = i * (360 / segments)
		local p = polar(c, zone.radius + 1, angle, c.Y + 7)
		local cf = CFrame.lookAt(p, Vector3.new(c.X, p.Y, c.Z))
		part({ Name = "EdgeWall", Size = Vector3.new(2 * math.pi * (zone.radius + 1) / segments + 1, 14, 1), CFrame = cf, Transparency = 1, CanTouch = false, CastShadow = false, Parent = folder })
		decor({ Name = "EdgeRail", Size = Vector3.new(2 * math.pi * (zone.radius + 1) / segments + 0.4, 0.6, 0.6), CFrame = cf * CFrame.new(0, -4.5, 0), Color = zone.accent, Material = Enum.Material.Neon, Parent = folder })
	end

	-- Throne dais facing the arrival point (south).
	local dais = c + Vector3.new(0, 0, -6)
	disc("Dais1", dais, 15, 2, c.Y + 2, { Color = Color3.fromRGB(28, 22, 38), Material = Enum.Material.Basalt, Parent = folder })
	disc("Dais1Glow", dais, 15.6, 1.4, c.Y + 1.6, { Color = zone.accent, Material = Enum.Material.Neon, Parent = folder })
	disc("Dais2", dais, 10, 2, c.Y + 4, { Color = Color3.fromRGB(36, 28, 50), Material = Enum.Material.Basalt, Parent = folder })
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
	WorldKit.light(crown, zone.accent, 40, 3)
	emitter(crown, {
		Color = ColorSequence.new(zone.accent2, zone.accent),
		Rate = 20,
		Lifetime = NumberRange.new(1, 2),
		Speed = NumberRange.new(2, 5),
		SpreadAngle = Vector2.new(180, 180),
		Size = NumberSequence.new(0.8, 0),
	})
	local throneGui = billboard(crown, UDim2.fromScale(28, 7), Vector3.new(0, 5, 0), 260)
	label(throneGui, "👑 THE SIGMA THRONE", UDim2.fromScale(1, 0.6), UDim2.new(), zone.accent2)
	label(throneGui, "sit only if you are HIM", UDim2.fromScale(1, 0.4), UDim2.fromScale(0, 0.6), Color3.fromRGB(235, 225, 255))

	-- Crystals.
	for i, angle in { -170, -120, -60, -10, 20, 160, 140, 40 } do
		local p = polar(c, if i % 2 == 0 then 80 else 72, angle, c.Y)
		local big = i % 2 == 1
		local placed = WorldKit.asset(if big then "CrystalBig" else "Crystals", CFrame.new(p) * CFrame.Angles(0, math.rad(i * 37), 0), folder, {
			height = if big then 14 else 7,
			tint = if i % 3 == 0 then zone.accent2 else zone.accent,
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
			decor({ Name = "Crystal", Size = Vector3.new(4, 12, 4), CFrame = CFrame.new(p + Vector3.new(0, 5, 0)) * CFrame.Angles(math.rad(15), math.rad(i * 37), math.rad(10)), Color = zone.accent, Material = Enum.Material.Neon, Parent = folder })
		end
	end

	-- Giant jawline busts flanking the throne (ForgeGUI mewing prop).
	ModelLoader.placeDecor("mewing", CFrame.lookAt(polar(c, 30, -60, c.Y), Vector3.new(c.X, c.Y, c.Z + 60)), 22, folder)
	ModelLoader.placeDecor("mewing", CFrame.lookAt(polar(c, 30, -120, c.Y), Vector3.new(c.X, c.Y, c.Z + 60)), 22, folder)

	local signs = {
		{ "THE GRINDSET NEVER SLEEPS", "and neither do you", 200, 90 },
		{ "ALTITUDE: TOO HIGH FOR MIDS", "🗿", -20, 90 },
	}
	for i, s in signs do
		local position = polar(c, s[4], s[3], c.Y + 12)
		WorldKit.sign(folder, s[1], CFrame.lookAt(position, Vector3.new(c.X, position.Y, c.Z)), Vector2.new(26, 8), if i % 2 == 0 then zone.accent2 else zone.accent, s[2])
		part({ Name = "SignPost", Size = Vector3.new(1.5, 8, 1.5), CFrame = CFrame.new(position - Vector3.new(0, 8, 0)), Color = Color3.fromRGB(30, 26, 40), Material = Enum.Material.Basalt, Parent = folder })
	end

	ambience(folder, c + Vector3.new(0, 16, 0), Vector3.new(200, 30, 200), ColorSequence.new(zone.accent, Color3.fromRGB(255, 255, 255)), 50)
end

local THEMES = {
	gym = buildGym,
	spa = buildSpa,
	summit = buildSummit,
}

-- Whole zone ----------------------------------------------------------------------

function ZoneBuilder.buildZone(world: Instance, zone: ZoneConfig.ZoneDef): Folder
	local folder = Instance.new("Folder")
	folder.Name = "Zone_" .. zone.id

	local floorTop = zone.center.Y + 1
	local c = Vector3.new(zone.center.X, floorTop, zone.center.Z)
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
	disc("Centre", c, 24, 0.3, floorTop + 0.1, {
		Color = zone.accent2,
		Material = Enum.Material.Neon,
		Transparency = 0.6,
		CastShadow = false,
		CanCollide = false,
		Parent = folder,
	})

	ZoneBuilder.stations(folder, zone, c)

	-- Arrival + way back.
	local arrival = c + Vector3.new(0, 3, 64)
	ZoneService.registerArrival(zone.id, CFrame.lookAt(arrival, Vector3.new(c.X, arrival.Y, c.Z)))
	local hub = ZoneConfig.get(ZoneConfig.HUB) :: ZoneConfig.ZoneDef
	ZoneBuilder.pad(folder, "BackPad", c + Vector3.new(0, 0, 86), hub, hub.accent, "BACK TO PLAZA", "✨ Looksmax Plaza")

	local welcome = c + Vector3.new(-38, 12, 42)
	WorldKit.sign(
		folder,
		("%s %s"):format(zone.icon, string.upper(zone.name)),
		CFrame.lookAt(welcome, welcome + Vector3.new(0.45, 0, 1)),
		Vector2.new(24, 8),
		zone.accent,
		("%s · stations pay x%s"):format(zone.tagline, tostring(zone.zoneMultiplier))
	)
	part({ Name = "SignPost", Size = Vector3.new(1.5, 8, 1.5), CFrame = CFrame.new(welcome - Vector3.new(0, 8, 0)), Color = Color3.fromRGB(40, 40, 50), Parent = folder })

	local theme = THEMES[zone.id]
	if theme then
		theme(folder, zone)
	end

	folder.Parent = world
	ModelLoader.load(folder)
	return folder
end

return ZoneBuilder
