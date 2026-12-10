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
-- the procedural voxel version is used (shared/Voxel): a chibi big-head
-- creature on a 0.2-stud grid (x rarity size) with per-species ears,
-- snouts, beaks, tails and drip, greedy-merged into <= 60 parts, plus a
-- rarity glow.
--
-- Grid layout (cells, front is -Z): feet y=0, body y=1..3, head y=3..9
-- (x -5..5, z -4..3, face plane z=-4 spanning x -4..4, y 4..8), so a
-- Common pet's head top sits at 2 studs (BASE_HEIGHT). Accessories go
-- above y=9, in front of z=-4 or behind z=3.

local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ZFight = require(game:GetService("ReplicatedStorage").Shared.ZFight)
local Voxel = require(ReplicatedStorage.Shared.Voxel)
local PetConfig = require(ReplicatedStorage.Shared.Config.PetConfig)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)

local PetModels = {}

local FOLDER_NAME = "PetTemplates"
local BASE_HEIGHT = 2 -- studs, before PetConfig.SIZE[rarity]
local CELL = 0.2 -- studs per voxel at size 1

local C = Color3.fromRGB
local BLACK = C(25, 20, 30)
local WHITE = C(250, 250, 255)
local BLUSH = C(255, 140, 170)
local GOLD = C(255, 205, 60)
local NEON = Enum.Material.Neon
local METAL = Enum.Material.Metal

type Spec = {
	body: Color3,
	belly: Color3?,
	feet: Color3?,
	eyes: string?, -- "normal" | "blank" | "bulge" | "glow" | "ringed" | "none"
	blush: boolean?,
	mouth: boolean?,
	ears: string?, -- "round" | "pointy" | "floppy" | "tiny"
	earColor: Color3?,
	earFront: boolean?, -- ears sit at the head's front edge (lion: in front of the mane)
	beak: Color3?,
	wideBeak: boolean?,
	snout: Color3?,
	bigSnout: boolean?,
	facePatch: boolean?, -- belly colour also covers the face (penguin)
	longBody: boolean?, -- seal: body stretches back
	tail: string?, -- "thin" | "ringed" | "curly" | "stub" | "cat" | "lion" | "fin" | "fluke"
	tailColor: Color3?,
	flippers: boolean?,
	float: boolean?,
	extras: { string }?,
}

local SPECS: { [string]: Spec } = {
	npc_penguin = { body = C(45, 50, 75), belly = WHITE, facePatch = true, feet = C(255, 150, 40), eyes = "blank", beak = C(255, 160, 40), flippers = true, blush = true, extras = { "npcTag" } },
	delulu_duck = { body = C(255, 225, 70), feet = C(255, 140, 40), beak = C(255, 140, 40), wideBeak = true, blush = true, tail = "stub", extras = { "heart" } },
	ohio_frog = { body = C(110, 200, 90), belly = C(200, 240, 160), eyes = "bulge", mouth = true, blush = true, extras = { "cone" } },
	gym_rat = { body = C(160, 160, 175), belly = C(215, 215, 225), ears = "round", earColor = C(255, 170, 190), snout = C(215, 215, 225), tail = "thin", tailColor = C(255, 170, 190), blush = true, extras = { "headband", "dumbbell" } },
	mewing_cat = { body = C(255, 160, 70), belly = C(255, 235, 210), ears = "pointy", earColor = C(255, 190, 200), tail = "cat", blush = true, mouth = true, extras = { "tabby", "jawline" } },
	glazed_donut_dog = { body = C(230, 185, 130), belly = C(255, 240, 220), ears = "floppy", earColor = C(150, 100, 70), snout = C(255, 240, 220), tail = "stub", blush = true, extras = { "donut" } },
	rizz_raccoon = { body = C(140, 140, 150), belly = C(220, 220, 225), eyes = "ringed", ears = "pointy", earColor = C(60, 55, 65), snout = C(230, 230, 235), tail = "ringed", blush = true, extras = { "mask", "chain", "rose" } },
	goated_goat = { body = C(245, 242, 235), feet = C(120, 95, 80), ears = "floppy", earColor = C(230, 215, 200), snout = C(255, 220, 220), blush = true, tail = "stub", extras = { "horns", "beard", "chain" } },
	sigma_seal = { body = C(120, 140, 165), belly = C(190, 205, 220), flippers = true, longBody = true, snout = C(190, 205, 220), eyes = "none", tail = "fluke", extras = { "shades", "whiskers" } },
	aura_axolotl = { body = C(255, 160, 200), belly = C(255, 210, 230), blush = true, mouth = true, tail = "fin", float = true, extras = { "gills", "halo" } },
	chad_capybara = { body = C(165, 115, 75), belly = C(195, 150, 105), eyes = "none", ears = "tiny", earColor = C(120, 80, 55), snout = C(120, 80, 55), bigSnout = true, blush = true, extras = { "orange", "chain", "shades" } },
	final_boss_pug = { body = C(225, 195, 150), ears = "floppy", earColor = BLACK, snout = C(55, 45, 50), eyes = "glow", tail = "curly", extras = { "cape", "devilHorns" } },
	mogfather_lion = { body = C(255, 200, 80), belly = C(255, 235, 170), eyes = "none", ears = "round", earFront = true, earColor = C(200, 120, 40), snout = C(255, 235, 170), tail = "lion", tailColor = C(190, 100, 30), extras = { "mane", "crown", "shades", "chain" } },
}

--------------------------------------------------------------------------
-- Voxel helpers (cell space; x = 0 is the centre line, front is -Z)
--------------------------------------------------------------------------

type Grid = typeof(Voxel.grid())
type Ctx = { g: Grid, pal: { [string]: any }, spec: Spec }

local function darker(color: Color3, amount: number): Color3
	return color:Lerp(Color3.new(0, 0, 0), amount)
end

-- Box with all 12 edges bevelled by one cell: reads round, merges cheaply.
local function rbox(g: Grid, x0: number, y0: number, z0: number, x1: number, y1: number, z1: number, v: string)
	g:box(x0 + 1, y0, z0 + 1, x1 - 1, y1, z1 - 1, v)
	g:box(x0, y0 + 1, z0 + 1, x1, y1 - 1, z1 - 1, v)
	g:box(x0 + 1, y0 + 1, z0, x1 - 1, y1 - 1, z1, v)
end

-- Run fn for the left (-1) and right (+1) side.
local function sides(fn: (number) -> ())
	fn(-1)
	fn(1)
end

-- x range mirrored to one side: (s, a, b) -> s*a, s*b
local function sbox(g: Grid, s: number, xa: number, y0: number, z0: number, xb: number, y1: number, z1: number, v: string?)
	g:box(s * xa, y0, z0, s * xb, y1, z1, v)
end

--------------------------------------------------------------------------
-- Body + features
--------------------------------------------------------------------------

local FZ = -4 -- face plane

local function addBody(ctx: Ctx)
	local g, spec = ctx.g, ctx.spec
	ctx.pal.Body = spec.body
	ctx.pal.Foot = spec.feet or darker(spec.body, 0.15)
	-- Feet poke out in front of the body.
	sides(function(s)
		sbox(g, s, 1, 0, -3, 2, 0, -1, "Foot")
	end)
	if spec.longBody then
		rbox(g, -3, 1, -2, 3, 4, 6, "Body")
	else
		rbox(g, -3, 1, -2, 3, 3, 3, "Body")
	end
	rbox(g, -5, 3, -4, 5, 9, 3, "Body")
	if spec.belly then
		ctx.pal.Belly = spec.belly
		g:box(-2, 1, -2, 2, 2, -2, "Belly")
		if spec.facePatch then
			g:box(-3, 4, FZ, 3, 7, FZ, "Belly")
			g:box(-2, 8, FZ, 2, 8, FZ, "Belly")
		end
	end
end

local function addEyes(ctx: Ctx)
	local g, spec, pal = ctx.g, ctx.spec, ctx.pal
	local style = spec.eyes or "normal"
	if style == "none" then
		return
	end
	pal.Eye = BLACK
	pal.Shine = { color = WHITE, material = NEON, jitter = 0 }
	sides(function(s)
		if style == "bulge" then
			-- Frog: eyeballs on top of the head.
			pal.EyeBall = WHITE
			sbox(g, s, 2, 9, -4, 4, 11, -2, "EyeBall")
			g:clear(s * 4, 11, -4)
			g:clear(s * 4, 11, -2)
			sbox(g, s, 2, 9, -4, 3, 10, -4, "Eye")
			g:set(s * 2, 10, -4, "Shine")
		elseif style == "glow" then
			-- Angry red glare (slants down toward the nose).
			pal.Eye = { color = C(255, 40, 40), material = NEON, jitter = 0 }
			sbox(g, s, 2, 6, FZ, 3, 6, FZ, "Eye")
			g:set(s * 3, 7, FZ, "Eye")
			pal.Brow = BLACK
			g:set(s * 2, 7, FZ, "Brow")
			g:set(s * 3, 8, FZ, "Brow")
		elseif style == "blank" then
			g:box(s * 2, 6, FZ, s * 2, 7, FZ, "Eye")
		elseif style == "ringed" then
			-- White eyes so they read inside the raccoon mask.
			pal.EyeWhite = WHITE
			sbox(g, s, 2, 5, FZ, 3, 7, FZ, "EyeWhite")
			sbox(g, s, 2, 5, FZ, 2, 6, FZ, "Eye")
		else
			sbox(g, s, 2, 5, FZ, 3, 7, FZ, "Eye")
			g:set(s * 3, 7, FZ, "Shine")
		end
	end)
end

local function addFace(ctx: Ctx)
	local g, spec, pal = ctx.g, ctx.spec, ctx.pal
	addEyes(ctx)
	if spec.blush then
		pal.Blush = BLUSH
		sides(function(s)
			sbox(g, s, 3, 4, FZ, 4, 4, FZ, "Blush")
		end)
	end
	if spec.beak then
		pal.Beak = spec.beak
		if spec.wideBeak then
			g:box(-2, 4, -5, 2, 5, -5, "Beak")
			g:box(-2, 4, -7, 2, 4, -6, "Beak")
		else
			g:box(-1, 4, -5, 1, 5, -5, "Beak")
			g:box(-1, 4, -6, 1, 4, -6, "Beak")
		end
	end
	if spec.snout then
		pal.Snout = spec.snout
		pal.Nose = BLACK
		if spec.bigSnout then
			g:box(-3, 3, -6, 3, 5, -5, "Snout")
			g:set(-1, 5, -6, "Nose")
			g:set(1, 5, -6, "Nose")
		else
			g:box(-2, 4, -5, 2, 5, -5, "Snout")
			-- Little upside-down triangle nose.
			g:box(-1, 5, -5, 1, 5, -5, "Nose")
			g:set(0, 4, -5, "Nose")
		end
	elseif spec.mouth then
		pal.Mouth = BLACK
		g:set(-1, 5, FZ, "Mouth")
		g:set(0, 4, FZ, "Mouth")
		g:set(1, 5, FZ, "Mouth")
	end
end

local function addEars(ctx: Ctx)
	local g, spec, pal = ctx.g, ctx.spec, ctx.pal
	local style = spec.ears
	if not style then
		return
	end
	pal.Ear = darker(spec.body, 0.08)
	pal.EarInner = spec.earColor or darker(spec.body, 0.2)
	local z0 = if spec.earFront then -4 else 0
	sides(function(s)
		if style == "round" then
			-- Rounded plate with the inner ear standing one cell proud.
			sbox(g, s, 3, 10, z0 + 1, 5, 11, z0 + 1, "Ear")
			g:set(s * 4, 12, z0 + 1, "Ear")
			g:box(s * 4, 10, z0, s * 4, 11, z0, "EarInner")
		elseif style == "pointy" then
			sbox(g, s, 2, 10, z0, 4, 10, z0 + 1, "Ear")
			sbox(g, s, 3, 11, z0, 4, 11, z0 + 1, "Ear")
			sbox(g, s, 4, 12, z0, 4, 12, z0 + 1, "Ear")
			g:box(s * 3, 10, z0, s * 3, 11, z0, "EarInner")
		elseif style == "floppy" then
			pal.Ear = pal.EarInner
			sbox(g, s, 5, 9, -2, 6, 9, 0, "Ear")
			sbox(g, s, 6, 4, -2, 6, 8, 0, "Ear")
			g:clear(s * 6, 4, -2)
			g:clear(s * 6, 4, 0)
		elseif style == "tiny" then
			pal.Ear = pal.EarInner
			sbox(g, s, 3, 10, 0, 4, 10, 1, "Ear")
		end
	end)
end

local function addTail(ctx: Ctx)
	local g, spec, pal = ctx.g, ctx.spec, ctx.pal
	local style = spec.tail
	if not style then
		return
	end
	pal.Tail = spec.tailColor or darker(spec.body, 0.1)
	local function path(cells: { { number } }, key: string)
		for _, c in cells do
			g:set(c[1], c[2], c[3], key)
		end
	end
	if style == "thin" then
		path({ { 0, 2, 4 }, { 0, 2, 5 }, { 0, 3, 6 }, { 0, 4, 6 }, { 0, 5, 7 }, { 0, 6, 7 }, { 0, 7, 7 }, { 0, 8, 6 } }, "Tail")
	elseif style == "ringed" then
		pal.Tail = C(60, 55, 65)
		pal.TailLight = C(200, 200, 205)
		for i = 0, 3 do
			g:box(-1, 2 + 2 * i, 4 + i, 1, 3 + 2 * i, 5 + i, if i % 2 == 0 then "Tail" else "TailLight")
		end
	elseif style == "curly" then
		g:box(-1, 3, 4, 1, 5, 4, "Tail")
		pal.TailDark = darker(pal.Tail, 0.2)
		g:set(0, 4, 4, "TailDark")
		g:set(0, 6, 4, "Tail")
	elseif style == "stub" then
		g:box(-1, 2, 4, 1, 3, 4, "Tail")
		g:set(0, 3, 5, "Tail")
	elseif style == "cat" then
		path({ { 0, 2, 4 }, { 0, 2, 5 }, { 0, 3, 6 }, { 0, 4, 6 }, { 0, 5, 6 }, { 0, 6, 6 }, { 0, 7, 6 } }, "Tail")
		pal.TailTip = darker(pal.Tail, 0.2)
		g:box(0, 8, 5, 0, 8, 6, "TailTip")
	elseif style == "lion" then
		pal.Tail = spec.body
		pal.TailTuft = spec.tailColor or darker(spec.body, 0.3)
		path({ { 0, 1, 4 }, { 0, 1, 5 }, { 0, 2, 6 }, { 0, 3, 6 }, { 0, 4, 7 }, { 0, 5, 7 } }, "Tail")
		g:box(-1, 6, 7, 1, 7, 8, "TailTuft")
	elseif style == "fin" then
		-- Axolotl: tall flat fin.
		pal.Tail = darker(spec.body, 0.06)
		g:box(0, 1, 4, 0, 4, 7, "Tail")
		g:clear(0, 4, 7)
		g:clear(0, 1, 7)
	elseif style == "fluke" then
		-- Seal: flat flippers at the back of the long body.
		pal.Tail = darker(spec.body, 0.1)
		g:box(-1, 1, 7, 1, 2, 7, "Tail")
		g:box(-3, 1, 8, 3, 1, 9, "Tail")
		g:clear(0, 1, 9)
	end
end

local function addFlippers(ctx: Ctx)
	local g, spec, pal = ctx.g, ctx.spec, ctx.pal
	if not spec.flippers then
		return
	end
	pal.Flipper = darker(spec.body, 0.12)
	sides(function(s)
		sbox(g, s, 4, 2, -1, 4, 3, 1, "Flipper")
		sbox(g, s, 5, 1, -1, 5, 2, 1, "Flipper")
	end)
end

--------------------------------------------------------------------------
-- Extras (accessories)
--------------------------------------------------------------------------

local EXTRAS: { [string]: (Ctx) -> () } = {}

EXTRAS.heart = function(ctx)
	ctx.pal.Heart = C(255, 70, 140)
	ctx.pal.Shine = { color = WHITE, material = NEON, jitter = 0 }
	ctx.g:layers(11, {
		{ "..x.." },
		{ ".xxx." },
		{ "xxxxx" },
		{ ".x.x." },
	}, { x = "Heart" }, -2, 0)
	ctx.g:set(-1, 13, 0, "Shine")
end

EXTRAS.cone = function(ctx)
	local g, pal = ctx.g, ctx.pal
	pal.Cone = C(255, 120, 30)
	pal.ConeStripe = WHITE
	g:box(-2, 10, -1, 2, 10, 3, "Cone")
	g:box(-1, 11, 0, 1, 11, 2, "Cone")
	g:box(-1, 12, 0, 1, 12, 2, "ConeStripe")
	g:box(0, 13, 1, 0, 14, 1, "Cone")
end

EXTRAS.headband = function(ctx)
	local g, pal = ctx.g, ctx.pal
	pal.Headband = C(230, 40, 50)
	-- A ring one cell outside the head (corners stay so it reads as a band).
	for x = -5, 5 do
		g:set(x, 8, -5, "Headband")
		g:set(x, 8, 4, "Headband")
	end
	for z = -4, 3 do
		g:set(-6, 8, z, "Headband")
		g:set(6, 8, z, "Headband")
	end
	-- Tie ends flapping behind.
	g:box(1, 7, 5, 1, 8, 5, "Headband")
	g:box(2, 6, 6, 2, 7, 6, "Headband")
	g:box(-1, 7, 5, -1, 7, 6, "Headband")
end

EXTRAS.dumbbell = function(ctx)
	local g, pal = ctx.g, ctx.pal
	pal.DumbbellBar = { color = C(170, 170, 180), material = METAL }
	pal.DumbbellPlate = { color = C(40, 40, 50), material = METAL }
	g:set(4, 2, -1, "Body") -- little arm
	g:box(5, 2, -4, 5, 2, 2, "DumbbellBar")
	g:box(4, 1, -5, 6, 3, -4, "DumbbellPlate")
	g:box(4, 1, 2, 6, 3, 3, "DumbbellPlate")
end

EXTRAS.tabby = function(ctx)
	ctx.pal.Stripe = darker(ctx.spec.body, 0.25)
	for _, x in { -2, 0, 2 } do
		ctx.g:box(x, 9, -3, x, 9, 1, "Stripe")
	end
end

EXTRAS.jawline = function(ctx)
	-- Mewing pays off: a chiselled jaw ledge and whiskers.
	local g, pal = ctx.g, ctx.pal
	pal.Jaw = darker(ctx.spec.body, 0.18)
	g:box(-3, 3, -5, 3, 3, -4, "Jaw")
	g:box(-4, 3, -4, 4, 3, -4, "Jaw")
	pal.Whisker = BLACK
	sides(function(s)
		sbox(g, s, 5, 5, -4, 6, 5, -4, "Whisker")
		g:set(s * 6, 6, -4, "Whisker")
	end)
end

EXTRAS.whiskers = function(ctx)
	ctx.pal.Whisker = C(240, 240, 245)
	sides(function(s)
		sbox(ctx.g, s, 3, 5, -5, 5, 5, -5, "Whisker")
		sbox(ctx.g, s, 3, 4, -6, 4, 4, -6, "Whisker")
	end)
end

EXTRAS.donut = function(ctx)
	local g, pal = ctx.g, ctx.pal
	pal.DonutDough = C(220, 160, 90)
	pal.DonutGlaze = C(255, 120, 190)
	g:cylinder(0, -0.5, 10, 10, 3.3, "DonutDough")
	g:cylinder(0, -0.5, 11, 11, 3, "DonutGlaze")
	g:cylinder(0, -0.5, 10, 11, 1.1, nil)
	local colors = { C(80, 200, 255), C(255, 240, 80), WHITE, C(120, 255, 140), C(190, 120, 255) }
	local spots = { { -2, -2 }, { 2, -1 }, { -1, 1 }, { 2, 1 }, { 0, -3 } }
	for i, p in spots do
		local key = "Sprinkle" .. i
		pal[key] = { color = colors[i], name = "Sprinkle" }
		g:set(p[1], 11, p[2], key)
	end
end

EXTRAS.mask = function(ctx)
	ctx.pal.Mask = C(55, 50, 60)
	sides(function(s)
		sbox(ctx.g, s, 1, 5, FZ, 4, 7, FZ, "Mask")
		ctx.g:set(s * 4, 8, FZ, "Mask")
	end)
end

EXTRAS.chain = function(ctx)
	local g, pal = ctx.g, ctx.pal
	pal.Chain = { color = GOLD, material = METAL, reflectance = 0.15 }
	pal.Pendant = { color = C(255, 225, 90), material = METAL, reflectance = 0.25, jitter = 0 }
	g:box(-3, 2, -3, 3, 2, -3, "Chain")
	if not table.find(ctx.spec.extras or {}, "mane") then
		sides(function(s)
			sbox(g, s, 4, 2, -2, 4, 2, 0, "Chain")
		end)
	end
	g:box(0, 1, -3, 0, 1, -3, "Pendant")
	g:box(-1, 0, -4, 1, 1, -4, "Pendant")
end

EXTRAS.rose = function(ctx)
	local g, pal = ctx.g, ctx.pal
	pal.RoseStem = C(60, 150, 60)
	pal.Rose = C(230, 30, 60)
	g:box(1, 4, -6, 2, 4, -6, "RoseStem")
	g:box(3, 4, -7, 4, 5, -6, "Rose")
end

EXTRAS.horns = function(ctx)
	local g, pal = ctx.g, ctx.pal
	pal.Horn = C(200, 170, 120)
	pal.HornTip = darker(C(200, 170, 120), 0.2)
	sides(function(s)
		sbox(g, s, 2, 10, -1, 3, 11, 0, "Horn")
		sbox(g, s, 3, 12, 0, 4, 12, 1, "Horn")
		sbox(g, s, 4, 11, 2, 4, 12, 2, "HornTip")
	end)
end

EXTRAS.beard = function(ctx)
	ctx.pal.Beard = C(235, 230, 220)
	ctx.g:box(-1, 2, -5, 1, 3, -5, "Beard")
	ctx.g:set(0, 1, -5, "Beard")
end

EXTRAS.shades = function(ctx)
	local g, pal = ctx.g, ctx.pal
	local maned = table.find(ctx.spec.extras or {}, "mane") ~= nil
	pal.Shades = { color = C(12, 12, 16), jitter = 0 }
	pal.Glint = { color = WHITE, material = NEON, jitter = 0 }
	sides(function(s)
		sbox(g, s, 1, 6, -5, 4, 7, -5, "Shades")
		if not maned then -- arms would hide inside the mane anyway
			sbox(g, s, 5, 7, -4, 5, 7, 0, "Shades")
		end
		g:set(s * 3, 7, -5, "Glint")
	end)
	g:set(0, 7, -5, "Shades")
end

EXTRAS.gills = function(ctx)
	local g, pal = ctx.g, ctx.pal
	pal.Gill = C(240, 70, 140)
	pal.GillTip = { color = C(255, 110, 190), material = NEON, jitter = 0 }
	sides(function(s)
		for i = 0, 2 do
			local y = 5 + 2 * i
			sbox(g, s, 6, y, 0, 6, y, 1, "Gill")
			sbox(g, s, 7, y + 1 - i, 0, 7, y + 1 - i, 1, "GillTip")
		end
	end)
end

EXTRAS.halo = function(ctx)
	ctx.pal.Halo = { color = C(190, 130, 255), material = NEON, transparency = 0.15, jitter = 0 }
	ctx.g:cylinder(0, -0.5, 11, 11, 3, "Halo")
	ctx.g:cylinder(0, -0.5, 11, 11, 2, nil)
end

EXTRAS.orange = function(ctx)
	local g, pal = ctx.g, ctx.pal
	pal.Orange = C(255, 150, 30)
	pal.Leaf = C(80, 180, 70)
	rbox(g, -2, 10, -2, 2, 12, 2, "Orange")
	g:set(0, 13, 0, "Leaf")
	g:set(1, 13, 0, "Leaf")
end

EXTRAS.cape = function(ctx)
	local g, pal = ctx.g, ctx.pal
	pal.Cape = C(200, 20, 40)
	pal.Collar = C(40, 35, 45)
	pal.Spike = { color = C(220, 220, 230), material = METAL }
	g:box(-4, 2, 4, 4, 8, 4, "Cape")
	g:box(-5, 1, 5, 5, 2, 5, "Cape")
	-- Spiked collar: a ring one cell outside the head's bottom layer.
	for x = -4, 4 do
		g:set(x, 3, -4, "Collar")
		g:set(x, 3, 3, "Collar")
	end
	sides(function(s)
		g:box(s * 5, 3, -3, s * 5, 3, 2, "Collar")
	end)
	for _, x in { -4, -2, 2, 4 } do
		g:set(x, 3, -5, "Spike")
	end
end

EXTRAS.devilHorns = function(ctx)
	local g, pal = ctx.g, ctx.pal
	pal.Horn = C(120, 20, 30)
	pal.HornTip = C(70, 5, 15)
	sides(function(s)
		sbox(g, s, 2, 10, -2, 3, 10, -1, "Horn")
		sbox(g, s, 3, 11, -2, 3, 11, -1, "Horn")
		g:box(s * 4, 11, -2, s * 4, 12, -2, "HornTip")
	end)
end

EXTRAS.mane = function(ctx)
	-- A thick frame around the head (sides, top, bottom), set back two
	-- cells from the face; the corners are knocked off so it reads round.
	local g, pal = ctx.g, ctx.pal
	pal.Mane = C(210, 110, 30)
	pal.ManeDark = darker(C(210, 110, 30), 0.2)
	for x = -7, 7 do
		for y = 2, 11 do
			local outside = math.abs(x) >= 6 or y >= 10 or y <= 2
			local corner = math.abs(x) >= 6 and (y == 2 or y == 11)
			if outside and not corner then
				for z = -2, 3 do
					if g:get(x, y, z) == nil then
						g:set(x, y, z, "Mane")
					end
				end
			end
		end
	end
	-- Darker back plate.
	g:box(-6, 3, 4, 6, 10, 4, "ManeDark")
end

EXTRAS.crown = function(ctx)
	local g, pal = ctx.g, ctx.pal
	pal.Crown = { color = GOLD, material = METAL, reflectance = 0.25 }
	pal.CrownGem = { color = C(255, 40, 80), material = NEON, jitter = 0 }
	g:box(-2, 12, -2, 2, 12, 2, "Crown")
	for _, p in { { -2, -2 }, { 2, -2 }, { -2, 2 }, { 2, 2 } } do
		g:set(p[1], 13, p[2], "Crown")
	end
	g:set(0, 12, -3, "CrownGem")
end

-- Extras listed here run before the body (none at the moment).
local PRE_EXTRAS: { [string]: boolean } = {}

--------------------------------------------------------------------------
-- Rarity FX
--------------------------------------------------------------------------

-- Rare+ get a glowing voxel ring underfoot; Epic+ also glow and sparkle.
local function addRarityFx(model: Model, rarity: string, body: BasePart, floating: boolean, k: number)
	local index = table.find(RarityConfig.order, rarity) or 1
	local info = RarityConfig[rarity]
	local color = if info then info.color else WHITE
	if index >= 3 then
		local unit = CELL * k
		-- Square frame with open corners: 4 parts, reads as a voxel ring.
		local ring = Voxel.grid()
		ring:box(-6, 0, -5, -6, 0, 5, "AuraRing")
		ring:box(6, 0, -5, 6, 0, 5, "AuraRing")
		ring:box(-5, 0, -6, 5, 0, -6, "AuraRing")
		ring:box(-5, 0, 6, 5, 0, 6, "AuraRing")
		local y = if floating then -0.9 * k else 0.02 * k
		local _, parts = ring:build({
			model = model,
			unit = unit,
			origin = CFrame.new(-unit / 2, y, -unit / 2),
			palette = { AuraRing = { color = color, material = NEON, transparency = 0.45, jitter = 0 } },
			anchored = true,
			collide = false,
			castShadow = false,
		})
		-- Flatten to a thin glowing strip.
		for _, p in parts do
			p.Size = Vector3.new(p.Size.X, 0.06 * k, p.Size.Z)
			p.CFrame = CFrame.new(p.Position.X, y + 0.03 * k, p.Position.Z)
		end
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
			p.CastShadow = false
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

-- The NPC's one line of dialogue (BillboardGui on an invisible anchor).
local function addNpcTag(model: Model, k: number)
	local anchor = Instance.new("Part")
	anchor.Name = "NpcTag"
	anchor.Size = Vector3.new(0.1, 0.1, 0.1)
	anchor.CFrame = CFrame.new(0, 2.5 * k, 0)
	anchor.Transparency = 1
	anchor.Parent = model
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

local function buildProcedural(def: PetConfig.PetDef): Model
	local spec = SPECS[def.id] or { body = C(200, 200, 210), blush = true, mouth = true }
	local k = PetConfig.SIZE[def.rarity] or 1
	local unit = CELL * k
	local model = Instance.new("Model")
	local ctx: Ctx = { g = Voxel.grid(), pal = {}, spec = spec }

	local extras = spec.extras or {}
	for _, extra in extras do
		if PRE_EXTRAS[extra] and EXTRAS[extra] then
			EXTRAS[extra](ctx)
		end
	end
	addBody(ctx)
	addFace(ctx)
	addEars(ctx)
	addTail(ctx)
	addFlippers(ctx)
	for _, extra in extras do
		local fn = EXTRAS[extra]
		if fn and not PRE_EXTRAS[extra] then
			fn(ctx)
		end
	end

	-- Cell (0,0,0) is centred on x/z = 0 with its bottom at y = 0.
	local _, parts = ctx.g:build({
		model = model,
		unit = unit,
		origin = CFrame.new(-unit / 2, 0, -unit / 2),
		palette = ctx.pal,
		anchored = true,
		collide = false,
		castShadow = false,
		seed = #def.id,
	})

	-- The biggest body box carries the rarity light / sparkles.
	local body = parts[1]
	local best = 0
	for _, p in parts do
		local v = p.Size.X * p.Size.Y * p.Size.Z
		if p.Name == "Body" and v > best then
			body, best = p, v
		end
	end

	if spec.eyes == "glow" then
		for _, p in parts do
			if p.Name == "Eye" then
				local light = Instance.new("PointLight")
				light.Color = C(255, 40, 40)
				light.Range = 4
				light.Brightness = 1.5
				light.Parent = p
				break
			end
		end
	end

	if table.find(extras, "npcTag") then
		addNpcTag(model, k)
	end
	addRarityFx(model, def.rarity, body, spec.float == true, k)

	-- Before welding: coplanar overlapping faces flicker.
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
