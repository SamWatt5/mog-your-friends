-- One place for every permanent multiplier from gamepasses and Aura Index
-- milestones, so the economy services need a single hook each:
--   IncomeService.getRates      clout * Perks.cloutMultiplier(data), mog * Perks.mogMultiplier(data)
--   MogScoreService.completeTask  flat task rewards use the same two
--   AuraGachaService.getLuckBonus  + Perks.luckBonus(data)
--   InventoryService.getMaxEquipped + Perks.extraEquipSlots(data)
-- Only light modules are required here, so any of those can require Perks
-- without a cycle.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GamepassConfig = require(ReplicatedStorage.Shared.Config.GamepassConfig)

local GamepassService = require(script.Parent.GamepassService)
local IndexRewardService = require(script.Parent.Parent.Progression.IndexRewardService)

local Perks = {}

function Perks.cloutMultiplier(data): number
	local multiplier = 1 + IndexRewardService.getCloutBonus(data)
	if GamepassService.hasData(data, "DoubleClout") then
		multiplier *= GamepassConfig.DOUBLE_CLOUT_MULTIPLIER
	end
	if GamepassService.hasData(data, "VIP") then
		multiplier *= 1 + GamepassConfig.VIP_BONUS
	end
	return multiplier
end

function Perks.mogMultiplier(data): number
	return if GamepassService.hasData(data, "VIP") then 1 + GamepassConfig.VIP_BONUS else 1
end

function Perks.luckBonus(data): number
	local bonus = IndexRewardService.getLuckBonus(data)
	if GamepassService.hasData(data, "Lucky") then
		bonus += GamepassConfig.LUCKY_BONUS
	end
	if GamepassService.hasData(data, "VIP") then
		bonus += GamepassConfig.VIP_BONUS
	end
	return bonus
end

function Perks.extraEquipSlots(data): number
	return if GamepassService.hasData(data, "ExtraSlot") then GamepassConfig.EXTRA_EQUIP_SLOTS else 0
end

return Perks
