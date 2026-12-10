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
	clout = 100, -- enough for a couple of Chopped Capsules: first hatch is instant
	activeBoosts = {}, -- list of { boostId, expiresAt }, see Currency/BoostService.lua
	processedPurchaseIds = {}, -- recent Robux receipt ids, see Monetization/ReceiptService.lua
	taskCooldowns = {}, -- [taskId] = unix timestamp last completed
	inventory = {}, -- list of Aura item ids owned (see shared/AuraUtil.lua)
	equipped = {}, -- equipped Aura item ids, capped by InventoryService.getMaxEquipped
	pityCounters = {}, -- [capsuleId] = opens since last pity-floor-or-better drop
	discovered = {}, -- [baseAuraId] = true, for the Aura Index
	ascensions = 0,
	capsulesOpened = 0,
	dailyStreak = 0,
	bestStreak = 0, -- longest Great/Perfect task streak, see MogScore/MogScoreService.lua
	lastDailyDay = 0, -- os.time() // 86400 of the last claimed daily reward
	lastOnline = 0, -- unix time of the last save, for offline earnings
	quests = { day = 0, list = {} }, -- daily quests, see Progression/QuestService.lua
	unlockedZones = {}, -- [zoneId] = true once reached, see World/ZoneService.lua
	redeemedCodes = {}, -- [CODE] = true, see Progression/CodeService.lua
	spins = 0, -- banked extra Spin Wheel spins, see Progression/SpinService.lua
	lastFreeSpin = 0, -- os.time() of the last free daily spin
	pendingSpin = 0, -- segment index of a spin not yet paid out (0 = none)
	indexMilestones = {}, -- ["c3"] = true, Index milestones paid, see Progression/IndexRewardService.lua
	autoGrindEnabled = true, -- Auto-Grind gamepass toggle, see Monetization/GamepassService.lua
	tutorialStep = 1, -- 1..4 current step, 5 done, 0 skipped; see Progression/TutorialService.lua
	mogOffWins = 0, -- MOG OFF boss fights won, see Events/MogOffService.lua
	pets = {}, -- list of { uid, petId } Mog Minions, see Pets/PetService.lua
	equippedPets = {}, -- uids of equipped pets (max PetConfig.MAX_EQUIPPED)
	petSeq = 0, -- last pet uid handed out
	petIndex = {}, -- [petId] = true, pets ever discovered
}

local cache: { [number]: typeof(DEFAULT_DATA) } = {}
local loadedCallbacks: { (Player, typeof(DEFAULT_DATA)) -> () } = {}

local function deepCopy(tbl)
	local copy = {}
	for k, v in pairs(tbl) do
		copy[k] = (type(v) == "table") and deepCopy(v) or v
	end
	return copy
end

-- Older saves predate newer fields; fill anything missing from defaults
-- so services never have to nil-check a field that's in DEFAULT_DATA.
local function reconcile(data)
	for key, value in pairs(DEFAULT_DATA) do
		if data[key] == nil then
			data[key] = (type(value) == "table") and deepCopy(value) or value
		end
	end
	return data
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

local function keyFor(player: Player): string
	return "Player_" .. player.UserId
end

function PlayerDataStore.load(player: Player)
	local ok, data = attempt(function()
		return store:GetAsync(keyFor(player))
	end)

	if ok and type(data) == "table" then
		cache[player.UserId] = reconcile(data)
	else
		cache[player.UserId] = deepCopy(DEFAULT_DATA)
	end

	-- The player may have left while GetAsync was yielding.
	if player.Parent ~= Players then
		cache[player.UserId] = nil
		return nil
	end

	local loaded = cache[player.UserId]
	for _, callback in loadedCallbacks do
		task.spawn(callback, player, loaded)
	end
	return loaded
end

-- Runs callback once per player as soon as their data is loaded --
-- including players whose data loaded before this was registered, so
-- module require order doesn't matter.
function PlayerDataStore.onLoaded(callback: (Player, typeof(DEFAULT_DATA)) -> ())
	table.insert(loadedCallbacks, callback)
	for _, player in Players:GetPlayers() do
		local data = cache[player.UserId]
		if data then
			task.spawn(callback, player, data)
		end
	end
end

function PlayerDataStore.get(player: Player)
	return cache[player.UserId]
end

function PlayerDataStore.save(player: Player)
	local data = cache[player.UserId]
	if not data then
		return
	end

	data.lastOnline = os.time()
	attempt(function()
		store:SetAsync(keyFor(player), data, { player.UserId })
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
	task.spawn(PlayerDataStore.load, player)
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
		task.spawn(PlayerDataStore.save, player)
	end
	task.wait(3)
end)

return PlayerDataStore
