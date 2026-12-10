-- Daily quests: three per UTC day from QuestConfig.pickForDay plus the
-- player's area quests (QuestConfig.pickAreaForDay, only unlocked areas),
-- progress saved in data.quests, rewards claimed from the Quests panel.
--
-- Other services report progress with one line:
--     QuestService.track(player, "capsule", 1, { capsuleId = "Gym" })
-- (ctx is optional; area quests only count progress whose ctx matches
-- their zone / grade / capsuleId filters, see QuestConfig.matches).
-- Area visits are polled here from ZoneService.getCurrentZone.
-- so this module must stay cheap to require: it only depends on
-- PlayerDataStore/AnnouncementService at the top level. The reward/
-- income services are required lazily (see services()) because
-- CurrencyService and AuraGachaService themselves require this module
-- to report progress -- a top-level require back would be a cycle.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Format)
local QuestConfig = require(ReplicatedStorage.Shared.Config.QuestConfig)
local ZoneConfig = require(ReplicatedStorage.Shared.Config.ZoneConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local AnnouncementService = require(script.Parent.Parent.Social.AnnouncementService)

local QuestService = {}

local SECONDS_PER_DAY = 86400
local FLUSH_SECONDS = 2 -- progress-only updates are batched (Clout ticks every second)

local questsStateRemote = Net.get("QuestsState")
local claimQuestRemote = Net.get("ClaimQuest")
local requestQuestsRemote = Net.get("RequestQuests")

local dirty: { [Player]: boolean } = {}

-- Only ever called at runtime (never while modules are still loading).
local function services()
	local server = script.Parent.Parent
	return {
		CurrencyService = require(server.Currency.CurrencyService),
		IncomeService = require(server.Farming.IncomeService),
		AuraGachaService = require(server.AuraGacha.AuraGachaService),
		InventoryService = require(server.AuraGacha.InventoryService),
		ZoneService = require(server.World.ZoneService),
	}
end

local function today(): number
	return os.time() // SECONDS_PER_DAY
end

local function newEntry(data, def: QuestConfig.QuestDef)
	local IncomeService = services().IncomeService
	local target = def.target
	if def.incomeSeconds then
		target = IncomeService.scaledClout(data, def.target, def.incomeSeconds)
	end
	if def.mogIncomeSeconds then
		local _, mogPerSecond = IncomeService.getRates(data)
		local zone = ZoneConfig.get(def.zone)
		local multiplier = zone and zone.zoneMultiplier or 1
		target = math.max(target, math.floor(mogPerSecond * def.mogIncomeSeconds * multiplier))
	end
	return { id = def.id, target = target, progress = 0, claimed = false }
end

-- Areas the player has unlocked (ZoneService is the authority); plaza
-- only if that can't be read for any reason.
local function unlocksFor(player: Player?): { [string]: boolean }
	if player then
		local ok, unlocks = pcall(function()
			return services().ZoneService.getUnlocks(player)
		end)
		if ok and type(unlocks) == "table" then
			return unlocks
		end
	end
	return { [ZoneConfig.HUB] = true }
end

-- Appends the day's area quests (once per day; data.quests.area marks it,
-- so a list saved before area quests existed gets them the same day).
local function addAreaQuests(data, player: Player?, day: number)
	local avoid = {}
	for _, quest in data.quests.list do
		local def = QuestConfig.byId[quest.id]
		if def and def.reward.kind == "capsule" and def.reward.capsuleId then
			avoid[def.reward.capsuleId] = true
		end
	end
	local have = {}
	for _, quest in data.quests.list do
		have[quest.id] = true
	end
	for _, def in QuestConfig.pickAreaForDay(day, unlocksFor(player), avoid) do
		if not have[def.id] then
			table.insert(data.quests.list, newEntry(data, def))
		end
	end
	data.quests.area = true
end

-- Rolls the day's quests over if the stored ones are from another day.
local function ensureToday(data, player: Player?)
	local day = today()
	if type(data.quests) == "table" and data.quests.day == day and type(data.quests.list) == "table" then
		if not data.quests.area then
			addAreaQuests(data, player, day)
		end
		return
	end
	local list = {}
	for _, def in QuestConfig.pickForDay(day) do
		table.insert(list, newEntry(data, def))
	end
	data.quests = { day = day, list = list }
	addAreaQuests(data, player, day)
end

-- Test hook (Edit-mode unit tests): the same roll-over on a plain data table.
QuestService._ensureToday = ensureToday

local function questText(def: QuestConfig.QuestDef, target: number): string
	return (string.gsub(def.text, "{n}", Format.abbreviate(target)))
end

local function rewardText(data, reward): string
	if reward.kind == "clout" then
		local amount = services().IncomeService.scaledClout(data, reward.amount or 0, reward.incomeSeconds or 0)
		return ("+%s Clout"):format(Format.abbreviate(amount))
	end
	return reward.label
end

function QuestService.sendState(player: Player)
	dirty[player] = nil
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	ensureToday(data, player)
	local quests = {}
	for index, quest in data.quests.list do
		local def = QuestConfig.byId[quest.id]
		if def then
			table.insert(quests, {
				index = index,
				id = quest.id,
				kind = def.kind,
				zone = def.zone,
				grade = def.grade,
				text = questText(def, quest.target),
				progress = math.floor(quest.progress),
				target = quest.target,
				claimed = quest.claimed,
				rewardKind = def.reward.kind,
				rewardText = rewardText(data, def.reward),
			})
		end
	end
	questsStateRemote:FireClient(player, {
		quests = quests,
		secondsUntilReset = (today() + 1) * SECONDS_PER_DAY - os.time(),
	})
end

-- Adds progress to every unfinished quest of `kind` whose filters match
-- ctx ({ zone = , grade = , capsuleId = }; server-computed, never client).
-- Returns (changed, completed) for tests.
local function applyProgress(data, kind: string, delta: number, ctx: { [string]: any }?, onComplete: ((any, number) -> ())?): (boolean, boolean)
	local changed, completed = false, false
	for _, quest in data.quests.list do
		local def = QuestConfig.byId[quest.id]
		if def and def.kind == kind and not quest.claimed and quest.progress < quest.target and QuestConfig.matches(def, ctx) then
			quest.progress = math.min(quest.target, quest.progress + delta)
			changed = true
			if quest.progress >= quest.target then
				completed = true
				if onComplete then
					onComplete(def, quest.target)
				end
			end
		end
	end
	return changed, completed
end
QuestService._applyProgress = applyProgress

function QuestService.track(player: Player, kind: string, amount: number?, ctx: { [string]: any }?)
	local delta = amount or 1
	if type(delta) ~= "number" or delta <= 0 or delta ~= delta or delta == math.huge then
		return
	end
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	ensureToday(data, player)
	local changed, completed = applyProgress(data, kind, delta, ctx, function(def, target)
		AnnouncementService.notify(player, ("📜 Quest done: %s! Claim it in Quests."):format(questText(def, target)), "success")
	end)
	if completed then
		QuestService.sendState(player)
	elseif changed then
		dirty[player] = true
	end
end

claimQuestRemote.OnServerEvent:Connect(function(player, index)
	if type(index) ~= "number" then
		return
	end
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	ensureToday(data, player)
	local quest = data.quests.list[index]
	if not quest or quest.claimed or quest.progress < quest.target then
		return
	end
	local def = QuestConfig.byId[quest.id]
	if not def then
		return
	end

	local s = services()
	local reward = def.reward
	if reward.kind == "capsule" and #data.inventory >= s.InventoryService.MAX_INVENTORY then
		AnnouncementService.notify(player, "Inventory full! Sell some Auras first.", "error")
		return
	end

	quest.claimed = true
	local text
	if reward.kind == "clout" then
		local amount = s.IncomeService.scaledClout(data, reward.amount or 0, reward.incomeSeconds or 0)
		s.CurrencyService.addClout(player, amount)
		text = ("+%s Clout"):format(Format.abbreviate(amount))
	elseif reward.kind == "capsule" and reward.capsuleId then
		s.AuraGachaService.grantCapsules(player, reward.capsuleId, 1)
		text = "Free " .. reward.label
	else
		text = reward.label
	end
	AnnouncementService.notify(player, "Quest reward: " .. text, "success")
	QuestService.sendState(player)
end)

requestQuestsRemote.OnServerEvent:Connect(QuestService.sendState)

-- Deferred so ensureToday's lazy requires never run while server modules
-- are still being required (onLoaded fires immediately for players whose
-- data is already loaded).
PlayerDataStore.onLoaded(function(player)
	task.defer(QuestService.sendState, player)
end)

Players.PlayerRemoving:Connect(function(player)
	dirty[player] = nil
end)

-- "Visit <area>" quests: counted while the player stands in an unlocked
-- non-hub area (gates, pads, walking -- any way in). Only players with an
-- open visit quest are checked.
local function hasOpenVisit(data): boolean
	if type(data.quests) ~= "table" or type(data.quests.list) ~= "table" or data.quests.day ~= today() then
		return false
	end
	for _, quest in data.quests.list do
		local def = QuestConfig.byId[quest.id]
		if def and def.kind == "visit" and not quest.claimed and quest.progress < quest.target then
			return true
		end
	end
	return false
end

local function pollVisits()
	local ZoneService = services().ZoneService
	for _, player in Players:GetPlayers() do
		local data = PlayerDataStore.get(player)
		if data and hasOpenVisit(data) then
			local zoneId = ZoneService.getCurrentZone(player)
			if zoneId ~= ZoneConfig.HUB and ZoneService.isUnlocked(player, zoneId) then
				QuestService.track(player, "visit", 1, { zone = zoneId })
			end
		end
	end
end

task.spawn(function()
	while true do
		task.wait(FLUSH_SECONDS)
		local ok, err = pcall(pollVisits)
		if not ok then
			warn("[QuestService] visit poll failed: " .. tostring(err))
		end
		for player in dirty do
			if player.Parent == Players then
				QuestService.sendState(player)
			else
				dirty[player] = nil
			end
		end
	end
end)

return QuestService
