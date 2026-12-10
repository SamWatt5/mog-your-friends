-- Daily streak (7-day calendar) + per-session playtime gifts. The menu
-- button shows a "!" badge whenever something is claimable, which is
-- the main pull to keep a session going "just one more gift".

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Format)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local RewardConfig = require(ReplicatedStorage.Shared.Config.RewardConfig)

local State = require(script.Parent.Parent.State)
local Kit = require(script.Parent.Kit)
local Art = require(script.Parent.Art)
local Panels = require(script.Parent.Panels)
local Sound = require(script.Parent.Parent.Sound)

local claimDailyRemote = Net.get("ClaimDaily")
local claimPlaytimeRemote = Net.get("ClaimPlaytime")
local requestRewardsRemote = Net.get("RequestRewards")

local RewardsPanel = {}
RewardsPanel.NAME = "Rewards"

local ICONS = { clout = "$", capsule = "💊", boost = "⚡" }

-- Real art per reward kind: the Clout coin / Standard capsule, the bolt
-- sticker for boosts. nil keeps the text icon above.
local function iconArt(kind: string): string?
	if kind == "clout" then
		return Art.get("currency", "Clout")
	elseif kind == "capsule" then
		return Art.get("capsule", "Standard")
	end
	return Art.emoji(ICONS[kind])
end

local claimableListeners: { (boolean) -> () } = {}

function RewardsPanel.onClaimableChanged(callback: (boolean) -> ())
	table.insert(claimableListeners, callback)
end

local function rewardText(reward): string
	if reward.kind == "clout" then
		return ("%s Clout+"):format(Format.abbreviate(reward.amount))
	end
	return reward.label
end

function RewardsPanel.init(_screenGui: ScreenGui)
	local _, content = Panels.create(RewardsPanel.NAME, "Rewards", Vector2.new(640, 470), function()
		requestRewardsRemote:FireServer()
	end)

	-------------------------------------------------------------- Daily
	Kit.label({
		Size = UDim2.new(1, 0, 0, 22),
		Text = "DAILY STREAK",
		TextSize = 17,
		Font = Enum.Font.GothamBlack,
		TextColor3 = UITheme.Colors.Gold,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = content,
	})
	local dailyRow = Kit.new("Frame", {
		Size = UDim2.new(1, 0, 0, 96),
		Position = UDim2.fromOffset(0, 26),
		BackgroundTransparency = 1,
		Parent = content,
	})
	local dailyLayout = Kit.list(dailyRow, 8, true)
	dailyLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center

	local dayCells = {}
	for day, reward in RewardConfig.daily do
		local cell = Kit.new("Frame", { Size = UDim2.fromOffset(78, 96), LayoutOrder = day, Parent = dailyRow }, UITheme.Tags.Card)
		cell:SetAttribute("KeepStroke", true) -- gold outline marks today over the card art
		local stroke = Kit.stroke(cell, UITheme.Colors.Violet, 1.5, 0.6)
		Kit.label({ Size = UDim2.new(1, 0, 0, 20), Position = UDim2.fromOffset(0, 4), Text = "Day " .. day, TextSize = 12, TextColor3 = UITheme.Colors.TextSecondary, Parent = cell })
		Kit.icon({ Size = UDim2.new(1, 0, 0, 34), Position = UDim2.fromOffset(0, 24), TextSize = 30, TextColor3 = UITheme.Colors.Gold, Parent = cell }, iconArt(reward.kind), ICONS[reward.kind])
		Kit.label({ Size = UDim2.new(1, -6, 0, 32), Position = UDim2.fromOffset(3, 60), Text = rewardText(reward), TextSize = 11, TextWrapped = true, Parent = cell })
		dayCells[day] = { cell = cell, stroke = stroke }
	end

	local dailyButton = Kit.button({
		Size = UDim2.fromOffset(260, 46),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 128),
		Text = "Claim Daily",
		TextSize = 20,
		Parent = content,
	}, nil, function()
		claimDailyRemote:FireServer()
		Sound.play("reward")
	end)

	-------------------------------------------------------------- Playtime
	Kit.label({
		Size = UDim2.new(1, 0, 0, 22),
		Position = UDim2.fromOffset(0, 186),
		Text = "PLAYTIME GIFTS  ·  now in 🎁 Gifts on the right",
		TextSize = 17,
		Font = Enum.Font.GothamBlack,
		TextColor3 = UITheme.Colors.Gold,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = content,
	})
	local giftGrid = Kit.new("Frame", {
		Size = UDim2.new(1, 0, 1, -214),
		Position = UDim2.fromOffset(0, 214),
		BackgroundTransparency = 1,
		Parent = content,
	})
	Kit.new("UIGridLayout", {
		CellSize = UDim2.fromOffset(112, 96),
		CellPadding = UDim2.fromOffset(10, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Parent = giftGrid,
	})

	Kit.button({
		Size = UDim2.fromOffset(240, 52),
		Text = "🎁 Open Gifts",
		TextSize = 22,
		LayoutOrder = 0,
		Parent = giftGrid,
	}, UITheme.Tags.PrimaryButton, function()
		Panels.open("Gifts")
	end)

	local giftButtons = {}
	for index, gift in RewardConfig.playtime do
		local button = Kit.button({ Text = "", LayoutOrder = index, Parent = giftGrid }, UITheme.Tags.ToggleButton, function()
			claimPlaytimeRemote:FireServer(index)
		end)
		Kit.icon({ Size = UDim2.new(1, 0, 0, 34), Position = UDim2.fromOffset(0, 6), TextSize = 28, TextColor3 = UITheme.Colors.Gold, Parent = button }, iconArt(gift.reward.kind), ICONS[gift.reward.kind])
		Kit.label({ Size = UDim2.new(1, -6, 0, 28), Position = UDim2.fromOffset(3, 40), Text = rewardText(gift.reward), TextSize = 11, TextWrapped = true, Parent = button })
		local status = Kit.label({ Size = UDim2.new(1, 0, 0, 20), Position = UDim2.new(0, 0, 1, -26), Text = "", TextSize = 15, Parent = button })
		giftButtons[index] = { button = button, status = status, minutes = gift.minutes }
	end

	-------------------------------------------------------------- State
	local function sessionSeconds(state): number
		return state.sessionSeconds + (os.clock() - state.receivedAt)
	end

	local lastClaimable = nil
	local function refresh()
		local state = State.get("rewards")
		if not state then
			return
		end
		local claimable = state.canClaimDaily

		-- Streak cells: past days dimmed with a check, today highlighted.
		local todayDay = ((state.streak - 1) % #RewardConfig.daily) + 1
		for day, refs in dayCells do
			local isToday = day == todayDay and state.canClaimDaily
			local done = day < todayDay or (day == todayDay and not state.canClaimDaily)
			refs.stroke.Color = isToday and UITheme.Colors.Gold or UITheme.Colors.Violet
			refs.stroke.Transparency = isToday and 0 or 0.6
			refs.stroke.Thickness = isToday and 3 or 1.5
			refs.cell.BackgroundTransparency = done and 0.6 or 0.1
		end
		dailyButton.Active = state.canClaimDaily
		if dailyButton:GetAttribute("Claimable") ~= state.canClaimDaily then
			dailyButton:SetAttribute("Claimable", state.canClaimDaily)
			Kit.setVariant(dailyButton, if state.canClaimDaily then UITheme.Tags.PrimaryButton else UITheme.Tags.ToggleButton)
		end
		dailyButton.Text = state.canClaimDaily and ("Claim Day %d!"):format(todayDay)
			or ("Next in %s"):format(Format.duration(state.secondsUntilNextDaily - (os.clock() - state.receivedAt)))

		local claimedSet = {}
		for _, index in state.playtimeClaimed do
			claimedSet[index] = true
		end
		local elapsed = sessionSeconds(state)
		for index, refs in giftButtons do
			local remaining = refs.minutes * 60 - elapsed
			if claimedSet[index] then
				refs.status.Text = "Claimed ✔"
				refs.status.TextColor3 = UITheme.Colors.TextSecondary
				refs.button.BackgroundTransparency = 0.6
			elseif remaining <= 0 then
				refs.status.Text = "CLAIM!"
				refs.status.TextColor3 = UITheme.Colors.Success
				refs.button.BackgroundTransparency = 0
				claimable = true
			else
				refs.status.Text = Format.duration(remaining)
				refs.status.TextColor3 = UITheme.Colors.TextSecondary
				refs.button.BackgroundTransparency = 0
			end
		end

		if claimable ~= lastClaimable then
			lastClaimable = claimable
			for _, callback in claimableListeners do
				callback(claimable)
			end
		end
	end

	State.observe("rewards", refresh)
	task.spawn(function()
		while true do
			task.wait(1)
			refresh()
		end
	end)
end

return RewardsPanel
