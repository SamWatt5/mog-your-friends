-- Robux gamepasses. id = 0 means "not created yet": the panel shows
-- "Coming soon" and the server skips ownership checks. Create the passes
-- on the Creator Hub and paste their pass ids (TargetId) here.
-- None of these are random items, so no PolicyService gate is needed.

export type PassDef = {
	key: string,
	id: number,
	name: string,
	icon: string,
	description: string,
	color: Color3,
}

local GamepassConfig = {}

GamepassConfig.AUTO_GRIND_SECONDS = 12 -- Auto-Grind completes one task this often
GamepassConfig.AUTO_GRIND_IDLE_SECONDS = 60 -- ...but only after the player has tapped no task for this long
GamepassConfig.DOUBLE_CLOUT_MULTIPLIER = 2
GamepassConfig.VIP_BONUS = 0.10 -- +10% Clout, Mog and luck
GamepassConfig.LUCKY_BONUS = 0.25 -- +25% luck (same units as gachaLuck)
GamepassConfig.EXTRA_EQUIP_SLOTS = 1

GamepassConfig.list = {
	{ key = "DoubleClout", id = 2119543289, name = "2x Clout", icon = "💰", color = Color3.fromHex("FFD75E"), description = "Double ALL Clout from Auras and tasks. Forever." },
	{ key = "VIP", id = 2117690039, name = "VIP", icon = "👑", color = Color3.fromHex("FF4DE1"), description = "[VIP] chat tag + 10% more Clout, Mog Score and luck." },
	{ key = "AutoGrind", id = 2117102176, name = "Auto-Grind", icon = "🤖", color = Color3.fromHex("3FD17E"), description = "Auto-completes your cheapest ready task every 12s (Good grade). Grind while AFK." },
	{ key = "ExtraSlot", id = 2117384155, name = "+1 Aura Slot", icon = "✨", color = Color3.fromHex("9B5CFF"), description = "Equip one more Aura at once. More aura = more farm." },
	{ key = "Lucky", id = 2117894173, name = "Lucky", icon = "🍀", color = Color3.fromHex("2EC4B6"), description = "+25% luck on every capsule. Forever." },
} :: { PassDef }

GamepassConfig.byKey = {} :: { [string]: PassDef }
GamepassConfig.byId = {} :: { [number]: PassDef }
for _, pass in GamepassConfig.list do
	GamepassConfig.byKey[pass.key] = pass
	if pass.id ~= 0 then
		GamepassConfig.byId[pass.id] = pass
	end
end

-- Safe lookup for client-sent keys.
function GamepassConfig.get(key: any): PassDef?
	if type(key) ~= "string" then
		return nil
	end
	local def = GamepassConfig.byKey[key]
	return if type(def) == "table" then def else nil
end

return GamepassConfig
