-- The menial "looksmaxxing" tasks: the active way to earn, on top of the
-- passive Aura Farming income. Cooldowns are long (30s-5min) and each
-- completion is worth that much income, so minigames are moments, not spam;
-- reward per minute matches the old short-cooldown numbers.
-- (was:) Short cooldowns so actively playing always
-- feels faster than idling. incomeSeconds: on top of the flat reward, a
-- completion also pays this many seconds of the player's passive income,
-- so tasks stay worth doing at every stage instead of becoming irrelevant.
--
-- Every task is played as a short quick-time event (client/Minigames).
-- The minigame returns a score 0..1, which becomes a grade (Miss / Good /
-- Great / Perfect) and a reward multiplier; Great+ grades in a row build a
-- streak with its own multiplier. The server (MogScoreService) owns the
-- math below; the client only uses it to preview the grade it just earned.
--
-- Index this module by task id (TaskConfig.jaw_reps / TaskConfig[taskId])
-- as before. Code that receives a task id from a client should use
-- TaskConfig.get(id), which only ever returns real task definitions.

export type QteDef = {
	title: string, -- minigame name shown in the minigame header
	hint: string, -- one-line "how to play"
}

export type TaskDef = {
	id: string,
	name: string,
	icon: string, -- emoji shown on the TaskBar card and the world station
	mogScoreReward: number,
	cloutReward: number,
	cooldownSeconds: number,
	incomeSeconds: number,
	minSeconds: number, -- server rejects a completion reported sooner than this after StartTask
	qte: QteDef,
}

export type GradeDef = {
	id: string, -- "Miss" | "Good" | "Great" | "Perfect"
	label: string,
	minScore: number,
	multiplier: number,
	color: Color3,
	keepsStreak: boolean, -- Great/Perfect extend the streak, Good/Miss reset it
}

local tasks: { [string]: TaskDef } = {
	mewing = {
		id = "mewing",
		icon = "🤫",
		name = "Mewing Hold",
		mogScoreReward = 28,
		cloutReward = 17,
		cooldownSeconds = 45,
		incomeSeconds = 45,
		minSeconds = 3.5,
		qte = { title = "Tongue Posture", hint = "HOLD to raise your tongue - stay in the green!" },
	},
	jaw_reps = {
		id = "jaw_reps",
		icon = "💪",
		name = "Jaw Reps",
		mogScoreReward = 24,
		cloutReward = 12,
		cooldownSeconds = 30,
		incomeSeconds = 30,
		minSeconds = 3.5,
		qte = { title = "Chew Rhythm", hint = "Hit each ring as it closes on the jaw!" },
	},
	skincare = {
		id = "skincare",
		icon = "🧴",
		name = "Skincare Routine",
		mogScoreReward = 38,
		cloutReward = 23,
		cooldownSeconds = 75,
		incomeSeconds = 75,
		minSeconds = 3.5,
		qte = { title = "Pimple Popper", hint = "Pop the spots - NOT the cucumbers!" },
	},
	gym = {
		id = "gym",
		icon = "🏋️",
		name = "Gym Session",
		mogScoreReward = 72,
		cloutReward = 40,
		cooldownSeconds = 120,
		incomeSeconds = 120,
		minSeconds = 3.5,
		qte = { title = "PR Attempt", hint = "Lift when the needle hits green - gold = PERFECT" },
	},
	sleep_schedule = {
		id = "sleep_schedule",
		icon = "😴",
		name = "Sleep by 10",
		mogScoreReward = 150,
		cloutReward = 100,
		cooldownSeconds = 300,
		incomeSeconds = 300,
		minSeconds = 3.5,
		qte = { title = "Phone Purge", hint = "Swipe away notifications before 10 PM - keep the alarm!" },
	},
}

-- Shortest cooldown first, so the hotbar reads as a ladder.
local ORDER = { "jaw_reps", "mewing", "skincare", "gym", "sleep_schedule" }

-- Highest first: gradeFor walks down until the score clears minScore.
local GRADES: { GradeDef } = {
	{ id = "Perfect", label = "PERFECT!", minScore = 0.9, multiplier = 2, color = Color3.fromHex("FFD75E"), keepsStreak = true },
	{ id = "Great", label = "GREAT!", minScore = 0.6, multiplier = 1.4, color = Color3.fromHex("FF4DE1"), keepsStreak = true },
	{ id = "Good", label = "GOOD", minScore = 0.25, multiplier = 1, color = Color3.fromHex("3FD17E"), keepsStreak = false },
	{ id = "Miss", label = "MISS", minScore = -math.huge, multiplier = 0.4, color = Color3.fromHex("FF5C68"), keepsStreak = false },
}

local STREAK_STEP = 0.05
local STREAK_CAP = 20

local TaskConfig = {
	ORDER = ORDER,
	GRADES = GRADES,
	STREAK_IDLE_SECONDS = 60, -- no completion for this long resets the streak
	STREAK_CAP = STREAK_CAP,
}

-- Only real task definitions (never one of the helper fields below).
function TaskConfig.get(taskId: any): TaskDef?
	if type(taskId) ~= "string" then
		return nil
	end
	return tasks[taskId]
end

function TaskConfig.gradeFor(score: number): GradeDef
	for _, grade in GRADES do
		if score >= grade.minScore then
			return grade
		end
	end
	return GRADES[#GRADES]
end

function TaskConfig.findGrade(gradeId: string): GradeDef?
	for _, grade in GRADES do
		if grade.id == gradeId then
			return grade
		end
	end
	return nil
end

function TaskConfig.streakMultiplier(streak: number): number
	return 1 + STREAK_STEP * math.min(math.max(streak, 0), STREAK_CAP)
end

-- Expose each task as TaskConfig[taskId] (existing call sites rely on it).
for id, def in tasks do
	(TaskConfig :: any)[id] = def
end

-- Named fields plus a loose indexer so TaskConfig[taskId] keeps working.
type TaskConfigModule = {
	ORDER: { string },
	GRADES: { GradeDef },
	STREAK_IDLE_SECONDS: number,
	STREAK_CAP: number,
	get: (taskId: any) -> TaskDef?,
	gradeFor: (score: number) -> GradeDef,
	findGrade: (gradeId: string) -> GradeDef?,
	streakMultiplier: (streak: number) -> number,
	[string]: any,
}

return (TaskConfig :: any) :: TaskConfigModule
