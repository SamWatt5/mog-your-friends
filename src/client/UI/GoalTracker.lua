-- "NEXT" pill under the event timer: always shows the single most useful
-- thing to do right now, so players are never left wondering what to do
-- after the tutorial. Priority (first match wins):
--   1. a finished quest to claim               -> CLAIM (opens Quests)
--   2. a better zone is unlocked, you're in hub -> SHOW ME (beam to its pad)
--   3. you can afford a capsule                 -> HATCH (opens Capsules)
-- Otherwise it hides: routine tasks never get a nag (Sam's feedback).
-- A second line always shows progress to the next tier and what it unlocks.
-- Hidden while the tutorial card is showing or a minigame is open.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Format)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local TierConfig = require(ReplicatedStorage.Shared.Config.TierConfig)
local ZoneConfig = require(ReplicatedStorage.Shared.Config.ZoneConfig)
local CapsuleConfig = require(ReplicatedStorage.Shared.Config.CapsuleConfig)
local TaskConfig = require(ReplicatedStorage.Shared.Config.TaskConfig)

local Kit = require(script.Parent.Kit)
local Art = require(script.Parent.Art)
local Panels = require(script.Parent.Panels)
local Layout = require(script.Parent.Layout)
local State = require(script.Parent.Parent.State)
local QuestPanel = require(script.Parent.QuestPanel)
local Minigames = require(script.Parent.Parent.Minigames)

local GoalTracker = {}

local localPlayer = Players.LocalPlayer

local WIDTH, HEIGHT = 470, 70
local BEAM_SECONDS = 20

local questClaimable = false
local tutorialActive = false
local unlocked: { [string]: boolean } = {}
local readyAt: { [string]: number } = {} -- os.clock() when each task is off cooldown
local capsulesSeenAt = -math.huge -- last time the Capsules panel was open

local beamFolder: Folder? = nil
local beamUntil = 0

---------------------------------------------------------------- helpers

local function taskList(): { any }
	local list = {}
	for _, id in TaskConfig.ORDER do
		local def = TaskConfig.get(id)
		if def then
			table.insert(list, def)
		end
	end
	return list
end

-- Best (highest-multiplier) unlocked zone, excluding the hub.
local function bestZone(): any?
	local best = nil
	for _, id in ZoneConfig.order do
		local zone = ZoneConfig.get(id)
		if zone and id ~= ZoneConfig.HUB and unlocked[id] then
			if not best or zone.zoneMultiplier > best.zoneMultiplier then
				best = zone
			end
		end
	end
	return best
end

-- First zone that a tier unlocks (for "unlocks X" on the progress line).
local function zoneForTier(tierName: string): any?
	for _, id in ZoneConfig.order do
		local zone = ZoneConfig.get(id)
		if zone and zone.requiredTier == tierName then
			return zone
		end
	end
	return nil
end

local function currentZoneId(): string?
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return nil
	end
	return ZoneConfig.zoneAt(root.Position).id
end

local function clearBeam()
	if beamFolder then
		beamFolder:Destroy()
		beamFolder = nil
	end
end

-- Draws a glowing beam from the player to `target` for a while.
local function beamTo(target: BasePart, color: Color3)
	clearBeam()
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "GoalBeam"
	local a0 = Instance.new("Attachment")
	a0.Parent = root
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, 3, 0)
	a1.Parent = target
	local beam = Instance.new("Beam")
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.Width0, beam.Width1 = 0.8, 2.5
	beam.FaceCamera = true
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.Segments = 1
	beam.Color = ColorSequence.new(color)
	beam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.6),
		NumberSequenceKeypoint.new(0.2, 0.1),
		NumberSequenceKeypoint.new(1, 0),
	})
	beam.Parent = folder
	folder.Parent = workspace
	-- Attachments live on other instances; clean them with the folder.
	folder.Destroying:Connect(function()
		a0:Destroy()
		a1:Destroy()
	end)
	beamFolder = folder
	beamUntil = os.clock() + BEAM_SECONDS
end

---------------------------------------------------------------- goal pick

type Goal = { icon: string, text: string, button: string?, action: (() -> ())?, color: Color3 }

local function pickGoal(): Goal?
	if questClaimable then
		return {
			icon = "📜",
			text = "Quest complete - claim your reward!",
			button = "CLAIM",
			action = function()
				Panels.open("Quests")
			end,
			color = UITheme.Colors.Success,
		}
	end

	local zone = bestZone()
	if zone and currentZoneId() == ZoneConfig.HUB then
		return {
			icon = zone.icon,
			text = ("%s pays x%s - go there!"):format(zone.name, tostring(zone.zoneMultiplier)),
			button = "SHOW ME",
			action = function()
				local world = workspace:FindFirstChild("World")
				local pad = world and world:FindFirstChild("TeleportPad_" .. zone.id)
				local core = pad and (pad:FindFirstChild("PadCore") or pad:FindFirstChildWhichIsA("BasePart", true))
				if core and core:IsA("BasePart") then
					beamTo(core, zone.accent)
				end
			end,
			color = zone.accent,
		}
	end

	local clout = State.get("clout") or 0
	if os.clock() - capsulesSeenAt > 90 then
		local affordable = nil
		for _, capsule in CapsuleConfig.list do
			if capsule.cloutCost and clout >= capsule.cloutCost then
				if not affordable or capsule.cloutCost > affordable.cloutCost then
					affordable = capsule
				end
			end
		end
		if affordable then
			return {
				icon = "🥚",
				text = ("You can afford a %s!"):format(affordable.name or affordable.id),
				button = "HATCH",
				action = function()
					Panels.open("Capsules")
				end,
				color = UITheme.Colors.Gold,
			}
		end
	end

	return nil
end

---------------------------------------------------------------- ui

function GoalTracker.init(screenGui: ScreenGui)
	local root = Kit.new("Frame", {
		Name = "GoalTracker",
		Size = UDim2.fromOffset(WIDTH, HEIGHT),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 120),
		Visible = false,
		Parent = screenGui,
	}, UITheme.Tags.Panel)
	local scale = Instance.new("UIScale")
	scale.Parent = root

	local tag = Kit.label({
		Size = UDim2.fromOffset(58, 28),
		Position = UDim2.fromOffset(10, 6),
		Text = "NEXT",
		TextSize = 19,
		Parent = root,
	}, UITheme.Tags.SectionLabel)

	local goalLabel = Kit.label({
		Name = "Goal",
		Size = UDim2.new(1, -176, 0, 30),
		Position = UDim2.fromOffset(70, 5),
		Text = "",
		TextSize = 16,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = root,
	})
	local sizeLimit = Instance.new("UITextSizeConstraint")
	sizeLimit.MaxTextSize = 20
	sizeLimit.MinTextSize = 12
	sizeLimit.Parent = goalLabel

	-- Sticker for the current goal, hanging off the panel's left edge (the
	-- emoji goes back into the text when there's no art for it).
	local goalIcon = Kit.new("ImageLabel", {
		Name = "GoalIcon",
		Size = UDim2.fromOffset(44, 44),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(0, 8, 0.5, 0),
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		Rotation = -10,
		Visible = false,
		ZIndex = goalLabel.ZIndex + 2,
		Parent = root,
	})

	local currentAction: (() -> ())? = nil
	local actionButton = Kit.button({
		Name = "Action",
		Size = UDim2.fromOffset(100, 34),
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -8, 0, 4),
		Text = "",
		TextSize = 18,
		Parent = root,
	}, UITheme.Tags.PrimaryButton, function()
		if currentAction then
			currentAction()
		end
	end)

	-- ✕ hanging off the right edge: hides NEXT (and its beam) for this session.
	local dismissed = false
	local refreshRef: (() -> ())? = nil
	Kit.button({
		Name = "Dismiss",
		Size = UDim2.fromOffset(Layout.TOUCH_MIN, Layout.TOUCH_MIN),
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(1, 6, 0.5, 0),
		Text = "X",
		TextSize = 20,
		Parent = root,
	}, UITheme.Tags.DangerButton, function()
		dismissed = true
		clearBeam()
		if refreshRef then
			refreshRef()
		end
	end)

	local progressLabel = Kit.label({
		Name = "Progress",
		Size = UDim2.new(1, -20, 0, 18),
		Position = UDim2.fromOffset(10, 40),
		Text = "",
		TextSize = 15,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = root,
	}, UITheme.Tags.SubtleLabel)
	local barBack, setBar = Kit.progressBar({
		Size = UDim2.new(1, -20, 0, 6),
		Position = UDim2.fromOffset(10, 60),
		Parent = root,
	}, UITheme.Colors.Magenta)

	-- Touch / small screens: the action button grows to the panel's full
	-- height (>= 44px tap target after scaling) and the progress line stops
	-- short of it; its text is raised so it stays >= 12px.
	local function applyTouchLayout()
		local k = scale.Scale
		local tallButton = UserInputService.PreferredInput == Enum.PreferredInput.Touch or k < 0.9
		local buttonShown = actionButton.Visible
		if tallButton then
			actionButton.Size = UDim2.fromOffset(100, math.max(34, math.min(HEIGHT - 8, math.ceil(Layout.TOUCH_MIN / math.max(k, 0.01)))))
			actionButton.AnchorPoint = Vector2.new(1, 0.5)
			actionButton.Position = UDim2.new(1, -6, 0.5, 0)
		else
			actionButton.Size = UDim2.fromOffset(100, 34)
			actionButton.AnchorPoint = Vector2.new(1, 0)
			actionButton.Position = UDim2.new(1, -8, 0, 4)
		end
		local inset = if tallButton and buttonShown then -128 else -20
		progressLabel.Size = UDim2.new(1, inset, 0, 18)
		progressLabel.TextSize = Layout.textSize(15, k, 18)
		barBack.Size = UDim2.new(1, inset, 0, 6)
	end

	local lastText = ""
	local function refresh()
		local minigameOpen = Minigames.isActive and Minigames.isActive()
		root.Visible = not dismissed and not tutorialActive and not minigameOpen and not Panels.anyOpen()
		if not root.Visible then
			return
		end

		local goal = pickGoal()
		if not goal then
			-- Nothing worth interrupting for: routine tasks don't need a nag.
			root.Visible = false
			lastText = ""
			return
		end
		local iconArt = Art.emoji(goal.icon)
		local text = if iconArt then goal.text else goal.icon .. " " .. goal.text
		goalIcon.Image = iconArt or ""
		goalIcon.Visible = iconArt ~= nil
		if text ~= lastText then
			lastText = text
			Kit.pop(root, 0.92)
		end
		goalLabel.Text = text
		goalLabel.TextColor3 = UITheme.Colors.TextPrimary
		tag.TextColor3 = goal.color
		actionButton.Visible = goal.button ~= nil
		actionButton.Text = goal.button or ""
		goalLabel.Size = UDim2.new(1, if goal.button then -176 else -80, 0, 30)
		applyTouchLayout()
		currentAction = goal.action

		local mog = State.get("mogScore") or 0
		local nextAt = TierConfig.getNextThreshold(mog)
		if nextAt then
			local nextTier = TierConfig.tiers[TierConfig.getTierIndex(mog) + 1]
			local floor = TierConfig.tiers[TierConfig.getTierIndex(mog)].minScore
			local zone = nextTier and zoneForTier(nextTier.name)
			progressLabel.Text = ("🎯 %s: %s / %s Mog%s"):format(
				nextTier and nextTier.name or "Next tier",
				Format.abbreviate(mog),
				Format.abbreviate(nextAt),
				if zone then ("  ·  unlocks %s %s"):format(zone.icon, zone.name) else ""
			)
			setBar(math.clamp((mog - floor) / math.max(nextAt - floor, 1), 0, 1))
		else
			progressLabel.Text = "🗿 Max tier - Ascend for permanent boosts!"
			setBar(1)
		end
	end

	-- Sit under the event pill / boss band, scaled like the HUD.
	local function place(metrics: any)
		if not metrics then
			return
		end
		local k = metrics.hud and metrics.hud.scale or metrics.scale or 1
		local centerX = nil
		-- Narrow screens: sit in the gap between the menu columns (the goal
		-- sticker hangs ~36px off the left edge), shrinking only if needed.
		if metrics.menu and metrics.side and metrics.width then
			local left = metrics.menu.x + metrics.menu.width + 6
			local right = metrics.side.x - metrics.side.width - 6
			local W = metrics.width
			if W / 2 - (WIDTH / 2 + 36) * k < left or W / 2 + WIDTH / 2 * k > right then
				local span = right - left
				if span > 0 then
					k = math.max(math.min(k, span / (WIDTH + 36)), 0.55)
					centerX = left + (36 + WIDTH / 2) * k
				end
			end
		end
		Layout.setScale(root, k) -- keeps BaseScale in sync for Kit.pop
		applyTouchLayout()
		local y = (metrics.band and metrics.band.bottom) or (metrics.event and metrics.event.bottom) or 110
		root.Position = if centerX then UDim2.fromOffset(centerX, y + 6) else UDim2.new(0.5, 0, 0, y + 6)
	end
	place(Layout.get())
	Layout.onChanged(place)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(applyTouchLayout)

	-- Inputs ---------------------------------------------------------------
	QuestPanel.onClaimableChanged(function(claimable)
		questClaimable = claimable
		refresh()
	end)
	refreshRef = refresh
	Net.get("TutorialState").OnClientEvent:Connect(function(s)
		tutorialActive = type(s) == "table" and type(s.step) == "number" and s.step >= 1 and type(s.stepId) == "string" and s.stepId ~= "done"
		refresh()
	end)
	Net.get("ZoneUnlocks").OnClientEvent:Connect(function(newUnlocks)
		if type(newUnlocks) == "table" then
			for id, value in newUnlocks do
				if value then
					unlocked[id] = true
				end
			end
		end
		refresh()
	end)
	Net.get("TaskCompleted").OnClientEvent:Connect(function(taskId)
		local def = TaskConfig.get(taskId)
		if def then
			readyAt[taskId] = os.clock() + def.cooldownSeconds
		end
		refresh()
	end)
	State.observe("clout", refresh)
	State.observe("mogScore", refresh)

	-- Periodic: cooldown timers, zone changes, panel visits, beam expiry.
	task.spawn(function()
		while root.Parent do
			if Panels.isOpen("Capsules") then
				capsulesSeenAt = os.clock()
			end
			if beamFolder and (os.clock() > beamUntil or currentZoneId() ~= ZoneConfig.HUB) then
				clearBeam()
			end
			refresh()
			task.wait(1)
		end
	end)
	localPlayer.CharacterRemoving:Connect(clearBeam)
end

return GoalTracker
