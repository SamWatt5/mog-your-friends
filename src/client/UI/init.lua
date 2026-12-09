-- Builds the one shared ScreenGui and wires up every UI panel module.
-- Named init.lua (ModuleScript), not init.client.lua, so this folder can
-- actually be `require`d from client/init.client.lua -- require() only
-- accepts ModuleScripts, and Rojo's init.client.lua convention would make
-- this whole folder a LocalScript instead, which require() can't touch.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local HUD = require(script.HUD)
local TaskPanel = require(script.TaskPanel)
local GachaPanel = require(script.GachaPanel)
local InventoryPanel = require(script.InventoryPanel)
local BattlePrompt = require(script.BattlePrompt)
local LeaderboardPanel = require(script.LeaderboardPanel)
local TradingPanel = require(script.TradingPanel)
local ShopPanel = require(script.ShopPanel)

local UI = {}

function UI.init()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "MogUI"
	screenGui.ResetOnSpawn = false
	screenGui.Parent = playerGui
	UITheme.apply(screenGui)

	HUD.init(screenGui)
	TaskPanel.init(screenGui)
	GachaPanel.init(screenGui)
	InventoryPanel.init(screenGui)
	BattlePrompt.init(screenGui)
	LeaderboardPanel.init(screenGui)
	TradingPanel.init(screenGui)
	ShopPanel.init(screenGui)
end

UI.init()

return UI
