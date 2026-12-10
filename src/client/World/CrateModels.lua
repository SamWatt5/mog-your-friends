-- Chunky voxel crates for the hatch cutscene (client/UI/CrateCutscene), one
-- per capsule type, built with shared/Voxel (cell 0.3 studs, greedy-merged
-- into <= 80 Parts each):
--   Standard (Chopped) -- beat-up cardboard box, flaps popped, light pouring out
--   Gym (Gym Rat)      -- steel gym crate, rubber corners, dumbbell badge
--   Sigma              -- obsidian chest, purple neon seams, sigil, crystals
--   Mogger             -- crimson royal chest, gold bands, crown on the lid
--   Premium            -- gold/glass capsule on a pedestal, diamonds orbiting
-- Client-only: the cutscene parents them under a local Workspace folder.
--
-- CrateModels.build(capsuleId) -> (Model, CrateInfo)
--   The model's pivot is the bottom-centre of the crate with -Z (Front) as
--   the face to point at the camera. Everything is Anchored, non-colliding
--   and non-queryable. `info.glow` lists the Neon trim parts the cutscene
--   recolours while charging; `info.light`/`info.sparkle` live on an
--   invisible core part at the crate's centre, as does `info.leak`: a soft
--   textured Beam of light spilling out of the lid (hidden at rest; the
--   cutscene fades it in as the crate charges). `info.unit` is the voxel
--   cell size (the cutscene shatters the crate into cubes of a few cells).
--
-- CrateModels.finish(model, opts) -> CrateInfo is shared with EggModels.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Voxel = require(ReplicatedStorage.Shared.Voxel)

local CrateModels = {}

export type CrateInfo = {
	height: number,
	width: number,
	unit: number,
	accent: Color3, -- the trim colour at rest
	glow: { BasePart }, -- Neon parts: recolour toward the rarity while charging
	cracks: { { part: BasePart, at: number } }?, -- eggs: light up at charge >= at
	core: BasePart, -- invisible, at the centre; holds the light + sparkles
	light: PointLight,
	sparkle: ParticleEmitter,
	leak: Beam,
}

local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"
local SOFT_GLOW = "rbxasset://textures/particles/explosion01_implosion_main.dds"

local U = 0.3 -- studs per cell
local C = Color3.fromRGB
local NEON = Enum.Material.Neon
local GLASS = Enum.Material.Glass

local function neon(color: Color3)
	return { color = color, material = NEON, jitter = 0, name = "Glow" }
end

-- Big text/emoji painted on an invisible holder part. Unlit unless `lit`.
local function decal(model: Model, size: Vector3, cf: CFrame, face: Enum.NormalId, text: string, color: Color3, opts: { [string]: any }?)
	opts = opts or {}
	local holder = Instance.new("Part")
	holder.Name = "Decal"
	holder.Size = size
	holder.CFrame = cf
	holder.Transparency = 1
	holder.Anchored = true
	holder.CanCollide = false
	holder.CastShadow = false
	holder.Parent = model
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = if opts.lit then 1 else 0
	gui.Brightness = opts.brightness or 1.5
	gui.Parent = holder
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
		stroke.Color = opts.strokeColor or C(11, 8, 18)
		stroke.Parent = label
	end
	return holder
end

-- Adds the core part (light, idle sparkles, light-leak beam) and collects the
-- info table. opts: height, width, accent, unit, leakY (studs above the
-- ground where the light leaks out; default the top), cracks.
function CrateModels.finish(model: Model, opts): CrateInfo
	local height, width = opts.height, opts.width
	local accent = opts.accent
	local glow = {}
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			if p.Name == "Glow" then
				p.CastShadow = false
				table.insert(glow, p)
			end
		end
	end

	local core = Instance.new("Part")
	core.Name = "Core"
	core.Anchored = true
	core.CanCollide = false
	core.CanQuery = false
	core.CanTouch = false
	core.CastShadow = false
	core.Transparency = 1
	-- The box-shaped sparkle emitter uses the core's surface: size it to the crate.
	core.Size = Vector3.new(width * 0.9, height * 0.9, width * 0.8)
	core.CFrame = CFrame.new(0, height * 0.5, 0)
	core.Parent = model

	local light = Instance.new("PointLight")
	light.Color = accent
	light.Brightness = 1.2
	light.Range = 10
	light.Shadows = false
	light.Parent = core

	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Name = "IdleSparkle"
	sparkle.Texture = SPARKLE
	sparkle.Color = ColorSequence.new(accent:Lerp(Color3.new(1, 1, 1), 0.4))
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

	-- Light leaking out: a camera-facing beam with a soft radial texture,
	-- centred on the seam so the brightest part sits there (the lower half is
	-- hidden inside the crate by the depth test).
	local leakY = (opts.leakY or height) - height * 0.5
	local a0 = Instance.new("Attachment")
	a0.Name = "LeakBottom"
	a0.Position = Vector3.new(0, leakY - 5, 0)
	a0.Parent = core
	local a1 = Instance.new("Attachment")
	a1.Name = "LeakTop"
	a1.Position = Vector3.new(0, leakY + 5, 0)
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
	leak.Color = ColorSequence.new(accent)
	leak.Transparency = NumberSequence.new(1)
	leak.Parent = core

	model.WorldPivot = CFrame.identity
	return {
		height = height,
		width = width,
		unit = opts.unit or U,
		accent = accent,
		glow = glow,
		cracks = opts.cracks,
		core = core,
		light = light,
		sparkle = sparkle,
		leak = leak,
	}
end

-- Builds grid `g` (cells x 0..w-1, z 0..d-1 for the body; front = z 0 / -Z)
-- centred on the origin's bottom centre.
local function buildGrid(g, name: string, w: number, d: number, palette, yMin: number?)
	return g:build({
		name = name,
		unit = U,
		origin = CFrame.new(-w * U / 2, -(yMin or 0) * U, -d * U / 2),
		palette = palette,
		collide = false,
		seed = #name,
	})
end

-- Chest-lid dome along X: layers above y0 narrowing in Z.
local function dome(g, x0: number, x1: number, y0: number, insets: { number }, d: number, key: string)
	for i, inset in insets do
		g:box(x0, y0 + i - 1, inset, x1, y0 + i - 1, d - 1 - inset, key)
	end
end

---------------------------------------------------------------- designs

local designs = {}

-- Chopped: a battered cardboard box, flaps popped open, light pouring out.
function designs.Standard(): (Model, CrateInfo)
	local accent = C(255, 236, 170)
	local W, H, D = 14, 12, 14
	local g = Voxel.grid()
	g:box(0, 0, 0, W - 1, H - 1, D - 1, "card")
	g:box(0, 0, 0, W - 1, 0, D - 1, "dark") -- scuffed bottom edge
	for _, x in { 0, W - 1 } do
		for _, z in { 0, D - 1 } do
			g:box(x, 1, z, x, H - 1, z, "dark") -- folded corner edges
		end
	end
	g:box(1, H - 1, 1, W - 2, H - 1, D - 2, "glow") -- light pouring out of the top
	-- Four flaps kicked open (stair-stepped slabs).
	for i = 0, 3 do
		g:box(0, H + i, -1 - i, W - 1, H + i, -1 - i, "card") -- front, flopped forward
		g:box(0, H + i, D + math.floor(i / 2), W - 1, H + i, D + math.floor(i / 2), "card") -- back, near upright
		g:box(-1 - math.floor(i * 0.7), H + i, 1, -1 - math.floor(i * 0.7), H + i, D - 2, "dark")
		g:box(W + i, H + math.floor(i / 2), 1, W + i, H + math.floor(i / 2), D - 2, "dark")
	end
	-- Packing tape down the front.
	g:box(6, 5, -1, 7, H - 1, -1, "tape")
	local model = buildGrid(g, "ChoppedCrate", W, D, {
		card = C(204, 150, 92),
		dark = C(150, 102, 58),
		tape = { color = C(238, 222, 170), reflectance = 0.1 },
		glow = neon(accent),
	})
	local w, h, d = W * U, H * U, D * U
	decal(model, Vector3.new(w - 0.6, h - 1.6, 0.02), CFrame.new(0, h * 0.42, -d / 2 - U - 0.02), Enum.NormalId.Front, "CHOPPED", C(40, 30, 30), {
		lit = true,
		size = UDim2.fromScale(0.95, 0.42),
		position = UDim2.fromScale(0.5, 0.75),
		rotation = -4,
		stroke = false,
	})
	decal(model, Vector3.new(1.6, 1.4, 0.02), CFrame.new(-1.1, h * 0.62, -d / 2 - 0.02), Enum.NormalId.Front, "😐", Color3.new(1, 1, 1), { lit = true, size = UDim2.fromScale(1, 1), stroke = false })
	decal(model, Vector3.new(0.02, 1.2, d - 0.8), CFrame.new(w / 2 + 0.02, h * 0.55, 0), Enum.NormalId.Right, "FRAGILE ⚠", C(210, 40, 40), { lit = true, size = UDim2.fromScale(0.95, 0.8), stroke = false })
	return model, CrateModels.finish(model, { height = h, width = w, accent = accent, unit = U })
end

-- Gym Rat: steel gym crate, rubber corners, glowing dumbbell badge.
function designs.Gym(): (Model, CrateInfo)
	local accent = C(90, 255, 120)
	local W, H, D = 15, 13, 13
	local g = Voxel.grid()
	g:box(0, 0, 0, W - 1, H - 1, D - 1, "steel")
	for _, y in { 2, H - 3 } do
		g:box(-1, y, -1, W, y, D, "strap")
	end
	g:box(-1, 7, -1, W, 7, D, "glow") -- lid seam
	g:box(-1, H, -1, W, H, D, "lid")
	for _, x in { -1, W - 2 } do
		for _, z in { -1, D - 2 } do
			g:box(x, 0, z, x + 2, H, z + 2, "rubber")
		end
	end
	-- Badge on the front: neon frame, dark plate, chunky dumbbell.
	for x = 3, 11 do
		for y = 3, 9 do
			local edge = x == 3 or x == 11 or y == 3 or y == 9
			g:set(x, y, -1, if edge then "glow" else "plate")
		end
	end
	g:box(5, 6, -2, 9, 6, -2, "chrome")
	for _, x in { 4, 10 } do
		g:box(x, 4, -2, x, 8, -2, "rubber")
	end
	for _, x in { 3, 11 } do
		g:box(x, 5, -2, x, 7, -2, "rubber")
	end
	-- Carry handles on the sides.
	for _, side in { { -1, -2 }, { W, W + 1 } } do
		g:box(side[2], H - 4, 4, side[2], H - 4, 8, "strap")
		g:set(side[1], H - 4, 4, "strap")
		g:set(side[1], H - 4, 8, "strap")
	end
	local model = buildGrid(g, "GymCrate", W, D, {
		steel = C(140, 150, 162),
		strap = C(52, 56, 66),
		lid = C(98, 106, 118),
		rubber = C(32, 34, 40),
		plate = C(26, 28, 34),
		chrome = C(225, 230, 240),
		glow = neon(accent),
	})
	local w, h, d = W * U, (H + 1) * U, D * U
	decal(model, Vector3.new(w - 2, 0.32, 0.02), CFrame.new(0, (H - 3 + 0.5) * U, -d / 2 - U - 0.02), Enum.NormalId.Front, "GYM RAT 💪", Color3.new(1, 1, 1), {
		size = UDim2.fromScale(1, 0.95),
		strokeThickness = 2,
	})
	return model, CrateModels.finish(model, { height = h, width = w, accent = accent, unit = U, leakY = 7.5 * U })
end

-- Sigma: obsidian chest with purple seams, a glowing sigil and crystals.
function designs.Sigma(): (Model, CrateInfo)
	local accent = C(135, 70, 255)
	local W, H, D = 16, 9, 11
	local g = Voxel.grid()
	g:box(0, 1, 0, W - 1, H - 1, D - 1, "obsidian")
	for _, x in { 0, W - 3 } do
		for _, z in { 0, D - 3 } do
			g:box(x, 0, z, x + 2, 0, z + 2, "feet")
		end
	end
	for _, x in { 0, W - 1 } do
		for _, z in { 0, D - 1 } do
			g:box(x, 1, z, x, H - 1, z, "glow")
		end
	end
	g:box(-1, H, -1, W, H, D, "glow") -- lid seam
	dome(g, 0, W - 1, H + 1, { 0, 0, 1, 2, 4 }, D, "lid")
	for _, x in { 0, W - 1 } do
		dome(g, x, x, H + 1, { 0, 0, 1, 2, 4 }, D, "trim")
	end
	-- Sigil: neon diamond outline round a dark glass plate, on the front.
	for x = 2, W - 3 do
		for y = 1, H - 1 do
			local dist = math.abs(x - 7.5) + math.abs(y - 4.5)
			if dist < 3 then
				g:set(x, y, -1, "plate")
			elseif dist < 4 then
				g:set(x, y, -1, "glow")
			end
		end
	end
	-- Crystals breaking out of the lid.
	for _, c in { { 3, 5, 3 }, { 8, 4, 5 }, { 12, 6, 2 } } do
		local x, z, h = c[1], c[2], c[3]
		g:box(x, H + 5, z, x + 1, H + 4 + h, z + 1, "crystal")
		g:set(x, H + 5 + h, z, "crystal")
	end
	local model = buildGrid(g, "SigmaChest", W, D, {
		obsidian = C(30, 22, 44),
		feet = C(14, 10, 22),
		lid = C(44, 30, 66),
		trim = C(18, 12, 28),
		plate = { color = C(12, 8, 20), reflectance = 0.2 },
		crystal = { color = C(160, 95, 255), material = GLASS, transparency = 0.12, reflectance = 0.2 },
		glow = neon(accent),
	})
	local d = D * U
	decal(model, Vector3.new(1.4, 1.4, 0.02), CFrame.new(0, 5 * U, -d / 2 - U - 0.02), Enum.NormalId.Front, "🗿", Color3.new(1, 1, 1), {
		size = UDim2.fromScale(0.85, 0.85),
		stroke = false,
		brightness = 2.5,
	})
	return model, CrateModels.finish(model, { height = (H + 6) * U, width = W * U, accent = accent, unit = U, leakY = (H + 0.5) * U })
end

-- Mogger: crimson royal chest, gold bands, crown on top, pink gems.
function designs.Mogger(): (Model, CrateInfo)
	local accent = C(255, 90, 210)
	local W, H, D = 17, 9, 12
	local g = Voxel.grid()
	g:box(0, 1, 0, W - 1, H - 1, D - 1, "crimson")
	g:box(-1, 0, -1, W, 0, D, "gold")
	g:box(-1, H, -1, W, H, D, "glow") -- lid seam
	local insets = { 0, 0, 1, 2, 4 }
	dome(g, 0, W - 1, H + 1, insets, D, "crimson")
	for _, x in { 0, 4, W - 5, W - 1 } do
		g:box(x, 1, -1, x, H - 1, D, "gold")
		for i, inset in insets do
			g:box(x, H + i, inset - 1, x, H + i, D - inset, "gold")
		end
	end
	-- Lock plate + keyhole, pink gem studs.
	g:box(7, 4, -1, 9, H - 1, -1, "gold")
	g:box(8, 5, -1, 8, 6, -1, "outline")
	for _, x in { 2, W - 3 } do
		g:box(x, 4, -1, x, 5, -1, "glow")
	end
	-- Crown on the lid.
	local top = H + #insets + 1
	for y = top, top + 1 do
		for x = 5, 11 do
			for z = 3, 8 do
				if x == 5 or x == 11 or z == 3 or z == 8 then
					g:set(x, y, z, if y == top then "glow" else "gold")
				end
			end
		end
	end
	for _, p in { { 5, 3 }, { 11, 3 }, { 5, 8 }, { 11, 8 }, { 8, 3 }, { 8, 8 } } do
		g:box(p[1], top + 2, p[2], p[1], top + 3, p[2], "gold")
		g:set(p[1], top + 4, p[2], "tip")
	end
	local model = buildGrid(g, "MoggerChest", W, D, {
		crimson = C(178, 22, 48),
		gold = { color = C(255, 198, 52), reflectance = 0.1 },
		outline = C(20, 12, 18),
		tip = { color = Color3.new(1, 1, 1), material = NEON, jitter = 0 },
		glow = neon(accent),
	})
	return model, CrateModels.finish(model, { height = (top + 5) * U, width = W * U, accent = accent, unit = U, leakY = (H + 0.5) * U })
end

-- Premium: a gold-topped crystal capsule on a gold pedestal, diamonds orbiting.
function designs.Premium(): (Model, CrateInfo)
	local accent = C(255, 205, 70)
	local g = Voxel.grid()
	local cx, cz = 7, 7 -- centre cell (odd-width discs)
	g:cylinder(cx, cz, 0, 0, 6, "gold")
	g:cylinder(cx, cz, 1, 1, 6.5, "cyanGlow")
	g:cylinder(cx, cz, 2, 2, 5, "marble")
	-- (Few distinct radii so the greedy merge keeps this under 80 parts.)
	g:cylinder(cx, cz, 3, 3, 3.2, "glass")
	g:cylinder(cx, cz, 4, 6, 4.6, "glass")
	g:box(cx - 1, 4, cz - 1, cx + 1, 6, cz + 1, "coreGlow") -- glowing core inside the glass
	g:cylinder(cx, cz, 7, 7, 5.3, "glow") -- equator band
	g:cylinder(cx, cz, 8, 10, 4.6, "gold")
	g:cylinder(cx, cz, 11, 11, 3.2, "gold")
	g:box(cx, 12, cz, cx, 12, cz, "cyanGlow")
	g:box(cx - 1, 14, cz, cx + 1, 14, cz, "gem")
	g:box(cx, 14, cz - 1, cx, 14, cz + 1, "gem")
	g:box(cx, 13, cz, cx, 15, cz, "gem")
	-- Three diamonds hovering round it.
	for i = 0, 2 do
		local a = i / 3 * math.pi * 2 + 0.5
		local x, z = cx + math.round(math.cos(a) * 9), cz + math.round(math.sin(a) * 9)
		local y = 6 + i
		g:box(x, y - 1, z, x, y + 1, z, "gem")
		g:set(x - 1, y, z, "gem")
		g:set(x + 1, y, z, "gem")
	end
	local model = g:build({
		name = "PremiumCapsule",
		unit = U,
		origin = CFrame.new(-(cx + 0.5) * U, 0, -(cz + 0.5) * U),
		collide = false,
		palette = {
			gold = { color = C(255, 200, 60), reflectance = 0.12 },
			marble = C(34, 30, 50),
			glass = { color = C(130, 230, 255), material = GLASS, transparency = 0.45, reflectance = 0.2, jitter = 0 },
			coreGlow = { color = C(200, 250, 255), material = NEON, jitter = 0 },
			cyanGlow = { color = C(120, 230, 255), material = NEON, jitter = 0 },
			gem = { color = C(120, 230, 255), material = GLASS, transparency = 0.1, reflectance = 0.3, jitter = 0 },
			glow = neon(C(255, 240, 160)),
		},
	})
	return model, CrateModels.finish(model, { height = 16 * U, width = 13 * U, accent = accent, unit = U, leakY = 7.5 * U })
end

CrateModels.designs = designs

function CrateModels.build(capsuleId: string?): (Model, CrateInfo)
	local design = designs[capsuleId or ""] or designs.Standard
	return design()
end

return CrateModels
