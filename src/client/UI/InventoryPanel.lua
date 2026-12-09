-- Scrollable Aura inventory with Equip/Unequip toggles. There's no local
-- state for what's equipped -- every toggle just asks the server and
-- re-renders from whatever "InventoryData" it sends back, so the 3-equip
-- cap enforced in InventoryService.lua is always reflected correctly.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local AuraCatalog = require(ReplicatedStorage.Shared.Config.AuraCatalog)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)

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
	row.BackgroundTransparency = 1
	row.Parent = parent

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Size = UDim2.new(1, -90, 1, 0)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Enum.Font.Gotham
	nameLabel.TextSize = 14
	nameLabel.TextXAlignment = Enum.TextXAlignment.Left
	nameLabel.TextColor3 = rarityInfo and rarityInfo.color or Color3.fromRGB(255, 255, 255)
	nameLabel.Text = ("%s (%s)"):format(def.name, def.rarity)
	nameLabel.Parent = row

	local equipButton = Instance.new("TextButton")
	equipButton.Size = UDim2.new(0, 80, 1, 0)
	equipButton.Position = UDim2.new(1, -80, 0, 0)
	equipButton.BackgroundColor3 = isEquipped and Color3.fromRGB(60, 140, 70) or Color3.fromRGB(80, 80, 80)
	equipButton.Font = Enum.Font.Gotham
	equipButton.TextSize = 13
	equipButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	equipButton.Text = isEquipped and "Unequip" or "Equip"
	equipButton.Parent = row

	equipButton.MouseButton1Click:Connect(function()
		toggleEquipRemote:FireServer(auraId)
	end)
end

function InventoryPanel.init(screenGui: ScreenGui)
	local toggleButton = Instance.new("TextButton")
	toggleButton.Name = "InventoryToggle"
	toggleButton.Size = UDim2.new(0, 120, 0, 36)
	toggleButton.Position = UDim2.new(0, 10, 0, 360)
	toggleButton.BackgroundColor3 = Color3.fromRGB(60, 60, 110)
	toggleButton.Font = Enum.Font.GothamBold
	toggleButton.TextSize = 16
	toggleButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	toggleButton.Text = "Inventory"
	toggleButton.Parent = screenGui

	local panel = Instance.new("Frame")
	panel.Name = "InventoryPanel"
	panel.Size = UDim2.new(0, 280, 0, 320)
	panel.Position = UDim2.new(0, 140, 0, 360)
	panel.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	panel.BackgroundTransparency = 0.1
	panel.BorderSizePixel = 0
	panel.Visible = false
	panel.Parent = screenGui

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Size = UDim2.new(1, 0, 0, 26)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBold
	title.TextSize = 16
	title.TextColor3 = Color3.fromRGB(255, 255, 255)
	title.Text = "Auras (equip up to 3)"
	title.Parent = panel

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
	padding.PaddingLeft = UDim.new(0, 4)
	padding.PaddingRight = UDim.new(0, 4)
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
