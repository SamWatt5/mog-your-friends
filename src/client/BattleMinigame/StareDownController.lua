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

	-- Any tap/click/key counts as the reaction; BattlePrompt.lua owns the
	-- on-screen flash/prompt for this same BattleGo signal.
	inputConnection = UserInputService.InputBegan:Connect(onInput)
end)

-- BattlePrompt.lua owns the result banner for this same BattleResult signal;
-- nothing left for this controller to do once the reaction is reported.
battleResultRemote.OnClientEvent:Connect(function() end)

return StareDownController
