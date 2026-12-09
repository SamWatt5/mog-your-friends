-- Timed consumable stat boosts: bought with Clout (BuyBoost remote) or
-- directly with Robux (developer product, registered with ReceiptService).
-- getBonus sums any currently-active boost for a stat -- same shape as an
-- equipped Aura's bonus, so callers just add the two together.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local BoostConfig = require(ReplicatedStorage.Shared.Config.BoostConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local ReceiptService = require(script.Parent.Parent.Monetization.ReceiptService)
local CurrencyService = require(script.Parent.CurrencyService)

local BoostService = {}

local buyBoostRemote = Net.get("BuyBoost")
local boostsUpdatedRemote = Net.get("BoostsUpdated")

local function pruneExpired(data)
	local now = os.time()
	for i = #data.activeBoosts, 1, -1 do
		if data.activeBoosts[i].expiresAt <= now then
			table.remove(data.activeBoosts, i)
		end
	end
end

local function fireUpdate(player: Player, data)
	pruneExpired(data)
	local active = {}
	for _, boost in data.activeBoosts do
		table.insert(active, { boostId = boost.boostId, expiresAt = boost.expiresAt })
	end
	boostsUpdatedRemote:FireClient(player, active)
end

function BoostService.getBonus(data, stat: string): number
	pruneExpired(data)
	local total = 0
	for _, boost in data.activeBoosts do
		local def = BoostConfig[boost.boostId]
		if def and def.stat == stat then
			total += def.value
		end
	end
	return total
end

function BoostService.grantBoost(player: Player, boostId: string)
	local def = BoostConfig[boostId]
	local data = PlayerDataStore.get(player)
	if not def or not data then
		return
	end

	data.activeBoosts = data.activeBoosts or {}
	pruneExpired(data)
	table.insert(data.activeBoosts, { boostId = boostId, expiresAt = os.time() + def.durationSeconds })
	fireUpdate(player, data)
end

buyBoostRemote.OnServerEvent:Connect(function(player, boostId)
	if type(boostId) ~= "string" then
		return
	end
	local def = BoostConfig[boostId]
	if not def then
		return
	end

	if CurrencyService.spendClout(player, def.cloutCost) then
		BoostService.grantBoost(player, boostId)
	end
end)

for _, boost in BoostConfig do
	if boost.robuxProductId ~= 0 then
		ReceiptService.registerHandler(boost.robuxProductId, function(player)
			BoostService.grantBoost(player, boost.id)
		end)
	end
end

return BoostService
