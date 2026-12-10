-- Session playtime gifts ("Gifts" panel on the right menu). Timers count
-- this session's server-tracked time; they reset when you rejoin.
-- reward fields: see CodeConfig / server/Progression/RewardGrant.lua.

local PlaytimeConfig = {}

PlaytimeConfig.gifts = {
	{ minutes = 1, icon = "💰", label = "Clout", reward = { clout = 50, incomeSeconds = 30 } },
	{ minutes = 3, icon = "💊", label = "Chopped Capsule", reward = { capsule = { id = "Standard", n = 1 } } },
	{ minutes = 5, icon = "💰", label = "Clout", reward = { clout = 150, incomeSeconds = 60 } },
	{ minutes = 10, icon = "💊", label = "Chopped Capsule", reward = { capsule = { id = "Standard", n = 1 } } },
	{ minutes = 15, icon = "🎡", label = "+1 Spin", reward = { spins = 1 } },
	{ minutes = 20, icon = "⚡", label = "Grind Boost", reward = { boost = "grind_boost" } },
	{ minutes = 30, icon = "🤑", label = "Big Clout", reward = { clout = 1000, incomeSeconds = 300 } },
	{ minutes = 45, icon = "🍀", label = "Luck Boost", reward = { boost = "luck_boost", spins = 1 } },
	{ minutes = 60, icon = "🗿", label = "Sigma Capsule", reward = { capsule = { id = "Sigma", n = 1 }, clout = 2000, incomeSeconds = 600 } },
}

return PlaytimeConfig
