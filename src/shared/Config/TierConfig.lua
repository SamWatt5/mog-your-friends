-- Visible status tiers derived from Mog Score. Thresholds are rough and
-- just need to feel like a slow grind given TaskConfig's rewards/cooldowns
-- (roughly 4-10 score per completion, cooldowns 20s-5min) -- tune later.
--
-- The list lives under TierConfig.tiers rather than on TierConfig itself:
-- Luau's generalized `for _, x in someTable do` walks every key on that
-- table, including a function stored directly on it -- so a bare array
-- with getTierName attached to it would feed that function's own value
-- into `tier` once the loop reached that key, breaking both this file's
-- own loop and AvatarMorphService's identical pattern over the same table.

export type TierDef = {
	name: string,
	minScore: number,
}

local tiers: { TierDef } = {
	{ name = "Chopped", minScore = 0 },
	{ name = "Mewing Mid", minScore = 50 },
	{ name = "Gym Pilled", minScore = 150 },
	{ name = "Looksmaxxer", minScore = 400 },
	{ name = "Sigma", minScore = 900 },
	{ name = "Mogger", minScore = 2000 },
	{ name = "Rizzler God", minScore = 5000 },
}

local TierConfig = {}
TierConfig.tiers = tiers

-- Walks the list in order (lowest minScore first) and returns the name of
-- the highest tier the given score qualifies for.
function TierConfig.getTierName(mogScore: number): string
	local current = tiers[1].name
	for _, tier in tiers do
		if mogScore >= tier.minScore then
			current = tier.name
		end
	end
	return current
end

return TierConfig
