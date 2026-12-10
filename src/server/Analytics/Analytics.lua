-- AnalyticsService helpers (see the rbx-instrument-analytics skill).
-- Single source of truth for every analytics call so the schema lives in
-- one place. Every call is pcall-wrapped: analytics must never break
-- gameplay (bad args, rate limits, Studio quirks).
--
-- Schema (keep stable -- renaming breaks dashboard history):
--   Economy, currency "Clout" (the only currency; Mog Score is a score,
--   not a spendable resource, so it's not logged as one).
--     Sources: transactionType = enum names (Gameplay, TimedReward,
--       Onboarding, Shop, IAP) or "Code" / "Spin"; itemSku says what.
--       Passive Aura Farming ticks every second, so it goes through
--       cloutSourceBatched (one event per player per minute).
--     Sinks:   Shop (capsules, boosts), Gameplay (ascend).
--   Onboarding funnel: ONBOARDING_STEPS below (TutorialService).
--   Custom events (each name uses one of the 100 slots, so few names +
--   custom fields): "MinigameGrade" (value = score 0..100,
--   CF01 = "Task - id", CF02 = "Grade - X"), "MogCheck" (value = score
--   gap, CF01 = "Outcome - Win|Tie", CF02 = "Gap - bucket"),
--   "TutorialSkipped" (value = step skipped at).
--
-- Server only: AnalyticsService calls from a LocalScript silently no-op.

local AnalyticsService = game:GetService("AnalyticsService")
local Players = game:GetService("Players")

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)

local Analytics = {}

Analytics.CURRENCY = "Clout"

-- Onboarding funnel step names by step number. Append only; never renumber.
Analytics.ONBOARDING_STEPS = {
	[1] = "Player Joined",
	[2] = "First Grind",
	[3] = "First Capsule",
	[4] = "Aura Equipped",
	[5] = "Quests Opened", -- last step = tutorial complete
}

local FIELD = {
	Enum.AnalyticsCustomFieldKeys.CustomField01.Name,
	Enum.AnalyticsCustomFieldKeys.CustomField02.Name,
	Enum.AnalyticsCustomFieldKeys.CustomField03.Name,
}

local BATCH_FLUSH_SECONDS = 60

local function isLive(player: Player?): boolean
	return typeof(player) == "Instance" and player:IsA("Player") and player.Parent == Players
end

-- { "Task - gym", "Grade - Perfect" } -> CustomField01/02 dictionary (strings only, max 3).
function Analytics.fields(...: string?): { [string]: string }?
	local out = {}
	local any = false
	for i = 1, math.min(select("#", ...), 3) do
		local value = select(i, ...)
		if value ~= nil then
			out[FIELD[i]] = tostring(value)
			any = true
		end
	end
	return if any then out else nil
end

local function balanceOf(player: Player): number
	local data = PlayerDataStore.get(player)
	return data and math.floor(data.clout) or 0
end

local function logEconomy(player: Player, flow: Enum.AnalyticsEconomyFlowType, amount: number, transactionType: string, itemSku: string?, customFields)
	if not isLive(player) or type(amount) ~= "number" or amount ~= amount then
		return
	end
	amount = math.floor(math.abs(amount))
	if amount <= 0 then
		return
	end
	local ok, err = pcall(function()
		AnalyticsService:LogEconomyEvent(
			player,
			flow,
			Analytics.CURRENCY,
			amount,
			balanceOf(player), -- read AFTER the wallet write: call these only after addClout/spendClout succeeded
			transactionType,
			itemSku,
			customFields
		)
	end)
	if not ok then
		warn("[Analytics] economy event failed: " .. tostring(err))
	end
end

-- Call right AFTER CurrencyService.addClout succeeded.
-- transactionType: Enum.AnalyticsEconomyTransactionType.X.Name or "Code"/"Spin".
function Analytics.cloutSource(player: Player, amount: number, transactionType: string, itemSku: string?, customFields: { [string]: string }?)
	logEconomy(player, Enum.AnalyticsEconomyFlowType.Source, amount, transactionType, itemSku, customFields)
end

-- Call right AFTER CurrencyService.spendClout returned true.
function Analytics.cloutSink(player: Player, amount: number, transactionType: string, itemSku: string?, customFields: { [string]: string }?)
	logEconomy(player, Enum.AnalyticsEconomyFlowType.Sink, amount, transactionType, itemSku, customFields)
end

-- High-frequency sources (passive farming, 1 Hz) are summed and logged once a minute.
local batched: { [Player]: { [string]: { amount: number, transactionType: string, itemSku: string } } } = {}

function Analytics.cloutSourceBatched(player: Player, amount: number, transactionType: string, itemSku: string)
	if type(amount) ~= "number" or amount ~= amount or amount <= 0 then
		return
	end
	local bucket = batched[player]
	if not bucket then
		bucket = {}
		batched[player] = bucket
	end
	local key = transactionType .. "|" .. itemSku
	local entry = bucket[key]
	if not entry then
		entry = { amount = 0, transactionType = transactionType, itemSku = itemSku }
		bucket[key] = entry
	end
	entry.amount += amount
end

local function flush(player: Player)
	local bucket = batched[player]
	batched[player] = nil
	if not bucket then
		return
	end
	for _, entry in bucket do
		logEconomy(player, Enum.AnalyticsEconomyFlowType.Source, entry.amount, entry.transactionType, entry.itemSku)
	end
end

-- One-time onboarding funnel. Repeats are ignored by Roblox (but still cost rate limit),
-- so callers only log a step when the saved tutorial progress first reaches it.
function Analytics.onboardingStep(player: Player, step: number)
	local name = Analytics.ONBOARDING_STEPS[step]
	if not name or not isLive(player) then
		return
	end
	local ok, err = pcall(function()
		AnalyticsService:LogOnboardingFunnelStepEvent(player, step, name)
	end)
	if not ok then
		warn("[Analytics] onboarding step failed: " .. tostring(err))
	end
end

function Analytics.custom(player: Player, eventName: string, value: number?, customFields: { [string]: string }?)
	if not isLive(player) or type(eventName) ~= "string" then
		return
	end
	local ok, err = pcall(function()
		AnalyticsService:LogCustomEvent(player, eventName, value or 1, customFields)
	end)
	if not ok then
		warn("[Analytics] custom event failed: " .. tostring(err))
	end
end

-- Minigame result: value = score as 0..100 so the dashboard shows the distribution.
function Analytics.minigameGrade(player: Player, taskId: string, gradeId: string, score: number)
	local value = if type(score) == "number" and score == score then math.floor(math.clamp(score, 0, 1) * 100 + 0.5) else 0
	Analytics.custom(player, "MinigameGrade", value, Analytics.fields("Task - " .. tostring(taskId), "Grade - " .. tostring(gradeId)))
end

local function gapBucket(gap: number): string
	if gap < 100 then
		return "<100"
	elseif gap < 10000 then
		return "100-10K"
	elseif gap < 1000000 then
		return "10K-1M"
	end
	return "1M+"
end

-- Logged once per Mog Check, for the initiator. value = absolute score gap.
function Analytics.mogCheck(player: Player, outcome: string, gap: number)
	Analytics.custom(player, "MogCheck", math.floor(math.abs(gap)), Analytics.fields("Outcome - " .. outcome, "Gap - " .. gapBucket(math.abs(gap))))
end

Players.PlayerRemoving:Connect(flush)

task.spawn(function()
	while true do
		task.wait(BATCH_FLUSH_SECONDS)
		for player in batched do
			if player.Parent == Players then
				flush(player)
			else
				batched[player] = nil
			end
		end
	end
end)

return Analytics
