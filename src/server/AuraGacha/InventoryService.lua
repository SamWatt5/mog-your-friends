-- Serves a player's inventory/equipped lists to their own client and
-- handles equip/unequip toggles. Equipped is capped at 3 -- enforced here
-- since the client only reflects whatever state we fire back.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)

local InventoryService = {}

local MAX_EQUIPPED = 3

local requestInventoryRemote = Net.get("RequestInventory")
local inventoryDataRemote = Net.get("InventoryData")
local toggleEquipRemote = Net.get("ToggleEquip")

local function sendInventory(player: Player, data)
	inventoryDataRemote:FireClient(player, data.inventory, data.equipped)
end

function InventoryService.toggleEquip(player: Player, auraId: string)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end

	if not table.find(data.inventory, auraId) then
		return -- doesn't own it, nothing to toggle
	end

	local equippedIndex = table.find(data.equipped, auraId)
	if equippedIndex then
		table.remove(data.equipped, equippedIndex)
	elseif #data.equipped < MAX_EQUIPPED then
		table.insert(data.equipped, auraId)
	end
	-- else: already at MAX_EQUIPPED, silently ignore -- client re-renders
	-- from the state we send back below either way.

	sendInventory(player, data)
end

requestInventoryRemote.OnServerEvent:Connect(function(player)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	sendInventory(player, data)
end)

toggleEquipRemote.OnServerEvent:Connect(function(player, auraId)
	if type(auraId) ~= "string" then
		return
	end
	InventoryService.toggleEquip(player, auraId)
end)

return InventoryService
