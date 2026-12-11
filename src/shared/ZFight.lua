-- ZFight: removes Z-fighting from procedurally built models.
--
--   ZFight.fix(root, nudge?) -> number of parts moved
--
-- Finds BaseParts under `root` whose flat faces lie in the same plane, face
-- the same way and overlap (they flicker when the camera moves), and moves
-- the part with the smaller face `nudge` studs (default 0.1) outward along
-- that face's normal so it sits cleanly in front. Blocks use all six faces,
-- cylinders their two end caps (as circles); meshed parts are skipped. Call it on freshly built,
-- not-yet-welded geometry: the world after WorldBuilder.build, a pet model
-- before its parts are welded to the root.

local ZFight = {}

local DEFAULT_NUDGE = 0.1
local PLANE_EPSILON = 0.03 -- faces closer than this count as coplanar
local MIN_OVERLAP = 0.05 -- ignore faces that only touch along an edge

type Face = {
	part: BasePart,
	n: Vector3, -- outward normal
	d: number, -- plane offset (n · point)
	c: Vector3, -- face centre
	u: Vector3,
	v: Vector3,
	hu: number, -- half extents along u / v
	hv: number,
	round: boolean, -- cylinder cap (circle of radius hu)
	area: number,
}

local function bucketKey(n: Vector3, d: number): string
	return ("%d,%d,%d|%d"):format(math.round(n.X * 20), math.round(n.Y * 20), math.round(n.Z * 20), math.round(d * 10))
end

local function collectFaces(part: BasePart, out: { Face })
	local cf, s = part.CFrame, part.Size
	local R, U, L = cf.RightVector, cf.UpVector, cf.LookVector
	local function add(n: Vector3, c: Vector3, u: Vector3, v: Vector3, hu: number, hv: number, round: boolean)
		table.insert(out, {
			part = part,
			n = n,
			d = n:Dot(c),
			c = c,
			u = u,
			v = v,
			hu = hu,
			hv = hv,
			round = round,
			area = if round then math.pi * hu * hu else 4 * hu * hv,
		})
	end
	if part:IsA("Part") and part.Shape == Enum.PartType.Cylinder then
		local r = math.min(s.Y, s.Z) / 2
		for _, sign in { 1, -1 } do
			add(R * sign, cf.Position + R * sign * s.X / 2, U, L, r, r, true)
		end
	elseif part:IsA("Part") and part.Shape == Enum.PartType.Block then
		for _, sign in { 1, -1 } do
			add(R * sign, cf.Position + R * sign * s.X / 2, U, L, s.Y / 2, s.Z / 2, false)
			add(U * sign, cf.Position + U * sign * s.Y / 2, R, L, s.X / 2, s.Z / 2, false)
			add(L * sign, cf.Position + L * sign * s.Z / 2, R, U, s.X / 2, s.Y / 2, false)
		end
	end
end

local function project(f: Face, axis: Vector3): (number, number)
	local radius = math.abs(f.u:Dot(axis)) * f.hu + math.abs(f.v:Dot(axis)) * f.hv
	return f.c:Dot(axis), radius
end

local function overlaps(a: Face, b: Face): boolean
	if a.round and b.round then
		local gap = (a.c - b.c)
		gap -= a.n * gap:Dot(a.n)
		return gap.Magnitude < a.hu + b.hu - MIN_OVERLAP
	end
	-- Separating-axis test for two rectangles in the same plane (a cap is
	-- treated as its bounding square against a rectangle).
	for _, axis in { a.u, a.v, b.u, b.v } do
		local ca, ra = project(a, axis)
		local cb, rb = project(b, axis)
		if math.abs(ca - cb) > ra + rb - MIN_OVERLAP then
			return false
		end
	end
	return true
end

local function pass(root: Instance, nudge: number?): number
	local amount = nudge or DEFAULT_NUDGE
	local buckets: { [string]: { Face } } = {}
	local faces: { Face } = {}
	for _, d in root:GetDescendants() do
		-- A SpecialMesh/BlockMesh reshapes the part (e.g. sphere blobs), so its
		-- box faces aren't what renders: leave those alone.
		if d:IsA("BasePart") and d.Transparency < 0.95 and not d:FindFirstChildWhichIsA("DataModelMesh") then
			collectFaces(d, faces)
		end
	end
	for _, f in faces do
		local key = bucketKey(f.n, f.d)
		local list = buckets[key]
		if not list then
			list = {}
			buckets[key] = list
		end
		table.insert(list, f)
	end

	-- Per face direction, the largest layer a part needs.
	local moves: { [BasePart]: { { n: Vector3, layer: number } } } = {}
	local function addMove(part: BasePart, n: Vector3, layer: number)
		local list = moves[part]
		if not list then
			list = {}
			moves[part] = list
		end
		for _, existing in list do
			if existing.n:Dot(n) > 0.99 then
				existing.layer = math.max(existing.layer, layer)
				return
			end
		end
		table.insert(list, { n = n, layer = layer })
	end

	-- Faces within PLANE_EPSILON can round into adjacent d-buckets: merge
	-- each bucket with its +1 neighbour so those pairs are still compared.
	local merged: { [string]: { Face } } = {}
	for key, list in buckets do
		local nx, ny, nz, dk = string.match(key, "^(-?%d+),(-?%d+),(-?%d+)|(-?%d+)$")
		local nextKey = ("%s,%s,%s|%d"):format(nx, ny, nz, tonumber(dk) + 1)
		local combined = table.clone(list)
		for _, f in buckets[nextKey] or {} do
			table.insert(combined, f)
		end
		merged[key] = combined
	end

	for _, list in merged do
		if #list > 1 then
			-- Sort-and-sweep along one in-plane axis: faces whose extents along
			-- it don't overlap can't overlap at all, so a voxel map's thousands
			-- of same-height faces aren't compared all-pairs.
			local n0 = list[1].n
			local t = n0:Cross(if math.abs(n0.Y) < 0.9 then Vector3.yAxis else Vector3.xAxis).Unit
			local lo: { [Face]: number } = {}
			local hi: { [Face]: number } = {}
			for _, f in list do
				local c, r = project(f, t)
				lo[f], hi[f] = c - r, c + r
			end
			table.sort(list, function(x, y)
				return lo[x] < lo[y]
			end)
			-- Overlap graph within this plane.
			local adjacent: { [Face]: { Face } } = {}
			for i = 1, #list - 1 do
				local a = list[i]
				for j = i + 1, #list do
					local b = list[j]
					if lo[b] > hi[a] - MIN_OVERLAP then
						break
					end
					if
						a.part ~= b.part
						and math.abs(a.d - b.d) < PLANE_EPSILON
						and a.n:Dot(b.n) > 0.99
						and overlaps(a, b)
					then
						adjacent[a] = adjacent[a] or {}
						adjacent[b] = adjacent[b] or {}
						table.insert(adjacent[a], b)
						table.insert(adjacent[b], a)
					end
				end
			end
			-- Greedy layering, biggest face first (it stays put at layer 0):
			-- each face takes the lowest layer none of its overlaps hold, so
			-- a chain of rail segments alternates 0/1 instead of climbing.
			local order = {}
			for f in adjacent do
				table.insert(order, f)
			end
			table.sort(order, function(x, y)
				return x.area > y.area
			end)
			local layerOf: { [Face]: number } = {}
			for _, f in order do
				local used = {}
				for _, other in adjacent[f] do
					local l = layerOf[other]
					if l then
						used[l] = true
					end
				end
				local layer = 0
				while used[layer] do
					layer += 1
				end
				layerOf[f] = layer
				if layer > 0 then
					addMove(f.part, f.n, layer)
				end
			end
		end
	end

	local moved = 0
	for part, list in moves do
		local offset = Vector3.zero
		for _, m in list do
			offset += m.n * m.layer
		end
		if offset.Magnitude < 0.5 then
			offset = list[1].n * list[1].layer -- opposite faces cancel: pick one side
		end
		part.CFrame += offset * amount
		moved += 1
	end
	return moved
end

-- Repeats until clean: in a stack of 3+ coplanar faces, one nudge can leave
-- the rest still fighting (each pass moves them a further `nudge`).
function ZFight.fix(root: Instance, nudge: number?): number
	local total = 0
	for _ = 1, 4 do
		local moved = pass(root, nudge)
		total += moved
		if moved == 0 then
			break
		end
	end
	return total
end

return ZFight
