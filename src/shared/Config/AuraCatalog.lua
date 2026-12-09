-- Defines every collectible "Aura" in the game: what stat it buffs and by how much.
-- effect.stat must match a key tracked by MogScoreService / AuraBattleService.
-- baseValue is multiplied by the rarity's statMultiplier (see RarityConfig) to get
-- the final passive buff applied while equipped.

export type AuraEffect = {
	stat: "grindRate" | "battleHitWindow" | "decayResistance" | "gachaLuck",
	baseValue: number,
}

export type AuraDef = {
	id: string,
	name: string,
	rarity: string, -- key into RarityConfig
	effect: AuraEffect,
	visualEffect: string, -- name of the ParticleEmitter/VFX template to attach
}

local AuraCatalog: { [string]: AuraDef } = {
	ice_cube_halo = {
		id = "ice_cube_halo",
		name = "Ice Cube Halo",
		rarity = "Common",
		effect = { stat = "grindRate", baseValue = 0.02 },
		visualEffect = "IceHaloVFX",
	},
	jawline_chain = {
		id = "jawline_chain",
		name = "Jawline Chain",
		rarity = "Uncommon",
		effect = { stat = "grindRate", baseValue = 0.04 },
		visualEffect = "ChainOrbitVFX",
	},
	sigma_smoke = {
		id = "sigma_smoke",
		name = "Sigma Smoke Trail",
		rarity = "Rare",
		effect = { stat = "battleHitWindow", baseValue = 0.05 },
		visualEffect = "SmokeTrailVFX",
	},
	gyatt_wings = {
		id = "gyatt_wings",
		name = "Gyatt Wings",
		rarity = "Epic",
		effect = { stat = "battleHitWindow", baseValue = 0.09 },
		visualEffect = "WingsVFX",
	},
	rizz_crown = {
		id = "rizz_crown",
		name = "Rizz Crown",
		rarity = "Mythic",
		effect = { stat = "gachaLuck", baseValue = 0.15 },
		visualEffect = "CrownGlowVFX",
	},
	goated_halo_666 = {
		id = "goated_halo_666",
		name = "Goated Halo #666",
		rarity = "Secret",
		effect = { stat = "decayResistance", baseValue = 0.5 },
		visualEffect = "SecretHaloVFX",
	},
}

return AuraCatalog
