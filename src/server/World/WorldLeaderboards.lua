-- Data for the big in-world leaderboards in the hub (WorldBuilder builds
-- the boards, client/World/WorldBoards renders them with headshots).
--
--   mog         reuses Leaderboard/LeaderboardService (its OrderedDataStore
--               "MogYourFriends_Leaderboard_v1", written every 60 s)
--   clout       own OrderedDataStore "MogYourFriends_LB_Clout_v1"
--   ascensions  own OrderedDataStore "MogYourFriends_LB_Ascensions_v1"
--
-- One integer per player keyed tostring(UserId), written on join and every
-- WRITE_INTERVAL. Every REFRESH_INTERVAL the global top 10 is merged with
-- the live values of players in this server (so boards are never empty
-- in Studio / when DataStores fail) and stored as a JSON attribute
-- "Entries" ([{ u = userId, n = name, v = value }]) on every board part
-- tagged "WorldLeaderboard" whose attribute "Stat" names the stat.

local CollectionService = game:GetService("CollectionService")
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)

local WorldLeaderboards = {}

local TOP_N = 10
local WRITE_INTERVAL = 75
local REFRESH_INTERVAL = 75
local MAX_VALUE = 2 ^ 53

local STATS = {
	clout = { store = "MogYourFriends_LB_Clout_v1", field = "clout" },
	ascensions = { store = "MogYourFriends_LB_Ascensions_v1", field = "ascensions" },
	mog = { store = nil, field = "mogScore" }, -- LeaderboardService's store
}
local STAT_ORDER = { "mog", "clout", "ascensions" }

local stores: { [string]: OrderedDataStore } = {}
for _, stat in STAT_ORDER do
	local def = STATS[stat]
	if def.store then
		local ok, store = pcall(DataStoreService.GetOrderedDataStore, DataStoreService, def.store)
		if ok then
			stores[stat] = store
		end
	end
end

local nameCache: { [number]: string } = {}

local function resolveName(userId: number): string
	local online = Players:GetPlayerByUserId(userId)
	if online then
		nameCache[userId] = online.DisplayName
		return online.DisplayName
	end
	if nameCache[userId] then
		return nameCache[userId]
	end
	local ok, name = pcall(Players.GetNameFromUserIdAsync, Players, userId)
	local resolved = if ok and type(name) == "string" then name else ("Player_" .. userId)
	nameCache[userId] = resolved
	return resolved
end

local function valueOf(data, field: string): number
	local v = data and data[field]
	if type(v) ~= "number" or v ~= v then
		return 0
	end
	return math.clamp(math.floor(v), 0, MAX_VALUE)
end

local function writePlayer(player: Player)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	for stat, store in stores do
		local value = valueOf(data, STATS[stat].field)
		pcall(store.UpdateAsync, store, tostring(player.UserId), function()
			return value
		end)
	end
end

local function fetchGlobal(stat: string): { { u: number, v: number } }
	local results = {}
	if stat == "mog" then
		local ok, LeaderboardService = pcall(require, script.Parent.Parent.Leaderboard.LeaderboardService)
		if ok and LeaderboardService and LeaderboardService.getTop then
			local okTop, top = pcall(LeaderboardService.getTop, TOP_N)
			if okTop and type(top) == "table" then
				for _, entry in top do
					if type(entry) == "table" and entry.userId then
						table.insert(results, { u = entry.userId, v = tonumber(entry.mogScore) or 0, n = entry.name })
					end
				end
			end
		end
		return results
	end
	local store = stores[stat]
	if not store then
		return results
	end
	local ok, pages = pcall(store.GetSortedAsync, store, false, TOP_N)
	if not ok or not pages then
		return results
	end
	local okPage, page = pcall(pages.GetCurrentPage, pages)
	if not okPage then
		return results
	end
	for _, entry in page do
		local userId = tonumber(entry.key)
		if userId then
			table.insert(results, { u = userId, v = entry.value })
		end
	end
	return results
end

local function buildEntries(stat: string)
	local merged: { [number]: { u: number, v: number, n: string? } } = {}
	for _, entry in fetchGlobal(stat) do
		merged[entry.u] = entry
	end
	-- Live values beat the (up to a minute old) stored ones.
	for _, player in Players:GetPlayers() do
		local data = PlayerDataStore.get(player)
		if data then
			local value = valueOf(data, STATS[stat].field)
			local existing = merged[player.UserId]
			if not existing or value > existing.v then
				merged[player.UserId] = { u = player.UserId, v = value }
			end
		end
	end
	local list = {}
	for _, entry in merged do
		table.insert(list, entry)
	end
	table.sort(list, function(a, b)
		if a.v == b.v then
			return a.u < b.u
		end
		return a.v > b.v
	end)
	local out = {}
	for i = 1, math.min(TOP_N, #list) do
		local entry = list[i]
		table.insert(out, { u = entry.u, v = entry.v, n = resolveName(entry.u) })
	end
	return out
end

function WorldLeaderboards.refresh()
	local encoded: { [string]: string } = {}
	for _, stat in STAT_ORDER do
		local ok, entries = pcall(buildEntries, stat)
		if ok then
			encoded[stat] = HttpService:JSONEncode(entries)
		else
			warn("[WorldLeaderboards] " .. stat .. ": " .. tostring(entries))
		end
	end
	for _, board in CollectionService:GetTagged("WorldLeaderboard") do
		local stat = board:GetAttribute("Stat")
		if type(stat) == "string" and encoded[stat] then
			board:SetAttribute("Entries", encoded[stat])
			board:SetAttribute("UpdatedAt", os.time())
		end
	end
end

PlayerDataStore.onLoaded(function(player)
	task.spawn(writePlayer, player)
	task.delay(3, WorldLeaderboards.refresh)
end)

Players.PlayerRemoving:Connect(function(player)
	writePlayer(player)
end)

task.spawn(function()
	task.wait(5)
	WorldLeaderboards.refresh()
	local sinceWrite = 0
	while true do
		task.wait(REFRESH_INTERVAL)
		sinceWrite += REFRESH_INTERVAL
		if sinceWrite >= WRITE_INTERVAL then
			sinceWrite = 0
			for _, player in Players:GetPlayers() do
				task.spawn(writePlayer, player)
			end
		end
		WorldLeaderboards.refresh()
	end
end)

return WorldLeaderboards
