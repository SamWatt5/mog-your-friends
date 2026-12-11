-- Player data: load-on-join, autosave loop, save-on-leave, BindToClose.
-- The DataStore logic (session locking, retries, budget, Studio fallback)
-- lives in SessionStore; this module wires it to Players and keeps the
-- public API the gameplay services use:
--   PlayerDataStore.get(player)            -> data table or nil (not loaded)
--   PlayerDataStore.onLoaded(cb(player, data))
--   PlayerDataStore.waitForData(player, timeout?) -> data or nil
--   PlayerDataStore.save(player)           -> fire-and-forget autosave style
--   PlayerDataStore.saveNow(player)        -> boolean, true once persisted
--                                             (or the Studio offline session)
--   PlayerDataStore.release(player)        -> final save + unlock
--
-- Safety rules (see SessionStore header for details):
--   * If loading fails on a live server the player is kicked with a
--     friendly message; defaults are never saved over real data.
--   * Session lock in the record (_lock) stops two servers clobbering each
--     other on teleport/rejoin; a server that lost the lock kicks its copy.
--   * Key = "Player_<UserId>", UserId passed as the RTBF userIds tag.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local SessionStore = require(script.Parent.SessionStore)

local STORE_NAME = "MogYourFriends_PlayerData_v1"
local AUTOSAVE_INTERVAL = 90 -- seconds per full pass, staggered across players
local SHUTDOWN_BUDGET = 25 -- BindToClose gets 30 s total

local LOAD_FAILED_MESSAGE = "We couldn't load your save right now (Roblox data servers are busy). "
	.. "Your progress is safe - please rejoin in a minute!"
local SESSION_LOST_MESSAGE = "Your save was opened in another server. Please rejoin!"

local PlayerDataStore = {}

local DEFAULT_DATA = {
	mogScore = 0,
	clout = 200, -- enough for a couple of Chopped Capsules: first hatch is instant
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

local loadedCallbacks: { (Player, typeof(DEFAULT_DATA)) -> () } = {}

local isStudio = RunService:IsStudio()

local storeOk, storeOrErr = pcall(function()
	return DataStoreService:GetDataStore(STORE_NAME)
end)

local sessions = SessionStore.new({
	store = if storeOk then storeOrErr else nil,
	defaults = DEFAULT_DATA,
	-- Studio servers all have JobId "": add a GUID so two test servers don't share a lock id.
	jobId = if game.JobId ~= "" then game.JobId else "studio-" .. game:GetService("HttpService"):GenerateGUID(false),
	isStudio = isStudio,
	keyPrefix = "Player_",
	-- Studio: a stale lock from a crashed playtest shouldn't stall testing.
	lockWaitAttempts = if isStudio then 2 else 6,
	getBudget = function(requestType)
		return DataStoreService:GetRequestBudgetForRequestType(requestType)
	end,
})
if not storeOk then
	if isStudio then
		sessions:_warnOffline(storeOrErr)
	else
		warn("[PlayerDataStore] GetDataStore failed:", storeOrErr)
	end
end

local UPDATE = Enum.DataStoreRequestType.UpdateAsync

local function isHere(player: Player): boolean
	return player.Parent == Players
end

local function kick(player: Player, message: string)
	if isHere(player) then
		player:Kick(message)
	end
end

local callbacksFired: { [Player]: boolean } = {}

function PlayerDataStore.load(player: Player)
	local data, status = sessions:load(player.UserId, function()
		return isHere(player)
	end, UPDATE)

	if not data then
		if status == "failed" then
			kick(player, LOAD_FAILED_MESSAGE)
		end
		return nil
	end
	-- The player may have left while we were yielding.
	if not isHere(player) then
		task.spawn(sessions.release, sessions, player.UserId, UPDATE)
		return nil
	end

	-- load() can run twice for one player (PlayerAdded + the startup sweep);
	-- callbacks such as offline earnings must only fire once per session.
	if callbacksFired[player] then
		return data
	end
	callbacksFired[player] = true
	for _, callback in loadedCallbacks do
		task.spawn(callback, player, data)
	end
	return data
end

-- Runs callback once per player as soon as their data is loaded --
-- including players whose data loaded before this was registered, so
-- module require order doesn't matter.
function PlayerDataStore.onLoaded(callback: (Player, typeof(DEFAULT_DATA)) -> ())
	table.insert(loadedCallbacks, callback)
	for _, player in Players:GetPlayers() do
		local data = sessions:get(player.UserId)
		if data then
			task.spawn(callback, player, data)
		end
	end
end

function PlayerDataStore.get(player: Player)
	return sessions:get(player.UserId)
end

-- Yields until the player's data is loaded, they leave, or timeout.
function PlayerDataStore.waitForData(player: Player, timeout: number?)
	local deadline = os.clock() + (timeout or 15)
	while isHere(player) and os.clock() < deadline do
		local data = sessions:get(player.UserId)
		if data then
			return data
		end
		task.wait(0.25)
	end
	return sessions:get(player.UserId)
end

-- True if saves are disabled this server (Studio without API access).
function PlayerDataStore.isOffline(): boolean
	return sessions:isOffline()
end

-- Saves now and reports whether the data is persisted. Kicks the player if
-- another server has taken over their save.
function PlayerDataStore.saveNow(player: Player): boolean
	local ok, status = sessions:save(player.UserId, false, UPDATE)
	if status == "lost" then
		kick(player, SESSION_LOST_MESSAGE)
	end
	return ok
end

function PlayerDataStore.save(player: Player)
	PlayerDataStore.saveNow(player)
end

function PlayerDataStore.release(player: Player)
	sessions:release(player.UserId, UPDATE)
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
	-- Deferred so other services' PlayerRemoving handlers finish their last
	-- writes into the data table before it's snapshotted.
	task.defer(PlayerDataStore.release, player)
	callbacksFired[player] = nil
end)

-- Autosave: one pass every AUTOSAVE_INTERVAL, spread evenly across players
-- so requests don't burst against the per-minute budget.
task.spawn(function()
	while true do
		local players = Players:GetPlayers()
		if #players == 0 then
			task.wait(AUTOSAVE_INTERVAL)
		else
			local gap = AUTOSAVE_INTERVAL / #players
			for _, player in players do
				task.wait(gap)
				if isHere(player) and sessions:get(player.UserId) then
					task.spawn(PlayerDataStore.saveNow, player)
				end
			end
		end
	end
end)

-- Shutdown: release every session in parallel and wait (bounded) for all
-- of them, including leave-saves already in flight from PlayerRemoving.
function PlayerDataStore.shutdown()
	local pending = 0
	for _, userId in sessions:userIds() do
		pending += 1
		task.spawn(function()
			pcall(sessions.release, sessions, userId, UPDATE)
			pending -= 1
		end)
	end
	local deadline = os.clock() + SHUTDOWN_BUDGET
	while (pending > 0 or next(sessions.releasing) ~= nil) and os.clock() < deadline do
		task.wait(0.1)
	end
end

game:BindToClose(PlayerDataStore.shutdown)

-- For tests: build an isolated SessionStore with the same defaults.
function PlayerDataStore._newSessionStore(options)
	options.defaults = options.defaults or DEFAULT_DATA
	return SessionStore.new(options)
end
PlayerDataStore.DEFAULT_DATA = DEFAULT_DATA

return PlayerDataStore
