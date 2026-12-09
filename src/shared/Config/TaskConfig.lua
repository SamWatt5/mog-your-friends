-- The menial "looksmaxxing" tasks: the active way to earn, on top of the
-- passive Aura Farming income. Short cooldowns so actively playing always
-- feels faster than idling. incomeSeconds: on top of the flat reward, a
-- completion also pays this many seconds of the player's passive income,
-- so tasks stay worth doing at every stage instead of becoming irrelevant.

export type TaskDef = {
	id: string,
	name: string,
	icon: string, -- emoji shown on the TaskBar card and the world station
	mogScoreReward: number,
	cloutReward: number,
	cooldownSeconds: number,
	incomeSeconds: number,
}

local TaskConfig: { [string]: TaskDef } = {
	mewing = {
		id = "mewing",
		icon = "🤫",
		name = "Mewing Hold",
		mogScoreReward = 5,
		cloutReward = 3,
		cooldownSeconds = 8,
		incomeSeconds = 8,
	},
	jaw_reps = {
		id = "jaw_reps",
		icon = "💪",
		name = "Jaw Reps",
		mogScoreReward = 4,
		cloutReward = 2,
		cooldownSeconds = 5,
		incomeSeconds = 5,
	},
	skincare = {
		id = "skincare",
		icon = "🧴",
		name = "Skincare Routine",
		mogScoreReward = 10,
		cloutReward = 6,
		cooldownSeconds = 20,
		incomeSeconds = 20,
	},
	gym = {
		id = "gym",
		icon = "🏋️",
		name = "Gym Session",
		mogScoreReward = 18,
		cloutReward = 10,
		cooldownSeconds = 30,
		incomeSeconds = 30,
	},
	sleep_schedule = {
		id = "sleep_schedule",
		icon = "😴",
		name = "Sleep by 10",
		mogScoreReward = 60,
		cloutReward = 40,
		cooldownSeconds = 120,
		incomeSeconds = 120,
	},
}

return TaskConfig
