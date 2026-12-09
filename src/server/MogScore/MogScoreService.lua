-- Owns Mog Score. Every change goes through addMogScore so tier-ups are
-- detected in exactly one place, wherever the score came from (tasks,
-- passive Aura Farming, battle steals, ascension resets).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local TaskConfig = require(ReplicatedStorage.Shared.Config.TaskConfig)
local TierConfig = require(ReplicatedStorage.Shared.Config.TierConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local AvatarMorphService = require(script.Parent.Parent.AvatarMorph.AvatarMorphService)
local CurrencyService = require(script.Parent.Parent.Currency.CurrencyService)
local IncomeService = require(script.Parent.Parent.Farming.IncomeService)
local AnnouncementService = require(script.Parent.Parent.Social.AnnouncementService)
local EventService = require(script.Parent.Parent.Events.EventService)
local QuestService = require(script.Parent.Parent.Progression.QuestService)

local MogScoreService = {}

local ANNOUNCE_FROM_TIER = 5 -- Sigma and up get a server-wide shout-out
local TASK_CLOUT_INCOME_SHARE = 0.5

local completeTaskRemote = Net.get("CompleteTask")
local mogScoreUpdatedRemote = Net.get("MogScoreUpdated")
local taskCompletedRemote = Net.get("TaskCompleted")
local tierUpRemote = Net.get("TierUp")

function MogScoreService.addMogScore(player: Player, amount: number)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end

	local oldTier = TierConfig.getTierIndex(data.mogScore)
	data.mogScore = math.max(0, data.mogScore + amount)
	local newTier = TierConfig.getTierIndex(data.mogScore)

	mogScoreUpdatedRemote:FireClient(player, data.mogScore)

	if newTier ~= oldTier then
		AvatarMorphService.refresh(player)
	end
	if newTier > oldTier then
		local tier = TierConfig.tiers[newTier]
		tierUpRemote:FireClient(player, tier.name)
		if newTier >= ANNOUNCE_FROM_TIER then
			AnnouncementService.announce(
				("%s just became %s!"):format(player.DisplayName, string.upper(tier.name)),
				tier.color
			)
		end
	end
end

-- Resets score without a tier-up celebration (used by Ascend).
function MogScoreService.setMogScore(player: Player, value: number)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	data.mogScore = value
	mogScoreUpdatedRemote:FireClient(player, data.mogScore)
	AvatarMorphService.refresh(player)
end

function MogScoreService.completeTask(player: Player, taskId: string)
	local def = TaskConfig[taskId]
	if not def then
		return false, "unknown task"
	end

	local data = PlayerDataStore.get(player)
	if not data then
		return false, "data not loaded"
	end

	local lastCompleted = data.taskCooldowns[taskId]
	local now = os.time()
	if lastCompleted and (now - lastCompleted) < def.cooldownSeconds then
		return false, "on cooldown"
	end
	data.taskCooldowns[taskId] = now

	local cloutPerSecond, mogPerSecond = IncomeService.getRates(data)
	local flatMog = def.mogScoreReward
		* (1 + IncomeService.getGrindBonus(data))
		* IncomeService.getDecayMultiplier(data)
		* IncomeService.getMultiplier(data)
		* EventService.getMogMultiplier() -- the income part below already includes it via getRates
	local mogGain = flatMog + mogPerSecond * def.incomeSeconds
	local cloutGain = def.cloutReward + cloutPerSecond * def.incomeSeconds * TASK_CLOUT_INCOME_SHARE

	MogScoreService.addMogScore(player, mogGain)
	CurrencyService.addClout(player, cloutGain)
	taskCompletedRemote:FireClient(player, taskId, mogGain, cloutGain)
	QuestService.track(player, "task", 1)

	return true, data.mogScore
end

completeTaskRemote.OnServerEvent:Connect(function(player, taskId)
	if type(taskId) ~= "string" then
		return
	end
	MogScoreService.completeTask(player, taskId)
end)

function MogScoreService.getMogScore(player: Player): number
	local data = PlayerDataStore.get(player)
	return data and data.mogScore or 0
end

-- Initial score for the HUD on join (it otherwise only hears changes).
PlayerDataStore.onLoaded(function(player, data)
	mogScoreUpdatedRemote:FireClient(player, data.mogScore)
end)

return MogScoreService
