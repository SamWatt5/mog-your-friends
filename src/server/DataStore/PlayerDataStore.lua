-- Thin wrapper around DataStoreService: load-on-join, autosave loop, save-on-leave.
-- Keeps retry/pcall noise out of the gameplay services.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")

local STORE_NAME = "MogYourFriends_PlayerData_v1"
local AUTOSAVE_INTERVAL = 120 -- seconds
local MAX_RETRIES = 3

local store = DataStoreService:GetDataStore(STORE_NAME)

local PlayerDataStore = {}

local DEFAULT_DATA = {
	mogScore = 0,
	clout = 0, -- spendable currency: see Currency/CurrencyService.lua
	activeBoosts = {}, -- list of { boostId, expiresAt }, see Currency/BoostService.lua
	processedPurchaseIds = {}, -- recent Robux receipt ids, see Monetization/ReceiptService.lua
	taskCooldowns = {}, -- [taskId] = unix timestamp last completed
	inventory = {}, -- list of Aura ids owned
	equipped = {}, -- up to 3 Aura ids
	pityCounters = { Premium = 0, Standard = 0 },
}

local cache: { [number]: typeof(DEFAULT_DATA) } = {}

local function deepCopy(tbl)
	local copy = {}
	for k, v in pairs(tbl) do
		copy[k] = (type(v) == "table") and deepCopy(v) or v
	end
	return copy
end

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

function PlayerDataStore.load(player: Player)
	local key = "Player_" .. player.UserId
	local ok, data = attempt(function()
		return store:GetAsync(key)
	end)

	if ok and data then
		cache[player.UserId] = data
	else
		cache[player.UserId] = deepCopy(DEFAULT_DATA)
	end

	return cache[player.UserId]
end

function PlayerDataStore.get(player: Player)
	return cache[player.UserId]
end

function PlayerDataStore.save(player: Player)
	local data = cache[player.UserId]
	if not data then
		return
	end

	local key = "Player_" .. player.UserId
	attempt(function()
		store:SetAsync(key, data)
	end)
end

function PlayerDataStore.release(player: Player)
	PlayerDataStore.save(player)
	cache[player.UserId] = nil
end

Players.PlayerAdded:Connect(function(player)
	PlayerDataStore.load(player)
end)

-- PlayerAdded never fires for a player already in the game when this
-- connects -- e.g. Studio's Play Solo test player can already exist
-- before server scripts finish running -- so load for anyone already here.
for _, player in Players:GetPlayers() do
	PlayerDataStore.load(player)
end

Players.PlayerRemoving:Connect(function(player)
	PlayerDataStore.release(player)
end)

task.spawn(function()
	while true do
		task.wait(AUTOSAVE_INTERVAL)
		for _, player in Players:GetPlayers() do
			PlayerDataStore.save(player)
		end
	end
end)

game:BindToClose(function()
	for _, player in Players:GetPlayers() do
		PlayerDataStore.save(player)
	end
end)

return PlayerDataStore
