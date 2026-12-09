-- Global top-20 Mog Score leaderboard, backed by an OrderedDataStore so
-- it covers every player who's ever played, not just who's online now.
-- Same pcall-retry convention as PlayerDataStore.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)

local STORE_NAME = "MogYourFriends_Leaderboard_v1"
local UPDATE_INTERVAL = 60 -- seconds
local MAX_RETRIES = 3
local TOP_N = 20

local store = DataStoreService:GetOrderedDataStore(STORE_NAME)

local LeaderboardService = {}

local getLeaderboardRemote = Net.get("GetLeaderboard")
local leaderboardDataRemote = Net.get("LeaderboardData")

local function attempt(fn)
	for i = 1, MAX_RETRIES do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		task.wait(1 * i)
	end
	return false, nil
end

function LeaderboardService.updatePlayer(player: Player)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	attempt(function()
		store:SetAsync(tostring(player.UserId), math.floor(data.mogScore))
	end)
end

local function resolveName(userId: number): string
	local online = Players:GetPlayerByUserId(userId)
	if online then
		return online.Name
	end
	local ok, name = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	return ok and name or ("Player_" .. userId)
end

function LeaderboardService.getTop(n: number)
	local ok, pages = attempt(function()
		return store:GetSortedAsync(false, n)
	end)
	if not ok then
		return {}
	end

	local page = pages:GetCurrentPage()
	local results = {}
	for _, entry in page do
		local userId = tonumber(entry.key)
		table.insert(results, {
			userId = userId,
			name = resolveName(userId),
			mogScore = entry.value,
		})
	end
	return results
end

getLeaderboardRemote.OnServerEvent:Connect(function(player)
	leaderboardDataRemote:FireClient(player, LeaderboardService.getTop(TOP_N))
end)

task.spawn(function()
	while true do
		task.wait(UPDATE_INTERVAL)
		for _, player in Players:GetPlayers() do
			LeaderboardService.updatePlayer(player)
		end
	end
end)

return LeaderboardService
