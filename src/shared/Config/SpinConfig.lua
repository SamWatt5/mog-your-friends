-- Daily Spin Wheel. One free spin every 24h plus banked extra spins
-- (playtime, codes, gifts, quests). Spins are never sold for Robux, so the
-- wheel is a free random reward; odds are still shown in the panel.
--
-- Segments are drawn at equal size on the wheel; `weight` is the real
-- chance (weights sum to 100, so weight == displayed percent).
-- reward fields: see CodeConfig / server/Progression/RewardGrant.lua.

local SpinConfig = {}

SpinConfig.FREE_COOLDOWN = 24 * 60 * 60 -- seconds between free spins
SpinConfig.SPIN_SECONDS = 5.5 -- wheel animation length; server grants after this
SpinConfig.PLAYTIME_SPIN_SECONDS = 20 * 60 -- every 20 min online earns +1 spin
SpinConfig.MAX_BANKED_SPINS = 25

SpinConfig.segments = {
	{ id = "clout_s", label = "Clout", icon = "💰", color = Color3.fromHex("FFD75E"), weight = 22, reward = { clout = 100, incomeSeconds = 60 } },
	{ id = "capsule_std", label = "Chopped", icon = "💊", color = Color3.fromHex("9B5CFF"), weight = 16, reward = { capsule = { id = "Standard", n = 1 } } },
	{ id = "clout_m", label = "Clout+", icon = "💰", color = Color3.fromHex("FFB13D"), weight = 16, reward = { clout = 300, incomeSeconds = 180 } },
	{ id = "grind", label = "Grind", icon = "⚡", color = Color3.fromHex("3FD17E"), weight = 12, reward = { boost = "grind_boost" } },
	{ id = "clout_l", label = "Clout++", icon = "🤑", color = Color3.fromHex("FF8A3D"), weight = 10, reward = { clout = 1000, incomeSeconds = 600 } },
	{ id = "luck", label = "Luck", icon = "🍀", color = Color3.fromHex("2EC4B6"), weight = 10, reward = { boost = "luck_boost" } },
	{ id = "capsule_gym", label = "Gym Rat", icon = "🏋️", color = Color3.fromHex("5C7CFF"), weight = 7, reward = { capsule = { id = "Gym", n = 1 } } },
	{ id = "spin", label = "+1 Spin", icon = "🎡", color = Color3.fromHex("FF4DE1"), weight = 5, reward = { spins = 1 } },
	{ id = "capsule_sigma", label = "Sigma", icon = "🗿", color = Color3.fromHex("B02EFF"), weight = 1.5, reward = { capsule = { id = "Sigma", n = 1 } } },
	{
		id = "mega",
		label = "MEGA",
		icon = "💎",
		color = Color3.fromHex("FF2E63"),
		weight = 0.5,
		mega = true,
		reward = { clout = 5000, incomeSeconds = 1800, capsule = { id = "Mogger", n = 1 } },
	},
}

function SpinConfig.totalWeight(): number
	local total = 0
	for _, segment in SpinConfig.segments do
		total += segment.weight
	end
	return total
end

-- Displayed odds in percent, rounded to 0.1.
function SpinConfig.percent(index: number): number
	local segment = SpinConfig.segments[index]
	if not segment then
		return 0
	end
	return math.floor(segment.weight / SpinConfig.totalWeight() * 1000 + 0.5) / 10
end

return SpinConfig
