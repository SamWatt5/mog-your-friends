-- Trading UI: incoming invite prompt, then an offer-building panel once
-- a session is live. Mirrors InventoryPanel's "always re-render from the
-- server's authoritative state" approach -- clicking an inventory row
-- just asks the server to change the offer via SetTradeOffer, and the
-- displayed offer always comes back from TradeOfferUpdated.
--
-- Assumption: TradeOfferUpdated never includes the partner's UserId (see
-- TradingService.lua), so the partner's name is only known here when the
-- session started from an incoming TradeInvite. A trade started by the
-- local player via NearbyInteractionController's "Trade Request" button
-- just shows "Trade Partner" generically -- fine for now, revisit if
-- that's confusing in practice.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Net = require(ReplicatedStorage.Shared.Net)
local AuraUtil = require(ReplicatedStorage.Shared.AuraUtil)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local Kit = require(script.Parent.Kit)

local tradeInviteRemote = Net.get("TradeInvite")
local requestTradeRemote = Net.get("RequestTrade")
local setTradeOfferRemote = Net.get("SetTradeOffer")
local tradeOfferUpdatedRemote = Net.get("TradeOfferUpdated")
local lockTradeOfferRemote = Net.get("LockTradeOffer")
local cancelTradeRemote = Net.get("CancelTrade")
local tradeResultRemote = Net.get("TradeResult")
local requestInventoryRemote = Net.get("RequestInventory")
local inventoryDataRemote = Net.get("InventoryData")

local TradingPanel = {}

local RESULT_BANNER_SECONDS = 3

-- Builds a flat list containing `count` copies of auraId, keeping every
-- other id from `list` untouched -- used to add/remove one unit of an
-- aura from the local offer before sending it back to the server.
local function withCount(list: { string }, auraId: string, count: number): { string }
	local result = {}
	for _, id in list do
		if id ~= auraId then
			table.insert(result, id)
		end
	end
	for _ = 1, count do
		table.insert(result, auraId)
	end
	return result
end

local function countOf(list: { string }, auraId: string): number
	local n = 0
	for _, id in list do
		if id == auraId then
			n += 1
		end
	end
	return n
end

local function groupCounts(list: { string }): { [string]: number }
	local counts = {}
	for _, id in list do
		counts[id] = (counts[id] or 0) + 1
	end
	return counts
end

function TradingPanel.init(screenGui: ScreenGui)
	-- Incoming invite prompt.
	local invite = Instance.new("Frame")
	invite.Name = "TradeInvite"
	invite.Size = UDim2.new(0, 320, 0, 116)
	invite.Position = UDim2.new(0.5, -160, 0.2, 0)
	invite.Visible = false
	invite.ZIndex = 60
	invite.Parent = screenGui
	UITheme.tag(invite, UITheme.Tags.Panel)

	local inviteLabel = Instance.new("TextLabel")
	inviteLabel.Size = UDim2.new(1, -24, 0, 50)
	inviteLabel.Position = UDim2.new(0, 12, 0, 6)
	inviteLabel.BackgroundTransparency = 1
	inviteLabel.Font = UITheme.Fonts.Display
	inviteLabel.TextSize = 18
	inviteLabel.TextWrapped = true
	inviteLabel.TextColor3 = UITheme.Colors.TextPrimary
	inviteLabel.ZIndex = 61
	inviteLabel.Parent = invite

	local acceptButton = Instance.new("TextButton")
	acceptButton.Size = UDim2.new(0.5, -18, 0, 44)
	acceptButton.Position = UDim2.new(0, 12, 0, 60)
	acceptButton.TextSize = 18
	acceptButton.Text = "Accept"
	acceptButton.ZIndex = 61
	acceptButton.Parent = invite
	UITheme.tag(acceptButton, UITheme.Tags.PrimaryButton)

	local declineButton = Instance.new("TextButton")
	declineButton.Size = UDim2.new(0.5, -18, 0, 44)
	declineButton.Position = UDim2.new(0.5, 6, 0, 60)
	declineButton.TextSize = 18
	declineButton.Text = "Decline"
	declineButton.ZIndex = 61
	declineButton.Parent = invite
	UITheme.tag(declineButton, UITheme.Tags.DangerButton)

	-- Trade panel (visible once a session is live).
	local panel = Instance.new("Frame")
	panel.Name = "TradingPanel"
	panel.Size = UDim2.new(0, 460, 0, 400)
	panel.Position = UDim2.new(0.5, -230, 0.5, -200)
	panel.Visible = false
	panel.ZIndex = 55
	panel.Parent = screenGui
	UITheme.tag(panel, UITheme.Tags.Panel)

	local panelTitle = Instance.new("TextLabel")
	panelTitle.Size = UDim2.new(1, 0, 0, 34)
	panelTitle.Position = UDim2.new(0, 0, 0, 6)
	panelTitle.TextSize = 24
	panelTitle.BackgroundTransparency = 1
	panelTitle.Text = "Trade with Trade Partner"
	panelTitle.ZIndex = 56
	panelTitle.Parent = panel
	UITheme.tag(panelTitle, UITheme.Tags.Title)

	local statusLabel = Instance.new("TextLabel")
	statusLabel.Size = UDim2.new(1, -16, 0, 20)
	statusLabel.Position = UDim2.new(0, 8, 0, 40)
	statusLabel.BackgroundTransparency = 1
	statusLabel.Font = UITheme.Fonts.Body
	statusLabel.TextSize = 15
	statusLabel.TextColor3 = UITheme.Colors.TextSecondary
	statusLabel.Text = ""
	statusLabel.ZIndex = 56
	statusLabel.Parent = panel

	local function buildColumn(name: string, xPos: number, headerText: string): ScrollingFrame
		local header = Instance.new("TextLabel")
		header.Size = UDim2.new(0.5, -24, 0, 20)
		header.Position = UDim2.new(xPos, 12, 0, 62)
		header.BackgroundTransparency = 1
		header.TextXAlignment = Enum.TextXAlignment.Left
		header.Text = headerText
		header.ZIndex = 56
		header.Parent = panel
		UITheme.tag(header, UITheme.Tags.SectionLabel)

		local scroll = Instance.new("ScrollingFrame")
		scroll.Name = name
		scroll.Size = UDim2.new(0.5, -24, 1, -150)
		scroll.Position = UDim2.new(xPos, 12, 0, 84)
		scroll.BackgroundTransparency = 1
		scroll.BorderSizePixel = 0
		scroll.ScrollBarThickness = 6
		scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
		scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
		scroll.ZIndex = 56
		scroll.Parent = panel

		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 4)
		layout.Parent = scroll

		return scroll
	end

	local inventoryScroll = buildColumn("Inventory", 0, ("Your Inventory (%s to offer)"):format(Kit.pressWord():lower()))
	local theirOfferScroll = buildColumn("TheirOffer", 0.5, "Their Offer")

	local lockButton = Instance.new("TextButton")
	lockButton.Size = UDim2.new(0.5, -18, 0, 44)
	lockButton.Position = UDim2.new(0, 12, 1, -56)
	lockButton.TextSize = 18
	lockButton.Text = "Lock Offer"
	lockButton.ZIndex = 56
	lockButton.Parent = panel
	UITheme.tag(lockButton, UITheme.Tags.PrimaryButton)

	local cancelButton = Instance.new("TextButton")
	cancelButton.Size = UDim2.new(0.5, -18, 0, 44)
	cancelButton.Position = UDim2.new(0.5, 6, 1, -56)
	cancelButton.TextSize = 18
	cancelButton.Text = "Cancel Trade"
	cancelButton.ZIndex = 56
	cancelButton.Parent = panel
	UITheme.tag(cancelButton, UITheme.Tags.DangerButton)

	local resultBanner = Instance.new("TextLabel")
	resultBanner.Size = UDim2.new(0, 340, 0, 60)
	resultBanner.Position = UDim2.new(0.5, -170, 0.3, 0)
	resultBanner.Font = UITheme.Fonts.Display
	resultBanner.TextSize = 20
	resultBanner.TextColor3 = UITheme.Colors.TextPrimary
	resultBanner.Visible = false
	resultBanner.ZIndex = 70
	resultBanner.Parent = screenGui
	UITheme.tag(resultBanner, UITheme.Tags.Panel)

	-- Session state local to this client.
	local fullInventory: { string } = {}
	local myOffer: { string } = {}
	local myLocked = false

	local function renderInventory()
		for _, child in inventoryScroll:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end

		local offeredCounts = groupCounts(myOffer)
		for auraId, ownedCount in groupCounts(fullInventory) do
			if AuraUtil.isValid(auraId) then
				local offeredCount = offeredCounts[auraId] or 0

				local row = Instance.new("TextButton")
				row.Size = UDim2.new(1, -8, 0, 32)
				row.BackgroundColor3 = offeredCount > 0 and UITheme.Colors.Violet or UITheme.Colors.Card
				row.Font = UITheme.Fonts.Body
				row.TextSize = 15
				row.TextXAlignment = Enum.TextXAlignment.Left
				row.TextColor3 = AuraUtil.rarityColor(auraId)
				row.Text = ("  %s x%d (offering %d)"):format(AuraUtil.displayName(auraId), ownedCount, offeredCount)
				row.ZIndex = 57
				row.Parent = inventoryScroll
				row.Active = not myLocked

				local corner = Instance.new("UICorner")
				corner.CornerRadius = UDim.new(0, 6)
				corner.Parent = row

				row.MouseButton1Click:Connect(function()
					if myLocked then
						return
					end
					-- Clicking cycles how many of this aura are offered: 0 -> 1 -> ... -> ownedCount -> 0.
					local nextCount = (offeredCount + 1) % (ownedCount + 1)
					setTradeOfferRemote:FireServer(withCount(myOffer, auraId, nextCount))
				end)
			end
		end
	end

	local function renderTheirOffer(theirOffer: { string })
		for _, child in theirOfferScroll:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end

		for auraId, count in groupCounts(theirOffer) do
			if AuraUtil.isValid(auraId) then
				local row = Instance.new("Frame")
				row.Size = UDim2.new(1, -8, 0, 32)
				row.ZIndex = 57
				row.Parent = theirOfferScroll
				UITheme.tag(row, UITheme.Tags.Card)

				local label = Instance.new("TextLabel")
				label.Size = UDim2.new(1, -8, 1, 0)
				label.Position = UDim2.new(0, 8, 0, 0)
				label.BackgroundTransparency = 1
				label.Font = UITheme.Fonts.Body
				label.TextSize = 15
				label.TextXAlignment = Enum.TextXAlignment.Left
				label.TextColor3 = AuraUtil.rarityColor(auraId)
				label.Text = ("%s x%d"):format(AuraUtil.displayName(auraId), count)
				label.ZIndex = 58
				label.Parent = row
			end
		end
	end

	local function resetSession()
		fullInventory = {}
		myOffer = {}
		myLocked = false
		panel.Visible = false
		statusLabel.Text = ""
	end

	acceptButton.MouseButton1Click:Connect(function()
		local challengerUserId = invite:GetAttribute("ChallengerUserId")
		invite.Visible = false
		if challengerUserId then
			local challenger = Players:GetPlayerByUserId(challengerUserId)
			panelTitle.Text = "Trade with " .. (challenger and challenger.Name or "Trade Partner")
			requestTradeRemote:FireServer(challengerUserId)
		end
	end)

	declineButton.MouseButton1Click:Connect(function()
		invite.Visible = false
	end)

	lockButton.MouseButton1Click:Connect(function()
		lockTradeOfferRemote:FireServer()
	end)

	cancelButton.MouseButton1Click:Connect(function()
		cancelTradeRemote:FireServer()
	end)

	tradeInviteRemote.OnClientEvent:Connect(function(challengerUserId: number)
		local challenger = Players:GetPlayerByUserId(challengerUserId)
		inviteLabel.Text = (challenger and challenger.Name or "Someone") .. " wants to trade with you"
		invite:SetAttribute("ChallengerUserId", challengerUserId)
		invite.Visible = true
	end)

	tradeOfferUpdatedRemote.OnClientEvent:Connect(function(offer, locked, theirOffer, theirLocked)
		myOffer = offer
		myLocked = locked
		panel.Visible = true

		requestInventoryRemote:FireServer()
		renderTheirOffer(theirOffer)

		lockButton.Text = myLocked and "Waiting..." or "Lock Offer"
		statusLabel.Text = ("You: %s | Them: %s"):format(
			myLocked and "locked" or "choosing",
			theirLocked and "locked" or "choosing"
		)
	end)

	-- Only unequipped copies are tradeable (the server enforces the same).
	inventoryDataRemote.OnClientEvent:Connect(function(payload)
		local tradeable = table.clone(payload.inventory)
		for _, itemId in payload.equipped do
			local index = table.find(tradeable, itemId)
			if index then
				table.remove(tradeable, index)
			end
		end
		fullInventory = tradeable
		if panel.Visible then
			renderInventory()
		end
	end)

	tradeResultRemote.OnClientEvent:Connect(function(reason: string)
		resultBanner.Text = "Trade " .. reason
		resultBanner.Visible = true
		task.delay(RESULT_BANNER_SECONDS, function()
			resultBanner.Visible = false
		end)
		resetSession()
	end)
end

return TradingPanel
