-- "Mog Check": walk up to someone, hit the prompt, and both of you get a
-- dramatic stare-down cutscene that reveals whose Mog Score is higher.
-- Nothing is stolen (battles do that); the winner gets a little Clout,
-- the loser gets a giant "MOGGED 🗿" stamp over their head that everyone
-- nearby sees, and lopsided results are announced server-wide.
--
-- Protocol:
--   client  MogCheckRequest(targetUserId)         prompt triggered (client-side prompt)
--   server  MogCheckInvite(fromUserId, seconds)   -> target: Accept/Decline toast
--   client  MogCheckRespond(fromUserId, accepted) target's answer
--   server  MogCheckStart(otherUserId, myScore, theirScore, result, seconds)
--                                                 -> both; result "win" | "lose" | "tie"
--   server  MogCheckStamp(loserUserId, winnerUserId, seconds)
--                                                 -> everyone (world billboard; MaxDistance = "nearby")
-- Opting out = declining (or ignoring it for INVITE_SECONDS).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Format)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local AnnouncementService = require(script.Parent.AnnouncementService)
local CurrencyService = require(script.Parent.Parent.Currency.CurrencyService)
local IncomeService = require(script.Parent.Parent.Farming.IncomeService)
local QuestService = require(script.Parent.Parent.Progression.QuestService)
local Analytics = require(script.Parent.Parent.Analytics.Analytics)

local MogCheckService = {}

local INVITE_SECONDS = 8
local CUTSCENE_SECONDS = 3.6 -- client cutscene length
local STAMP_AT = 2.5 -- seconds into the cutscene when the stamp lands
local STAMP_SECONDS = 8
local PAIR_COOLDOWN = 30
local REQUEST_COOLDOWN = 2 -- per requester, against prompt spam
local REQUEST_DISTANCE = 18 -- prompt is 12 studs; slack for latency
local START_DISTANCE = 40 -- target may have drifted while reading the toast
local REWARD_PAIR_COOLDOWN = 300 -- Clout only once per pair per 5 min (alt-farming guard)
local REWARD_MIN_CLOUT = 25
local REWARD_INCOME_SECONDS = 10
local ANNOUNCE_MIN_WINNER = 1000
local ANNOUNCE_RATIO = 5

local requestRemote = Net.get("MogCheckRequest")
local inviteRemote = Net.get("MogCheckInvite")
local respondRemote = Net.get("MogCheckRespond")
local startRemote = Net.get("MogCheckStart")
local stampRemote = Net.get("MogCheckStamp")

type Pending = { from: Player, expiresAt: number }

local pending: { [Player]: Pending } = {} -- keyed by target
local busyUntil: { [Player]: number } = {}
local pairLast: { [string]: number } = {}
local pairRewarded: { [string]: number } = {}
local lastRequest: { [Player]: number } = {}

local function pairKey(a: Player, b: Player): string
	local x, y = a.UserId, b.UserId
	if x > y then
		x, y = y, x
	end
	return x .. ":" .. y
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function distance(a: Player, b: Player): number
	local ra, rb = rootOf(a), rootOf(b)
	if not ra or not rb then
		return math.huge
	end
	return (ra.Position - rb.Position).Magnitude
end

local function isBusy(player: Player): boolean
	return (busyUntil[player] or 0) > os.clock()
end

local function pairCooldownLeft(a: Player, b: Player): number
	local last = pairLast[pairKey(a, b)]
	return if last then math.max(0, PAIR_COOLDOWN - (os.clock() - last)) else 0
end

local function scoreOf(player: Player): number
	local data = PlayerDataStore.get(player)
	return data and math.floor(data.mogScore) or 0
end

local function reward(winner: Player, loser: Player)
	local key = pairKey(winner, loser)
	local last = pairRewarded[key]
	if last and os.clock() - last < REWARD_PAIR_COOLDOWN then
		return
	end
	local data = PlayerDataStore.get(winner)
	if not data then
		return
	end
	pairRewarded[key] = os.clock()
	local amount = IncomeService.scaledClout(data, REWARD_MIN_CLOUT, REWARD_INCOME_SECONDS)
	CurrencyService.addClout(winner, amount)
	Analytics.cloutSource(winner, amount, Enum.AnalyticsEconomyTransactionType.Gameplay.Name, "MogCheckWin")
	AnnouncementService.notify(winner, ("🗿 You mogged %s! +%s Clout"):format(loser.DisplayName, Format.abbreviate(amount)), "success")
end

-- Runs the check right now (no invite, no distance check). Used after an
-- accepted invite and by the `mogcheck <name>` dev command.
function MogCheckService.start(initiator: Player, target: Player): boolean
	if initiator == target or initiator.Parent ~= Players or target.Parent ~= Players then
		return false
	end
	if not PlayerDataStore.get(initiator) or not PlayerDataStore.get(target) then
		return false
	end

	local now = os.clock()
	busyUntil[initiator] = now + CUTSCENE_SECONDS + 0.5
	busyUntil[target] = now + CUTSCENE_SECONDS + 0.5
	pairLast[pairKey(initiator, target)] = now

	local a, b = scoreOf(initiator), scoreOf(target)
	local resultA = if a > b then "win" elseif a < b then "lose" else "tie"
	local resultB = if resultA == "win" then "lose" elseif resultA == "lose" then "win" else "tie"

	startRemote:FireClient(initiator, target.UserId, a, b, resultA, CUTSCENE_SECONDS)
	startRemote:FireClient(target, initiator.UserId, b, a, resultB, CUTSCENE_SECONDS)

	QuestService.track(initiator, "mogCheck", 1)
	QuestService.track(target, "mogCheck", 1)
	Analytics.mogCheck(initiator, if resultA == "win" then "Win" elseif resultA == "lose" then "Lose" else "Tie", a - b)

	task.delay(STAMP_AT, function()
		if resultA == "tie" then
			return
		end
		local winner = if resultA == "win" then initiator else target
		local loser = if resultA == "win" then target else initiator
		local winnerScore, loserScore = math.max(a, b), math.min(a, b)

		-- A leaver forfeits the stamp, but the one who stayed still sees their cutscene end normally.
		if loser.Parent == Players then
			stampRemote:FireAllClients(loser.UserId, winner.UserId, STAMP_SECONDS)
		end
		if winner.Parent == Players then
			reward(winner, loser)
		end
		if winnerScore >= ANNOUNCE_MIN_WINNER and winnerScore >= math.max(loserScore, 1) * ANNOUNCE_RATIO then
			AnnouncementService.announce(
				("🗿 %s MOG CHECKED %s and it wasn't even close (%s vs %s)"):format(
					winner.DisplayName,
					loser.DisplayName,
					Format.abbreviate(winnerScore),
					Format.abbreviate(loserScore)
				),
				Color3.fromRGB(255, 92, 104)
			)
		end
	end)
	return true
end

requestRemote.OnServerEvent:Connect(function(player, targetUserId)
	if type(targetUserId) ~= "number" or targetUserId ~= targetUserId then
		return
	end
	local now = os.clock()
	if now - (lastRequest[player] or 0) < REQUEST_COOLDOWN then
		return
	end
	lastRequest[player] = now

	local target = Players:GetPlayerByUserId(targetUserId)
	if not target or target == player or not PlayerDataStore.get(player) or not PlayerDataStore.get(target) then
		return
	end
	if distance(player, target) > REQUEST_DISTANCE then
		AnnouncementService.notify(player, "Get closer to Mog Check them!", "error")
		return
	end
	if isBusy(player) or isBusy(target) then
		AnnouncementService.notify(player, "They're mid-stare-down. Wait a sec.", "error")
		return
	end
	local left = pairCooldownLeft(player, target)
	if left > 0 then
		AnnouncementService.notify(player, ("You just checked %s. Try again in %ds."):format(target.DisplayName, math.ceil(left)), "error")
		return
	end
	local existing = pending[target]
	if existing and existing.expiresAt > now then
		AnnouncementService.notify(player, ("%s already has a Mog Check waiting."):format(target.DisplayName), "error")
		return
	end

	pending[target] = { from = player, expiresAt = now + INVITE_SECONDS }
	inviteRemote:FireClient(target, player.UserId, INVITE_SECONDS)
	AnnouncementService.notify(player, ("🗿 Mog Check sent to %s..."):format(target.DisplayName), "info")

	task.delay(INVITE_SECONDS + 0.5, function()
		local still = pending[target]
		if still and still.from == player and still.expiresAt <= os.clock() then
			pending[target] = nil
			if player.Parent == Players then
				AnnouncementService.notify(player, ("%s ghosted your Mog Check 👻"):format(target.DisplayName), "error")
			end
		end
	end)
end)

respondRemote.OnServerEvent:Connect(function(target, fromUserId, accepted)
	if type(fromUserId) ~= "number" or type(accepted) ~= "boolean" then
		return
	end
	local invite = pending[target]
	if not invite or invite.from.UserId ~= fromUserId then
		return
	end
	pending[target] = nil
	local initiator = invite.from
	if initiator.Parent ~= Players then
		return
	end
	if invite.expiresAt + 1 < os.clock() then -- 1s grace for latency
		return
	end
	if not accepted then
		AnnouncementService.notify(initiator, ("%s declined. Scared? 😭"):format(target.DisplayName), "error")
		return
	end
	if isBusy(initiator) or isBusy(target) or pairCooldownLeft(initiator, target) > 0 then
		return
	end
	if distance(initiator, target) > START_DISTANCE then
		AnnouncementService.notify(initiator, ("%s walked off. Too far to Mog Check."):format(target.DisplayName), "error")
		AnnouncementService.notify(target, ("%s is too far away now."):format(initiator.DisplayName), "error")
		return
	end
	MogCheckService.start(initiator, target)
end)

Players.PlayerRemoving:Connect(function(player)
	pending[player] = nil
	busyUntil[player] = nil
	lastRequest[player] = nil
	for target, invite in pending do
		if invite.from == player then
			pending[target] = nil
		end
	end
end)

return MogCheckService
