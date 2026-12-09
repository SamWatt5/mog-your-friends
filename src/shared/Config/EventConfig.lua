-- Server-wide timed events. EventService (server) picks one at random
-- every INTERVAL_SECONDS and runs it for DURATION_SECONDS; the client's
-- EventBanner reads the same defs for icon/label/colors.
--
-- Iterate `list`, never the module table itself (it also holds constants).

export type EventDef = {
	id: string,
	label: string, -- pill text, e.g. "2x LUCK"
	icon: string,
	announce: string, -- server-wide shout-out when it starts
	colors: { Color3 }, -- gradient for the banner pill (2 entries)
	luckBonus: number?, -- added to gacha luck
	cloutMultiplier: number?, -- multiplies Clout income
	mogMultiplier: number?, -- multiplies Mog from tasks + income
}

local EventConfig = {}

EventConfig.INTERVAL_SECONDS = 12 * 60 -- from one event's start to the next
EventConfig.DURATION_SECONDS = 3 * 60

EventConfig.list = {
	{
		id = "Luck",
		label = "2x LUCK",
		icon = "🍀",
		announce = "🍀 2x LUCK EVENT! Better capsule odds for 3 minutes!",
		colors = { Color3.fromRGB(63, 209, 126), Color3.fromRGB(40, 170, 220) },
		luckBonus = 1.0,
	},
	{
		id = "Clout",
		label = "2x CLOUT",
		icon = "💰",
		announce = "💰 2x CLOUT EVENT! Aura income doubled for 3 minutes!",
		colors = { Color3.fromRGB(255, 215, 94), Color3.fromRGB(255, 140, 50) },
		cloutMultiplier = 2,
	},
	{
		id = "MogRush",
		label = "MOG RUSH",
		icon = "🔥",
		announce = "🔥 MOG RUSH! 2x Mog from tasks and Auras for 3 minutes!",
		colors = { Color3.fromRGB(255, 77, 225), Color3.fromRGB(155, 92, 255) },
		mogMultiplier = 2,
	},
} :: { EventDef }

EventConfig.byId = {} :: { [string]: EventDef }
for _, def in EventConfig.list do
	EventConfig.byId[def.id] = def
end

-- Case-insensitive lookup by id or label (for the Studio dev command).
function EventConfig.find(name: string?): EventDef?
	if type(name) ~= "string" then
		return nil
	end
	local wanted = string.lower((name:gsub("%s", "")))
	for _, def in EventConfig.list do
		if string.lower(def.id) == wanted or string.lower((def.label:gsub("%s", ""))) == wanted then
			return def
		end
	end
	return nil
end

return EventConfig
