-- Small builders shared by WorldBuilder / ZoneBuilder: anchored parts,
-- billboards, prompts, signs, floating decorations and Creator Store
-- decor cloned from ServerStorage.WorldAssets (with a fallback when an
-- asset is missing, so the world always builds).

local CollectionService = game:GetService("CollectionService")
local ServerStorage = game:GetService("ServerStorage")

local WorldKit = {}

-- Anchored, smooth part. Any property can be passed; ClassName and Parent
-- are applied specially (Parent last).
function WorldKit.part(props: { [string]: any }): BasePart
	local className = props.ClassName or "Part"
	local p = Instance.new(className)
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	local parent = props.Parent
	for key, value in props do
		if key ~= "ClassName" and key ~= "Parent" then
			(p :: any)[key] = value
		end
	end
	p.Parent = parent
	return p
end

-- Small decorative part: no touch events, no shadow, no collision.
function WorldKit.decor(props: { [string]: any }): BasePart
	if props.CanCollide == nil then
		props.CanCollide = false
	end
	props.CanTouch = false
	props.CastShadow = props.CastShadow or false
	return WorldKit.part(props)
end

-- Horizontal disc (cylinder lying on its side) whose top face is at topY.
function WorldKit.disc(name: string, center: Vector3, radius: number, thickness: number, topY: number, props: { [string]: any }): BasePart
	props.ClassName = "Part"
	props.Shape = Enum.PartType.Cylinder
	props.Name = name
	props.Size = Vector3.new(thickness, radius * 2, radius * 2)
	props.CFrame = CFrame.new(center.X, topY - thickness / 2, center.Z) * CFrame.Angles(0, 0, math.rad(90))
	return WorldKit.part(props)
end

function WorldKit.billboard(adornee: BasePart, size: UDim2, offset: Vector3, maxDistance: number?): BillboardGui
	local gui = Instance.new("BillboardGui")
	gui.Size = size
	gui.StudsOffsetWorldSpace = offset
	gui.AlwaysOnTop = false
	gui.LightInfluence = 0
	gui.MaxDistance = maxDistance or 120
	gui.Adornee = adornee
	gui.Parent = adornee
	return gui
end

function WorldKit.label(parent: Instance, text: string, size: UDim2, position: UDim2, color: Color3, font: Enum.Font?): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = size
	label.Position = position
	label.Text = text
	label.TextScaled = true
	label.Font = font or Enum.Font.FredokaOne
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.2
	label.Parent = parent
	return label
end

function WorldKit.prompt(parent: BasePart, actionText: string, objectText: string, holdSeconds: number?): ProximityPrompt
	local p = Instance.new("ProximityPrompt")
	p.ActionText = actionText
	p.ObjectText = objectText
	p.HoldDuration = holdSeconds or 0
	p.MaxActivationDistance = 12
	p.RequiresLineOfSight = false
	p.Parent = parent
	return p
end

-- Marks a part to bob/spin; the client animates it (client/World/WorldPrompts).
function WorldKit.spin(p: BasePart, speed: number, bob: number)
	p:SetAttribute("Spin", speed)
	p:SetAttribute("Bob", bob)
	CollectionService:AddTag(p, "Floating")
end

function WorldKit.light(parent: BasePart, color: Color3, range: number, brightness: number): PointLight
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = range
	light.Brightness = brightness
	light.Shadows = false
	light.Parent = parent
	return light
end

-- Neon border (four bars) around a `size` rectangle centred on `cframe`.
function WorldKit.frame(parent: Instance, cframe: CFrame, size: Vector2, thickness: number, depth: number, color: Color3)
	local w, h = size.X / 2 + thickness / 2, size.Y / 2 + thickness / 2
	for _, bar in {
		{ Vector3.new(0, h, 0), Vector3.new(size.X + thickness * 2, thickness, depth) },
		{ Vector3.new(0, -h, 0), Vector3.new(size.X + thickness * 2, thickness, depth) },
		{ Vector3.new(w, 0, 0), Vector3.new(thickness, size.Y, depth) },
		{ Vector3.new(-w, 0, 0), Vector3.new(thickness, size.Y, depth) },
	} do
		WorldKit.decor({
			Name = "Glow",
			Size = bar[2],
			CFrame = cframe * CFrame.new(bar[1]),
			Color = color,
			Material = Enum.Material.Neon,
			Parent = parent,
		})
	end
end

export type SignStyle = {
	board: Color3?, -- slab colour (default: near-black)
	material: Enum.Material?,
	textColor: Color3?, -- main text (default: the neon `color`)
	subColor: Color3?,
	stroke: Color3?, -- text outline (default: black)
	font: Enum.Font?,
	frame: boolean?, -- neon border (default true)
	frameColor: Color3?,
}

-- Sign: a slab with a neon border and big text on both faces. The default
-- look is a dark slab with neon text; `style` re-skins it per theme (white
-- plaza boards, graffiti brick, ...). `cframe` is the sign centre; its
-- front (LookVector) faces the reader.
function WorldKit.sign(parent: Instance, text: string, cframe: CFrame, size: Vector2, color: Color3, subtext: string?, style: SignStyle?): BasePart
	local st = style or {}
	local board = WorldKit.part({
		Name = "Sign",
		Size = Vector3.new(size.X, size.Y, 0.8),
		CFrame = cframe,
		Color = st.board or Color3.fromRGB(20, 16, 30),
		Material = st.material or Enum.Material.SmoothPlastic,
		CanTouch = false,
		Parent = parent,
	})
	if st.frame ~= false then
		WorldKit.frame(parent, cframe, size, 0.5, 1, st.frameColor or color)
	end
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local gui = Instance.new("SurfaceGui")
		gui.Face = face
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 24
		gui.LightInfluence = 0
		gui.Brightness = 1.6
		gui.MaxDistance = 220
		gui.Parent = board
		local main = WorldKit.label(
			gui,
			text,
			UDim2.fromScale(0.92, subtext and 0.62 or 0.84),
			UDim2.fromScale(0.04, 0.08),
			st.textColor or color,
			st.font or Enum.Font.FredokaOne
		)
		main.TextStrokeColor3 = st.stroke or Color3.new(0, 0, 0)
		main.TextStrokeTransparency = 0
		if subtext then
			local sub = WorldKit.label(gui, subtext, UDim2.fromScale(0.92, 0.26), UDim2.fromScale(0.04, 0.68), st.subColor or Color3.fromRGB(240, 235, 250))
			sub.TextStrokeColor3 = st.stroke or Color3.new(0, 0, 0)
			sub.TextStrokeTransparency = 0
		end
	end
	return board
end

-- Creator Store decor ----------------------------------------------------------

local assetsFolder: Instance? = ServerStorage:FindFirstChild("WorldAssets")

export type DecorOptions = {
	height: number?, -- uniform scale to this height (studs)
	scale: number?, -- or a plain scale factor
	collide: boolean?, -- default false (pure decor)
	tint: Color3?, -- recolour every part (non-tree props)
	canopy: Color3?, -- recolour only leaves/canopy (trees)
	shadows: boolean?, -- CastShadow on (default: only if taller than 14 studs)
	name: string?,
}

-- Clones ServerStorage.WorldAssets[assetName] (pivot = bottom centre),
-- scales it and places its pivot at `cframe`. Returns nil when the asset
-- isn't in the place (caller decides on a fallback).
function WorldKit.asset(assetName: string, cframe: CFrame, parent: Instance, options: DecorOptions?): Model?
	local opts = options or {}
	local source = assetsFolder and assetsFolder:FindFirstChild(assetName)
	if not source or not source:IsA("Model") then
		return nil
	end
	local model = source:Clone()
	model.Name = opts.name or assetName
	for _, d in model:GetDescendants() do
		if d:IsA("LuaSourceContainer") then
			d:Destroy() -- WorldAssets are scrubbed, but never run foreign code
		end
	end
	local extents = model:GetExtentsSize()
	local factor = opts.scale or 1
	if opts.height then
		factor = opts.height / math.max(extents.Y, 0.01)
	end
	if math.abs(factor - 1) > 1e-3 then
		model:ScaleTo(model:GetScale() * factor)
	end
	local height = extents.Y * factor
	local shadows = if opts.shadows ~= nil then opts.shadows else height > 14
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanTouch = d:IsA("Seat") -- a Seat needs Touched to sit
			d.CanCollide = (opts.collide == true) or d:IsA("Seat")
			d.CastShadow = shadows
			local leafy = d.Material == Enum.Material.LeafyGrass
				or d.Name:lower():find("canopy") ~= nil
				or d.Name:lower():find("lea") ~= nil
			if opts.tint and not d:IsA("Seat") then
				d.Color = opts.tint
			elseif opts.canopy and leafy then
				d.Color = opts.canopy
			end
			if (opts.tint or (opts.canopy and leafy)) then
				local appearance = d:FindFirstChildOfClass("SurfaceAppearance")
				if appearance then
					pcall(function()
						(appearance :: any).Color = opts.tint or opts.canopy
					end)
				end
			end
		end
	end
	model:PivotTo(cframe)
	model.Parent = parent
	return model
end

-- Trees: trunk collides, canopy doesn't.
function WorldKit.tree(assetName: string, position: Vector3, parent: Instance, height: number, canopy: Color3?, yaw: number?): Model?
	local model = WorldKit.asset(assetName, CFrame.new(position) * CFrame.Angles(0, math.rad(yaw or 0), 0), parent, {
		height = height,
		canopy = canopy,
		shadows = true,
	})
	if model then
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") and d.Name:lower():find("trunk") then
				d.CanCollide = true
			end
		end
	end
	return model
end

-- Terrain ------------------------------------------------------------------------
-- All ground is Terrain generated at server start (Terrain isn't in git).
-- WorldBuilder wipes it first (WorldKit.resetTerrain) so a rebuild or a
-- place saved with built terrain never stacks.

local Terrain = workspace.Terrain
local M = Enum.Material

-- Terrain material colours are global per material, so each material has
-- one job: Pavement = plaza cream, Salt = spa pink stone, Asphalt = gym
-- street, Snow/Glacier = the summit, and so on.
local MATERIAL_COLORS = {
	[M.Grass] = Color3.fromRGB(104, 178, 76),
	[M.LeafyGrass] = Color3.fromRGB(78, 150, 66),
	[M.Pavement] = Color3.fromRGB(236, 228, 214),
	[M.Cobblestone] = Color3.fromRGB(206, 196, 182),
	[M.Limestone] = Color3.fromRGB(246, 240, 228),
	[M.Salt] = Color3.fromRGB(255, 226, 236),
	[M.Sandstone] = Color3.fromRGB(226, 196, 170),
	[M.Asphalt] = Color3.fromRGB(84, 82, 88),
	[M.Concrete] = Color3.fromRGB(160, 154, 148),
	[M.Rock] = Color3.fromRGB(112, 116, 132),
	[M.Slate] = Color3.fromRGB(92, 96, 112),
	[M.Basalt] = Color3.fromRGB(58, 60, 72),
	[M.Snow] = Color3.fromRGB(238, 244, 255),
	[M.Glacier] = Color3.fromRGB(150, 205, 245),
	[M.Ice] = Color3.fromRGB(185, 225, 250),
	[M.Ground] = Color3.fromRGB(118, 88, 62),
	[M.Mud] = Color3.fromRGB(96, 72, 54),
	[M.Sand] = Color3.fromRGB(232, 212, 172),
}

function WorldKit.resetTerrain()
	Terrain:Clear()
	for material, color in MATERIAL_COLORS do
		pcall(function()
			Terrain:SetMaterialColor(material, color)
		end)
	end
	Terrain.WaterColor = Color3.fromRGB(40, 175, 205)
	Terrain.WaterTransparency = 0.3
	Terrain.WaterReflectance = 0.5
	Terrain.WaterWaveSize = 0.08
	Terrain.WaterWaveSpeed = 8

	local clouds = Terrain:FindFirstChildOfClass("Clouds") or Instance.new("Clouds")
	clouds.Cover = 0.55
	clouds.Density = 0.6
	clouds.Color = Color3.fromRGB(255, 255, 255)
	clouds.Parent = Terrain
end

-- Terrain voxels are 4 studs; a fill whose top lands mid-voxel only sets
-- that voxel's occupancy, and it keeps the old material if it already had
-- some (so grass, with its grass blades, would survive under a paved top).
-- Every surface fill therefore first empties the voxel layer its top falls
-- in (within the same footprint), then fills.
local VOXEL = 4
local function topLayer(top: number): (number, number)
	local low = math.floor(top / VOXEL) * VOXEL
	return low, low + VOXEL
end

-- Box of terrain from y = bottom to y = top (centre x/z, size x/z, yaw).
function WorldKit.slab(material: Enum.Material, center: Vector3, sizeX: number, sizeZ: number, bottom: number, top: number, yaw: number?)
	local rotation = CFrame.Angles(0, math.rad(yaw or 0), 0)
	if material ~= Enum.Material.Air then
		local low, high = topLayer(top)
		Terrain:FillBlock(CFrame.new(center.X, (low + high) / 2, center.Z) * rotation, Vector3.new(sizeX, high - low, sizeZ), Enum.Material.Air)
	end
	local height = top - bottom
	Terrain:FillBlock(CFrame.new(center.X, bottom + height / 2, center.Z) * rotation, Vector3.new(sizeX, height, sizeZ), material)
end

-- Sets the voxel layer [low, low + 4) inside a circle to `material` at
-- `fraction` occupancy (Air when the fraction is tiny). FillCylinder rounds
-- partial voxels by their centre, which turns a 0.85-stud-high paving top
-- into nothing or a 4-stud bump, so the top layer is written by hand.
local function writeDiscLayer(material: Enum.Material, center: Vector3, radius: number, low: number, fraction: number)
	local region = Region3.new(
		Vector3.new(center.X - radius - VOXEL, low, center.Z - radius - VOXEL),
		Vector3.new(center.X + radius + VOXEL, low + VOXEL, center.Z + radius + VOXEL)
	):ExpandToGrid(VOXEL)
	local materials, occupancies = Terrain:ReadVoxels(region, VOXEL)
	local size = materials.Size
	local corner = region.CFrame.Position - region.Size / 2
	local solid = fraction >= 0.1 and material ~= Enum.Material.Air
	for x = 1, size.X do
		local cx = corner.X + (x - 0.5) * VOXEL
		for z = 1, size.Z do
			local cz = corner.Z + (z - 0.5) * VOXEL
			if (cx - center.X) ^ 2 + (cz - center.Z) ^ 2 <= radius * radius then
				for y = 1, size.Y do
					materials[x][y][z] = if solid then material else Enum.Material.Air
					occupancies[x][y][z] = if solid then fraction else 0
				end
			end
		end
	end
	Terrain:WriteVoxels(region, VOXEL, materials, occupancies)
end

-- Upright terrain cylinder from y = bottom to y = top.
function WorldKit.column(material: Enum.Material, center: Vector3, radius: number, bottom: number, top: number)
	if material == Enum.Material.Air then
		local height = top - bottom
		Terrain:FillCylinder(CFrame.new(center.X, bottom + height / 2, center.Z), height, radius, material)
		return
	end
	local low = math.floor(top / VOXEL) * VOXEL
	if low > bottom then
		Terrain:FillCylinder(CFrame.new(center.X, (bottom + low) / 2, center.Z), low - bottom, radius, material)
	end
	writeDiscLayer(material, center, radius, low, (top - math.max(low, bottom)) / VOXEL)
end

function WorldKit.ball(material: Enum.Material, center: Vector3, radius: number)
	Terrain:FillBall(center, radius, material)
end

-- Straight terrain path between two points on the ground (top at `top`).
function WorldKit.path(material: Enum.Material, from: Vector3, to: Vector3, width: number, top: number, depth: number?)
	local flat = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	local mid = (from + to) / 2
	local d = depth or 8
	local low, high = topLayer(top)
	Terrain:FillBlock(
		CFrame.lookAt(Vector3.new(mid.X, (low + high) / 2, mid.Z), Vector3.new(mid.X, (low + high) / 2, mid.Z) + flat),
		Vector3.new(width, high - low, flat.Magnitude),
		Enum.Material.Air
	)
	Terrain:FillBlock(
		CFrame.lookAt(Vector3.new(mid.X, top - d / 2, mid.Z), Vector3.new(mid.X, top - d / 2, mid.Z) + flat),
		Vector3.new(width, d, flat.Magnitude),
		material
	)
end

-- Small props ------------------------------------------------------------------------

-- Park bench (seat + back + two legs), front facing cframe.LookVector.
function WorldKit.bench(parent: Instance, cframe: CFrame, wood: Color3?, metal: Color3?)
	local model = Instance.new("Model")
	model.Name = "Bench"
	local w = wood or Color3.fromRGB(170, 112, 70)
	local m = metal or Color3.fromRGB(245, 242, 236)
	WorldKit.part({ Name = "Seat", Size = Vector3.new(7, 0.5, 2.2), CFrame = cframe * CFrame.new(0, 1.8, 0), Color = w, Material = Enum.Material.WoodPlanks, CastShadow = false, Parent = model })
	WorldKit.decor({ Name = "Back", Size = Vector3.new(7, 1.6, 0.4), CFrame = cframe * CFrame.new(0, 3, 1) * CFrame.Angles(math.rad(-12), 0, 0), Color = w, Material = Enum.Material.WoodPlanks, Parent = model })
	for _, side in { -1, 1 } do
		WorldKit.decor({ Name = "Leg", Size = Vector3.new(0.5, 1.6, 2.2), CFrame = cframe * CFrame.new(side * 3, 0.8, 0), Color = m, Material = Enum.Material.Metal, Parent = model })
	end
	model.Parent = parent
	return model
end

-- A strand of bulbs sagging between two points (a Beam for the wire).
function WorldKit.stringLights(parent: Instance, a: Vector3, b: Vector3, sag: number, count: number, colors: { Color3 })
	local model = Instance.new("Model")
	model.Name = "StringLights"
	local function bulbAt(t: number): Vector3
		return a:Lerp(b, t) - Vector3.new(0, sag * 4 * t * (1 - t), 0)
	end
	for i = 1, count do
		local t = i / (count + 1)
		WorldKit.decor({
			Name = "Bulb",
			ClassName = "Part",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(0.8, 0.8, 0.8),
			CFrame = CFrame.new(bulbAt(t)),
			Color = colors[(i - 1) % #colors + 1],
			Material = Enum.Material.Neon,
			CanQuery = false,
			Parent = model,
		})
	end
	-- Wire: a thin beam between two invisible anchors, curved to the sag.
	local anchor = WorldKit.decor({ Name = "WireAnchor", Size = Vector3.new(0.2, 0.2, 0.2), CFrame = CFrame.new(a), Transparency = 1, CanQuery = false, Parent = model })
	local a0 = Instance.new("Attachment")
	a0.Parent = anchor
	local a1 = Instance.new("Attachment")
	a1.Parent = anchor
	local beam = Instance.new("Beam")
	beam.Attachment0, beam.Attachment1 = a0, a1
	beam.Width0, beam.Width1 = 0.12, 0.12
	beam.Color = ColorSequence.new(Color3.fromRGB(60, 56, 64))
	beam.Transparency = NumberSequence.new(0)
	beam.LightInfluence = 1
	beam.Segments = 12
	beam.FaceCamera = true
	-- Bezier controls sit at a0 + X0 * CurveSize0 and a1 - X1 * CurveSize1:
	-- point X0 down and X1 up so both controls drop and the wire droops
	-- by `sag` in the middle (0.75 * control offset for a cubic).
	a0.WorldCFrame = CFrame.fromMatrix(a, Vector3.new(0, -1, 0), Vector3.xAxis)
	a1.WorldCFrame = CFrame.fromMatrix(b, Vector3.yAxis, Vector3.xAxis)
	beam.CurveSize0 = sag / 0.75
	beam.CurveSize1 = sag / 0.75
	beam.Parent = anchor
	model.Parent = parent
	return model
end

-- Particle emitter with sane defaults (sparkle texture, glowing).
function WorldKit.emitter(parent: Instance, props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.LightEmission = 1
	for key, value in props do
		(e :: any)[key] = value
	end
	e.Parent = parent
	return e
end

-- Rising steam (vents, onsen pools). `parent` is a part the steam rises from.
function WorldKit.steam(parent: BasePart, rate: number?, color: Color3?)
	return WorldKit.emitter(parent, {
		Name = "Steam",
		Texture = "rbxasset://textures/particles/smoke_main.dds",
		Color = ColorSequence.new(color or Color3.fromRGB(255, 255, 255)),
		LightEmission = 0.2,
		LightInfluence = 0.6,
		Rate = rate or 6,
		Lifetime = NumberRange.new(2.5, 4),
		Speed = NumberRange.new(2, 4),
		SpreadAngle = Vector2.new(12, 12),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-20, 20),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2), NumberSequenceKeypoint.new(1, 7) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(0.3, 0.75), NumberSequenceKeypoint.new(1, 1) }),
		EmissionDirection = Enum.NormalId.Top,
	})
end

return WorldKit
