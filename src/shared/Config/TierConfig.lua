-- Visible status tiers derived from Mog Score. Thresholds are rough and
-- just need to feel like a slow grind given TaskConfig's rewards/cooldowns
-- (roughly 4-10 score per completion, cooldowns 20s-5min) -- tune later.

export type TierDef = {
	name: string,
	minScore: number,
}

local TierConfig: { TierDef } = {
	{ name = "Chopped", minScore = 0 },
	{ name = "Mewing Mid", minScore = 50 },
	{ name = "Gym Pilled", minScore = 150 },
	{ name = "Looksmaxxer", minScore = 400 },
	{ name = "Sigma", minScore = 900 },
	{ name = "Mogger", minScore = 2000 },
	{ name = "Rizzler God", minScore = 5000 },
}

-- Walks the list in order (lowest minScore first) and returns the name of
-- the highest tier the given score qualifies for.
function TierConfig.getTierName(mogScore: number): string
	local current = TierConfig[1].name
	for _, tier in TierConfig do
		if mogScore >= tier.minScore then
			current = tier.name
		end
	end
	return current
end

return TierConfig
