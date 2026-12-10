-- First-session onboarding: four guided steps, saved in data.tutorialStep
--   1..#STEPS  current step   ·   DONE (#STEPS + 1) finished   ·   0 skipped
-- Each step pays a little Clout and a toast. The client (client/Tutorial)
-- draws the arrows/highlights; the server decides when a step is done.
--
-- Hook-free: instead of edits in other services, this listens to the same
-- client remotes they do (CompleteTask, OpenCapsule, ToggleEquip, EquipBest,
-- ClaimQuest) and, a moment later, checks the saved data to see whether
-- the action actually went through (cooldown stamped, capsule opened...).
-- So a rejected request can never complete a step.
--
-- Remotes:
--   server TutorialState({ step, total, done, skipped, completed? })
--   client TutorialAction("request" | "skip" | "questsOpened")

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Format)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local CurrencyService = require(script.Parent.Parent.Currency.CurrencyService)
local InventoryService = require(script.Parent.Parent.AuraGacha.InventoryService)
local AnnouncementService = require(script.Parent.Parent.Social.AnnouncementService)
local Analytics = require(script.Parent.Parent.Analytics.Analytics)

local TutorialService = {}

-- Text lives on the client (client/Tutorial); ids must match its STEP_INFO.
local STEPS = {
	{ id = "grind", reward = 50 },
	{ id = "capsule", reward = 75 },
	{ id = "equip", reward = 100 },
	{ id = "quests", reward = 150 },
}
local DONE = #STEPS + 1
local SKIPPED = 0
local CHECK_DELAY = 0.3 -- let the owning service's handler run first
local ACTION_COOLDOWN = 0.25

TutorialService.STEPS = STEPS
TutorialService.DONE = DONE

local stateRemote = Net.get("TutorialState")
local actionRemote = Net.get("TutorialAction")

type Progress = {
	stepStartedAt: number, -- os.time() when the current step became active
	capsuleBaseline: number,
	equipAction: boolean,
	questsOpened: boolean,
}

local progress: { [Player]: Progress } = {}
local lastAction: { [Player]: number } = {}

local function isActive(step: any): boolean
	return type(step) == "number" and step >= 1 and step <= #STEPS
end

local function beginStep(player: Player, data)
	progress[player] = {
		stepStartedAt = os.time(),
		capsuleBaseline = data.capsulesOpened or 0,
		equipAction = false,
		questsOpened = false,
	}
end

function TutorialService.sendState(player: Player, completedId: string?, rewardText: string?)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	local step = data.tutorialStep
	stateRemote:FireClient(player, {
		step = if isActive(step) then step else 0,
		stepId = if isActive(step) then STEPS[step].id else nil,
		total = #STEPS,
		done = step == DONE,
		skipped = step == SKIPPED,
		completed = completedId,
		rewardText = rewardText,
	})
end

local function stepDone(player: Player, data, p: Progress): boolean
	local id = STEPS[data.tutorialStep].id
	if id == "grind" then
		for _, stampedAt in data.taskCooldowns do
			if type(stampedAt) == "number" and stampedAt >= p.stepStartedAt - 1 then
				return true
			end
		end
		return false
	elseif id == "capsule" then
		return (data.capsulesOpened or 0) > p.capsuleBaseline
	elseif id == "equip" then
		return p.equipAction and #data.equipped > 0
	elseif id == "quests" then
		return p.questsOpened
	end
	return false
end

local function complete(player: Player, data)
	local index = data.tutorialStep
	local def = STEPS[index]
	data.tutorialStep = index + 1
	CurrencyService.addClout(player, def.reward)
	Analytics.cloutSource(player, def.reward, Enum.AnalyticsEconomyTransactionType.Onboarding.Name, "Tutorial_" .. def.id)
	Analytics.onboardingStep(player, index + 1) -- funnel step 1 is "Player Joined"
	if data.tutorialStep == DONE then
		progress[player] = nil
		AnnouncementService.notify(player, "🎓 Tutorial complete! Now go mog everyone.", "success")
	else
		beginStep(player, data)
	end
	TutorialService.sendState(player, def.id, ("+%s Clout"):format(Format.abbreviate(def.reward)))
end

function TutorialService.evaluate(player: Player)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	-- Loop: one action can finish more than one step only if both checks really pass.
	for _ = 1, #STEPS do
		local p = progress[player]
		if not p or not isActive(data.tutorialStep) or not stepDone(player, data, p) then
			return
		end
		complete(player, data)
	end
end

local function evaluateSoon(player: Player)
	task.delay(CHECK_DELAY, TutorialService.evaluate, player)
end

-- Dev: restart from step 1.
function TutorialService.reset(player: Player)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	data.tutorialStep = 1
	beginStep(player, data)
	TutorialService.sendState(player)
end

PlayerDataStore.onLoaded(function(player, data)
	if type(data.tutorialStep) ~= "number" then
		data.tutorialStep = 1
	end
	-- Veterans from before the tutorial existed reconcile in at step 1; don't make them do it.
	if data.tutorialStep == 1 and ((data.capsulesOpened or 0) > 0 or (data.ascensions or 0) > 0 or (data.mogScore or 0) >= 100) then
		data.tutorialStep = DONE
	end
	if isActive(data.tutorialStep) then
		beginStep(player, data)
		if data.tutorialStep == 1 then
			Analytics.onboardingStep(player, 1)
		end
	end
	TutorialService.sendState(player)
end)

-- Same remotes the owning services handle; the data check decides.
for _, name in { "CompleteTask", "OpenCapsule", "ClaimQuest" } do
	Net.get(name).OnServerEvent:Connect(function(player)
		if progress[player] then
			if name == "ClaimQuest" then
				progress[player].questsOpened = true
			end
			evaluateSoon(player)
		end
	end)
end

for _, name in { "ToggleEquip", "EquipBest" } do
	Net.get(name).OnServerEvent:Connect(function(player, _itemId, mode)
		local p = progress[player]
		if p and (name == "EquipBest" or mode ~= "unequip") then
			p.equipAction = true
			evaluateSoon(player)
		end
	end)
end

-- Capsules also come from rewards/quests/codes; their auto-equip fires this.
InventoryService.onEquippedChanged(function(player)
	if progress[player] then
		evaluateSoon(player)
	end
end)

actionRemote.OnServerEvent:Connect(function(player, action)
	if type(action) ~= "string" then
		return
	end
	local now = os.clock()
	if now - (lastAction[player] or 0) < ACTION_COOLDOWN then
		return
	end
	lastAction[player] = now

	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	if action == "request" then
		TutorialService.sendState(player)
	elseif action == "skip" then
		if isActive(data.tutorialStep) then
			Analytics.custom(player, "TutorialSkipped", data.tutorialStep)
			data.tutorialStep = SKIPPED
			progress[player] = nil
			TutorialService.sendState(player)
		end
	elseif action == "questsOpened" then
		local p = progress[player]
		if p and isActive(data.tutorialStep) and STEPS[data.tutorialStep].id == "quests" then
			p.questsOpened = true
			TutorialService.evaluate(player)
		end
	end
end)

Players.PlayerRemoving:Connect(function(player)
	progress[player] = nil
	lastAction[player] = nil
end)

return TutorialService
