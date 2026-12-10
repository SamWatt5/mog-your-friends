-- Swaps the primitive station decorations built by WorldBuilder for the
-- ForgeGUI props listed in Shared.Config.ModelAssets.
--
-- Each prop is loaded with InsertService:LoadAsset (yields; one thread per
-- station), fitted to the station disc, anchored and parented under the
-- station model. The ProximityPrompt part (Pedestal / Body) and its
-- billboard are kept: the part just turns invisible and the billboard and
-- floating gem are lifted above the prop. If a load fails the primitive
-- placeholder simply stays as it was.

local CollectionService = game:GetService("CollectionService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ModelAssets = require(ReplicatedStorage.Shared.Config.ModelAssets)

local ModelLoader = {}

local DISC_TOP = 1.7 -- WorldBuilder's Base cylinder: centre y=1, 1.4 thick

local function fetch(id: number): Model?
	local ok, container = pcall(InsertService.LoadAsset, InsertService, id)
	if not ok or not container then
		warn(("[ModelLoader] LoadAsset(%d) failed: %s"):format(id, tostring(container)))
		return nil
	end

	-- LoadAsset wraps the asset in a Model; unwrap a single inner Model.
	local children = container:GetChildren()
	local model: Model
	if #children == 1 and children[1]:IsA("Model") then
		model = children[1] :: Model
		model.Parent = nil
		container:Destroy()
	else
		model = container
	end
	if not model:FindFirstChildWhichIsA("BasePart", true) then
		warn(("[ModelLoader] asset %d has no parts"):format(id))
		model:Destroy()
		return nil
	end
	return model
end

local function prepare(model: Model)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = true
			d.CanTouch = false
			d.Massless = true
		elseif d:IsA("Script") or d:IsA("LocalScript") then
			d:Destroy() -- props are pure geometry
		end
	end
end

-- Uniform scale so the prop is `height` tall but no wider than `footprint`.
local function fit(model: Model, entry: ModelAssets.Entry)
	local size = model:GetExtentsSize()
	local factor = entry.height / math.max(size.Y, 1e-3)
	local wide = math.max(size.X, size.Z) * factor
	if wide > entry.footprint then
		factor *= entry.footprint / wide
	end
	factor *= entry.scale
	model:ScaleTo(model:GetScale() * factor)
end

-- Re-tags a Floating part so the client re-reads its rest CFrame.
local function moveFloating(p: BasePart, cframe: CFrame)
	local tagged = CollectionService:HasTag(p, "Floating")
	if tagged then
		CollectionService:RemoveTag(p, "Floating")
	end
	p.CFrame = cframe
	if tagged then
		CollectionService:AddTag(p, "Floating")
	end
end

local function hide(p: Instance?)
	if p and p:IsA("BasePart") then
		p.Transparency = 1
		p.CanCollide = false
		p.CastShadow = false
	end
end

local function place(station: Model, key: string, entry: ModelAssets.Entry)
	local anchor = station.PrimaryPart -- Pedestal (stations) / Body (pads); holds the prompt
	local disc = station:FindFirstChild("Base")
	if not anchor or not disc or not disc:IsA("BasePart") then
		warn(("[ModelLoader] %s has no anchor/base"):format(station.Name))
		return
	end

	local model = fetch(entry.id)
	if not model then
		return
	end
	model.Name = "Prop_" .. key
	prepare(model)
	fit(model, entry)

	-- Re-pivot at the world-axis bounding-box bottom-centre, then drop that
	-- onto the disc facing the plaza.
	model.PrimaryPart = nil
	local boxCFrame, extents = model:GetBoundingBox()
	model.WorldPivot = CFrame.new(boxCFrame.Position - Vector3.new(0, extents.Y / 2, 0))
	local facing = anchor.CFrame.Rotation
	local base = Vector3.new(disc.Position.X, DISC_TOP, disc.Position.Z)
	model:PivotTo(CFrame.new(base) * facing * CFrame.new(entry.offset) * CFrame.Angles(0, math.rad(entry.rotationY), 0))
	model.Parent = station

	local top = DISC_TOP + entry.offset.Y + extents.Y

	-- The prompt part stays (invisible) so ProximityPrompts keep working.
	hide(anchor)
	local gem = station:FindFirstChild("Gem")
	if gem and gem:IsA("BasePart") then
		moveFloating(gem, CFrame.new(base.X, top + 3, base.Z) * gem.CFrame.Rotation)
	end
	local dome = station:FindFirstChild("Dome")
	local core = station:FindFirstChild("Core")
	hide(dome)
	if core and core:IsA("BasePart") then
		core.Transparency = 1 -- keep its PointLight glowing at the prop
	end

	-- Lift the billboard above the prop (+ gem on stations).
	local holder = if dome then dome else anchor
	local gui = holder:FindFirstChildOfClass("BillboardGui")
	if gui and holder:IsA("BasePart") then
		local clearance = if gem then 7.5 else 4.5
		gui.StudsOffsetWorldSpace = Vector3.new(0, top + clearance - holder.Position.Y, 0)
	end
end

function ModelLoader.load(world: Instance)
	for _, station in world:GetChildren() do
		if not station:IsA("Model") then
			continue
		end
		local key = station.Name:match("^Station_(.+)$") or station.Name
		local entry = ModelAssets[key]
		if entry and entry.id and entry.id > 0 then
			task.spawn(place, station, key, entry)
		end
	end
end

return ModelLoader
