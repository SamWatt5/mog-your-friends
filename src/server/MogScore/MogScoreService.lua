-- Handles task completion requests from the client, applies cooldowns,
-- rolls in any passive grindRate buff from equipped Auras, and updates
-- the player's Mog Score.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local TaskConfig = require(ReplicatedStorage.Shared.Config.TaskConfig)
local AuraCatalog = require(ReplicatedStorage.Shared.Config.AuraCatalog)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local AvatarMorphService = require(script.Parent.Parent.AvatarMorph.AvatarMorphService)
local LeaderboardService = require(script.Parent.Parent.Leaderboard.LeaderboardService)
local CurrencyService = require(script.Parent.Parent.Currency.CurrencyService)
local BoostService = require(script.Parent.Parent.Currency.BoostService)

local MogScoreService = {}

-- Losing an Aura Battle sets data.decayUntil and cuts grind rewards until
-- it passes; a decayResistance Aura softens (never reverses) that cut.
local BASE_DECAY_PENALTY = 0.25

local completeTaskRemote = Net.get("CompleteTask")
local mogScoreUpdatedRemote = Net.get("MogScoreUpdated")

local function sumEquippedStat(data, stat: string): number
	local total = 0
	for _, auraId in data.equipped do
		local def = AuraCatalog[auraId]
		if def and def.effect.stat == stat then
			local rarity = RarityConfig[def.rarity]
			total += def.effect.baseValue * rarity.statMultiplier
		end
	end
	return total
end

local function getGrindRateBonus(data): number
	return sumEquippedStat(data, "grindRate") + BoostService.getBonus(data, "grindRate")
end

local function getDecayMultiplier(data): number
	if not data.decayUntil or os.time() >= data.decayUntil then
		return 1
	end
	local resistance = sumEquippedStat(data, "decayResistance") + BoostService.getBonus(data, "decayResistance")
	local penalty = math.clamp(BASE_DECAY_PENALTY * (1 - resistance), 0, BASE_DECAY_PENALTY)
	return 1 - penalty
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

	local bonus = getGrindRateBonus(data)
	local reward = def.mogScoreReward * (1 + bonus) * getDecayMultiplier(data)

	data.mogScore += reward
	data.taskCooldowns[taskId] = now

	mogScoreUpdatedRemote:FireClient(player, data.mogScore)
	AvatarMorphService.refresh(player)
	LeaderboardService.updatePlayer(player)
	CurrencyService.addClout(player, def.cloutReward)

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

return MogScoreService
