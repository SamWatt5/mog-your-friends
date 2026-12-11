-- The "Pet Incubator" hub station (voxel art, Shared.Voxel): a glowing
-- nest with a giant cracked egg, three display pets and a ProximityPrompt tagged OpenPanel = "Pets"
-- (client WorldPrompts opens the PetPanel).
--
-- West side of the plaza, clear of the stations, the Reward pad and the
-- gym teleport pad. Parented straight to workspace (not workspace.World)
-- so a WorldBuilder rebuild doesn't wipe it; building again replaces it.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Voxel = require(ReplicatedStorage.Shared.Voxel)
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
			local plinth = Voxel.grid()
			plinth:cylinder(0, 0, 0, 1, 2.6, "stone")
			plinth:cylinder(0, 0, 2, 2, 2.6, "top")
			plinth:build({
				parent = model,
				name = "PetPlinth",
				unit = 0.4,
				centered = true,
				origin = CFrame.new(spot.X, FLOOR_Y + 0.7, spot.Z),
				palette = { stone = Color3.fromRGB(52, 42, 72), top = Color3.fromRGB(74, 62, 100) },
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

	-- Voxel base + neon rim (1-stud cells) and a chunky straw nest ring.
	local top = FLOOR_Y + 0.7
	do
		local g = Voxel.grid()
		g:cylinder(0, 0, 0, 0, 9.4, "glow")
		g:cylinder(0, 0, 0, 0, 8.6, "base")
		local _, parts = g:build({
			unit = 1,
			centered = true,
			origin = CFrame.new(center.X, top - 1, center.Z),
			palette = {
				base = Color3.fromRGB(36, 28, 50),
				glow = { color = ACCENT, material = Enum.Material.Neon, jitter = 0 },
			},
		})
		-- Keep the old names: the biggest base block is "Base", the biggest
		-- rim block "Glow"; the other steps are their children.
		local mains: { [string]: BasePart } = {}
		table.sort(parts, function(x, y)
			return x.Size.X * x.Size.Z > y.Size.X * y.Size.Z
		end)
		for _, p in parts do
			local name = if p.Name == "glow" then "Glow" else "Base"
			p.Name = name
			if p.Name == "Glow" then
				p.CastShadow = false
			end
			if mains[name] then
				p.Parent = mains[name]
			else
				mains[name] = p
				p.Parent = model
			end
		end

		local nest = Voxel.grid()
		for x = -5, 4 do
			for z = -5, 4 do
				local ring = math.abs(math.sqrt((x + 0.5) ^ 2 + (z + 0.5) ^ 2) - 3.2)
				if ring <= 1.15 then
					nest:set(x, 0, z, "straw2")
					if ring <= 0.75 then
						nest:set(x, 1, z, "straw")
					end
				end
			end
		end
		nest:build({
			parent = model,
			name = "Nest",
			unit = 1,
			origin = CFrame.new(center.X, top, center.Z),
			collide = false,
			palette = { straw = Color3.fromRGB(206, 156, 84), straw2 = Color3.fromRGB(170, 120, 60) },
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

	-- Giant voxel egg (0.5-stud cells) with pastel spots and a zig-zag
	-- crack band. The biggest shell block is "Egg" (billboard, light and
	-- sparkles hang on it); the rest of the egg are its children.
	local eggCenter = center + Vector3.new(0, top + 3.6, 0)
	local egg: BasePart
	do
		local u = 0.5
		local g = Voxel.grid()
		-- egg shape: wider at the bottom (y in cells, 0 = centre)
		for y = -7, 6 do
			local t = y / 6.6
			local r = 5 * math.sqrt(math.max(0, 1 - t * t)) * (1 - 0.12 * t)
			g:cylinder(0, 0, y, y, r, "shell")
		end
		local spotKeys = { "spotA", "spotB", "spotC", "spotD" }
		for i = 1, 8 do
			local a = i * 2.4
			local y = (i % 3 - 1) * 3
			local bx, bz = math.round(math.cos(a) * 4.6), math.round(math.sin(a) * 4.6)
			for dx = -1, 1 do
				for dy = -1, 1 do
					for dz = -1, 1 do
						local x, yy, z = bx + dx, y + dy, bz + dz
						if g:get(x, yy, z) == "shell" then
							g:set(x, yy, z, spotKeys[i % #spotKeys + 1])
						end
					end
				end
			end
		end
		-- crack: a zig-zag band of dark cells on the shell's outer ring
		-- (zig and zag by side, so the band stays a few long runs)
		for x = -6, 6 do
			for z = -6, 6 do
				local crackY = if (x >= 0) == (z >= 0) then 2 else 3
				if g:get(x, crackY, z) and not (g:get(x + 1, crackY, z) and g:get(x - 1, crackY, z) and g:get(x, crackY, z + 1) and g:get(x, crackY, z - 1)) then
					g:set(x, crackY, z, "crack")
				end
			end
		end
		local _, parts = g:build({
			unit = u,
			origin = CFrame.new(eggCenter - Vector3.new(u, u, u) / 2),
			collide = false,
			palette = {
				shell = EGG_COLOR,
				spotA = UITheme.Colors.Magenta,
				spotB = UITheme.Colors.Violet,
				spotC = ACCENT,
				spotD = UITheme.Colors.Gold,
				crack = { color = Color3.fromRGB(60, 40, 70), jitter = 0 },
			},
		})
		local biggest = parts[1]
		for _, p in parts do
			if p.Name == "shell" and p.Size.X * p.Size.Y * p.Size.Z > biggest.Size.X * biggest.Size.Y * biggest.Size.Z then
				biggest = p
			end
		end
		egg = biggest
		egg.Name = "Egg"
		egg.Parent = model
		for _, p in parts do
			if p ~= egg then
				p.Parent = egg
			end
		end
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
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- prompt + nest stream in together
	ZFight.fix(model) -- nest/glow layers share faces
	model.Parent = workspace
	task.spawn(placeDisplayPets, model, center)
	return model
end

PetIncubator.build()

return PetIncubator
