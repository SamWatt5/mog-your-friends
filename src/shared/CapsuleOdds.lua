-- Single source of truth for capsule odds. The server rolls with
-- CapsuleOdds.rarityOdds() and sends the very same table to the client to
-- display, so the published % odds can never drift from the real ones
-- (Roblox requires accurate odds, updated for luck boosts, before any paid
-- random item purchase).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)
local MutationConfig = require(ReplicatedStorage.Shared.Config.MutationConfig)
local CapsuleConfig = require(ReplicatedStorage.Shared.Config.CapsuleConfig)

local CapsuleOdds = {}

-- Luck nudges weight toward rarer tiers without a hard cliff: each rung
-- above the capsule's cheapest drop gets 10% more weight per point of luck.
function CapsuleOdds.rarityOdds(capsuleId: string, luckBonus: number): { { rarity: string, percent: number } }
	local capsule = CapsuleConfig.byId[capsuleId]
	if not capsule then
		return {}
	end

	local adjusted = {}
	local total = 0
	local rung = 0
	for _, name in RarityConfig.order do
		local weight = capsule.weights[name]
		if weight then
			local w = weight * (1 + luckBonus * rung * 0.1)
			table.insert(adjusted, { rarity = name, weight = w })
			total += w
			rung += 1
		end
	end

	local result = {}
	for _, entry in adjusted do
		table.insert(result, { rarity = entry.rarity, percent = entry.weight / total * 100 })
	end
	return result
end

function CapsuleOdds.mutationOdds(): { { name: string, percent: number } }
	local result = {}
	local mutated = 0
	for _, def in MutationConfig.list do
		table.insert(result, { name = def.name, percent = def.chance })
		mutated += def.chance
	end
	table.insert(result, 1, { name = "None", percent = 100 - mutated })
	return result
end

return CapsuleOdds
