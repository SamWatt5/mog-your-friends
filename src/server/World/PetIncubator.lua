-- The "Pet Incubator" hub station: a glowing nest with a giant cracked
-- egg, three display pets and a ProximityPrompt tagged OpenPanel = "Pets"
-- (client WorldPrompts opens the PetPanel).
--
-- West side of the plaza, clear of the stations, the Reward pad and the
-- gym teleport pad. Parented straight to workspace (not workspace.World)
-- so a WorldBuilder rebuild doesn't wipe it; building again replaces it.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ZFight = require(ReplicatedStorage.Shared.ZFight)

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local PetIncubator = {}

PetIncubator.POSITION = Vector3.new(-52, 0, 12)
local FLOOR_Y = 1 -- plaza top
local DISPLAY_PETS = { "gym_rat", "sigma_seal", "mogfather_lion" }

local EGG_COLOR = Color3.fromRGB(255, 245, 225)
local ACCENT = Color3.fromRGB(120, 230, 255)

local function part(props: { [string]: any }): BasePart
	local p = Instance.new(props.ClassName or "Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	local parent = props.Parent
	for key, value in props do
		if key ~= "ClassName" and key ~= "Parent" and key ~= "Ellipsoid" then
			(p :: any)[key] = value
		end
	end
	if props.Ellipsoid then
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = p
	end
	p.Parent = parent
	return p
end

local function label(parent: Instance, text: string, size: UDim2, position: UDim2, color: Color3, font: Enum.Font)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = size
	l.Position = position
	l.Text = text
	l.TextScaled = true
	l.Font = font
	l.TextColor3 = color
	l.TextStrokeTransparency = 0.2
	l.Parent = parent
end

local function placeDisplayPets(model: Model, center: Vector3)
	local templates = ReplicatedStorage:WaitForChild("PetTemplates", 20)
	if not templates or not model.Parent then
		return
	end
	for i, petId in DISPLAY_PETS do
		local template = templates:FindFirstChild(petId)
		if template and template:IsA("Model") then
			local angle = math.rad(-60 + (i - 1) * 60) -- arc on the plaza-facing side
			local offset = Vector3.new(math.cos(angle) * 6.5, 0, math.sin(angle) * 6.5)
			local spot = center + offset
			part({
				Name = "PetPlinth",
				ClassName = "Part",
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(1.2, 3, 3),
				CFrame = CFrame.new(spot.X, FLOOR_Y + 1.3, spot.Z) * CFrame.Angles(0, 0, math.rad(90)),
				Color = Color3.fromRGB(52, 42, 72),
				Material = Enum.Material.Marble,
				Parent = model,
			})
			local pet = template:Clone()
			local base = Vector3.new(spot.X, FLOOR_Y + 1.9, spot.Z)
			-- Face the plaza centre.
			pet:PivotTo(CFrame.lookAt(base, Vector3.new(0, base.Y, 0)))
			pet.Parent = model
		end
	end
end

function PetIncubator.build(): Model
	local existing = workspace:FindFirstChild("PetIncubator")
	if existing then
		existing:Destroy()
	end
	local center = PetIncubator.POSITION
	local model = Instance.new("Model")
	model.Name = "PetIncubator"

	part({
		Name = "Base",
		ClassName = "Part",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.4, 18, 18),
		CFrame = CFrame.new(center + Vector3.new(0, FLOOR_Y, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(36, 28, 50),
		Material = Enum.Material.SmoothPlastic,
		Parent = model,
	})
	part({
		Name = "Glow",
		ClassName = "Part",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.3, 19, 19),
		CFrame = CFrame.new(center + Vector3.new(0, FLOOR_Y - 0.1, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = ACCENT,
		Material = Enum.Material.Neon,
		Parent = model,
	})

	-- Nest: a ring of chunky straw-coloured blobs.
	local top = FLOOR_Y + 0.7
	for i = 0, 11 do
		local a = i / 12 * math.pi * 2
		part({
			Name = "Nest",
			Size = Vector3.new(2.4, 1.4, 2.4),
			CFrame = CFrame.new(center + Vector3.new(math.cos(a) * 3.1, top + 0.55, math.sin(a) * 3.1)),
			Color = if i % 2 == 0 then Color3.fromRGB(200, 150, 80) else Color3.fromRGB(170, 120, 60),
			Material = Enum.Material.Fabric,
			Ellipsoid = true,
			Parent = model,
		})
	end

	-- The prompt holder: an invisible core inside the nest.
	local body = part({
		Name = "Body",
		Size = Vector3.new(5, 6, 5),
		CFrame = CFrame.lookAt(center + Vector3.new(0, top + 3, 0), Vector3.new(0, top + 3, 0)),
		Transparency = 1,
		CanCollide = true,
		Parent = model,
	})

	-- Giant egg with pastel spots and a zig-zag crack band.
	local eggCenter = center + Vector3.new(0, top + 3.6, 0)
	local egg = part({
		Name = "Egg",
		Size = Vector3.new(5, 6.6, 5),
		CFrame = CFrame.new(eggCenter),
		Color = EGG_COLOR,
		Material = Enum.Material.SmoothPlastic,
		Ellipsoid = true,
		CanCollide = false,
		Parent = model,
	})
	local spotColors = { UITheme.Colors.Magenta, UITheme.Colors.Violet, ACCENT, UITheme.Colors.Gold }
	for i = 1, 8 do
		local a = i * 2.4
		local y = (i % 3 - 1) * 1.6
		local r = 2.45 * math.sqrt(math.max(0, 1 - (y / 3.3) ^ 2))
		local pos = eggCenter + Vector3.new(math.cos(a) * r, y, math.sin(a) * r)
		part({
			Name = "Spot",
			Size = Vector3.new(1.2, 1.2, 0.3),
			CFrame = CFrame.lookAt(pos, pos + (pos - eggCenter)),
			Color = spotColors[i % #spotColors + 1],
			Material = Enum.Material.SmoothPlastic,
			Ellipsoid = true,
			CanCollide = false,
			Parent = model,
		})
	end
	for i = 0, 15 do
		local a = i / 16 * math.pi * 2
		local y = 0.9 + (if i % 2 == 0 then 0.35 else -0.35)
		local r = 2.5 * math.sqrt(1 - (y / 3.3) ^ 2)
		local pos = eggCenter + Vector3.new(math.cos(a) * r, y, math.sin(a) * r)
		part({
			Name = "Crack",
			Size = Vector3.new(1.1, 0.16, 0.14),
			CFrame = CFrame.lookAt(pos, pos + (pos - eggCenter)) * CFrame.Angles(0, 0, math.rad(if i % 2 == 0 then 35 else -35)),
			Color = Color3.fromRGB(60, 40, 70),
			CanCollide = false,
			Parent = model,
		})
	end
	local light = Instance.new("PointLight")
	light.Color = ACCENT
	light.Range = 24
	light.Brightness = 2
	light.Parent = egg

	local sparkles = Instance.new("ParticleEmitter")
	sparkles.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparkles.Color = ColorSequence.new(ACCENT, UITheme.Colors.Magenta)
	sparkles.LightEmission = 1
	sparkles.Rate = 8
	sparkles.Lifetime = NumberRange.new(1, 2)
	sparkles.Speed = NumberRange.new(1, 3)
	sparkles.SpreadAngle = Vector2.new(180, 180)
	sparkles.Size = NumberSequence.new(0.5, 0)
	sparkles.Parent = egg

	-- Floating heart gem above, animated client-side by WorldPrompts.
	local gem = part({
		Name = "Gem",
		Size = Vector3.new(2, 2, 2),
		CFrame = CFrame.new(eggCenter + Vector3.new(0, 5.5, 0)) * CFrame.Angles(math.rad(45), 0, math.rad(45)),
		Color = UITheme.Colors.Magenta,
		Material = Enum.Material.Neon,
		CanCollide = false,
		CastShadow = false,
		Parent = model,
	})
	gem:SetAttribute("Spin", 1.2)
	gem:SetAttribute("Bob", 0.6)
	CollectionService:AddTag(gem, "Floating")

	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromScale(12, 4)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 10, 0)
	gui.LightInfluence = 0
	gui.MaxDistance = 150
	gui.Adornee = egg
	gui.Parent = egg
	label(gui, "PET INCUBATOR", UDim2.fromScale(1, 0.62), UDim2.new(), ACCENT, Enum.Font.FredokaOne)
	label(gui, "hatch Mog Minions 🐾", UDim2.fromScale(1, 0.38), UDim2.fromScale(0, 0.62), Color3.fromRGB(230, 225, 240), Enum.Font.FredokaOne)

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Hatch Pets"
	prompt.ObjectText = "Pet Incubator"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("OpenPanel", "Pets")
	prompt.Parent = body

	model.PrimaryPart = body
	ZFight.fix(model) -- nest/glow layers share faces
	model.Parent = workspace
	task.spawn(placeDisplayPets, model, center)
	return model
end

PetIncubator.build()

return PetIncubator
