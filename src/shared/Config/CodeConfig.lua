-- Redeemable codes (Twitter/Discord drops). Codes are matched
-- case-insensitively: keys here MUST be UPPERCASE letters/digits only.
-- Each code can be redeemed once per player (data.redeemedCodes).
--
-- reward fields (any combination, see server/Progression/RewardGrant.lua):
--   clout          flat Clout
--   incomeSeconds  pay max(clout, N seconds of the player's income) instead
--   capsule        { id = CapsuleConfig id, n = count }
--   boost          BoostConfig id (timed boost)
--   spins          extra Daily Spin Wheel spins
-- expires: optional os.time() after which the code stops working.

export type CodeReward = {
	clout: number?,
	incomeSeconds: number?,
	capsule: { id: string, n: number }?,
	boost: string?,
	spins: number?,
}

export type CodeDef = {
	reward: CodeReward,
	expires: number?,
}

local codes: { [string]: CodeDef } = {
	MOGGED = { reward = { clout = 250, incomeSeconds = 60 } },
	SIGMA = { reward = { capsule = { id = "Standard", n = 2 } } },
	RELEASE = { reward = { clout = 500, incomeSeconds = 120, boost = "luck_boost" } },
	MEWING = { reward = { boost = "grind_boost", clout = 150 } },
	SPINME = { reward = { spins = 2 } },
	-- Example of a timed code (expires 2027-01-01 00:00 UTC).
	NEWYEAR2027 = { reward = { capsule = { id = "Gym", n = 1 }, spins = 1 }, expires = 1798761600 },
}

local CodeConfig = {}

CodeConfig.MAX_LENGTH = 24

-- Normalizes raw player input ("  mogged " -> "MOGGED"); nil if it can't be a code.
function CodeConfig.normalize(text: any): string?
	if type(text) ~= "string" or #text > 64 then
		return nil
	end
	local cleaned = string.upper((string.gsub(text, "%s", "")))
	if cleaned == "" or #cleaned > CodeConfig.MAX_LENGTH or string.find(cleaned, "[^%w]") then
		return nil
	end
	return cleaned
end

-- Only ever returns real code definitions (never a function or helper).
function CodeConfig.get(code: string): CodeDef?
	local def = codes[code]
	if type(def) == "table" then
		return def
	end
	return nil
end

return CodeConfig
