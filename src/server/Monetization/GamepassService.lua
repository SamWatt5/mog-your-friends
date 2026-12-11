-- Gamepass ownership + perks. Ownership is checked once per player with
-- UserOwnsGamePassAsync (pcall; a failed lookup is retried, never cached),
-- updated live by PromptGamePassPurchaseFinished, and mirrored to player
-- attributes ("Pass_VIP" = true, ...) so client code (chat tag, nametags)
-- can read it. Passes with id 0 don't exist yet and are skipped.
--
--   GamepassService.has(player, key)       -> boolean
--   GamepassService.hasData(data, key)     -> boolean (for data-only callers like IncomeService)
--   GamepassService.onChanged(cb(player))  -> fires when a player's passes change
--
-- Remotes:
--   client RequestPasses()         -> server PassesState({ owned = {key=true}, prices = {key=robux}, autoGrind = bool })
--   client PromptPass(key)         -> server prompts the purchase (or "Coming soon!")
--   client SetAutoGrind(bool)      -> toggles the Auto-Grind perk (data.autoGrindEnabled)
--
-- Auto-Grind: every AUTO_GRIND_SECONDS completes the first ready task in
-- TaskConfig.ORDER at a Good grade via MogScoreService.completeTask,
-- keeping the player's streak intact.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local GamepassConfig = require(ReplicatedStorage.Shared.Config.GamepassConfig)
local TaskConfig = require(ReplicatedStorage.Shared.Config.TaskConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local AnnouncementService = require(script.Parent.Parent.Social.AnnouncementService)

local GamepassService = {}

local AUTO_GRIND_SCORE = 0.4 -- lands in the "Good" grade band
local RETRY_SECONDS = 30

local requestRemote = Net.get("RequestPasses")
local stateRemote = Net.get("PassesState")
local promptRemote = Net.get("PromptPass")
local autoGrindRemote = Net.get("SetAutoGrind")

local owned: { [Player]: { [string]: boolean } } = {}
local ownerOfData: { [any]: Player } = setmetatable({}, { __mode = "k" }) :: any
local prices: { [string]: number } = {}
local changedCallbacks: { (Player) -> () } = {}
local devOverrides: { [Player]: { [string]: boolean } } = {}
local autoCompleted: { [Player]: { [string]: number } } = {} -- Auto-Grind's own completions (taskId -> os.time)

-- Real pass ids are positive integers; 0 (or anything else) = not created yet.
local function isLive(pass): boolean
	return type(pass.id) == "number" and pass.id > 0
end

local function lazy(folder: string, name: string): any
	return require(script.Parent.Parent:WaitForChild(folder):WaitForChild(name) :: ModuleScript)
end

function GamepassService.has(player: Player, key: string): boolean
	local override = devOverrides[player]
	if override and override[key] ~= nil then
		return override[key]
	end
	local set = owned[player]
	return set ~= nil and set[key] == true
end

function GamepassService.hasData(data, key: string): boolean
	local player = data and ownerOfData[data]
	return player ~= nil and GamepassService.has(player, key)
end

function GamepassService.onChanged(callback: (Player) -> ())
	table.insert(changedCallbacks, callback)
end

local function applyAttributes(player: Player)
	for _, pass in GamepassConfig.list do
		player:SetAttribute("Pass_" .. pass.key, GamepassService.has(player, pass.key))
	end
end

function GamepassService.sendState(player: Player)
	local ownedKeys = {}
	for _, pass in GamepassConfig.list do
		if GamepassService.has(player, pass.key) then
			ownedKeys[pass.key] = true
		end
	end
	local data = PlayerDataStore.get(player)
	stateRemote:FireClient(player, {
		owned = ownedKeys,
		prices = prices,
		autoGrind = data == nil or data.autoGrindEnabled ~= false,
	})
end

-- Everything that depends on a pass refreshes here (odds, equip slots, income display).
local function changed(player: Player)
	applyAttributes(player)
	GamepassService.sendState(player)
	for _, callback in changedCallbacks do
		task.spawn(callback, player)
	end
	task.spawn(function()
		local ok, err = pcall(function()
			lazy("AuraGacha", "AuraGachaService").sendOdds(player)
			lazy("AuraGacha", "InventoryService").sendInventory(player)
		end)
		if not ok then
			warn("[GamepassService] refresh failed:", err)
		end
	end)
end

local function checkOwnership(player: Player)
	local set = owned[player]
	if not set then
		return
	end
	local failed = false
	for _, pass in GamepassConfig.list do
		if isLive(pass) and not set[pass.key] then
			local ok, result = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, pass.id)
			end)
			if ok then
				set[pass.key] = result == true
			else
				failed = true
			end
		end
	end
	if player.Parent == Players then
		changed(player)
		if failed then
			task.delay(RETRY_SECONDS, function()
				if player.Parent == Players then
					checkOwnership(player)
				end
			end)
		end
	end
end

-- Dev only (Studio): force a pass on/off, or nil to clear the override.
function GamepassService.devSet(player: Player, key: string, on: boolean?)
	if not GamepassConfig.get(key) then
		return
	end
	devOverrides[player] = devOverrides[player] or {}
	devOverrides[player][key] = on
	changed(player)
end

MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
	if not purchased or type(passId) ~= "number" or passId <= 0 then
		return
	end
	local pass = GamepassConfig.byId[passId]
	local set = owned[player]
	if not pass or not isLive(pass) or not set then
		return
	end
	set[pass.key] = true
	AnnouncementService.notify(player, ("%s %s unlocked! Thank you!"):format(pass.icon, pass.name), "reward")
	AnnouncementService.announce(("%s just bought %s!"):format(player.DisplayName, pass.name), pass.color)
	changed(player)
end)

promptRemote.OnServerEvent:Connect(function(player, key)
	local pass = GamepassConfig.get(key)
	if not pass then
		return
	end
	if not isLive(pass) then
		AnnouncementService.notify(player, "Coming soon!", "info")
		return
	end
	if GamepassService.has(player, pass.key) then
		AnnouncementService.notify(player, "You already own " .. pass.name .. "!", "info")
		return
	end
	local ok, err = pcall(MarketplaceService.PromptGamePassPurchase, MarketplaceService, player, pass.id)
	if not ok then
		warn("[GamepassService] prompt failed:", err)
	end
end)

autoGrindRemote.OnServerEvent:Connect(function(player, enabled)
	local data = PlayerDataStore.get(player)
	if data and type(enabled) == "boolean" then
		data.autoGrindEnabled = enabled
		GamepassService.sendState(player)
	end
end)

requestRemote.OnServerEvent:Connect(GamepassService.sendState)

PlayerDataStore.onLoaded(function(player, data)
	ownerOfData[data] = player
	if not owned[player] then
		owned[player] = {}
		checkOwnership(player)
	else
		changed(player)
	end
end)

Players.PlayerRemoving:Connect(function(player)
	owned[player] = nil
	devOverrides[player] = nil
	autoCompleted[player] = nil
end)

-- Prices for the panel (one lookup per pass per server).
task.spawn(function()
	for _, pass in GamepassConfig.list do
		if isLive(pass) then
			local ok, info = pcall(function()
				return MarketplaceService:GetProductInfoAsync(pass.id, Enum.InfoType.GamePass)
			end)
			if ok and type(info) == "table" and type(info.PriceInRobux) == "number" then
				prices[pass.key] = info.PriceInRobux
			end
		end
	end
end)

--------------------------------------------------------------------------
-- Auto-Grind
--------------------------------------------------------------------------

local function pickReadyTask(data, busyTaskId: string?, zoneId: string?): string?
	local now = os.time()
	for _, taskId in TaskConfig.forZone(zoneId) do
		local def = TaskConfig.get(taskId)
		if def and taskId ~= busyTaskId then
			local last = data.taskCooldowns[taskId]
			if not last or now - last >= def.cooldownSeconds then
				return taskId
			end
		end
	end
	return nil
end

-- True if the player finished a task by hand within the streak window.
local function playedRecently(player: Player, data): boolean
	local mine = autoCompleted[player] or {}
	local now = os.time()
	for taskId, at in data.taskCooldowns do
		if mine[taskId] ~= at and now - at <= TaskConfig.STREAK_IDLE_SECONDS then
			return true
		end
	end
	return false
end

local function autoGrind(player: Player)
	local data = PlayerDataStore.get(player)
	if not data or data.autoGrindEnabled == false then
		return
	end
	local MogScoreService = lazy("MogScore", "MogScoreService")
	-- "Grind while AFK": wait until the player has stopped tapping tasks,
	-- otherwise every task is already on cooldown when they try to play.
	if MogScoreService.getIdleSeconds and MogScoreService.getIdleSeconds(player) < GamepassConfig.AUTO_GRIND_IDLE_SECONDS then
		return
	end
	-- Don't steal the task the player is playing right now (optional getter).
	local busyTaskId = if MogScoreService.getSessionTaskId then MogScoreService.getSessionTaskId(player) else nil
	-- Grind the tasks of the area the player is standing in.
	local ZoneService = require(script.Parent.Parent.World.ZoneService)
	local taskId = pickReadyTask(data, busyTaskId, ZoneService.getCurrentZone(player))
	if not taskId then
		return
	end
	local streak = MogScoreService.getStreak(player)
	local activelyPlaying = playedRecently(player, data)
	local ok = MogScoreService.completeTask(player, taskId, AUTO_GRIND_SCORE)
	if ok then
		autoCompleted[player] = autoCompleted[player] or {}
		autoCompleted[player][taskId] = data.taskCooldowns[taskId]
	end
	-- A Good grade resets the streak; don't punish someone who's actively
	-- playing (an AFK streak still goes cold as normal).
	if ok and streak > 0 and activelyPlaying then
		MogScoreService.setStreak(player, streak)
	end
end

task.spawn(function()
	while true do
		task.wait(GamepassConfig.AUTO_GRIND_SECONDS)
		for _, player in Players:GetPlayers() do
			if GamepassService.has(player, "AutoGrind") then
				local ok, err = pcall(autoGrind, player)
				if not ok then
					warn("[GamepassService] auto-grind failed:", err)
				end
			end
		end
	end
end)

return GamepassService
