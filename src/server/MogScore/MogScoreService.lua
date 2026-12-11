-- Owns Mog Score. Every change goes through addMogScore so tier-ups are
-- detected in exactly one place, wherever the score came from (tasks,
-- passive Aura Farming, battle steals, ascension resets).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local TaskConfig = require(ReplicatedStorage.Shared.Config.TaskConfig)
local TierConfig = require(ReplicatedStorage.Shared.Config.TierConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local Analytics = require(script.Parent.Parent.Analytics.Analytics)
local AvatarMorphService = require(script.Parent.Parent.AvatarMorph.AvatarMorphService)
local CurrencyService = require(script.Parent.Parent.Currency.CurrencyService)
local IncomeService = require(script.Parent.Parent.Farming.IncomeService)
local AnnouncementService = require(script.Parent.Parent.Social.AnnouncementService)
local EventService = require(script.Parent.Parent.Events.EventService)
local Perks = require(script.Parent.Parent.Monetization.Perks)
local ZoneService = require(script.Parent.Parent.World.ZoneService)
local PetBoosts = require(script.Parent.Parent.Pets.PetBoosts)
local QuestService = require(script.Parent.Parent.Progression.QuestService)

local MogScoreService = {}

local ANNOUNCE_FROM_TIER = 5 -- Sigma and up get a server-wide shout-out
local TASK_CLOUT_INCOME_SHARE = 0.5

local startTaskRemote = Net.get("StartTask")
local taskStartedRemote = Net.get("TaskStarted")
local completeTaskRemote = Net.get("CompleteTask")
local cancelTaskRemote = Net.get("CancelTask")
local taskStreakRemote = Net.get("TaskStreak")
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

-- Quick-time-event sessions. A task is played as a short client minigame:
--   client  StartTask(taskId)            -> server checks cooldown, opens a session
--   server  TaskStarted(taskId, seed)     (seed = false plus reason, remaining on rejection)
--   client  CompleteTask(taskId, score)  -> needs an open session for that task that is
--                                           at least def.minSeconds old; score clamped 0..1
--   client  CancelTask(taskId)           -> player quit; no completion, no cooldown
--   server  TaskCompleted(taskId, mogGain, cloutGain, gradeId, streak)
--   server  TaskStreak(streak)            (dev command / explicit streak changes)
-- The score itself is client-reported, so it can only scale a reward the
-- cooldown and minSeconds already bound (Perfect x Max streak = 4x).
type Session = { taskId: string, startedAt: number }
type StreakState = { streak: number, lastAt: number }

local SESSION_MAX_SECONDS = 90 -- a session older than this is stale (left open, AFK)

local sessions: { [Player]: Session } = {}

-- Task the player is playing right now (Auto-Grind skips it).
function MogScoreService.getSessionTaskId(player: Player): string?
	local session = sessions[player]
	return session and session.taskId
end

-- When the player last tapped a task themselves (any StartTask, even one
-- refused for cooldown), or joined. Auto-Grind waits until they've been
-- idle for a while, so it never takes tasks out from under someone playing.
local lastManualAt: { [Player]: number } = {}

function MogScoreService.getIdleSeconds(player: Player): number
	return os.clock() - (lastManualAt[player] or 0)
end

Players.PlayerAdded:Connect(function(player)
	lastManualAt[player] = os.clock()
end)
for _, player in Players:GetPlayers() do
	lastManualAt[player] = lastManualAt[player] or os.clock()
end
local streaks: { [Player]: StreakState } = {}

local function getStreakState(player: Player): StreakState
	local state = streaks[player]
	if not state then
		state = { streak = 0, lastAt = 0 }
		streaks[player] = state
	end
	-- Idle too long: the streak quietly expires.
	if state.streak > 0 and os.clock() - state.lastAt > TaskConfig.STREAK_IDLE_SECONDS then
		state.streak = 0
	end
	return state
end

local function cooldownRemaining(data, def: TaskConfig.TaskDef): number
	local lastCompleted = data.taskCooldowns[def.id]
	if not lastCompleted then
		return 0
	end
	return math.max(0, def.cooldownSeconds - (os.time() - lastCompleted))
end

-- Pays out one completion. score (0..1) picks the grade; Great/Perfect
-- extend the streak, Good/Miss reset it. Also callable directly by server
-- code (no session check here -- that's the remote handler's job).
function MogScoreService.completeTask(player: Player, taskId: string, score: number?)
	local def = TaskConfig.get(taskId)
	if not def then
		return false, "unknown task"
	end

	local data = PlayerDataStore.get(player)
	if not data then
		return false, "data not loaded"
	end

	if cooldownRemaining(data, def) > 0 then
		return false, "on cooldown"
	end
	data.taskCooldowns[taskId] = os.time()

	local finalScore = math.clamp(score or 1, 0, 1)
	local grade = TaskConfig.gradeFor(finalScore)

	local streakState = getStreakState(player)
	if grade.keepsStreak then
		streakState.streak += 1
	else
		streakState.streak = 0
	end
	streakState.lastAt = os.clock()
	local streak = streakState.streak
	if streak > (data.bestStreak or 0) then
		data.bestStreak = streak
	end

	local multiplier = grade.multiplier * TaskConfig.streakMultiplier(streak) * PetBoosts.taskMultiplier(data)
	-- Zone stations pay more (x1 unless standing at an unlocked zone's station).
	multiplier *= (ZoneService.getTaskMultiplier(player, def.id))

	local cloutPerSecond, mogPerSecond = IncomeService.getRates(data)
	local flatMog = def.mogScoreReward
		* (1 + IncomeService.getGrindBonus(data))
		* IncomeService.getDecayMultiplier(data)
		* IncomeService.getMultiplier(data)
		* EventService.getMogMultiplier() -- the income part below already includes it via getRates
		* Perks.mogMultiplier(data)
	local mogGain = (flatMog + mogPerSecond * def.incomeSeconds) * multiplier
	local cloutGain = (def.cloutReward * Perks.cloutMultiplier(data) + cloutPerSecond * def.incomeSeconds * TASK_CLOUT_INCOME_SHARE) * multiplier

	MogScoreService.addMogScore(player, mogGain)
	CurrencyService.addClout(player, cloutGain)
	taskCompletedRemote:FireClient(player, taskId, mogGain, cloutGain, grade.id, streak)
	Analytics.cloutSource(player, cloutGain, Enum.AnalyticsEconomyTransactionType.Gameplay.Name, "Task_" .. taskId)
	Analytics.minigameGrade(player, taskId, grade.id, finalScore)
	local taskZone = TaskConfig.zoneOf(def.id)
	QuestService.track(player, "task", 1, { zone = taskZone, grade = grade.id })
	QuestService.track(player, "zoneMog", mogGain, { zone = taskZone })

	return true, data.mogScore
end

function MogScoreService.getStreak(player: Player): number
	return getStreakState(player).streak
end

function MogScoreService.setStreak(player: Player, streak: number)
	local state = getStreakState(player)
	state.streak = math.max(0, math.floor(streak))
	state.lastAt = os.clock()
	local data = PlayerDataStore.get(player)
	if data and state.streak > (data.bestStreak or 0) then
		data.bestStreak = state.streak
	end
	taskStreakRemote:FireClient(player, state.streak)
end

startTaskRemote.OnServerEvent:Connect(function(player, taskId)
	lastManualAt[player] = os.clock()
	local def = TaskConfig.get(taskId)
	if not def then
		return
	end
	local data = PlayerDataStore.get(player)
	if not data then
		taskStartedRemote:FireClient(player, def.id, false, "loading", 0)
		return
	end
	-- Each area has its own tasks: only startable while standing in that area.
	if TaskConfig.zoneOf(def.id) ~= ZoneService.getCurrentZone(player) then
		taskStartedRemote:FireClient(player, def.id, false, "wrongzone", 0)
		return
	end
	local remaining = cooldownRemaining(data, def)
	if remaining > 0 then
		taskStartedRemote:FireClient(player, def.id, false, "cooldown", remaining)
		return
	end
	-- One minigame at a time; starting another replaces the old session.
	sessions[player] = { taskId = def.id, startedAt = os.clock() }
	taskStartedRemote:FireClient(player, def.id, math.random(1, 2 ^ 30))
end)

completeTaskRemote.OnServerEvent:Connect(function(player, taskId, score)
	local def = TaskConfig.get(taskId)
	if not def then
		return
	end
	local session = sessions[player]
	if not session or session.taskId ~= def.id then
		return
	end
	local elapsed = os.clock() - session.startedAt
	if elapsed < def.minSeconds then
		return -- too fast to be a real play; keep the session so a legit retry can still land
	end
	sessions[player] = nil
	if elapsed > SESSION_MAX_SECONDS then
		return
	end
	-- NaN fails every comparison, so it falls to 0 here instead of slipping through clamp.
	local finalScore = if type(score) == "number" and score == score then math.clamp(score, 0, 1) else 0
	MogScoreService.completeTask(player, def.id, finalScore)
end)

cancelTaskRemote.OnServerEvent:Connect(function(player, taskId)
	local session = sessions[player]
	if session and session.taskId == taskId then
		sessions[player] = nil
	end
end)

Players.PlayerRemoving:Connect(function(player)
	sessions[player] = nil
	streaks[player] = nil
	lastManualAt[player] = nil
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
