-- Studio-only test hooks. The remote is never even created outside Studio,
-- so live servers have nothing to call. Exists because code run through
-- Studio's command bar / MCP execute_luau gets its own fresh copy of every
-- ModuleScript (separate from the running game's), so tests have to go
-- through a remote into the real server modules instead of require().

local RunService = game:GetService("RunService")

if not RunService:IsStudio() then
	return {}
end

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local EventConfig = require(ReplicatedStorage.Shared.Config.EventConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local CurrencyService = require(script.Parent.Parent.Currency.CurrencyService)
local MogScoreService = require(script.Parent.Parent.MogScore.MogScoreService)
local AuraGachaService = require(script.Parent.Parent.AuraGacha.AuraGachaService)
local InventoryService = require(script.Parent.Parent.AuraGacha.InventoryService)
local EventService = require(script.Parent.Parent.Events.EventService)
local QuestService = require(script.Parent.Parent.Progression.QuestService)

local devCommandRemote = Net.get("DevCommand")

local commands = {
	clout = function(player, amount)
		CurrencyService.addClout(player, tonumber(amount) or 0)
	end,
	mog = function(player, amount)
		MogScoreService.addMogScore(player, tonumber(amount) or 0)
	end,
	hatch = function(player, capsuleId, count)
		AuraGachaService.grantCapsules(player, capsuleId or "Standard", tonumber(count) or 1)
	end,
	give = function(player, itemId)
		local data = PlayerDataStore.get(player)
		if data and type(itemId) == "string" then
			table.insert(data.inventory, itemId)
			InventoryService.sendInventory(player)
		end
	end,
	-- event <Luck|Clout|MogRush>: start now (random if no/unknown name); "event end" stops it.
	event = function(_player, name)
		if type(name) == "string" and string.lower(name) == "end" then
			EventService.endEvent()
			return
		end
		local def = EventConfig.find(name)
		EventService.startEvent(def and def.id or nil)
	end,
	-- quests: fill every daily quest so claiming can be tested.
	quests = function(player)
		QuestService.sendState(player) -- rolls the day's quests over first if needed
		local data = PlayerDataStore.get(player)
		if data and data.quests then
			for _, quest in data.quests.list do
				quest.progress = quest.target
			end
			QuestService.sendState(player)
		end
	end,
	-- streak <n>: set the task QTE streak (multiplier preview / pill testing).
	streak = function(player, amount)
		MogScoreService.setStreak(player, tonumber(amount) or 0)
	end,
	dump = function(player)
		local data = PlayerDataStore.get(player)
		if data then
			print(("[dev] %s clout=%.1f mog=%.1f asc=%d inv=%d equipped=[%s]"):format(
				player.Name,
				data.clout,
				data.mogScore,
				data.ascensions,
				#data.inventory,
				table.concat(data.equipped, ", ")
			))
		end
	end,
}

devCommandRemote.OnServerEvent:Connect(function(player, name, ...)
	local command = commands[name]
	if command then
		command(player, ...)
	end
end)

return {}
