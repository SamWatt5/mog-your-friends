-- Redeemable codes. Client sends RedeemCode(text); server answers
-- CodeResult(ok, message). Each code works once per player
-- (data.redeemedCodes), expired codes are refused, and attempts are
-- rate-limited so codes can't be brute-forced.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local CodeConfig = require(ReplicatedStorage.Shared.Config.CodeConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local RewardGrant = require(script.Parent.RewardGrant)

local CodeService = {}

local MIN_INTERVAL = 1 -- seconds between attempts
local WINDOW = 60 -- seconds
local MAX_PER_WINDOW = 8 -- attempts per window

local redeemRemote = Net.get("RedeemCode")
local resultRemote = Net.get("CodeResult")

local attempts: { [Player]: { last: number, windowStart: number, count: number } } = {}

local function rateLimited(player: Player): boolean
	local now = os.clock()
	local state = attempts[player]
	if not state then
		state = { last = 0, windowStart = now, count = 0 }
		attempts[player] = state
	end
	if now - state.last < MIN_INTERVAL then
		return true
	end
	if now - state.windowStart > WINDOW then
		state.windowStart = now
		state.count = 0
	end
	if state.count >= MAX_PER_WINDOW then
		return true
	end
	state.last = now
	state.count += 1
	return false
end

-- Returns ok, message. Also used by the `code` dev command.
function CodeService.redeem(player: Player, text: any): (boolean, string)
	local data = PlayerDataStore.get(player)
	if not data then
		return false, "Still loading, try again!"
	end
	local code = CodeConfig.normalize(text)
	local def = code and CodeConfig.get(code)
	if not code or not def then
		return false, "Invalid code!"
	end
	if def.expires and os.time() > def.expires then
		return false, "That code expired!"
	end
	data.redeemedCodes = data.redeemedCodes or {}
	if data.redeemedCodes[code] then
		return false, "Already redeemed!"
	end
	data.redeemedCodes[code] = true
	local summary = RewardGrant.grant(player, def.reward)
	return true, ("Code %s redeemed! %s"):format(code, summary)
end

redeemRemote.OnServerEvent:Connect(function(player, text)
	if rateLimited(player) then
		resultRemote:FireClient(player, false, "Slow down! Try again in a moment.")
		return
	end
	local ok, message = CodeService.redeem(player, text)
	resultRemote:FireClient(player, ok, message)
end)

Players.PlayerRemoving:Connect(function(player)
	attempts[player] = nil
end)

return CodeService
