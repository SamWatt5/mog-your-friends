-- Shows a small action menu when the local player triggers another
-- player's "MogInteract" ProximityPrompt (see NearbyInteractionService).
-- The server already picked the target for us; this just lets the
-- player choose what to do with them.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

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
UITheme.apply(screenGui)

local menu = Instance.new("Frame")
menu.Name = "InteractMenu"
menu.Size = UDim2.new(0, 220, 0, 170)
menu.Position = UDim2.new(0.5, -110, 0.5, -85)
menu.Visible = false
menu.ZIndex = 50
menu.Parent = screenGui
UITheme.tag(menu, UITheme.Tags.Panel)

local title = Instance.new("TextLabel")
title.Name = "Title"
title.Size = UDim2.new(1, 0, 0, 30)
title.BackgroundTransparency = 1
title.ZIndex = 51
title.Parent = menu
UITheme.tag(title, UITheme.Tags.Title)

local function hideMenu()
	menu.Visible = false
end

local function makeButton(labelText: string, yOffset: number, onClick: () -> (), tag: string?)
	local button = Instance.new("TextButton")
	button.Size = UDim2.new(1, -16, 0, 32)
	button.Position = UDim2.new(0, 8, 0, yOffset)
	button.TextSize = 15
	button.Text = labelText
	button.ZIndex = 51
	button.Parent = menu
	UITheme.tag(button, tag or UITheme.Tags.PrimaryButton)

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

makeButton("Cancel", 144, function() end, UITheme.Tags.DangerButton)

showInteractMenuRemote.OnClientEvent:Connect(function(targetUserId: number)
	local targetPlayer = Players:GetPlayerByUserId(targetUserId)
	title.Text = targetPlayer and ("Interact with " .. targetPlayer.Name) or "Interact"
	menu:SetAttribute("TargetUserId", targetUserId)
	menu.Visible = true
end)

return NearbyInteractionController
