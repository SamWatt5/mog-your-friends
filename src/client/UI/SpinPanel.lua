-- "Spin" panel: the Daily Spin Wheel. The wheel is drawn from plain frames
-- (each colored wedge is a fan of thin rotated bars, with dark spokes over
-- the seams and a gold rim with blinking bulbs), so it needs no image.
-- The server (SpinService) picks the prize; the client only animates a
-- decelerating spin that lands on the server's segment, ticking on every
-- segment that passes the pointer. Odds are listed beside the wheel.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Format)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local SpinConfig = require(ReplicatedStorage.Shared.Config.SpinConfig)

local Kit = require(script.Parent.Kit)
local Art = require(script.Parent.Art)
local Panels = require(script.Parent.Panels)
local Effects = require(script.Parent.Effects)
local Sound = require(script.Parent.Parent.Sound)

local requestStateRemote = Net.get("RequestSpinState")
local stateRemote = Net.get("SpinState")
local spinRemote = Net.get("Spin")
local resultRemote = Net.get("SpinResult")
local grantedRemote = Net.get("SpinGranted")

local SpinPanel = {}
SpinPanel.NAME = "Spin"

local RADIUS = 160
local RAY_STEP = 2 -- degrees between wedge bars
local RAY_WIDTH = 7
local SPOKE_WIDTH = 8
local EXTRA_TURNS = 6
local SPIN_TIME = SpinConfig.SPIN_SECONDS - 0.3 -- land just before the server pays

local claimableListeners: { (boolean) -> () } = {}

function SpinPanel.onClaimableChanged(callback: (boolean) -> ())
	table.insert(claimableListeners, callback)
end

local segments = SpinConfig.segments
local SEGMENT_ANGLE = 360 / #segments

-- Direction (clockwise from straight up) as a pixel offset from the centre.
local function polar(angle: number, distance: number): UDim2
	local rad = math.rad(angle)
	return UDim2.new(0.5, math.sin(rad) * distance, 0.5, -math.cos(rad) * distance)
end

-- A bar from the centre out to `length` pointing at `angle`.
local function bar(parent: Instance, angle: number, length: number, width: number, color: Color3, z: number)
	return Kit.new("Frame", {
		Size = UDim2.fromOffset(width, length),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = polar(angle, length / 2),
		Rotation = angle,
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		ZIndex = z,
		Parent = parent,
	})
end

local function buildWheel(parent: Instance): (Frame, { Frame })
	local holder = Kit.new("Frame", {
		Name = "WheelHolder",
		Size = UDim2.fromOffset(RADIUS * 2, RADIUS * 2),
		Position = UDim2.fromOffset(14, 34),
		BackgroundTransparency = 1,
		ZIndex = 22,
		Parent = parent,
	})

	-- Dark backing disc + outer outline.
	local backing = Kit.new("Frame", {
		Size = UDim2.new(1, 22, 1, 22),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = UITheme.Colors.Outline,
		ZIndex = 22,
		Parent = holder,
	})
	Kit.corner(backing, 999)

	local wheel = Kit.new("Frame", {
		Name = "Wheel",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 23,
		Parent = holder,
	})

	-- Colored wedges: a fan of thin bars per segment. Segment i is centred
	-- at (i - 1) * SEGMENT_ANGLE.
	local steps = math.ceil(SEGMENT_ANGLE / RAY_STEP)
	local step = SEGMENT_ANGLE / steps
	for index, segment in segments do
		local centre = (index - 1) * SEGMENT_ANGLE
		local start = centre - SEGMENT_ANGLE / 2
		local light = segment.color:Lerp(Color3.new(1, 1, 1), 0.18)
		for k = 0, steps - 1 do
			-- Slightly lighter toward the middle of each wedge for a glossy look.
			local t = math.abs((k + 0.5) / steps - 0.5) * 2
			bar(wheel, start + (k + 0.5) * step, RADIUS, RAY_WIDTH, light:Lerp(segment.color, t), 23)
		end
	end
	-- Spokes over the seams hide the bars' overlap.
	for index = 1, #segments do
		bar(wheel, (index - 1) * SEGMENT_ANGLE - SEGMENT_ANGLE / 2, RADIUS, SPOKE_WIDTH, UITheme.Colors.Outline, 24)
	end
	-- Prize labels, reading outward.
	for index, segment in segments do
		local angle = (index - 1) * SEGMENT_ANGLE
		local tag = Kit.new("Frame", {
			Size = UDim2.fromOffset(64, 64),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = polar(angle, RADIUS * 0.64),
			Rotation = angle,
			BackgroundTransparency = 1,
			ZIndex = 25,
			Parent = wheel,
		})
		local segmentIcon = Kit.label({
			Size = UDim2.new(1, 0, 0, 34),
			Text = segment.icon,
			TextSize = if segment.mega then 32 else 26,
			ZIndex = 25,
			Parent = tag,
		})
		Art.setEmoji(segmentIcon, segment.icon)
		local text = Kit.label({
			Size = UDim2.new(1, 10, 0, 18),
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 34),
			Text = segment.label,
			TextSize = if segment.mega then 17 else 14,
			TextColor3 = Color3.new(1, 1, 1),
			ZIndex = 25,
			Parent = tag,
		})
		Kit.textStroke(text, 2)
	end

	-- Gold rim (static) with bulbs at the seams.
	local rim = Kit.new("Frame", {
		Size = UDim2.new(1, 6, 1, 6),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 1,
		ZIndex = 27,
		Parent = holder,
	})
	Kit.corner(rim, 999)
	Kit.stroke(rim, UITheme.Colors.Gold, 7)
	local bulbs = {}
	for index = 1, #segments do
		local bulb = Kit.new("Frame", {
			Size = UDim2.fromOffset(12, 12),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = polar((index - 1) * SEGMENT_ANGLE - SEGMENT_ANGLE / 2, RADIUS + 3),
			BackgroundColor3 = Color3.new(1, 1, 1),
			ZIndex = 28,
			Parent = holder,
		})
		Kit.corner(bulb, 6)
		Kit.stroke(bulb, UITheme.Colors.Outline, 1.5)
		table.insert(bulbs, bulb)
	end

	-- Hub.
	local hub = Kit.new("Frame", {
		Size = UDim2.fromOffset(62, 62),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = UITheme.Colors.Gold,
		ZIndex = 28,
		Parent = holder,
	})
	Kit.corner(hub, 31)
	Kit.stroke(hub, UITheme.Colors.Outline, 4)
	Kit.new("UIGradient", {
		Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(200, 150, 40)),
		Rotation = 90,
		Parent = hub,
	})
	local hubLabel = Kit.label({ Size = UDim2.fromScale(1, 1), Text = "🗿", TextSize = 30, ZIndex = 29, Parent = hub })
	hubLabel.Name = "HubLabel"
	local hubArt = Art.setEmoji(hubLabel, "🗿")
	if hubArt then -- keep the sticker inside the round hub
		hubArt.Size = UDim2.fromScale(0.78, 0.78)
		hubArt.AnchorPoint = Vector2.new(0.5, 0.5)
		hubArt.Position = UDim2.fromScale(0.5, 0.5)
	end

	-- Pointer: a gold diamond poking into the top of the wheel.
	local pointer = Kit.new("Frame", {
		Name = "Pointer",
		Size = UDim2.fromOffset(30, 30),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, -4),
		Rotation = 45,
		BackgroundColor3 = UITheme.Colors.Magenta,
		ZIndex = 30,
		Parent = holder,
	})
	Kit.corner(pointer, 5)
	Kit.stroke(pointer, UITheme.Colors.Outline, 3)
	Kit.new("UIGradient", {
		Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(170, 170, 170)),
		Rotation = 45,
		Parent = pointer,
	})

	return wheel, bulbs
end

function SpinPanel.init(_screenGui: ScreenGui)
	local _, content = Panels.create(SpinPanel.NAME, "Spin Wheel", Vector2.new(720, 470), function()
		requestStateRemote:FireServer()
	end)

	local wheel, bulbs = buildWheel(content)

	-------------------------------------------------------------- right column
	local right = Kit.new("Frame", {
		Size = UDim2.new(1, -RADIUS * 2 - 46, 1, 0),
		Position = UDim2.new(0, RADIUS * 2 + 46, 0, 0),
		BackgroundTransparency = 1,
		ZIndex = 21,
		Parent = content,
	})

	local spinsLabel = Kit.label({
		Size = UDim2.new(1, 0, 0, 28),
		Text = "",
		TextSize = 22,
		TextColor3 = UITheme.Colors.Gold,
		ZIndex = 22,
		Parent = right,
	})
	Kit.textStroke(spinsLabel, 2)
	local timerLabel = Kit.label({
		Size = UDim2.new(1, 0, 0, 20),
		Position = UDim2.fromOffset(0, 28),
		Text = "",
		TextSize = 15,
		TextColor3 = UITheme.Colors.TextSecondary,
		ZIndex = 22,
		Parent = right,
	})
	Kit.textStroke(timerLabel, 1.5)
	local playtimeLabel = Kit.label({
		Size = UDim2.new(1, 0, 0, 20),
		Position = UDim2.fromOffset(0, 48),
		Text = "",
		TextSize = 14,
		TextColor3 = UITheme.Colors.TextSecondary,
		ZIndex = 22,
		Parent = right,
	})
	Kit.textStroke(playtimeLabel, 1.5)

	local oddsTitle = Kit.label({
		Size = UDim2.new(1, 0, 0, 20),
		Position = UDim2.fromOffset(0, 74),
		Text = "PRIZES & ODDS",
		TextSize = 15,
		TextColor3 = UITheme.Colors.Gold,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 22,
		Parent = right,
	})
	Kit.textStroke(oddsTitle, 1.5)
	local odds = Kit.scroll({
		Size = UDim2.new(1, 0, 1, -170),
		Position = UDim2.fromOffset(0, 96),
		ZIndex = 22,
		Parent = right,
	})
	Kit.list(odds, 3)
	for index, segment in segments do
		local row = Kit.new("Frame", {
			Size = UDim2.new(1, -8, 0, 24),
			LayoutOrder = index,
			BackgroundTransparency = 1,
			ZIndex = 22,
			Parent = odds,
		})
		local swatch = Kit.new("Frame", {
			Size = UDim2.fromOffset(14, 14),
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 2, 0.5, 0),
			BackgroundColor3 = segment.color,
			ZIndex = 22,
			Parent = row,
		})
		Kit.corner(swatch, 4)
		Kit.stroke(swatch, UITheme.Colors.Outline, 1.5)
		local name = Kit.label({
			Size = UDim2.new(1, -86, 1, 0),
			Position = UDim2.fromOffset(22, 0),
			Text = segment.icon .. " " .. segment.label,
			TextSize = 15,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = if segment.mega then UITheme.Colors.Gold else UITheme.Colors.TextPrimary,
			ZIndex = 22,
			Parent = row,
		})
		Kit.textStroke(name, 1.5)
		local pct = Kit.label({
			Size = UDim2.fromOffset(60, 24),
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, 0, 0, 0),
			Text = ("%s%%"):format(tostring(SpinConfig.percent(index))),
			TextSize = 15,
			TextXAlignment = Enum.TextXAlignment.Right,
			ZIndex = 22,
			Parent = row,
		})
		Kit.textStroke(pct, 1.5)
	end

	local spinButton: TextButton
	local resultLabel = Kit.label({
		Size = UDim2.new(1, 0, 0, 22),
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, -62),
		Text = "",
		TextSize = 16,
		TextWrapped = true,
		TextColor3 = UITheme.Colors.Gold,
		ZIndex = 22,
		Parent = right,
	})
	Kit.textStroke(resultLabel, 2)

	-------------------------------------------------------------- state
	local spinState = nil
	local animating = false
	local pendingIndex: number? = nil
	local grantedSummary: string? = nil
	local lastClaimable: boolean? = nil

	local function canSpin(): boolean
		if not spinState then
			return false
		end
		local freeReady = spinState.freeReady or workspace:GetServerTimeNow() >= spinState.nextFreeAt
		return freeReady or (spinState.spins or 0) > 0
	end

	local function refresh()
		if not spinState then
			return
		end
		local now = workspace:GetServerTimeNow()
		local freeReady = spinState.freeReady or now >= spinState.nextFreeAt
		local spins = spinState.spins or 0
		spinsLabel.Text = if freeReady then "🎁 FREE SPIN READY!" else ("🎡 %d spin%s"):format(spins, if spins == 1 then "" else "s")
		timerLabel.Text = if freeReady then ("+ %d bonus spin%s banked"):format(spins, if spins == 1 then "" else "s")
			else "Free spin in " .. Format.duration(spinState.nextFreeAt - now)
		playtimeLabel.Text = "+1 spin in " .. Format.duration(spinState.playtimeSpinAt - now) .. " of playtime"

		local ready = canSpin()
		if not animating then
			spinButton.Text = if ready then "SPIN!" else "No spins"
			local want = if ready then UITheme.Tags.PrimaryButton else UITheme.Tags.ToggleButton
			if spinButton:GetAttribute("Variant") ~= want then
				spinButton:SetAttribute("Variant", want)
				Kit.setVariant(spinButton, want)
			end
		end
		if ready ~= lastClaimable then
			lastClaimable = ready
			for _, callback in claimableListeners do
				task.spawn(callback, ready)
			end
		end
	end

	spinButton = Kit.button({
		Size = UDim2.new(1, -10, 0, 54),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -4),
		Text = "SPIN!",
		TextSize = 26,
		ZIndex = 22,
		Parent = right,
	}, UITheme.Tags.PrimaryButton, function()
		if animating then
			return
		end
		if not canSpin() then
			Sound.play("error")
			Effects.toast("No spins left! Play longer or come back tomorrow.", "error")
			return
		end
		animating = true -- locked until the result arrives (or times out)
		spinButton.Text = "..."
		spinRemote:FireServer()
		task.delay(4, function()
			if animating and pendingIndex == nil then
				animating = false
				refresh()
			end
		end)
	end)

	local function showWin(index: number)
		local segment = segments[index]
		local summary = grantedSummary or (segment.icon .. " " .. segment.label)
		resultLabel.Text = "You won: " .. summary
		Kit.pop(resultLabel, 0.4)
		if segment.mega then
			Effects.celebrate("MEGA PRIZE!!", summary, segment.color, "legendary")
		else
			Sound.play("reward")
			Effects.toast("🎡 " .. summary, "reward")
		end
		local holder = wheel.Parent :: GuiObject
		local centre = holder.AbsolutePosition + holder.AbsoluteSize / 2
		Effects.floatText(segment.icon .. " " .. segment.label, segment.color, UDim2.fromOffset(centre.X, centre.Y - 30))
	end

	local function play(index: number)
		pendingIndex = index
		grantedSummary = nil
		animating = true
		resultLabel.Text = ""
		spinButton.Text = "Spinning..."
		Sound.play("open")

		-- Land segment `index` under the top pointer, a little off-centre.
		local current = wheel.Rotation % 360
		wheel.Rotation = current
		local jitter = (math.random() - 0.5) * SEGMENT_ANGLE * 0.6
		local landing = (-(index - 1) * SEGMENT_ANGLE + jitter) % 360
		local delta = (landing - current) % 360
		local target = current + 360 * EXTRA_TURNS + delta

		local tween = TweenService:Create(wheel, TweenInfo.new(SPIN_TIME, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
			Rotation = target,
		})

		-- Tick on every seam that passes the pointer; blink the bulbs.
		local lastSeam = math.floor((current + SEGMENT_ANGLE / 2) / SEGMENT_ANGLE)
		local blink = 0
		local connection = RunService.RenderStepped:Connect(function(dt)
			local seam = math.floor((wheel.Rotation + SEGMENT_ANGLE / 2) / SEGMENT_ANGLE)
			if seam ~= lastSeam then
				lastSeam = seam
				Sound.play("click")
			end
			blink += dt
			local phase = math.floor(blink * 8) % 2
			for i, bulb in bulbs do
				bulb.BackgroundColor3 = if (i + phase) % 2 == 0 then UITheme.Colors.Gold else Color3.new(1, 1, 1)
			end
		end)
		tween:Play()
		tween.Completed:Wait()
		connection:Disconnect()
		for _, bulb in bulbs do
			bulb.BackgroundColor3 = Color3.new(1, 1, 1)
		end

		-- Wait (briefly) for the server's payout text so the toast shows the real Clout.
		local waited = 0
		while not grantedSummary and waited < 2 do
			waited += task.wait(0.1)
		end
		showWin(index)
		pendingIndex = nil
		animating = false
		refresh()
	end

	resultRemote.OnClientEvent:Connect(function(index: any, reason: string?)
		if type(index) ~= "number" or not segments[index] then
			animating = false
			if reason == "noSpins" then
				Effects.toast("No spins left! Play longer or come back tomorrow.", "error")
			end
			refresh()
			return
		end
		if not Panels.isOpen(SpinPanel.NAME) then
			Panels.open(SpinPanel.NAME)
		end
		task.spawn(play, index)
	end)

	grantedRemote.OnClientEvent:Connect(function(index: number, summary: string)
		if index == pendingIndex then
			grantedSummary = summary
		else
			-- Panel was closed / reopened mid-spin: still tell them.
			Effects.toast("🎡 " .. tostring(summary), "reward")
		end
	end)

	stateRemote.OnClientEvent:Connect(function(state)
		if type(state) == "table" then
			spinState = state
			refresh()
		end
	end)
	requestStateRemote:FireServer()

	task.spawn(function()
		while true do
			task.wait(1)
			refresh()
		end
	end)
end

return SpinPanel
