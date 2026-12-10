-- Tells every client which Auras a player is wearing; the clients build
-- the actual VFX (client/World/AuraVfx.lua, recipes in
-- Shared/Config/AuraVfxConfig) so spinning halos, wings and rainbow
-- cycling cost no replication. Two Player attributes:
--   AuraVfx      = the best equipped item id ("rizz_crown|Gold"), "" = none
--   AuraVfxExtra = the other equipped item ids, comma separated
-- Player (not character) attributes survive respawns, so there's no
-- CharacterAdded race.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AuraUtil = require(ReplicatedStorage.Shared.AuraUtil)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local InventoryService = require(script.Parent.InventoryService)

local AuraVisualService = {}

local ATTR_BEST = "AuraVfx"
local ATTR_EXTRA = "AuraVfxExtra"
local MAX_EXTRAS = 8

-- Higher rarity wins, then the bigger mutation multiplier.
local function score(itemId: string): number
	local def, mutation = AuraUtil.parse(itemId)
	if not def then
		return -1
	end
	return AuraUtil.rarityIndex(def.rarity) * 1000 + AuraUtil.mutationMultiplier(mutation)
end

function AuraVisualService.bestOf(equipped: { string }): (string?, { string })
	local bestId, bestScore, bestIndex = nil, -1, nil
	for index, itemId in equipped do
		local s = score(itemId)
		if s > bestScore then
			bestId, bestScore, bestIndex = itemId, s, index
		end
	end
	local extras = {}
	for index, itemId in equipped do
		if index ~= bestIndex and AuraUtil.isValid(itemId) and #extras < MAX_EXTRAS then
			table.insert(extras, itemId)
		end
	end
	return bestId, extras
end

function AuraVisualService.refresh(player: Player)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	local best, extras = AuraVisualService.bestOf(data.equipped or {})
	player:SetAttribute(ATTR_BEST, best or "")
	player:SetAttribute(ATTR_EXTRA, table.concat(extras, ","))
end

PlayerDataStore.onLoaded(AuraVisualService.refresh)
InventoryService.onEquippedChanged(AuraVisualService.refresh)

-- Players already in the game when this module loads (Studio Play Solo).
for _, player in Players:GetPlayers() do
	AuraVisualService.refresh(player)
end

return AuraVisualService
