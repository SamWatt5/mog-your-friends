-- Serves a player's inventory/equipped lists to their own client and
-- handles equip/unequip, Equip Best, and selling. Every action re-sends
-- the full state; the client only ever renders what the server says.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local AuraUtil = require(ReplicatedStorage.Shared.AuraUtil)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local CurrencyService = require(script.Parent.Parent.Currency.CurrencyService)
local Perks = require(script.Parent.Parent.Monetization.Perks)

local InventoryService = {}

local BASE_EQUIP_SLOTS = 3
local MAX_EQUIP_SLOTS = 8
InventoryService.MAX_INVENTORY = 300

local requestInventoryRemote = Net.get("RequestInventory")
local inventoryDataRemote = Net.get("InventoryData")
local toggleEquipRemote = Net.get("ToggleEquip")
local equipBestRemote = Net.get("EquipBest")
local sellAuraRemote = Net.get("SellAura")
local sellRarityRemote = Net.get("SellRarity")

local changedCallbacks: { (Player) -> () } = {}

-- +1 equip slot per ascension.
function InventoryService.getMaxEquipped(data): number
	return math.min(BASE_EQUIP_SLOTS + data.ascensions, MAX_EQUIP_SLOTS) + Perks.extraEquipSlots(data)
end

-- Lets income/visual services react to equip changes without a require cycle.
function InventoryService.onEquippedChanged(callback: (Player) -> ())
	table.insert(changedCallbacks, callback)
end

function InventoryService.sendInventory(player: Player)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	inventoryDataRemote:FireClient(player, {
		inventory = data.inventory,
		equipped = data.equipped,
		maxEquipped = InventoryService.getMaxEquipped(data),
		maxInventory = InventoryService.MAX_INVENTORY,
		discovered = data.discovered,
	})
end

function InventoryService.equippedChanged(player: Player)
	for _, callback in changedCallbacks do
		task.spawn(callback, player)
	end
	InventoryService.sendInventory(player)
end

-- mode: "equip" adds a copy, "unequip" removes one, nil toggles.
function InventoryService.toggleEquip(player: Player, itemId: string, mode: string?)
	local data = PlayerDataStore.get(player)
	if not data or not table.find(data.inventory, itemId) then
		return
	end

	local equippedIndex = table.find(data.equipped, itemId)
	if equippedIndex and mode ~= "equip" then
		table.remove(data.equipped, equippedIndex)
	elseif mode ~= "unequip" and #data.equipped < InventoryService.getMaxEquipped(data) then
		-- Equipping a second copy of the same item needs a second owned copy.
		local owned, equipped = 0, 0
		for _, id in data.inventory do
			if id == itemId then
				owned += 1
			end
		end
		for _, id in data.equipped do
			if id == itemId then
				equipped += 1
			end
		end
		if owned > equipped then
			table.insert(data.equipped, itemId)
		end
	end

	InventoryService.equippedChanged(player)
end

function InventoryService.equipBest(player: Player)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	local sorted = table.clone(data.inventory)
	table.sort(sorted, function(a, b)
		return AuraUtil.income(a) > AuraUtil.income(b)
	end)
	data.equipped = {}
	for i = 1, math.min(InventoryService.getMaxEquipped(data), #sorted) do
		table.insert(data.equipped, sorted[i])
	end
	InventoryService.equippedChanged(player)
end

-- Equips the item if there's a free slot; used right after hatching so
-- new players start farming immediately.
function InventoryService.autoEquip(player: Player, itemId: string): boolean
	local data = PlayerDataStore.get(player)
	if not data or #data.equipped >= InventoryService.getMaxEquipped(data) then
		return false
	end
	table.insert(data.equipped, itemId)
	return true
end

local function removeOne(list: { string }, itemId: string): boolean
	local index = table.find(list, itemId)
	if index then
		table.remove(list, index)
		return true
	end
	return false
end

local function unequippedCount(data, itemId: string): number
	local owned, equipped = 0, 0
	for _, id in data.inventory do
		if id == itemId then
			owned += 1
		end
	end
	for _, id in data.equipped do
		if id == itemId then
			equipped += 1
		end
	end
	return owned - equipped
end

-- Only ever sells unequipped copies, so selling can't strip a loadout.
function InventoryService.sell(player: Player, itemId: string)
	local data = PlayerDataStore.get(player)
	if not data or unequippedCount(data, itemId) <= 0 then
		return
	end
	removeOne(data.inventory, itemId)
	CurrencyService.addClout(player, AuraUtil.sellValue(itemId))
	InventoryService.sendInventory(player)
end

-- Sells every unequipped, unmutated Aura of one rarity.
function InventoryService.sellRarity(player: Player, rarityName: string)
	local data = PlayerDataStore.get(player)
	if not data or not RarityConfig[rarityName] or rarityName == "order" then
		return
	end

	local keepEquipped: { [string]: number } = {}
	for _, id in data.equipped do
		keepEquipped[id] = (keepEquipped[id] or 0) + 1
	end

	local total = 0
	for i = #data.inventory, 1, -1 do
		local id = data.inventory[i]
		local def, mutation = AuraUtil.parse(id)
		if def and def.rarity == rarityName and not mutation then
			if (keepEquipped[id] or 0) > 0 then
				keepEquipped[id] -= 1
			else
				table.remove(data.inventory, i)
				total += AuraUtil.sellValue(id)
			end
		end
	end

	if total > 0 then
		CurrencyService.addClout(player, total)
	end
	InventoryService.sendInventory(player)
end

requestInventoryRemote.OnServerEvent:Connect(InventoryService.sendInventory)

toggleEquipRemote.OnServerEvent:Connect(function(player, itemId, mode)
	if AuraUtil.isValid(itemId) and (mode == nil or mode == "equip" or mode == "unequip") then
		InventoryService.toggleEquip(player, itemId, mode)
	end
end)

equipBestRemote.OnServerEvent:Connect(InventoryService.equipBest)

sellAuraRemote.OnServerEvent:Connect(function(player, itemId)
	if AuraUtil.isValid(itemId) then
		InventoryService.sell(player, itemId)
	end
end)

sellRarityRemote.OnServerEvent:Connect(function(player, rarityName)
	if type(rarityName) == "string" then
		InventoryService.sellRarity(player, rarityName)
	end
end)

-- Old saves may have equipped more than the slot cap allows (or items no
-- longer owned); trim on load so income never counts phantom Auras.
PlayerDataStore.onLoaded(function(player, data)
	local valid = {}
	local remaining: { [string]: number } = {}
	for _, id in data.inventory do
		remaining[id] = (remaining[id] or 0) + 1
	end
	for _, id in data.equipped do
		if (remaining[id] or 0) > 0 and #valid < InventoryService.getMaxEquipped(data) then
			remaining[id] -= 1
			table.insert(valid, id)
		end
	end
	data.equipped = valid
	InventoryService.equippedChanged(player)
end)

return InventoryService
