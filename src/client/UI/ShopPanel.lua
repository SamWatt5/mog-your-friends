-- Shop: Robux-purchasable Clout packs, plus boosts buyable with either
-- Clout (BuyBoost remote) or, where set, directly with Robux via
-- MarketplaceService:PromptProductPurchase. Active boosts and their
-- remaining time render from "BoostsUpdated" so this never needs to
-- track expiry itself, matching InventoryPanel's "always re-render from
-- server-pushed state" convention.

local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local CloutPackConfig = require(ReplicatedStorage.Shared.Config.CloutPackConfig)
local BoostConfig = require(ReplicatedStorage.Shared.Config.BoostConfig)

local buyBoostRemote = Net.get("BuyBoost")
local boostsUpdatedRemote = Net.get("BoostsUpdated")

local localPlayer = Players.LocalPlayer

local ShopPanel = {}

local function buildSectionLabel(parent: Instance, text: string)
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -8, 0, 20)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = 14
	label.TextColor3 = Color3.fromRGB(200, 200, 200)
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = text
	label.Parent = parent
end

local function buildRow(parent: Instance, name: string, buttons: { { text: string, onClick: () -> () } })
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -8, 0, 32)
	row.BackgroundTransparency = 1
	row.Parent = parent

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Size = UDim2.new(1, -90 * #buttons, 1, 0)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Enum.Font.Gotham
	nameLabel.TextSize = 13
	nameLabel.TextWrapped = true
	nameLabel.TextXAlignment = Enum.TextXAlignment.Left
	nameLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	nameLabel.Text = name
	nameLabel.Parent = row

	for i, btn in buttons do
		local button = Instance.new("TextButton")
		button.Size = UDim2.new(0, 84, 1, 0)
		button.Position = UDim2.new(1, -84 * (#buttons - i + 1), 0, 0)
		button.BackgroundColor3 = Color3.fromRGB(80, 80, 80)
		button.Font = Enum.Font.Gotham
		button.TextSize = 12
		button.TextColor3 = Color3.fromRGB(255, 255, 255)
		button.Text = btn.text
		button.Parent = row

		button.MouseButton1Click:Connect(btn.onClick)
	end
end

function ShopPanel.init(screenGui: ScreenGui)
	local toggleButton = Instance.new("TextButton")
	toggleButton.Name = "ShopToggle"
	toggleButton.Size = UDim2.new(0, 120, 0, 36)
	toggleButton.Position = UDim2.new(0, 10, 0, 460)
	toggleButton.BackgroundColor3 = Color3.fromRGB(110, 70, 100)
	toggleButton.Font = Enum.Font.GothamBold
	toggleButton.TextSize = 16
	toggleButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	toggleButton.Text = "Shop"
	toggleButton.Parent = screenGui

	local panel = Instance.new("Frame")
	panel.Name = "ShopPanel"
	panel.Size = UDim2.new(0, 320, 0, 420)
	panel.Position = UDim2.new(0, 140, 0, 460)
	panel.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	panel.BackgroundTransparency = 0.1
	panel.BorderSizePixel = 0
	panel.Visible = false
	panel.Parent = screenGui

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, 0, 0, 26)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBold
	title.TextSize = 16
	title.TextColor3 = Color3.fromRGB(255, 255, 255)
	title.Text = "Shop"
	title.Parent = panel

	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, 0, 1, -26)
	scroll.Position = UDim2.new(0, 0, 0, 26)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 6
	scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.Parent = panel

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 4)
	padding.PaddingLeft = UDim.new(0, 4)
	padding.PaddingRight = UDim.new(0, 4)
	padding.Parent = scroll

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 4)
	layout.Parent = scroll

	buildSectionLabel(scroll, "Clout Packs (Robux)")
	for _, pack in CloutPackConfig do
		buildRow(scroll, ("%s (+%d Clout)"):format(pack.name, pack.cloutAmount), {
			{
				text = "Buy",
				onClick = function()
					if pack.robuxProductId ~= 0 then
						MarketplaceService:PromptProductPurchase(localPlayer, pack.robuxProductId)
					end
				end,
			},
		})
	end

	buildSectionLabel(scroll, "Boosts")
	local boostStatusLabels: { [string]: TextLabel } = {}

	for _, boost in BoostConfig do
		local buttons = {
			{
				text = ("%d Clout"):format(boost.cloutCost),
				onClick = function()
					buyBoostRemote:FireServer(boost.id)
				end,
			},
		}
		if boost.robuxProductId ~= 0 then
			table.insert(buttons, {
				text = "Robux",
				onClick = function()
					MarketplaceService:PromptProductPurchase(localPlayer, boost.robuxProductId)
				end,
			})
		end

		buildRow(scroll, boost.name, buttons)

		local status = Instance.new("TextLabel")
		status.Size = UDim2.new(1, -8, 0, 16)
		status.BackgroundTransparency = 1
		status.Font = Enum.Font.Gotham
		status.TextSize = 11
		status.TextXAlignment = Enum.TextXAlignment.Left
		status.TextColor3 = Color3.fromRGB(120, 230, 150)
		status.Text = ""
		status.Visible = false
		status.Parent = scroll
		boostStatusLabels[boost.id] = status
	end

	toggleButton.MouseButton1Click:Connect(function()
		panel.Visible = not panel.Visible
	end)

	boostsUpdatedRemote.OnClientEvent:Connect(function(activeBoosts: { { boostId: string, expiresAt: number } })
		for _, status in boostStatusLabels do
			status.Visible = false
		end
		for _, active in activeBoosts do
			local status = boostStatusLabels[active.boostId]
			if status then
				local remaining = math.max(0, active.expiresAt - os.time())
				status.Text = ("Active: %ds left"):format(remaining)
				status.Visible = true
			end
		end
	end)
end

return ShopPanel
