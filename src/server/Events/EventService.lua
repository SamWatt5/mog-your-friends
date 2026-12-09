-- Server-wide timed events: every EventConfig.INTERVAL_SECONDS a random
-- event (2x Luck / 2x Clout / Mog Rush) runs for DURATION_SECONDS.
--
-- Deliberately dependency-light (no gameplay services) so IncomeService,
-- AuraGachaService and MogScoreService can all require it without a
-- cycle; they *read* the multipliers here, and anything that must react
-- to a change (re-sending capsule odds, HUD rates) subscribes with
-- EventService.onChanged.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local EventConfig = require(ReplicatedStorage.Shared.Config.EventConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local AnnouncementService = require(script.Parent.Parent.Social.AnnouncementService)

local EventService = {}

local eventStateRemote = Net.get("EventState")

local rng = Random.new()
-- `current` alone (not a time check) decides whether an event is live, so
-- the multipliers, the rolled odds and the odds shown to players all flip
-- at the same moment: when the loop below starts/ends the event.
local current: EventConfig.EventDef? = nil
local lastId: string? = nil
local endsAt = 0
local nextAt = os.time() + EventConfig.INTERVAL_SECONDS
local changedCallbacks: { () -> () } = {}

function EventService.getActive(): EventConfig.EventDef?
	return current
end

function EventService.getLuckBonus(): number
	return current and current.luckBonus or 0
end

function EventService.getCloutMultiplier(): number
	return current and current.cloutMultiplier or 1
end

function EventService.getMogMultiplier(): number
	return current and current.mogMultiplier or 1
end

-- Called (no args) after every start/end, once the new state is live.
function EventService.onChanged(callback: () -> ())
	table.insert(changedCallbacks, callback)
end

local function statePayload()
	return {
		name = current and current.id or nil,
		endsAt = current and endsAt or nil,
		nextAt = nextAt,
	}
end

local function broadcast()
	eventStateRemote:FireAllClients(statePayload())
	for _, callback in changedCallbacks do
		task.spawn(callback)
	end
end

local function pickRandom(): EventConfig.EventDef
	local candidates = {}
	for _, def in EventConfig.list do
		if def.id ~= lastId then
			table.insert(candidates, def)
		end
	end
	if #candidates == 0 then
		candidates = EventConfig.list
	end
	return candidates[rng:NextInteger(1, #candidates)]
end

-- Starts `id` (or a random event) now, replacing any running one. The
-- next scheduled event is pushed to a full interval from now.
function EventService.startEvent(id: string?): boolean
	local def = if id then EventConfig.byId[id] else pickRandom()
	if not def then
		return false
	end
	local now = os.time()
	current = def
	lastId = def.id
	endsAt = now + EventConfig.DURATION_SECONDS
	nextAt = now + EventConfig.INTERVAL_SECONDS
	AnnouncementService.announce(def.announce, def.colors[1])
	broadcast()
	return true
end

function EventService.endEvent()
	if not current then
		return
	end
	current = nil
	broadcast()
end

task.spawn(function()
	while true do
		task.wait(1)
		local now = os.time()
		if current and now >= endsAt then
			EventService.endEvent()
		end
		if not current and now >= nextAt then
			EventService.startEvent()
		end
	end
end)

PlayerDataStore.onLoaded(function(player)
	eventStateRemote:FireClient(player, statePayload())
end)

-- Players who joined before onLoaded (no data yet) still see the timer.
Players.PlayerAdded:Connect(function(player)
	eventStateRemote:FireClient(player, statePayload())
end)

return EventService
