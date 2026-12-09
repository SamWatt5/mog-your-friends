-- Clout: the spendable in-game currency. Earned in small amounts from
-- grind tasks (see MogScoreService's cloutReward hook), spent on gacha
-- capsules and boosts, or bought directly with Robux via CloutPackConfig.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Net = require(ReplicatedStorage.Shared.Net)
local CloutPackConfig = require(ReplicatedStorage.Shared.Config.CloutPackConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local ReceiptService = require(script.Parent.Parent.Monetization.ReceiptService)

local CurrencyService = {}

local cloutUpdatedRemote = Net.get("CloutUpdated")

local function fireUpdate(player: Player, data)
	cloutUpdatedRemote:FireClient(player, data.clout)
end

function CurrencyService.getClout(player: Player): number
	local data = PlayerDataStore.get(player)
	return data and data.clout or 0
end

function CurrencyService.addClout(player: Player, amount: number)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	data.clout += amount
	fireUpdate(player, data)
end

function CurrencyService.spendClout(player: Player, amount: number): boolean
	local data = PlayerDataStore.get(player)
	if not data or data.clout < amount then
		return false
	end
	data.clout -= amount
	fireUpdate(player, data)
	return true
end

for _, pack in CloutPackConfig do
	if pack.robuxProductId ~= 0 then
		ReceiptService.registerHandler(pack.robuxProductId, function(player)
			CurrencyService.addClout(player, pack.cloutAmount)
		end)
	end
end

-- HUD needs an initial balance on join, not just after the next change;
-- data may not be loaded yet the instant PlayerAdded fires (same race
-- AvatarMorphService guards against), so retry briefly.
local function sendInitialBalance(player: Player)
	task.defer(function()
		for _ = 1, 5 do
			local data = PlayerDataStore.get(player)
			if data then
				fireUpdate(player, data)
				return
			end
			task.wait(0.5)
		end
	end)
end

Players.PlayerAdded:Connect(sendInitialBalance)

-- PlayerAdded never fires for a player already in the game when this
-- connects (e.g. Studio's Play Solo test player), so cover that case too.
for _, player in Players:GetPlayers() do
	sendInitialBalance(player)
end

return CurrencyService
