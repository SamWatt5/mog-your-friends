-- Chunky voxel eggs for the 3D pet-hatch cutscene (client/UI/EggCutscene),
-- one per PetConfig egg, built with shared/Voxel (cell 0.3 studs, <= 80
-- Parts each after the greedy merge):
--   bro    -- cream egg with blue-grey spots and bro shades
--   gym    -- green egg, sweatband, little dumbbell on the front
--   sigma  -- obsidian egg, purple neon veins, a stone moai face
--   mogger -- hot-pink egg, gold band with gems, a crown on top
-- Every egg has a zig-zag crack line round its middle, built from cells
-- named Crack1/Crack2/Crack3 (darker hairlines at rest): `info.cracks` lists
-- them with the charge level at which the cutscene lights them up in the
-- rarity colour, so the crack spreads from the front as the egg charges.
--
-- EggModels.build(eggId) -> (Model, CrateInfo)  (same shape as CrateModels:
-- pivot at the bottom centre, -Z facing the camera; core/light/sparkle/leak).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Voxel = require(ReplicatedStorage.Shared.Voxel)
local CrateModels = require(script.Parent.CrateModels)

local EggModels = {}

local U = 0.3
local C = Color3.fromRGB
local NEON = Enum.Material.Neon

-- Radius of each layer from the bottom (few distinct values -> few parts).
local PROFILE = { 3, 4.6, 5.6, 5.6, 5.6, 5.6, 5.6, 5, 5, 5, 4.6, 4.6, 3.6, 2.6, 1.5 }
local HEIGHT = #PROFILE
local CRACK_Y = 6 -- layer of the crack line
local CRACK_AT = { Crack1 = 0.2, Crack2 = 0.5, Crack3 = 0.78 }

-- The outermost filled cell of layer y in direction (dx, dz) from the axis.
local function surface(g, y: number, dx: number, dz: number): (number?, number?)
	for r = 8, 0, -0.5 do
		local x, z = math.round(dx * r), math.round(dz * r)
		if g:get(x, y, z) then
			return x, z
		end
	end
	return nil, nil
end

-- Front surface (-Z) cell z for column (x, y).
local function front(g, x: number, y: number): number?
	for z = -9, 0 do
		if g:get(x, y, z) then
			return z
		end
	end
	return nil
end

-- Stamp `key` onto the front: inlaid (replacing the shell cell) or, with
-- `out`, one cell proud of it.
local function stamp(g, x: number, y: number, key: string, out: boolean?)
	local z = front(g, x, y)
	if z then
		g:set(x, y, if out then z - 1 else z, key)
	end
end

local function shell(g, key: string)
	for i, r in PROFILE do
		g:cylinder(0, 0, i - 1, i - 1, r, key)
	end
end

-- The crack: one full layer staged by angle (front first, then the sides,
-- then all the way round), with teeth up/down so it reads as a zig-zag.
-- (Whole-layer runs keep the greedy merge cheap.)
local function crackKey(x: number, z: number): string
	-- Rectangular regions (not angles) so the layer merges into few boxes.
	return if z <= -3 then "Crack1" elseif z < 1 then "Crack2" else "Crack3"
end

local function cracks(g)
	for x = -8, 8 do
		for z = -8, 8 do
			if g:get(x, CRACK_Y, z) then
				g:set(x, CRACK_Y, z, crackKey(x, z))
			end
		end
	end
	-- Teeth on the surface, alternating up and down.
	for i = 0, 3 do
		local a = math.rad(-66 + i * 44)
		local dy = if i % 2 == 0 then 1 else -1
		local x, z = surface(g, CRACK_Y + dy, math.sin(a), -math.cos(a))
		if x then
			g:set(x, CRACK_Y + dy, z, crackKey(x, z))
		end
	end
end

-- Little 2-cell patches on the shell at (angle degrees, y). Best on layers
-- with a unique radius (y 0, 1, 12-14): they don't break up merged runs.
local function spots(g, list, key: string)
	for _, s in list do
		for _, da in { 0, 0.3 } do
			local a = math.rad(s[1]) + da
			local x, z = surface(g, s[2], math.sin(a), -math.cos(a))
			if x then
				g:set(x, s[2], z, key)
			end
		end
	end
end

local designs = {}

function designs.bro(g)
	local shellColor = C(240, 236, 224)
	shell(g, "shell")
	spots(g, { { 150, 1 }, { -125, 12 }, { 60, 12 }, { -50, 1 }, { 20, 13 } }, "spot")
	cracks(g)
	-- Bro shades (rows 8-9 share a radius, so each column is one part).
	for x = -4, 4 do
		for y = 8, 9 do
			stamp(g, x, y, "shades", true)
		end
	end
	local z = front(g, -2, 9)
	if z then
		g:set(-2, 9, z - 1, "tip") -- glint
	end
	return shellColor, C(200, 220, 255), {
		spot = C(140, 165, 205),
		shades = C(18, 18, 26),
		tip = { color = Color3.new(1, 1, 1), material = NEON, jitter = 0 },
	}
end

function designs.gym(g)
	local shellColor = C(92, 205, 112)
	shell(g, "shell")
	cracks(g)
	g:cylinder(0, 0, 11, 11, 5.6, "band")
	g:cylinder(0, 0, 12, 12, 5.6, "band2")
	-- Dumbbell on the front.
	for x = -2, 2 do
		stamp(g, x, 2, "chrome", true)
	end
	for _, x in { -3, 3 } do
		for y = 1, 3 do
			stamp(g, x, y, "plate", true)
		end
	end
	return shellColor, C(120, 255, 140), {
		band = C(250, 250, 250),
		band2 = C(230, 50, 60),
		chrome = C(225, 230, 240),
		plate = C(30, 32, 38),
	}
end

function designs.sigma(g)
	local shellColor = C(46, 32, 74)
	shell(g, "shell")
	-- Neon seam round the bottom, purple like the Sigma crate (on layer 1,
	-- whose radius is unique, so it doesn't split the merged shell).
	g:cylinder(0, 0, 1, 1, 5.2, "glow")
	cracks(g)
	-- Stone moai face: a flat slab on the front, brow, nose and eyes proud of it.
	g:box(-2, 9, -5, 2, 12, -4, "stone")
	g:box(-2, 12, -6, 2, 12, -6, "brow")
	g:box(0, 9, -6, 0, 11, -6, "stone")
	g:set(-1, 11, -6, "outline")
	g:set(1, 11, -6, "outline")
	return shellColor, C(150, 90, 255), {
		stone = C(150, 150, 140),
		brow = C(110, 108, 100),
		outline = C(20, 16, 24),
		glow = { color = C(150, 90, 255), material = NEON, jitter = 0, name = "Glow" },
	}
end

function designs.mogger(g)
	local shellColor = C(255, 92, 205)
	shell(g, "shell")
	cracks(g)
	g:cylinder(0, 0, 1, 1, 5.2, "gold") -- gold band (layer 1: cheap to merge)
	for _, x in { -2, 0, 2 } do
		stamp(g, x, 1, "glow", true)
	end
	-- Crown on top.
	local top = HEIGHT - 2
	for y = top, top + 1 do
		for x = -2, 2 do
			for z = -2, 2 do
				if math.abs(x) == 2 or math.abs(z) == 2 then
					g:set(x, y, z, "gold")
				end
			end
		end
	end
	for _, p in { { -2, -2 }, { 2, -2 }, { -2, 2 }, { 2, 2 } } do
		g:set(p[1], top + 2, p[2], "gold")
		g:set(p[1], top + 3, p[2], "tip")
	end
	return shellColor, C(255, 120, 220), {
		gold = { color = C(255, 200, 55), reflectance = 0.1 },
		tip = { color = Color3.new(1, 1, 1), material = NEON, jitter = 0 },
		glow = { color = C(255, 140, 230), material = NEON, jitter = 0, name = "Glow" },
	}
end

EggModels.designs = designs

function EggModels.build(eggId: string?)
	local id = if designs[eggId or ""] then eggId :: string else "bro"
	local g = Voxel.grid()
	local shellColor, accent, palette = designs[id](g)
	palette.shell = { color = shellColor, jitter = 0.015 } -- low jitter: the shell is many slabs
	local _, _, value = shellColor:ToHSV()
	-- Hairline cracks: darker on light shells, lighter on dark ones.
	local hairline = Voxel.shade(shellColor, if value < 0.4 then -0.6 else 0.22)
	for name in CRACK_AT do
		palette[name] = { color = hairline, jitter = 0, name = name }
	end
	local lo, hi = g:bounds()
	local model = g:build({
		name = id .. "Egg",
		unit = U,
		origin = CFrame.new(-0.5 * U, 0, -0.5 * U), -- cell (0, 0, 0) centred on the axis
		palette = palette,
		collide = false,
		seed = #id,
	})
	local crackList = {}
	for _, p in model:GetChildren() do
		local at = CRACK_AT[p.Name]
		if at and p:IsA("BasePart") then
			table.insert(crackList, { part = p, at = at })
		end
	end
	local height = (hi.Y - lo.Y + 1) * U
	local width = (math.max(hi.X - lo.X, hi.Z - lo.Z) + 1) * U
	local info = CrateModels.finish(model, {
		height = height,
		width = width,
		accent = accent,
		unit = U,
		leakY = (CRACK_Y + 1) * U,
		cracks = crackList,
	})
	-- The leak glows from the crack line, which is narrower than a crate lid.
	info.leak.Width0 = width * 1.4
	info.leak.Width1 = width * 1.4
	return model, info
end

return EggModels
