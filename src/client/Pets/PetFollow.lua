-- Makes everyone's equipped pets follow them, entirely on this client.
--
-- The server only publishes Player attribute "EquippedPets" (comma
-- separated pet ids); each client clones the matching templates from
-- ReplicatedStorage.PetTemplates into a local workspace folder and moves
-- them every frame: trailing behind and beside the owner, hopping while
-- moving, bobbing while idle, turning to face where they're going. No pet
-- part ever replicates, so pets cost no network traffic at all.
--
-- Runs on require.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local folder = Instance.new("Folder")
folder.Name = "MogPetsLocal"
folder.Parent = workspace

-- Formation behind the owner (owner faces -Z).
local SLOTS = {
	Vector3.new(-3.4, 0, 3),
	Vector3.new(3.4, 0, 3),
	Vector3.new(0, 0, 5.4),
}
local FOLLOW_SHARPNESS = 7
local TURN_SHARPNESS = 10
local SNAP_DISTANCE = 60 -- teleports: jump straight there
local CULL_DISTANCE = 300 -- don't animate pets this far from the camera
local FLOAT_HEIGHT = 1.6

type Pet = {
	model: Model,
	root: BasePart,
	petId: string,
	slot: number,
	pos: Vector3?,
	yaw: number,
	hop: number,
	phase: number,
	float: boolean,
	height: number,
	hidden: boolean,
}

local owners: { [Player]: { pets: { Pet }, key: string } } = {}

local function templateFor(petId: string): Model?
	local templates = ReplicatedStorage:FindFirstChild("PetTemplates")
	local template = templates and templates:FindFirstChild(petId)
	return if template and template:IsA("Model") and template.PrimaryPart then template else nil
end

local function clearPets(player: Player)
	local entry = owners[player]
	if entry then
		for _, pet in entry.pets do
			pet.model:Destroy()
		end
		entry.pets = {}
	end
end

local function rebuild(player: Player)
	local key = player:GetAttribute("EquippedPets")
	key = if type(key) == "string" then key else ""
	clearPets(player)
	local entry = owners[player] or { pets = {}, key = "" }
	owners[player] = entry
	entry.key = key
	local slot = 0
	for petId in string.gmatch(key, "[^,]+") do
		local template = templateFor(petId)
		if template and slot < #SLOTS then
			slot += 1
			local model = template:Clone()
			model.Name = player.Name .. "_" .. petId
			local root = model.PrimaryPart :: BasePart
			root.Anchored = true
			model.Parent = folder
			table.insert(entry.pets, {
				model = model,
				root = root,
				petId = petId,
				slot = slot,
				pos = nil,
				yaw = 0,
				hop = 0,
				phase = math.random() * math.pi * 2,
				float = model:GetAttribute("Float") == true,
				height = model:GetAttribute("Height") or 2,
				hidden = false,
			})
		end
	end
end

local function watch(player: Player)
	player:GetAttributeChangedSignal("EquippedPets"):Connect(function()
		rebuild(player)
	end)
	rebuild(player)
end

for _, player in Players:GetPlayers() do
	task.spawn(watch, player)
end
Players.PlayerAdded:Connect(watch)
Players.PlayerRemoving:Connect(function(player)
	clearPets(player)
	owners[player] = nil
end)

-- Templates can replicate after this script starts (or get swapped for
-- uploaded models): rebuild everyone when they change.
local rebuildQueued = false
local function queueRebuild()
	if rebuildQueued then
		return
	end
	rebuildQueued = true
	task.delay(0.5, function()
		rebuildQueued = false
		for player in owners do
			if player.Parent then
				rebuild(player)
			end
		end
	end)
end
local function watchTemplates(templates: Instance)
	templates.ChildAdded:Connect(queueRebuild)
	queueRebuild()
end
local existing = ReplicatedStorage:FindFirstChild("PetTemplates")
if existing then
	watchTemplates(existing)
end
ReplicatedStorage.ChildAdded:Connect(function(child)
	if child.Name == "PetTemplates" then
		watchTemplates(child)
	end
end)

local function setHidden(pet: Pet, hidden: boolean)
	if pet.hidden ~= hidden then
		pet.hidden = hidden
		pet.model.Parent = if hidden then nil else folder
		if hidden then
			pet.pos = nil -- re-appear at the owner, not where it vanished
		end
	end
end

local function lerpAngle(a: number, b: number, t: number): number
	local diff = (b - a + math.pi) % (math.pi * 2) - math.pi
	return a + diff * t
end

RunService.RenderStepped:Connect(function(dt)
	dt = math.min(dt, 0.1)
	local now = os.clock()
	local camera = workspace.CurrentCamera
	local cameraPos = if camera then camera.CFrame.Position else Vector3.zero
	local follow = 1 - math.exp(-FOLLOW_SHARPNESS * dt)
	local turn = 1 - math.exp(-TURN_SHARPNESS * dt)

	for player, entry in owners do
		if #entry.pets == 0 then
			continue
		end
		local character = player.Character
		local hrp = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local alive = hrp and humanoid and humanoid.Health > 0 and hrp:IsA("BasePart")
		local far = alive and ((hrp :: BasePart).Position - cameraPos).Magnitude > CULL_DISTANCE
		for _, pet in entry.pets do
			setHidden(pet, not alive or far == true)
		end
		if not alive or far then
			continue
		end
		local rootPart = hrp :: BasePart
		local hum = humanoid :: Humanoid

		local ownerPos = rootPart.Position
		local look = rootPart.CFrame.LookVector * Vector3.new(1, 0, 1)
		if look.Magnitude < 1e-3 then
			look = Vector3.new(0, 0, -1)
		end
		look = look.Unit
		local basis = CFrame.lookAt(ownerPos, ownerPos + look)
		local groundY = ownerPos.Y - rootPart.Size.Y / 2 - hum.HipHeight
		local ownerYaw = math.atan2(-look.X, -look.Z)

		for _, pet in entry.pets do
			local offset = SLOTS[pet.slot] * math.max(1, pet.height / 2)
			local target = basis:PointToWorldSpace(offset)
			target = Vector3.new(target.X, groundY, target.Z)

			local previous = pet.pos
			if not previous or (previous - target).Magnitude > SNAP_DISTANCE then
				previous = target
			end
			local pos = previous:Lerp(target, follow)
			pet.pos = pos

			local velocity = (pos - previous) / math.max(dt, 1e-3)
			local flat = Vector3.new(velocity.X, 0, velocity.Z)
			local speed = flat.Magnitude
			local desiredYaw = if speed > 1.2 then math.atan2(-flat.X, -flat.Z) else ownerYaw
			pet.yaw = lerpAngle(pet.yaw, desiredYaw, turn)

			local y, lean, squash = 0, 0, 0
			if pet.float then
				y = FLOAT_HEIGHT + math.sin(now * 2 + pet.phase) * 0.35
				lean = math.clamp(speed / 30, 0, 0.25)
			elseif speed > 1.2 then
				pet.hop += dt * math.clamp(speed, 6, 24) * 0.75
				local s = math.abs(math.sin(pet.hop))
				y = s * 0.9 * (pet.height / 2)
				lean = math.clamp(speed / 40, 0, 0.2)
				squash = (1 - s)
			else
				pet.hop = 0
				y = (math.sin(now * 2.2 + pet.phase) * 0.5 + 0.5) * 0.12
			end

			pet.root.CFrame = CFrame.new(pos.X, pos.Y + y, pos.Z)
				* CFrame.Angles(0, pet.yaw, 0)
				* CFrame.Angles(-lean, 0, math.sin(pet.hop * 2) * 0.06 * squash)
		end
	end
end)

return {}
