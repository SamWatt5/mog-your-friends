-- First-session tutorial (server: Progression/TutorialService). Shows the
-- current step in a card (bottom-right, with Skip), points at the thing to
-- do with a pulsing ring + bouncing hand over the GUI element, and draws a
-- glowing beam from the character to the world target with a "👇" marker.
--
-- GUI targets are found by name in PlayerGui.MogUI: TaskBar cards are named
-- by task id, Menu buttons by panel name, panels by panel name.
-- Runs on require (after the UI is built).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Effects = require(script.Parent.Parent.UI.Effects)
local Layout = require(script.Parent.Parent.UI.Layout)
local Sound = require(script.Parent.Parent.Sound)

local Tutorial = {}

local stateRemote = Net.get("TutorialState")
local actionRemote = Net.get("TutorialAction")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

-- ids match TutorialService.STEPS
-- Instructions are 4-word chevrons ("go there › do this"): readable in one
-- glance. The small line under it says why, in a few words.
local STEP_INFO = {
	grind = { go = "Follow beam", act = "Do reps", why = "Earns Mog + Clout" },
	capsule = { go = "Tap Capsules", act = "Hatch one", why = "Auras farm Clout for you" },
	equip = { go = "Open Auras", act = "Equip Best", why = "Best Auras, most Clout" },
	quests = { go = "Open Quests", act = "Claim rewards", why = "Free capsules every day" },
}
local CHEVRON = '<font color="#FFD23F"> › </font>'
local DONE_LABEL = {
	grind = "First grind",
	capsule = "First capsule",
	equip = "Aura equipped",
	quests = "Quests unlocked",
}

local state: { [string]: any }? = nil
local questsReported = false

---------------------------------------------------------------- GUI

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "TutorialUI"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true -- same space as MogUI (also IgnoreGuiInset), so AbsolutePosition lines up
screenGui.DisplayOrder = 5
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = playerGui
UITheme.apply(screenGui)

local card = Kit.new("Frame", {
	Name = "TutorialCard",
	Size = UDim2.fromOffset(370, 120), -- CARD_W x CARD_H; placed by placeCard (Layout)
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -14, 1, -150),
	Visible = false,
	Parent = screenGui,
}, UITheme.Tags.Panel)
Kit.stroke(card, UITheme.Colors.Gold, 2.5)

local stepLabel = Kit.label({
	Size = UDim2.new(1, -100, 0, 20),
	Position = UDim2.fromOffset(14, 10),
	Text = "",
	TextSize = 15,
	TextColor3 = UITheme.Colors.Gold,
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 2,
	Parent = card,
})
local titleLabel = Kit.label({
	Size = UDim2.new(1, -28, 0, 32),
	Position = UDim2.fromOffset(14, 30),
	Text = "",
	TextSize = 24,
	RichText = true,
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 2,
	Parent = card,
})
Kit.textStroke(titleLabel, 2)
local bodyLabel = Kit.label({
	Size = UDim2.new(1, -28, 0, 24),
	Position = UDim2.fromOffset(14, 64),
	Text = "",
	TextSize = 15,
	TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Top,
	TextColor3 = UITheme.Colors.TextSecondary,
	ZIndex = 2,
	Parent = card,
})
local dots = Kit.new("Frame", {
	Size = UDim2.fromOffset(120, 12),
	Position = UDim2.new(0, 14, 1, -22),
	BackgroundTransparency = 1,
	ZIndex = 2,
	Parent = card,
})
Kit.list(dots, 6, true)

local skipButton = Kit.button({
	Size = UDim2.fromOffset(74, 28),
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -10, 0, 8),
	Text = "Skip",
	TextSize = 15,
	ZIndex = 3,
	Parent = card,
}, UITheme.Tags.DangerButton)

-- Where the card goes. Desktop/tablet: bottom-right above the TaskBar (as
-- designed). Phones (Layout "compact"): bottom-right would cover the side
-- menu and sit over the jump button, so it takes the NEXT goal bar's slot
-- (hidden during the tutorial) between the menu columns, under the HUD,
-- scaled to fit above the TaskBar; Skip grows to a 44px tap target.
local CARD_W, CARD_H = 370, 120
local function placeCard(m: any)
	if not m then
		return
	end
	if not m.compact then
		card.AnchorPoint = Vector2.new(1, 1)
		card.Position = UDim2.new(1, -14, 1, -150)
		Layout.setScale(card, 1)
		skipButton.Size = UDim2.fromOffset(74, 28)
		skipButton.AnchorPoint = Vector2.new(1, 0)
		skipButton.Position = UDim2.new(1, -10, 0, 8)
		bodyLabel.Size = UDim2.new(1, -28, 0, 24)
		return
	end
	local left = m.menu.x + m.menu.width + 6
	local right = m.side.x - m.side.width - 6
	local top = ((m.band and m.band.bottom) or m.event.bottom) + 6
	local k = math.min(1, (right - left) / CARD_W, (m.taskBar.top - 6 - top) / CARD_H)
	k = math.max(k, 0.6)
	card.AnchorPoint = Vector2.new(0.5, 0)
	card.Position = UDim2.fromOffset((left + right) / 2, top)
	Layout.setScale(card, k)
	local skipH = math.min(56, math.ceil(Layout.TOUCH_MIN / k))
	-- Skip moves to the bottom-right corner (beside the dots, under the
	-- short "why" line) so the tall button doesn't cover the title.
	skipButton.Size = UDim2.fromOffset(84, skipH)
	skipButton.AnchorPoint = Vector2.new(1, 1)
	skipButton.Position = UDim2.new(1, -8, 1, -6)
	bodyLabel.Size = UDim2.new(1, -120, 0, 24)
end
Layout.onChanged(placeCard)

local confirmingSkip = false
skipButton.Activated:Connect(function()
	Sound.play("click")
	if not confirmingSkip then
		confirmingSkip = true
		skipButton.Text = "Sure?"
		task.delay(3, function()
			confirmingSkip = false
			skipButton.Text = "Skip"
		end)
		return
	end
	actionRemote:FireServer("skip")
end)

-- Pointer: a pulsing gold ring + a bouncing hand that follow a GuiObject.
local ring = Kit.new("Frame", {
	Name = "PointerRing",
	BackgroundTransparency = 1,
	Visible = false,
	ZIndex = 40,
	Parent = screenGui,
})
local ringStroke = Kit.new("UIStroke", {
	Color = UITheme.Colors.Gold,
	Thickness = 4,
	ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	Parent = ring,
})
Kit.corner(ring, 14)
local hand = Kit.label({
	Name = "PointerHand",
	Size = UDim2.fromOffset(56, 56),
	AnchorPoint = Vector2.new(0.5, 1),
	Text = "👇",
	TextSize = 46,
	Visible = false,
	ZIndex = 41,
	Parent = screenGui,
})

---------------------------------------------------------------- world pointer (beam + marker)

local beam: Beam? = nil
local attach0: Attachment? = nil
local attach1: Attachment? = nil
local marker: BillboardGui? = nil
local worldTarget: BasePart? = nil

local function clearWorld()
	for _, item in { beam, attach0, attach1, marker } do
		if item then
			item:Destroy()
		end
	end
	beam, attach0, attach1, marker, worldTarget = nil, nil, nil, nil, nil
end

local function setWorldTarget(part: BasePart?)
	local root = localPlayer.Character and localPlayer.Character:FindFirstChild("HumanoidRootPart")
	if part == worldTarget and beam and attach0 and attach0.Parent == root then
		return
	end
	clearWorld()
	if not part or not root then
		return
	end
	worldTarget = part

	local a0 = Instance.new("Attachment")
	a0.Name = "TutorialBeamStart"
	a0.Position = Vector3.new(0, -1.5, 0)
	a0.Parent = root
	local a1 = Instance.new("Attachment")
	a1.Name = "TutorialBeamEnd"
	a1.Parent = part
	-- aim at the station's floor, not the middle of the prop
	a1.WorldPosition = Vector3.new(part.Position.X, root.Position.Y - 1.5, part.Position.Z)

	local b = Instance.new("Beam")
	b.Name = "TutorialBeam"
	b.Attachment0 = a0
	b.Attachment1 = a1
	b.FaceCamera = true
	b.Width0 = 1.6
	b.Width1 = 0.6
	b.Segments = 24
	b.CurveSize0 = 0
	b.CurveSize1 = 0
	b.LightEmission = 1
	b.LightInfluence = 0
	b.Color = ColorSequence.new(UITheme.Colors.Gold, UITheme.Colors.Magenta)
	b.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.6),
		NumberSequenceKeypoint.new(0.15, 0.15),
		NumberSequenceKeypoint.new(1, 0.1),
	})
	b.Parent = root

	local m = Instance.new("BillboardGui")
	m.Name = "TutorialMarker"
	m.Adornee = part
	m.Size = UDim2.fromOffset(90, 90)
	m.StudsOffsetWorldSpace = Vector3.new(0, 9, 0)
	m.AlwaysOnTop = true
	m.LightInfluence = 0
	m.ResetOnSpawn = false
	local arrow = Instance.new("TextLabel")
	arrow.Size = UDim2.fromScale(1, 1)
	arrow.BackgroundTransparency = 1
	arrow.Font = UITheme.Fonts.Display
	arrow.TextScaled = true
	arrow.Text = "👇"
	arrow.Parent = m
	m.Parent = playerGui

	beam, attach0, attach1, marker = b, a0, a1, m
end

---------------------------------------------------------------- target lookup

local function mogUi(): Instance?
	return playerGui:FindFirstChild("MogUI")
end

local function guiChild(...: string): GuiObject?
	local node = mogUi()
	for _, name in { ... } do
		node = node and node:FindFirstChild(name)
	end
	return if node and node:IsA("GuiObject") then node else nil
end

local function panelOpen(name: string): boolean
	local panel = guiChild(name)
	return panel ~= nil and panel.Visible
end

local function onScreen(gui: GuiObject?): boolean
	if not gui or gui.AbsoluteSize.X < 1 then
		return false
	end
	local node: Instance? = gui
	while node and node:IsA("GuiObject") do
		if not node.Visible then
			return false
		end
		node = node.Parent
	end
	return not (node and node:IsA("ScreenGui") and not node.Enabled)
end

local function findButtonWithText(root: Instance?, fragment: string): GuiObject?
	if not root then
		return nil
	end
	for _, item in root:GetDescendants() do
		if item:IsA("TextButton") and string.find(item.Text, fragment, 1, true) then
			return item
		end
	end
	return nil
end

-- World targets are found by their ProximityPrompts (TaskId / OpenPanel
-- attributes, see WorldBuilder), so renamed or zoned stations still work.
-- The scan is cached and refreshed every few seconds.
local SCAN_SECONDS = 5
local promptCache: { ProximityPrompt } = {}
local lastScan = -math.huge

local function prompts(): { ProximityPrompt }
	if os.clock() - lastScan > SCAN_SECONDS then
		lastScan = os.clock()
		table.clear(promptCache)
		local root = workspace:FindFirstChild("World") or workspace
		for _, item in root:GetDescendants() do
			if item:IsA("ProximityPrompt") and (item:GetAttribute("TaskId") or item:GetAttribute("OpenPanel")) then
				table.insert(promptCache, item)
			end
		end
	end
	return promptCache
end

local function nearestPromptPart(attribute: string, value: string): BasePart?
	local root = localPlayer.Character and localPlayer.Character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return nil
	end
	local best, bestDist = nil, math.huge
	for _, prompt in prompts() do
		local part = prompt.Parent
		if prompt:GetAttribute(attribute) == value and part and part:IsA("BasePart") and part:IsDescendantOf(workspace) then
			local dist = (part.Position - root.Position).Magnitude
			if dist < bestDist then
				best, bestDist = part, dist
			end
		end
	end
	return best
end

local function nearestStationPart(taskId: string): BasePart?
	return nearestPromptPart("TaskId", taskId)
end

local function capsuleMachinePart(): BasePart?
	return nearestPromptPart("OpenPanel", "Capsules")
end

-- Returns (gui to point at, world part to beam to) for the current step.
local function targetsFor(stepId: string?): (GuiObject?, BasePart?)
	if stepId == "grind" then
		return guiChild("TaskBar", "jaw_reps"), nearestStationPart("jaw_reps")
	elseif stepId == "capsule" then
		if panelOpen("Capsules") then
			return nil, nil
		end
		return guiChild("Menu", "Capsules"), capsuleMachinePart()
	elseif stepId == "equip" then
		if panelOpen("Auras") then
			return findButtonWithText(guiChild("Auras"), "Equip Best"), nil
		end
		return guiChild("Menu", "Auras"), nil
	elseif stepId == "quests" then
		return guiChild("Menu", "Quests"), nil
	end
	return nil, nil
end

---------------------------------------------------------------- render

local function renderCard()
	local s = state
	local active = s ~= nil and type(s.step) == "number" and s.step >= 1 and STEP_INFO[s.stepId] ~= nil
	card.Visible = active
	if not active or not s then
		return
	end
	local info = STEP_INFO[s.stepId]
	stepLabel.Text = ("TUTORIAL  %d/%d"):format(s.step, s.total or 4)
	titleLabel.Text = info.go .. CHEVRON .. info.act
	bodyLabel.Text = info.why
	Kit.clear(dots)
	for i = 1, s.total or 4 do
		local dot = Kit.new("Frame", {
			Size = UDim2.fromOffset(22, 10),
			LayoutOrder = i,
			BackgroundColor3 = if i < s.step then UITheme.Colors.Success elseif i == s.step then UITheme.Colors.Gold else UITheme.Colors.BackgroundLight,
			BorderSizePixel = 0,
			ZIndex = 2,
			Parent = dots,
		})
		Kit.corner(dot, 5)
	end
	Kit.pop(card, 0.8)
end

local function onState(newState)
	if type(newState) ~= "table" then
		return
	end
	local previous = state
	state = newState
	if newState.stepId ~= "quests" then
		questsReported = false
	end

	if type(newState.completed) == "string" then
		Sound.play("reward")
		Effects.toast(("✅ %s! %s"):format(DONE_LABEL[newState.completed] or "Step done", newState.rewardText or ""), "reward")
	end
	if newState.done and previous and not previous.done and type(newState.completed) == "string" then
		Effects.celebrate("TUTORIAL DONE!", "You're officially not chopped anymore 🗿", UITheme.Colors.Gold, "tierUp")
	end
	renderCard()
end

stateRemote.OnClientEvent:Connect(onState)

-- Pulse + bounce, target following, panel-open detection.
local pulseStart = os.clock()
local lastWorldCheck = 0
RunService.RenderStepped:Connect(function()
	local s = state
	local stepId = s and s.stepId
	if not stepId or not card.Visible then
		ring.Visible = false
		hand.Visible = false
		if worldTarget then
			clearWorld()
		end
		return
	end

	if stepId == "quests" and not questsReported and panelOpen("Quests") then
		questsReported = true
		actionRemote:FireServer("questsOpened")
	end

	local gui, part = targetsFor(stepId)
	if onScreen(gui) and gui then
		local t = os.clock() - pulseStart
		local pad = 6 + math.sin(t * 6) * 3
		ring.Position = UDim2.fromOffset(gui.AbsolutePosition.X - pad, gui.AbsolutePosition.Y - pad)
		ring.Size = UDim2.fromOffset(gui.AbsoluteSize.X + pad * 2, gui.AbsoluteSize.Y + pad * 2)
		ringStroke.Transparency = 0.15 + 0.35 * (0.5 + 0.5 * math.sin(t * 6))
		hand.Position = UDim2.fromOffset(gui.AbsolutePosition.X + gui.AbsoluteSize.X / 2, gui.AbsolutePosition.Y - 4 - math.abs(math.sin(t * 4)) * 12)
		ring.Visible = true
		hand.Visible = true
	else
		ring.Visible = false
		hand.Visible = false
	end

	-- World lookups walk the World folder; once a second is plenty.
	local now = os.clock()
	if now - lastWorldCheck > 1 or (part ~= worldTarget and part == nil) then
		lastWorldCheck = now
		setWorldTarget(part)
	end
	if marker then
		marker.StudsOffsetWorldSpace = Vector3.new(0, 9 + math.sin(now * 3) * 0.8, 0)
	end
end)

localPlayer.CharacterAdded:Connect(function()
	clearWorld() -- the old root (and its attachment) is gone
end)

-- Ask once; the server also pushes state on load.
actionRemote:FireServer("request")

return Tutorial
