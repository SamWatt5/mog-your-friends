-- Clout: the spendable in-game currency. Earned in small amounts from
-- grind tasks (see MogScoreService's cloutReward hook), spent on gacha
-- capsules and boosts, or bought directly with Robux via CloutPackConfig.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local CloutPackConfig = require(ReplicatedStorage.Shared.Config.CloutPackConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local ReceiptService = require(script.Parent.Parent.Monetization.ReceiptService)
local QuestService = require(script.Parent.Parent.Progression.QuestService)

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
	if amount > 0 then
		QuestService.track(player, "clout", amount)
	end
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
			-- Required here, not at the top: IncomeService pulls in
			-- BoostService, which needs CurrencyService (require cycle).
			local IncomeService = require(script.Parent.Parent.Farming.IncomeService)
			local data = PlayerDataStore.get(player)
			local amount = if data then IncomeService.scaledClout(data, pack.cloutAmount, pack.incomeSeconds) else pack.cloutAmount
			CurrencyService.addClout(player, amount)
		end)
	end
end

-- HUD needs an initial balance on join, not just after the next change.
PlayerDataStore.onLoaded(fireUpdate)

return CurrencyService
