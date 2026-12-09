-- Daily quests: QuestConfig.PER_DAY are picked from `pool` each UTC day,
-- deterministically from the day number (everyone on every server gets
-- the same three, so players can compare notes). Picks prefer distinct
-- kinds so a day never has two battle quests.
--
-- kinds (tracked by QuestService.track from existing services):
--   task      - grind task completed (MogScoreService)
--   capsule   - Aura hatched from any capsule (AuraGachaService)
--   epicHatch - Epic-or-rarer Aura hatched (AuraGachaService)
--   clout     - Clout earned (CurrencyService.addClout, positive amounts)
--   battleWin - battle won, either mode (BattleRewards.settle)
--
-- target: flat goal. incomeSeconds (optional): goal becomes
-- max(target, that many seconds of the player's income), fixed when the
-- day's quests are assigned. "{n}" in text is replaced with the goal.
-- Rewards use the same shape as RewardConfig (clout or capsule).
--
-- Iterate `pool`, never the module table itself.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RewardConfig = require(ReplicatedStorage.Shared.Config.RewardConfig)

export type QuestDef = {
	id: string,
	kind: "task" | "capsule" | "epicHatch" | "clout" | "battleWin",
	text: string,
	target: number,
	incomeSeconds: number?,
	reward: RewardConfig.Reward,
}

local QuestConfig = {}

QuestConfig.PER_DAY = 3

QuestConfig.pool = {
	{
		id = "tasks_10",
		kind = "task",
		text = "Complete {n} grind tasks",
		target = 10,
		reward = { kind = "clout", amount = 300, incomeSeconds = 120, label = "Clout" },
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
		reward = { kind = "clout", amount = 400, incomeSeconds = 180, label = "Clout" },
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
		reward = { kind = "clout", amount = 500, incomeSeconds = 180, label = "Clout" },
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
		reward = { kind = "clout", amount = 1000, incomeSeconds = 300, label = "Clout" },
	},
	{
		id = "battle_1",
		kind = "battleWin",
		text = "Win a battle",
		target = 1,
		reward = { kind = "clout", amount = 800, incomeSeconds = 240, label = "Clout" },
	},
	{
		id = "battle_3",
		kind = "battleWin",
		text = "Win {n} battles",
		target = 3,
		reward = { kind = "capsule", capsuleId = "Sigma", label = "Sigma Capsule" },
	},
} :: { QuestDef }

QuestConfig.byId = {} :: { [string]: QuestDef }
for _, def in QuestConfig.pool do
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

return QuestConfig
