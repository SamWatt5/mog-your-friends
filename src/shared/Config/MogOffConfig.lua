-- "MOG OFF": the server-wide co-op boss fight. FINAL BOSS CHAD descends
-- into the hub plaza; for FIGHT_SECONDS every task completion (anywhere)
-- and every MOG click (near the boss) chips his HP. Server:
-- Events/MogOffService. Client: Events/MogOff.
--
-- Scheduling: roughly every INTERVAL_SECONDS, but it only starts in a gap
-- of EventService's 12-minute cycle (no timed event running, and the next
-- one far enough away that the whole MOG OFF fits), so they never overlap.

local MogOffConfig = {}

MogOffConfig.INTERVAL_SECONDS = 20 * 60
MogOffConfig.FIRST_DELAY_SECONDS = 20 * 60 -- after server start
MogOffConfig.INTRO_SECONDS = 6 -- descent + slam, before damage counts
MogOffConfig.FIGHT_SECONDS = 90
MogOffConfig.OUTRO_SECONDS = 10 -- collapse / laugh-and-leave
MogOffConfig.EVENT_MARGIN_SECONDS = 30 -- extra clearance from EventService events

-- Boss placement: south side of the hub plaza (stations are on the north
-- half, spawn pad at the origin), facing the spawn.
MogOffConfig.BOSS_POSITION = Vector3.new(0, 1, 34)
MogOffConfig.BOSS_FACING = Vector3.new(0, 1, 0)
MogOffConfig.BOSS_NAME = "FINAL BOSS CHAD"

-- Damage. power = 1 + log10(mogScore + 1)  (about 1 for new players, 7-8 at the top)
MogOffConfig.TASK_BASE_DAMAGE = 100 -- x grade multiplier x task weight x power
MogOffConfig.TASK_WEIGHT_PER_COOLDOWN = 5 -- weight = sqrt(cooldown / this), clamped
MogOffConfig.TASK_WEIGHT_MAX = 5
MogOffConfig.CLICK_DAMAGE = 2.5 -- x power per MOG click
MogOffConfig.CLICKS_PER_SECOND = 8 -- server rate limit (token bucket)
MogOffConfig.CLICK_RANGE = 70 -- studs from the boss's feet
MogOffConfig.PROMPT_RANGE = 28

-- HP = max(MIN_HP, HP_PER_POWER x averagePower x playerCount ^ PLAYER_EXPONENT)
-- Tuned so one focused player (about 15-20 task hits in 90s) just beats it solo.
MogOffConfig.HP_PER_POWER = 2600
MogOffConfig.PLAYER_EXPONENT = 0.9
MogOffConfig.MIN_HP = 3000
MogOffConfig.BIG_HIT_FRACTION = 0.03 -- a hit this share of max HP shakes screens

-- Rewards. rel = (your damage / total damage) x participants  (1 = average)
MogOffConfig.WIN_CLOUT_FLAT = 300
MogOffConfig.WIN_INCOME_SECONDS = 150 -- plus this many seconds of your Clout income
MogOffConfig.WIN_CAPSULE = "Gym"
MogOffConfig.TOP_CAPSULE = "Sigma" -- top 3 damage dealers (Mogger here handed a 20-min-old player the endgame capsule)
MogOffConfig.TOP_COUNT = 3
MogOffConfig.LOSE_CLOUT_FLAT = 60
MogOffConfig.LOSE_INCOME_SECONDS = 20

MogOffConfig.TICK_SECONDS = 0.2 -- hit batching / HP broadcast
MogOffConfig.LEADERBOARD_SIZE = 5
MogOffConfig.TAUNT_SECONDS = 8

MogOffConfig.TAUNTS = {
	"ur jawline is mid",
	"nice mewing... NOT",
	"I've been mogging since 2009",
	"is that ur canthal tilt or a typo?",
	"bro thinks he's him",
	"I bench press ur entire server",
	"my jawline has its own zip code",
	"ratio + fell off + chopped",
	"you skipped leg day AND face day",
	"I don't mew. the air mews for me.",
	"your aura is giving dial-up",
	"I was born at golden hour",
}

MogOffConfig.HURT_TAUNTS = {
	"OW my jawline",
	"that one actually hit",
	"ok that was kinda mogging",
	"stop... my hunter eyes...",
}

MogOffConfig.HALF_TAUNT = "WAIT. you guys are actually looksmaxxing??"
MogOffConfig.LOW_TAUNT = "NO NO NO I CAN'T BE MOGGED"
MogOffConfig.INTRO_TAUNT = "who wants to get MOGGED?"
MogOffConfig.WIN_TAUNT = "I... got... mogged..."
MogOffConfig.LOSE_TAUNT = "LMAOOO GET MOGGED. see u in 20."

return MogOffConfig
