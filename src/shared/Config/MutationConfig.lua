-- Grow-a-Garden / Steal-a-Brainrot style mutations: any hatched Aura has a
-- small independent chance to roll a mutated variant that farms far more.
-- Mutations only scale income/mogRate (and sell value) -- never the Aura's
-- stat buff, so battle balance doesn't depend on gacha luck twice over.
--
-- `chance` is a percentage. Whatever is left over (100 - sum) is "None".

export type MutationDef = {
	name: string,
	chance: number,
	multiplier: number,
	color: Color3,
}

local MutationConfig = {}

MutationConfig.list = {
	{ name = "Gold", chance = 8, multiplier = 2, color = Color3.fromRGB(255, 205, 60) },
	{ name = "Diamond", chance = 2, multiplier = 5, color = Color3.fromRGB(120, 230, 255) },
	{ name = "Rainbow", chance = 0.4, multiplier = 15, color = Color3.fromRGB(255, 90, 200) },
} :: { MutationDef }

MutationConfig.byName = {} :: { [string]: MutationDef }
for _, def in MutationConfig.list do
	MutationConfig.byName[def.name] = def
end

return MutationConfig
