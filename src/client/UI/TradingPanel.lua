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
local AuraCatalog = require(ReplicatedStorage.Shared.Config.AuraCatalog)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)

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
	invite.Size = UDim2.new(0, 260, 0, 90)
	invite.Position = UDim2.new(0.5, -130, 0.2, 0)
	invite.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	invite.BackgroundTransparency = 0.1
	invite.BorderSizePixel = 0
	invite.Visible = false
	invite.ZIndex = 60
	invite.Parent = screenGui

	local inviteLabel = Instance.new("TextLabel")
	inviteLabel.Size = UDim2.new(1, 0, 0, 40)
	inviteLabel.BackgroundTransparency = 1
	inviteLabel.Font = Enum.Font.GothamBold
	inviteLabel.TextSize = 15
	inviteLabel.TextWrapped = true
	inviteLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	inviteLabel.ZIndex = 61
	inviteLabel.Parent = invite

	local acceptButton = Instance.new("TextButton")
	acceptButton.Size = UDim2.new(0.5, -12, 0, 32)
	acceptButton.Position = UDim2.new(0, 6, 0, 46)
	acceptButton.BackgroundColor3 = Color3.fromRGB(60, 140, 70)
	acceptButton.Font = Enum.Font.Gotham
	acceptButton.TextSize = 14
	acceptButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	acceptButton.Text = "Accept"
	acceptButton.ZIndex = 61
	acceptButton.Parent = invite

	local declineButton = Instance.new("TextButton")
	declineButton.Size = UDim2.new(0.5, -12, 0, 32)
	declineButton.Position = UDim2.new(0.5, 6, 0, 46)
	declineButton.BackgroundColor3 = Color3.fromRGB(140, 60, 60)
	declineButton.Font = Enum.Font.Gotham
	declineButton.TextSize = 14
	declineButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	declineButton.Text = "Decline"
	declineButton.ZIndex = 61
	declineButton.Parent = invite

	-- Trade panel (visible once a session is live).
	local panel = Instance.new("Frame")
	panel.Name = "TradingPanel"
	panel.Size = UDim2.new(0, 420, 0, 360)
	panel.Position = UDim2.new(0.5, -210, 0.5, -180)
	panel.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	panel.BackgroundTransparency = 0.1
	panel.BorderSizePixel = 0
	panel.Visible = false
	panel.ZIndex = 55
	panel.Parent = screenGui

	local panelTitle = Instance.new("TextLabel")
	panelTitle.Size = UDim2.new(1, 0, 0, 26)
	panelTitle.BackgroundTransparency = 1
	panelTitle.Font = Enum.Font.GothamBold
	panelTitle.TextSize = 16
	panelTitle.TextColor3 = Color3.fromRGB(255, 255, 255)
	panelTitle.Text = "Trade with Trade Partner"
	panelTitle.ZIndex = 56
	panelTitle.Parent = panel

	local statusLabel = Instance.new("TextLabel")
	statusLabel.Size = UDim2.new(1, -16, 0, 20)
	statusLabel.Position = UDim2.new(0, 8, 0, 26)
	statusLabel.BackgroundTransparency = 1
	statusLabel.Font = Enum.Font.Gotham
	statusLabel.TextSize = 13
	statusLabel.TextColor3 = Color3.fromRGB(200, 200, 200)
	statusLabel.Text = ""
	statusLabel.ZIndex = 56
	statusLabel.Parent = panel

	local function buildColumn(name: string, xPos: number, headerText: string): ScrollingFrame
		local header = Instance.new("TextLabel")
		header.Size = UDim2.new(0.5, -12, 0, 18)
		header.Position = UDim2.new(xPos, 6, 0, 48)
		header.BackgroundTransparency = 1
		header.Font = Enum.Font.GothamBold
		header.TextSize = 13
		header.TextColor3 = Color3.fromRGB(255, 255, 255)
		header.Text = headerText
		header.ZIndex = 56
		header.Parent = panel

		local scroll = Instance.new("ScrollingFrame")
		scroll.Name = name
		scroll.Size = UDim2.new(0.5, -12, 1, -130)
		scroll.Position = UDim2.new(xPos, 6, 0, 68)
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

	local inventoryScroll = buildColumn("Inventory", 0, "Your Inventory (click to offer)")
	local theirOfferScroll = buildColumn("TheirOffer", 0.5, "Their Offer")

	local lockButton = Instance.new("TextButton")
	lockButton.Size = UDim2.new(0.5, -12, 0, 32)
	lockButton.Position = UDim2.new(0, 6, 1, -40)
	lockButton.BackgroundColor3 = Color3.fromRGB(60, 60, 110)
	lockButton.Font = Enum.Font.GothamBold
	lockButton.TextSize = 14
	lockButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	lockButton.Text = "Lock Offer"
	lockButton.ZIndex = 56
	lockButton.Parent = panel

	local cancelButton = Instance.new("TextButton")
	cancelButton.Size = UDim2.new(0.5, -12, 0, 32)
	cancelButton.Position = UDim2.new(0.5, 6, 1, -40)
	cancelButton.BackgroundColor3 = Color3.fromRGB(140, 60, 60)
	cancelButton.Font = Enum.Font.Gotham
	cancelButton.TextSize = 14
	cancelButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	cancelButton.Text = "Cancel Trade"
	cancelButton.ZIndex = 56
	cancelButton.Parent = panel

	local resultBanner = Instance.new("TextLabel")
	resultBanner.Size = UDim2.new(0, 300, 0, 50)
	resultBanner.Position = UDim2.new(0.5, -150, 0.3, 0)
	resultBanner.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	resultBanner.BackgroundTransparency = 0.1
	resultBanner.BorderSizePixel = 0
	resultBanner.Font = Enum.Font.GothamBold
	resultBanner.TextSize = 16
	resultBanner.TextColor3 = Color3.fromRGB(255, 255, 255)
	resultBanner.Visible = false
	resultBanner.ZIndex = 70
	resultBanner.Parent = screenGui

	-- Session state local to this client.
	local fullInventory: { string } = {}
	local myOffer: { string } = {}
	local myLocked = false

	local function renderInventory()
		for _, child in inventoryScroll:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end

		local offeredCounts = groupCounts(myOffer)
		for auraId, ownedCount in groupCounts(fullInventory) do
			local def = AuraCatalog[auraId]
			if def then
				local rarityInfo = RarityConfig[def.rarity]
				local offeredCount = offeredCounts[auraId] or 0

				local row = Instance.new("TextButton")
				row.Size = UDim2.new(1, -8, 0, 28)
				row.BackgroundColor3 = offeredCount > 0 and Color3.fromRGB(60, 90, 60) or Color3.fromRGB(45, 45, 45)
				row.Font = Enum.Font.Gotham
				row.TextSize = 13
				row.TextXAlignment = Enum.TextXAlignment.Left
				row.TextColor3 = rarityInfo and rarityInfo.color or Color3.fromRGB(255, 255, 255)
				row.Text = ("  %s x%d (offering %d)"):format(def.name, ownedCount, offeredCount)
				row.ZIndex = 57
				row.Parent = inventoryScroll
				row.AutoButtonColor = not myLocked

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
			local def = AuraCatalog[auraId]
			if def then
				local rarityInfo = RarityConfig[def.rarity]
				local row = Instance.new("Frame")
				row.Size = UDim2.new(1, -8, 0, 28)
				row.BackgroundColor3 = Color3.fromRGB(45, 45, 45)
				row.ZIndex = 57
				row.Parent = theirOfferScroll

				local label = Instance.new("TextLabel")
				label.Size = UDim2.new(1, -8, 1, 0)
				label.Position = UDim2.new(0, 8, 0, 0)
				label.BackgroundTransparency = 1
				label.Font = Enum.Font.Gotham
				label.TextSize = 13
				label.TextXAlignment = Enum.TextXAlignment.Left
				label.TextColor3 = rarityInfo and rarityInfo.color or Color3.fromRGB(255, 255, 255)
				label.Text = ("%s x%d"):format(def.name, count)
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

	inventoryDataRemote.OnClientEvent:Connect(function(inventory)
		fullInventory = inventory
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
