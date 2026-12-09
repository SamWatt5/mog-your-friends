-- FNF-style rhythm Aura Battle: a ranked alternative to the stare-down
-- duel in AuraBattleService. Both players get the same note chart and
-- race to hit each note closest to its expected time; total accuracy
-- score decides the winner. Reuses the stare-down's loss-debuff and the
-- same battleHitWindow Aura stat (it widens the per-note hit window
-- instead of discounting a single reaction time).
--
-- Chart sync caveat: "t=0" is each client's own receipt of RhythmGo, so
-- this inherits normal network-latency skew same as the stare-down does.
-- Fine for a casual mode; a truly fair ranked mode would need clock sync.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Net = require(ReplicatedStorage.Shared.Net)
local AuraUtil = require(ReplicatedStorage.Shared.AuraUtil)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local BoostService = require(script.Parent.Parent.Currency.BoostService)
local BattleRewards = require(script.Parent.BattleRewards)

local RhythmBattleService = {}

local NOTE_COUNT = 12
local MIN_GAP = 0.45
local MAX_GAP = 1.1
local LEAD_IN = 2.0 -- seconds between RhythmGo and the first note
local BASE_HIT_WINDOW = 0.15 -- seconds; perfect-ish hits need to land inside this
local MAX_NOTE_SCORE = 100
local POST_CHART_GRACE = 1.5
local LOSS_DEBUFF_SECONDS = 120

local requestRhythmBattleRemote = Net.get("RequestRhythmBattle")
local rhythmChartRemote = Net.get("RhythmChart")
local rhythmGoRemote = Net.get("RhythmGo")
local rhythmHitRemote = Net.get("RhythmHit")
local rhythmResultRemote = Net.get("RhythmBattleResult")
local battleInviteRemote = Net.get("BattleInvite")

local pendingInvites: { [number]: Player } = {}
local activeBattles: { [number]: boolean } = {}

local function generateChart(): { number }
	local chart = {}
	local t = LEAD_IN
	for i = 1, NOTE_COUNT do
		chart[i] = t
		t += MIN_GAP + math.random() * (MAX_GAP - MIN_GAP)
	end
	return chart
end

local function getHitWindowBonus(data): number
	return AuraUtil.sumStat(data.equipped, "battleHitWindow") + BoostService.getBonus(data, "battleHitWindow")
end

local function applyLossDebuff(player: Player)
	local data = PlayerDataStore.get(player)
	if data then
		data.decayUntil = os.time() + LOSS_DEBUFF_SECONDS
	end
end

local function runRhythmDuel(playerA: Player, playerB: Player)
	local chart = generateChart()
	local chartEnd = chart[#chart]

	local dataA, dataB = PlayerDataStore.get(playerA), PlayerDataStore.get(playerB)
	local windowA = BASE_HIT_WINDOW + getHitWindowBonus(dataA)
	local windowB = BASE_HIT_WINDOW + getHitWindowBonus(dataB)

	local hitNotes = { [playerA.UserId] = {}, [playerB.UserId] = {} } -- [UserId][noteIndex] = true
	local scores = { [playerA.UserId] = 0, [playerB.UserId] = 0 }

	rhythmChartRemote:FireClient(playerA, chart)
	rhythmChartRemote:FireClient(playerB, chart)

	local goClock
	task.delay(0.3, function()
		goClock = os.clock()
		rhythmGoRemote:FireClient(playerA)
		rhythmGoRemote:FireClient(playerB)
	end)

	local connections = {}
	local function cleanup()
		for _, conn in connections do
			conn:Disconnect()
		end
	end

	local function handleHit(player: Player, elapsed: number)
		local window = (player == playerA) and windowA or windowB
		local hits = hitNotes[player.UserId]

		-- Find the closest unclaimed note to this hit.
		local bestIndex, bestOffset = nil, math.huge
		for i, noteTime in chart do
			if not hits[i] then
				local offset = math.abs(elapsed - noteTime)
				if offset < bestOffset then
					bestOffset, bestIndex = offset, i
				end
			end
		end

		if bestIndex and bestOffset <= window then
			hits[bestIndex] = true
			local accuracy = 1 - (bestOffset / window)
			scores[player.UserId] += MAX_NOTE_SCORE * accuracy
		end
	end

	connections[1] = rhythmHitRemote.OnServerEvent:Connect(function(player, clientElapsed)
		if (player ~= playerA and player ~= playerB) or not goClock then
			return
		end
		if type(clientElapsed) ~= "number" then
			return
		end
		local serverElapsed = os.clock() - goClock
		if serverElapsed < 0 or serverElapsed > chartEnd + POST_CHART_GRACE then
			return
		end
		handleHit(player, serverElapsed)
	end)

	task.delay(chartEnd + POST_CHART_GRACE, function()
		cleanup()

		local scoreA, scoreB = scores[playerA.UserId], scores[playerB.UserId]
		local winner, loser
		if scoreA > scoreB then
			winner, loser = playerA, playerB
		elseif scoreB > scoreA then
			winner, loser = playerB, playerA
		end

		local stolen = 0
		if winner and loser then
			applyLossDebuff(loser)
			stolen = BattleRewards.settle(winner, loser)
		end

		-- Each client gets its own score first, so "You x - y Them" reads right.
		rhythmResultRemote:FireClient(playerA, scoreA, scoreB, winner and winner.UserId or nil, stolen)
		rhythmResultRemote:FireClient(playerB, scoreB, scoreA, winner and winner.UserId or nil, stolen)

		activeBattles[playerA.UserId] = nil
		activeBattles[playerB.UserId] = nil
	end)
end

requestRhythmBattleRemote.OnServerEvent:Connect(function(player, targetUserId)
	if type(targetUserId) ~= "number" then
		return
	end
	local target = Players:GetPlayerByUserId(targetUserId)
	if not target or target == player then
		return
	end
	if activeBattles[player.UserId] or activeBattles[target.UserId] then
		return
	end

	if pendingInvites[player.UserId] == target then
		pendingInvites[player.UserId] = nil
		activeBattles[player.UserId] = true
		activeBattles[target.UserId] = true
		runRhythmDuel(player, target)
		return
	end

	pendingInvites[target.UserId] = player
	battleInviteRemote:FireClient(target, player.UserId, "rhythm")
end)

return RhythmBattleService
