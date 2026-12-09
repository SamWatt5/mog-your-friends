-- Rarity ladder shared by the Aura gacha and any future cosmetic systems.
-- weight = relative odds in the cheapest capsule (CapsuleConfig scales it
-- per capsule). income/mogRate are what one equipped Aura of this rarity
-- farms per second -- deliberately exponential, so every rarity step up
-- feels like a real jump instead of +10%.

export type RarityName = "Common" | "Uncommon" | "Rare" | "Epic" | "Mythic" | "Secret"

export type RarityInfo = {
	name: RarityName,
	weight: number,
	color: Color3,
	statMultiplier: number, -- scales whatever stat buff an Aura of this rarity grants
	income: number, -- Clout per second while equipped
	mogRate: number, -- Mog Score per second while equipped
}

local RarityConfig: { [RarityName]: RarityInfo } = {
	Common = {
		name = "Common",
		weight = 600,
		color = Color3.fromRGB(190, 190, 190),
		statMultiplier = 1,
		income = 1,
		mogRate = 0.5,
	},
	Uncommon = {
		name = "Uncommon",
		weight = 250,
		color = Color3.fromRGB(90, 200, 110),
		statMultiplier = 1.5,
		income = 4,
		mogRate = 2,
	},
	Rare = {
		name = "Rare",
		weight = 110,
		color = Color3.fromRGB(70, 140, 230),
		statMultiplier = 2.25,
		income = 15,
		mogRate = 8,
	},
	Epic = {
		name = "Epic",
		weight = 32,
		color = Color3.fromRGB(170, 80, 230),
		statMultiplier = 3.5,
		income = 60,
		mogRate = 30,
	},
	Mythic = {
		name = "Mythic",
		weight = 7,
		color = Color3.fromRGB(230, 170, 30),
		statMultiplier = 5.5,
		income = 300,
		mogRate = 150,
	},
	Secret = {
		name = "Secret",
		weight = 1,
		color = Color3.fromRGB(230, 40, 60),
		statMultiplier = 9,
		income = 2000,
		mogRate = 1000,
	},
}

-- Order matters for pity checks and UI listing (common -> secret). Kept off
-- the dictionary above's value type on purpose: callers iterate `order`,
-- never RarityConfig itself, so this entry is never mistaken for a rarity.
RarityConfig.order = { "Common", "Uncommon", "Rare", "Epic", "Mythic", "Secret" }

return RarityConfig
