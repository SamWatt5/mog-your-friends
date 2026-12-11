-- Shop: timed boosts (Clout, or Robux where set) and Robux Clout packs.
-- Every Robux prompt goes through the server's PromptProduct remote so
-- policy checks can't be skipped; Clout packs are hidden entirely where
-- paid random items are restricted (see PurchasePolicy on the server).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Format)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local CloutPackConfig = require(ReplicatedStorage.Shared.Config.CloutPackConfig)
local BoostConfig = require(ReplicatedStorage.Shared.Config.BoostConfig)

local State = require(script.Parent.Parent.State)
local Kit = require(script.Parent.Kit)
local Art = require(script.Parent.Art)
local Panels = require(script.Parent.Panels)

local buyBoostRemote = Net.get("BuyBoost")
local promptProductRemote = Net.get("PromptProduct")

local ShopPanel = {}
ShopPanel.NAME = "Shop"

local BOOST_ICONS = {
	grind_boost = "💪",
	luck_boost = "🍀",
	battle_boost = "⚔️",
	decay_shield = "🛡️",
}

local function sortedValues(dict)
	local list = {}
	for _, value in dict do
		table.insert(list, value)
	end
	return list
end

function ShopPanel.init(_screenGui: ScreenGui)
	local _, content = Panels.create(ShopPanel.NAME, "Shop", Vector2.new(560, 520))

	local scroll = Kit.scroll({ Size = UDim2.fromScale(1, 1), Parent = content })
	Kit.padding(scroll, 4)
	Kit.list(scroll, 8)

	local function section(text: string, order: number): TextLabel
		return Kit.label({
			Size = UDim2.new(1, -8, 0, 24),
			LayoutOrder = order,
			Text = text,
			TextSize = 18,
			Font = UITheme.Fonts.Display,
			TextColor3 = UITheme.Colors.Gold,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = scroll,
		})
	end

	------------------------------------------------------------ Boosts
	section("BOOSTS", 1)
	local boosts = sortedValues(BoostConfig)
	table.sort(boosts, function(a, b)
		return a.cloutCost < b.cloutCost
	end)

	local boostStatus: { [string]: TextLabel } = {}
	for i, boost in boosts do
		local row = Kit.new("Frame", { Size = UDim2.new(1, -8, 0, 70), LayoutOrder = 1 + i, Parent = scroll }, UITheme.Tags.Card)
		local boostIcon = BOOST_ICONS[boost.id] or "⚡"
		Kit.icon({
			Size = UDim2.fromOffset(46, 46),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(28, 35),
			TextSize = 32,
			Parent = row,
		}, Art.emoji(boostIcon), boostIcon)
		Kit.label({
			Size = UDim2.new(1, -290, 0, 36),
			Position = UDim2.fromOffset(56, 4),
			Text = boost.name,
			TextSize = 17,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = row,
		})
		boostStatus[boost.id] = Kit.label({
			Size = UDim2.new(1, -290, 0, 18),
			Position = UDim2.fromOffset(56, 40),
			Text = "",
			TextSize = 14,
			TextColor3 = UITheme.Colors.Success,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = row,
		})
		Kit.button({
			Size = UDim2.fromOffset(112, 44),
			Position = UDim2.new(1, -232, 0.5, -22),
			Text = "$ " .. Format.abbreviate(boost.cloutCost),
			TextSize = 18,
			Parent = row,
		}, nil, function()
			buyBoostRemote:FireServer(boost.id)
		end)
		Kit.button({
			Size = UDim2.fromOffset(104, 44),
			Position = UDim2.new(1, -114, 0.5, -22),
			Text = "R$",
			TextSize = 18,
			Parent = row,
		}, UITheme.Tags.ToggleButton, function()
			promptProductRemote:FireServer("boost", boost.id)
		end)
	end

	------------------------------------------------------------ Clout packs
	local packHeader = section("CLOUT PACKS", 100)
	local packs = sortedValues(CloutPackConfig)
	table.sort(packs, function(a, b)
		return a.cloutAmount < b.cloutAmount
	end)
	local packRows = {}
	for i, pack in packs do
		local row = Kit.new("Frame", { Size = UDim2.new(1, -8, 0, 64), LayoutOrder = 100 + i, Parent = scroll }, UITheme.Tags.Card)
		Kit.label({ Size = UDim2.fromOffset(52, 64), Text = "$", TextSize = 34, TextColor3 = UITheme.Colors.Gold, Font = UITheme.Fonts.Display, Parent = row })
		Kit.label({
			Size = UDim2.new(1, -180, 1, 0),
			Position = UDim2.fromOffset(56, 0),
			Text = ("%s  ·  %s of income"):format(pack.name, Format.duration(pack.incomeSeconds)),
			TextSize = 18,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = row,
		})
		Kit.button({
			Size = UDim2.fromOffset(104, 44),
			Position = UDim2.new(1, -114, 0.5, -22),
			Text = "R$",
			TextSize = 18,
			Parent = row,
		}, UITheme.Tags.TabButton, function()
			promptProductRemote:FireServer("clout", pack.id)
		end)
		table.insert(packRows, row)
	end

	-- Fail closed: packs stay hidden until the server says they're allowed.
	local function setPacksVisible(visible: boolean)
		packHeader.Visible = visible
		for _, row in packRows do
			row.Visible = visible
		end
	end
	setPacksVisible(false)
	State.observe("policy", function(policy)
		setPacksVisible(not policy.paidRandomItemsRestricted)
	end)

	------------------------------------------------------------ Active boosts
	local function renderBoosts()
		local active = State.get("boosts") or {}
		for _, label in boostStatus do
			label.Text = ""
		end
		for _, entry in active do
			local label = boostStatus[entry.boostId]
			local remaining = entry.expiresAt - os.time()
			if label and remaining > 0 then
				label.Text = "ACTIVE · " .. Format.duration(remaining) .. " left"
			end
		end
	end
	State.observe("boosts", renderBoosts)
	task.spawn(function()
		while true do
			task.wait(1)
			renderBoosts()
		end
	end)
end

return ShopPanel
