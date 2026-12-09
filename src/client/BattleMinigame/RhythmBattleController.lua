-- Client side of the FNF-style rhythm Aura Battle. Receives the note
-- chart, waits for RhythmGo, then treats any input as a hit attempt on
-- the nearest upcoming note -- actual lane/key-specific charting and the
-- visual note highway are a UI task (TODO: replace the raw InputBegan
-- listener with real per-lane key binds once that UI exists).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Net = require(ReplicatedStorage.Shared.Net)

local rhythmChartRemote = Net.get("RhythmChart")
local rhythmGoRemote = Net.get("RhythmGo")
local rhythmHitRemote = Net.get("RhythmHit")
local rhythmResultRemote = Net.get("RhythmBattleResult")

local RhythmBattleController = {}

local currentChart: { number }? = nil
local goClock: number? = nil
local inputConnection: RBXScriptConnection? = nil

rhythmChartRemote.OnClientEvent:Connect(function(chart)
	currentChart = chart
end)

rhythmGoRemote.OnClientEvent:Connect(function()
	goClock = os.clock()

	if inputConnection then
		inputConnection:Disconnect()
	end
	inputConnection = UserInputService.InputBegan:Connect(function()
		if not goClock then
			return
		end
		rhythmHitRemote:FireServer(os.clock() - goClock)
	end)

	local chartEnd = currentChart and currentChart[#currentChart] or 0
	task.delay(chartEnd + 1.5, function()
		if inputConnection then
			inputConnection:Disconnect()
			inputConnection = nil
		end
	end)
end)

rhythmResultRemote.OnClientEvent:Connect(function(scoreA, scoreB, winnerUserId)
	-- TODO: hook up a real result banner once the UI exists.
	print(("Rhythm Battle result: scoreA=%.1f scoreB=%.1f winner=%s"):format(
		scoreA,
		scoreB,
		tostring(winnerUserId)
	))
end)

return RhythmBattleController
