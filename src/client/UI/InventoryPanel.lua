-- Auras panel with two tabs:
--   Auras: owned Auras as a tile grid (stacked by item, best income first),
--          with Equip Best, per-item Equip/Unequip/Sell and bulk Sell.
--   Index: every Aura in the game; discovered ones are revealed, the rest
--          show as ???. Each discovery is a permanent +2% income.
-- Always re-renders from the server's InventoryData push.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local AuraUtil = require(ReplicatedStorage.Shared.AuraUtil)
local Format = require(ReplicatedStorage.Shared.Format)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local AuraCatalog = require(ReplicatedStorage.Shared.Config.AuraCatalog)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)
local MutationConfig = require(ReplicatedStorage.Shared.Config.MutationConfig)

local State = require(script.Parent.Parent.State)
local Kit = require(script.Parent.Kit)
local Art = require(script.Parent.Art)
local Panels = require(script.Parent.Panels)

local toggleEquipRemote = Net.get("ToggleEquip")
local equipBestRemote = Net.get("EquipBest")
local sellAuraRemote = Net.get("SellAura")
local sellRarityRemote = Net.get("SellRarity")
local requestInventoryRemote = Net.get("RequestInventory")

local InventoryPanel = {}
InventoryPanel.NAME = "Auras"

local INDEX_BONUS_PERCENT = 2

local function countBy(list: { string }): { [string]: number }
	local counts = {}
	for _, id in list do
		counts[id] = (counts[id] or 0) + 1
	end
	return counts
end

function InventoryPanel.init(_screenGui: ScreenGui)
	local _, content = Panels.create(InventoryPanel.NAME, "Auras", Vector2.new(660, 540), function()
		requestInventoryRemote:FireServer()
	end)

	-- Tabs
	local tabs = Kit.new("Frame", { Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1, Parent = content })
	Kit.list(tabs, 8, true)

	local aurasPage = Kit.new("Frame", {
		Size = UDim2.new(1, 0, 1, -42),
		Position = UDim2.fromOffset(0, 42),
		BackgroundTransparency = 1,
		Parent = content,
	})
	local indexPage = aurasPage:Clone()
	indexPage.Visible = false
	indexPage.Parent = content

	local aurasTab, indexTab
	local function selectTab(showAuras: boolean)
		aurasPage.Visible = showAuras
		indexPage.Visible = not showAuras
		UITheme.tag(aurasTab, showAuras and UITheme.Tags.PrimaryButton or UITheme.Tags.ToggleButton)
		UITheme.tag(indexTab, showAuras and UITheme.Tags.ToggleButton or UITheme.Tags.PrimaryButton)
		game:GetService("CollectionService"):RemoveTag(aurasTab, showAuras and UITheme.Tags.ToggleButton or UITheme.Tags.PrimaryButton)
		game:GetService("CollectionService"):RemoveTag(indexTab, showAuras and UITheme.Tags.PrimaryButton or UITheme.Tags.ToggleButton)
	end
	aurasTab = Kit.button({ Size = UDim2.fromOffset(120, 34), Text = "My Auras", TextSize = 15, LayoutOrder = 1, Parent = tabs }, nil, function()
		selectTab(true)
	end)
	indexTab = Kit.button({ Size = UDim2.fromOffset(120, 34), Text = "Index", TextSize = 15, LayoutOrder = 2, Parent = tabs }, nil, function()
		selectTab(false)
	end)
	selectTab(true)

	---------------------------------------------------------------- My Auras
	local header = Kit.label({
		Size = UDim2.new(1, -150, 0, 24),
		Text = "",
		TextSize = 15,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = aurasPage,
	})
	Kit.button({
		Size = UDim2.fromOffset(140, 30),
		Position = UDim2.new(1, -140, 0, -3),
		Text = "⚡ Equip Best",
		TextSize = 14,
		Parent = aurasPage,
	}, nil, function()
		equipBestRemote:FireServer()
	end)

	local grid = Kit.scroll({
		Size = UDim2.new(1, 0, 1, -130),
		Position = UDim2.fromOffset(0, 32),
		Parent = aurasPage,
	})
	Kit.padding(grid, 4)
	Kit.new("UIGridLayout", {
		CellSize = UDim2.fromOffset(112, 112),
		CellPadding = UDim2.fromOffset(8, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = grid,
	})

	-- Selected-item detail bar.
	local detail = Kit.new("Frame", {
		Size = UDim2.new(1, 0, 0, 52),
		Position = UDim2.new(1, 0, 1, -94),
		AnchorPoint = Vector2.new(1, 0),
		Parent = aurasPage,
	}, UITheme.Tags.Card)
	local detailLabel = Kit.label({
		Size = UDim2.new(1, -330, 1, 0),
		Position = UDim2.fromOffset(12, 0),
		Text = "Click an Aura to manage it",
		TextSize = 14,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = detail,
	})
	local detailButtons = Kit.new("Frame", {
		Size = UDim2.fromOffset(310, 36),
		Position = UDim2.new(1, -318, 0.5, -18),
		BackgroundTransparency = 1,
		Parent = detail,
	})
	local detailLayout = Kit.list(detailButtons, 6, true)
	detailLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right

	local selectedId: string? = nil
	local equipButton = Kit.button({ Size = UDim2.fromOffset(96, 36), Text = "Equip", TextSize = 14, LayoutOrder = 1, Parent = detailButtons }, nil, function()
		if selectedId then
			toggleEquipRemote:FireServer(selectedId, "equip")
		end
	end)
	local unequipButton = Kit.button({ Size = UDim2.fromOffset(96, 36), Text = "Unequip", TextSize = 14, LayoutOrder = 2, Parent = detailButtons }, UITheme.Tags.ToggleButton, function()
		if selectedId then
			toggleEquipRemote:FireServer(selectedId, "unequip")
		end
	end)
	local sellButton = Kit.button({ Size = UDim2.fromOffset(106, 36), Text = "Sell", TextSize = 14, LayoutOrder = 3, Parent = detailButtons }, UITheme.Tags.DangerButton, function()
		if selectedId then
			sellAuraRemote:FireServer(selectedId)
		end
	end)

	-- Bulk sell row.
	local bulk = Kit.new("Frame", {
		Size = UDim2.new(1, 0, 0, 32),
		Position = UDim2.new(0, 0, 1, -34),
		BackgroundTransparency = 1,
		Parent = aurasPage,
	})
	Kit.list(bulk, 6, true)
	Kit.label({
		Size = UDim2.fromOffset(150, 32),
		Text = "Sell all unequipped:",
		TextSize = 13,
		TextColor3 = UITheme.Colors.TextSecondary,
		LayoutOrder = 0,
		Parent = bulk,
	})
	for order, rarityName in { "Common", "Uncommon", "Rare" } do
		local button = Kit.button({
			Size = UDim2.fromOffset(100, 32),
			Text = rarityName,
			TextSize = 13,
			TextColor3 = RarityConfig[rarityName].color,
			LayoutOrder = order,
			Parent = bulk,
		}, UITheme.Tags.ToggleButton, function()
			sellRarityRemote:FireServer(rarityName)
		end)
		Kit.stroke(button, RarityConfig[rarityName].color, 1, 0.4)
	end

	------------------------------------------------------------------- Index
	local indexHeader = Kit.label({
		Size = UDim2.new(1, 0, 0, 24),
		Text = "",
		TextSize = 15,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = UITheme.Colors.Gold,
		Parent = indexPage,
	})
	local indexGrid = Kit.scroll({ Size = UDim2.new(1, 0, 1, -32), Position = UDim2.fromOffset(0, 32), Parent = indexPage })
	Kit.padding(indexGrid, 4)
	Kit.new("UIGridLayout", {
		CellSize = UDim2.fromOffset(112, 90),
		CellPadding = UDim2.fromOffset(8, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = indexGrid,
	})

	local allAuras = {}
	for _, def in AuraCatalog do
		table.insert(allAuras, def)
	end
	table.sort(allAuras, function(a, b)
		local ra, rb = AuraUtil.rarityIndex(a.rarity), AuraUtil.rarityIndex(b.rarity)
		if ra ~= rb then
			return ra < rb
		end
		return a.name < b.name
	end)

	---------------------------------------------------------------- Rendering
	local latest = nil

	local function refreshDetail()
		if not latest or not selectedId then
			detailLabel.Text = "Click an Aura to manage it"
			equipButton.Visible, unequipButton.Visible, sellButton.Visible = false, false, false
			return
		end
		local owned = countBy(latest.inventory)[selectedId] or 0
		if owned == 0 then
			selectedId = nil
			refreshDetail()
			return
		end
		local equipped = countBy(latest.equipped)[selectedId] or 0
		detailLabel.Text = ("%s  ·  x%d owned, %d equipped  ·  +%s $/s each"):format(
			AuraUtil.displayName(selectedId),
			owned,
			equipped,
			Format.abbreviate(AuraUtil.income(selectedId))
		)
		detailLabel.TextColor3 = AuraUtil.rarityColor(selectedId)
		equipButton.Visible = owned > equipped and #latest.equipped < latest.maxEquipped
		unequipButton.Visible = equipped > 0
		sellButton.Visible = owned > equipped
		sellButton.Text = ("Sell $%s"):format(Format.abbreviate(AuraUtil.sellValue(selectedId)))
	end

	local function renderAuras()
		Kit.clear(grid)
		local owned = countBy(latest.inventory)
		local equippedCounts = countBy(latest.equipped)

		header.Text = ("Equipped %d/%d  ·  Stored %d/%d"):format(
			#latest.equipped,
			latest.maxEquipped,
			#latest.inventory,
			latest.maxInventory
		)

		local ids = {}
		for id in owned do
			table.insert(ids, id)
		end
		table.sort(ids, function(a, b)
			local ea, eb = (equippedCounts[a] or 0) > 0, (equippedCounts[b] or 0) > 0
			if ea ~= eb then
				return ea
			end
			return AuraUtil.income(a) > AuraUtil.income(b)
		end)

		for order, id in ids do
			local def, mutation = AuraUtil.parse(id)
			if def then
				local rarityColor = RarityConfig[def.rarity].color
				local tile = Kit.button({
					Name = id,
					Text = "",
					LayoutOrder = order,
					BackgroundColor3 = UITheme.Colors.Card,
					Parent = grid,
				}, UITheme.Tags.ToggleButton, function()
					selectedId = id
					refreshDetail()
				end)
				Kit.stroke(tile, mutation and MutationConfig.byName[mutation].color or rarityColor, (equippedCounts[id] or 0) > 0 and 3 or 1.5)
				Kit.icon({
					Size = UDim2.fromOffset(46, 46),
					AnchorPoint = Vector2.new(0.5, 0),
					Position = UDim2.new(0.5, 0, 0, 2),
					TextSize = 34,
					TextColor3 = mutation and MutationConfig.byName[mutation].color or rarityColor,
					Parent = tile,
				}, Art.aura(id), "✨")
				Kit.label({
					Size = UDim2.new(1, -8, 0, 32),
					Position = UDim2.fromOffset(4, 46),
					Text = AuraUtil.displayName(id),
					TextSize = 12,
					TextWrapped = true,
					Parent = tile,
				})
				Kit.label({
					Size = UDim2.new(1, 0, 0, 18),
					Position = UDim2.new(0, 0, 1, -24),
					Text = ("+%s/s"):format(Format.abbreviate(AuraUtil.income(id))),
					TextSize = 12,
					TextColor3 = UITheme.Colors.Gold,
					Parent = tile,
				})
				Kit.label({
					Size = UDim2.fromOffset(34, 18),
					Position = UDim2.new(1, -38, 0, 4),
					Text = "x" .. owned[id],
					TextSize = 12,
					TextColor3 = UITheme.Colors.TextSecondary,
					Parent = tile,
				})
				if (equippedCounts[id] or 0) > 0 then
					Kit.label({
						Size = UDim2.fromOffset(22, 18),
						Position = UDim2.fromOffset(4, 4),
						Text = "✔",
						TextSize = 14,
						TextColor3 = UITheme.Colors.Success,
						Parent = tile,
					})
				end
			end
		end
		refreshDetail()
	end

	local function renderIndex()
		Kit.clear(indexGrid)
		local found = 0
		for order, def in allAuras do
			local discovered = latest.discovered[def.id] == true
			if discovered then
				found += 1
			end
			local rarityColor = RarityConfig[def.rarity].color
			local tile = Kit.new("Frame", {
				LayoutOrder = order,
				BackgroundColor3 = discovered and UITheme.Colors.Card or UITheme.Colors.Background,
				Parent = indexGrid,
			})
			Kit.corner(tile, 8)
			Kit.stroke(tile, rarityColor, 1.5, discovered and 0 or 0.7)
			Kit.label({
				Size = UDim2.new(1, -8, 0, 44),
				Position = UDim2.fromOffset(4, 8),
				Text = discovered and def.name or "???",
				TextSize = 13,
				TextWrapped = true,
				TextColor3 = discovered and UITheme.Colors.TextPrimary or UITheme.Colors.TextSecondary,
				Parent = tile,
			})
			Kit.label({
				Size = UDim2.new(1, 0, 0, 18),
				Position = UDim2.new(0, 0, 1, -26),
				Text = def.rarity,
				TextSize = 12,
				TextColor3 = rarityColor,
				Parent = tile,
			})
		end
		indexHeader.Text = ("Discovered %d/%d  ·  +%d%% income from your Index (+%d%% per new Aura)"):format(
			found,
			#allAuras,
			found * INDEX_BONUS_PERCENT,
			INDEX_BONUS_PERCENT
		)
	end

	State.observe("inventory", function(payload)
		latest = payload
		renderAuras()
		renderIndex()
	end)
end

return InventoryPanel
