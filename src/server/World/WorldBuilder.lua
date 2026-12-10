-- Builds the hub at server start, entirely from code so it lives in git:
--   * dusk "main character" lighting: bloom, atmosphere, color grading
--   * a neon-ringed spawn plaza
--   * five walk-up grind stations (ProximityPrompts tagged TaskId)
--   * a glowing capsule machine and reward/ascend pads (tagged OpenPanel)
--
-- Prompts are handled on the client (WorldPrompts) so walking up to a
-- station and clicking the TaskBar card share one cooldown and one code
-- path into the server's CompleteTask validation.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TaskConfig = require(ReplicatedStorage.Shared.Config.TaskConfig)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local ModelLoader = require(script.Parent.ModelLoader)

local WorldBuilder = {}

local PLAZA_RADIUS = 70
local STATION_RING = 46
local TASK_ORDER = { "jaw_reps", "mewing", "skincare", "gym", "sleep_schedule" }

local STATION_COLORS = {
	jaw_reps = Color3.fromRGB(255, 120, 60),
	mewing = Color3.fromRGB(120, 200, 255),
	skincare = Color3.fromRGB(110, 240, 170),
	gym = Color3.fromRGB(255, 80, 110),
	sleep_schedule = Color3.fromRGB(170, 120, 255),
}

local function part(props: { [string]: any }): BasePart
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

local function billboard(adornee: BasePart, size: UDim2, offset: Vector3, maxDistance: number?): BillboardGui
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

local function bbLabel(parent: Instance, text: string, size: UDim2, position: UDim2, color: Color3, font: Enum.Font?)
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = size
	label.Position = position
	label.Text = text
	label.TextScaled = true
	label.Font = font or Enum.Font.GothamBlack
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.2
	label.Parent = parent
	return label
end

local function prompt(parent: BasePart, actionText: string, objectText: string, holdSeconds: number?): ProximityPrompt
	local p = Instance.new("ProximityPrompt")
	p.ActionText = actionText
	p.ObjectText = objectText
	p.HoldDuration = holdSeconds or 0
	p.MaxActivationDistance = 12
	p.RequiresLineOfSight = false
	p.Parent = parent
	return p
end

-- Marks a floating decoration to bob/spin. The client animates these
-- (WorldPrompts) so the server doesn't replicate a CFrame every frame.
local function spin(p: BasePart, speed: number, bob: number)
	p:SetAttribute("Spin", speed)
	p:SetAttribute("Bob", bob)
	CollectionService:AddTag(p, "Floating")
end

local function setupLighting()
	Lighting.ClockTime = 16.9 -- golden hour: warm, long shadows, still bright
	Lighting.Brightness = 3
	Lighting.Ambient = Color3.fromRGB(90, 70, 110)
	Lighting.OutdoorAmbient = Color3.fromRGB(150, 120, 170)
	Lighting.EnvironmentDiffuseScale = 0.6
	Lighting.EnvironmentSpecularScale = 0.8
	Lighting.GlobalShadows = true

	for _, child in Lighting:GetChildren() do
		if child:IsA("PostEffect") or child:IsA("Atmosphere") or child:IsA("Sky") then
			child:Destroy()
		end
	end

	local atmosphere = Instance.new("Atmosphere")
	atmosphere.Density = 0.28
	atmosphere.Offset = 0.15
	atmosphere.Color = Color3.fromRGB(200, 150, 230)
	atmosphere.Decay = Color3.fromRGB(110, 60, 140)
	atmosphere.Glare = 0.4
	atmosphere.Haze = 1.2
	atmosphere.Parent = Lighting

	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.5
	bloom.Size = 28
	bloom.Threshold = 1.6
	bloom.Parent = Lighting

	local grade = Instance.new("ColorCorrectionEffect")
	grade.Saturation = 0.18
	grade.Contrast = 0.08
	grade.Brightness = 0.02
	grade.TintColor = Color3.fromRGB(255, 240, 255)
	grade.Parent = Lighting

	local rays = Instance.new("SunRaysEffect")
	rays.Intensity = 0.06
	rays.Spread = 0.6
	rays.Parent = Lighting
end

local function buildGround(world: Folder)
	local baseplate = workspace:FindFirstChild("Baseplate")
	if baseplate and baseplate:IsA("BasePart") then
		baseplate.Color = Color3.fromRGB(34, 26, 46)
		baseplate.Material = Enum.Material.Slate
		for _, child in baseplate:GetChildren() do
			if child:IsA("Texture") or child:IsA("Decal") then
				child:Destroy()
			end
		end
	end

	-- Plaza disc + neon rim.
	part({
		ClassName = "Part",
		Shape = Enum.PartType.Cylinder,
		Name = "Plaza",
		Size = Vector3.new(1, PLAZA_RADIUS * 2, PLAZA_RADIUS * 2),
		CFrame = CFrame.new(0, 0.5, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(48, 38, 66),
		Material = Enum.Material.Marble,
		Parent = world,
	})
	part({
		ClassName = "Part",
		Shape = Enum.PartType.Cylinder,
		Name = "PlazaRim",
		Size = Vector3.new(0.9, PLAZA_RADIUS * 2 + 3, PLAZA_RADIUS * 2 + 3),
		CFrame = CFrame.new(0, 0.4, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = UITheme.Colors.Magenta,
		Material = Enum.Material.Neon,
		Parent = world,
	})
	-- Inner spawn circle.
	part({
		ClassName = "Part",
		Shape = Enum.PartType.Cylinder,
		Name = "SpawnRing",
		Size = Vector3.new(1.1, 26, 26),
		CFrame = CFrame.new(0, 0.55, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = UITheme.Colors.Violet,
		Material = Enum.Material.Neon,
		Parent = world,
	})
	part({
		ClassName = "Part",
		Shape = Enum.PartType.Cylinder,
		Name = "SpawnPad",
		Size = Vector3.new(1.2, 23, 23),
		CFrame = CFrame.new(0, 0.6, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(30, 24, 42),
		Material = Enum.Material.Glass,
		Parent = world,
	})

	local spawn = workspace:FindFirstChildOfClass("SpawnLocation")
	if spawn then
		spawn.Transparency = 1
		spawn.CanCollide = false
		spawn.Position = Vector3.new(0, 1.3, 0)
		for _, child in spawn:GetChildren() do
			if child:IsA("Decal") then
				child:Destroy() -- the default spawn decal is what spammed "Asset type does not match"
			end
		end
	end

	-- Neon pillars around the rim with floating orbs.
	local pillarCount = 12
	for i = 1, pillarCount do
		local angle = (i / pillarCount) * math.pi * 2
		local position = Vector3.new(math.cos(angle) * (PLAZA_RADIUS - 3), 0, math.sin(angle) * (PLAZA_RADIUS - 3))
		local color = i % 2 == 0 and UITheme.Colors.Magenta or UITheme.Colors.Violet
		part({
			Name = "Pillar",
			Size = Vector3.new(3, 16, 3),
			CFrame = CFrame.new(position + Vector3.new(0, 8, 0)),
			Color = Color3.fromRGB(40, 32, 56),
			Material = Enum.Material.Slate,
			Parent = world,
		})
		part({
			Name = "PillarStrip",
			Size = Vector3.new(3.2, 0.6, 3.2),
			CFrame = CFrame.new(position + Vector3.new(0, 15.2, 0)),
			Color = color,
			Material = Enum.Material.Neon,
			Parent = world,
		})
		local orb = part({
			ClassName = "Part",
			Shape = Enum.PartType.Ball,
			Name = "Orb",
			Size = Vector3.new(2.4, 2.4, 2.4),
			CFrame = CFrame.new(position + Vector3.new(0, 19, 0)),
			Color = color,
			Material = Enum.Material.Neon,
			CanCollide = false,
			CastShadow = false,
			Parent = world,
		})
		local light = Instance.new("PointLight")
		light.Color = color
		light.Range = 18
		light.Brightness = 1.5
		light.Parent = orb
		spin(orb, 0, 0.8 + (i % 3) * 0.2)
	end
end

local function buildTitle(world: Folder)
	local anchor = part({
		Name = "TitleAnchor",
		Size = Vector3.new(1, 1, 1),
		CFrame = CFrame.new(0, 48, -PLAZA_RADIUS - 10),
		Transparency = 1,
		CanCollide = false,
		Parent = world,
	})
	local gui = billboard(anchor, UDim2.fromScale(80, 16), Vector3.zero, 600)
	gui.LightInfluence = 0
	local title = bbLabel(gui, "MOG YOUR FRIENDS", UDim2.fromScale(1, 0.7), UDim2.new(), Color3.new(1, 1, 1))
	title.TextStrokeColor3 = UITheme.Colors.Magenta
	title.TextStrokeTransparency = 0
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new(UITheme.Colors.Gold, UITheme.Colors.Magenta)
	gradient.Rotation = 90
	gradient.Parent = title
	bbLabel(gui, "grind · hatch · mog", UDim2.fromScale(1, 0.3), UDim2.fromScale(0, 0.7), UITheme.Colors.TextSecondary, Enum.Font.GothamBold)
end

local function buildStations(world: Folder)
	-- Arc across the north half of the plaza.
	local count = #TASK_ORDER
	for index, taskId in TASK_ORDER do
		local def = TaskConfig[taskId]
		local color = STATION_COLORS[taskId]
		local angle = math.rad(-150 + (index - 1) * (120 / (count - 1)))
		local position = Vector3.new(math.cos(angle) * STATION_RING, 0, math.sin(angle) * STATION_RING)
		local facing = CFrame.lookAt(position, Vector3.new(0, 0, 0))

		local model = Instance.new("Model")
		model.Name = "Station_" .. taskId

		part({
			Name = "Base",
			ClassName = "Part",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(1.4, 16, 16),
			CFrame = CFrame.new(position + Vector3.new(0, 1, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color = Color3.fromRGB(36, 28, 50),
			Material = Enum.Material.SmoothPlastic,
			Parent = model,
		})
		part({
			Name = "Glow",
			ClassName = "Part",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(1.3, 17, 17),
			CFrame = CFrame.new(position + Vector3.new(0, 0.9, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color = color,
			Material = Enum.Material.Neon,
			Parent = model,
		})
		local pedestal = part({
			Name = "Pedestal",
			Size = Vector3.new(5, 4, 5),
			CFrame = facing.Rotation + position + Vector3.new(0, 3.7, 0),
			Color = Color3.fromRGB(52, 42, 72),
			Material = Enum.Material.Marble,
			Parent = model,
		})
		local gem = part({
			Name = "Gem",
			Size = Vector3.new(2.6, 2.6, 2.6),
			CFrame = CFrame.new(position + Vector3.new(0, 8.5, 0)) * CFrame.Angles(math.rad(45), 0, math.rad(45)),
			Color = color,
			Material = Enum.Material.Neon,
			CanCollide = false,
			CastShadow = false,
			Parent = model,
		})
		spin(gem, 1.2, 0.6)
		local light = Instance.new("PointLight")
		light.Color = color
		light.Range = 20
		light.Brightness = 2
		light.Parent = gem

		local sparkles = Instance.new("ParticleEmitter")
		sparkles.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		sparkles.Color = ColorSequence.new(color)
		sparkles.LightEmission = 1
		sparkles.Rate = 6
		sparkles.Lifetime = NumberRange.new(1, 2)
		sparkles.Speed = NumberRange.new(1, 3)
		sparkles.SpreadAngle = Vector2.new(180, 180)
		sparkles.Size = NumberSequence.new(0.4, 0)
		sparkles.Parent = gem

		local gui = billboard(pedestal, UDim2.fromScale(9, 4.5), Vector3.new(0, 9, 0), 90) -- stud-sized: shrinks with distance
		bbLabel(gui, def.icon, UDim2.fromScale(1, 0.45), UDim2.new(), Color3.new(1, 1, 1))
		bbLabel(gui, def.name, UDim2.fromScale(1, 0.3), UDim2.fromScale(0, 0.45), color)
		bbLabel(
			gui,
			("+%d Mog · %ds"):format(def.mogScoreReward, def.cooldownSeconds),
			UDim2.fromScale(1, 0.22),
			UDim2.fromScale(0, 0.76),
			Color3.fromRGB(230, 225, 240),
			Enum.Font.GothamBold
		)

		local p = prompt(pedestal, def.name, def.icon .. " Grind", 0)
		p:SetAttribute("TaskId", taskId)

		model.PrimaryPart = pedestal
		model.Parent = world
	end
end

local function buildPanelPad(world: Folder, name: string, panel: string, label: string, sub: string, color: Color3, position: Vector3, actionText: string)
	local model = Instance.new("Model")
	model.Name = name

	part({
		Name = "Base",
		ClassName = "Part",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.4, 20, 20),
		CFrame = CFrame.new(position + Vector3.new(0, 1, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(36, 28, 50),
		Material = Enum.Material.SmoothPlastic,
		Parent = model,
	})
	part({
		Name = "Glow",
		ClassName = "Part",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.3, 21, 21),
		CFrame = CFrame.new(position + Vector3.new(0, 0.9, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = color,
		Material = Enum.Material.Neon,
		Parent = model,
	})
	local body = part({
		Name = "Body",
		Size = Vector3.new(8, 9, 8),
		CFrame = CFrame.lookAt(position, Vector3.zero).Rotation + position + Vector3.new(0, 6.2, 0),
		Color = Color3.fromRGB(52, 42, 72),
		Material = Enum.Material.Marble,
		Parent = model,
	})
	local dome = part({
		Name = "Dome",
		ClassName = "Part",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(8, 8, 8),
		CFrame = CFrame.new(position + Vector3.new(0, 13.5, 0)),
		Color = color,
		Material = Enum.Material.Glass,
		Transparency = 0.35,
		CanCollide = false,
		Parent = model,
	})
	local core = part({
		Name = "Core",
		ClassName = "Part",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(3.5, 3.5, 3.5),
		CFrame = CFrame.new(position + Vector3.new(0, 13.5, 0)),
		Color = color,
		Material = Enum.Material.Neon,
		CanCollide = false,
		CastShadow = false,
		Parent = model,
	})
	spin(core, 0, 0.5)
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 26
	light.Brightness = 2.5
	light.Parent = core

	local gui = billboard(dome, UDim2.fromScale(12, 4), Vector3.new(0, 7, 0), 150)
	bbLabel(gui, label, UDim2.fromScale(1, 0.62), UDim2.new(), color)
	bbLabel(gui, sub, UDim2.fromScale(1, 0.38), UDim2.fromScale(0, 0.62), Color3.fromRGB(230, 225, 240), Enum.Font.GothamBold)

	local p = prompt(body, actionText, label, 0)
	p:SetAttribute("OpenPanel", panel)

	model.PrimaryPart = body
	model.Parent = world
end

function WorldBuilder.build()
	local existing = workspace:FindFirstChild("World")
	if existing then
		existing:Destroy()
	end
	local world = Instance.new("Folder")
	world.Name = "World"

	setupLighting()
	buildGround(world)
	buildTitle(world)
	buildStations(world)

	-- South side: the machines that open menus.
	buildPanelPad(world, "CapsuleMachine", "Capsules", "CAPSULES", "hatch Auras", UITheme.Colors.Magenta, Vector3.new(0, 0, 44), "Open Capsules")
	buildPanelPad(world, "RewardPad", "Rewards", "FREE GIFTS", "daily + playtime", UITheme.Colors.Success, Vector3.new(-34, 0, 30), "Claim Rewards")
	buildPanelPad(world, "AscendAltar", "Ascend", "ASCEND", "rebirth for x income", UITheme.Colors.Gold, Vector3.new(34, 0, 30), "Ascend")

	world.Parent = workspace

	-- Swap placeholders for the ForgeGUI props (async; keeps primitives on failure).
	ModelLoader.load(world)
end

WorldBuilder.build()

return WorldBuilder
