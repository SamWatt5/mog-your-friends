-- Server authority for the zones in Shared.Config.ZoneConfig.
--
--   * unlocks: a zone opens when the player's Mog tier reaches its
--     requiredTier (or they've ascended); it's then saved in
--     data.unlockedZones so Ascending doesn't lock it again
--   * ZoneUnlocks remote: client FireServer() = "send me my unlocks";
--     server FireClient(player, { [zoneId] = true }) on load / on change.
--     The client uses it to make the gate barriers non-collidable locally
--     (client/World/ZoneClient); the barrier is CanCollide for everyone else.
--   * gates: walking into an open gate's portal teleports into the zone
--   * trespass: anyone standing in a zone they haven't unlocked (noclip,
--     flinging, walking across the void) is sent back to the plaza
--   * ZoneTeleport remote (teleport pads): FireServer(zoneId); must be near
--     a pad for that zone, zone unlocked, short cooldown
--   * getTaskMultiplier(player, taskId): the zone multiplier for a task
--     completed at a zone station (see MogScoreService integration)
--
-- WorldBuilder registers gate/pad/station positions as it builds them.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local ZoneConfig = require(ReplicatedStorage.Shared.Config.ZoneConfig)
local TierConfig = require(ReplicatedStorage.Shared.Config.TierConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)

local ZoneService = {}

local POLL_INTERVAL = 0.2
local UNLOCK_CHECK_INTERVAL = 1
local PAD_RANGE = 16
local TELEPORT_COOLDOWN = 1.5
local PAD_REQUEST_COOLDOWN = 1

-- Gate portal trigger box, in the gate's object space (gate CFrame sits on
-- the ground at the gate's centre, LookVector toward the plaza).
local PORTAL_HALF_WIDTH = 8
local PORTAL_MIN_Y, PORTAL_MAX_Y = -2, 20
local PORTAL_MIN_Z, PORTAL_MAX_Z = -1.5, 5

local zoneUnlocksRemote = Net.get("ZoneUnlocks")
local zoneTeleportRemote = Net.get("ZoneTeleport")
local zoneTeleportedRemote = Net.get("ZoneTeleported")

type Gate = { zoneId: string, cframe: CFrame, returnCFrame: CFrame }
type Pad = { target: string, position: Vector3 }

local gates: { Gate } = {}
local pads: { Pad } = {}
local stations: { [string]: { [string]: Vector3 } } = {} -- [zoneId][taskId] = position
local arrivals: { [string]: CFrame } = {} -- [zoneId] = where a teleport lands
local lastSent: { [Player]: { [string]: boolean } } = {}
local lastTeleport: { [Player]: number } = {}
local inFlight: { [Player]: boolean } = {}
local lastPadRequest: { [Player]: number } = {}

local function lazyAnnouncement()
	local ok, service = pcall(require, script.Parent.Parent.Social.AnnouncementService)
	return ok and service or nil
end

-- Registration (WorldBuilder) ----------------------------------------------

function ZoneService.registerGate(zoneId: string, cframe: CFrame, returnCFrame: CFrame)
	table.insert(gates, { zoneId = zoneId, cframe = cframe, returnCFrame = returnCFrame })
end

function ZoneService.registerPad(target: string, position: Vector3)
	table.insert(pads, { target = target, position = position })
end

function ZoneService.registerStation(zoneId: string, taskId: string, position: Vector3)
	stations[zoneId] = stations[zoneId] or {}
	stations[zoneId][taskId] = position
end

function ZoneService.registerArrival(zoneId: string, cframe: CFrame)
	arrivals[zoneId] = cframe
end

function ZoneService.reset()
	table.clear(gates)
	table.clear(pads)
	table.clear(stations)
	table.clear(arrivals)
end

-- Unlocks -------------------------------------------------------------------

function ZoneService.isUnlocked(player: Player, zoneId: string): boolean
	local zone = ZoneConfig.get(zoneId)
	if not zone then
		return false
	end
	if zone.id == ZoneConfig.HUB or not zone.requiredTier then
		return true
	end
	local data = PlayerDataStore.get(player)
	if not data then
		return false
	end
	if type(data.unlockedZones) == "table" and data.unlockedZones[zone.id] then
		return true
	end
	if (data.ascensions or 0) > 0 then
		return true
	end
	return TierConfig.getTierIndex(data.mogScore or 0) >= ZoneConfig.requiredTierIndex(zone)
end

function ZoneService.getUnlocks(player: Player): { [string]: boolean }
	local unlocks = {}
	for _, id in ZoneConfig.order do
		if ZoneService.isUnlocked(player, id) then
			unlocks[id] = true
		end
	end
	return unlocks
end

local function sendUnlocks(player: Player, unlocks: { [string]: boolean })
	lastSent[player] = unlocks
	zoneUnlocksRemote:FireClient(player, unlocks)
end

-- Persists newly reached zones and tells the client; celebrates new ones.
local function refreshUnlocks(player: Player, announceNew: boolean)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	if type(data.unlockedZones) ~= "table" then
		data.unlockedZones = {}
	end
	local unlocks = ZoneService.getUnlocks(player)
	local previous = lastSent[player]
	local changed = previous == nil
	for id in unlocks do
		if id ~= ZoneConfig.HUB then
			data.unlockedZones[id] = true
		end
		if previous and not previous[id] then
			changed = true
			if announceNew then
				local zone = ZoneConfig.get(id)
				local announcement = lazyAnnouncement()
				if zone and announcement then
					announcement.notify(
						player,
						("🔓 %s %s unlocked! Stations pay x%s"):format(zone.icon, zone.name, tostring(zone.zoneMultiplier)),
						"success"
					)
				end
			end
		end
	end
	if changed then
		sendUnlocks(player, unlocks)
	end
end

-- Teleporting ---------------------------------------------------------------

local function rootOf(player: Player): BasePart?
	local character = player.Character
	if not character then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

local function moveTo(player: Player, cframe: CFrame)
	local character = player.Character
	if not character then
		return
	end
	if inFlight[player] then
		return
	end
	inFlight[player] = true
	lastTeleport[player] = os.clock()
	-- With StreamingEnabled the destination may not be loaded on the
	-- client yet; ask for it first so the player doesn't land in the void.
	pcall(player.RequestStreamAroundAsync, player, cframe.Position, 3)
	inFlight[player] = nil
	lastTeleport[player] = os.clock()
	if player.Character ~= character or not character.Parent then
		return
	end
	local jitter = Vector3.new(math.random(-30, 30) / 10, 0, math.random(-30, 30) / 10)
	character:PivotTo(cframe + jitter)
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		root.AssemblyLinearVelocity = Vector3.zero
	end
end

local function hubReturnFor(zoneId: string?): CFrame
	for _, gate in gates do
		if gate.zoneId == zoneId then
			return gate.returnCFrame
		end
	end
	return arrivals[ZoneConfig.HUB] or CFrame.new(0, 4, 0)
end

-- Sends the player to a zone (or the hub). Returns false if locked.
function ZoneService.teleport(player: Player, zoneId: string, fromZoneId: string?): boolean
	local zone = ZoneConfig.get(zoneId)
	if not zone or not ZoneService.isUnlocked(player, zone.id) then
		return false
	end
	local target = if zone.id == ZoneConfig.HUB then hubReturnFor(fromZoneId) else arrivals[zone.id]
	if not target then
		return false
	end
	task.spawn(function()
		moveTo(player, target)
		zoneTeleportedRemote:FireClient(player, zone.id)
	end)
	return true
end

local function lockedMessage(zone): string
	return ("🔒 Reach %s to enter %s"):format(zone.requiredTier or "?", zone.name)
end

local function bounce(player: Player, zone, toCFrame: CFrame)
	local announcement = lazyAnnouncement()
	if announcement then
		announcement.notify(player, lockedMessage(zone), "error")
	end
	task.spawn(moveTo, player, toCFrame)
end

-- Gate portals + trespass check, one pass over all players.
local function step()
	local now = os.clock()
	for _, player in Players:GetPlayers() do
		if inFlight[player] or (lastTeleport[player] and now - lastTeleport[player] < TELEPORT_COOLDOWN) then
			continue
		end
		local root = rootOf(player)
		if not root then
			continue
		end
		local position = root.Position

		local handled = false
		for _, gate in gates do
			local p = gate.cframe:PointToObjectSpace(position)
			if
				math.abs(p.X) <= PORTAL_HALF_WIDTH
				and p.Y >= PORTAL_MIN_Y
				and p.Y <= PORTAL_MAX_Y
				and p.Z >= PORTAL_MIN_Z
				and p.Z <= PORTAL_MAX_Z
			then
				handled = true
				if ZoneService.isUnlocked(player, gate.zoneId) then
					ZoneService.teleport(player, gate.zoneId)
				else
					local zone = ZoneConfig.get(gate.zoneId)
					bounce(player, zone, gate.returnCFrame)
				end
				break
			end
		end
		if handled then
			continue
		end

		local zone = ZoneConfig.zoneAt(position)
		if zone.id ~= ZoneConfig.HUB and not ZoneService.isUnlocked(player, zone.id) then
			bounce(player, zone, hubReturnFor(zone.id))
		end
	end
end

-- Zone multiplier for task rewards -------------------------------------------

-- Multiplier for a task completed right now by `player`: the
-- zoneMultiplier of the zone whose `taskId` station is within
-- ZoneConfig.STATION_RADIUS studs of the player (and that zone is
-- unlocked); 1 anywhere else. Second return: that zone's id.
function ZoneService.getTaskMultiplier(player: Player, taskId: string): (number, string)
	local root = rootOf(player)
	if not root or type(taskId) ~= "string" then
		return 1, ZoneConfig.HUB
	end
	local best, bestZone = 1, ZoneConfig.HUB
	for zoneId, byTask in stations do
		local position = byTask[taskId]
		if position then
			local flat = Vector3.new(root.Position.X - position.X, 0, root.Position.Z - position.Z)
			local zone = ZoneConfig.get(zoneId)
			if
				zone
				and flat.Magnitude <= ZoneConfig.STATION_RADIUS
				and math.abs(root.Position.Y - position.Y) <= 25
				and zone.zoneMultiplier > best
				and ZoneService.isUnlocked(player, zoneId)
			then
				best, bestZone = zone.zoneMultiplier, zoneId
			end
		end
	end
	return best, bestZone
end

-- The zone the player is standing in (hub if none).
function ZoneService.getCurrentZone(player: Player): string
	local root = rootOf(player)
	if not root then
		return ZoneConfig.HUB
	end
	return ZoneConfig.zoneAt(root.Position).id
end

-- Remotes -------------------------------------------------------------------

zoneUnlocksRemote.OnServerEvent:Connect(function(player)
	if PlayerDataStore.get(player) then
		sendUnlocks(player, ZoneService.getUnlocks(player))
	end
end)

zoneTeleportRemote.OnServerEvent:Connect(function(player, zoneId)
	local zone = ZoneConfig.get(zoneId)
	if not zone then
		return
	end
	local now = os.clock()
	if lastPadRequest[player] and now - lastPadRequest[player] < PAD_REQUEST_COOLDOWN then
		return
	end
	lastPadRequest[player] = now

	local root = rootOf(player)
	if not root then
		return
	end
	local nearPad = false
	for _, pad in pads do
		if pad.target == zone.id and (pad.position - root.Position).Magnitude <= PAD_RANGE then
			nearPad = true
			break
		end
	end
	if not nearPad then
		return
	end
	if not ZoneService.isUnlocked(player, zone.id) then
		local announcement = lazyAnnouncement()
		if announcement then
			announcement.notify(player, lockedMessage(zone), "error")
		end
		return
	end
	ZoneService.teleport(player, zone.id, ZoneConfig.zoneAt(root.Position).id)
end)

PlayerDataStore.onLoaded(function(player)
	refreshUnlocks(player, false)
end)

Players.PlayerRemoving:Connect(function(player)
	lastSent[player] = nil
	lastTeleport[player] = nil
	lastPadRequest[player] = nil
	inFlight[player] = nil
end)

task.spawn(function()
	local sinceUnlockCheck = 0
	while true do
		local dt = task.wait(POLL_INTERVAL)
		local ok, err = pcall(step)
		if not ok then
			warn("[ZoneService] step failed: " .. tostring(err))
		end
		sinceUnlockCheck += dt
		if sinceUnlockCheck >= UNLOCK_CHECK_INTERVAL then
			sinceUnlockCheck = 0
			for _, player in Players:GetPlayers() do
				local okUnlock, errUnlock = pcall(refreshUnlocks, player, true)
				if not okUnlock then
					warn("[ZoneService] unlock check failed: " .. tostring(errUnlock))
				end
			end
		end
	end
end)

return ZoneService
