-- Client side of the hub world (see server/World/WorldBuilder):
--   * ProximityPrompts tagged TaskId run the same path as the TaskBar card
--   * ProximityPrompts tagged OpenPanel open that UI panel
--   * parts tagged "Floating" bob and spin locally

local CollectionService = game:GetService("CollectionService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local RunService = game:GetService("RunService")

local TaskBar = require(script.Parent.Parent.UI.TaskBar)
local Panels = require(script.Parent.Parent.UI.Panels)

ProximityPromptService.PromptTriggered:Connect(function(prompt)
	local taskId = prompt:GetAttribute("TaskId")
	if taskId then
		TaskBar.trigger(taskId)
		return
	end
	local panel = prompt:GetAttribute("OpenPanel")
	if panel then
		Panels.open(panel)
	end
end)

local floating: { [BasePart]: CFrame } = {}

local function track(part: Instance)
	if part:IsA("BasePart") then
		floating[part] = part.CFrame
	end
end
for _, part in CollectionService:GetTagged("Floating") do
	track(part)
end
CollectionService:GetInstanceAddedSignal("Floating"):Connect(track)
CollectionService:GetInstanceRemovedSignal("Floating"):Connect(function(part)
	floating[part] = nil
end)

RunService.RenderStepped:Connect(function()
	local t = os.clock()
	for part, base in floating do
		local bob = part:GetAttribute("Bob") or 0
		local speed = part:GetAttribute("Spin") or 0
		part.CFrame = base * CFrame.new(0, math.sin(t * 1.5 + base.X * 0.1) * bob, 0) * CFrame.Angles(0, t * speed, 0)
	end
end)

return {}
