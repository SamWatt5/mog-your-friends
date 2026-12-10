-- "Aura Farming" rates: what a player's equipped Auras earn per second.
-- Pure calculation, no state -- tasks, the passive tick, rewards and
-- offline earnings all read from here so they always agree.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AuraUtil = require(ReplicatedStorage.Shared.AuraUtil)

local BoostService = require(script.Parent.Parent.Currency.BoostService)
local EventService = require(script.Parent.Parent.Events.EventService)
local Perks = require(script.Parent.Parent.Monetization.Perks)
local PetBoosts = require(script.Parent.Parent.Pets.PetBoosts)

local IncomeService = {}

local ASCENSION_BONUS = 0.5 -- +50% income per ascension
local INDEX_BONUS = 0.02 -- +2% income per Aura discovered in the Index
local BATTLE_LOSS_PENALTY = 0.25 -- -25% Mog gain while the loss debuff is active

local function countDiscovered(data): number
	local n = 0
	for _ in data.discovered do
		n += 1
	end
	return n
end

function IncomeService.getMultiplier(data): number
	return (1 + ASCENSION_BONUS * data.ascensions) * (1 + INDEX_BONUS * countDiscovered(data))
end

function IncomeService.getGrindBonus(data): number
	return AuraUtil.sumStat(data.equipped, "grindRate") + BoostService.getBonus(data, "grindRate")
end

-- Losing an Aura Battle sets data.decayUntil and cuts Mog gains until it
-- passes; decayResistance (Auras/boosts) softens, never reverses, the cut.
function IncomeService.getDecayMultiplier(data): number
	if not data.decayUntil or os.time() >= data.decayUntil then
		return 1
	end
	local resistance = AuraUtil.sumStat(data.equipped, "decayResistance")
		+ BoostService.getBonus(data, "decayResistance")
	local penalty = math.clamp(BATTLE_LOSS_PENALTY * (1 - resistance), 0, BATTLE_LOSS_PENALTY)
	return 1 - penalty
end

-- Returns cloutPerSecond, mogPerSecond.
function IncomeService.getRates(data): (number, number)
	local clout, mog = 0, 0
	for _, itemId in data.equipped do
		clout += AuraUtil.income(itemId)
		mog += AuraUtil.mogRate(itemId)
	end
	local multiplier = IncomeService.getMultiplier(data)
	local mogMultiplier = (1 + IncomeService.getGrindBonus(data)) * IncomeService.getDecayMultiplier(data)
	-- Server-wide events (2x Clout / Mog Rush); 1 when none is running.
	return clout * multiplier * EventService.getCloutMultiplier() * Perks.cloutMultiplier(data) * PetBoosts.cloutMultiplier(data),
		mog * multiplier * mogMultiplier * EventService.getMogMultiplier() * Perks.mogMultiplier(data)
end

-- Clout worth `seconds` of income, never less than `minimum`.
function IncomeService.scaledClout(data, minimum: number, seconds: number): number
	local cloutPerSecond = IncomeService.getRates(data)
	return math.max(minimum, math.floor(cloutPerSecond * seconds))
end

return IncomeService
