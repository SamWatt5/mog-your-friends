-- Chunky 3D crates for the hatch cutscene (client/UI/CrateCutscene), one per
-- capsule type, built from plain Parts so nothing needs uploading:
--   Standard (Chopped) -- beat-up cardboard box, flaps popped, light leaking out
--   Gym (Gym Rat)      -- diamond-plate gym crate, rubber corners, dumbbell badge
--   Sigma              -- obsidian chest, purple neon seams, glowing moai sigil
--   Mogger             -- crimson royal chest, gold bands, crown on the lid
--   Premium            -- gold/glass diamond capsule on a pedestal
-- Client-only: the cutscene parents them under a local Workspace folder.
--
-- CrateModels.build(capsuleId) -> (Model, CrateInfo)
--   The model's pivot is the bottom-centre of the crate with -Z (Front) as
--   the face to point at the camera. Everything is Anchored, non-colliding
--   and non-queryable. `info.glow` lists the Neon trim parts the cutscene
--   recolours while charging; `info.light`/`info.sparkle` live on an
--   invisible core part at the crate's centre, as does `info.leak`: a soft
--   textured Beam of light spilling up out of the lid (hidden at rest; the
--   cutscene fades it in as the crate charges).

local CrateModels = {}

export type CrateInfo = {
	height: number,
	width: number,
	accent: Color3, -- the trim colour at rest
	glow: { BasePart }, -- Neon parts: recolour toward the rarity while charging
	core: BasePart, -- invisible, at the centre; holds the light + sparkles
	light: PointLight,
	sparkle: ParticleEmitter,
	leak: Beam,
}

local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"
local SOFT_GLOW = "rbxasset://textures/particles/explosion01_implosion_main.dds"

local Builder = {}
Builder.__index = Builder

local function newBuilder(name: string, accent: Color3)
	local model = Instance.new("Model")
	model.Name = name
	return setmetatable({ model = model, glow = {}, accent = accent }, Builder)
end

function Builder:part(className: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, extra: { [string]: any }?): BasePart
	local p = Instance.new(className) :: BasePart
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	if extra then
		for key, value in extra do
			(p :: any)[key] = value
		end
	end
	p.Parent = self.model
	return p
end

function Builder:box(size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, extra: { [string]: any }?): BasePart
	return self:part("Part", size, cf, color, material, extra)
end

-- Cylinder along the part's X axis (Roblox's cylinder axis).
function Builder:cyl(length: number, diameter: number, cf: CFrame, color: Color3, material: Enum.Material?): BasePart
	local p = self:part("Part", Vector3.new(length, diameter, diameter), cf, color, material)
	;(p :: Part).Shape = Enum.PartType.Cylinder
	return p
end

-- Cylinder standing upright (axis along Y).
function Builder:disc(height: number, diameter: number, cf: CFrame, color: Color3, material: Enum.Material?): BasePart
	return self:cyl(height, diameter, cf * CFrame.Angles(0, 0, math.rad(90)), color, material)
end

function Builder:ball(diameter: number, cf: CFrame, color: Color3, material: Enum.Material?, extra: { [string]: any }?): BasePart
	local p = self:part("Part", Vector3.one * diameter, cf, color, material, extra)
	;(p :: Part).Shape = Enum.PartType.Ball
	return p
end

function Builder:wedge(size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): BasePart
	return self:part("WedgePart", size, cf, color, material)
end

-- Neon trim: recoloured toward the rarity colour while the crate charges.
function Builder:neon(size: Vector3, cf: CFrame, color: Color3?, shape: Enum.PartType?): BasePart
	local p = self:box(size, cf, color or self.accent, Enum.Material.Neon, { CastShadow = false })
	if shape then
		(p :: Part).Shape = shape
	end
	table.insert(self.glow, p)
	return p
end

function Builder:neonCyl(length: number, diameter: number, cf: CFrame, color: Color3?): BasePart
	return self:neon(Vector3.new(length, diameter, diameter), cf, color, Enum.PartType.Cylinder)
end

-- Big text/emoji painted on a face. Unlit (bright) unless `lit`.
function Builder:decal(target: BasePart, face: Enum.NormalId, text: string, color: Color3, opts: { [string]: any }?)
	opts = opts or {}
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = if opts.lit then 1 else 0
	gui.Brightness = opts.brightness or 1.5
	gui.CanvasSize = Vector2.zero
	gui.Parent = target
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = opts.size or UDim2.fromScale(0.9, 0.6)
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = opts.position or UDim2.fromScale(0.5, 0.5)
	label.Rotation = opts.rotation or 0
	label.Text = text
	label.TextScaled = true
	label.Font = opts.font or Enum.Font.FredokaOne
	label.TextColor3 = color
	label.Parent = gui
	if opts.stroke ~= false then
		local stroke = Instance.new("UIStroke")
		stroke.Thickness = opts.strokeThickness or 4
		stroke.Color = opts.strokeColor or Color3.fromRGB(11, 8, 18)
		stroke.Parent = label
	end
	return gui
end

function Builder:finish(height: number, width: number): (Model, CrateInfo)
	local core = self:box(Vector3.one * 0.5, CFrame.new(0, height * 0.5, 0), Color3.new(1, 1, 1), nil, {
		Name = "Core",
		Transparency = 1,
		CastShadow = false,
	})
	local light = Instance.new("PointLight")
	light.Color = self.accent
	light.Brightness = 1.2
	light.Range = 10
	light.Shadows = false
	light.Parent = core

	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Name = "IdleSparkle"
	sparkle.Texture = SPARKLE
	sparkle.Color = ColorSequence.new(self.accent:Lerp(Color3.new(1, 1, 1), 0.4))
	sparkle.LightEmission = 1
	sparkle.LightInfluence = 0
	sparkle.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.3, 0.45),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparkle.Transparency = NumberSequence.new(0.1)
	sparkle.Lifetime = NumberRange.new(0.7, 1.3)
	sparkle.Speed = NumberRange.new(1.5, 3.5)
	sparkle.SpreadAngle = Vector2.new(180, 180)
	sparkle.Rate = 6
	sparkle.Drag = 1
	sparkle.Rotation = NumberRange.new(0, 360)
	sparkle.RotSpeed = NumberRange.new(-180, 180)
	sparkle.Shape = Enum.ParticleEmitterShape.Box
	sparkle.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
	sparkle.Parent = core
	-- The box shape emits from the core part's surface: size it to the crate.
	core.Size = Vector3.new(width * 0.9, height * 0.9, width * 0.8)

	-- Light leaking up out of the lid: a camera-facing beam with a soft
	-- radial texture, centred on the lid so the brightest part sits at the
	-- seam (the lower half is hidden inside the crate by the depth test).
	local lid = height * 0.5
	local a0 = Instance.new("Attachment")
	a0.Name = "LeakBottom"
	a0.Position = Vector3.new(0, lid - 5, 0)
	a0.Parent = core
	local a1 = Instance.new("Attachment")
	a1.Name = "LeakTop"
	a1.Position = Vector3.new(0, lid + 5, 0)
	a1.Parent = core
	local leak = Instance.new("Beam")
	leak.Name = "LightLeak"
	leak.Attachment0 = a0
	leak.Attachment1 = a1
	leak.Texture = SOFT_GLOW
	leak.TextureMode = Enum.TextureMode.Stretch
	leak.TextureLength = 1
	leak.TextureSpeed = 0
	leak.FaceCamera = true
	leak.LightEmission = 1
	leak.LightInfluence = 0
	leak.Segments = 1
	leak.Width0 = width * 1.7
	leak.Width1 = width * 1.7
	leak.Color = ColorSequence.new(self.accent)
	leak.Transparency = NumberSequence.new(1)
	leak.Parent = core

	self.model.WorldPivot = CFrame.identity
	return self.model, {
		height = height,
		width = width,
		accent = self.accent,
		glow = self.glow,
		core = core,
		light = light,
		sparkle = sparkle,
		leak = leak,
	}
end

---------------------------------------------------------------- designs

local C = Color3.fromRGB
local OUTLINE = C(11, 8, 18)

local designs = {}

-- Chopped: a battered cardboard box, flaps popped open, light leaking out.
function designs.Standard(): (Model, CrateInfo)
	local b = newBuilder("ChoppedCrate", C(255, 236, 170))
	local W, H, D = 4.4, 3.6, 4.4
	local cardboard = C(196, 146, 92)
	local dark = C(150, 104, 62)
	b:box(Vector3.new(W, H, D), CFrame.new(0, H / 2, 0), cardboard, Enum.Material.Cardboard, { Name = "Body" })
	-- Darker folded edges make it read as a box from far away.
	for _, x in { -1, 1 } do
		for _, z in { -1, 1 } do
			b:box(Vector3.new(0.18, H + 0.02, 0.18), CFrame.new(x * W / 2, H / 2, z * D / 2), dark, Enum.Material.Cardboard)
		end
	end
	b:box(Vector3.new(W + 0.04, 0.2, D + 0.04), CFrame.new(0, 0.1, 0), dark, Enum.Material.Cardboard)
	-- Light pouring out of the top: the "seam" glow.
	b:neon(Vector3.new(W - 0.3, 0.06, D - 0.3), CFrame.new(0, H + 0.02, 0))
	for _, x in { -1, 1 } do
		b:neon(Vector3.new(0.1, 0.1, D - 0.2), CFrame.new(x * (W / 2 - 0.18), H + 0.06, 0))
		b:neon(Vector3.new(W - 0.2, 0.1, 0.1), CFrame.new(0, H + 0.06, x * (D / 2 - 0.18)))
	end
	-- Four flaps, hinged on the top edges and kicked open.
	local flap = Vector3.new(W, 0.12, D / 2)
	b:box(flap, CFrame.new(0, H, -D / 2) * CFrame.Angles(math.rad(-118), 0, 0) * CFrame.new(0, 0.06, D / 4), cardboard, Enum.Material.Cardboard)
	b:box(flap, CFrame.new(0, H, D / 2) * CFrame.Angles(math.rad(125), 0, 0) * CFrame.new(0, 0.06, -D / 4), cardboard, Enum.Material.Cardboard)
	local side = Vector3.new(W / 2, 0.12, D - 0.2)
	b:box(side, CFrame.new(-W / 2, H, 0) * CFrame.Angles(0, 0, math.rad(108)) * CFrame.new(W / 4, 0.06, 0), dark, Enum.Material.Cardboard)
	b:box(side, CFrame.new(W / 2, H, 0) * CFrame.Angles(0, 0, math.rad(-130)) * CFrame.new(-W / 4, 0.06, 0), dark, Enum.Material.Cardboard)
	-- Torn packing tape down the front and across one side.
	local tape = C(232, 214, 160)
	b:box(Vector3.new(1, 1.5, 0.06), CFrame.new(0, H - 0.75, -D / 2 - 0.03), tape, Enum.Material.SmoothPlastic, { Transparency = 0.1, Reflectance = 0.15 })
	b:box(Vector3.new(0.06, 0.9, D * 0.7), CFrame.new(W / 2 + 0.03, H * 0.35, 0) * CFrame.Angles(math.rad(8), 0, 0), tape, Enum.Material.SmoothPlastic, { Transparency = 0.1, Reflectance = 0.15 })
	-- Marker scribbles.
	local front = b:box(Vector3.new(W - 0.4, H - 1.2, 0.02), CFrame.new(0, H * 0.4, -D / 2 - 0.01), cardboard, Enum.Material.Cardboard, { Transparency = 1, CastShadow = false })
	b:decal(front, Enum.NormalId.Front, "CHOPPED", C(40, 30, 30), { lit = true, size = UDim2.fromScale(0.95, 0.42), position = UDim2.fromScale(0.5, 0.72), rotation = -4, stroke = false })
	b:decal(front, Enum.NormalId.Front, "😐", C(255, 255, 255), { lit = true, size = UDim2.fromScale(0.5, 0.5), position = UDim2.fromScale(0.5, 0.28), stroke = false })
	local right = b:box(Vector3.new(0.02, 1.2, D - 0.6), CFrame.new(W / 2 + 0.01, H * 0.72, 0), cardboard, Enum.Material.Cardboard, { Transparency = 1, CastShadow = false })
	b:decal(right, Enum.NormalId.Right, "FRAGILE ⚠", C(210, 40, 40), { lit = true, size = UDim2.fromScale(0.95, 0.8), stroke = false })
	return b:finish(H, W)
end

-- Gym Rat: diamond-plate gym crate, rubber corners, glowing dumbbell badge.
function designs.Gym(): (Model, CrateInfo)
	local green = C(90, 255, 120)
	local b = newBuilder("GymCrate", green)
	local W, H, D = 4.6, 4, 4
	local steel = C(128, 136, 146)
	local rubber = C(30, 32, 36)
	b:box(Vector3.new(W, H, D), CFrame.new(0, H / 2, 0), steel, Enum.Material.DiamondPlate, { Name = "Body" })
	for _, x in { -1, 1 } do
		for _, z in { -1, 1 } do
			b:box(Vector3.new(0.7, H + 0.2, 0.7), CFrame.new(x * W / 2, H / 2, z * D / 2), rubber, Enum.Material.Rubber)
		end
	end
	-- Dark straps, and the lid seam glowing green.
	for _, y in { 0.9, H - 0.55 } do
		b:box(Vector3.new(W + 0.08, 0.4, D + 0.08), CFrame.new(0, y, 0), C(46, 50, 58), Enum.Material.Metal)
	end
	b:neon(Vector3.new(W + 0.12, 0.14, D + 0.12), CFrame.new(0, H - 0.95, 0))
	b:box(Vector3.new(W + 0.1, 0.3, D + 0.1), CFrame.new(0, H + 0.05, 0), C(60, 66, 74), Enum.Material.Metal)
	-- Badge: glowing ring, dark plate, and a chunky dumbbell across it.
	local faceZ = -D / 2
	local flat = CFrame.Angles(0, math.rad(90), 0) -- cylinder axis -> Z (pointing out of the front)
	b:neonCyl(0.12, 2.5, CFrame.new(0, H * 0.45, faceZ - 0.06) * flat)
	b:cyl(0.14, 2.2, CFrame.new(0, H * 0.45, faceZ - 0.1) * flat, C(28, 30, 36), Enum.Material.Metal)
	local bz = faceZ - 0.55
	local y = H * 0.45
	b:cyl(2.3, 0.26, CFrame.new(0, y, bz), C(200, 205, 215), Enum.Material.Metal)
	for _, x in { -1, 1 } do
		b:cyl(0.3, 1.25, CFrame.new(x * 0.82, y, bz), C(20, 20, 24), Enum.Material.Rubber)
		b:cyl(0.22, 0.95, CFrame.new(x * 1.08, y, bz), C(20, 20, 24), Enum.Material.Rubber)
		b:cyl(0.12, 0.45, CFrame.new(x * 1.24, y, bz), C(200, 205, 215), Enum.Material.Metal)
	end
	-- Stencil label on the top strap.
	local label = b:box(Vector3.new(W - 1.6, 0.4, 0.02), CFrame.new(0, H - 0.55, -D / 2 - 0.05), steel, nil, { Transparency = 1, CastShadow = false })
	b:decal(label, Enum.NormalId.Front, "GYM RAT 💪", C(255, 255, 255), { size = UDim2.fromScale(1, 0.95), strokeThickness = 2 })
	-- Vents and carry handles on the sides.
	for _, x in { -1, 1 } do
		for i = 0, 2 do
			b:box(Vector3.new(0.06, 0.16, 2), CFrame.new(x * (W / 2 + 0.02), 1.6 + i * 0.35, 0), C(26, 28, 32), Enum.Material.Metal)
		end
		b:box(Vector3.new(0.3, 0.25, 1.8), CFrame.new(x * (W / 2 + 0.3), H - 1.4, 0), C(46, 50, 58), Enum.Material.Metal)
		for _, z in { -0.8, 0.8 } do
			b:box(Vector3.new(0.3, 0.25, 0.25), CFrame.new(x * (W / 2 + 0.15), H - 1.4, z), C(46, 50, 58), Enum.Material.Metal)
		end
	end
	return b:finish(H + 0.2, W)
end

-- Sigma: obsidian chest with purple seams and a glowing moai sigil.
function designs.Sigma(): (Model, CrateInfo)
	local purple = C(135, 70, 255)
	local b = newBuilder("SigmaChest", purple)
	local W, H, D = 4.8, 2.8, 3.4
	local obsidian = C(26, 20, 36)
	b:box(Vector3.new(W, H, D), CFrame.new(0, H / 2, 0), obsidian, Enum.Material.Basalt, { Name = "Body" })
	b:cyl(W, D, CFrame.new(0, H, 0), C(36, 26, 52), Enum.Material.Slate) -- rounded lid
	b:neon(Vector3.new(W + 0.1, 0.16, D + 0.1), CFrame.new(0, H, 0)) -- lid seam
	for _, x in { -1, 1 } do
		b:neonCyl(0.22, D + 0.1, CFrame.new(x * (W / 2 - 0.5), H, 0))
		b:cyl(0.5, D + 0.06, CFrame.new(x * (W / 2 - 0.05), H, 0), C(14, 10, 20), Enum.Material.Metal)
		for _, z in { -1, 1 } do
			b:neon(Vector3.new(0.16, H - 0.2, 0.16), CFrame.new(x * (W / 2 + 0.03), H / 2, z * (D / 2 + 0.03)))
			-- Stubby obsidian feet.
			b:box(Vector3.new(0.7, 0.35, 0.7), CFrame.new(x * (W / 2 - 0.25), 0.17, z * (D / 2 - 0.25)), C(14, 10, 20), Enum.Material.Basalt)
		end
	end
	-- Sigil: neon diamond outline, black plate, glowing moai.
	local sigilCf = CFrame.new(0, H * 0.48, -D / 2) * CFrame.Angles(0, 0, math.rad(45))
	b:neon(Vector3.new(1.75, 1.75, 0.1), sigilCf * CFrame.new(0, 0, -0.04))
	local plate = b:box(Vector3.new(1.45, 1.45, 0.12), sigilCf * CFrame.new(0, 0, -0.1), C(10, 6, 16), Enum.Material.Glass)
	local sigil = b:box(Vector3.new(1.6, 1.6, 0.02), CFrame.new(0, H * 0.48, -D / 2 - 0.18), obsidian, nil, { Transparency = 1, CastShadow = false })
	b:decal(sigil, Enum.NormalId.Front, "🗿", C(255, 255, 255), { size = UDim2.fromScale(0.8, 0.8), stroke = false, brightness = 2.5 })
	plate.Reflectance = 0.2
	-- Purple crystals breaking out of the lid.
	local crystal = C(150, 80, 255)
	for _, spec in { { -1.2, 0.5, 18, 1.5 }, { 0.2, -0.2, -14, 1.9 }, { 1.4, 0.4, 25, 1.2 } } do
		local x, z, tilt, h = spec[1], spec[2], spec[3], spec[4]
		b:box(Vector3.new(0.55, h, 0.55), CFrame.new(x, H + D / 2 - 0.2, z) * CFrame.Angles(math.rad(tilt * 0.6), math.rad(45), math.rad(tilt)) * CFrame.new(0, h / 2 - 0.2, 0), crystal, Enum.Material.Glass, { Transparency = 0.15, Reflectance = 0.2 })
	end
	return b:finish(H + D / 2 + 0.6, W)
end

-- Mogger: crimson royal chest, gold bands, crown on top, pink gems.
function designs.Mogger(): (Model, CrateInfo)
	local pink = C(255, 90, 210)
	local b = newBuilder("MoggerChest", pink)
	local W, H, D = 5, 2.8, 3.6
	local crimson = C(165, 18, 42)
	local gold = C(255, 196, 56)
	b:box(Vector3.new(W, H, D), CFrame.new(0, H / 2, 0), crimson, Enum.Material.Fabric, { Name = "Body" })
	b:cyl(W, D, CFrame.new(0, H, 0), crimson, Enum.Material.Fabric) -- rounded lid
	b:box(Vector3.new(W + 0.14, 0.4, D + 0.14), CFrame.new(0, 0.2, 0), gold, Enum.Material.Metal, { Reflectance = 0.25 })
	b:neon(Vector3.new(W + 0.12, 0.16, D + 0.12), CFrame.new(0, H, 0)) -- lid seam
	for _, x in { -1, 1 } do
		for _, bx in { 1.75, W / 2 - 0.12 } do
			b:box(Vector3.new(0.42, H, D + 0.08), CFrame.new(x * bx, H / 2, 0), gold, Enum.Material.Metal, { Reflectance = 0.25 })
			b:cyl(0.42, D + 0.12, CFrame.new(x * bx, H, 0), gold, Enum.Material.Metal)
		end
		-- Gem studs on the front corners.
		b:neon(Vector3.one * 0.5, CFrame.new(x * 1.75, H * 0.5, -D / 2 - 0.1), pink, Enum.PartType.Ball)
	end
	-- Gold lock plate with a keyhole.
	b:box(Vector3.new(1.1, 1.3, 0.2), CFrame.new(0, H - 0.35, -D / 2 - 0.08), gold, Enum.Material.Metal, { Reflectance = 0.3 })
	b:ball(0.3, CFrame.new(0, H - 0.2, -D / 2 - 0.16), OUTLINE)
	b:box(Vector3.new(0.14, 0.4, 0.1), CFrame.new(0, H - 0.45, -D / 2 - 0.16), OUTLINE)
	-- Crown sitting on the lid.
	local top = H + D / 2
	local crownY = top + 0.15
	b:disc(0.55, 2.0, CFrame.new(0, crownY + 0.2, 0), gold, Enum.Material.Metal)
	b:neonCyl(0.14, 2.05, CFrame.new(0, crownY + 0.1, 0) * CFrame.Angles(0, 0, math.rad(90)), pink)
	for i = 0, 4 do
		local a = i / 5 * math.pi * 2
		local cf = CFrame.new(math.cos(a) * 0.78, crownY + 0.75, math.sin(a) * 0.78) * CFrame.Angles(0, -a, 0)
		b:wedge(Vector3.new(0.3, 0.75, 0.32), cf * CFrame.new(0, 0, -0.16) * CFrame.Angles(0, math.rad(180), 0), gold, Enum.Material.Metal)
		b:wedge(Vector3.new(0.3, 0.75, 0.32), cf * CFrame.new(0, 0, 0.16), gold, Enum.Material.Metal)
		b:neon(Vector3.one * 0.3, CFrame.new(math.cos(a) * 0.78, crownY + 1.22, math.sin(a) * 0.78), C(255, 255, 255), Enum.PartType.Ball)
	end
	return b:finish(crownY + 1.4, W)
end

-- Premium: a gold-topped crystal capsule on a gold pedestal, diamonds orbiting.
function designs.Premium(): (Model, CrateInfo)
	local gold = C(255, 205, 70)
	local cyan = C(120, 230, 255)
	local b = newBuilder("PremiumCapsule", gold)
	b:disc(0.5, 4, CFrame.new(0, 0.25, 0), gold, Enum.Material.Metal)
	b:disc(0.35, 3.3, CFrame.new(0, 0.65, 0), C(30, 26, 44), Enum.Material.Marble)
	b:neonCyl(0.1, 4.05, CFrame.new(0, 0.48, 0) * CFrame.Angles(0, 0, math.rad(90)), cyan)
	local R = 1.25
	-- Lower half: glass with a glowing core inside.
	b:ball(R * 2, CFrame.new(0, 1.65, 0), cyan, Enum.Material.Glass, { Transparency = 0.45, Reflectance = 0.25, CastShadow = false })
	b:disc(1, R * 2, CFrame.new(0, 2.15, 0), cyan, Enum.Material.Glass).Transparency = 0.45
	b:neon(Vector3.one * 1.3, CFrame.new(0, 1.95, 0), cyan, Enum.PartType.Ball)
	b:neon(Vector3.new(0.7, 0.7, 0.7), CFrame.new(0, 1.95, 0) * CFrame.Angles(math.rad(45), math.rad(45), 0), C(255, 255, 255))
	-- Upper half: polished gold.
	b:disc(1, R * 2, CFrame.new(0, 3.15, 0), gold, Enum.Material.Foil)
	b:ball(R * 2, CFrame.new(0, 3.65, 0), gold, Enum.Material.Foil)
	-- Glowing equator band + a gem on top.
	b:neonCyl(0.28, R * 2 + 0.16, CFrame.new(0, 2.65, 0) * CFrame.Angles(0, 0, math.rad(90)), C(255, 240, 160))
	b:box(Vector3.new(0.6, 0.6, 0.6), CFrame.new(0, 5, 0) * CFrame.Angles(math.rad(45), 0, math.rad(45)), cyan, Enum.Material.Glass, { Reflectance = 0.3 })
	b:neon(Vector3.new(0.2, 0.5, 0.2), CFrame.new(0, 4.75, 0), cyan)
	-- Three diamonds hovering round it.
	for i = 0, 2 do
		local a = i / 3 * math.pi * 2 + 0.5
		b:box(Vector3.new(0.6, 0.85, 0.6), CFrame.new(math.cos(a) * 2.3, 2.4 + i * 0.35, math.sin(a) * 2.3) * CFrame.Angles(math.rad(45), a, math.rad(45)), cyan, Enum.Material.Glass, { Transparency = 0.15, Reflectance = 0.3 })
	end
	return b:finish(5.3, 4)
end

CrateModels.designs = designs

function CrateModels.build(capsuleId: string?): (Model, CrateInfo)
	local design = designs[capsuleId or ""] or designs.Standard
	return design()
end

return CrateModels
