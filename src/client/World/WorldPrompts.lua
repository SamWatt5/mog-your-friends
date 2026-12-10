-- Client side of the hub world (see server/World/WorldBuilder):
--   * ProximityPrompts tagged TaskId run the same path as the TaskBar card
--   * ProximityPrompts tagged OpenPanel open that UI panel
--   * ProximityPrompts with TeleportZone ask the server to teleport
--     (World/ZoneService validates pad distance + unlock)
--   * parts tagged "Floating" bob and spin locally
--   * every prompt reacts: pop/teleport whoosh + a local neon ring pulse
--   * requires ZoneClient (gates, zone looks) and WorldBoards (leaderboards)

local CollectionService = game:GetService("CollectionService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)

local TweenService = game:GetService("TweenService")

local TaskBar = require(script.Parent.Parent.UI.TaskBar)
local Panels = require(script.Parent.Parent.UI.Panels)
local Sound = require(script.Parent.Parent.Sound)

-- Local-only "you did it" ring: a flat neon disc that expands and fades
-- under the station whose prompt fired. Never replicates.
local pulseFolder = Instance.new("Folder")
pulseFolder.Name = "PromptPulses"
pulseFolder.Parent = workspace

local PULSE_INFO = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local function promptPosition(prompt: ProximityPrompt): Vector3?
	local parent = prompt.Parent
	if parent and parent:IsA("Attachment") then
		return parent.WorldPosition
	elseif parent and parent:IsA("BasePart") then
		return parent.Position
	elseif parent and parent:IsA("Model") then
		return parent:GetPivot().Position
	end
	return nil
end

local function pulse(prompt: ProximityPrompt, color: Color3?)
	local at = promptPosition(prompt)
	if not at then
		return
	end
	local disc = Instance.new("Part")
	disc.Name = "Pulse"
	disc.Shape = Enum.PartType.Cylinder
	disc.Anchored = true
	disc.CanCollide = false
	disc.CanQuery = false
	disc.CanTouch = false
	disc.CastShadow = false
	disc.Material = Enum.Material.Neon
	disc.Color = color or Color3.fromRGB(255, 220, 90)
	disc.Transparency = 0.35
	disc.Size = Vector3.new(0.15, 2, 2)
	-- Cylinder axis is X: lay it flat.
	disc.CFrame = CFrame.new(at) * CFrame.Angles(0, 0, math.rad(90))
	disc.Parent = pulseFolder
	TweenService:Create(disc, PULSE_INFO, { Size = Vector3.new(0.15, 9, 9), Transparency = 1 }):Play()
	task.delay(PULSE_INFO.Time + 0.05, function()
		disc:Destroy()
	end)
end

-- Holding a prompt gives a soft press tick; firing one pops.
ProximityPromptService.PromptButtonHoldBegan:Connect(function()
	Sound.play("press")
end)

ProximityPromptService.PromptTriggered:Connect(function(prompt)
	local zoneTarget = prompt:GetAttribute("TeleportZone")
	Sound.play(if type(zoneTarget) == "string" then "teleport" else "pop")
	pulse(prompt, if type(zoneTarget) == "string" then Color3.fromRGB(120, 200, 255) else nil)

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
