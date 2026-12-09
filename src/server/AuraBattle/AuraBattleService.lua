-- MVP Aura Battle: a server-timed "stare-down" reaction duel.
-- Both players get a random delay then a synced "GO" signal; whoever's
-- client reports the faster reaction time wins. Equipped Auras with a
-- battleHitWindow effect shave time off a player's reported reaction,
-- so stats matter but raw reflexes can still win close duels.
--
-- This is deliberately the simplest version to build; an FNF-style
-- rhythm mode can slot in later behind the same RequestBattle/Result
-- remote pair.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local AuraCatalog = require(ReplicatedStorage.Shared.Config.AuraCatalog)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local BoostService = require(script.Parent.Parent.Currency.BoostService)

local AuraBattleService = {}

local MIN_DELAY = 1.5
local MAX_DELAY = 4.5
local REACTION_TIMEOUT = 2.0 -- seconds after GO before a non-response counts as a loss
local LOSS_DEBUFF_SECONDS = 120

local requestBattleRemote = Net.get("RequestBattle")
local battleGoRemote = Net.get("BattleGo")
local battleReactRemote = Net.get("BattleReact")
local battleResultRemote = Net.get("BattleResult")

local pendingInvites: { [number]: Player } = {} -- [targetUserId] = challenger
local activeBattles: { [number]: { opponent: number, awaiting: boolean } } = {}

local function getHitWindowBonus(data): number
	local bonus = 0
	for _, auraId in data.equipped do
		local def = AuraCatalog[auraId]
		if def and def.effect.stat == "battleHitWindow" then
			local rarity = RarityConfig[def.rarity]
			bonus += def.effect.baseValue * rarity.statMultiplier
		end
	end
	return bonus + BoostService.getBonus(data, "battleHitWindow")
end

local function applyLossDebuff(player: Player)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	data.decayUntil = os.time() + LOSS_DEBUFF_SECONDS
end

local function runDuel(playerA: Player, playerB: Player)
	local delay = MIN_DELAY + math.random() * (MAX_DELAY - MIN_DELAY)

	local reactions = {} -- [UserId] = clientReportedSeconds or nil

	local connections = {}
	local function cleanup()
		for _, conn in connections do
			conn:Disconnect()
		end
	end

	local goTime
	task.delay(delay, function()
		goTime = os.clock()
		battleGoRemote:FireClient(playerA)
		battleGoRemote:FireClient(playerB)
	end)

	local resolved = false
	local function finish()
		if resolved then
			return
		end
		resolved = true
		cleanup()

		local dataA = PlayerDataStore.get(playerA)
		local dataB = PlayerDataStore.get(playerB)

		local timeA = reactions[playerA.UserId]
		local timeB = reactions[playerB.UserId]

		if timeA then
			timeA = math.max(0, timeA - getHitWindowBonus(dataA))
		end
		if timeB then
			timeB = math.max(0, timeB - getHitWindowBonus(dataB))
		end

		local winner, loser
		if timeA and timeB then
			if timeA <= timeB then
				winner, loser = playerA, playerB
			else
				winner, loser = playerB, playerA
			end
		elseif timeA then
			winner, loser = playerA, playerB
		elseif timeB then
			winner, loser = playerB, playerA
		end

		if winner and loser then
			applyLossDebuff(loser)
			battleResultRemote:FireClient(playerA, winner.UserId, loser.UserId)
			battleResultRemote:FireClient(playerB, winner.UserId, loser.UserId)
		end

		activeBattles[playerA.UserId] = nil
		activeBattles[playerB.UserId] = nil
	end

	connections[1] = battleReactRemote.OnServerEvent:Connect(function(player, clientTime)
		if player ~= playerA and player ~= playerB then
			return
		end
		if not goTime or type(clientTime) ~= "number" then
			return
		end
		if reactions[player.UserId] then
			return -- already reacted
		end

		local serverElapsed = os.clock() - goTime
		if serverElapsed < 0 then
			return -- reacted before GO was even sent; ignore, don't reward false starts
		end

		reactions[player.UserId] = serverElapsed
		if reactions[playerA.UserId] and reactions[playerB.UserId] then
			finish()
		end
	end)

	task.delay(delay + REACTION_TIMEOUT, finish)
end

function AuraBattleService.requestBattle(challenger: Player, target: Player)
	if challenger == target then
		return false, "cannot battle yourself"
	end
	if activeBattles[challenger.UserId] or activeBattles[target.UserId] then
		return false, "already in a battle"
	end

	-- If the target already invited the challenger, this accepts and starts.
	if pendingInvites[challenger.UserId] == target then
		pendingInvites[challenger.UserId] = nil
		activeBattles[challenger.UserId] = { opponent = target.UserId, awaiting = false }
		activeBattles[target.UserId] = { opponent = challenger.UserId, awaiting = false }
		runDuel(challenger, target)
		return true, "battle started"
	end

	pendingInvites[target.UserId] = challenger
	return true, "invite sent"
end

requestBattleRemote.OnServerEvent:Connect(function(player, targetUserId)
	if type(targetUserId) ~= "number" then
		return
	end
	local target = game:GetService("Players"):GetPlayerByUserId(targetUserId)
	if not target then
		return
	end
	AuraBattleService.requestBattle(player, target)
end)

return AuraBattleService
