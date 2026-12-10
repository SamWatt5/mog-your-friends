-- Opens Aura capsules: rarity roll (CapsuleOdds -- the same numbers the
-- client displays), pity floor, independent mutation roll, then grants
-- the Aura, records it in the Index, auto-equips into a free slot, and
-- shouts out rare pulls to the whole server.
--
-- Clout-bought capsules are paid random items; see PurchasePolicy.lua for
-- how restricted regions are handled.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local AuraCatalog = require(ReplicatedStorage.Shared.Config.AuraCatalog)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)
local MutationConfig = require(ReplicatedStorage.Shared.Config.MutationConfig)
local CapsuleConfig = require(ReplicatedStorage.Shared.Config.CapsuleConfig)
local CapsuleOdds = require(ReplicatedStorage.Shared.CapsuleOdds)
local AuraUtil = require(ReplicatedStorage.Shared.AuraUtil)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local Analytics = require(script.Parent.Parent.Analytics.Analytics)
local ReceiptService = require(script.Parent.Parent.Monetization.ReceiptService)
local CurrencyService = require(script.Parent.Parent.Currency.CurrencyService)
local BoostService = require(script.Parent.Parent.Currency.BoostService)
local InventoryService = require(script.Parent.InventoryService)
local AnnouncementService = require(script.Parent.Parent.Social.AnnouncementService)
local EventService = require(script.Parent.Parent.Events.EventService)
local Perks = require(script.Parent.Parent.Monetization.Perks)
local QuestService = require(script.Parent.Parent.Progression.QuestService)

local AuraGachaService = {}

local ALLOWED_OPEN_COUNTS = { [1] = true, [3] = true }
local ANNOUNCE_FROM_RARITY = AuraUtil.rarityIndex("Epic")
local ANNOUNCE_MUTATIONS = { Diamond = true, Rainbow = true }

local openCapsuleRemote = Net.get("OpenCapsule")
local capsuleResultRemote = Net.get("CapsuleResult")
local requestOddsRemote = Net.get("RequestCapsuleOdds")
local capsuleOddsRemote = Net.get("CapsuleOdds")

local rng = Random.new()

local function getLuckBonus(data): number
	return AuraUtil.sumStat(data.equipped, "gachaLuck")
		+ BoostService.getBonus(data, "gachaLuck")
		+ EventService.getLuckBonus()
		+ Perks.luckBonus(data)
end

local function rollRarity(capsuleId: string, luckBonus: number): string
	local odds = CapsuleOdds.rarityOdds(capsuleId, luckBonus)
	local roll = rng:NextNumber() * 100
	local cumulative = 0
	for _, entry in odds do
		cumulative += entry.percent
		if roll <= cumulative then
			return entry.rarity
		end
	end
	return odds[#odds].rarity
end

-- Rarest first, so each mutation's chance is exactly its listed percent.
local function rollMutation(): string?
	local roll = rng:NextNumber() * 100
	local cumulative = 0
	for i = #MutationConfig.list, 1, -1 do
		local def = MutationConfig.list[i]
		cumulative += def.chance
		if roll < cumulative then
			return def.name
		end
	end
	return nil
end

local function pickAuraOfRarity(rarityName: string): string?
	local candidates = {}
	for id, def in AuraCatalog do
		if def.rarity == rarityName then
			table.insert(candidates, id)
		end
	end
	table.sort(candidates) -- pairs order isn't stable; keep rolls reproducible per seed
	if #candidates == 0 then
		return nil
	end
	return candidates[rng:NextInteger(1, #candidates)]
end

export type HatchResult = {
	itemId: string,
	rarity: string,
	mutation: string?,
	isNew: boolean,
	equipped: boolean,
}

local function hatchOne(player: Player, data, capsule: CapsuleConfig.CapsuleDef): HatchResult?
	local pityCount = data.pityCounters[capsule.id] or 0
	local rarity = rollRarity(capsule.id, getLuckBonus(data))

	if pityCount + 1 >= capsule.pityThreshold and AuraUtil.rarityIndex(rarity) < AuraUtil.rarityIndex(capsule.pityFloor) then
		rarity = capsule.pityFloor
	end
	if AuraUtil.rarityIndex(rarity) >= AuraUtil.rarityIndex(capsule.pityFloor) then
		data.pityCounters[capsule.id] = 0
	else
		data.pityCounters[capsule.id] = pityCount + 1
	end

	local baseId = pickAuraOfRarity(rarity)
	if not baseId then
		return nil
	end
	local mutation = rollMutation()
	local itemId = AuraUtil.make(baseId, mutation)

	local isNew = not data.discovered[baseId]
	data.discovered[baseId] = true
	data.capsulesOpened += 1
	table.insert(data.inventory, itemId)
	local equipped = InventoryService.autoEquip(player, itemId)
	QuestService.track(player, "capsule", 1, { capsuleId = capsule.id })
	if AuraUtil.rarityIndex(rarity) >= AuraUtil.rarityIndex("Epic") then
		QuestService.track(player, "epicHatch", 1)
	end

	if AuraUtil.rarityIndex(rarity) >= ANNOUNCE_FROM_RARITY or (mutation and ANNOUNCE_MUTATIONS[mutation]) then
		local color = mutation and MutationConfig.byName[mutation].color or RarityConfig[rarity].color
		AnnouncementService.announce(
			("%s hatched a %s %s!"):format(
				player.DisplayName,
				string.upper(mutation and (mutation .. " " .. rarity) or rarity),
				AuraCatalog[baseId].name
			),
			color
		)
	end

	return { itemId = itemId, rarity = rarity, mutation = mutation, isNew = isNew, equipped = equipped }
end

-- Opens `count` capsules without charging; callers handle payment
-- (Clout, a Robux receipt, or a free reward).
function AuraGachaService.grantCapsules(player: Player, capsuleId: string, count: number): boolean
	local capsule = CapsuleConfig.byId[capsuleId]
	local data = PlayerDataStore.get(player)
	if not capsule or not data then
		return false
	end

	local results = {}
	local anyEquipped = false
	for _ = 1, count do
		local result = hatchOne(player, data, capsule)
		if result then
			table.insert(results, result)
			anyEquipped = anyEquipped or result.equipped
		end
	end

	capsuleResultRemote:FireClient(player, capsuleId, results)
	if anyEquipped then
		InventoryService.equippedChanged(player)
	else
		InventoryService.sendInventory(player)
	end
	return true
end

local function hasRoom(player: Player, data, count: number): boolean
	if #data.inventory + count > InventoryService.MAX_INVENTORY then
		AnnouncementService.notify(player, "Inventory full! Sell some Auras first.", "error")
		return false
	end
	return true
end

openCapsuleRemote.OnServerEvent:Connect(function(player, capsuleId, count)
	if type(capsuleId) ~= "string" or not ALLOWED_OPEN_COUNTS[count] then
		return
	end
	local capsule = CapsuleConfig.byId[capsuleId]
	local data = PlayerDataStore.get(player)
	if not capsule or not capsule.cloutCost or not data then
		return
	end
	if not hasRoom(player, data, count) then
		return
	end
	if not CurrencyService.spendClout(player, capsule.cloutCost * count) then
		AnnouncementService.notify(player, "Not enough Clout!", "error")
		return
	end
	Analytics.cloutSink(player, capsule.cloutCost * count, Enum.AnalyticsEconomyTransactionType.Shop.Name, "Capsule_" .. capsuleId)
	AuraGachaService.grantCapsules(player, capsuleId, count)
end)

-- Odds are personal (luck from equipped Auras and boosts), so the server
-- computes them for each player rather than the client guessing.
function AuraGachaService.sendOdds(player: Player)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	local luck = getLuckBonus(data)
	local odds = {}
	for _, capsule in CapsuleConfig.list do
		odds[capsule.id] = {
			rarities = CapsuleOdds.rarityOdds(capsule.id, luck),
			pity = data.pityCounters[capsule.id] or 0,
		}
	end
	capsuleOddsRemote:FireClient(player, odds, CapsuleOdds.mutationOdds(), luck)
end

requestOddsRemote.OnServerEvent:Connect(AuraGachaService.sendOdds)
InventoryService.onEquippedChanged(AuraGachaService.sendOdds)
-- A 2x Luck event changes everyone's odds; displayed odds must match what's rolled.
EventService.onChanged(function()
	for _, player in Players:GetPlayers() do
		AuraGachaService.sendOdds(player)
	end
end)

for _, capsule in CapsuleConfig.list do
	if capsule.robuxProductId and capsule.robuxProductId ~= 0 then
		ReceiptService.registerHandler(capsule.robuxProductId, function(player)
			AuraGachaService.grantCapsules(player, capsule.id, 1)
		end)
	end
end

return AuraGachaService
