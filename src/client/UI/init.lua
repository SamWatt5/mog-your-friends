-- Builds the one shared ScreenGui and wires up every UI piece.
-- Named init.lua (ModuleScript), not init.client.lua, so this folder can
-- actually be `require`d from client/init.client.lua -- require() only
-- accepts ModuleScripts.
--
-- Layout (simulator style):
--   top-center    HUD (Clout + income/s, Mog Score + tier progress)
--   left          Menu buttons -> centered modal Panels (one open at a time)
--   bottom-center TaskBar (grind tasks)
--   right         toasts; top-center slide-in banner for server shout-outs
-- Sizes/positions for the current screen come from Layout (phones get a
-- smaller HUD, gridded menus and a compact TaskBar).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Panels = require(script.Panels)
local Effects = require(script.Effects)
local Menu = require(script.Menu)
local HUD = require(script.HUD)
local TaskBar = require(script.TaskBar)
local GradeJuice = require(script.GradeJuice)
local GoalTracker = require(script.GoalTracker)
local MenuToggle = require(script.MenuToggle)
local HatchReveal = require(script.HatchReveal)
local CapsulePanel = require(script.CapsulePanel)
local InventoryPanel = require(script.InventoryPanel)
local RewardsPanel = require(script.RewardsPanel)
local AscendPanel = require(script.AscendPanel)
local ShopPanel = require(script.ShopPanel)
local LeaderboardPanel = require(script.LeaderboardPanel)
local QuestPanel = require(script.QuestPanel)
local PetPanel = require(script.PetPanel)
local EventBanner = require(script.EventBanner)
local BattlePrompt = require(script.BattlePrompt)
local TradingPanel = require(script.TradingPanel)
local SpinPanel = require(script.SpinPanel)
local PlaytimePanel = require(script.PlaytimePanel)
local CodesPanel = require(script.CodesPanel)
local PassesPanel = require(script.PassesPanel)
local SideMenu = require(script.SideMenu)
local Layout = require(script.Layout)

local UI = {}

function UI.init()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")
	-- The HUD/TaskBar are laid out for landscape; portrait squashes them onto the touch controls.
	playerGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "MogUI"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true -- AbsolutePosition and offsets share one space (floating numbers)
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.Parent = playerGui
	UITheme.apply(screenGui)

	Panels.init(screenGui)
	Effects.init(screenGui)
	HUD.init(screenGui)
	TaskBar.init(screenGui)
	GradeJuice.init(screenGui)
	EventBanner.init(screenGui)

	CapsulePanel.init(screenGui)
	InventoryPanel.init(screenGui)
	RewardsPanel.init(screenGui)
	AscendPanel.init(screenGui)
	ShopPanel.init(screenGui)
	LeaderboardPanel.init(screenGui)
	QuestPanel.init(screenGui)
	PetPanel.init(screenGui)
	SpinPanel.init(screenGui)
	PlaytimePanel.init(screenGui)
	CodesPanel.init(screenGui)
	PassesPanel.init(screenGui)
	SideMenu.init(screenGui)

	Menu.init(screenGui, {
		{ panel = CapsulePanel.NAME, icon = "💊", label = "Capsules", color = UITheme.Colors.Magenta },
		{ panel = InventoryPanel.NAME, icon = "✨", label = "Auras", color = UITheme.Colors.Violet },
		{ panel = QuestPanel.NAME, icon = "📜", label = "Quests", color = UITheme.Colors.Violet },
		{ panel = RewardsPanel.NAME, icon = "🎁", label = "Rewards", color = UITheme.Colors.Success },
		{ panel = AscendPanel.NAME, icon = "▲", label = "Ascend", color = UITheme.Colors.Gold },
		{ panel = PetPanel.NAME, icon = "🐾", label = "Pets", color = UITheme.Colors.Success },
		{ panel = ShopPanel.NAME, icon = "$", label = "Shop", color = UITheme.Colors.Gold },
		{ panel = LeaderboardPanel.NAME, icon = "🏆", label = "Top", color = UITheme.Colors.TextPrimary },
		{ name = MenuToggle.NAME, icon = "👁️", label = "Hide", color = UITheme.Colors.TextPrimary, onClick = MenuToggle.toggle },
	})
	RewardsPanel.onClaimableChanged(function(claimable)
		Menu.setBadge(RewardsPanel.NAME, claimable)
	end)
	QuestPanel.onClaimableChanged(function(claimable)
		Menu.setBadge(QuestPanel.NAME, claimable)
	end)
	AscendPanel.onReadyChanged(function(ready)
		Menu.setBadge(AscendPanel.NAME, ready)
	end)

	HatchReveal.init(screenGui)
	BattlePrompt.init(screenGui)
	TradingPanel.init(screenGui)

	-- Last: sizes/positions every always-on piece for this screen (phones,
	-- tablets, PC) and re-runs on rotation/resize. See UI/Layout.lua.
	Layout.init(screenGui)
	MenuToggle.init(screenGui)
	GoalTracker.init(screenGui)
end

UI.init()

return UI
