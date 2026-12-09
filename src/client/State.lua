-- Client-side cache of everything the server pushes. Several UI pieces
-- need the same data (e.g. the Rewards badge and the Rewards panel), so
-- each remote is listened to exactly once here and fanned out to
-- observers.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)

local State = {}

local values: { [string]: any } = {}
local observers: { [string]: { (any) -> () } } = {}

function State.get(key: string): any
	return values[key]
end

function State.set(key: string, value: any)
	values[key] = value
	for _, callback in observers[key] or {} do
		task.spawn(callback, value)
	end
end

-- Calls back now (if there's a value yet) and on every later change.
function State.observe(key: string, callback: (any) -> ())
	observers[key] = observers[key] or {}
	table.insert(observers[key], callback)
	if values[key] ~= nil then
		task.spawn(callback, values[key])
	end
end

local function bind(remoteName: string, key: string, transform: ((...any) -> any)?)
	Net.get(remoteName).OnClientEvent:Connect(function(...)
		State.set(key, if transform then transform(...) else (...))
	end)
end

bind("MogScoreUpdated", "mogScore")
bind("CloutUpdated", "clout")
bind("IncomeUpdated", "income", function(clout, mog, multiplier)
	return { clout = clout, mog = mog, multiplier = multiplier }
end)
bind("InventoryData", "inventory")
bind("CapsuleOdds", "odds", function(capsules, mutations, luck)
	return { capsules = capsules, mutations = mutations, luck = luck }
end)
bind("PolicyInfo", "policy")
bind("RewardsState", "rewards", function(state)
	state.receivedAt = os.clock()
	return state
end)
bind("AscendInfo", "ascend")
bind("BoostsUpdated", "boosts")
bind("EventState", "event") -- { name?, endsAt?, nextAt } (os.time on the server)
bind("QuestsState", "quests", function(state)
	state.receivedAt = os.clock()
	return state
end)

-- Ask for everything once at startup; the server also pushes updates.
Net.get("RequestInventory"):FireServer()
Net.get("RequestCapsuleOdds"):FireServer()
Net.get("PolicyInfo"):FireServer()
Net.get("RequestRewards"):FireServer()
Net.get("RequestAscendInfo"):FireServer()
Net.get("RequestQuests"):FireServer()

return State
