-- Visible status tiers derived from Mog Score. Exponential thresholds to
-- match the exponential Aura income curve (see RarityConfig): early tiers
-- come within minutes to hook new players, the last ones need Mythic/Secret
-- Auras. Reaching the final tier unlocks Ascending (see AscendService).
--
-- Balance pass (vault: Systems/Balance.md): tuned by simulation so a typical
-- player hits Gym Pilled ~4 min, Looksmaxxer ~15 min, Sigma ~45 min,
-- Mogger ~2-3 h and Rizzler God (first Ascend) ~4-6 h.
--
-- The list lives under TierConfig.tiers rather than on TierConfig itself:
-- Luau's generalized `for _, x in someTable do` walks every key on that
-- table, including a function stored directly on it -- so a bare array
-- with getTierName attached to it would feed that function's own value
-- into `tier` once the loop reached that key.

export type TierDef = {
	name: string,
	minScore: number,
	color: Color3,
}

local tiers: { TierDef } = {
	{ name = "Chopped", minScore = 0, color = Color3.fromRGB(120, 120, 120) },
	{ name = "Mewing Mid", minScore = 2000, color = Color3.fromRGB(150, 170, 150) },
	{ name = "Gym Pilled", minScore = 35000, color = Color3.fromRGB(110, 190, 130) },
	{ name = "Looksmaxxer", minScore = 250000, color = Color3.fromRGB(80, 160, 230) },
	{ name = "Sigma", minScore = 1500000, color = Color3.fromRGB(170, 90, 230) },
	{ name = "Mogger", minScore = 20000000, color = Color3.fromRGB(230, 60, 90) },
	{ name = "Rizzler God", minScore = 75000000, color = Color3.fromRGB(255, 200, 40) },
}

local TierConfig = {}
TierConfig.tiers = tiers

function TierConfig.getTierIndex(mogScore: number): number
	local index = 1
	for i, tier in tiers do
		if mogScore >= tier.minScore then
			index = i
		end
	end
	return index
end

function TierConfig.getTierName(mogScore: number): string
	return tiers[TierConfig.getTierIndex(mogScore)].name
end

-- Next tier's threshold, or nil at the top tier.
function TierConfig.getNextThreshold(mogScore: number): number?
	local nextTier = tiers[TierConfig.getTierIndex(mogScore) + 1]
	return nextTier and nextTier.minScore
end

return TierConfig
