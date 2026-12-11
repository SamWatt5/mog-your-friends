-- Defines every collectible "Aura" in the game: what stat it buffs and by how much.
-- effect.stat must match a key tracked by MogScoreService / AuraBattleService.
-- baseValue is multiplied by the rarity's statMultiplier (see RarityConfig) to get
-- the final passive buff applied while equipped. Income comes from rarity
-- (and mutation), not from here -- see AuraUtil.
--
-- Never rename or remove an existing id: they're stored in player saves.

export type AuraEffect = {
	stat: "grindRate" | "battleHitWindow" | "decayResistance" | "gachaLuck",
	baseValue: number,
}

export type AuraDef = {
	id: string,
	name: string,
	rarity: string, -- key into RarityConfig
	effect: AuraEffect,
	particle: string, -- rbxasset texture for the on-character particle (see AuraVisualService)
}

local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"
local FIRE = "rbxasset://textures/particles/fire_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"

local AuraCatalog: { [string]: AuraDef } = {
	-- Common
	ice_cube_halo = {
		id = "ice_cube_halo",
		name = "Ice Cube Halo",
		rarity = "Common",
		effect = { stat = "grindRate", baseValue = 0.02 },
		particle = SPARKLE,
	},
	npc_glow = {
		id = "npc_glow",
		name = "NPC Glow",
		rarity = "Common",
		effect = { stat = "grindRate", baseValue = 0.02 },
		particle = SPARKLE,
	},
	mewing_streak = {
		id = "mewing_streak",
		name = "Mewing Streak",
		rarity = "Common",
		effect = { stat = "decayResistance", baseValue = 0.05 },
		particle = SPARKLE,
	},

	-- Uncommon
	jawline_chain = {
		id = "jawline_chain",
		name = "Jawline Chain",
		rarity = "Uncommon",
		effect = { stat = "grindRate", baseValue = 0.04 },
		particle = SPARKLE,
	},
	fanum_tax_field = {
		id = "fanum_tax_field",
		name = "Fanum Tax Field",
		rarity = "Uncommon",
		effect = { stat = "gachaLuck", baseValue = 0.03 },
		particle = SPARKLE,
	},
	delulu_bubble = {
		id = "delulu_bubble",
		name = "Delulu Bubble",
		rarity = "Uncommon",
		effect = { stat = "battleHitWindow", baseValue = 0.02 },
		particle = SPARKLE,
	},

	-- Rare
	sigma_smoke = {
		id = "sigma_smoke",
		name = "Sigma Smoke Trail",
		rarity = "Rare",
		effect = { stat = "battleHitWindow", baseValue = 0.05 },
		particle = SMOKE,
	},
	ohio_static = {
		id = "ohio_static",
		name = "Ohio Static",
		rarity = "Rare",
		effect = { stat = "grindRate", baseValue = 0.06 },
		particle = SPARKLE,
	},
	glazed_drip = {
		id = "glazed_drip",
		name = "Glazed Drip",
		rarity = "Rare",
		effect = { stat = "gachaLuck", baseValue = 0.05 },
		particle = SPARKLE,
	},

	-- Epic
	gyatt_wings = {
		id = "gyatt_wings",
		name = "Goated Wings", -- id kept as gyatt_wings for save compat
		rarity = "Epic",
		effect = { stat = "battleHitWindow", baseValue = 0.09 },
		particle = SPARKLE,
	},
	boat_dance_aura = {
		id = "boat_dance_aura",
		name = "Boat Dance Aura",
		rarity = "Epic",
		effect = { stat = "grindRate", baseValue = 0.1 },
		particle = SMOKE,
	},
	six_seven_sigil = {
		id = "six_seven_sigil",
		name = "6-7 Sigil",
		rarity = "Epic",
		effect = { stat = "gachaLuck", baseValue = 0.08 },
		particle = SPARKLE,
	},

	-- Mythic
	rizz_crown = {
		id = "rizz_crown",
		name = "Rizz Crown",
		rarity = "Mythic",
		effect = { stat = "gachaLuck", baseValue = 0.15 },
		particle = SPARKLE,
	},
	mogger_eclipse = {
		id = "mogger_eclipse",
		name = "Mogger Eclipse",
		rarity = "Mythic",
		effect = { stat = "battleHitWindow", baseValue = 0.12 },
		particle = SMOKE,
	},
	cooked_inferno = {
		id = "cooked_inferno",
		name = "Cooked Inferno",
		rarity = "Mythic",
		effect = { stat = "grindRate", baseValue = 0.2 },
		particle = FIRE,
	},

	-- Secret
	goated_halo_666 = {
		id = "goated_halo_666",
		name = "Goated Halo #666",
		rarity = "Secret",
		effect = { stat = "decayResistance", baseValue = 0.5 },
		particle = FIRE,
	},
	final_boss_aura = {
		id = "final_boss_aura",
		name = "Final Boss Aura",
		rarity = "Secret",
		effect = { stat = "grindRate", baseValue = 0.4 },
		particle = FIRE,
	},
	infinite_aura = {
		id = "infinite_aura",
		name = "Infinite Aura",
		rarity = "Secret",
		effect = { stat = "gachaLuck", baseValue = 0.3 },
		particle = SPARKLE,
	},
}

return AuraCatalog
