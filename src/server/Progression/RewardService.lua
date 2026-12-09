-- Retention rewards: a 7-day daily login streak (miss a day and it resets)
-- and playtime gifts that unlock as a session goes on. Both are free, so
-- free capsules here are free random items, not paid ones.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Format)
local RewardConfig = require(ReplicatedStorage.Shared.Config.RewardConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local CurrencyService = require(script.Parent.Parent.Currency.CurrencyService)
local BoostService = require(script.Parent.Parent.Currency.BoostService)
local IncomeService = require(script.Parent.Parent.Farming.IncomeService)
local AuraGachaService = require(script.Parent.Parent.AuraGacha.AuraGachaService)
local AnnouncementService = require(script.Parent.Parent.Social.AnnouncementService)

local RewardService = {}

local SECONDS_PER_DAY = 86400

local requestRewardsRemote = Net.get("RequestRewards")
local rewardsStateRemote = Net.get("RewardsState")
local claimDailyRemote = Net.get("ClaimDaily")
local claimPlaytimeRemote = Net.get("ClaimPlaytime")

local sessionStart: { [Player]: number } = {}
local playtimeClaimed: { [Player]: { [number]: boolean } } = {}

local function today(): number
	return os.time() // SECONDS_PER_DAY
end

local function grant(player: Player, reward: RewardConfig.Reward): string
	local data = PlayerDataStore.get(player)
	if not data then
		return reward.label
	end
	if reward.kind == "clout" then
		local amount = IncomeService.scaledClout(data, reward.amount or 0, reward.incomeSeconds or 0)
		CurrencyService.addClout(player, amount)
		return ("+%s Clout"):format(Format.abbreviate(amount))
	elseif reward.kind == "capsule" and reward.capsuleId then
		AuraGachaService.grantCapsules(player, reward.capsuleId, 1)
		return "Free " .. reward.label
	elseif reward.kind == "boost" and reward.boostId then
		BoostService.grantBoost(player, reward.boostId)
		return "Free " .. reward.label
	end
	return reward.label
end

-- The streak day the player would be on if they claimed right now.
local function pendingStreak(data): number
	if data.lastDailyDay == today() - 1 then
		return data.dailyStreak + 1
	end
	return 1
end

function RewardService.sendState(player: Player)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	local canClaimDaily = data.lastDailyDay ~= today()
	local claimed = playtimeClaimed[player] or {}
	local claimedList = {}
	for index in claimed do
		table.insert(claimedList, index)
	end
	rewardsStateRemote:FireClient(player, {
		canClaimDaily = canClaimDaily,
		streak = canClaimDaily and pendingStreak(data) or data.dailyStreak,
		secondsUntilNextDaily = (today() + 1) * SECONDS_PER_DAY - os.time(),
		sessionSeconds = os.time() - (sessionStart[player] or os.time()),
		playtimeClaimed = claimedList,
	})
end

claimDailyRemote.OnServerEvent:Connect(function(player)
	local data = PlayerDataStore.get(player)
	if not data or data.lastDailyDay == today() then
		return
	end
	data.dailyStreak = pendingStreak(data)
	data.lastDailyDay = today()
	local reward = RewardConfig.daily[math.min(data.dailyStreak, #RewardConfig.daily)]
	local text = grant(player, reward)
	AnnouncementService.notify(player, ("Day %d streak! %s"):format(data.dailyStreak, text), "success")
	RewardService.sendState(player)
end)

claimPlaytimeRemote.OnServerEvent:Connect(function(player, index)
	local entry = type(index) == "number" and RewardConfig.playtime[index]
	local start = sessionStart[player]
	if not entry or not start then
		return
	end
	local claimed = playtimeClaimed[player]
	if claimed[index] or os.time() - start < entry.minutes * 60 then
		return
	end
	claimed[index] = true
	AnnouncementService.notify(player, "Gift: " .. grant(player, entry.reward), "success")
	RewardService.sendState(player)
end)

requestRewardsRemote.OnServerEvent:Connect(RewardService.sendState)

PlayerDataStore.onLoaded(function(player)
	sessionStart[player] = os.time()
	playtimeClaimed[player] = {}
	RewardService.sendState(player)
end)

Players.PlayerRemoving:Connect(function(player)
	sessionStart[player] = nil
	playtimeClaimed[player] = nil
end)

return RewardService
