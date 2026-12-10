-- Builds one template Model per pet into ReplicatedStorage.PetTemplates.
-- Clients clone these for the pets following every player (client/Pets/
-- PetFollow) and for the 3D icons in the UI (client/Pets/PetViewport), so
-- the server never moves a pet part and nothing replicates per frame.
--
-- Every template: PrimaryPart "Root" (anchored, invisible) at the model's
-- bottom centre, front facing -Z, all visible parts unanchored and Weld-ed
-- to Root (moving Root's CFrame moves the whole pet). Attributes: PetId,
-- Rarity, Float (hovering pets).
--
-- With PetConfig modelId set, the uploaded model replaces the procedural
-- one once InsertService:LoadAsset succeeds; until then (or on failure)
-- the chunky primitive version is used: a round mochi body with eyes,
-- blush and per-species ears, beaks, tails and drip, plus a rarity glow.

local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ZFight = require(game:GetService("ReplicatedStorage").Shared.ZFight)
local PetConfig = require(ReplicatedStorage.Shared.Config.PetConfig)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)

local PetModels = {}

local FOLDER_NAME = "PetTemplates"
local BASE_HEIGHT = 2 -- studs, before PetConfig.SIZE[rarity]

local C = Color3.fromRGB
local BLACK = C(25, 20, 30)
local WHITE = C(250, 250, 255)
local BLUSH = C(255, 140, 170)
local GOLD = C(255, 205, 60)

-- Body ellipsoid (unscaled): centre and radii.
local CENTER = Vector3.new(0, 0.95, 0)
local RADII = Vector3.new(1, 0.92, 0.95)

type Spec = {
	body: Color3,
	belly: Color3?,
	feet: Color3?,
	eyes: string?, -- "normal" | "blank" | "bulge" | "glow" | "none"
	blush: boolean?,
	mouth: boolean?,
	ears: string?, -- "round" | "pointy" | "floppy" | "tiny"
	earColor: Color3?,
	beak: Color3?,
	wideBeak: boolean?,
	snout: Color3?,
	tail: string?, -- "thin" | "ringed" | "curly" | "stub" | "cat" | "lion" | "flat"
	tailColor: Color3?,
	flippers: boolean?,
	float: boolean?,
	extras: { string }?,
}

local SPECS: { [string]: Spec } = {
	npc_penguin = { body = C(45, 50, 75), belly = WHITE, feet = C(255, 150, 40), eyes = "blank", beak = C(255, 160, 40), flippers = true, blush = true, extras = { "npcTag" } },
	delulu_duck = { body = C(255, 225, 70), feet = C(255, 140, 40), beak = C(255, 140, 40), wideBeak = true, blush = true, tail = "stub", extras = { "heart" } },
	ohio_frog = { body = C(110, 200, 90), belly = C(200, 240, 160), eyes = "bulge", mouth = true, blush = true, extras = { "cone" } },
	gym_rat = { body = C(160, 160, 175), belly = C(215, 215, 225), ears = "round", earColor = C(255, 170, 190), snout = C(215, 215, 225), tail = "thin", tailColor = C(255, 170, 190), blush = true, extras = { "headband", "dumbbell" } },
	mewing_cat = { body = C(255, 160, 70), belly = C(255, 235, 210), ears = "pointy", earColor = C(255, 190, 200), tail = "cat", blush = true, mouth = true, extras = { "jawline" } },
	glazed_donut_dog = { body = C(230, 185, 130), belly = C(255, 240, 220), ears = "floppy", earColor = C(150, 100, 70), snout = C(255, 240, 220), tail = "stub", blush = true, extras = { "donut" } },
	rizz_raccoon = { body = C(140, 140, 150), belly = C(220, 220, 225), ears = "pointy", earColor = C(60, 55, 65), snout = C(230, 230, 235), tail = "ringed", blush = true, extras = { "mask", "chain", "rose" } },
	goated_goat = { body = C(245, 242, 235), feet = C(120, 95, 80), ears = "floppy", earColor = C(230, 215, 200), snout = C(255, 220, 220), blush = true, tail = "stub", extras = { "horns", "beard", "chain" } },
	sigma_seal = { body = C(120, 140, 165), belly = C(190, 205, 220), flippers = true, snout = C(190, 205, 220), eyes = "none", tail = "flat", extras = { "shades", "whiskers" } },
	aura_axolotl = { body = C(255, 160, 200), belly = C(255, 210, 230), blush = true, mouth = true, tail = "flat", float = true, extras = { "gills", "halo" } },
	chad_capybara = { body = C(165, 115, 75), belly = C(195, 150, 105), ears = "tiny", earColor = C(120, 80, 55), snout = C(120, 80, 55), blush = true, extras = { "orange", "chain", "shades" } },
	final_boss_pug = { body = C(225, 195, 150), ears = "floppy", earColor = BLACK, snout = C(55, 45, 50), eyes = "glow", tail = "curly", extras = { "cape", "devilHorns" } },
	mogfather_lion = { body = C(255, 200, 80), belly = C(255, 235, 170), ears = "round", earColor = C(200, 120, 40), snout = C(255, 235, 170), tail = "lion", tailColor = C(190, 100, 30), extras = { "mane", "crown", "shades", "chain" } },
}

--------------------------------------------------------------------------
-- Part helpers (unscaled, model space; Root sits at the origin)
--------------------------------------------------------------------------

type Ctx = { model: Model, parts: { BasePart } }

local function newPart(ctx: Ctx, className: string, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material?): BasePart
	local p = Instance.new(className) :: BasePart
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Anchored = false
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Massless = true
	p.CastShadow = false
	p.Parent = ctx.model
	table.insert(ctx.parts, p)
	return p
end

-- Ellipsoid: a Part with a Sphere SpecialMesh fills its (non-uniform) size.
local function blob(ctx: Ctx, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material?): BasePart
	local p = newPart(ctx, "Part", name, size, cframe, color, material)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	return p
end

local function block(ctx: Ctx, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material?): BasePart
	return newPart(ctx, "Part", name, size, cframe, color, material)
end

-- Vertical disc / short column (cylinder axis turned to world Y).
local function disc(ctx: Ctx, name: string, height: number, diameter: number, cframe: CFrame, color: Color3, material: Enum.Material?): BasePart
	local p = newPart(ctx, "Part", name, Vector3.new(height, diameter, diameter), cframe * CFrame.Angles(0, 0, math.rad(90)), color, material)
	;(p :: Part).Shape = Enum.PartType.Cylinder
	return p
end

-- Cylinder rod from a to b.
local function rod(ctx: Ctx, name: string, a: Vector3, b: Vector3, thickness: number, color: Color3, material: Enum.Material?): BasePart
	local length = (b - a).Magnitude
	local p = newPart(ctx, "Part", name, Vector3.new(length, thickness, thickness), CFrame.lookAt((a + b) / 2, b) * CFrame.Angles(0, math.rad(90), 0), color, material)
	;(p :: Part).Shape = Enum.PartType.Cylinder
	return p
end

-- A point on the body surface: az = degrees right of front (-Z), el =
-- degrees up. lift pushes it outward. The CFrame's -Z faces outward.
local function surf(az: number, el: number, lift: number?): CFrame
	local a, e = math.rad(az), math.rad(el)
	local d = Vector3.new(math.sin(a) * math.cos(e), math.sin(e), -math.cos(a) * math.cos(e))
	local p = CENTER + d * RADII + d * (lift or 0)
	return CFrame.lookAt(p, p + d)
end

local function darker(color: Color3, amount: number): Color3
	return color:Lerp(Color3.new(0, 0, 0), amount)
end

--------------------------------------------------------------------------
-- Features
--------------------------------------------------------------------------

local function addEyes(ctx: Ctx, spec: Spec)
	local style = spec.eyes or "normal"
	if style == "none" then
		return
	end
	for _, side in { -1, 1 } do
		if style == "bulge" then
			local base = CFrame.new(side * 0.42, 1.78, -0.25)
			blob(ctx, "EyeBall", Vector3.new(0.62, 0.62, 0.62), base, WHITE)
			blob(ctx, "Pupil", Vector3.new(0.3, 0.34, 0.16), base * CFrame.new(0, 0, -0.27), BLACK)
			blob(ctx, "Shine", Vector3.new(0.1, 0.1, 0.06), base * CFrame.new(side * -0.06, 0.08, -0.35), WHITE)
		elseif style == "glow" then
			local cf = surf(side * 24, 14, 0.02)
			local eye = blob(ctx, "Eye", Vector3.new(0.36, 0.24, 0.14), cf * CFrame.Angles(0, 0, math.rad(side * -18)), C(255, 40, 40), Enum.Material.Neon)
			local light = Instance.new("PointLight")
			light.Color = C(255, 40, 40)
			light.Range = 4
			light.Brightness = 1.5
			light.Parent = eye
		elseif style == "blank" then
			blob(ctx, "Eye", Vector3.new(0.18, 0.2, 0.1), surf(side * 22, 14, 0.01), BLACK)
		else
			local cf = surf(side * 24, 14, 0.01)
			blob(ctx, "Eye", Vector3.new(0.3, 0.42, 0.16), cf, BLACK)
			blob(ctx, "Shine", Vector3.new(0.12, 0.12, 0.06), cf * CFrame.new(side * -0.05, 0.09, -0.06), WHITE)
		end
	end
end

local function addFace(ctx: Ctx, spec: Spec)
	if spec.belly then
		blob(ctx, "Belly", Vector3.new(1.35, 1.15, 0.5), surf(0, -18, -0.2), spec.belly)
	end
	addEyes(ctx, spec)
	if spec.blush then
		for _, side in { -1, 1 } do
			blob(ctx, "Blush", Vector3.new(0.3, 0.14, 0.08), surf(side * 46, -2, 0.01), BLUSH, Enum.Material.SmoothPlastic)
		end
	end
	if spec.beak then
		local size = if spec.wideBeak then Vector3.new(0.72, 0.2, 0.55) else Vector3.new(0.42, 0.24, 0.42)
		blob(ctx, "Beak", size, surf(0, 0, -0.06), spec.beak)
	end
	if spec.snout then
		local snout = surf(0, -6, -0.1)
		blob(ctx, "Snout", Vector3.new(0.72, 0.44, 0.42), snout, spec.snout)
		blob(ctx, "Nose", Vector3.new(0.24, 0.14, 0.12), surf(0, 3, 0.08), BLACK)
	end
	if spec.mouth then
		blob(ctx, "Mouth", Vector3.new(0.24, 0.08, 0.06), surf(0, -10, 0.01), BLACK)
	end
	-- Little feet.
	local feet = spec.feet or darker(spec.body, 0.12)
	for _, side in { -1, 1 } do
		blob(ctx, "Foot", Vector3.new(0.52, 0.3, 0.62), CFrame.new(side * 0.46, 0.13, -0.32), feet)
	end
end

-- Triangular ear from two back-to-back wedges, tilted outward.
local function pointyEar(ctx: Ctx, base: CFrame, color: Color3, inner: Color3)
	local h, d, t = 0.62, 0.62, 0.16
	for _, flip in { 0, 180 } do
		local cf = base * CFrame.new(0, h / 2, 0) * CFrame.Angles(0, math.rad(90 + flip), 0) * CFrame.new(0, 0, -d / 4)
		newPart(ctx, "WedgePart", "Ear", Vector3.new(t, h, d / 2), cf, color)
	end
	for _, flip in { 0, 180 } do
		local cf = base * CFrame.new(0, h * 0.4, -0.06) * CFrame.Angles(0, math.rad(90 + flip), 0) * CFrame.new(0, 0, -d / 8)
		newPart(ctx, "WedgePart", "EarInner", Vector3.new(0.05, h * 0.55, d / 4), cf, inner)
	end
end

local function addEars(ctx: Ctx, spec: Spec)
	local style = spec.ears
	if not style then
		return
	end
	local earColor = spec.earColor or darker(spec.body, 0.2)
	for _, side in { -1, 1 } do
		if style == "round" then
			local cf = CFrame.new(side * 0.58, 1.68, 0.05) * CFrame.Angles(0, 0, math.rad(side * -20))
			blob(ctx, "Ear", Vector3.new(0.62, 0.62, 0.22), cf, darker(spec.body, 0.08))
			blob(ctx, "EarInner", Vector3.new(0.4, 0.4, 0.1), cf * CFrame.new(0, 0, -0.08), earColor)
		elseif style == "pointy" then
			pointyEar(ctx, CFrame.new(side * 0.5, 1.5, 0.05) * CFrame.Angles(0, 0, math.rad(side * -18)), spec.body, earColor)
		elseif style == "floppy" then
			blob(ctx, "Ear", Vector3.new(0.32, 0.78, 0.5), CFrame.new(side * 0.95, 1.3, 0.05) * CFrame.Angles(0, 0, math.rad(side * 28)), earColor)
		elseif style == "tiny" then
			blob(ctx, "Ear", Vector3.new(0.3, 0.26, 0.2), CFrame.new(side * 0.5, 1.8, 0.12), earColor)
		end
	end
end

local function addTail(ctx: Ctx, spec: Spec)
	local style = spec.tail
	local color = spec.tailColor or darker(spec.body, 0.1)
	if style == "thin" then
		rod(ctx, "Tail", Vector3.new(0, 0.45, 0.85), Vector3.new(0.15, 0.75, 1.75), 0.12, color)
		rod(ctx, "Tail", Vector3.new(0.15, 0.75, 1.75), Vector3.new(0.35, 1.35, 1.95), 0.11, color)
	elseif style == "ringed" then
		for i = 0, 4 do
			local t = i / 4
			local pos = Vector3.new(0, 0.5 + t * 1.1, 0.95 + math.sin(t * math.pi * 0.8) * 0.6)
			blob(ctx, "Tail", Vector3.new(0.5, 0.42, 0.5) * (1 - t * 0.2), CFrame.new(pos), if i % 2 == 0 then C(60, 55, 65) else C(200, 200, 205))
		end
	elseif style == "curly" then
		blob(ctx, "Tail", Vector3.new(0.42, 0.42, 0.42), CFrame.new(0, 1.15, 0.95), color)
	elseif style == "stub" then
		blob(ctx, "Tail", Vector3.new(0.4, 0.34, 0.34), CFrame.new(0, 0.75, 0.98), color)
	elseif style == "cat" then
		rod(ctx, "Tail", Vector3.new(0, 0.4, 0.85), Vector3.new(0.25, 1.25, 1.35), 0.2, color)
		blob(ctx, "TailTip", Vector3.new(0.26, 0.26, 0.26), CFrame.new(0.27, 1.32, 1.37), darker(color, 0.1))
	elseif style == "lion" then
		rod(ctx, "Tail", Vector3.new(0, 0.45, 0.85), Vector3.new(0.3, 1.2, 1.5), 0.14, spec.body)
		blob(ctx, "TailTuft", Vector3.new(0.38, 0.38, 0.38), CFrame.new(0.32, 1.27, 1.53), color)
	elseif style == "flat" then
		blob(ctx, "Tail", Vector3.new(0.22, 0.62, 1.0), CFrame.new(0, 0.55, 1.15) * CFrame.Angles(math.rad(-20), 0, 0), darker(spec.body, 0.06))
	end
end

local function addFlippers(ctx: Ctx, spec: Spec)
	if not spec.flippers then
		return
	end
	for _, side in { -1, 1 } do
		blob(ctx, "Flipper", Vector3.new(0.24, 0.72, 0.45), CFrame.new(side * 1.0, 0.72, -0.05) * CFrame.Angles(0, 0, math.rad(side * 32)), darker(spec.body, 0.1))
	end
end

local EXTRAS: { [string]: (Ctx, Spec) -> () } = {}

EXTRAS.npcTag = function(ctx)
	-- The NPC's one line of dialogue.
	local anchor = block(ctx, "NpcTag", Vector3.new(0.1, 0.1, 0.1), CFrame.new(0, 2.3, 0), WHITE)
	anchor.Transparency = 1
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromScale(1.6, 0.8)
	gui.LightInfluence = 0
	gui.MaxDistance = 60
	gui.Parent = anchor
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Text = "hi"
	label.TextScaled = true
	label.Font = Enum.Font.FredokaOne
	label.TextColor3 = WHITE
	label.TextStrokeTransparency = 0
	label.Parent = gui
end

EXTRAS.heart = function(ctx)
	local base = CFrame.new(0, 2.35, 0)
	local pink = C(255, 90, 150)
	blob(ctx, "Heart", Vector3.new(0.34, 0.34, 0.2), base * CFrame.new(-0.13, 0.08, 0), pink, Enum.Material.Neon)
	blob(ctx, "Heart", Vector3.new(0.34, 0.34, 0.2), base * CFrame.new(0.13, 0.08, 0), pink, Enum.Material.Neon)
	block(ctx, "Heart", Vector3.new(0.3, 0.3, 0.16), base * CFrame.new(0, -0.06, 0) * CFrame.Angles(0, 0, math.rad(45)), pink, Enum.Material.Neon)
end

EXTRAS.cone = function(ctx)
	local orange = C(255, 120, 30)
	block(ctx, "ConeBase", Vector3.new(0.7, 0.08, 0.7), CFrame.new(0.15, 1.83, 0.15) * CFrame.Angles(0, 0, math.rad(-10)), orange)
	local tilt = CFrame.new(0.15, 1.83, 0.15) * CFrame.Angles(0, 0, math.rad(-10))
	disc(ctx, "Cone", 0.18, 0.5, tilt * CFrame.new(0, 0.13, 0), orange)
	disc(ctx, "ConeStripe", 0.12, 0.38, tilt * CFrame.new(0, 0.28, 0), WHITE)
	disc(ctx, "Cone", 0.16, 0.26, tilt * CFrame.new(0, 0.42, 0), orange)
	disc(ctx, "Cone", 0.12, 0.14, tilt * CFrame.new(0, 0.56, 0), orange)
end

EXTRAS.headband = function(ctx)
	disc(ctx, "Headband", 0.22, 1.8, CFrame.new(0, 1.42, 0), C(230, 40, 50))
	disc(ctx, "HeadbandStripe", 0.06, 1.82, CFrame.new(0, 1.42, 0), WHITE)
	block(ctx, "HeadbandTie", Vector3.new(0.12, 0.16, 0.5), CFrame.new(0.2, 1.38, 0.98) * CFrame.Angles(math.rad(30), math.rad(20), 0), C(230, 40, 50))
	block(ctx, "HeadbandTie", Vector3.new(0.12, 0.16, 0.45), CFrame.new(-0.15, 1.3, 0.98) * CFrame.Angles(math.rad(50), math.rad(-25), 0), C(230, 40, 50))
end

EXTRAS.dumbbell = function(ctx)
	local a, b = Vector3.new(1.0, 0.75, -0.45), Vector3.new(1.0, 0.75, 0.25)
	rod(ctx, "DumbbellBar", a, b, 0.1, C(170, 170, 180), Enum.Material.Metal)
	for _, p in { a, b } do
		local cf = CFrame.lookAt(p, p + (b - a)) * CFrame.Angles(0, math.rad(90), 0)
		local plate = newPart(ctx, "Part", "DumbbellPlate", Vector3.new(0.14, 0.42, 0.42), cf, C(40, 40, 50), Enum.Material.Metal)
		;(plate :: Part).Shape = Enum.PartType.Cylinder
	end
end

EXTRAS.jawline = function(ctx, spec)
	-- Mewing pays off: a chiselled jaw.
	block(ctx, "Jaw", Vector3.new(0.9, 0.12, 0.3), surf(0, -26, -0.08), darker(spec.body, 0.1))
	for _, side in { -1, 1 } do
		block(ctx, "Whisker", Vector3.new(0.5, 0.035, 0.035), surf(side * 34, -6, 0.02) * CFrame.Angles(0, 0, math.rad(side * 8)), BLACK)
	end
end

EXTRAS.whiskers = function(ctx)
	for _, side in { -1, 1 } do
		for i = -1, 1 do
			block(ctx, "Whisker", Vector3.new(0.55, 0.03, 0.03), surf(side * 22, -8 + i * 4, 0.02) * CFrame.new(side * 0.3, 0, 0) * CFrame.Angles(0, 0, math.rad(i * side * 10)), C(240, 240, 245))
		end
	end
end

EXTRAS.donut = function(ctx)
	local top = CFrame.new(0, 1.88, 0.05) * CFrame.Angles(math.rad(-12), 0, math.rad(8))
	disc(ctx, "DonutDough", 0.3, 1.05, top, C(220, 160, 90))
	disc(ctx, "DonutGlaze", 0.12, 0.98, top * CFrame.new(0, 0.12, 0), C(255, 120, 190))
	disc(ctx, "DonutHole", 0.36, 0.34, top * CFrame.new(0, 0.02, 0), C(150, 100, 60))
	local sprinkleColors = { C(80, 200, 255), C(255, 240, 80), WHITE, C(120, 255, 140), C(190, 120, 255), C(255, 90, 90) }
	for i, color in sprinkleColors do
		local a = math.rad(i * 60 + 15)
		block(ctx, "Sprinkle", Vector3.new(0.14, 0.05, 0.05), top * CFrame.new(math.cos(a) * 0.34, 0.19, math.sin(a) * 0.34) * CFrame.Angles(0, a * 2, 0), color, Enum.Material.Neon)
	end
end

EXTRAS.mask = function(ctx)
	blob(ctx, "Mask", Vector3.new(1.3, 0.42, 0.34), surf(0, 14, -0.15), C(55, 50, 60))
end

EXTRAS.chain = function(ctx)
	for i = -4, 4 do
		blob(ctx, "Chain", Vector3.new(0.17, 0.17, 0.17), surf(i * 15, -30 + math.abs(i) * 2.5, 0.03), GOLD, Enum.Material.Metal)
	end
	local pendant = block(ctx, "Pendant", Vector3.new(0.3, 0.3, 0.08), surf(0, -40, 0.06), GOLD, Enum.Material.Metal)
	pendant.Reflectance = 0.2
end

EXTRAS.rose = function(ctx)
	rod(ctx, "RoseStem", Vector3.new(0.35, 0.62, -0.95), Vector3.new(0.7, 1.0, -0.9), 0.06, C(60, 150, 60))
	blob(ctx, "Rose", Vector3.new(0.26, 0.26, 0.26), CFrame.new(0.72, 1.04, -0.9), C(230, 30, 60))
end

EXTRAS.horns = function(ctx)
	local tan = C(200, 170, 120)
	for _, side in { -1, 1 } do
		rod(ctx, "Horn", Vector3.new(side * 0.35, 1.65, 0.1), Vector3.new(side * 0.62, 2.2, 0.35), 0.2, tan)
		rod(ctx, "Horn", Vector3.new(side * 0.62, 2.2, 0.35), Vector3.new(side * 0.78, 2.3, 0.7), 0.15, darker(tan, 0.1))
	end
end

EXTRAS.beard = function(ctx)
	blob(ctx, "Beard", Vector3.new(0.32, 0.5, 0.28), surf(0, -32, 0.02) * CFrame.new(0, -0.15, 0), C(235, 230, 220))
end

EXTRAS.shades = function(ctx)
	local lens = C(15, 15, 20)
	for _, side in { -1, 1 } do
		local cf = surf(side * 23, 15, 0.09)
		local glass = block(ctx, "Shades", Vector3.new(0.5, 0.3, 0.08), cf, lens, Enum.Material.SmoothPlastic)
		glass.Reflectance = 0.25
		block(ctx, "ShadesArm", Vector3.new(0.06, 0.06, 0.7), CFrame.new(surf(side * 50, 16, 0.03).Position + Vector3.new(0, 0, 0.12)), lens)
	end
	block(ctx, "ShadesBridge", Vector3.new(0.32, 0.07, 0.06), surf(0, 18, 0.1), lens)
end

EXTRAS.gills = function(ctx)
	local frill = C(240, 70, 140)
	for _, side in { -1, 1 } do
		for i = -1, 1 do
			blob(ctx, "Gill", Vector3.new(0.18, 0.62, 0.22), CFrame.new(side * 0.98, 1.3 + i * 0.25, 0.05) * CFrame.Angles(0, 0, math.rad(side * (-45 - i * 25))) * CFrame.new(0, 0.25, 0), frill, Enum.Material.Neon)
		end
	end
end

EXTRAS.halo = function(ctx)
	local ring = disc(ctx, "Halo", 0.06, 1.2, CFrame.new(0, 2.25, 0), C(190, 130, 255), Enum.Material.Neon)
	ring.Transparency = 0.15
	local inner = disc(ctx, "HaloInner", 0.08, 0.9, CFrame.new(0, 2.25, 0), C(190, 130, 255), Enum.Material.Neon)
	inner.Transparency = 0.85
end

EXTRAS.orange = function(ctx)
	blob(ctx, "Orange", Vector3.new(0.6, 0.55, 0.6), CFrame.new(0, 2.05, 0.05), C(255, 150, 30))
	blob(ctx, "Leaf", Vector3.new(0.26, 0.06, 0.14), CFrame.new(0.08, 2.35, 0.05) * CFrame.Angles(0, 0, math.rad(20)), C(80, 180, 70))
end

EXTRAS.cape = function(ctx)
	local red = C(200, 20, 40)
	block(ctx, "Cape", Vector3.new(1.5, 1.35, 0.08), CFrame.new(0, 0.85, 1.02) * CFrame.Angles(math.rad(-14), 0, 0), red, Enum.Material.Fabric)
	block(ctx, "CapeLining", Vector3.new(1.4, 1.25, 0.04), CFrame.new(0, 0.86, 0.97) * CFrame.Angles(math.rad(-14), 0, 0), C(40, 10, 20), Enum.Material.Fabric)
	disc(ctx, "Collar", 0.2, 1.75, CFrame.new(0, 0.45, 0), C(40, 35, 45))
	for i = -2, 2 do
		block(ctx, "Spike", Vector3.new(0.12, 0.12, 0.12), surf(i * 30, -33, 0.05) * CFrame.Angles(math.rad(45), 0, math.rad(45)), C(220, 220, 230), Enum.Material.Metal)
	end
end

EXTRAS.devilHorns = function(ctx)
	for _, side in { -1, 1 } do
		rod(ctx, "Horn", Vector3.new(side * 0.4, 1.62, -0.1), Vector3.new(side * 0.55, 2.05, -0.15), 0.18, C(120, 20, 30))
		blob(ctx, "HornTip", Vector3.new(0.12, 0.2, 0.12), CFrame.new(side * 0.57, 2.12, -0.16), C(90, 10, 20))
	end
end

EXTRAS.mane = function(ctx)
	local mane = C(210, 110, 30)
	for i = 0, 13 do
		local a = (i / 14) * math.pi * 2
		local pos = Vector3.new(math.cos(a) * 1.0, 0.95 + math.sin(a) * 0.88, 0.25)
		blob(ctx, "Mane", Vector3.new(0.68, 0.68, 0.6), CFrame.new(pos), if i % 2 == 0 then mane else darker(mane, 0.12))
	end
end

EXTRAS.crown = function(ctx)
	local base = CFrame.new(0, 1.92, 0.05)
	local band = disc(ctx, "Crown", 0.32, 0.95, base, GOLD, Enum.Material.Metal)
	band.Reflectance = 0.25
	for i = 0, 4 do
		local a = math.rad(i * 72 - 90)
		block(ctx, "CrownSpike", Vector3.new(0.16, 0.3, 0.16), base * CFrame.new(math.cos(a) * 0.4, 0.26, math.sin(a) * 0.4) * CFrame.Angles(0, 0, math.rad(45)), GOLD, Enum.Material.Metal)
	end
	blob(ctx, "CrownGem", Vector3.new(0.2, 0.2, 0.1), base * CFrame.new(0, 0.02, -0.47), C(255, 40, 80), Enum.Material.Neon)
end

-- Rare+ get a glowing ring underfoot; Epic+ also glow and sparkle.
local function addRarityFx(ctx: Ctx, rarity: string, body: BasePart, floating: boolean)
	local index = table.find(RarityConfig.order, rarity) or 1
	local info = RarityConfig[rarity]
	local color = if info then info.color else WHITE
	if index >= 3 then
		local ring = disc(ctx, "AuraRing", 0.06, 2.5, CFrame.new(0, if floating then -0.9 else 0.04, 0), color, Enum.Material.Neon)
		ring.Transparency = 0.45
	end
	if index >= 4 then
		local light = Instance.new("PointLight")
		light.Color = color
		light.Range = 7 + index
		light.Brightness = 1.2
		light.Parent = body
		local sparkles = Instance.new("ParticleEmitter")
		sparkles.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		sparkles.Color = ColorSequence.new(color)
		sparkles.LightEmission = 1
		sparkles.Rate = 2 + index
		sparkles.Lifetime = NumberRange.new(0.8, 1.4)
		sparkles.Speed = NumberRange.new(0.5, 1.5)
		sparkles.SpreadAngle = Vector2.new(180, 180)
		sparkles.Size = NumberSequence.new(0.25, 0)
		sparkles.Parent = body
	end
	if rarity == "Secret" then
		local rainbow = Instance.new("ParticleEmitter")
		rainbow.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		rainbow.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, C(255, 80, 80)),
			ColorSequenceKeypoint.new(0.33, C(255, 230, 80)),
			ColorSequenceKeypoint.new(0.66, C(80, 220, 255)),
			ColorSequenceKeypoint.new(1, C(220, 90, 255)),
		})
		rainbow.LightEmission = 1
		rainbow.Rate = 6
		rainbow.Lifetime = NumberRange.new(1, 1.6)
		rainbow.Speed = NumberRange.new(1, 2)
		rainbow.SpreadAngle = Vector2.new(180, 180)
		rainbow.Size = NumberSequence.new(0.35, 0)
		rainbow.Parent = body
	end
end

--------------------------------------------------------------------------
-- Assembly
--------------------------------------------------------------------------

local function makeRoot(model: Model, k: number): BasePart
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = Vector3.new(1, 0.2, 1) * k
	root.CFrame = CFrame.new()
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanTouch = false
	root.CanQuery = false
	root.CastShadow = false
	root.Massless = true
	root.Parent = model
	model.PrimaryPart = root
	return root
end

local function weldAll(model: Model, root: BasePart)
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") and p ~= root then
			p.Anchored = false
			p.CanCollide = false
			p.CanTouch = false
			p.CanQuery = false
			p.Massless = true
			local weld = Instance.new("Weld")
			weld.Part0 = root
			weld.Part1 = p
			weld.C0 = root.CFrame:Inverse() * p.CFrame
			weld.Parent = p
		end
	end
end

local function tagModel(model: Model, def: PetConfig.PetDef, floating: boolean)
	model.Name = def.id
	model:SetAttribute("PetId", def.id)
	model:SetAttribute("Rarity", def.rarity)
	model:SetAttribute("Float", floating)
	model:SetAttribute("Height", BASE_HEIGHT * (PetConfig.SIZE[def.rarity] or 1))
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
end

local function buildProcedural(def: PetConfig.PetDef): Model
	local spec = SPECS[def.id] or { body = C(200, 200, 210), blush = true, mouth = true }
	local k = PetConfig.SIZE[def.rarity] or 1
	local model = Instance.new("Model")
	local ctx: Ctx = { model = model, parts = {} }

	local body = blob(ctx, "Body", RADII * 2, CFrame.new(CENTER), spec.body)
	addFace(ctx, spec)
	addEars(ctx, spec)
	addTail(ctx, spec)
	addFlippers(ctx, spec)
	for _, extra in spec.extras or {} do
		local fn = EXTRAS[extra]
		if fn then
			fn(ctx, spec)
		end
	end
	addRarityFx(ctx, def.rarity, body, spec.float == true)

	-- Scale everything about the origin (bottom centre).
	if k ~= 1 then
		for _, p in ctx.parts do
			p.Size *= k
			p.CFrame = CFrame.new(p.Position * k) * p.CFrame.Rotation
		end
	end

	-- Before welding: coplanar overlapping faces (ears, eyes, shine) flicker.
	ZFight.fix(model, 0.02) -- pet parts are tiny: a 0.1 nudge would show
	local root = makeRoot(model, k)
	weldAll(model, root)
	tagModel(model, def, spec.float == true)
	return model
end

-- Uploaded model (PetConfig modelId): fitted to the same height, Root at
-- the bounding-box bottom centre. nil when it can't be loaded.
local function buildFromAsset(def: PetConfig.PetDef): Model?
	local ok, container = pcall(InsertService.LoadAsset, InsertService, def.modelId)
	if not ok or not container then
		warn(("[PetModels] LoadAsset(%s) for %s failed: %s"):format(tostring(def.modelId), def.id, tostring(container)))
		return nil
	end
	local model = Instance.new("Model")
	for _, d in container:GetDescendants() do
		if d:IsA("Script") or d:IsA("LocalScript") or d:IsA("ModuleScript") then
			d:Destroy() -- pets are pure geometry
		end
	end
	for _, child in container:GetChildren() do
		child.Parent = model
	end
	container:Destroy()
	if not model:FindFirstChildWhichIsA("BasePart", true) then
		model:Destroy()
		return nil
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true -- while fitting
		elseif d:IsA("JointInstance") or d:IsA("WeldConstraint") then
			d:Destroy() -- re-welded to Root below
		end
	end
	local _, size = model:GetBoundingBox()
	local height = BASE_HEIGHT * (PetConfig.SIZE[def.rarity] or 1)
	model:ScaleTo(model:GetScale() * height / math.max(size.Y, 1e-3))
	local boxCFrame, extents = model:GetBoundingBox()
	local bottom = boxCFrame.Position - Vector3.new(0, extents.Y / 2, 0)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CFrame = CFrame.new(d.Position - bottom) * d.CFrame.Rotation
		end
	end
	local root = makeRoot(model, PetConfig.SIZE[def.rarity] or 1)
	weldAll(model, root)
	tagModel(model, def, false)
	return model
end

local folder: Folder

function PetModels.getFolder(): Folder
	return folder
end

function PetModels.build()
	local existing = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	for _, petId in PetConfig.order do
		local def = PetConfig.get(petId)
		if def then
			local ok, model = pcall(buildProcedural, def)
			if ok then
				model.Parent = folder
			else
				warn(("[PetModels] building %s failed: %s"):format(petId, tostring(model)))
			end
		end
	end
	folder.Parent = ReplicatedStorage

	-- Swap in uploaded models where configured (async; procedural stays on failure).
	for _, petId in PetConfig.order do
		local def = PetConfig.get(petId)
		if def and def.modelId and def.modelId > 0 then
			task.spawn(function()
				local model = buildFromAsset(def)
				if model then
					local old = folder:FindFirstChild(petId)
					model.Parent = folder
					if old and old ~= model then
						old:Destroy()
					end
				end
			end)
		end
	end
end

return PetModels
