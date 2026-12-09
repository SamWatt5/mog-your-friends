-- Inventory items are plain strings so saves, trading and table.find all
-- keep working: "rizz_crown" for a normal Aura, "rizz_crown|Gold" for a
-- mutated one. Every lookup goes through here instead of indexing
-- AuraCatalog directly, so the mutation suffix is never forgotten.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AuraCatalog = require(ReplicatedStorage.Shared.Config.AuraCatalog)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)
local MutationConfig = require(ReplicatedStorage.Shared.Config.MutationConfig)

local AuraUtil = {}

local SEPARATOR = "|"
local SELL_SECONDS_OF_INCOME = 30

function AuraUtil.make(baseId: string, mutation: string?): string
	if mutation then
		return baseId .. SEPARATOR .. mutation
	end
	return baseId
end

-- Returns the catalog entry and mutation name (nil = unmutated), or nil
-- for an id that isn't a real Aura -- so callers can validate client input
-- with the same call.
function AuraUtil.parse(itemId: string): (AuraCatalog.AuraDef?, string?)
	if type(itemId) ~= "string" then
		return nil, nil
	end
	local baseId, mutation = string.match(itemId, "^([^|]+)|?(.*)$")
	local def = baseId and AuraCatalog[baseId]
	if not def then
		return nil, nil
	end
	if mutation == "" then
		return def, nil
	end
	if not MutationConfig.byName[mutation] then
		return nil, nil
	end
	return def, mutation
end

function AuraUtil.isValid(itemId: string): boolean
	return (AuraUtil.parse(itemId)) ~= nil
end

function AuraUtil.mutationMultiplier(mutation: string?): number
	local def = mutation and MutationConfig.byName[mutation]
	return def and def.multiplier or 1
end

function AuraUtil.displayName(itemId: string): string
	local def, mutation = AuraUtil.parse(itemId)
	if not def then
		return itemId
	end
	return mutation and (mutation .. " " .. def.name) or def.name
end

function AuraUtil.rarityColor(itemId: string): Color3
	local def = AuraUtil.parse(itemId)
	local rarity = def and RarityConfig[def.rarity]
	return rarity and rarity.color or Color3.new(1, 1, 1)
end

-- Base Clout/sec for one equipped copy, before ascension/index bonuses.
function AuraUtil.income(itemId: string): number
	local def, mutation = AuraUtil.parse(itemId)
	if not def then
		return 0
	end
	return RarityConfig[def.rarity].income * AuraUtil.mutationMultiplier(mutation)
end

function AuraUtil.mogRate(itemId: string): number
	local def, mutation = AuraUtil.parse(itemId)
	if not def then
		return 0
	end
	return RarityConfig[def.rarity].mogRate * AuraUtil.mutationMultiplier(mutation)
end

function AuraUtil.sellValue(itemId: string): number
	return math.floor(AuraUtil.income(itemId) * SELL_SECONDS_OF_INCOME)
end

-- Total buff for one stat across a list of equipped items.
function AuraUtil.sumStat(equipped: { string }, stat: string): number
	local total = 0
	for _, itemId in equipped do
		local def = AuraUtil.parse(itemId)
		if def and def.effect.stat == stat then
			total += def.effect.baseValue * RarityConfig[def.rarity].statMultiplier
		end
	end
	return total
end

function AuraUtil.rarityIndex(rarityName: string): number
	return table.find(RarityConfig.order, rarityName) or 0
end

return AuraUtil
