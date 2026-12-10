-- Voxel: build blocky "voxel art" models from a 3D grid of colour keys.
--
-- One shared helper so pets, eggs, crates, props and the world all read as
-- the same voxel style (Roblox's current trend): flat SmoothPlastic cubes, a
-- bold palette, a little per-cube shade jitter so big faces don't look flat.
--
--   local g = Voxel.grid()
--   g:box(x0, y0, z0, x1, y1, z1, "body")           -- inclusive cell coords
--   g:ellipsoid(cx, cy, cz, rx, ry, rz, "body")      -- cell-space centre/radii
--   g:cylinder(cx, cz, y0, y1, r, "trunk")           -- vertical, round
--   g:layers(y0, { { "..aa..", ".abba." }, ... }, { a = "body", b = "eye" }, x0?, z0?)
--   g:set(x, y, z, "eye") / g:clear(x, y, z) / g:get(x, y, z)
--   local model, parts = g:build({
--       parent = folder, name = "Pet", unit = 0.25,
--       origin = CFrame.new(...),   -- world CFrame of cell (0,0,0)'s min corner
--       palette = { body = Color3..., eye = { color = ..., material = Neon } },
--       anchored = true, collide = false, jitter = 0.04, centered = false,
--   })
--
-- build() greedy-meshes runs of the same key into as few boxes as possible
-- (x, then z, then y), so a solid 10x10x10 block is 1 part, not 1000.
-- Coordinates are integers; +y is up; the grid is unbounded.
--
--   Voxel.snap(n, unit) -> number         round to the grid
--   Voxel.shade(color, amount) -> Color3  darker (amount>0) / lighter (<0)

local Voxel = {}

export type PaletteEntry = Color3 | {
	color: Color3,
	material: Enum.Material?,
	transparency: number?,
	reflectance: number?,
	jitter: number?, -- per-entry override of the shade jitter
	name: string?,
}

export type BuildOptions = {
	parent: Instance?,
	name: string?,
	unit: number?, -- studs per cell (default 1)
	origin: CFrame?, -- CFrame of cell (0,0,0)'s min corner (default identity)
	palette: { [string]: PaletteEntry },
	anchored: boolean?, -- default true
	collide: boolean?, -- default true
	castShadow: boolean?, -- default true
	jitter: number?, -- 0..0.1 random shade per box (default 0.035)
	seed: number?,
	centered: boolean?, -- origin is the centre of the bottom face of the grid's bounds
	model: Model?, -- build into this model instead of a new one
}

local Grid = {}
Grid.__index = Grid

local function key3(x: number, y: number, z: number): number
	-- Pack into one number; cells within +-4096 on each axis.
	return ((x + 4096) * 8192 + (y + 4096)) * 8192 + (z + 4096)
end

local function unpack3(k: number): (number, number, number)
	local z = k % 8192
	local rest = (k - z) / 8192
	local y = rest % 8192
	local x = (rest - y) / 8192
	return x - 4096, y - 4096, z - 4096
end

function Voxel.grid()
	return setmetatable({ cells = {} :: { [number]: string } }, Grid)
end

function Grid:set(x: number, y: number, z: number, value: string?)
	self.cells[key3(math.round(x), math.round(y), math.round(z))] = value
end

function Grid:clear(x: number, y: number, z: number)
	self.cells[key3(math.round(x), math.round(y), math.round(z))] = nil
end

function Grid:get(x: number, y: number, z: number): string?
	return self.cells[key3(math.round(x), math.round(y), math.round(z))]
end

-- Inclusive box. value nil carves.
function Grid:box(x0: number, y0: number, z0: number, x1: number, y1: number, z1: number, value: string?)
	for x = math.min(x0, x1), math.max(x0, x1) do
		for y = math.min(y0, y1), math.max(y0, y1) do
			for z = math.min(z0, z1), math.max(z0, z1) do
				self.cells[key3(x, y, z)] = value
			end
		end
	end
end

-- Solid ellipsoid; centre/radii in cell units (use .5 centres for even sizes).
function Grid:ellipsoid(cx: number, cy: number, cz: number, rx: number, ry: number, rz: number, value: string?)
	for x = math.floor(cx - rx), math.ceil(cx + rx) do
		for y = math.floor(cy - ry), math.ceil(cy + ry) do
			for z = math.floor(cz - rz), math.ceil(cz + rz) do
				local dx, dy, dz = (x - cx) / rx, (y - cy) / ry, (z - cz) / rz
				if dx * dx + dy * dy + dz * dz <= 1.0 then
					self.cells[key3(x, y, z)] = value
				end
			end
		end
	end
end

-- Vertical round column from y0 to y1 (inclusive).
function Grid:cylinder(cx: number, cz: number, y0: number, y1: number, r: number, value: string?)
	for x = math.floor(cx - r), math.ceil(cx + r) do
		for z = math.floor(cz - r), math.ceil(cz + r) do
			local dx, dz = x - cx, z - cz
			if dx * dx + dz * dz <= r * r then
				for y = math.min(y0, y1), math.max(y0, y1) do
					self.cells[key3(x, y, z)] = value
				end
			end
		end
	end
end

-- Pixel-art slices. `slices[i]` is the layer at y = y0 + i - 1; each slice is
-- a list of rows (row 1 = smallest z), each row a string (char 1 = smallest
-- x). Characters map through `legend`; "." and " " are empty.
function Grid:layers(y0: number, slices: { { string } }, legend: { [string]: string }, x0: number?, z0: number?)
	local ox, oz = x0 or 0, z0 or 0
	for i, rows in slices do
		local y = y0 + i - 1
		for r, row in rows do
			for c = 1, #row do
				local ch = string.sub(row, c, c)
				local value = legend[ch]
				if value then
					self.cells[key3(ox + c - 1, y, oz + r - 1)] = value
				end
			end
		end
	end
end

-- Mirror every cell across x = axis (inclusive), for symmetric models.
function Grid:mirrorX(axis: number)
	local copies = {}
	for k, v in self.cells do
		local x, y, z = unpack3(k)
		copies[key3(2 * axis - x, y, z)] = v
	end
	for k, v in copies do
		if self.cells[k] == nil then
			self.cells[k] = v
		end
	end
end

function Grid:bounds(): (Vector3, Vector3)
	local minX, minY, minZ = math.huge, math.huge, math.huge
	local maxX, maxY, maxZ = -math.huge, -math.huge, -math.huge
	for k in self.cells do
		local x, y, z = unpack3(k)
		minX, minY, minZ = math.min(minX, x), math.min(minY, y), math.min(minZ, z)
		maxX, maxY, maxZ = math.max(maxX, x), math.max(maxY, y), math.max(maxZ, z)
	end
	return Vector3.new(minX, minY, minZ), Vector3.new(maxX, maxY, maxZ)
end

function Grid:count(): number
	local n = 0
	for _ in self.cells do
		n += 1
	end
	return n
end

function Voxel.snap(n: number, unit: number): number
	return math.round(n / unit) * unit
end

function Voxel.shade(color: Color3, amount: number): Color3
	local h, s, v = color:ToHSV()
	return Color3.fromHSV(h, s, math.clamp(v * (1 - amount), 0, 1))
end

local function entryOf(palette: { [string]: PaletteEntry }, key: string)
	local e = palette[key]
	if e == nil then
		return { color = Color3.fromRGB(255, 0, 255) } -- loud: missing palette key
	end
	if typeof(e) == "Color3" then
		return { color = e }
	end
	return e
end

-- Greedy meshing: grow each unvisited cell into the largest box of the same
-- key along x, then z, then y.
function Grid:build(options: BuildOptions): (Model, { BasePart })
	local unit = options.unit or 1
	local origin = options.origin or CFrame.identity
	local palette = options.palette
	local jitterDefault = options.jitter or 0.035
	local rng = Random.new(options.seed or 7)
	local model = options.model or Instance.new("Model")
	if not options.model then
		model.Name = options.name or "Voxel"
	end

	local lo, hi = self:bounds()
	if options.centered and lo.X ~= math.huge then
		-- Shift so the origin sits at the centre of the bottom face.
		local cx = (lo.X + hi.X + 1) / 2
		local cz = (lo.Z + hi.Z + 1) / 2
		origin = origin * CFrame.new(-cx * unit, -lo.Y * unit, -cz * unit)
	end

	local cells = self.cells
	local done: { [number]: boolean } = {}
	local parts: { BasePart } = {}

	-- Deterministic order: sort keys so builds are stable.
	local keys = {}
	for k in cells do
		table.insert(keys, k)
	end
	table.sort(keys)

	for _, k in keys do
		if not done[k] then
			local value = cells[k]
			local x0, y0, z0 = unpack3(k)
			local function same(x: number, y: number, z: number): boolean
				local kk = key3(x, y, z)
				return cells[kk] == value and not done[kk]
			end
			-- grow x
			local x1 = x0
			while same(x1 + 1, y0, z0) do
				x1 += 1
			end
			-- grow z
			local z1 = z0
			while true do
				local ok = true
				for x = x0, x1 do
					if not same(x, y0, z1 + 1) then
						ok = false
						break
					end
				end
				if not ok then
					break
				end
				z1 += 1
			end
			-- grow y
			local y1 = y0
			while true do
				local ok = true
				for x = x0, x1 do
					for z = z0, z1 do
						if not same(x, y1 + 1, z) then
							ok = false
							break
						end
					end
					if not ok then
						break
					end
				end
				if not ok then
					break
				end
				y1 += 1
			end
			for x = x0, x1 do
				for y = y0, y1 do
					for z = z0, z1 do
						done[key3(x, y, z)] = true
					end
				end
			end

			local e = entryOf(palette, value)
			local size = Vector3.new(x1 - x0 + 1, y1 - y0 + 1, z1 - z0 + 1) * unit
			local center = Vector3.new(x0, y0, z0) * unit + size / 2
			local p = Instance.new("Part")
			p.Name = e.name or value
			p.Size = size
			p.CFrame = origin * CFrame.new(center)
			local jitter = e.jitter or jitterDefault
			p.Color = if jitter > 0 then Voxel.shade(e.color, (rng:NextNumber() * 2 - 1) * jitter) else e.color
			p.Material = e.material or Enum.Material.SmoothPlastic
			p.Transparency = e.transparency or 0
			p.Reflectance = e.reflectance or 0
			p.TopSurface = Enum.SurfaceType.Smooth
			p.BottomSurface = Enum.SurfaceType.Smooth
			p.Anchored = options.anchored ~= false
			p.CanCollide = options.collide ~= false
			p.CastShadow = options.castShadow ~= false
			p.Parent = model
			table.insert(parts, p)
		end
	end

	if options.parent and not options.model then
		model.Parent = options.parent
	end
	return model, parts
end

return Voxel
