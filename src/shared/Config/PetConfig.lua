-- "Mog Minions": pets that follow you around and boost your grind.
--
--   * taskBoost  multiplies task rewards (Mog + Clout from CompleteTask)
--   * cloutBoost multiplies passive Clout income (IncomeService.getRates)
-- Equipped pets stack additively: 1 + sum(boost - 1), so three x1.30 pets
-- give x1.90, not x2.20.
--
-- Eggs ("incubators") are bought with Clout only, never directly with
-- Robux. Clout can be bought with Robux, so the odds below are always shown
-- before a hatch (PetPanel) and PetConfig.odds() is the exact table the
-- server rolls with: what's displayed is what's rolled.
--
-- Iterate PetConfig.order / PetConfig.eggOrder, never the tables
-- themselves. Client strings must go through PetConfig.get / getEgg.

export type PetDef = {
	id: string,
	name: string,
	rarity: string, -- RarityConfig name
	emoji: string, -- UI fallback when there is no imageId
	taskBoost: number,
	cloutBoost: number,
	blurb: string,
	modelId: number?, -- uploaded Model asset (InsertService:LoadAsset); nil = procedural model
	imageId: string?, -- "rbxassetid://..." icon; nil = live 3D viewport / emoji
}

export type EggDef = {
	id: string,
	name: string,
	emoji: string,
	cloutCost: number,
	color: Color3,
	weights: { [string]: number }, -- petId -> relative weight (percent when they sum to 100)
}

local PetConfig = {}

PetConfig.MAX_EQUIPPED = 3
PetConfig.MAX_PETS = 150
PetConfig.HATCH_COUNTS = { 1, 3 }

-- Clout for selling one pet of each rarity. Far below what an egg costs
-- on average, so hatch-and-sell never prints money.
PetConfig.SELL_VALUE = {
	Common = 10,
	Uncommon = 40,
	Rare = 200,
	Epic = 2000,
	Mythic = 25000,
	Secret = 250000,
}

-- Model scale per rarity (Common is ~2 studs tall).
PetConfig.SIZE = {
	Common = 1,
	Uncommon = 1.05,
	Rare = 1.12,
	Epic = 1.22,
	Mythic = 1.36,
	Secret = 1.55,
}

local pets: { [string]: PetDef } = {
	npc_penguin = {
		id = "npc_penguin",
		name = "NPC Penguin",
		rarity = "Common",
		emoji = "🐧",
		taskBoost = 1.05,
		cloutBoost = 1.03,
		blurb = "Has exactly one line of dialogue.",
	},
	delulu_duck = {
		id = "delulu_duck",
		name = "Delulu Duck",
		rarity = "Common",
		emoji = "🦆",
		taskBoost = 1.05,
		cloutBoost = 1.04,
		blurb = "Thinks it's a swan. Is not.",
	},
	ohio_frog = {
		id = "ohio_frog",
		name = "Ohio Frog",
		rarity = "Common",
		emoji = "🐸",
		taskBoost = 1.06,
		cloutBoost = 1.03,
		blurb = "Only in Ohio.",
	},
	gym_rat = {
		id = "gym_rat",
		name = "Gym Rat",
		rarity = "Uncommon",
		emoji = "🐀",
		taskBoost = 1.12,
		cloutBoost = 1.05,
		blurb = "Literally a rat. Never skips leg day.",
	},
	mewing_cat = {
		id = "mewing_cat",
		name = "Mewing Cat",
		rarity = "Uncommon",
		emoji = "🐱",
		taskBoost = 1.1,
		cloutBoost = 1.07,
		blurb = "Tongue on the roof of its mouth 24/7.",
	},
	glazed_donut_dog = {
		id = "glazed_donut_dog",
		name = "Glazed Donut Dog",
		rarity = "Uncommon",
		emoji = "🍩",
		taskBoost = 1.08,
		cloutBoost = 1.1,
		blurb = "Glazes everyone it meets.",
	},
	rizz_raccoon = {
		id = "rizz_raccoon",
		name = "Rizz Raccoon",
		rarity = "Rare",
		emoji = "🦝",
		taskBoost = 1.15,
		cloutBoost = 1.15,
		blurb = "Unspoken rizz. Steals hearts (and trash).",
	},
	goated_goat = {
		id = "goated_goat",
		name = "Goated Goat",
		rarity = "Rare",
		emoji = "🐐",
		taskBoost = 1.2,
		cloutBoost = 1.1,
		blurb = "Simply the goat. It's in the name.",
	},
	sigma_seal = {
		id = "sigma_seal",
		name = "Sigma Seal",
		rarity = "Epic",
		emoji = "🦭",
		taskBoost = 1.3,
		cloutBoost = 1.2,
		blurb = "Doesn't follow you. You're walking ahead of it.",
	},
	aura_axolotl = {
		id = "aura_axolotl",
		name = "Aura Axolotl",
		rarity = "Epic",
		emoji = "✨",
		taskBoost = 1.25,
		cloutBoost = 1.28,
		blurb = "+1000 aura just for existing.",
	},
	chad_capybara = {
		id = "chad_capybara",
		name = "Chad Capybara",
		rarity = "Mythic",
		emoji = "🦫",
		taskBoost = 1.45,
		cloutBoost = 1.35,
		blurb = "Unbothered. Moisturized. Orange on head.",
	},
	final_boss_pug = {
		id = "final_boss_pug",
		name = "Final Boss Pug",
		rarity = "Mythic",
		emoji = "🐶",
		taskBoost = 1.5,
		cloutBoost = 1.3,
		blurb = "Phase 2 unlocks when you run out of snacks.",
	},
	mogfather_lion = {
		id = "mogfather_lion",
		name = "The Mogfather",
		rarity = "Secret",
		emoji = "🦁",
		taskBoost = 1.65,
		cloutBoost = 1.55,
		blurb = "Makes you an offer your jawline can't refuse.",
	},
}

PetConfig.pets = pets
PetConfig.order = {
	"npc_penguin",
	"delulu_duck",
	"ohio_frog",
	"gym_rat",
	"mewing_cat",
	"glazed_donut_dog",
	"rizz_raccoon",
	"goated_goat",
	"sigma_seal",
	"aura_axolotl",
	"chad_capybara",
	"final_boss_pug",
	"mogfather_lion",
}

local eggs: { [string]: EggDef } = {
	bro = {
		id = "bro",
		name = "Bro Egg",
		emoji = "🥚",
		cloutCost = 2500,
		color = Color3.fromRGB(200, 200, 215),
		weights = {
			npc_penguin = 24,
			delulu_duck = 24,
			ohio_frog = 22,
			gym_rat = 9,
			mewing_cat = 8,
			glazed_donut_dog = 8,
			rizz_raccoon = 2.5,
			goated_goat = 2,
			sigma_seal = 0.3,
			aura_axolotl = 0.2,
		},
	},
	gym = {
		id = "gym",
		name = "Gym Egg",
		emoji = "🏋️",
		cloutCost = 60000,
		color = Color3.fromRGB(90, 200, 110),
		weights = {
			npc_penguin = 10,
			delulu_duck = 10,
			ohio_frog = 10,
			gym_rat = 16,
			mewing_cat = 15,
			glazed_donut_dog = 14,
			rizz_raccoon = 10,
			goated_goat = 10,
			sigma_seal = 2.5,
			aura_axolotl = 2,
			chad_capybara = 0.3,
			final_boss_pug = 0.2,
		},
	},
	sigma = {
		id = "sigma",
		name = "Sigma Egg",
		emoji = "🗿",
		cloutCost = 800000,
		color = Color3.fromRGB(155, 92, 255),
		weights = {
			gym_rat = 12,
			mewing_cat = 12,
			glazed_donut_dog = 11,
			rizz_raccoon = 22,
			goated_goat = 22,
			sigma_seal = 9,
			aura_axolotl = 8.5,
			chad_capybara = 1.6,
			final_boss_pug = 1.4,
			mogfather_lion = 0.5,
		},
	},
	mogger = {
		id = "mogger",
		name = "Mogger Egg",
		emoji = "👑",
		cloutCost = 12000000,
		color = Color3.fromRGB(255, 77, 225),
		weights = {
			rizz_raccoon = 20,
			goated_goat = 20,
			sigma_seal = 23,
			aura_axolotl = 22,
			chad_capybara = 6.5,
			final_boss_pug = 6,
			mogfather_lion = 2.5,
		},
	},
}

PetConfig.eggs = eggs
PetConfig.eggOrder = { "bro", "gym", "sigma", "mogger" }

-- Safe lookups for ids that came from a client (only real defs come back).
function PetConfig.get(id: any): PetDef?
	if type(id) ~= "string" then
		return nil
	end
	local def = pets[id]
	return if type(def) == "table" then def else nil
end

function PetConfig.getEgg(id: any): EggDef?
	if type(id) ~= "string" then
		return nil
	end
	local def = eggs[id]
	return if type(def) == "table" then def else nil
end

-- Exact hatch odds for an egg, in PetConfig.order (common -> secret).
-- { { petId, percent } } with percents summing to 100. The server rolls
-- with this same list.
function PetConfig.odds(eggId: string): { { petId: string, percent: number } }
	local egg = PetConfig.getEgg(eggId)
	local list = {}
	if not egg then
		return list
	end
	local total = 0
	for _, petId in PetConfig.order do
		total += egg.weights[petId] or 0
	end
	if total <= 0 then
		return list
	end
	for _, petId in PetConfig.order do
		local w = egg.weights[petId]
		if w and w > 0 then
			table.insert(list, { petId = petId, percent = w / total * 100 })
		end
	end
	return list
end

-- Combined multipliers for a list of equipped pet ids (not uids).
function PetConfig.multipliers(petIds: { string }): (number, number)
	local task, clout = 1, 1
	for _, petId in petIds do
		local def = PetConfig.get(petId)
		if def then
			task += def.taskBoost - 1
			clout += def.cloutBoost - 1
		end
	end
	return task, clout
end

-- Ranking used by "Equip Best".
function PetConfig.score(petId: string): number
	local def = PetConfig.get(petId)
	return if def then (def.taskBoost - 1) + (def.cloutBoost - 1) else 0
end

return PetConfig
