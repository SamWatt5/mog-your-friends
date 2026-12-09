-- Retention rewards: a 7-day login streak and per-session playtime gifts.
-- Clout rewards are max(flat, N seconds of the player's current income)
-- so they stay meaningful at every stage of progression.

export type Reward = {
	kind: "clout" | "capsule" | "boost",
	amount: number?, -- clout: flat minimum
	incomeSeconds: number?, -- clout: seconds of current income, if bigger
	capsuleId: string?,
	boostId: string?,
	label: string,
}

local RewardConfig = {}

-- Index = streak day; day 7 repeats once reached.
RewardConfig.daily = {
	{ kind = "clout", amount = 150, incomeSeconds = 120, label = "Clout" },
	{ kind = "capsule", capsuleId = "Standard", label = "Chopped Capsule" },
	{ kind = "clout", amount = 600, incomeSeconds = 300, label = "Clout" },
	{ kind = "boost", boostId = "luck_boost", label = "Luck Boost" },
	{ kind = "clout", amount = 2000, incomeSeconds = 600, label = "Clout" },
	{ kind = "capsule", capsuleId = "Gym", label = "Gym Rat Capsule" },
	{ kind = "capsule", capsuleId = "Sigma", label = "Sigma Capsule" },
} :: { Reward }

-- Minutes of continuous play in this session.
RewardConfig.playtime = {
	{ minutes = 1, reward = { kind = "clout", amount = 50, incomeSeconds = 30, label = "Clout" } },
	{ minutes = 3, reward = { kind = "capsule", capsuleId = "Standard", label = "Chopped Capsule" } },
	{ minutes = 5, reward = { kind = "clout", amount = 150, incomeSeconds = 60, label = "Clout" } },
	{ minutes = 10, reward = { kind = "boost", boostId = "grind_boost", label = "Grind Boost" } },
	{ minutes = 15, reward = { kind = "clout", amount = 400, incomeSeconds = 120, label = "Clout" } },
	{ minutes = 20, reward = { kind = "capsule", capsuleId = "Gym", label = "Gym Rat Capsule" } },
	{ minutes = 30, reward = { kind = "clout", amount = 1000, incomeSeconds = 300, label = "Clout" } },
	{ minutes = 45, reward = { kind = "boost", boostId = "luck_boost", label = "Luck Boost" } },
	{ minutes = 60, reward = { kind = "capsule", capsuleId = "Sigma", label = "Sigma Capsule" } },
} :: { { minutes: number, reward: Reward } }

return RewardConfig
