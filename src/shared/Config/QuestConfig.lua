-- Daily quests: QuestConfig.PER_DAY are picked from `pool` each UTC day,
-- deterministically from the day number (everyone on every server gets
-- the same three, so players can compare notes). Picks prefer distinct
-- kinds so a day never has two battle quests.
--
-- On top of those, QuestConfig.AREA_PER_DAY area quests come from
-- `areaPool` (pickAreaForDay): only for areas the player has unlocked,
-- one from their newest area and one from any unlocked area, so a new
-- player only ever sees plaza ones. Deterministic per day + unlock stage.
--
-- kinds (tracked by QuestService.track(player, kind, amount, ctx) from
-- existing services; ctx carries zone / grade / capsuleId):
--   task      - grind task completed (MogScoreService; ctx.zone = the
--               task's area, ctx.grade = "Miss"|"Good"|"Great"|"Perfect")
--   zoneMog   - Mog Score earned from a task (MogScoreService; ctx.zone)
--   visit     - standing in an unlocked non-hub area (QuestService poll)
--   capsule   - Aura hatched from any capsule (AuraGachaService; ctx.capsuleId)
--   epicHatch - Epic-or-rarer Aura hatched (AuraGachaService)
--   clout     - Clout earned (CurrencyService.addClout, positive amounts)
--   battleWin - battle won, either mode (BattleRewards.settle)
--
-- Optional filters on a def: zone / grade / capsuleId -- progress only
-- counts when the tracked ctx has that exact value (no filter = any).
-- zone only filters task / zoneMog / visit; hatches count anywhere.
--
-- target: flat goal. incomeSeconds (optional): goal becomes
-- max(target, that many seconds of the player's income), fixed when the
-- day's quests are assigned. mogIncomeSeconds (optional, zoneMog): goal
-- becomes max(target, that many seconds of Mog income x the area's
-- zoneMultiplier). "{n}" in text is replaced with the goal.
-- Rewards use the same shape as RewardConfig (clout or capsule).
--
-- Iterate `pool` / `areaPool`, never the module table itself.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RewardConfig = require(ReplicatedStorage.Shared.Config.RewardConfig)
local ZoneConfig = require(ReplicatedStorage.Shared.Config.ZoneConfig)

export type QuestDef = {
	id: string,
	kind: "task" | "zoneMog" | "visit" | "capsule" | "epicHatch" | "clout" | "battleWin",
	text: string,
	target: number,
	incomeSeconds: number?,
	mogIncomeSeconds: number?,
	zone: string?, -- area quest: ZoneConfig id (only offered once unlocked; progress only there)
	grade: string?, -- task grade filter (TaskConfig grade id)
	capsuleId: string?, -- capsule filter (CapsuleConfig id)
	reward: RewardConfig.Reward,
}

local QuestConfig = {}

QuestConfig.PER_DAY = 3
QuestConfig.AREA_PER_DAY = 2

QuestConfig.pool = {
	{
		id = "tasks_10",
		kind = "task",
		text = "Complete {n} grind tasks",
		target = 10,
		reward = { kind = "clout", amount = 300, incomeSeconds = 60, label = "Clout" },
	},
	{
		id = "tasks_25",
		kind = "task",
		text = "Complete {n} grind tasks",
		target = 25,
		reward = { kind = "capsule", capsuleId = "Gym", label = "Gym Rat Capsule" },
	},
	{
		id = "capsules_5",
		kind = "capsule",
		text = "Open {n} capsules",
		target = 5,
		reward = { kind = "clout", amount = 400, incomeSeconds = 90, label = "Clout" },
	},
	{
		id = "capsules_15",
		kind = "capsule",
		text = "Open {n} capsules",
		target = 15,
		reward = { kind = "capsule", capsuleId = "Gym", label = "Gym Rat Capsule" },
	},
	{
		id = "clout_small",
		kind = "clout",
		text = "Earn {n} Clout",
		target = 1000,
		incomeSeconds = 300,
		reward = { kind = "clout", amount = 500, incomeSeconds = 90, label = "Clout" },
	},
	{
		id = "clout_big",
		kind = "clout",
		text = "Earn {n} Clout",
		target = 5000,
		incomeSeconds = 900,
		reward = { kind = "capsule", capsuleId = "Sigma", label = "Sigma Capsule" },
	},
	{
		id = "epic_hatch",
		kind = "epicHatch",
		text = "Hatch an Epic or rarer Aura",
		target = 1,
		reward = { kind = "clout", amount = 1000, incomeSeconds = 120, label = "Clout" },
	},
	{
		id = "battle_1",
		kind = "battleWin",
		text = "Win a battle",
		target = 1,
		reward = { kind = "clout", amount = 800, incomeSeconds = 120, label = "Clout" },
	},
	{
		id = "battle_3",
		kind = "battleWin",
		text = "Win {n} battles",
		target = 3,
		reward = { kind = "capsule", capsuleId = "Sigma", label = "Sigma Capsule" },
	},
} :: { QuestDef }

-- Area quests. Rewards climb with the area: plaza pays Clout, the Gym
-- District hands out Gym Rat Capsules, the Spa Sigma Capsules and the
-- Summit's hardest quest a Mogger Capsule.
local function clout(amount: number, seconds: number): RewardConfig.Reward
	return { kind = "clout", amount = amount, incomeSeconds = seconds, label = "Clout" }
end
local GYM_CAPSULE: RewardConfig.Reward = { kind = "capsule", capsuleId = "Gym", label = "Gym Rat Capsule" }
local SIGMA_CAPSULE: RewardConfig.Reward = { kind = "capsule", capsuleId = "Sigma", label = "Sigma Capsule" }
local MOGGER_CAPSULE: RewardConfig.Reward = { kind = "capsule", capsuleId = "Mogger", label = "Mogger Capsule" }

QuestConfig.areaPool = {
	-- Looksmax Plaza (x1)
	{ id = "plaza_tasks", zone = "plaza", kind = "task", text = "Do {n} Looksmax Plaza tasks", target = 8, reward = clout(400, 90) },
	{ id = "plaza_perfect", zone = "plaza", kind = "task", grade = "Perfect", text = "Get {n} PERFECTs in the Plaza", target = 3, reward = clout(500, 120) },
	{ id = "plaza_mog", zone = "plaza", kind = "zoneMog", text = "Earn {n} Mog in the Plaza", target = 500, mogIncomeSeconds = 900, reward = clout(600, 150) },
	{ id = "plaza_hatch", zone = "plaza", kind = "capsule", capsuleId = "Standard", text = "Hatch {n} Chopped Capsules", target = 3, reward = clout(300, 60) },

	-- Gym District (x1.5)
	{ id = "gym_visit", zone = "gym", kind = "visit", text = "Visit the Gym District", target = 1, reward = clout(300, 60) },
	{ id = "gym_tasks", zone = "gym", kind = "task", text = "Do {n} Gym District tasks", target = 8, reward = GYM_CAPSULE },
	{ id = "gym_perfect", zone = "gym", kind = "task", grade = "Perfect", text = "Get {n} PERFECTs in the Gym District", target = 3, reward = clout(800, 180) },
	{ id = "gym_mog", zone = "gym", kind = "zoneMog", text = "Earn {n} Mog in the Gym District", target = 1500, mogIncomeSeconds = 1200, reward = GYM_CAPSULE },
	{ id = "gym_hatch", zone = "gym", kind = "capsule", capsuleId = "Gym", text = "Hatch a Gym Rat Capsule", target = 1, reward = clout(800, 150) },

	-- Glow-Up Spa (x2)
	{ id = "spa_visit", zone = "spa", kind = "visit", text = "Visit the Glow-Up Spa", target = 1, reward = clout(500, 90) },
	{ id = "spa_tasks", zone = "spa", kind = "task", text = "Do {n} Glow-Up Spa tasks", target = 10, reward = GYM_CAPSULE },
	{ id = "spa_perfect", zone = "spa", kind = "task", grade = "Perfect", text = "Get {n} PERFECTs in the Spa", target = 4, reward = clout(1200, 240) },
	{ id = "spa_mog", zone = "spa", kind = "zoneMog", text = "Earn {n} Mog in the Glow-Up Spa", target = 3000, mogIncomeSeconds = 1200, reward = SIGMA_CAPSULE },
	{ id = "spa_hatch", zone = "spa", kind = "capsule", capsuleId = "Gym", text = "Hatch {n} Gym Rat Capsules", target = 3, reward = clout(1500, 240) },

	-- Sigma Summit (x3)
	{ id = "summit_visit", zone = "summit", kind = "visit", text = "Visit the Sigma Summit", target = 1, reward = clout(800, 120) },
	{ id = "summit_tasks", zone = "summit", kind = "task", text = "Do {n} Sigma Summit tasks", target = 12, reward = SIGMA_CAPSULE },
	{ id = "summit_perfect", zone = "summit", kind = "task", grade = "Perfect", text = "Get {n} PERFECTs on the Summit", target = 5, reward = clout(2000, 360) },
	{ id = "summit_mog", zone = "summit", kind = "zoneMog", text = "Earn {n} Mog in the Sigma Summit", target = 6000, mogIncomeSeconds = 1500, reward = MOGGER_CAPSULE },
	{ id = "summit_hatch", zone = "summit", kind = "capsule", capsuleId = "Sigma", text = "Hatch a Sigma Capsule", target = 1, reward = clout(3000, 360) },
} :: { QuestDef }

QuestConfig.byId = {} :: { [string]: QuestDef }
for _, def in QuestConfig.pool do
	QuestConfig.byId[def.id] = def
end
for _, def in QuestConfig.areaPool do
	QuestConfig.byId[def.id] = def
end

-- Same result for the same day on every server.
function QuestConfig.pickForDay(day: number): { QuestDef }
	local rng = Random.new(day * 7919 + 17)
	local order = {}
	for i = 1, #QuestConfig.pool do
		order[i] = i
	end
	for i = #order, 2, -1 do
		local j = rng:NextInteger(1, i)
		order[i], order[j] = order[j], order[i]
	end

	local picked: { QuestDef } = {}
	local usedKinds: { [string]: boolean } = {}
	local usedIds: { [string]: boolean } = {}
	-- First pass: one quest per kind; second pass fills if the pool is short on kinds.
	for pass = 1, 2 do
		for _, index in order do
			if #picked >= QuestConfig.PER_DAY then
				break
			end
			local def = QuestConfig.pool[index]
			if not usedIds[def.id] and (pass == 2 or not usedKinds[def.kind]) then
				table.insert(picked, def)
				usedIds[def.id] = true
				usedKinds[def.kind] = true
			end
		end
	end
	return picked
end

-- Kinds whose progress has to happen inside the quest's area. Other area
-- quests (capsule hatches) only use `zone` for unlock gating and the icon.
local ZONE_BOUND_KINDS = { task = true, zoneMog = true, visit = true }

-- Whether progress reported with `ctx` counts for `def` (kind checked by the caller).
function QuestConfig.matches(def: QuestDef, ctx: { [string]: any }?): boolean
	if def.zone and ZONE_BOUND_KINDS[def.kind] and (not ctx or ctx.zone ~= def.zone) then
		return false
	end
	if def.grade and (not ctx or ctx.grade ~= def.grade) then
		return false
	end
	if def.capsuleId and (not ctx or ctx.capsuleId ~= def.capsuleId) then
		return false
	end
	return true
end

local function shuffled(list: { QuestDef }, rng: Random): { QuestDef }
	local copy = table.clone(list)
	for i = #copy, 2, -1 do
		local j = rng:NextInteger(1, i)
		copy[i], copy[j] = copy[j], copy[i]
	end
	return copy
end

-- The day's area quests for a player with `unlocked` areas ({ [zoneId] =
-- true }; the hub always counts). One from the newest unlocked area (never
-- a plain "visit"), one from another unlocked area when there is one.
-- avoidCapsules: capsule ids the day's other quests already reward, so a
-- "hatch X" quest isn't finished just by claiming another quest.
-- Same result for the same day and the same set of unlocked areas.
function QuestConfig.pickAreaForDay(day: number, unlocked: { [string]: boolean }?, avoidCapsules: { [string]: boolean }?): { QuestDef }
	local zones: { string } = {}
	local stage = 0
	for index, zoneId in ZoneConfig.order do
		if zoneId == ZoneConfig.HUB or (unlocked and unlocked[zoneId]) then
			table.insert(zones, zoneId)
			stage += index * index
		end
	end
	local rng = Random.new(day * 6007 + stage * 101 + 3)

	local byZone: { [string]: { QuestDef } } = {}
	for _, def in QuestConfig.areaPool do
		local zoneId = def.zone or ZoneConfig.HUB
		if def.capsuleId and avoidCapsules and avoidCapsules[def.capsuleId] then
			continue
		end
		byZone[zoneId] = byZone[zoneId] or {}
		table.insert(byZone[zoneId], def)
	end

	local picked: { QuestDef } = {}
	local usedKeys: { [string]: boolean } = {}
	local function key(def: QuestDef): string
		return def.kind .. ":" .. (def.grade or "")
	end
	local function take(zoneId: string, allowVisit: boolean): boolean
		for _, def in shuffled(byZone[zoneId] or {}, rng) do
			-- Never pair a "hatch capsule X" quest with a quest that rewards
			-- capsule X: claiming one would complete the other for free.
			local clash = false
			for _, other in picked do
				local otherReward = other.reward and other.reward.capsuleId
				local myReward = def.reward and def.reward.capsuleId
				if (def.capsuleId and def.capsuleId == otherReward) or (other.capsuleId and other.capsuleId == myReward) then
					clash = true
				end
			end
			if (allowVisit or def.kind ~= "visit") and not usedKeys[key(def)] and not clash then
				table.insert(picked, def)
				usedKeys[key(def)] = true
				return true
			end
		end
		return false
	end

	local newest = zones[#zones]
	if not take(newest, false) then
		take(newest, true)
	end
	while #picked < QuestConfig.AREA_PER_DAY do
		-- Another unlocked area if there is one, else the same area again.
		local others = {}
		for _, zoneId in zones do
			if zoneId ~= newest then
				table.insert(others, zoneId)
			end
		end
		local zoneId = if #others > 0 then others[rng:NextInteger(1, #others)] else newest
		if not take(zoneId, true) and not take(newest, true) then
			break -- pool too small; fewer area quests is fine
		end
	end
	return picked
end

return QuestConfig
