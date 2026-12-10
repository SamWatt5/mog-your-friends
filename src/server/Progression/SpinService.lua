-- Daily Spin Wheel. One free spin per 24h (data.lastFreeSpin) plus banked
-- extra spins (data.spins) earned from playtime, codes, gifts and Index
-- milestones. The server picks the segment and tells the client which
-- index to land on; the prize is paid when the wheel stops
-- (SpinConfig.SPIN_SECONDS). data.pendingSpin persists an unpaid result so
-- leaving mid-spin never loses it (paid on next join).
--
-- Remotes:
--   client RequestSpinState()            -> server SpinState(state)
--   client Spin()                        -> server SpinResult(index) | SpinResult(false, reason)
--   server SpinGranted(index, summary)   when the prize is actually paid
-- state = { spins, freeReady, nextFreeAt (os.time), playtimeSpinAt (os.time) }

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local SpinConfig = require(ReplicatedStorage.Shared.Config.SpinConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local AnnouncementService = require(script.Parent.Parent.Social.AnnouncementService)
local RewardGrant = require(script.Parent.RewardGrant)

local SpinService = {}

local requestStateRemote = Net.get("RequestSpinState")
local stateRemote = Net.get("SpinState")
local spinRemote = Net.get("Spin")
local resultRemote = Net.get("SpinResult")
local grantedRemote = Net.get("SpinGranted")

local rng = Random.new()
local spinning: { [Player]: boolean } = {}
local playtimeAccrued: { [Player]: number } = {} -- seconds toward the next playtime spin
local lastTick: { [Player]: number } = {}

local function freeReady(data): boolean
	return os.time() - (data.lastFreeSpin or 0) >= SpinConfig.FREE_COOLDOWN
end

function SpinService.sendState(player: Player)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	local accrued = playtimeAccrued[player] or 0
	stateRemote:FireClient(player, {
		spins = data.spins or 0,
		freeReady = freeReady(data),
		nextFreeAt = (data.lastFreeSpin or 0) + SpinConfig.FREE_COOLDOWN,
		playtimeSpinAt = os.time() + math.max(0, SpinConfig.PLAYTIME_SPIN_SECONDS - accrued),
		spinning = spinning[player] == true,
	})
end

-- Banks extra spins (capped). Used by codes, gifts, milestones, quests.
function SpinService.addSpins(player: Player, n: number)
	local data = PlayerDataStore.get(player)
	if not data or type(n) ~= "number" or n ~= n then
		return
	end
	data.spins = math.clamp((data.spins or 0) + math.floor(n), 0, SpinConfig.MAX_BANKED_SPINS)
	SpinService.sendState(player)
end

-- Can the player spin right now? (free or banked)
function SpinService.canSpin(player: Player): boolean
	local data = PlayerDataStore.get(player)
	return data ~= nil and not spinning[player] and (freeReady(data) or (data.spins or 0) > 0)
end

local function pickSegment(): number
	local roll = rng:NextNumber() * SpinConfig.totalWeight()
	local cumulative = 0
	for index, segment in SpinConfig.segments do
		cumulative += segment.weight
		if roll < cumulative then
			return index
		end
	end
	return #SpinConfig.segments
end

-- Pays a persisted pending result. Returns the summary text.
local function settle(player: Player, index: number): string?
	local data = PlayerDataStore.get(player)
	if not data or data.pendingSpin ~= index then
		return nil
	end
	data.pendingSpin = 0
	local segment = SpinConfig.segments[index]
	if not segment then
		return nil
	end
	local summary = RewardGrant.grant(player, segment.reward)
	if segment.mega then
		AnnouncementService.announce(("%s hit the MEGA prize on the Spin Wheel!"):format(player.DisplayName), segment.color)
	end
	return summary
end

-- forcedIndex is for the dev command only.
function SpinService.spin(player: Player, forcedIndex: number?): (boolean, string?)
	local data = PlayerDataStore.get(player)
	if not data then
		return false, "loading"
	end
	if spinning[player] or (data.pendingSpin or 0) ~= 0 then
		return false, "busy"
	end
	if freeReady(data) then
		data.lastFreeSpin = os.time()
	elseif (data.spins or 0) > 0 then
		data.spins -= 1
	else
		return false, "noSpins"
	end

	local index = forcedIndex or pickSegment()
	data.pendingSpin = index
	spinning[player] = true
	resultRemote:FireClient(player, index)
	SpinService.sendState(player)

	task.delay(SpinConfig.SPIN_SECONDS, function()
		spinning[player] = nil
		if player.Parent ~= Players then
			return -- pendingSpin is saved; paid on next join
		end
		local summary = settle(player, index)
		if summary then
			grantedRemote:FireClient(player, index, summary)
		end
		SpinService.sendState(player)
	end)
	return true
end

spinRemote.OnServerEvent:Connect(function(player)
	local ok, reason = SpinService.spin(player)
	if not ok then
		resultRemote:FireClient(player, false, reason)
	end
end)

requestStateRemote.OnServerEvent:Connect(SpinService.sendState)

PlayerDataStore.onLoaded(function(player, data)
	playtimeAccrued[player] = 0
	lastTick[player] = os.clock()
	-- A spin that was still animating when they left last time.
	local pending = data.pendingSpin or 0
	if pending ~= 0 and not spinning[player] then
		local summary = settle(player, pending)
		if summary then
			AnnouncementService.notify(player, "Spin Wheel prize from last time: " .. summary, "reward")
		end
	end
	SpinService.sendState(player)
end)

Players.PlayerRemoving:Connect(function(player)
	spinning[player] = nil
	playtimeAccrued[player] = nil
	lastTick[player] = nil
end)

-- Playtime spins: +1 every PLAYTIME_SPIN_SECONDS online.
task.spawn(function()
	while true do
		task.wait(10)
		local now = os.clock()
		for player, accrued in playtimeAccrued do
			local data = PlayerDataStore.get(player)
			if data and player.Parent == Players then
				accrued += now - (lastTick[player] or now)
				lastTick[player] = now
				if accrued >= SpinConfig.PLAYTIME_SPIN_SECONDS then
					accrued -= SpinConfig.PLAYTIME_SPIN_SECONDS
					playtimeAccrued[player] = accrued
					if (data.spins or 0) < SpinConfig.MAX_BANKED_SPINS then
						SpinService.addSpins(player, 1)
						AnnouncementService.notify(player, "+1 Spin for playing! Open the Spin Wheel 🎡", "reward")
					end
				else
					playtimeAccrued[player] = accrued
				end
			end
		end
	end
end)

return SpinService
