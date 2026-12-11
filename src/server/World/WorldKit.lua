-- Small builders shared by WorldBuilder / ZoneBuilder: anchored parts,
-- billboards, prompts, signs, voxel discs, the voxel ground (the old
-- Terrain helpers, now blocky parts) and decor props: VoxelProps first,
-- then Creator Store decor cloned from ServerStorage.WorldAssets (with a
-- fallback when both are missing, so the world always builds).

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Voxel = require(ReplicatedStorage.Shared.Voxel)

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

-- Tags whose parts client code looks up; their models stream as one piece.
local STREAM_WHOLE_TAGS = { "ZoneBarrier", "WorldLeaderboard" }

local function hasInteraction(p: Instance): boolean
	return p:FindFirstChildWhichIsA("ProximityPrompt", true) ~= nil
		or p:FindFirstChildWhichIsA("ClickDetector", true) ~= nil
		or p:FindFirstChildWhichIsA("DragDetector", true) ~= nil
		or p:FindFirstChildWhichIsA("GuiBase", true) ~= nil
end

local function wantsAtomic(model: Model): boolean
	if model:FindFirstChildWhichIsA("ProximityPrompt", true) then
		return true
	end
	for _, tag in STREAM_WHOLE_TAGS do
		for _, d in model:GetDescendants() do
			if CollectionService:HasTag(d, tag) then
				return true
			end
		end
	end
	return false
end

-- Perf pass over a finished build (looks and gameplay unchanged):
--   * anchored parts get CanTouch = false (nothing in the game listens to
--     Touched on world parts; Seats / SpawnLocations keep it)
--   * non-collidable visible decor gets CanQuery = false, so raycasts and
--     spatial queries skip leaves/glows/trims. Parts holding a prompt,
--     detector or GUI, and tagged parts (Floating, ...), keep CanQuery.
--     (Prompts here all have RequiresLineOfSight = false; ZoneService
--     detects zones by position, not by queries.)
--   * interactive models (stations, pads, gates, boards) directly under
--     `root` or one folder below stream Atomic: a prompt never arrives
--     without the rest of its station.
-- Returns (parts changed, models made Atomic).
function WorldKit.tidy(root: Instance): (number, number)
	local changed = 0
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") then
			local touched = false
			if d.CanTouch and d.Anchored and not d:IsA("Seat") and not d:IsA("VehicleSeat") and not d:IsA("SpawnLocation") then
				d.CanTouch = false
				touched = true
			end
			if
				d.CanQuery
				and not d.CanCollide
				and not d:IsA("Seat")
				and #CollectionService:GetTags(d) == 0
				and not hasInteraction(d)
			then
				d.CanQuery = false
				touched = true
			end
			if touched then
				changed += 1
			end
		end
	end
	local atomic = 0
	local function visit(container: Instance)
		for _, child in container:GetChildren() do
			if child:IsA("Model") then
				if child.ModelStreamingMode == Enum.ModelStreamingMode.Default and wantsAtomic(child) then
					child.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
					atomic += 1
				end
			elseif child:IsA("Folder") and container == root then
				visit(child)
			end
		end
	end
	visit(root)
	return changed, atomic
end

-- Cell size for a stepped voxel circle of this radius.
local function discUnit(radius: number): number
	if radius <= 3 then
		return 0.5
	elseif radius <= 12 then
		return 1
	elseif radius <= 30 then
		return 2
	end
	return 4
end

-- Greedy rectangles covering a voxel circle: { {x0, z0, x1, z1} } in
-- studs relative to the centre, largest first.
function WorldKit.circleRects(radius: number, unit: number?): { { number } }
	local u = unit or discUnit(radius)
	local n = math.ceil(radius / u)
	local r2 = radius * radius
	local filled: { [number]: boolean } = {}
	local function k(i: number, j: number): number
		return (i + 1024) * 4096 + (j + 1024)
	end
	for i = -n, n - 1 do
		for j = -n, n - 1 do
			local x, z = (i + 0.5) * u, (j + 0.5) * u
			if x * x + z * z <= r2 then
				filled[k(i, j)] = true
			end
		end
	end
	if next(filled) == nil then
		filled[k(-1, -1)], filled[k(-1, 0)], filled[k(0, -1)], filled[k(0, 0)] = true, true, true, true
	end
	local rects = {}
	for i = -n, n - 1 do
		for j = -n, n - 1 do
			if filled[k(i, j)] then
				-- grow along x (i) first: rows of a circle are its long runs
				local i1 = i
				while filled[k(i1 + 1, j)] do
					i1 += 1
				end
				local j1 = j
				while true do
					local ok = true
					for ii = i, i1 do
						if not filled[k(ii, j1 + 1)] then
							ok = false
							break
						end
					end
					if not ok then
						break
					end
					j1 += 1
				end
				for ii = i, i1 do
					for jj = j, j1 do
						filled[k(ii, jj)] = nil
					end
				end
				table.insert(rects, { i * u, j * u, (i1 + 1) * u, (j1 + 1) * u })
			end
		end
	end
	table.sort(rects, function(a, b)
		return (a[3] - a[1]) * (a[4] - a[2]) > (b[3] - b[1]) * (b[4] - b[2])
	end)
	return rects
end

-- Horizontal voxel disc (stepped circle of cubes) whose top face is at
-- topY. Returns its main part: the biggest centre block, named `name` and
-- carrying `props`, stored like the old lying cylinder (rotated 90 deg
-- about Z, so Size.X is the thickness and Position.Y + Size.X / 2 is the
-- top, which ModelLoader relies on). The other steps are children of the
-- main part with the same name and look.
function WorldKit.disc(name: string, center: Vector3, radius: number, thickness: number, topY: number, props: { [string]: any }): BasePart
	local rects = WorldKit.circleRects(radius)
	local y = topY - thickness / 2
	local function cframeOf(r: { number }): CFrame
		return CFrame.new(center.X + (r[1] + r[3]) / 2, y, center.Z + (r[2] + r[4]) / 2) * CFrame.Angles(0, 0, math.rad(90))
	end
	local parent = props.Parent
	props.Parent = nil
	props.ClassName = "Part"
	props.Shape = Enum.PartType.Block
	props.Name = name
	local main = rects[1]
	props.Size = Vector3.new(thickness, main[3] - main[1], main[4] - main[2])
	props.CFrame = cframeOf(main)
	local mainPart = WorldKit.part(props)
	for i = 2, #rects do
		local r = rects[i]
		props.Size = Vector3.new(thickness, r[3] - r[1], r[4] - r[2])
		props.CFrame = cframeOf(r)
		props.Parent = mainPart
		WorldKit.part(props)
	end
	props.Parent = parent
	mainPart.Parent = parent
	return mainPart
end

-- Voxel ellipsoid (e.g. a dome) centred at `center`, half-size `radii`
-- (studs), `unit`-stud cells. Returns the main (largest) part named `name`
-- with `props`; the rest are its children.
function WorldKit.blob(name: string, center: Vector3, radii: Vector3, unit: number, props: { [string]: any }): BasePart
	local g = Voxel.grid()
	local rx, ry, rz = radii.X / unit, radii.Y / unit, radii.Z / unit
	g:ellipsoid(0, 0, 0, rx - 0.5, ry - 0.5, rz - 0.5, "b")
	local model, parts = g:build({
		unit = unit,
		origin = CFrame.new(center - Vector3.new(unit, unit, unit) / 2),
		palette = { b = { color = props.Color or Color3.new(1, 1, 1), jitter = 0 } },
	})
	table.sort(parts, function(a, b)
		return a.Size.X * a.Size.Y * a.Size.Z > b.Size.X * b.Size.Y * b.Size.Z
	end)
	local parent = props.Parent
	local main = parts[1]
	for i, p in parts do
		for key, value in props do
			if key ~= "ClassName" and key ~= "Parent" and key ~= "Size" and key ~= "CFrame" and key ~= "Shape" then
				(p :: any)[key] = value
			end
		end
		p.Name = name
		p.Parent = if i == 1 then nil else main
	end
	model:Destroy()
	main.Parent = parent
	return main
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

-- VoxelProps (server/World/VoxelProps) is required lazily and only once
-- it exists, so WorldKit keeps working without it.
local voxelPropsModule: any = nil
local function voxelProps(): any
	if voxelPropsModule == nil then
		local source = script.Parent:FindFirstChild("VoxelProps")
		if not source then
			return nil
		end
		local ok, result = pcall(require, source)
		voxelPropsModule = if ok and type(result) == "table" then result else false
		if not ok then
			warn("[WorldKit] VoxelProps failed to load: " .. tostring(result))
		end
	end
	return voxelPropsModule or nil
end

local function isLeafy(d: BasePart): boolean
	local n = d.Name:lower()
	return d.Material == Enum.Material.LeafyGrass or n:find("canopy") ~= nil or n:find("lea") ~= nil
end

-- Recolours parts to `color` but keeps their relative shading (voxel
-- outline/jitter shades stay darker or lighter than the base).
local function retint(parts: { BasePart }, color: Color3)
	local maxV = 0
	for _, d in parts do
		local _, _, v = d.Color:ToHSV()
		maxV = math.max(maxV, v)
	end
	for _, d in parts do
		local _, _, v = d.Color:ToHSV()
		local darker = if maxV > 0 then math.clamp(1 - v / maxV, 0, 0.45) else 0
		d.Color = Voxel.shade(color, darker)
	end
end

-- Voxel prop from VoxelProps, scaled to the options; nil if unknown.
local function voxelAsset(assetName: string, opts: DecorOptions): Model?
	local vp = voxelProps()
	if not vp or type(vp.build) ~= "function" then
		return nil
	end
	local size = if opts.height then Vector3.new(0, opts.height, 0) else nil
	local ok, model = pcall(vp.build, assetName, size)
	if not ok then
		warn(("[WorldKit] VoxelProps.build(%s) failed: %s"):format(assetName, tostring(model)))
		return nil
	end
	if typeof(model) ~= "Instance" or not model:IsA("Model") then
		return nil
	end
	if opts.scale and math.abs(opts.scale - 1) > 1e-3 then
		model:ScaleTo(model:GetScale() * opts.scale)
	end
	local height = model:GetExtentsSize().Y
	local shadows = if opts.shadows ~= nil then opts.shadows else height > 14
	local leafy, all = {}, {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanTouch = d:IsA("Seat")
			if opts.collide == false then
				d.CanCollide = d:IsA("Seat")
			end -- collide = true/nil: keep VoxelProps' own solid/soft split
			d.CastShadow = shadows and d.Transparency < 0.5
			if not d:IsA("Seat") and d.Material ~= Enum.Material.Neon then
				table.insert(all, d)
				if isLeafy(d) then
					table.insert(leafy, d)
				end
			end
		end
	end
	if opts.tint then
		retint(all, opts.tint)
	elseif opts.canopy and #leafy > 0 then
		retint(leafy, opts.canopy)
	end
	return model
end

-- Decor prop: VoxelProps.build(assetName) first; else clones
-- ServerStorage.WorldAssets[assetName] (pivot = bottom centre). Scales it
-- and places its pivot at `cframe`. Returns nil when neither has it
-- (caller decides on a fallback).
function WorldKit.asset(assetName: string, cframe: CFrame, parent: Instance, options: DecorOptions?): Model?
	local opts = options or {}
	local voxel = voxelAsset(assetName, opts)
	if voxel then
		voxel.Name = opts.name or assetName
		voxel:SetAttribute("Decor", assetName) -- placed decor, not a station (ModelLoader skips)
		voxel:PivotTo(cframe)
		voxel.Parent = parent
		return voxel
	end
	local source = assetsFolder and assetsFolder:FindFirstChild(assetName)
	if not source or not source:IsA("Model") then
		return nil
	end
	local model = source:Clone()
	model.Name = opts.name or assetName
	model:SetAttribute("Decor", assetName)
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
			local leafy = isLeafy(d)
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

-- Ground (voxel) -----------------------------------------------------------------
-- All ground is blocky parts now (the old smooth Terrain is gone). The
-- slab/column/ball/path helpers keep their Terrain-era signatures but paint
-- into a 4-stud column grid: every (x, z) column holds a list of material
-- spans with exact (unsnapped) top heights, later fills overwrite earlier
-- ones and Air carves, just like Terrain did. WorldKit.flushGround() then
-- greedy-merges columns with identical spans into as few Parts as possible
-- (a flat 400x400 lawn is a handful of parts). Top surfaces stay exactly
-- where callers ask (grass 0.6, cobble 0.85, plaza 1, ...).
--
-- Big shapes (mountains, hills, far peaks) are rasterised in coarser 8/16
-- stud blocks so they read as chunky voxels and keep the part count sane;
-- ball tops snap to the 4-stud grid so hills step like voxel terraces.
-- Near the zones the top tiles get a 3-shade noise patchwork and grass
-- gets a green cap over dirt, so the ground reads as voxels, not plastic.

local Terrain = workspace.Terrain
local M = Enum.Material
local CELL = 4

type GroundStyle = { color: Color3, side: Color3?, cap: boolean?, water: boolean?, transparency: number? }

-- Enum.Material -> ground style key. Unknown materials fall back to "stone".
local MATERIAL_KEYS: { [Enum.Material]: string } = {
	[M.Grass] = "grass",
	[M.LeafyGrass] = "leafy",
	[M.Ground] = "soil",
	[M.Mud] = "mud",
	[M.Sand] = "sand",
	[M.Sandstone] = "sandstone",
	[M.Pavement] = "pavement",
	[M.Cobblestone] = "cobble",
	[M.Limestone] = "limestone",
	[M.Marble] = "limestone",
	[M.Salt] = "salt",
	[M.Asphalt] = "asphalt",
	[M.Concrete] = "concrete",
	[M.Brick] = "brick",
	[M.Rock] = "rock",
	[M.Slate] = "slate",
	[M.Basalt] = "basalt",
	[M.CrackedLava] = "basalt",
	[M.Snow] = "snow",
	[M.Glacier] = "glacier",
	[M.Ice] = "ice",
	[M.WoodPlanks] = "planks",
	[M.Wood] = "planks",
	[M.Water] = "water",
}

local GROUND_STYLES: { [string]: GroundStyle } = {
	grass = { color = Color3.fromRGB(104, 186, 74), side = Color3.fromRGB(128, 92, 62), cap = true },
	leafy = { color = Color3.fromRGB(80, 156, 64), side = Color3.fromRGB(118, 86, 58), cap = true },
	dirt = { color = Color3.fromRGB(128, 92, 62) },
	soil = { color = Color3.fromRGB(112, 80, 56) },
	mud = { color = Color3.fromRGB(96, 72, 54) },
	sand = { color = Color3.fromRGB(236, 214, 164) },
	sandstone = { color = Color3.fromRGB(226, 196, 160) },
	pavement = { color = Color3.fromRGB(236, 228, 214) },
	cobble = { color = Color3.fromRGB(204, 194, 180) },
	limestone = { color = Color3.fromRGB(246, 240, 228) },
	salt = { color = Color3.fromRGB(255, 222, 234) },
	asphalt = { color = Color3.fromRGB(78, 76, 84) },
	concrete = { color = Color3.fromRGB(168, 162, 156) },
	brick = { color = Color3.fromRGB(178, 92, 70) },
	rock = { color = Color3.fromRGB(116, 120, 136) },
	slate = { color = Color3.fromRGB(88, 92, 110) },
	basalt = { color = Color3.fromRGB(56, 58, 70) },
	snow = { color = Color3.fromRGB(240, 246, 255) },
	glacier = { color = Color3.fromRGB(150, 210, 248) },
	ice = { color = Color3.fromRGB(186, 228, 252) },
	planks = { color = Color3.fromRGB(184, 128, 80) },
	water = { color = Color3.fromRGB(56, 170, 230), water = true, transparency = 0.35 },
	stone = { color = Color3.fromRGB(170, 166, 160) },
}

local function keyOf(material: Enum.Material): string?
	if material == M.Air then
		return nil
	end
	return MATERIAL_KEYS[material] or "stone"
end

-- Column storage: cols[packed(ix, iz)] = { lo1, hi1, key1, lo2, hi2, key2, ... }
local cols: { [number]: { any } } = {}
local groundFolder: Folder? = nil
local flushQueued = false

local function pack(ix: number, iz: number): number
	return (ix + 32768) * 65536 + (iz + 32768)
end
local function unpackKey(k: number): (number, number)
	local iz = k % 65536
	return (k - iz) / 65536 - 32768, iz - 32768
end

-- Overwrite [lo, hi) of one column with `key` (nil = carve).
local function paint(k: number, lo: number, hi: number, key: string?)
	if hi - lo < 1e-4 then
		return
	end
	local old = cols[k]
	local new = {}
	if old then
		for i = 1, #old, 3 do
			local a, b, m = old[i], old[i + 1], old[i + 2]
			if b <= lo or a >= hi then
				table.insert(new, a)
				table.insert(new, b)
				table.insert(new, m)
			else
				if a < lo then
					table.insert(new, a)
					table.insert(new, lo)
					table.insert(new, m)
				end
				if b > hi then
					table.insert(new, hi)
					table.insert(new, b)
					table.insert(new, m)
				end
			end
		end
	end
	if key then
		table.insert(new, lo)
		table.insert(new, hi)
		table.insert(new, key)
	end
	cols[k] = if #new > 0 then new else nil
end

local function queueFlush()
	if not flushQueued then
		flushQueued = true
		-- Safety net for callers outside WorldBuilder.build (which flushes
		-- explicitly before it returns).
		task.defer(function()
			if flushQueued then
				WorldKit.flushGround()
			end
		end)
	end
end

-- Zone floors: shade patches and grass caps are only added on tiles near a
-- zone floor (where players look closely), and shapes far from every zone
-- (horizon hills, distant peaks) are rasterised coarser.
-- Shade variants for the top tiles near the zones (noise patches).
local DETAIL_CENTERS: { { x: number, y: number, z: number, r: number } } = {}
do
	local ok, ZoneConfig = pcall(require, game:GetService("ReplicatedStorage").Shared.Config.ZoneConfig)
	if ok and ZoneConfig and ZoneConfig.order then
		for _, id in ZoneConfig.order do
			local zone = ZoneConfig.get(id)
			if zone then
				table.insert(DETAIL_CENTERS, { x = zone.center.X, y = zone.center.Y, z = zone.center.Z, r = zone.radius + 40 })
			end
		end
	end
	if #DETAIL_CENTERS == 0 then
		table.insert(DETAIL_CENTERS, { x = 0, y = 0, z = 0, r = 140 })
	end
end

-- Horizontal distance from (x, z) to the nearest zone edge (0 inside).
local function zoneDistance(x: number, z: number): number
	local best = math.huge
	for _, c in DETAIL_CENTERS do
		local d = math.sqrt((x - c.x) ^ 2 + (z - c.z) ^ 2) - (c.r - 40)
		best = math.min(best, math.max(d, 0))
	end
	return best
end

-- Block size for a round shape of radius r centred at (x, z) whose top is
-- at `top`: finer near the zones, coarser for big and far-away shapes.
-- Anything topping out at a zone floor stays <= 8 so walkable edges are
-- never more than half a block off.
local function resFor(r: number, x: number, z: number, top: number?, ball: boolean?): number
	local res
	if r >= 100 then
		res = 32
	elseif ball and r >= 20 then
		res = 16
	elseif r >= 40 then
		res = 8
	elseif ball and r >= 8 then
		res = 8
	else
		res = CELL
	end
	local d = zoneDistance(x, z)
	if d > 150 then
		res = math.max(res, if r >= (if ball then 50 else 30) then 32 else 16)
	elseif d > 60 then
		res = math.max(res, 8)
	end
	if top then
		for _, c in DETAIL_CENTERS do
			if math.abs(top - c.y) < 8 and (x - c.x) ^ 2 + (z - c.z) ^ 2 < (c.r + r) ^ 2 then
				res = math.min(res, if r >= 40 then 8 else CELL)
			end
		end
	end
	return res
end

-- Calls fn(colKey) for every 4-stud column inside the shape, testing the
-- shape at the centres of `res`-stud blocks (res = 4, 8, 16 or 32).
local function raster(res: number, minX: number, maxX: number, minZ: number, maxZ: number, inside: (number, number) -> boolean, fn: (number) -> ())
	local per = res // CELL
	for bx = math.floor(minX / res), math.floor(maxX / res) do
		local cx = (bx + 0.5) * res
		for bz = math.floor(minZ / res), math.floor(maxZ / res) do
			local cz = (bz + 0.5) * res
			if inside(cx, cz) then
				for i = 0, per - 1 do
					for j = 0, per - 1 do
						fn(pack(bx * per + i, bz * per + j))
					end
				end
			end
		end
	end
	queueFlush()
end

-- Terrain-era semantics: a surface fill first empties the 4-stud layer its
-- top falls in (so a lower paving can replace a higher lawn), then fills.
local function surfaceFill(k: number, bottom: number, top: number, key: string?)
	if key then
		local low = math.floor(top / CELL) * CELL
		paint(k, low, low + CELL, nil)
	end
	paint(k, bottom, top, key)
end

function WorldKit.resetTerrain(parent: Instance?)
	Terrain:Clear()
	-- Clouds stay: ZoneClient tweens their cover per zone.
	local clouds = Terrain:FindFirstChildOfClass("Clouds") or Instance.new("Clouds")
	clouds.Cover = 0.55
	clouds.Density = 0.6
	clouds.Color = Color3.fromRGB(255, 255, 255)
	clouds.Parent = Terrain

	table.clear(cols)
	flushQueued = false
	if groundFolder then
		groundFolder:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "Ground"
	folder.Parent = parent or workspace:FindFirstChild("World") or workspace
	groundFolder = folder
end

-- Box of ground from y = bottom to y = top (centre x/z, size x/z, yaw).
function WorldKit.slab(material: Enum.Material, center: Vector3, sizeX: number, sizeZ: number, bottom: number, top: number, yaw: number?)
	local key = keyOf(material)
	local rot = math.rad(yaw or 0)
	local cosA, sinA = math.cos(rot), math.sin(rot)
	local hx, hz = sizeX / 2, sizeZ / 2
	local ext = math.abs(hx * cosA) + math.abs(hz * sinA)
	local extZ = math.abs(hx * sinA) + math.abs(hz * cosA)
	raster(CELL, center.X - ext, center.X + ext, center.Z - extZ, center.Z + extZ, function(x, z)
		local dx, dz = x - center.X, z - center.Z
		-- into the slab's local frame (CFrame.Angles(0, yaw, 0))
		local lx = dx * cosA - dz * sinA
		local lz = dx * sinA + dz * cosA
		return math.abs(lx) <= hx and math.abs(lz) <= hz
	end, function(k)
		surfaceFill(k, bottom, top, key)
	end)
end

-- Upright cylinder of ground from y = bottom to y = top.
function WorldKit.column(material: Enum.Material, center: Vector3, radius: number, bottom: number, top: number)
	local key = keyOf(material)
	local r2 = radius * radius
	raster(resFor(radius, center.X, center.Z, if key then top else nil), center.X - radius, center.X + radius, center.Z - radius, center.Z + radius, function(x, z)
		return (x - center.X) ^ 2 + (z - center.Z) ^ 2 <= r2
	end, function(k)
		surfaceFill(k, bottom, top, key)
	end)
end

-- Ball of ground; its top/bottom snap to the 4-stud grid (voxel mounds).
function WorldKit.ball(material: Enum.Material, center: Vector3, radius: number)
	local key = keyOf(material)
	local r2 = radius * radius
	local res = resFor(radius, center.X, center.Z, nil, true)
	local per = res // CELL
	-- coarse mounds step in taller terraces (16-stud blocks are cubes)
	local step = if res >= 16 then 16 else CELL
	local function snapY(y: number): number
		return math.round(y / step) * step
	end
	local spanOf: { [number]: { number } } = {}
	raster(res, center.X - radius, center.X + radius, center.Z - radius, center.Z + radius, function(x, z)
		local d2 = (x - center.X) ^ 2 + (z - center.Z) ^ 2
		if d2 > r2 then
			return false
		end
		local h = math.sqrt(r2 - d2)
		local lo, hi = snapY(center.Y - h), snapY(center.Y + h)
		if hi <= lo then
			return false
		end
		spanOf[math.floor(x / res) * 100000 + math.floor(z / res)] = { lo, hi }
		return true
	end, function(k)
		local ix, iz = unpackKey(k)
		local s = spanOf[(ix // per) * 100000 + (iz // per)]
		if s then
			paint(k, s[1], s[2], key)
		end
	end)
end

-- Straight ground path between two points (top at `top`).
function WorldKit.path(material: Enum.Material, from: Vector3, to: Vector3, width: number, top: number, depth: number?)
	local key = keyOf(material)
	local flat = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	local length = flat.Magnitude
	if length < 1e-3 then
		return
	end
	local dir = flat / length
	local mid = (from + to) / 2
	local d = depth or 8
	local reach = length / 2 + width / 2
	raster(CELL, mid.X - reach, mid.X + reach, mid.Z - reach, mid.Z + reach, function(x, z)
		local dx, dz = x - mid.X, z - mid.Z
		local along = dx * dir.X + dz * dir.Z
		local across = -dx * dir.Z + dz * dir.X
		return math.abs(along) <= length / 2 and math.abs(across) <= width / 2
	end, function(k)
		surfaceFill(k, top - d, top, key)
	end)
end

-- Highest walkable (non-water) ground top at a world x/z, or nil.
function WorldKit.groundTop(x: number, z: number): number?
	local spans = cols[pack(math.floor(x / CELL), math.floor(z / CELL))]
	if not spans then
		return nil
	end
	local best = nil
	for i = 1, #spans, 3 do
		if not GROUND_STYLES[spans[i + 2]].water and (best == nil or spans[i + 1] > best) then
			best = spans[i + 1]
		end
	end
	return best
end

local VARIANT_SHADE = { [0] = 0, [1] = 0.07, [2] = -0.06 }

local function isDetail(ix: number, iz: number, top: number): boolean
	local x, z = (ix + 0.5) * CELL, (iz + 0.5) * CELL
	for _, c in DETAIL_CENTERS do
		if math.abs(top - c.y) < 3 and (x - c.x) ^ 2 + (z - c.z) ^ 2 <= c.r * c.r then
			return true
		end
	end
	return false
end

local function variantAt(ix: number, iz: number): number
	local n = math.noise(ix * 0.06, iz * 0.06, 3.7)
	if n > 0.3 then
		return 1
	elseif n < -0.34 then
		return 2
	end
	return 0
end

local CAP = 1 -- grass/snow cap thickness over the side material

-- Builds the painted ground as parts (greedy-merged) into the Ground
-- folder. Returns the number of parts. Called by WorldBuilder.build after
-- every zone has painted its ground; safe to call again (rebuilds).
function WorldKit.flushGround(): number
	flushQueued = false
	local folder = groundFolder
	if not folder or not folder.Parent then
		local f = Instance.new("Folder")
		f.Name = "Ground"
		f.Parent = workspace:FindFirstChild("World") or workspace
		folder = f
		groundFolder = f
	end
	assert(folder)
	folder:ClearAllChildren()

	-- 1. Column spans -> output pieces grouped by signature.
	local groups: { [string]: { number } } = {}
	local sigInfo: { [string]: { any } } = {}
	local function emit(k: number, lo: number, hi: number, styleKey: string, variant: number, cap: boolean)
		local sig = string.format("%.3f|%.3f|%s|%d|%s", lo, hi, styleKey, variant, if cap then "c" else "")
		local list = groups[sig]
		if not list then
			list = {}
			groups[sig] = list
			sigInfo[sig] = { lo, hi, styleKey, variant, cap }
		end
		table.insert(list, k)
	end
	-- Top (walkable) height per column, for side exposure.
	local topOf: { [number]: number } = {}
	for k, spans in cols do
		local best = -math.huge
		for i = 1, #spans, 3 do
			best = math.max(best, spans[i + 1])
		end
		topOf[k] = best
	end
	local function exposed(ix: number, iz: number, top: number): boolean
		for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
			local t = topOf[pack(ix + d[1], iz + d[2])]
			if t == nil or t < top - 2 then
				return true
			end
		end
		return false
	end

	for k, spans in cols do
		-- sort + merge touching spans of the same key
		local items = {}
		for i = 1, #spans, 3 do
			table.insert(items, { spans[i], spans[i + 1], spans[i + 2] })
		end
		table.sort(items, function(a, b)
			return a[1] < b[1]
		end)
		local merged = {}
		for _, it in items do
			local last = merged[#merged]
			if last and last[3] == it[3] and math.abs(last[2] - it[1]) < 1e-4 then
				last[2] = it[2]
			else
				table.insert(merged, { it[1], it[2], it[3] })
			end
		end
		local ix, iz = unpackKey(k)
		-- Shade patches + grass-over-dirt caps only near the zones (where
		-- players look closely); far lawns, hills and mountains stay one
		-- part per span so the part count stays low.
		local detail = #merged > 0 and isDetail(ix, iz, merged[#merged][2])
		local variant = if detail then variantAt(ix, iz) else 0
		local topIndex = #merged
		for i, s in merged do
			local style = GROUND_STYLES[s[3]]
			local isTop = i == topIndex or (i == topIndex - 1 and GROUND_STYLES[merged[topIndex][3]].water)
			if style.cap then
				-- green cap over dirt where the column's side shows (hill
				-- terraces, raised beds); a flat lawn stays one block.
				-- (one tile deep on the big far terraces, 1 stud near zones)
				local cap = if detail then CAP else CELL
				if isTop and s[2] - s[1] > cap + 0.5 and exposed(ix, iz, s[2]) then
					emit(k, s[1], s[2] - cap, s[3], 0, false)
					emit(k, s[2] - cap, s[2], s[3], variant, true)
				elseif isTop then
					emit(k, s[1], s[2], s[3], variant, true)
				else
					emit(k, s[1], s[2], s[3], 0, false) -- buried grass: dirt
				end
			else
				emit(k, s[1], s[2], s[3], if isTop and not style.water then variant else 0, false)
			end
		end
	end

	-- 2. Per signature: greedy rectangles over (ix, iz), then parts.
	local rng = Random.new(11)
	local count = 0
	local sigs = {}
	for sig in groups do
		table.insert(sigs, sig)
	end
	table.sort(sigs)
	for _, sig in sigs do
		local list = groups[sig]
		local info = sigInfo[sig]
		local lo, hi, styleKey, variant, cap = info[1], info[2], info[3], info[4], info[5]
		local style = GROUND_STYLES[styleKey]
		local base = if cap then style.color elseif style.side then style.side else style.color
		local color = Voxel.shade(base, VARIANT_SHADE[variant] or 0)
		local set: { [number]: boolean } = {}
		for _, k in list do
			set[k] = true
		end
		table.sort(list)
		for _, k in list do
			if set[k] then
				local ix0, iz0 = unpackKey(k)
				local iz1 = iz0
				while set[pack(ix0, iz1 + 1)] do
					iz1 += 1
				end
				local ix1 = ix0
				while true do
					local ok = true
					for z = iz0, iz1 do
						if not set[pack(ix1 + 1, z)] then
							ok = false
							break
						end
					end
					if not ok then
						break
					end
					ix1 += 1
				end
				for x = ix0, ix1 do
					for z = iz0, iz1 do
						set[pack(x, z)] = nil
					end
				end
				local sx, sz = (ix1 - ix0 + 1) * CELL, (iz1 - iz0 + 1) * CELL
				local p = Instance.new("Part")
				p.Name = if cap then "Ground_" .. styleKey else "Ground_" .. (if style.side then "dirt" else styleKey)
				p.Size = Vector3.new(sx, hi - lo, sz)
				p.CFrame = CFrame.new(ix0 * CELL + sx / 2, (lo + hi) / 2, iz0 * CELL + sz / 2)
				p.Color = Voxel.shade(color, (rng:NextNumber() * 2 - 1) * 0.025)
				p.Material = Enum.Material.SmoothPlastic
				p.TopSurface = Enum.SurfaceType.Smooth
				p.BottomSurface = Enum.SurfaceType.Smooth
				p.Anchored = true
				p.CanTouch = false
				if style.water then
					p.Transparency = style.transparency or 0.35
					p.CanCollide = false
					p.CastShadow = false
					p.CanQuery = false
					p:SetAttribute("Water", true)
				else
					p.CanCollide = true
					p.CastShadow = hi - lo > 6
				end
				p.Parent = folder
				count += 1
			end
		end
	end
	folder:SetAttribute("PartCount", count)
	return count
end

-- Small props ------------------------------------------------------------------------

-- Park bench (seat + back + two legs), front facing cframe.LookVector.
function WorldKit.bench(parent: Instance, cframe: CFrame, wood: Color3?, metal: Color3?)
	local model = Instance.new("Model")
	model.Name = "Bench"
	local w = wood or Color3.fromRGB(170, 112, 70)
	local m = metal or Color3.fromRGB(245, 242, 236)
	WorldKit.part({ Name = "Seat", Size = Vector3.new(7, 0.5, 2.2), CFrame = cframe * CFrame.new(0, 1.8, 0), Color = w, Material = Enum.Material.SmoothPlastic, CastShadow = false, Parent = model })
	WorldKit.decor({ Name = "Back", Size = Vector3.new(7, 1.6, 0.4), CFrame = cframe * CFrame.new(0, 3, 0.9), Color = w, Material = Enum.Material.SmoothPlastic, Parent = model })
	for _, side in { -1, 1 } do
		WorldKit.decor({ Name = "Leg", Size = Vector3.new(0.5, 1.6, 2.2), CFrame = cframe * CFrame.new(side * 3, 0.8, 0), Color = m, Material = Enum.Material.SmoothPlastic, Parent = model })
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
			Size = Vector3.new(0.7, 0.7, 0.7), -- voxel bulb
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
