-- VoxelProps: every world prop as voxel art (built with Shared.Voxel).
--
--   VoxelProps.build(assetName, targetSize?) -> Model?   nil = unknown name
--   VoxelProps.has(assetName) -> boolean
--   VoxelProps.names() -> { string }                     sorted
--
-- Models are anchored, pivoted at the bottom centre (WorldPivot = the
-- centre of the bottom face) and face -Z, so callers just PivotTo a
-- CFrame.lookAt(position, target). Walls / solid bodies collide; tiny
-- decor (bottles, bulbs, leaves...) doesn't.
--
-- targetSize: the cell size is chosen so the model fits inside it
-- (uniform). Components <= 0 are ignored, so Vector3.new(0, h, 0) means
-- "h studs tall", Vector3.new(w, h, w) means "h tall but no wider than w".
--
-- Part names are the palette keys: trees use "trunk" and "leaves*" so
-- WorldKit's canopy recolour / trunk collision still find them; Throne's
-- cushion is a real Seat. Names covered: the ModelAssets station / pad keys,
-- the 15 area task stations (gd_*, sp_*, sm_*) and the old Creator Store
-- decor names (TreeA-D, TreeTall, BushA/B, Sakura, SitPress, PunchingBag,
-- BenchPress, DumbbellRack, Crystals, CrystalBig, StreetLamp, Fountain,
-- RockSpire, Throne).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Voxel = require(ReplicatedStorage.Shared.Voxel)

local VoxelProps = {}

type Palette = { [string]: any }
type Def = {
	unit: number, -- natural studs per cell
	build: (g: any) -> Palette,
	soft: { [string]: boolean }?, -- keys that never collide
	decor: boolean?, -- nothing collides
	post: ((model: Model, unit: number) -> ())?,
}

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end
local function neon(c: Color3)
	return { color = c, material = Enum.Material.Neon, jitter = 0 }
end
local function glass(c: Color3, t: number?)
	return { color = c, material = Enum.Material.Glass, transparency = t or 0.45, jitter = 0 }
end
local function set(...: string): { [string]: boolean }
	local s = {}
	for _, k in { ... } do
		s[k] = true
	end
	return s
end

-- Disc in the XY plane (facing -Z), extruded z0..z1.
local function discXY(g, cx: number, cy: number, z0: number, z1: number, r: number, key: string?)
	for x = math.floor(cx - r), math.ceil(cx + r) do
		for y = math.floor(cy - r), math.ceil(cy + r) do
			local dx, dy = x - cx, y - cy
			if dx * dx + dy * dy <= r * r then
				g:box(x, y, z0, x, y, z1, key)
			end
		end
	end
end

-- Round bar along X (disc in the YZ plane), x0..x1.
local function cylX(g, cy: number, cz: number, x0: number, x1: number, r: number, key: string?)
	for y = math.floor(cy - r), math.ceil(cy + r) do
		for z = math.floor(cz - r), math.ceil(cz + r) do
			local dy, dz = y - cy, z - cz
			if dy * dy + dz * dz <= r * r then
				g:box(x0, y, z, x1, y, z, key)
			end
		end
	end
end

-- Recolour existing cells matching `pred(x, y, z, key)`.
local function paint(g, key: string, pred: (number, number, number, string) -> boolean)
	local lo, hi = g:bounds()
	for x = lo.X, hi.X do
		for y = lo.Y, hi.Y do
			for z = lo.Z, hi.Z do
				local v = g:get(x, y, z)
				if v and pred(x, y, z, v) then
					g:set(x, y, z, key)
				end
			end
		end
	end
end

local METAL = rgb(70, 74, 88)
local STEEL = rgb(190, 196, 210)
local BLACK = rgb(32, 32, 40)
local WHITE = rgb(245, 245, 250)
local GOLD = rgb(255, 196, 56)

-- Shared builders -------------------------------------------------------------

-- Flat bench + rack + loaded barbell. Front (-Z) is the bench foot.
local function benchPress(g, colors: { pad: Color3, plate: Color3, plate2: Color3, metal: Color3 }): Palette
	g:box(-3, 6, -9, 3, 7, 5, "pad")
	g:box(-2, 0, -8, 2, 5, -7, "metal")
	g:box(-2, 0, 3, 2, 5, 4, "metal")
	g:box(-3, 5, -9, 3, 5, 5, "frame")
	-- uprights + feet
	g:box(-7, 0, 6, -6, 15, 7, "metal")
	g:box(-8, 0, 3, -5, 1, 9, "frame")
	g:box(-7, 13, 4, -6, 13, 5, "frame") -- J-hook
	g:mirrorX(0)
	-- barbell resting on the hooks
	g:box(-15, 14, 5, 15, 14, 5, "bar")
	for _, s in { -1, 1 } do
		local a, b = 10 * s, 12 * s
		g:box(a, 10, 3, b, 18, 7, "plate")
		g:box(a, 11, 2, b, 17, 8, "plate")
		g:box(9 * s, 12, 3, 9 * s, 16, 7, "plate2")
		g:box(13 * s, 12, 3, 13 * s, 16, 7, "plate2")
		g:box(14 * s, 14, 5, 15 * s, 14, 5, "bar")
	end
	return {
		pad = colors.pad,
		frame = Voxel.shade(colors.metal, 0.3),
		metal = colors.metal,
		bar = { color = STEEL, reflectance = 0.15 },
		plate = colors.plate,
		plate2 = colors.plate2,
	}
end

local function punchingBag(g, bag: Color3): Palette
	g:box(-4, 0, 3, 4, 1, 8, "frame")
	g:box(-1, 2, 5, 1, 25, 6, "metal")
	g:box(-1, 24, -2, 1, 25, 6, "metal")
	g:box(0, 20, -1, 0, 23, -1, "chain")
	g:cylinder(0, -1, 5, 19, 3.6, "bag")
	g:cylinder(0, -1, 17, 17, 3.6, "band")
	g:cylinder(0, -1, 7, 7, 3.6, "band")
	g:cylinder(0, -1, 19, 19, 2.6, "band")
	g:box(-1, 12, -5, 1, 13, -5, "logo")
	return {
		frame = BLACK,
		metal = METAL,
		chain = STEEL,
		bag = bag,
		band = BLACK,
		logo = WHITE,
	}
end

local function throne(g, colors: { gold: Color3, velvet: Color3, gem: Color3, wood: Color3 }): Palette
	g:box(-6, 0, -5, -5, 4, -4, "wood")
	g:box(-6, 0, 3, -5, 4, 4, "wood")
	g:box(-7, 5, -6, 0, 7, 6, "gold")
	g:box(-7, 5, 4, 0, 26, 6, "gold") -- back frame
	g:box(-5, 9, 3, -1, 23, 3, "velvet")
	g:box(-8, 8, -6, -7, 11, 4, "gold") -- armrest
	g:box(-8, 12, -6, -7, 12, 4, "velvet")
	g:box(-8, 8, -7, -7, 12, -7, "wood")
	g:box(-5, 27, 5, -5, 29, 5, "gold")
	g:box(-3, 27, 5, -3, 28, 5, "gold")
	g:box(-5, 30, 5, -5, 30, 5, "gem")
	g:set(-4, 20, 3, "gem")
	g:mirrorX(0)
	g:box(-5, 9, 3, 5, 23, 3, "velvet")
	g:box(-6, 8, -6, 6, 8, 2, "seat")
	g:box(0, 27, 5, 0, 31, 5, "gold")
	g:box(0, 32, 5, 0, 33, 5, "gem")
	g:box(-1, 30, 4, 1, 30, 6, "gem")
	g:box(-1, 18, 2, 1, 20, 2, "gem")
	return {
		wood = colors.wood,
		gold = { color = colors.gold, reflectance = 0.1 },
		velvet = colors.velvet,
		seat = colors.velvet,
		gem = neon(colors.gem),
	}
end

-- Replace the single "seat" part with a real Seat of the same box.
local function makeSeat(model: Model)
	local cushion = model:FindFirstChild("seat")
	if cushion and cushion:IsA("BasePart") then
		local seat = Instance.new("Seat")
		seat.Name = "Seat"
		seat.Size = cushion.Size
		seat.CFrame = cushion.CFrame
		seat.Color = cushion.Color
		seat.Material = cushion.Material
		seat.TopSurface = Enum.SurfaceType.Smooth
		seat.BottomSurface = Enum.SurfaceType.Smooth
		seat.Anchored = true
		seat.Parent = model
		cushion:Destroy()
	end
end

local function crystal(g, cx: number, cz: number, h: number, r: number, key: string, glow: string?)
	g:box(cx - r, 0, cz - r, cx + r, h, cz + r, key)
	local y = h
	for rr = r - 1, 0, -1 do
		g:box(cx - rr, y + 1, cz - rr, cx + rr, y + 2, cz + rr, key)
		y += 2
	end
	if r == 0 then
		g:set(cx, h + 1, cz, key)
	end
	if glow then
		g:box(cx - r, math.floor(h * 0.3), cz - r - 1, cx - r, math.floor(h * 0.8), cz - r - 1, glow)
	end
end

local function addLight(model: Model, partName: string, color: Color3, range: number, brightness: number)
	local p = model:FindFirstChild(partName)
	if p and p:IsA("BasePart") then
		local light = Instance.new("PointLight")
		light.Color = color
		light.Range = range
		light.Brightness = brightness
		light.Shadows = false
		light.Parent = p
	end
end

-- Definitions -----------------------------------------------------------------

local DEFS: { [string]: Def } = {}

-- Hub grind stations -----------------------------------------------------------

DEFS.gym = {
	unit = 0.5,
	build = function(g)
		return benchPress(g, { pad = rgb(235, 52, 70), plate = BLACK, plate2 = rgb(255, 120, 40), metal = rgb(60, 64, 80) })
	end,
}

DEFS.skincare = {
	unit = 0.5,
	build = function(g)
		g:box(-10, 0, -3, 10, 7, 3, "cabinet")
		g:box(-8, 2, -4, -2, 5, -4, "drawer")
		g:box(2, 2, -4, 8, 5, -4, "drawer")
		g:box(-5, 3, -5, -5, 4, -5, "knob")
		g:box(5, 3, -5, 5, 4, -5, "knob")
		g:box(-11, 8, -4, 11, 8, 4, "top")
		g:box(-8, 9, 2, 8, 23, 3, "frame")
		g:box(-6, 11, 1, 6, 21, 1, "mirror")
		for _, y in { 11, 14, 17, 20 } do
			g:set(-8, y, 1, "bulb")
			g:set(8, y, 1, "bulb")
		end
		for _, x in { -6, -3, 0, 3, 6 } do
			g:set(x, 23, 1, "bulb")
		end
		-- products
		g:box(-10, 9, -2, -9, 13, -1, "bottleA")
		g:box(-10, 14, -2, -9, 14, -1, "cap")
		g:box(-7, 9, -3, -5, 10, -1, "jar")
		g:box(-7, 11, -3, -5, 11, -1, "cap")
		g:box(6, 9, -2, 7, 11, -1, "bottleB")
		g:set(6, 12, -2, "cap")
		g:box(9, 9, -3, 10, 12, -2, "bottleA")
		return {
			cabinet = rgb(255, 150, 200),
			drawer = rgb(255, 196, 226),
			knob = GOLD,
			top = WHITE,
			frame = { color = GOLD, reflectance = 0.1 },
			mirror = { color = rgb(190, 235, 255), reflectance = 0.35, jitter = 0 },
			bulb = neon(rgb(255, 244, 200)),
			bottleA = rgb(120, 230, 200),
			bottleB = rgb(180, 140, 255),
			jar = rgb(255, 240, 160),
			cap = WHITE,
		}
	end,
	soft = set("bottleA", "bottleB", "jar", "cap", "bulb", "knob"),
}

DEFS.sleep_schedule = {
	unit = 0.5,
	build = function(g)
		g:box(-9, 0, -13, 9, 3, 13, "frame")
		g:box(-8, 4, -12, 8, 6, 12, "sheet")
		g:box(-9, 5, -13, 9, 7, 3, "blanket")
		g:box(-9, 7, -9, 9, 7, -7, "stripe")
		g:box(-9, 4, -13, 9, 4, -13, "blanket")
		g:box(-6, 7, 6, 6, 9, 11, "pillow")
		g:box(-10, 0, 12, 10, 13, 14, "frame")
		g:box(-8, 14, 12, 8, 15, 14, "frame")
		g:box(-6, 10, 11, 6, 12, 11, "trim")
		g:box(-10, 0, -14, 10, 6, -14, "frame")
		-- floating "Z"
		g:layers(17, {
			{ "zzzz" },
		}, { z = "zzz" }, 3, 13)
		g:set(5, 18, 13, "zzz")
		g:set(4, 19, 13, "zzz")
		g:layers(20, { { "zzzz" } }, { z = "zzz" }, 3, 13)
		return {
			frame = rgb(120, 78, 50),
			trim = rgb(255, 210, 90),
			sheet = WHITE,
			blanket = rgb(80, 110, 255),
			stripe = rgb(150, 200, 255),
			pillow = rgb(255, 250, 235),
			zzz = neon(rgb(160, 200, 255)),
		}
	end,
	soft = set("zzz"),
}

local function bust(g): Palette
	g:box(-6, 0, -6, 6, 1, 6, "plinth")
	g:box(-5, 2, -5, 5, 5, 5, "plinth2")
	g:box(-6, 6, -6, 6, 6, 6, "plinth")
	g:box(-9, 7, -3, 9, 10, 3, "stone")
	g:box(-8, 11, -3, 8, 11, 3, "stone")
	g:box(-2, 12, -2, 2, 13, 2, "stone")
	g:box(-4, 14, -4, 4, 22, 4, "stone")
	g:box(-5, 14, -3, 5, 17, 3, "stone") -- the jawline
	g:box(-2, 13, -5, 2, 15, -4, "stone") -- chin
	g:box(-5, 21, -4, 5, 23, 5, "hair")
	g:box(-5, 17, 2, 5, 22, 5, "hair")
	g:box(-4, 19, -5, -1, 19, -5, "shadow")
	g:box(1, 19, -5, 4, 19, -5, "shadow")
	g:set(-3, 18, -5, "eye")
	g:set(-2, 18, -5, "shadow")
	g:set(3, 18, -5, "eye")
	g:set(2, 18, -5, "shadow")
	g:box(0, 16, -6, 0, 18, -5, "stone")
	g:box(-2, 15, -6, 2, 15, -6, "shadow")
	g:box(-5, 17, 0, -5, 19, 1, "stone")
	g:box(5, 17, 0, 5, 19, 1, "stone")
	return {
		plinth = rgb(90, 80, 110),
		plinth2 = rgb(120, 110, 140),
		stone = rgb(232, 228, 220),
		hair = rgb(200, 194, 186),
		shadow = rgb(150, 146, 140),
		eye = rgb(250, 250, 255),
	}
end

DEFS.mewing = { unit = 0.5, build = bust }

DEFS.jaw_reps = {
	unit = 0.5,
	build = function(g)
		g:box(-11, 0, -5, 11, 4, 5, "gum")
		g:box(-11, 5, 3, 11, 12, 5, "throat")
		g:box(-11, 13, -5, 11, 17, 5, "gum")
		g:box(-8, 5, -2, 8, 6, 2, "tongue")
		for x = -10, 9, 3 do
			g:box(x, 5, -5, x + 1, 7, -4, "tooth")
			g:box(x, 10, -5, x + 1, 12, -4, "tooth")
		end
		for z = -2, 1, 3 do
			g:box(-11, 5, z, -10, 7, z + 1, "tooth")
			g:box(10, 5, z, 11, 7, z + 1, "tooth")
			g:box(-11, 10, z, -10, 12, z + 1, "tooth")
			g:box(10, 10, z, 11, 12, z + 1, "tooth")
		end
		-- gum bubble being chewed
		g:box(-2, 7, -4, 2, 9, -2, "bubble")
		g:box(-1, 6, -5, 1, 10, -3, "bubble")
		-- lips
		g:box(-12, 2, -6, 12, 4, -6, "lip")
		g:box(-12, 13, -6, 12, 15, -6, "lip")
		return {
			gum = rgb(255, 120, 150),
			throat = rgb(150, 40, 70),
			tongue = rgb(230, 60, 90),
			tooth = WHITE,
			bubble = rgb(255, 140, 230),
			lip = rgb(220, 40, 80),
		}
	end,
}

-- Hub pads ---------------------------------------------------------------------

DEFS.CapsuleMachine = {
	unit = 0.5,
	build = function(g)
		g:box(-9, 0, -9, 9, 13, 9, "body")
		g:box(-10, 0, -10, 10, 1, 10, "trim")
		g:box(-10, 13, -10, 10, 14, 10, "trim")
		g:box(-3, 6, -10, 3, 11, -10, "knob")
		g:box(-1, 5, -11, 1, 12, -11, "crank")
		g:box(-4, 8, -11, 4, 9, -11, "crank")
		g:box(-3, 2, -10, 3, 4, -10, "chute")
		g:box(-2, 12, -10, 2, 12, -10, "slot")
		-- globe shell (rounded cube), hollow
		g:box(-9, 17, -7, 9, 27, 7, "glass")
		g:box(-7, 17, -9, 7, 27, 9, "glass")
		g:box(-7, 15, -7, 7, 29, 7, "glass")
		g:box(-8, 16, -8, 8, 28, 8, "glass")
		g:box(-7, 16, -7, 7, 27, 7, nil)
		g:box(-8, 17, -6, 8, 27, 6, nil)
		g:box(-6, 17, -8, 6, 27, 8, nil)
		-- capsule pile
		local colors = { "capA", "capB", "capC", "capD", "capE", "capF" }
		local n = 0
		for layer = 0, 2 do
			local y = 15 + layer * 3
			for x = -7, 4, 3 do
				for z = -7, 4, 3 do
					if layer < 2 or (math.abs(x + 1) < 5 and math.abs(z + 1) < 5) then
						n += 1
						g:box(x + (layer % 2), y, z + (layer % 2), x + 2 + (layer % 2), y + 2, z + 2 + (layer % 2), colors[n % #colors + 1])
					end
				end
			end
		end
		g:box(-5, 30, -5, 5, 31, 5, "trim")
		g:box(-2, 32, -2, 2, 33, 2, "body")
		g:box(-1, 34, -1, 1, 34, 1, "star")
		return {
			body = rgb(240, 50, 90),
			trim = { color = GOLD, reflectance = 0.1 },
			knob = WHITE,
			crank = GOLD,
			chute = BLACK,
			slot = BLACK,
			glass = glass(rgb(210, 240, 255), 0.6),
			capA = rgb(255, 80, 200),
			capB = rgb(80, 200, 255),
			capC = rgb(255, 220, 60),
			capD = rgb(120, 240, 120),
			capE = rgb(170, 110, 255),
			capF = rgb(255, 140, 50),
			star = neon(rgb(255, 230, 120)),
		}
	end,
	soft = set("star"),
}

DEFS.AscendAltar = {
	unit = 0.5,
	build = function(g)
		g:box(-14, 0, -14, 14, 1, 14, "stone")
		g:box(-12, 2, -12, 12, 3, 12, "stone2")
		g:box(-10, 4, -10, 10, 5, 10, "stone")
		g:box(-12, 3, -13, 12, 3, -13, "gold") -- front step trim
		g:box(-10, 6, -10, -8, 20, -8, "pillar")
		g:box(-11, 21, -11, -7, 22, -7, "gold")
		g:box(-11, 6, -11, -7, 6, -7, "gold")
		g:box(-9, 23, -9, -9, 24, -9, "flame")
		g:mirrorX(0)
		-- mirror front pillars to the back
		g:box(-10, 6, 8, -8, 20, 10, "pillar")
		g:box(-11, 21, 7, -7, 22, 11, "gold")
		g:box(-11, 6, 7, -7, 6, 11, "gold")
		g:box(-9, 23, 9, -9, 24, 9, "flame")
		g:box(8, 6, 8, 10, 20, 10, "pillar")
		g:box(7, 21, 7, 11, 22, 11, "gold")
		g:box(7, 6, 7, 11, 6, 11, "gold")
		g:box(9, 23, 9, 9, 24, 9, "flame")
		-- centre pedestal + floating crystal
		g:box(-3, 6, -3, 3, 9, 3, "gold")
		local rows = { { 11, 1 }, { 12, 2 }, { 13, 2 }, { 14, 3 }, { 15, 3 }, { 16, 3 }, { 17, 3 }, { 18, 2 }, { 19, 2 }, { 20, 1 }, { 21, 1 }, { 22, 0 } }
		for _, row in rows do
			local y, r = row[1], row[2]
			g:box(-r, y, -r, r, y, r, "crystal")
		end
		g:box(-1, 14, -4, 1, 17, -4, "core")
		return {
			stone = rgb(236, 232, 245),
			stone2 = rgb(200, 190, 230),
			pillar = rgb(250, 248, 255),
			gold = { color = GOLD, reflectance = 0.15 },
			flame = neon(rgb(255, 200, 80)),
			crystal = { color = rgb(255, 214, 90), material = Enum.Material.Neon, transparency = 0.1, jitter = 0 },
			core = neon(rgb(255, 255, 220)),
		}
	end,
	soft = set("crystal", "core", "flame"),
	post = function(model)
		addLight(model, "core", rgb(255, 210, 100), 18, 2)
	end,
}

DEFS.RewardPad = {
	unit = 0.5,
	build = function(g)
		g:box(-8, 0, -8, 8, 11, 8, "box")
		g:box(-9, 12, -9, 9, 14, 9, "lid")
		g:box(-1, 0, -9, 1, 15, 9, "ribbon")
		g:box(-9, 0, -1, 9, 15, 1, "ribbon")
		g:box(-1, 12, -10, 1, 14, 10, "ribbon")
		g:box(-10, 12, -1, 10, 14, 1, "ribbon")
		g:box(-6, 16, -1, -2, 19, 1, "bow")
		g:box(2, 16, -1, 6, 19, 1, "bow")
		g:box(-5, 17, -1, -3, 18, 1, nil)
		g:box(3, 17, -1, 5, 18, 1, nil)
		g:box(-1, 16, -1, 1, 17, 1, "ribbon")
		-- side gifts
		g:box(10, 0, -7, 13, 4, -3, "gift2")
		g:box(10, 5, -7, 13, 5, -3, "gift2b")
		g:box(11, 0, -7, 12, 5, -7, "gift2b")
		g:box(-13, 0, -6, -10, 3, -2, "gift3")
		g:box(-13, 0, -4, -10, 4, -4, "gift3b")
		g:box(-12, 0, -6, -11, 4, -6, "gift3b")
		g:box(-9, 0, -12, -6, 2, -10, "gift2")
		g:box(-8, 0, -12, -7, 3, -12, "gift3b")
		return {
			box = rgb(60, 210, 120),
			lid = rgb(90, 235, 150),
			ribbon = rgb(255, 70, 110),
			bow = rgb(255, 90, 130),
			gift2 = rgb(80, 170, 255),
			gift2b = rgb(255, 230, 90),
			gift3 = rgb(190, 110, 255),
			gift3b = WHITE,
		}
	end,
}

-- Area task stations -------------------------------------------------------------

DEFS.gd_bench = {
	unit = 0.5,
	build = function(g)
		return benchPress(g, { pad = rgb(40, 140, 255), plate = rgb(240, 60, 60), plate2 = rgb(255, 220, 60), metal = rgb(50, 52, 64) })
	end,
}

DEFS.gd_protein = {
	unit = 0.5,
	build = function(g)
		g:cylinder(0, 0, 0, 12, 4.5, "bottle")
		g:cylinder(0, 0, 4, 8, 4.5, "label")
		g:cylinder(0, 0, 13, 14, 4.5, "lid")
		g:box(-1, 15, -1, 1, 17, 1, "lid")
		g:box(-1, 18, -1, 1, 18, 1, "cap")
		for _, y in { 2, 10, 11 } do
			g:box(-1, y, -5, 1, y, -5, "mark")
		end
		g:box(-2, 6, -5, 2, 6, -5, "mark")
		-- powder tub
		g:cylinder(8, -2, 0, 7, 3.5, "tub")
		g:cylinder(8, -2, 3, 5, 3.5, "tubLabel")
		g:cylinder(8, -2, 8, 8, 3.6, "lid")
		-- scoop + powder pile
		g:box(-8, 0, -4, -5, 1, -1, "powder")
		g:box(-7, 2, -3, -6, 2, -2, "powder")
		return {
			bottle = rgb(70, 200, 255),
			label = rgb(255, 80, 160),
			lid = BLACK,
			cap = rgb(255, 220, 60),
			mark = WHITE,
			tub = WHITE,
			tubLabel = rgb(240, 60, 60),
			powder = rgb(200, 150, 100),
		}
	end,
	soft = set("powder"),
}

DEFS.gd_deadlift = {
	unit = 0.5,
	build = function(g)
		g:box(-15, 0, -7, 15, 0, 7, "wood")
		g:box(-15, 0, -7, -9, 0, 7, "rubber")
		g:box(9, 0, -7, 15, 0, 7, "rubber")
		for _, s in { -1, 1 } do
			local a, b = 9 * s, 11 * s
			g:box(a, 1, -3, b, 9, 3, "plate")
			g:box(a, 2, -4, b, 8, 4, "plate")
			g:box(12 * s, 2, -3, 12 * s, 8, 3, "plate2")
			g:box(8 * s, 4, -1, 8 * s, 6, 1, "metal")
		end
		g:box(-14, 5, 0, 14, 5, 0, "bar")
		-- chalk bowl
		g:box(-4, 1, -7, -1, 2, -5, "bowl")
		g:box(-3, 3, -6, -2, 3, -6, "chalk")
		return {
			wood = rgb(214, 160, 100),
			rubber = rgb(50, 50, 58),
			plate = rgb(240, 50, 60),
			plate2 = rgb(255, 214, 60),
			metal = STEEL,
			bar = { color = STEEL, reflectance = 0.15 },
			bowl = METAL,
			chalk = WHITE,
		}
	end,
	soft = set("chalk"),
}

DEFS.gd_punch = {
	unit = 0.5,
	build = function(g)
		return punchingBag(g, rgb(230, 40, 50))
	end,
}

DEFS.gd_sprint = {
	unit = 0.5,
	build = function(g)
		g:box(-5, 0, -9, 5, 2, 10, "deck")
		g:box(-4, 3, -8, 4, 3, 9, "belt")
		g:box(-5, 3, -9, -5, 3, 10, "stripe")
		g:box(5, 3, -9, 5, 3, 10, "stripe")
		g:box(-5, 3, -10, -4, 15, -9, "post")
		g:box(4, 3, -10, 5, 15, -9, "post")
		g:box(-6, 11, -8, -6, 12, -3, "grip")
		g:box(6, 11, -8, 6, 12, -3, "grip")
		g:box(-6, 14, -12, 6, 17, -8, "console")
		g:box(-4, 15, -7, 4, 16, -7, "screen")
		-- speed chevrons on the plaza side
		g:set(-3, 16, -13, "screen")
		g:set(-2, 15, -13, "screen")
		g:set(-3, 14, -13, "screen")
		g:set(1, 16, -13, "screen")
		g:set(2, 15, -13, "screen")
		g:set(1, 14, -13, "screen")
		return {
			deck = rgb(60, 64, 80),
			belt = BLACK,
			stripe = neon(rgb(80, 255, 160)),
			post = rgb(200, 205, 220),
			grip = rgb(255, 120, 40),
			console = rgb(40, 140, 255),
			screen = neon(rgb(120, 255, 200)),
		}
	end,
	soft = set("screen"),
}

DEFS.sp_routine = {
	unit = 0.5,
	build = function(g)
		g:box(-11, 0, -4, 11, 1, 4, "shelf")
		-- pump bottle
		g:box(-9, 2, -2, -5, 12, 2, "bottleA")
		g:box(-9, 5, -3, -5, 9, -3, "label")
		g:box(-8, 13, -1, -6, 13, 1, "pump")
		g:box(-7, 14, 0, -7, 16, 0, "pump")
		g:box(-7, 16, -2, -7, 16, -1, "pump")
		-- tube (cap down)
		g:box(-1, 2, -1, 1, 3, 1, "cap")
		g:box(-2, 4, -2, 2, 14, 1, "tube")
		g:box(-2, 15, -1, 2, 16, 0, "tube")
		g:box(-1, 8, -3, 1, 11, -3, "label")
		-- jar
		g:box(4, 2, -3, 10, 6, 2, "jar")
		g:box(4, 7, -3, 10, 8, 2, "jarLid")
		g:box(5, 3, -4, 9, 5, -4, "label")
		return {
			shelf = WHITE,
			bottleA = rgb(255, 120, 190),
			pump = WHITE,
			label = rgb(255, 250, 230),
			cap = rgb(255, 220, 60),
			tube = rgb(110, 230, 190),
			jar = rgb(180, 140, 255),
			jarLid = { color = GOLD, reflectance = 0.1 },
		}
	end,
}

DEFS.sp_mask = {
	unit = 0.5,
	build = function(g)
		g:box(-3, 0, -3, 3, 1, 3, "stand")
		g:box(-1, 2, -1, 1, 5, 1, "skin")
		g:box(-5, 6, -4, 5, 17, 4, "skin")
		g:box(-6, 10, -1, -6, 13, 1, "skin")
		g:box(6, 10, -1, 6, 13, 1, "skin")
		g:box(-5, 17, -4, 5, 19, 4, "hair")
		g:box(-5, 8, 3, 5, 19, 5, "hair")
		g:box(-6, 16, -5, 6, 16, 5, "band")
		g:box(-4, 7, -5, 4, 15, -5, "mask")
		g:box(-3, 12, -5, -2, 12, -5, "eye")
		g:box(2, 12, -5, 3, 12, -5, "eye")
		g:box(-1, 9, -5, 1, 9, -5, "mouth")
		g:box(-1, 17, -6, 1, 18, -6, "bow")
		return {
			stand = rgb(255, 150, 200),
			skin = rgb(255, 205, 170),
			hair = rgb(90, 60, 50),
			band = rgb(255, 110, 190),
			bow = rgb(255, 110, 190),
			mask = WHITE,
			eye = rgb(50, 40, 50),
			mouth = rgb(255, 120, 140),
		}
	end,
}

DEFS.sp_cucumber = {
	unit = 0.5,
	build = function(g)
		-- bowl of slices
		g:cylinder(0, 0, 0, 3, 7.5, "bowl")
		g:cylinder(0, 0, 3, 3, 6.5, "flesh")
		g:box(-1, 3, -1, 1, 3, 1, "seed")
		-- two giant standing slices ("eyes")
		for _, cx in { -5, 5 } do
			discXY(g, cx, 9, -1, 0, 4.6, "peel")
			discXY(g, cx, 9, -1, -1, 3.6, "flesh")
			g:set(cx - 1, 10, -2, "seed")
			g:set(cx + 1, 10, -2, "seed")
			g:set(cx, 8, -2, "seed")
		end
		return {
			bowl = rgb(255, 255, 255),
			peel = rgb(40, 140, 60),
			flesh = rgb(190, 245, 150),
			seed = rgb(245, 255, 220),
		}
	end,
}

DEFS.sp_iceroller = {
	unit = 0.5,
	build = function(g)
		g:box(-5, 0, -3, 5, 1, 3, "base")
		g:box(-1, 2, -1, 1, 11, 1, "handle")
		g:box(-7, 12, -1, 7, 13, 1, "metal")
		g:box(-7, 14, -1, -7, 18, 1, "metal")
		g:box(7, 14, -1, 7, 18, 1, "metal")
		cylX(g, 18, 0, -6, 6, 3.6, "ice")
		g:box(-6, 21, -1, 6, 21, -1, "shine")
		-- ice cubes
		g:box(6, 0, -6, 8, 2, -4, "cube")
		g:box(-9, 0, 2, -7, 2, 4, "cube")
		g:box(-8, 0, -6, -7, 1, -5, "cube")
		return {
			base = rgb(200, 150, 255),
			handle = rgb(150, 90, 240),
			metal = STEEL,
			ice = { color = rgb(170, 235, 255), material = Enum.Material.Glass, transparency = 0.15, jitter = 0.02 },
			shine = neon(rgb(230, 250, 255)),
			cube = { color = rgb(200, 245, 255), material = Enum.Material.Glass, transparency = 0.25, jitter = 0 },
		}
	end,
	soft = set("cube", "shine"),
}

DEFS.sp_whiten = {
	unit = 0.5,
	build = function(g)
		-- tooth
		g:box(-4, 0, -2, -2, 5, 2, "tooth")
		g:box(2, 0, -2, 4, 5, 2, "tooth")
		g:box(-5, 6, -3, 5, 14, 3, "tooth")
		g:box(-5, 15, -3, -1, 16, 3, "tooth")
		g:box(1, 15, -3, 5, 16, 3, "tooth")
		g:set(-5, 16, -3, nil)
		g:set(5, 16, -3, nil)
		g:set(-2, 11, -4, "eye")
		g:set(2, 11, -4, "eye")
		g:box(-2, 8, -4, 2, 8, -4, "smile")
		g:set(-3, 9, -4, "smile")
		g:set(3, 9, -4, "smile")
		g:set(-4, 10, -4, "blush")
		g:set(4, 10, -4, "blush")
		-- toothbrush
		g:box(8, 0, -2, 11, 0, 1, "brush")
		g:box(9, 1, -1, 10, 16, 0, "brush")
		g:box(9, 17, -1, 10, 20, 0, "brush")
		g:box(9, 17, -3, 10, 20, -2, "bristle")
		g:box(9, 21, -3, 10, 21, -2, "paste")
		-- sparkles
		for _, p in { { -7, 15 }, { 7, 6 }, { -7, 4 } } do
			g:set(p[1], p[2], -3, "sparkle")
			g:set(p[1] - 1, p[2], -3, "sparkle")
			g:set(p[1] + 1, p[2], -3, "sparkle")
			g:set(p[1], p[2] - 1, -3, "sparkle")
			g:set(p[1], p[2] + 1, -3, "sparkle")
		end
		return {
			tooth = rgb(250, 252, 255),
			eye = BLACK,
			smile = BLACK,
			blush = rgb(255, 160, 190),
			brush = rgb(60, 200, 255),
			bristle = WHITE,
			paste = rgb(120, 255, 200),
			sparkle = neon(rgb(200, 245, 255)),
		}
	end,
	soft = set("sparkle"),
}

DEFS.sm_plunge = {
	unit = 0.5,
	build = function(g)
		g:cylinder(0, 0, 0, 7, 6.6, "wood")
		g:cylinder(0, 0, 1, 1, 6.6, "hoop")
		g:cylinder(0, 0, 6, 6, 6.6, "hoop")
		g:cylinder(0, 0, 1, 7, 5.6, nil)
		g:cylinder(0, 0, 1, 6, 5.6, "water")
		g:box(-3, 7, -2, -2, 8, -1, "ice")
		g:box(1, 7, 1, 3, 8, 2, "ice")
		g:box(2, 7, -3, 3, 7, -2, "ice")
		g:box(-1, 7, 2, -1, 7, 3, "ice")
		-- steps
		g:box(-3, 0, -9, 3, 1, -6, "step")
		g:box(-3, 2, -7, 3, 4, -6, "step")
		-- frosty thermometer
		g:box(7, 0, -1, 8, 1, 0, "step")
		g:box(7, 2, -1, 8, 11, 0, "therm")
		g:box(7, 2, -1, 8, 3, 0, "cold")
		return {
			wood = rgb(170, 110, 70),
			hoop = rgb(70, 74, 90),
			water = glass(rgb(80, 200, 255), 0.25),
			ice = { color = rgb(220, 250, 255), material = Enum.Material.Glass, transparency = 0.15, jitter = 0 },
			step = rgb(140, 90, 60),
			therm = WHITE,
			cold = neon(rgb(80, 180, 255)),
		}
	end,
	soft = set("ice"),
}

DEFS.sm_stare = {
	unit = 0.5,
	build = function(g)
		g:box(-4, 0, -4, 4, 1, 4, "stone")
		g:box(-1, 2, -1, 1, 4, 1, "stone")
		g:ellipsoid(0, 10.5, 0, 6.4, 6.4, 5.4, "sclera")
		discXY(g, 0, 10.5, -5, -3, 3.6, "iris")
		discXY(g, 0, 10.5, -6, -5, 1.8, "pupil")
		g:set(1, 12, -7, "shine")
		-- heavy half-closed lid
		paint(g, "lid", function(_, y, _, v)
			return y >= 14 and (v == "sclera" or v == "iris" or v == "pupil")
		end)
		g:box(-5, 14, -6, 5, 14, -6, "lash")
		-- veins
		g:set(-5, 9, -3, "vein")
		g:set(-4, 10, -4, "vein")
		g:set(5, 8, -3, "vein")
		return {
			stone = rgb(80, 84, 110),
			sclera = WHITE,
			iris = rgb(60, 140, 255),
			pupil = BLACK,
			shine = neon(WHITE),
			lid = rgb(140, 120, 200),
			lash = BLACK,
			vein = rgb(230, 70, 80),
		}
	end,
}

DEFS.sm_monk = {
	unit = 0.5,
	build = function(g)
		g:cylinder(0, -4, 0, 2, 5.6, "cushion")
		g:cylinder(0, -4, 3, 3, 4.6, "cushionTop")
		g:box(-4, 0, 5, 4, 16, 7, "phone")
		g:box(-3, 2, 4, 3, 14, 4, "screen")
		for i = 0, 6 do
			g:set(-3 + i, 5 + i, 3, "ban")
			g:set(3 - i, 5 + i, 3, "ban")
		end
		-- candles
		for _, x in { -8, 8 } do
			g:box(x, 0, -6, x + 1, 3, -5, "candle")
			g:box(x, 4, -6, x, 4, -6, "flame")
		end
		return {
			cushion = rgb(255, 140, 40),
			cushionTop = rgb(255, 180, 70),
			phone = BLACK,
			screen = rgb(40, 60, 120),
			ban = neon(rgb(255, 50, 60)),
			candle = rgb(250, 245, 230),
			flame = neon(rgb(255, 190, 70)),
		}
	end,
	soft = set("candle", "flame"),
}

DEFS.sm_wake = {
	unit = 0.5,
	build = function(g)
		discXY(g, 0, 9, -2, 2, 7.6, "body")
		discXY(g, 0, 9, -3, -3, 6.4, "face")
		-- A viewer in front sees model -X on their right.
		g:box(0, 9, -4, 0, 14, -4, "hand") -- minute hand at 12
		g:set(-1, 8, -4, "hand") -- hour hand at 4
		g:set(-2, 8, -4, "hand")
		g:set(-3, 7, -4, "hand")
		g:set(0, 15, -4, "tick")
		g:set(6, 9, -4, "tick")
		g:set(0, 3, -4, "tick")
		g:set(-6, 9, -4, "tick")
		g:box(-7, 16, -1, -3, 18, 1, "bell")
		g:box(-6, 19, -1, -4, 19, 1, "bell")
		g:box(3, 16, -1, 7, 18, 1, "bell")
		g:box(4, 19, -1, 6, 19, 1, "bell")
		g:box(0, 17, 0, 0, 19, 0, "metal")
		g:box(-5, 0, -1, -4, 1, 1, "metal")
		g:box(4, 0, -1, 5, 1, 1, "metal")
		return {
			body = rgb(240, 50, 60),
			face = WHITE,
			hand = BLACK,
			tick = rgb(240, 50, 60),
			bell = { color = GOLD, reflectance = 0.15 },
			metal = STEEL,
		}
	end,
}

DEFS.sm_throne = {
	unit = 0.5,
	build = function(g)
		return throne(g, { gold = rgb(150, 110, 255), velvet = rgb(40, 34, 60), gem = rgb(190, 120, 255), wood = rgb(30, 26, 40) })
	end,
}

-- Creator Store decor replacements ----------------------------------------------

local GREEN = rgb(80, 190, 70)
local GREEN_DARK = rgb(50, 140, 60)
local GREEN_LIGHT = rgb(140, 225, 90)
local BARK = rgb(120, 80, 50)

local function treePalette(leaves: Color3, light: Color3, dark: Color3, trunk: Color3?): Palette
	return { trunk = trunk or BARK, leaves = leaves, leavesLight = light, leavesDark = dark }
end

DEFS.TreeA = { -- round oak
	unit = 1,
	build = function(g)
		g:box(-1, 0, -1, 0, 5, 0, "trunk")
		g:box(-2, 0, -1, 1, 0, 0, "trunk")
		g:box(-4, 5, -4, 3, 10, 3, "leaves")
		g:box(-5, 6, -3, 4, 9, 2, "leaves")
		g:box(-3, 6, -5, 2, 9, 4, "leaves")
		g:box(-3, 11, -3, 2, 11, 2, "leaves")
		g:box(-2, 12, -2, 1, 12, 1, "leavesLight")
		g:box(-4, 5, -4, 3, 5, 3, "leavesDark")
		g:box(-5, 8, -1, -5, 9, 0, "leavesLight")
		g:box(1, 9, -5, 2, 9, -5, "leavesLight")
		return treePalette(GREEN, GREEN_LIGHT, GREEN_DARK)
	end,
	soft = set("leaves", "leavesLight", "leavesDark"),
}

DEFS.TreeB = { -- pine
	unit = 1,
	build = function(g)
		g:box(-1, 0, -1, 0, 3, 0, "trunk")
		local tiers = { { 3, 5 }, { 6, 4 }, { 9, 3 }, { 12, 2 } }
		for _, t in tiers do
			local y, r = t[1], t[2]
			g:box(-r, y, -r, r - 1, y + 2, r - 1, "leaves")
			g:box(-r, y, -r, r - 1, y, r - 1, "leavesDark")
		end
		g:box(-1, 15, -1, 0, 16, 0, "leavesLight")
		return treePalette(rgb(40, 150, 90), rgb(110, 220, 140), rgb(25, 100, 70))
	end,
	soft = set("leaves", "leavesLight", "leavesDark"),
}

DEFS.TreeC = { -- two-clump
	unit = 1,
	build = function(g)
		g:box(-1, 0, -1, 0, 7, 0, "trunk")
		g:box(1, 5, -1, 2, 6, 0, "trunk")
		g:box(-6, 6, -3, -1, 10, 2, "leaves")
		g:box(-6, 6, -3, -1, 6, 2, "leavesDark")
		g:box(1, 8, -3, 5, 12, 2, "leaves")
		g:box(1, 8, -3, 5, 8, 2, "leavesDark")
		g:box(-3, 11, -2, 1, 14, 2, "leaves")
		g:box(-2, 15, -1, 0, 15, 1, "leavesLight")
		g:box(2, 13, -2, 4, 13, 1, "leavesLight")
		g:box(-5, 11, -2, -2, 11, 1, "leavesLight")
		return treePalette(rgb(110, 200, 60), rgb(180, 240, 100), rgb(70, 150, 50))
	end,
	soft = set("leaves", "leavesLight", "leavesDark"),
}

DEFS.TreeD = { -- autumn birch
	unit = 1,
	build = function(g)
		g:box(-1, 0, -1, 0, 8, 0, "trunk")
		g:set(-1, 2, -1, "trunkMark")
		g:set(0, 4, -1, "trunkMark")
		g:set(-1, 6, 0, "trunkMark")
		g:box(-3, 7, -3, 2, 15, 2, "leaves")
		g:box(-4, 9, -2, 3, 13, 1, "leaves")
		g:box(-2, 9, -4, 1, 13, 3, "leaves")
		g:box(-2, 16, -2, 1, 16, 1, "leavesLight")
		g:box(-3, 7, -3, 2, 7, 2, "leavesDark")
		g:box(3, 11, -1, 3, 12, 0, "leavesLight")
		return {
			trunk = rgb(240, 236, 225),
			trunkMark = rgb(50, 46, 44),
			leaves = rgb(255, 160, 40),
			leavesLight = rgb(255, 214, 80),
			leavesDark = rgb(220, 100, 30),
		}
	end,
	soft = set("leaves", "leavesLight", "leavesDark"),
}

DEFS.TreeTall = { -- cypress
	unit = 1,
	build = function(g)
		g:box(-1, 0, -1, 0, 3, 0, "trunk")
		g:box(-2, 3, -2, 1, 18, 1, "leaves")
		g:box(-3, 5, -1, 2, 15, 0, "leaves")
		g:box(-1, 5, -3, 0, 15, 2, "leaves")
		g:box(-1, 19, -1, 0, 20, 0, "leavesLight")
		g:box(-2, 3, -2, 1, 3, 1, "leavesDark")
		g:box(-3, 10, -1, -3, 12, 0, "leavesLight")
		return treePalette(rgb(40, 130, 70), rgb(90, 200, 110), rgb(25, 90, 55))
	end,
	soft = set("leaves", "leavesLight", "leavesDark"),
}

DEFS.BushA = {
	unit = 0.5,
	build = function(g)
		g:box(-3, 0, -3, 3, 3, 3, "leaves")
		g:box(-4, 1, -2, 4, 2, 2, "leaves")
		g:box(-2, 1, -4, 2, 2, 4, "leaves")
		g:box(-2, 4, -2, 2, 5, 2, "leaves")
		g:box(-1, 6, -1, 1, 6, 1, "leavesLight")
		g:box(-3, 4, -1, -3, 4, 0, "leavesLight")
		g:box(-3, 0, -3, 3, 0, 3, "leavesDark")
		return treePalette(GREEN, GREEN_LIGHT, GREEN_DARK)
	end,
	decor = true,
}

DEFS.BushB = {
	unit = 0.5,
	build = function(g)
		g:box(-4, 0, -3, 4, 2, 3, "leaves")
		g:box(-3, 3, -2, 1, 4, 2, "leaves")
		g:box(1, 3, -2, 3, 3, 1, "leaves")
		g:box(-4, 0, -3, 4, 0, 3, "leavesDark")
		for _, p in { { -3, 2, -4 }, { 1, 1, -4 }, { 3, 2, -4 }, { -1, 5, 0 }, { 2, 4, 0 }, { -5, 1, 0 }, { 5, 2, 1 }, { 0, 3, -3 } } do
			g:set(p[1], p[2], p[3], "flower")
		end
		return {
			leaves = rgb(60, 170, 80),
			leavesLight = rgb(120, 220, 110),
			leavesDark = rgb(40, 120, 60),
			flower = rgb(255, 110, 190),
		}
	end,
	decor = true,
}

DEFS.Sakura = {
	unit = 1,
	build = function(g)
		g:box(-1, 0, -1, 0, 7, 0, "trunk")
		g:box(-4, 6, -1, -1, 7, 0, "trunk")
		g:box(1, 7, -1, 4, 8, 0, "trunk")
		g:box(-8, 7, -3, -3, 10, 2, "leaves")
		g:box(1, 8, -3, 7, 11, 2, "leaves")
		g:box(-4, 10, -4, 4, 13, 3, "leaves")
		g:box(-8, 7, -3, -3, 7, 2, "leavesDark")
		g:box(1, 8, -3, 7, 8, 2, "leavesDark")
		g:box(-3, 14, -2, 2, 14, 1, "leavesLight")
		g:box(-7, 11, -2, -4, 11, 1, "leavesLight")
		g:box(3, 12, -2, 6, 12, 1, "leavesLight")
		return {
			trunk = rgb(80, 50, 50),
			leaves = rgb(255, 170, 210),
			leavesLight = rgb(255, 215, 235),
			leavesDark = rgb(230, 120, 170),
		}
	end,
	soft = set("leaves", "leavesLight", "leavesDark"),
}

DEFS.SitPress = {
	unit = 0.5,
	build = function(g)
		g:box(-4, 0, -6, 4, 1, 9, "frame")
		g:box(-1, 2, -2, 1, 4, 0, "metal")
		g:box(-3, 5, -4, 3, 6, 2, "pad")
		g:box(-3, 7, 2, 3, 15, 3, "pad")
		g:box(-1, 7, 3, 1, 9, 4, "metal")
		-- weight stack tower
		g:box(-4, 2, 7, -4, 22, 8, "metal")
		g:box(4, 2, 7, 4, 22, 8, "metal")
		g:box(-4, 23, 7, 4, 23, 8, "frame")
		for y = 2, 10 do
			g:box(-3, y, 7, 3, y, 8, if y % 2 == 0 then "plate" else "plate2")
		end
		g:box(0, 11, 7, 0, 22, 7, "cable")
		-- press arms + grips
		g:box(-5, 9, -1, -5, 10, 4, "metal")
		g:box(5, 9, -1, 5, 10, 4, "metal")
		g:box(-6, 9, -2, -6, 10, -1, "grip")
		g:box(6, 9, -2, 6, 10, -1, "grip")
		return {
			frame = BLACK,
			metal = rgb(70, 74, 92),
			pad = rgb(255, 120, 40),
			plate = rgb(230, 50, 60),
			plate2 = rgb(150, 30, 40),
			cable = STEEL,
			grip = BLACK,
		}
	end,
}

DEFS.PunchingBag = {
	unit = 0.5,
	build = function(g)
		return punchingBag(g, rgb(40, 120, 255))
	end,
}

DEFS.BenchPress = {
	unit = 0.5,
	build = function(g)
		return benchPress(g, { pad = rgb(40, 40, 52), plate = rgb(240, 60, 60), plate2 = rgb(80, 160, 255), metal = rgb(210, 210, 220) })
	end,
}

DEFS.DumbbellRack = {
	unit = 0.5,
	build = function(g)
		g:box(-11, 0, -3, -11, 8, 6, "metal")
		g:box(11, 0, -3, 11, 8, 6, "metal")
		g:box(-10, 3, -3, 10, 3, 1, "shelf")
		g:box(-10, 8, 2, 10, 8, 6, "shelf")
		local colors = { "dbA", "dbB", "dbC", "dbD", "dbE" }
		-- dumbbells lie along X so the handle reads from the front
		for i, x in { -8, -3, 2, 7 } do
			local c = colors[i]
			g:box(x - 2, 4, -2, x - 1, 6, 0, c)
			g:box(x + 1, 4, -2, x + 2, 6, 0, c)
			g:box(x, 5, -1, x, 5, -1, "handle")
			local c2 = colors[i + 1]
			g:box(x - 2, 9, 3, x - 1, 11, 5, c2)
			g:box(x + 1, 9, 3, x + 2, 11, 5, c2)
			g:box(x, 10, 4, x, 10, 4, "handle")
		end
		return {
			metal = BLACK,
			shelf = rgb(70, 74, 92),
			handle = STEEL,
			dbA = rgb(240, 60, 60),
			dbB = rgb(255, 160, 40),
			dbC = rgb(255, 220, 60),
			dbD = rgb(60, 200, 120),
			dbE = rgb(60, 140, 255),
		}
	end,
}

DEFS.Crystals = {
	unit = 0.5,
	build = function(g)
		g:box(-6, 0, -4, 6, 1, 5, "rock")
		g:box(-4, 2, -2, 4, 2, 3, "rock")
		crystal(g, 0, 0, 12, 1, "crystalA", "glow")
		crystal(g, -4, 2, 8, 1, "crystalB")
		crystal(g, 4, 1, 9, 1, "crystalB", "glow")
		crystal(g, 2, -3, 5, 0, "crystalA")
		crystal(g, -3, -2, 4, 0, "crystalA")
		return {
			rock = rgb(90, 80, 110),
			crystalA = rgb(180, 100, 255),
			crystalB = rgb(90, 220, 255),
			glow = neon(rgb(240, 200, 255)),
		}
	end,
	decor = true,
}

DEFS.CrystalBig = {
	unit = 0.5,
	build = function(g)
		g:box(-6, 0, -5, 6, 1, 5, "rock")
		crystal(g, 0, 0, 18, 2, "crystalA", "glow")
		crystal(g, -4, 2, 9, 1, "crystalB")
		crystal(g, 4, -1, 7, 1, "crystalB")
		crystal(g, 1, 4, 5, 0, "crystalA")
		return {
			rock = rgb(80, 74, 100),
			crystalA = rgb(255, 110, 220),
			crystalB = rgb(170, 110, 255),
			glow = neon(rgb(255, 210, 245)),
		}
	end,
}

DEFS.StreetLamp = {
	unit = 0.5,
	build = function(g)
		g:box(-2, 0, -2, 1, 1, 1, "metal")
		g:box(-1, 2, -1, 0, 31, 0, "pole")
		g:box(-1, 30, -6, 0, 31, -2, "pole")
		g:box(-3, 28, -9, 2, 29, -4, "metal") -- hood
		g:box(-2, 30, -8, 1, 30, -5, "metal")
		g:box(-2, 24, -8, 1, 24, -5, "metal")
		g:box(-2, 25, -8, -2, 27, -8, "metal")
		g:box(1, 25, -8, 1, 27, -8, "metal")
		g:box(-2, 25, -5, -2, 27, -5, "metal")
		g:box(1, 25, -5, 1, 27, -5, "metal")
		g:box(-1, 25, -7, 0, 27, -6, "bulb")
		g:box(-1, 6, -2, 0, 7, -2, "trim")
		return {
			metal = rgb(40, 42, 56),
			pole = rgb(60, 64, 84),
			trim = GOLD,
			bulb = neon(rgb(255, 230, 150)),
		}
	end,
	soft = set("bulb"),
	post = function(model)
		addLight(model, "bulb", rgb(255, 220, 150), 24, 1.6)
	end,
}

DEFS.Fountain = {
	unit = 1,
	build = function(g)
		g:cylinder(0, 0, 0, 2, 9.6, "stone")
		g:cylinder(0, 0, 0, 2, 8.6, nil)
		g:cylinder(0, 0, 0, 1, 8.6, "water")
		g:cylinder(0, 0, 2, 7, 1.5, "stone")
		g:cylinder(0, 0, 7, 8, 4.6, "bowl")
		g:cylinder(0, 0, 8, 8, 3.6, "water")
		g:box(0, 9, 0, 0, 11, 0, "spray")
		g:box(-1, 12, -1, 1, 12, 1, "spray")
		g:box(0, 13, 0, 0, 13, 0, "spray")
		return {
			stone = rgb(230, 225, 240),
			bowl = rgb(200, 190, 230),
			water = { color = rgb(80, 200, 255), material = Enum.Material.Glass, transparency = 0.2, jitter = 0 },
			spray = { color = rgb(190, 240, 255), material = Enum.Material.Neon, transparency = 0.25, jitter = 0 },
		}
	end,
	soft = set("spray"),
}

DEFS.RockSpire = {
	unit = 1,
	build = function(g)
		g:box(-3, 0, -3, 3, 4, 3, "rock")
		g:box(-3, 0, -3, 3, 0, 3, "rockDark")
		g:box(-2, 5, -3, 3, 9, 2, "rock")
		g:box(-2, 5, -3, 3, 5, 2, "rockDark")
		g:box(-2, 10, -2, 2, 14, 2, "rock")
		g:box(-1, 15, -2, 2, 18, 1, "rock")
		g:box(-1, 15, -2, 2, 15, 1, "rockDark")
		g:box(-1, 19, -1, 1, 21, 1, "rock")
		g:box(-1, 22, -1, 0, 22, 0, "moss")
		g:box(-3, 5, -3, -3, 5, 3, "moss")
		g:box(-2, 10, 3, 2, 10, 3, "moss")
		return {
			rock = rgb(120, 116, 130),
			rockDark = rgb(90, 86, 100),
			moss = rgb(90, 170, 80),
		}
	end,
}

DEFS.Throne = {
	unit = 0.5,
	build = function(g)
		return throne(g, { gold = GOLD, velvet = rgb(200, 30, 60), gem = rgb(80, 200, 255), wood = rgb(90, 50, 40) })
	end,
	post = makeSeat,
}

-- API ---------------------------------------------------------------------------

function VoxelProps.has(assetName: string): boolean
	return DEFS[assetName] ~= nil
end

function VoxelProps.names(): { string }
	local list = {}
	for name in DEFS do
		table.insert(list, name)
	end
	table.sort(list)
	return list
end

local function seedOf(name: string): number
	local h = 7
	for i = 1, #name do
		h = (h * 31 + string.byte(name, i)) % 1000003
	end
	return h
end

function VoxelProps.build(assetName: string, targetSize: Vector3?): Model?
	local def = DEFS[assetName]
	if not def then
		return nil
	end
	local g = Voxel.grid()
	local palette = def.build(g)

	local unit = def.unit
	if targetSize then
		local lo, hi = g:bounds()
		local natural = (hi - lo + Vector3.one) * def.unit
		local factor = math.huge
		for _, axis in { "X", "Y", "Z" } do
			local want = (targetSize :: any)[axis]
			if want > 0 then
				factor = math.min(factor, want / (natural :: any)[axis])
			end
		end
		if factor < math.huge then
			unit *= factor
		end
	end

	local model, parts = g:build({
		name = assetName,
		unit = unit,
		palette = palette,
		centered = true,
		seed = seedOf(assetName),
	})
	local soft = def.soft or {}
	for _, p in parts do
		p.CanTouch = false
		p.CanCollide = not def.decor and not soft[p.Name]
		p.CastShadow = true
	end
	if def.post then
		def.post(model, unit)
	end
	model.WorldPivot = CFrame.identity
	model:SetAttribute("VoxelProp", assetName)
	return model
end

return VoxelProps
