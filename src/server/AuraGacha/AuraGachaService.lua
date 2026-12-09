-- Opens Aura capsules: weighted rarity roll + pity counter, grants the
-- resulting Aura to the player's inventory. Standard capsules cost Clout
-- (see Currency/CurrencyService.lua); Premium capsules are gated behind a
-- Robux developer product (see ROBUX_PRODUCT_IDS) and get better odds.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local AuraCatalog = require(ReplicatedStorage.Shared.Config.AuraCatalog)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local ReceiptService = require(script.Parent.Parent.Monetization.ReceiptService)
local CurrencyService = require(script.Parent.Parent.Currency.CurrencyService)
local BoostService = require(script.Parent.Parent.Currency.BoostService)

local AuraGachaService = {}

-- Fill this in with the real Developer Product ID once created in the
-- Roblox Creator Dashboard.
local ROBUX_PRODUCT_IDS = {
	PremiumCapsule = 0,
}

-- Clout cost to open a Standard capsule; Premium ones are Robux-only.
local STANDARD_CAPSULE_COST = 50

local PITY_THRESHOLD = {
	Standard = 40, -- guaranteed Rare+ after this many opens without one
	Premium = 20, -- guaranteed Epic+ after this many opens without one
}

local CapsuleType = {
	Standard = { pityFloor = "Rare" },
	Premium = { pityFloor = "Epic" },
}

local openCapsuleRemote = Net.get("OpenCapsule")
local capsuleResultRemote = Net.get("CapsuleResult")

local function rarityIndexAtLeast(rarityName: string, floorName: string): boolean
	local order = RarityConfig.order
	local rarityIdx, floorIdx
	for i, name in order do
		if name == rarityName then
			rarityIdx = i
		end
		if name == floorName then
			floorIdx = i
		end
	end
	return rarityIdx ~= nil and floorIdx ~= nil and rarityIdx >= floorIdx
end

local function rollRarity(capsuleType: string, luckBonus: number): string
	local order = RarityConfig.order
	local totalWeight = 0
	local weights = {}

	for _, name in order do
		local info = RarityConfig[name]
		-- luckBonus nudges weight toward rarer tiers without a hard cliff.
		local rarityRank = table.find(order, name) :: number
		local adjusted = info.weight * (1 + luckBonus * (rarityRank - 1) * 0.1)
		weights[name] = adjusted
		totalWeight += adjusted
	end

	local roll = math.random() * totalWeight
	local cumulative = 0
	for _, name in order do
		cumulative += weights[name]
		if roll <= cumulative then
			return name
		end
	end
	return order[1]
end

local function pickAuraOfRarity(rarityName: string): string?
	local candidates = {}
	for id, def in AuraCatalog do
		if def.rarity == rarityName then
			table.insert(candidates, id)
		end
	end
	if #candidates == 0 then
		return nil
	end
	return candidates[math.random(1, #candidates)]
end

local function getLuckBonus(data): number
	local bonus = 0
	for _, auraId in data.equipped do
		local def = AuraCatalog[auraId]
		if def and def.effect.stat == "gachaLuck" then
			local rarity = RarityConfig[def.rarity]
			bonus += def.effect.baseValue * rarity.statMultiplier
		end
	end
	return bonus + BoostService.getBonus(data, "gachaLuck")
end

function AuraGachaService.openCapsule(player: Player, capsuleType: string)
	local typeDef = CapsuleType[capsuleType]
	if not typeDef then
		return false, "unknown capsule type"
	end

	local data = PlayerDataStore.get(player)
	if not data then
		return false, "data not loaded"
	end

	local pityCount = data.pityCounters[capsuleType] or 0
	local luckBonus = getLuckBonus(data)
	local rarity = rollRarity(capsuleType, luckBonus)

	-- Enforce pity: force the floor rarity if we've gone too long without one.
	if pityCount >= PITY_THRESHOLD[capsuleType] and not rarityIndexAtLeast(rarity, typeDef.pityFloor) then
		rarity = typeDef.pityFloor
	end

	if rarityIndexAtLeast(rarity, typeDef.pityFloor) then
		data.pityCounters[capsuleType] = 0
	else
		data.pityCounters[capsuleType] = pityCount + 1
	end

	local auraId = pickAuraOfRarity(rarity)
	if not auraId then
		return false, "no aura defined for rarity " .. rarity
	end

	table.insert(data.inventory, auraId)
	capsuleResultRemote:FireClient(player, auraId, rarity)

	return true, auraId
end

-- Standard capsules: paid with Clout.
openCapsuleRemote.OnServerEvent:Connect(function(player, capsuleType)
	if capsuleType ~= "Standard" then
		return
	end
	if not CurrencyService.spendClout(player, STANDARD_CAPSULE_COST) then
		return
	end
	AuraGachaService.openCapsule(player, "Standard")
end)

-- Premium capsules: only ever granted after a verified Robux purchase.
if ROBUX_PRODUCT_IDS.PremiumCapsule ~= 0 then
	ReceiptService.registerHandler(ROBUX_PRODUCT_IDS.PremiumCapsule, function(player)
		AuraGachaService.openCapsule(player, "Premium")
	end)
end

return AuraGachaService
