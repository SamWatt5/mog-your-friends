-- Daily quests: three per UTC day from QuestConfig.pickForDay, progress
-- saved in data.quests, rewards claimed from the client's Quests panel.
--
-- Other services report progress with one line:
--     QuestService.track(player, "capsule", 1)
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
	}
end

local function today(): number
	return os.time() // SECONDS_PER_DAY
end

-- Rolls the day's quests over if the stored ones are from another day.
local function ensureToday(data)
	local day = today()
	if type(data.quests) == "table" and data.quests.day == day and type(data.quests.list) == "table" then
		return
	end
	local IncomeService = services().IncomeService
	local list = {}
	for _, def in QuestConfig.pickForDay(day) do
		local target = def.target
		if def.incomeSeconds then
			target = IncomeService.scaledClout(data, def.target, def.incomeSeconds)
		end
		table.insert(list, { id = def.id, target = target, progress = 0, claimed = false })
	end
	data.quests = { day = day, list = list }
end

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
	ensureToday(data)
	local quests = {}
	for index, quest in data.quests.list do
		local def = QuestConfig.byId[quest.id]
		if def then
			table.insert(quests, {
				index = index,
				id = quest.id,
				kind = def.kind,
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

-- Adds progress to every unfinished quest of `kind`.
function QuestService.track(player: Player, kind: string, amount: number?)
	local delta = amount or 1
	if delta <= 0 or delta ~= delta then
		return
	end
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	ensureToday(data)
	local changed, completed = false, false
	for _, quest in data.quests.list do
		local def = QuestConfig.byId[quest.id]
		if def and def.kind == kind and not quest.claimed and quest.progress < quest.target then
			quest.progress = math.min(quest.target, quest.progress + delta)
			changed = true
			if quest.progress >= quest.target then
				completed = true
				AnnouncementService.notify(player, ("📜 Quest done: %s! Claim it in Quests."):format(questText(def, quest.target)), "success")
			end
		end
	end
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
	ensureToday(data)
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

task.spawn(function()
	while true do
		task.wait(FLUSH_SECONDS)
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
