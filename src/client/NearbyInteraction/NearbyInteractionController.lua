-- Shows a small action menu when the local player triggers another
-- player's "MogInteract" ProximityPrompt (see NearbyInteractionService).
-- The server already picked the target for us; this just lets the
-- player choose what to do with them.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)

local showInteractMenuRemote = Net.get("ShowInteractMenu")
local requestBattleRemote = Net.get("RequestBattle")
local requestRhythmBattleRemote = Net.get("RequestRhythmBattle")
local requestTradeRemote = Net.get("RequestTrade")

local NearbyInteractionController = {}

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "NearbyInteractionUI"
screenGui.ResetOnSpawn = false
screenGui.Parent = playerGui

local menu = Instance.new("Frame")
menu.Name = "InteractMenu"
menu.Size = UDim2.new(0, 220, 0, 170)
menu.Position = UDim2.new(0.5, -110, 0.5, -85)
menu.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
menu.BackgroundTransparency = 0.1
menu.BorderSizePixel = 0
menu.Visible = false
menu.ZIndex = 50
menu.Parent = screenGui

local title = Instance.new("TextLabel")
title.Name = "Title"
title.Size = UDim2.new(1, 0, 0, 30)
title.BackgroundTransparency = 1
title.Font = Enum.Font.GothamBold
title.TextSize = 16
title.TextColor3 = Color3.fromRGB(255, 255, 255)
title.ZIndex = 51
title.Parent = menu

local function hideMenu()
	menu.Visible = false
end

local function makeButton(labelText: string, yOffset: number, onClick: () -> ())
	local button = Instance.new("TextButton")
	button.Size = UDim2.new(1, -16, 0, 32)
	button.Position = UDim2.new(0, 8, 0, yOffset)
	button.BackgroundColor3 = Color3.fromRGB(60, 60, 90)
	button.Font = Enum.Font.Gotham
	button.TextSize = 15
	button.TextColor3 = Color3.fromRGB(255, 255, 255)
	button.Text = labelText
	button.ZIndex = 51
	button.Parent = menu

	button.MouseButton1Click:Connect(function()
		onClick()
		hideMenu()
	end)
end

makeButton("Aura Battle", 36, function()
	local targetUserId = menu:GetAttribute("TargetUserId")
	if targetUserId then
		requestBattleRemote:FireServer(targetUserId)
	end
end)

makeButton("Rhythm Battle", 72, function()
	local targetUserId = menu:GetAttribute("TargetUserId")
	if targetUserId then
		requestRhythmBattleRemote:FireServer(targetUserId)
	end
end)

makeButton("Trade Request", 108, function()
	local targetUserId = menu:GetAttribute("TargetUserId")
	if targetUserId then
		requestTradeRemote:FireServer(targetUserId)
	end
end)

makeButton("Cancel", 144, function() end)

showInteractMenuRemote.OnClientEvent:Connect(function(targetUserId: number)
	local targetPlayer = Players:GetPlayerByUserId(targetUserId)
	title.Text = targetPlayer and ("Interact with " .. targetPlayer.Name) or "Interact"
	menu:SetAttribute("TargetUserId", targetUserId)
	menu.Visible = true
end)

return NearbyInteractionController
