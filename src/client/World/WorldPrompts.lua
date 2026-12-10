-- Client side of the hub world (see server/World/WorldBuilder):
--   * ProximityPrompts tagged TaskId run the same path as the TaskBar card
--   * ProximityPrompts tagged OpenPanel open that UI panel
--   * ProximityPrompts with TeleportZone ask the server to teleport
--     (World/ZoneService validates pad distance + unlock)
--   * parts tagged "Floating" bob and spin locally
--   * requires ZoneClient (gates, zone looks) and WorldBoards (leaderboards)

local CollectionService = game:GetService("CollectionService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)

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
		return
	end
	local zoneId = prompt:GetAttribute("TeleportZone")
	if type(zoneId) == "string" then
		Net.get("ZoneTeleport"):FireServer(zoneId)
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
	local camera = workspace.CurrentCamera
	local eye = if camera then camera.CFrame.Position else Vector3.zero
	for part, base in floating do
		if (base.Position - eye).Magnitude > 350 then
			continue -- other zones: no need to animate what nobody sees
		end
		local bob = part:GetAttribute("Bob") or 0
		local speed = part:GetAttribute("Spin") or 0
		part.CFrame = base * CFrame.new(0, math.sin(t * 1.5 + base.X * 0.1) * bob, 0) * CFrame.Angles(0, t * speed, 0)
	end
end)

for _, name in { "ZoneClient", "WorldBoards" } do
	local ok, err = pcall(require, script.Parent:WaitForChild(name))
	if not ok then
		warn(("[WorldPrompts] %s failed: %s"):format(name, tostring(err)))
	end
end

return {}
