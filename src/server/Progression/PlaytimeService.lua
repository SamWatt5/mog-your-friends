-- Session playtime gifts (right-menu "Gifts"). The server tracks when the
-- session started; a claim is only accepted once that gift's minutes have
-- really passed on the server clock. Claims are per session.
--
-- Remotes:
--   client RequestGifts()        -> server GiftsState({ sessionStart, claimed = { index } })
--   client ClaimGift(index)      -> server GiftsState(...) + Notify toast

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local PlaytimeConfig = require(ReplicatedStorage.Shared.Config.PlaytimeConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local AnnouncementService = require(script.Parent.Parent.Social.AnnouncementService)
local RewardGrant = require(script.Parent.RewardGrant)

local PlaytimeService = {}

local requestRemote = Net.get("RequestGifts")
local stateRemote = Net.get("GiftsState")
local claimRemote = Net.get("ClaimGift")

local sessionStart: { [Player]: number } = {}
local claimed: { [Player]: { [number]: boolean } } = {}

function PlaytimeService.getSessionSeconds(player: Player): number
	local start = sessionStart[player]
	return if start then os.time() - start else 0
end

function PlaytimeService.sendState(player: Player)
	local start = sessionStart[player]
	if not start then
		return
	end
	local list = {}
	for index in claimed[player] or {} do
		table.insert(list, index)
	end
	stateRemote:FireClient(player, { sessionStart = start, claimed = list })
end

function PlaytimeService.claim(player: Player, index: any): boolean
	if type(index) ~= "number" or index ~= math.floor(index) then
		return false
	end
	local gift = PlaytimeConfig.gifts[index]
	local start = sessionStart[player]
	local set = claimed[player]
	if not gift or not start or not set or set[index] then
		return false
	end
	if os.time() - start < gift.minutes * 60 then
		return false
	end
	set[index] = true
	local summary = RewardGrant.grant(player, gift.reward)
	AnnouncementService.notify(player, "🎁 Gift: " .. summary, "reward")
	PlaytimeService.sendState(player)
	return true
end

-- Dev: pretend the session started `minutes` ago.
function PlaytimeService.skip(player: Player, minutes: number)
	if sessionStart[player] then
		sessionStart[player] -= math.floor(minutes * 60)
		PlaytimeService.sendState(player)
	end
end

claimRemote.OnServerEvent:Connect(function(player, index)
	PlaytimeService.claim(player, index)
end)

requestRemote.OnServerEvent:Connect(PlaytimeService.sendState)

PlayerDataStore.onLoaded(function(player)
	sessionStart[player] = os.time()
	claimed[player] = {}
	PlaytimeService.sendState(player)
end)

Players.PlayerRemoving:Connect(function(player)
	sessionStart[player] = nil
	claimed[player] = nil
end)

return PlaytimeService
