-- Aura Index completion milestones. Reaching `count` discovered base Auras
-- (out of 18) permanently adds the listed bonuses (they stack) and pays a
-- one-time reward. luck is in gachaLuck units (0.05 = +5%); clout is a
-- fraction added to the Clout multiplier (0.05 = +5%).

local IndexRewardConfig = {}

IndexRewardConfig.TOTAL = 18

IndexRewardConfig.milestones = {
	{ count = 3, luck = 0.02, clout = 0.03, reward = { clout = 300, incomeSeconds = 60 } },
	{ count = 6, luck = 0.03, clout = 0.05, reward = { capsule = { id = "Standard", n = 3 } } },
	{ count = 9, luck = 0.05, clout = 0.07, reward = { spins = 1, clout = 1500, incomeSeconds = 120 } },
	{ count = 12, luck = 0.05, clout = 0.10, reward = { capsule = { id = "Gym", n = 1 } } },
	{ count = 15, luck = 0.10, clout = 0.15, reward = { capsule = { id = "Sigma", n = 1 } } },
	{ count = 18, luck = 0.15, clout = 0.25, reward = { spins = 5, capsule = { id = "Mogger", n = 1 } } },
}

return IndexRewardConfig
