-- Client side of the stare-down Aura Battle. Listens for the server's
-- "BattleGo" signal and reports back the local reaction time. The server
-- is the source of truth for timing (see AuraBattleService) -- this just
-- measures input latency on the client and reports it; it cannot be used
-- to fake a win since the server independently measures elapsed time too.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Net = require(ReplicatedStorage.Shared.Net)

local battleGoRemote = Net.get("BattleGo")
local battleReactRemote = Net.get("BattleReact")
local battleResultRemote = Net.get("BattleResult")

local StareDownController = {}

local awaitingReaction = false
local goClock: number? = nil
local inputConnection: RBXScriptConnection? = nil

local function onInput()
	if not awaitingReaction or not goClock then
		return
	end
	awaitingReaction = false

	local elapsed = os.clock() - goClock
	battleReactRemote:FireServer(elapsed)

	if inputConnection then
		inputConnection:Disconnect()
		inputConnection = nil
	end
end

battleGoRemote.OnClientEvent:Connect(function()
	awaitingReaction = true
	goClock = os.clock()

	-- TODO: swap for a proper on-screen prompt once the UI exists;
	-- any tap/click/key counts as the reaction for now.
	inputConnection = UserInputService.InputBegan:Connect(onInput)
end)

battleResultRemote.OnClientEvent:Connect(function(winnerUserId, loserUserId)
	-- TODO: hook up the aura-drain VFX and result banner here.
	print(("Aura Battle result: winner=%d loser=%d"):format(winnerUserId, loserUserId))
end)

return StareDownController
