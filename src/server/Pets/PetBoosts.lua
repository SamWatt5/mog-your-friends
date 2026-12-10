-- Pure pet-boost math from a player's saved data (no services, no state),
-- so IncomeService / MogScoreService can require it without a cycle.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PetConfig = require(ReplicatedStorage.Shared.Config.PetConfig)

local PetBoosts = {}

-- Pet ids (not uids) of the equipped pets, in equip order.
function PetBoosts.equippedIds(data): { string }
	local ids = {}
	if type(data) ~= "table" or type(data.pets) ~= "table" or type(data.equippedPets) ~= "table" then
		return ids
	end
	local byUid = {}
	for _, pet in data.pets do
		byUid[pet.uid] = pet.petId
	end
	for _, uid in data.equippedPets do
		local petId = byUid[uid]
		if petId and PetConfig.get(petId) then
			table.insert(ids, petId)
		end
	end
	return ids
end

-- Multiplier on task rewards (Mog + Clout from a task completion).
function PetBoosts.taskMultiplier(data): number
	local task = PetConfig.multipliers(PetBoosts.equippedIds(data))
	return task
end

-- Multiplier on passive Clout income.
function PetBoosts.cloutMultiplier(data): number
	local _, clout = PetConfig.multipliers(PetBoosts.equippedIds(data))
	return clout
end

return PetBoosts
