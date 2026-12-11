-- Timed consumable stat boosts. `stat` matches the same effect.stat names
-- AuraCatalog uses (grindRate / battleHitWindow / decayResistance /
-- gachaLuck) so BoostService.getBonus(data, stat) adds cleanly alongside
-- an equipped Aura's bonus for that same stat. Buyable with Clout
-- (cloutCost, via the BuyBoost remote) or, once set, directly with Robux
-- (robuxProductId, bypassing Clout entirely) -- a placeholder of 0 means
-- no direct-Robux option exists yet for that boost.

export type BoostDef = {
	id: string,
	name: string,
	stat: "grindRate" | "battleHitWindow" | "decayResistance" | "gachaLuck",
	value: number,
	durationSeconds: number,
	cloutCost: number,
	robuxProductId: number,
}

local BoostConfig: { [string]: BoostDef } = {
	grind_boost = {
		id = "grind_boost",
		name = "Grind Boost (+50% Mog Score, 10 min)",
		stat = "grindRate",
		value = 0.5,
		durationSeconds = 600,
		cloutCost = 5000,
		robuxProductId = 3743081670,
	},
	luck_boost = {
		id = "luck_boost",
		name = "Luck Boost (+gacha odds, 10 min)",
		stat = "gachaLuck",
		value = 0.3,
		durationSeconds = 600,
		cloutCost = 8000,
		robuxProductId = 3743081672,
	},
	battle_boost = {
		id = "battle_boost",
		name = "Battle Boost (+hit window, 10 min)",
		stat = "battleHitWindow",
		value = 0.05,
		durationSeconds = 600,
		cloutCost = 3000,
		robuxProductId = 3743081718,
	},
	decay_shield = {
		id = "decay_shield",
		name = "Decay Shield (no battle-loss penalty, 5 min)",
		stat = "decayResistance",
		value = 1,
		durationSeconds = 300,
		cloutCost = 2000,
		robuxProductId = 3743081722,
	},
}

return BoostConfig
