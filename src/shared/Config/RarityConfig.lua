-- Rarity ladder shared by the Aura gacha and any future cosmetic systems.
-- weight = relative odds in a standard capsule. Higher weight = more common.

export type RarityName = "Common" | "Uncommon" | "Rare" | "Epic" | "Mythic" | "Secret"

export type RarityInfo = {
	name: RarityName,
	weight: number,
	color: Color3,
	statMultiplier: number, -- scales whatever stat buff an Aura of this rarity grants
}

local RarityConfig: { [RarityName]: RarityInfo } = {
	Common = {
		name = "Common",
		weight = 600,
		color = Color3.fromRGB(190, 190, 190),
		statMultiplier = 1,
	},
	Uncommon = {
		name = "Uncommon",
		weight = 250,
		color = Color3.fromRGB(90, 200, 110),
		statMultiplier = 1.5,
	},
	Rare = {
		name = "Rare",
		weight = 110,
		color = Color3.fromRGB(70, 140, 230),
		statMultiplier = 2.25,
	},
	Epic = {
		name = "Epic",
		weight = 32,
		color = Color3.fromRGB(170, 80, 230),
		statMultiplier = 3.5,
	},
	Mythic = {
		name = "Mythic",
		weight = 7,
		color = Color3.fromRGB(230, 170, 30),
		statMultiplier = 5.5,
	},
	Secret = {
		name = "Secret",
		weight = 1,
		color = Color3.fromRGB(230, 40, 60),
		statMultiplier = 9,
	},
}

-- Order matters for pity checks and UI listing (common -> secret).
RarityConfig.order = { "Common", "Uncommon", "Rare", "Epic", "Mythic", "Secret" }

return RarityConfig
