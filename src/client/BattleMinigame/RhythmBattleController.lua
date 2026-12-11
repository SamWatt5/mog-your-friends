-- Client side of the FNF-style rhythm Aura Battle. Receives the note
-- chart, waits for RhythmGo, then treats any input as a hit attempt on
-- the nearest upcoming note. Hit-reporting/timing logic (what gets sent
-- to the server, and when) is unchanged from the original stub -- only
-- visuals (the note highway, hit-line flash, result banner) are new.
-- The server remains the sole source of truth for scoring; the
-- green/red flash here is cosmetic best-effort feedback only, using a
-- local copy of the base hit window (it can't see a player's Aura
-- bonus, which only the server applies).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Sound = require(script.Parent.Parent.Sound)
local TaskAnimator = require(script.Parent.Parent.Animations.TaskAnimator)

local rhythmChartRemote = Net.get("RhythmChart")
local rhythmGoRemote = Net.get("RhythmGo")
local rhythmHitRemote = Net.get("RhythmHit")
local rhythmResultRemote = Net.get("RhythmBattleResult")

local RhythmBattleController = {}

-- Mirrors RhythmBattleService's BASE_HIT_WINDOW; only used for the
-- cosmetic hit/miss flash, never sent to or trusted by the server.
local APPROX_HIT_WINDOW = 0.15
local NOTE_TRAVEL_TIME = 1.6 -- seconds for a note to scroll from top to the hit-line
local HIT_LINE_FRACTION = 0.85 -- how far down the highway the hit-line sits
local RESULT_BANNER_SECONDS = 4

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "RhythmBattleUI"
screenGui.ResetOnSpawn = false
screenGui.DisplayOrder = 20 -- above MogUI: the battle owns the screen while it runs
screenGui.Parent = playerGui
UITheme.apply(screenGui)

local highway = Instance.new("Frame")
highway.Name = "NoteHighway"
-- Scale height so it fits any screen (phones in landscape are ~380px tall):
-- 62% of the screen, starting 12% down, puts the hit-line well above the
-- bottom controls. Capped at the original 480px on big screens.
highway.Size = UDim2.new(0, 140, 0.62, 0)
highway.Position = UDim2.new(0.5, -70, 0.12, 0)
highway.BackgroundColor3 = UITheme.Colors.Background
highway.BackgroundTransparency = 0.2
highway.ClipsDescendants = true
highway.Visible = false
highway.ZIndex = 90
highway.Parent = screenGui
UITheme.tag(highway, UITheme.Tags.Panel)

local hitLine = Instance.new("Frame")
hitLine.Name = "HitLine"
hitLine.Size = UDim2.new(1, 0, 0, 6)
hitLine.Position = UDim2.new(0, 0, HIT_LINE_FRACTION, -3)
hitLine.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
hitLine.BorderSizePixel = 0
hitLine.ZIndex = 92
hitLine.Parent = highway

local resultBanner = Instance.new("TextLabel")
resultBanner.Name = "RhythmResultBanner"
resultBanner.Size = UDim2.new(0.9, 0, 0, 60)
resultBanner.AnchorPoint = Vector2.new(0.5, 0)
resultBanner.Position = UDim2.new(0.5, 0, 0.18, 0)
resultBanner.Font = Enum.Font.GothamBold
resultBanner.TextSize = 22
resultBanner.TextScaled = true
resultBanner.TextColor3 = UITheme.Colors.TextPrimary
resultBanner.Visible = false
resultBanner.ZIndex = 100
resultBanner.Parent = screenGui
UITheme.tag(resultBanner, UITheme.Tags.Panel)

do
	local cap = Instance.new("UISizeConstraint")
	cap.MaxSize = Vector2.new(140, 480)
	cap.Parent = highway
	local bannerCap = Instance.new("UISizeConstraint")
	bannerCap.MaxSize = Vector2.new(500, 60)
	bannerCap.Parent = resultBanner
	local bannerText = Instance.new("UITextSizeConstraint")
	bannerText.MaxTextSize = 22
	bannerText.Parent = resultBanner
end

-- Full-screen invisible catcher while the battle runs: taps anywhere count
-- as a hit (via InputBegan below) and can't fall through to the hotbar or
-- menus underneath.
local tapCatcher = Instance.new("TextButton")
tapCatcher.Name = "TapCatcher"
tapCatcher.Size = UDim2.fromScale(1, 1)
tapCatcher.BackgroundTransparency = 1
tapCatcher.Text = ""
tapCatcher.AutoButtonColor = false
tapCatcher.Selectable = false
tapCatcher.Visible = false
tapCatcher.ZIndex = 80
tapCatcher.Parent = screenGui

local tapHint = Instance.new("TextLabel")
tapHint.Name = "TapHint"
tapHint.Size = UDim2.new(0, 140, 0.08, 0)
tapHint.AnchorPoint = Vector2.new(0.5, 0)
tapHint.Position = UDim2.new(0.5, 0, 0.75, 4)
tapHint.BackgroundTransparency = 1
tapHint.Font = Enum.Font.GothamBlack
tapHint.TextScaled = true
tapHint.TextColor3 = Color3.fromRGB(255, 255, 255)
tapHint.TextStrokeTransparency = 0.3
tapHint.Visible = false
tapHint.ZIndex = 93
tapHint.Parent = screenGui

-- Hide the HUD's bottom hotbar + side menus while battling (restored after).
local function setBattleMode(on: boolean)
	tapHint.Text = if UserInputService.PreferredInput == Enum.PreferredInput.Touch then "TAP ON THE LINE!" else "PRESS ANY KEY ON THE LINE!"
	tapCatcher.Visible = on
	tapHint.Visible = on
	local hud = playerGui:FindFirstChild("MogUI")
	if hud then
		for _, name in { "TaskBar", "Menu", "SideMenu" } do
			local node = hud:FindFirstChild(name)
			if node and node:IsA("GuiObject") then
				if on then
					node:SetAttribute("BattleWasVisible", node.Visible)
					node.Visible = false
				elseif node:GetAttribute("BattleWasVisible") ~= nil then
					node.Visible = node:GetAttribute("BattleWasVisible")
					node:SetAttribute("BattleWasVisible", nil)
				end
			end
		end
	end
end

local currentChart: { number }? = nil
local goClock: number? = nil
local inputConnection: RBXScriptConnection? = nil

-- { frame: Frame, chartTime: number, resolved: boolean }
local noteVisuals: { { frame: Frame, chartTime: number, resolved: boolean } } = {}
local scheduledTokens = {} -- cancels stale task.delay callbacks when a new chart arrives

local function clearHighway()
	for _, note in noteVisuals do
		note.frame:Destroy()
	end
	noteVisuals = {}
	table.clear(scheduledTokens)
end

local function flashHitLine(color: Color3)
	hitLine.BackgroundColor3 = color
	local tween = TweenService:Create(hitLine, TweenInfo.new(0.25), { BackgroundColor3 = Color3.fromRGB(255, 255, 255) })
	tween:Play()
end

local function buildNoteFrame(): Frame
	local frame = Instance.new("Frame")
	frame.Size = UDim2.new(1, -16, 0, 26)
	frame.Position = UDim2.new(0.5, 0, 0, 0)
	frame.AnchorPoint = Vector2.new(0.5, 0)
	frame.BackgroundColor3 = UITheme.Colors.Gold
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.ZIndex = 91
	frame.Parent = highway

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = frame

	return frame
end

local function spawnNote(note, startProgress: number)
	note.frame.Visible = true
	note.frame.Position = UDim2.new(0.5, 0, HIT_LINE_FRACTION * startProgress, 0)

	local remaining = NOTE_TRAVEL_TIME * (1 - startProgress)
	local tween = TweenService:Create(
		note.frame,
		TweenInfo.new(remaining, Enum.EasingStyle.Linear),
		{ Position = UDim2.new(0.5, 0, HIT_LINE_FRACTION, 0) }
	)
	tween:Play()

	-- A note nobody hit fades out shortly after passing the hit-line.
	task.delay(remaining + 0.4, function()
		if note.frame.Parent then
			local fade = TweenService:Create(note.frame, TweenInfo.new(0.2), { BackgroundTransparency = 1 })
			fade:Play()
			fade.Completed:Connect(function()
				note.frame:Destroy()
			end)
		end
	end)
end

rhythmChartRemote.OnClientEvent:Connect(function(chart)
	clearHighway()
	currentChart = chart
	for _, chartTime in chart do
		table.insert(noteVisuals, { frame = buildNoteFrame(), chartTime = chartTime, resolved = false })
	end
end)

rhythmGoRemote.OnClientEvent:Connect(function()
	goClock = os.clock()
	highway.Visible = true
	setBattleMode(true)

	for _, note in noteVisuals do
		local spawnDelay = note.chartTime - NOTE_TRAVEL_TIME
		if spawnDelay <= 0 then
			spawnNote(note, -spawnDelay / NOTE_TRAVEL_TIME)
		else
			task.delay(spawnDelay, spawnNote, note, 0)
		end
	end

	if inputConnection then
		inputConnection:Disconnect()
	end
	inputConnection = UserInputService.InputBegan:Connect(function()
		if not goClock then
			return
		end
		local elapsed = os.clock() - goClock
		rhythmHitRemote:FireServer(elapsed)

		-- Cosmetic best-effort hit/miss flash on the nearest unresolved note.
		local bestNote, bestOffset = nil, math.huge
		for _, note in noteVisuals do
			if not note.resolved then
				local offset = math.abs(elapsed - note.chartTime)
				if offset < bestOffset then
					bestOffset, bestNote = offset, note
				end
			end
		end

		if bestNote then
			bestNote.resolved = true
			local hit = bestOffset <= APPROX_HIT_WINDOW
			local flashColor = hit and UITheme.Colors.Success or UITheme.Colors.Danger
			flashHitLine(flashColor)
			bestNote.frame.BackgroundColor3 = flashColor
		end
	end)

	local chartEnd = currentChart and currentChart[#currentChart] or 0
	task.delay(chartEnd + 1.5, function()
		if inputConnection then
			inputConnection:Disconnect()
			inputConnection = nil
		end
		highway.Visible = false
		setBattleMode(false)
	end)
end)

-- Server sends this client's own score first.
rhythmResultRemote.OnClientEvent:Connect(function(myScore, theirScore, winnerUserId, stolen)
	local winnerText
	if not winnerUserId then
		winnerText = "It's a tie"
	elseif winnerUserId == Players.LocalPlayer.UserId then
		winnerText = ("YOU MOGGED THEM! +%d Mog"):format(stolen or 0)
		Sound.play("battleWin")
		TaskAnimator.emote("emote_mog")
	else
		winnerText = ("You got mogged... -%d Mog"):format(stolen or 0)
		Sound.play("battleLose")
		TaskAnimator.emote("emote_mogged")
	end

	resultBanner.Text = ("%s (You %.0f - %.0f Them)"):format(winnerText, myScore, theirScore)
	resultBanner.Visible = true

	task.delay(RESULT_BANNER_SECONDS, function()
		resultBanner.Visible = false
	end)
end)

return RhythmBattleController
