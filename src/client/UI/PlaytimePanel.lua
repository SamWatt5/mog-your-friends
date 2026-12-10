-- "Gifts" panel: session playtime gift boxes with live countdowns. Ready
-- gifts glow and wiggle; the server (PlaytimeService) checks the time again
-- on every claim.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Format)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local PlaytimeConfig = require(ReplicatedStorage.Shared.Config.PlaytimeConfig)

local Kit = require(script.Parent.Kit)
local Art = require(script.Parent.Art)
local Panels = require(script.Parent.Panels)
local Sound = require(script.Parent.Parent.Sound)

local requestRemote = Net.get("RequestGifts")
local stateRemote = Net.get("GiftsState")
local claimRemote = Net.get("ClaimGift")

local PlaytimePanel = {}
PlaytimePanel.NAME = "Gifts"

local claimableListeners: { (boolean) -> () } = {}

function PlaytimePanel.onClaimableChanged(callback: (boolean) -> ())
	table.insert(claimableListeners, callback)
end

type Cell = {
	button: TextButton,
	icon: TextLabel,
	status: TextLabel,
	glow: Frame,
	glowTween: Tween?,
	wiggle: Tween?,
	state: string?,
}

function PlaytimePanel.init(_screenGui: ScreenGui)
	local _, content = Panels.create(PlaytimePanel.NAME, "Gifts", Vector2.new(600, 430), function()
		requestRemote:FireServer()
	end)

	local header = Kit.label({
		Size = UDim2.new(1, 0, 0, 24),
		Text = "Stay online to unlock free gifts!",
		TextSize = 18,
		TextColor3 = UITheme.Colors.Gold,
		Parent = content,
	})
	Kit.textStroke(header, 2)

	local grid = Kit.new("Frame", {
		Size = UDim2.new(1, 0, 1, -96),
		Position = UDim2.fromOffset(0, 32),
		BackgroundTransparency = 1,
		Parent = content,
	})
	Kit.new("UIGridLayout", {
		CellSize = UDim2.fromOffset(124, 130),
		CellPadding = UDim2.fromOffset(12, 12),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Parent = grid,
	})

	local giftsState = nil
	local cells: { Cell } = {}

	for index, gift in PlaytimeConfig.gifts do
		-- Holder carries the glow behind the button (the button's own art covers its background).
		local holder = Kit.new("Frame", { LayoutOrder = index, BackgroundTransparency = 1, Parent = grid })
		local glow = Kit.new("Frame", {
			Name = "Glow",
			Size = UDim2.new(1, 10, 1, 10),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			BackgroundColor3 = UITheme.Colors.Gold,
			BackgroundTransparency = 1,
			ZIndex = 0,
			Parent = holder,
		})
		Kit.corner(glow, 20)
		local button = Kit.button({
			Size = UDim2.fromScale(1, 1),
			Text = "",
			ZIndex = 1,
			Parent = holder,
		}, UITheme.Tags.ToggleButton, function()
			claimRemote:FireServer(index)
		end)
		local timeLabel = Kit.label({
			Size = UDim2.new(1, 0, 0, 18),
			Position = UDim2.fromOffset(0, 6),
			Text = gift.minutes .. " MIN",
			TextSize = 14,
			TextColor3 = UITheme.Colors.TextSecondary,
			ZIndex = 3,
			Parent = button,
		})
		Kit.textStroke(timeLabel, 1.5)
		local icon = Kit.label({
			Size = UDim2.fromOffset(52, 46),
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 24),
			Text = "🎁",
			TextSize = 40,
			ZIndex = 3,
			Parent = button,
		})
		Art.setEmoji(icon, "🎁")
		local label = Kit.label({
			Size = UDim2.new(1, -8, 0, 18),
			Position = UDim2.fromOffset(4, 72),
			Text = gift.icon .. " " .. gift.label,
			TextSize = 13,
			TextScaled = true,
			ZIndex = 3,
			Parent = button,
		})
		Kit.new("UITextSizeConstraint", { MaxTextSize = 14, Parent = label })
		Kit.textStroke(label, 1.5)
		local status = Kit.label({
			Size = UDim2.new(1, 0, 0, 24),
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 0, 1, -6),
			Text = "",
			TextSize = 18,
			ZIndex = 3,
			Parent = button,
		})
		Kit.textStroke(status, 2)
		cells[index] = { button = button, icon = icon, status = status, glow = glow, state = nil }
	end

	local claimAll = Kit.button({
		Size = UDim2.fromOffset(240, 50),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -2),
		Text = "Claim All",
		TextSize = 22,
		Visible = false,
		Parent = content,
	}, UITheme.Tags.PrimaryButton, function()
		for index, cell in cells do
			if cell.state == "ready" then
				claimRemote:FireServer(index)
			end
		end
		Sound.play("reward")
	end)

	local function setCellState(cell: Cell, state: string)
		if cell.state == state then
			return
		end
		cell.state = state
		if cell.glowTween then
			cell.glowTween:Cancel()
			cell.glowTween = nil
		end
		if cell.wiggle then
			cell.wiggle:Cancel()
			cell.wiggle = nil
		end
		cell.icon.Rotation = 0
		cell.glow.BackgroundTransparency = 1
		if state == "ready" then
			Kit.setVariant(cell.button, UITheme.Tags.PrimaryButton)
			cell.button.BackgroundTransparency = 0
			cell.status.Text = "CLAIM!"
			cell.status.TextColor3 = UITheme.Colors.Gold
			cell.glow.BackgroundTransparency = 0.6
			cell.glowTween = TweenService:Create(
				cell.glow,
				TweenInfo.new(0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
				{ BackgroundTransparency = 0.05 }
			)
			cell.glowTween:Play()
			cell.icon.Rotation = -8
			cell.wiggle = TweenService:Create(
				cell.icon,
				TweenInfo.new(0.25, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
				{ Rotation = 8 }
			)
			cell.wiggle:Play()
		elseif state == "claimed" then
			Kit.setVariant(cell.button, UITheme.Tags.ToggleButton)
			cell.button.BackgroundTransparency = 0.6
			cell.status.Text = "Claimed ✔"
			cell.status.TextColor3 = UITheme.Colors.TextSecondary
			Art.setEmoji(cell.icon, "📦")
		else
			Kit.setVariant(cell.button, UITheme.Tags.ToggleButton)
			cell.button.BackgroundTransparency = 0
			cell.status.TextColor3 = UITheme.Colors.TextPrimary
			Art.setEmoji(cell.icon, "🎁")
		end
		if state ~= "claimed" then
			Art.setEmoji(cell.icon, "🎁")
		end
	end

	local lastClaimable: boolean? = nil
	local function refresh()
		if not giftsState then
			return
		end
		local elapsed = workspace:GetServerTimeNow() - giftsState.sessionStart
		local claimedSet = {}
		for _, index in giftsState.claimed do
			claimedSet[index] = true
		end
		local anyReady = false
		for index, gift in PlaytimeConfig.gifts do
			local cell = cells[index]
			local remaining = gift.minutes * 60 - elapsed
			if claimedSet[index] then
				setCellState(cell, "claimed")
			elseif remaining <= 0 then
				setCellState(cell, "ready")
				anyReady = true
			else
				setCellState(cell, "waiting")
				cell.status.Text = Format.duration(remaining)
			end
		end
		claimAll.Visible = anyReady
		if anyReady ~= lastClaimable then
			lastClaimable = anyReady
			for _, callback in claimableListeners do
				task.spawn(callback, anyReady)
			end
		end
	end

	stateRemote.OnClientEvent:Connect(function(state)
		if type(state) == "table" and type(state.sessionStart) == "number" then
			local before = giftsState
			giftsState = state
			if before and #state.claimed > #before.claimed then
				Sound.play("pop")
			end
			refresh()
		end
	end)
	requestRemote:FireServer()

	task.spawn(function()
		while true do
			task.wait(1)
			refresh()
		end
	end)
end

return PlaytimePanel
