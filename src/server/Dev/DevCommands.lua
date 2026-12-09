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

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local CurrencyService = require(script.Parent.Parent.Currency.CurrencyService)
local MogScoreService = require(script.Parent.Parent.MogScore.MogScoreService)
local AuraGachaService = require(script.Parent.Parent.AuraGacha.AuraGachaService)
local InventoryService = require(script.Parent.Parent.AuraGacha.InventoryService)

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
