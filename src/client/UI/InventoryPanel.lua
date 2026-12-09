-- Scrollable Aura inventory with Equip/Unequip toggles. There's no local
-- state for what's equipped -- every toggle just asks the server and
-- re-renders from whatever "InventoryData" it sends back, so the 3-equip
-- cap enforced in InventoryService.lua is always reflected correctly.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local AuraCatalog = require(ReplicatedStorage.Shared.Config.AuraCatalog)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

local requestInventoryRemote = Net.get("RequestInventory")
local inventoryDataRemote = Net.get("InventoryData")
local toggleEquipRemote = Net.get("ToggleEquip")

local InventoryPanel = {}

local function buildRow(parent: Instance, auraId: string, isEquipped: boolean)
	local def = AuraCatalog[auraId]
	if not def then
		return
	end
	local rarityInfo = RarityConfig[def.rarity]

	local row = Instance.new("Frame")
	row.Name = auraId
	row.Size = UDim2.new(1, -8, 0, 32)
	row.Parent = parent
	UITheme.tag(row, UITheme.Tags.Card)

	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 8)
	padding.Parent = row

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Size = UDim2.new(1, -94, 1, 0)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Enum.Font.Gotham
	nameLabel.TextSize = 14
	nameLabel.TextXAlignment = Enum.TextXAlignment.Left
	nameLabel.TextColor3 = rarityInfo and rarityInfo.color or UITheme.Colors.TextPrimary
	nameLabel.Text = ("%s (%s)"):format(def.name, def.rarity)
	nameLabel.Parent = row

	local equipButton = Instance.new("TextButton")
	equipButton.Size = UDim2.new(0, 80, 0, 26)
	equipButton.Position = UDim2.new(1, -84, 0.5, -13)
	equipButton.TextSize = 13
	equipButton.Text = isEquipped and "Unequip" or "Equip"
	equipButton.Parent = row
	if isEquipped then
		UITheme.tag(equipButton, UITheme.Tags.DangerButton)
	else
		UITheme.tag(equipButton, UITheme.Tags.PrimaryButton)
	end

	equipButton.MouseButton1Click:Connect(function()
		toggleEquipRemote:FireServer(auraId)
	end)
end

function InventoryPanel.init(screenGui: ScreenGui)
	local toggleButton = Instance.new("TextButton")
	toggleButton.Name = "InventoryToggle"
	toggleButton.Size = UDim2.new(0, 120, 0, 36)
	toggleButton.Position = UDim2.new(0, 10, 0, 390)
	toggleButton.TextSize = 15
	toggleButton.Text = "Inventory"
	toggleButton.Parent = screenGui
	UITheme.tag(toggleButton, UITheme.Tags.ToggleButton)

	local panel = Instance.new("Frame")
	panel.Name = "InventoryPanel"
	panel.Size = UDim2.new(0, 280, 0, 320)
	panel.Position = UDim2.new(0, 140, 0, 390)
	panel.Visible = false
	panel.Parent = screenGui
	UITheme.tag(panel, UITheme.Tags.Panel)

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Size = UDim2.new(1, 0, 0, 26)
	title.BackgroundTransparency = 1
	title.Text = "Auras (equip up to 3)"
	title.Parent = panel
	UITheme.tag(title, UITheme.Tags.Title)

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "List"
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
	padding.PaddingLeft = UDim.new(0, 8)
	padding.PaddingRight = UDim.new(0, 8)
	padding.Parent = scroll

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 4)
	layout.Parent = scroll

	local function render(inventory: { string }, equipped: { string })
		for _, child in scroll:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end
		for _, auraId in inventory do
			buildRow(scroll, auraId, table.find(equipped, auraId) ~= nil)
		end
	end

	toggleButton.MouseButton1Click:Connect(function()
		panel.Visible = not panel.Visible
		if panel.Visible then
			requestInventoryRemote:FireServer()
		end
	end)

	inventoryDataRemote.OnClientEvent:Connect(render)
end

return InventoryPanel
