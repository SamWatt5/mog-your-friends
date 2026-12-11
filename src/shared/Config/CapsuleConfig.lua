-- Capsule tiers, cheapest first. Each pricier capsule drops the bottom
-- rarities entirely and pushes weight up the ladder, so there's always a
-- next capsule to save for. Odds shown to players are computed by
-- CapsuleOdds from exactly these numbers -- the same function the server
-- rolls with -- so what's displayed is what's rolled.
--
-- Every capsule bought with Clout counts as a paid random item (Clout can
-- be bought with Robux): see PurchasePolicy.lua on the server.

export type CapsuleDef = {
	id: string,
	name: string,
	cloutCost: number?, -- nil = not buyable with Clout
	robuxProductId: number?, -- Developer Product id; 0/nil = not on sale for Robux
	weights: { [string]: number }, -- rarity -> weight; missing = can't drop
	pityFloor: string, -- guaranteed at least this rarity after pityThreshold misses
	pityThreshold: number,
	color: Color3,
}

local CapsuleConfig = {}

CapsuleConfig.list = {
	{
		id = "Standard", -- id kept from the original single capsule for save compat (pityCounters)
		name = "Chopped Capsule",
		cloutCost = 200,
		weights = { Common = 650, Uncommon = 260, Rare = 80, Epic = 8, Mythic = 1, Secret = 0.1 },
		pityFloor = "Rare",
		pityThreshold = 30,
		color = Color3.fromRGB(160, 160, 175),
	},
	{
		id = "Gym",
		name = "Gym Rat Capsule",
		cloutCost = 8000,
		weights = { Uncommon = 600, Rare = 300, Epic = 50, Mythic = 5, Secret = 0.5 },
		pityFloor = "Epic",
		pityThreshold = 40,
		color = Color3.fromRGB(90, 200, 110),
	},
	{
		id = "Sigma",
		name = "Sigma Capsule",
		cloutCost = 90000,
		weights = { Rare = 600, Epic = 300, Mythic = 40, Secret = 3 },
		pityFloor = "Mythic",
		pityThreshold = 50,
		color = Color3.fromRGB(155, 92, 255),
	},
	{
		id = "Mogger",
		name = "Mogger Capsule",
		cloutCost = 2000000,
		weights = { Epic = 600, Mythic = 300, Secret = 40 },
		pityFloor = "Secret",
		pityThreshold = 80,
		color = Color3.fromRGB(255, 77, 225),
	},
	{
		id = "Premium",
		name = "Premium Capsule",
		robuxProductId = 3743081724,
		weights = { Rare = 500, Epic = 350, Mythic = 120, Secret = 15 },
		pityFloor = "Mythic",
		pityThreshold = 20,
		color = Color3.fromRGB(255, 215, 94),
	},
} :: { CapsuleDef }

CapsuleConfig.byId = {} :: { [string]: CapsuleDef }
for _, def in CapsuleConfig.list do
	CapsuleConfig.byId[def.id] = def
end

return CapsuleConfig
