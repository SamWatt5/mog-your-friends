-- Small builders shared by WorldBuilder / ZoneBuilder: anchored parts,
-- billboards, prompts, signs, floating decorations and Creator Store
-- decor cloned from ServerStorage.WorldAssets (with a fallback when an
-- asset is missing, so the world always builds).

local CollectionService = game:GetService("CollectionService")
local ServerStorage = game:GetService("ServerStorage")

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

-- Horizontal disc (cylinder lying on its side) whose top face is at topY.
function WorldKit.disc(name: string, center: Vector3, radius: number, thickness: number, topY: number, props: { [string]: any }): BasePart
	props.ClassName = "Part"
	props.Shape = Enum.PartType.Cylinder
	props.Name = name
	props.Size = Vector3.new(thickness, radius * 2, radius * 2)
	props.CFrame = CFrame.new(center.X, topY - thickness / 2, center.Z) * CFrame.Angles(0, 0, math.rad(90))
	return WorldKit.part(props)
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

-- Glowing neon sign: a dark slab with a neon border and big text on both faces.
-- `cframe` is the sign centre; its front (LookVector) faces the reader.
function WorldKit.sign(parent: Instance, text: string, cframe: CFrame, size: Vector2, color: Color3, subtext: string?): BasePart
	local board = WorldKit.part({
		Name = "Sign",
		Size = Vector3.new(size.X, size.Y, 0.8),
		CFrame = cframe,
		Color = Color3.fromRGB(20, 16, 30),
		Material = Enum.Material.SmoothPlastic,
		CanTouch = false,
		Parent = parent,
	})
	WorldKit.frame(parent, cframe, size, 0.5, 1, color)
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
			color,
			Enum.Font.FredokaOne
		)
		main.TextStrokeColor3 = Color3.new(0, 0, 0)
		main.TextStrokeTransparency = 0
		if subtext then
			local sub = WorldKit.label(gui, subtext, UDim2.fromScale(0.92, 0.26), UDim2.fromScale(0.04, 0.68), Color3.fromRGB(240, 235, 250))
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

-- Clones ServerStorage.WorldAssets[assetName] (pivot = bottom centre),
-- scales it and places its pivot at `cframe`. Returns nil when the asset
-- isn't in the place (caller decides on a fallback).
function WorldKit.asset(assetName: string, cframe: CFrame, parent: Instance, options: DecorOptions?): Model?
	local opts = options or {}
	local source = assetsFolder and assetsFolder:FindFirstChild(assetName)
	if not source or not source:IsA("Model") then
		return nil
	end
	local model = source:Clone()
	model.Name = opts.name or assetName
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
			local leafy = d.Material == Enum.Material.LeafyGrass
				or d.Name:lower():find("canopy") ~= nil
				or d.Name:lower():find("lea") ~= nil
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

return WorldKit
