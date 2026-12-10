-- Live 3D pet icons: a ViewportFrame holding a clone of the pet's template
-- from ReplicatedStorage.PetTemplates (built by server/Pets/PetModels).
-- Falls back to the pet's imageId, then its emoji, and swaps in the 3D
-- model if the templates replicate later.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local PetConfig = require(ReplicatedStorage.Shared.Config.PetConfig)

local PetViewport = {}

local spinning: { [Model]: { vpf: ViewportFrame, angle: number } } = setmetatable({}, { __mode = "k" }) :: any
local pending: { [ViewportFrame]: string } = setmetatable({}, { __mode = "k" }) :: any

local function templateFor(petId: string): Model?
	local folder = ReplicatedStorage:FindFirstChild("PetTemplates")
	local template = folder and folder:FindFirstChild(petId)
	return if template and template:IsA("Model") then template else nil
end

local function fill(vpf: ViewportFrame, petId: string, spin: boolean): boolean
	local template = templateFor(petId)
	if not template then
		return false
	end
	local fallback = vpf:FindFirstChild("Fallback")
	if fallback then
		fallback:Destroy()
	end
	local model = template:Clone()
	model:PivotTo(CFrame.new())
	model.Parent = vpf

	local height = model:GetAttribute("Height") or 2
	local camera = Instance.new("Camera")
	camera.FieldOfView = 30
	local target = Vector3.new(0, height * 0.5, 0)
	camera.CFrame = CFrame.lookAt(target + Vector3.new(height * 0.9, height * 0.55, -height * 2.4), target)
	camera.Parent = vpf
	vpf.CurrentCamera = camera
	if spin then
		spinning[model] = { vpf = vpf, angle = 0 }
	end
	return true
end

-- props: Size/Position/AnchorPoint/ZIndex/LayoutOrder/Parent...; spin = slow turntable.
function PetViewport.new(petId: string, props: { [string]: any }, spin: boolean?): ViewportFrame
	local vpf = Instance.new("ViewportFrame")
	vpf.BackgroundTransparency = 1
	vpf.Ambient = Color3.fromRGB(170, 160, 190)
	vpf.LightColor = Color3.fromRGB(255, 250, 240)
	vpf.LightDirection = Vector3.new(-0.5, -1, 0.8)
	local parent = props.Parent
	for key, value in props do
		if key ~= "Parent" then
			(vpf :: any)[key] = value
		end
	end

	if not fill(vpf, petId, spin == true) then
		local def = PetConfig.get(petId)
		local fallback: GuiObject
		if def and def.imageId then
			local image = Instance.new("ImageLabel")
			image.Image = def.imageId
			image.ScaleType = Enum.ScaleType.Fit
			fallback = image
		else
			local label = Instance.new("TextLabel")
			label.Text = def and def.emoji or "🐾"
			label.TextScaled = true
			label.Font = Enum.Font.FredokaOne
			fallback = label
		end
		fallback.Name = "Fallback"
		fallback.BackgroundTransparency = 1
		fallback.Size = UDim2.fromScale(1, 1)
		fallback.ZIndex = vpf.ZIndex
		fallback.Parent = vpf
		pending[vpf] = petId
		vpf:SetAttribute("Spin", spin == true)
	end
	vpf.Parent = parent
	return vpf
end

-- Templates arriving after the UI was built.
local function watchTemplates(folder: Instance)
	folder.ChildAdded:Connect(function(child)
		for vpf, petId in pending do
			if petId == child.Name and vpf.Parent then
				pending[vpf] = nil
				fill(vpf, petId, vpf:GetAttribute("Spin") == true)
			end
		end
	end)
	for vpf, petId in pending do
		if vpf.Parent and fill(vpf, petId, vpf:GetAttribute("Spin") == true) then
			pending[vpf] = nil
		end
	end
end
local existing = ReplicatedStorage:FindFirstChild("PetTemplates")
if existing then
	watchTemplates(existing)
else
	local connection
	connection = ReplicatedStorage.ChildAdded:Connect(function(child)
		if child.Name == "PetTemplates" then
			connection:Disconnect()
			task.defer(watchTemplates, child)
		end
	end)
end

RunService.RenderStepped:Connect(function(dt)
	for model, entry in spinning do
		if not model.Parent then
			spinning[model] = nil
		elseif entry.vpf.Visible then
			entry.angle += dt * 1.2
			model:PivotTo(CFrame.Angles(0, entry.angle, 0))
		end
	end
end)

return PetViewport
