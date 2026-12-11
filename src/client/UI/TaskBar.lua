-- Bottom-center hotbar of grind tasks. Clicking a card (or walking up to
-- its world station) plays that task's quick-time event (client/Minigames);
-- the score is sent to the server, which grades it, applies the streak
-- multiplier and pays out. Each card shows its cooldown as a draining
-- overlay; completions pop floating +Clout/+Mog numbers and the grade from
-- the card (amounts come from the server's TaskCompleted, never guessed).
-- A "🔥 xN STREAK" pill above the bar tracks consecutive Great/Perfect runs.
-- Cooldowns/streaks here are cosmetic -- the server is the authority.
--
-- Protocol (see server/MogScore/MogScoreService.lua):
--   StartTask(taskId) -> TaskStarted(taskId, seed | false, reason?, remaining?)
--   CompleteTask(taskId, score) | CancelTask(taskId)
--   TaskCompleted(taskId, mogGain, cloutGain, gradeId, streak)
--   TaskStreak(streak)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local TaskConfig = require(ReplicatedStorage.Shared.Config.TaskConfig)
local ZoneConfig = require(ReplicatedStorage.Shared.Config.ZoneConfig)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Kit)
local Art = require(script.Parent.Art)
local Effects = require(script.Parent.Effects)
local Sound = require(script.Parent.Parent.Sound)
local Minigames = require(script.Parent.Parent.Minigames)

local startTaskRemote = Net.get("StartTask")
local taskStartedRemote = Net.get("TaskStarted")
local completeTaskRemote = Net.get("CompleteTask")
local cancelTaskRemote = Net.get("CancelTask")
local taskCompletedRemote = Net.get("TaskCompleted")
local taskStreakRemote = Net.get("TaskStreak")

local START_TIMEOUT = 5
local CARD_SIZE = 96
local CARD_GAP = 10

local TaskBar = {}

-- Shortest cooldown first, so the cards read as a ladder. The bar shows the
-- tasks of the area the player is standing in (TaskConfig.forZone) and
-- swaps when they move between areas.
local TASK_ORDER = TaskConfig.ORDER
TaskBar.ORDER = TASK_ORDER
local currentZone = "plaza"
local cooldownEnds: { [string]: number } = {} -- survives card rebuilds

local cards: { [string]: TextButton } = {}
local triggers: { [string]: () -> () } = {}
local cooldownStarters: { [string]: (seconds: number) -> () } = {}
local busy = false -- a StartTask round-trip or minigame is in progress

-- Streak pill state
local streak = 0
local streakAt = 0
local streakPill: Frame? = nil
local streakLabel: TextLabel? = nil
local streakTimerFill: Frame? = nil
local streakTimerTween: Tween? = nil

-- Same as clicking the card; used by the world's walk-up task stations.
function TaskBar.trigger(taskId: string)
	local trigger = triggers[taskId]
	if trigger then
		trigger()
	end
end

type StartReply = { seed: number?, reason: string?, remaining: number? }

-- Fires StartTask and waits (bounded) for the matching TaskStarted.
local function requestStart(taskId: string): StartReply?
	local reply: StartReply? = nil
	local connection = taskStartedRemote.OnClientEvent:Connect(function(id: string, seed: any, reason: string?, remaining: number?)
		if id == taskId and reply == nil then
			reply = {
				seed = if type(seed) == "number" then seed else nil,
				reason = reason,
				remaining = if type(remaining) == "number" then remaining else nil,
			}
		end
	end)
	startTaskRemote:FireServer(taskId)
	local deadline = os.clock() + START_TIMEOUT
	while reply == nil and os.clock() < deadline do
		task.wait()
	end
	connection:Disconnect()
	return reply
end

local function refreshStreakPill(pop: boolean)
	local pill, label, fill = streakPill, streakLabel, streakTimerFill
	if not (pill and label and fill) then
		return
	end
	if streak <= 0 then
		pill.Visible = false
		return
	end
	pill.Visible = true
	local bonus = math.floor((TaskConfig.streakMultiplier(streak) - 1) * 100 + 0.5)
	label.Text = (if Art.emoji("🔥") then "x%d STREAK  ·  +%d%%" else "🔥 x%d STREAK  ·  +%d%%"):format(streak, bonus)
	label.TextColor3 = if streak >= TaskConfig.STREAK_CAP then UITheme.Colors.Gold else UITheme.Colors.TextPrimary
	if pop then
		Kit.pop(pill, 0.6)
	end
	-- Draining bar: time left before the streak goes cold.
	if streakTimerTween then
		streakTimerTween:Cancel()
	end
	local remaining = math.max(0, TaskConfig.STREAK_IDLE_SECONDS - (os.clock() - streakAt))
	fill.Size = UDim2.fromScale(remaining / TaskConfig.STREAK_IDLE_SECONDS, 1)
	local tween = TweenService:Create(fill, TweenInfo.new(remaining, Enum.EasingStyle.Linear), {
		Size = UDim2.fromScale(0, 1),
	})
	tween:Play()
	streakTimerTween = tween
end

local function setStreak(value: number)
	local previous = streak
	streak = math.max(0, math.floor(value))
	streakAt = os.clock()
	refreshStreakPill(streak > previous)
	if streak > previous and streak > 1 and streak % 5 == 0 then
		Effects.toast(("🔥 %d STREAK! +%d%% task rewards"):format(streak, math.floor((TaskConfig.streakMultiplier(streak) - 1) * 100 + 0.5)), "reward")
	elseif previous >= 3 and streak == 0 then
		Effects.toast(("Streak lost at x%d"):format(previous), "error")
	end
end

local function buildCard(parent: Instance, order: number, taskId: string, icon: string)
	local def = TaskConfig.get(taskId)
	if not def then
		return
	end

	local card = Kit.button({
		Name = taskId,
		Size = UDim2.fromOffset(CARD_SIZE, CARD_SIZE),
		LayoutOrder = order,
		Text = "",
		ClipsDescendants = true,
		Parent = parent,
	}, UITheme.Tags.PrimaryButton)
	Kit.stroke(card, UITheme.Colors.Magenta, 2, 0.4)

	-- Icon/TaskName sizes are re-tuned by UI/Layout on small screens (cards
	-- are scaled through their UIScale; names stay readable).
	-- Stays a TextLabel (Layout resizes it by name); Art.setEmoji puts the
	-- sticker image inside it, or leaves the emoji text when there's no art.
	local iconLabel = Kit.label({
		Name = "Icon",
		Size = UDim2.new(1, 0, 0, 44),
		Position = UDim2.fromOffset(0, 8),
		Text = icon,
		TextSize = 34,
		ZIndex = 3,
		Parent = card,
	})
	Art.setEmoji(iconLabel, icon)
	Kit.label({
		Name = "TaskName",
		Size = UDim2.new(1, -8, 0, 30),
		Position = UDim2.new(0, 4, 1, -36),
		Text = def.name,
		TextSize = 13,
		TextWrapped = true,
		ZIndex = 3,
		Parent = card,
	})
	-- Dark overlay that drains top-down as the cooldown runs out.
	local overlay = Kit.new("Frame", {
		Name = "Cooldown",
		Size = UDim2.fromScale(1, 0),
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		ZIndex = 4,
		Parent = card,
	})
	local timer = Kit.label({
		Size = UDim2.fromScale(1, 1),
		Text = "",
		TextSize = 26,
		ZIndex = 5,
		Parent = card,
	}, UITheme.Tags.Title)

	local readyAt = 0
	local cooldownToken = 0

	local function startCooldown(seconds: number)
		-- Record first so a card rebuilt after an area swap picks it up.
		cooldownEnds[taskId] = os.clock() + seconds
		if not card.Parent then
			return -- card was swapped out (area change)
		end
		cooldownToken += 1
		local token = cooldownToken
		readyAt = os.clock() + seconds
		cooldownEnds[taskId] = readyAt
		overlay.Size = UDim2.fromScale(1, 1)
		TweenService:Create(overlay, TweenInfo.new(seconds, Enum.EasingStyle.Linear), {
			Size = UDim2.fromScale(1, 0),
		}):Play()
		task.spawn(function()
			while os.clock() < readyAt and token == cooldownToken and card.Parent do
				timer.Text = tostring(math.ceil(readyAt - os.clock()))
				task.wait(0.2)
			end
			if token == cooldownToken then
				timer.Text = ""
				Kit.pop(card, 1.12)
			end
		end)
	end

	local function activate()
		-- A cutscene (crate/egg hatch, mog check) hides MogUI, which hosts the
		-- minigame overlay: starting one now would run invisibly.
		local hud = card:FindFirstAncestorWhichIsA("ScreenGui")
		if hud and not hud.Enabled then
			return
		end
		-- The previous game is still on its result screen: wait it out (briefly)
		-- instead of refusing, so quick back-to-back starts just work.
		if busy or Minigames.isActive() then
			local waitUntil = os.clock() + 3
			while (busy or Minigames.isActive()) and os.clock() < waitUntil do
				task.wait(0.05)
			end
			if busy or Minigames.isActive() then
				Sound.play("error")
				Effects.toast("Finish your current game first!", "error")
				return
			end
		end
		if os.clock() < readyAt then
			Sound.play("error")
			Kit.pop(card, 0.92)
			Effects.toast(("%s is recharging - ready in %ds"):format(def.name, math.ceil(readyAt - os.clock())), "error")
			return
		end
		busy = true
		Sound.play("click")
		Kit.pop(card, 0.85)

		local reply = requestStart(taskId)
		if not reply then
			busy = false
			Effects.toast("Server didn't answer - try again", "error")
			return
		end
		local seed = reply.seed
		if seed == nil then
			busy = false
			if reply.reason == "cooldown" and reply.remaining and reply.remaining > 0 then
				startCooldown(reply.remaining)
				Effects.toast(("%s is recharging - ready in %ds"):format(def.name, math.ceil(reply.remaining)), "error")
			elseif reply.reason == "loading" then
				Effects.toast("Still loading your data - try again in a sec", "error")
			elseif reply.reason == "wrongzone" then
				Effects.toast("Do this task in its own area!", "error")
			end
			Sound.play("error")
			return
		end

		local startedAt = os.clock()
		local score = Minigames.run(taskId, seed, function(finalScore: number)
			-- Never report sooner than the server's minimum session length.
			local short = def.minSeconds + 0.15 - (os.clock() - startedAt)
			if short > 0 then
				task.wait(short)
			end
			completeTaskRemote:FireServer(taskId, finalScore)
			startCooldown(def.cooldownSeconds)
		end)
		if score == nil then
			cancelTaskRemote:FireServer(taskId)
		end
		busy = false
	end

	-- Area swap destroys the card: stop its cooldown loop (a rebuilt card
	-- resumes from cooldownEnds).
	card.Destroying:Connect(function()
		cooldownToken += 1
	end)

	card.Activated:Connect(activate)
	triggers[taskId] = activate
	cooldownStarters[taskId] = startCooldown
	cards[taskId] = card

	-- Rebuilt after an area swap: resume a cooldown that's still running.
	local left = (cooldownEnds[taskId] or 0) - os.clock()
	if left > 0.5 then
		startCooldown(left)
	end
end

local function buildStreakPill(screenGui: ScreenGui, barHeight: number)
	local pill = Kit.new("Frame", {
		Name = "StreakPill",
		Size = UDim2.fromOffset(230, 36),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -(14 + barHeight + 8)),
		Visible = false,
		Parent = screenGui,
	}, UITheme.Tags.Panel)
	Kit.corner(pill, 18)
	Kit.stroke(pill, UITheme.Colors.Gold, 2, 0.1)
	local label = Kit.label({
		Name = "Text",
		Size = UDim2.new(1, -16, 1, -6),
		Position = UDim2.fromOffset(8, 0),
		Text = "",
		TextSize = 17,
		Parent = pill,
	}, UITheme.Tags.Title)
	-- Fire sticker hanging off the pill's left end (text keeps the emoji
	-- when there's no art).
	local fireArt = Art.emoji("🔥")
	if fireArt then
		Kit.new("ImageLabel", {
			Name = "Icon",
			Size = UDim2.fromOffset(42, 42),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0, 4, 0.5, -2),
			BackgroundTransparency = 1,
			Image = fireArt,
			ScaleType = Enum.ScaleType.Fit,
			ZIndex = label.ZIndex + 1,
			Parent = pill,
		})
	end
	local track = Kit.new("Frame", {
		Name = "Timer",
		Size = UDim2.new(1, -28, 0, 3),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -4),
		BackgroundColor3 = UITheme.Colors.BackgroundLight,
		BorderSizePixel = 0,
		Parent = pill,
	})
	local fill = Kit.new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = UITheme.Colors.Gold,
		BorderSizePixel = 0,
		Parent = track,
	})
	streakPill = pill
	streakLabel = label
	streakTimerFill = fill
end

function TaskBar.init(screenGui: ScreenGui)
	Minigames.init(screenGui)

	local barHeight = 120
	local bar = Kit.new("Frame", {
		Name = "TaskBar",
		Size = UDim2.fromOffset(#TASK_ORDER * CARD_SIZE + (#TASK_ORDER - 1) * CARD_GAP + 24, barHeight),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -14),
		Parent = screenGui,
	}, UITheme.Tags.Panel)
	Kit.padding(bar, 12)
	local layout = Kit.list(bar, CARD_GAP, true)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center

	local function buildFor(zoneId: string)
		for _, child in bar:GetChildren() do
			if child:IsA("GuiButton") then
				child:Destroy()
			end
		end
		table.clear(cards)
		table.clear(triggers)
		for order, taskId in TaskConfig.forZone(zoneId) do
			local def = TaskConfig.get(taskId)
			if def then
				buildCard(bar, order, taskId, def.icon)
			end
		end
	end
	buildFor(currentZone)

	-- Swap the hotbar when the player walks/teleports into another area.
	task.spawn(function()
		local player = game:GetService("Players").LocalPlayer
		while bar.Parent do
			task.wait(0.5)
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root and not Minigames.isActive() and not busy then
				local zone = ZoneConfig.zoneAt(root.Position)
				if zone.id ~= currentZone then
					currentZone = zone.id
					buildFor(currentZone)
					Kit.pop(bar, 0.9)
				end
			end
		end
	end)

	buildStreakPill(screenGui, barHeight)

	taskCompletedRemote.OnClientEvent:Connect(
		function(taskId: string, mogGain: number, cloutGain: number, gradeId: string?, newStreak: number?)
			local card = cards[taskId]
			-- Completed without the player's minigame (Auto-Grind): show the
			-- cooldown on the card too, so a tap doesn't look like it did nothing.
			local def = TaskConfig.get(taskId)
			local starter = cooldownStarters[taskId]
			if def and starter and (cooldownEnds[taskId] or 0) < os.clock() + 1 then
				starter(def.cooldownSeconds)
			end
			if card then
				Sound.play("coin")
				Effects.rewardBurst(card, cloutGain, mogGain)
				local grade = gradeId and TaskConfig.findGrade(gradeId)
				if grade then
					local center = card.AbsolutePosition + card.AbsoluteSize / 2
					Effects.floatText(grade.label, grade.color, UDim2.fromOffset(center.X, center.Y - 70))
				end
			end
			setStreak(newStreak or 0)
		end
	)

	taskStreakRemote.OnClientEvent:Connect(function(value: number)
		setStreak(value)
	end)

	-- Streak goes cold after STREAK_IDLE_SECONDS without a completion
	-- (the server applies the same rule on the next completion).
	task.spawn(function()
		while true do
			task.wait(1)
			if streak > 0 and os.clock() - streakAt > TaskConfig.STREAK_IDLE_SECONDS then
				local lost = streak
				streak = 0
				refreshStreakPill(false)
				if lost >= 3 then
					Effects.toast(("Streak went cold at x%d"):format(lost), "error")
				end
			end
		end
	end)
end

return TaskBar
