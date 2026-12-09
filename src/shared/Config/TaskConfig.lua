-- The menial "looksmaxxing" tasks that grind Mog Score.
-- cooldownSeconds prevents spamming the same task for easy farming.

export type TaskDef = {
	id: string,
	name: string,
	mogScoreReward: number,
	cooldownSeconds: number,
}

local TaskConfig: { [string]: TaskDef } = {
	mewing = {
		id = "mewing",
		name = "Mewing Hold",
		mogScoreReward = 5,
		cooldownSeconds = 30,
	},
	jaw_reps = {
		id = "jaw_reps",
		name = "Jaw Reps",
		mogScoreReward = 4,
		cooldownSeconds = 20,
	},
	skincare = {
		id = "skincare",
		name = "Skincare Routine",
		mogScoreReward = 6,
		cooldownSeconds = 45,
	},
	gym = {
		id = "gym",
		name = "Gym Session",
		mogScoreReward = 8,
		cooldownSeconds = 60,
	},
	sleep_schedule = {
		id = "sleep_schedule",
		name = "Sleep by 10",
		mogScoreReward = 10,
		cooldownSeconds = 300,
	},
}

return TaskConfig
