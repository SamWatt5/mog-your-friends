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
			TextSize = 14,
			Font = Enum.Font.GothamBlack,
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
		local row = Kit.new("Frame", { Size = UDim2.new(1, -8, 0, 64), LayoutOrder = 1 + i, Parent = scroll }, UITheme.Tags.Card)
		Kit.label({ Size = UDim2.fromOffset(52, 64), Text = BOOST_ICONS[boost.id] or "⚡", TextSize = 30, Parent = row })
		Kit.label({
			Size = UDim2.new(1, -290, 0, 36),
			Position = UDim2.fromOffset(56, 4),
			Text = boost.name,
			TextSize = 14,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = row,
		})
		boostStatus[boost.id] = Kit.label({
			Size = UDim2.new(1, -290, 0, 18),
			Position = UDim2.fromOffset(56, 40),
			Text = "",
			TextSize = 12,
			TextColor3 = UITheme.Colors.Success,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = row,
		})
		Kit.button({
			Size = UDim2.fromOffset(110, 40),
			Position = UDim2.new(1, -230, 0.5, -20),
			Text = "$ " .. Format.abbreviate(boost.cloutCost),
			TextSize = 15,
			Parent = row,
		}, nil, function()
			buyBoostRemote:FireServer(boost.id)
		end)
		Kit.button({
			Size = UDim2.fromOffset(100, 40),
			Position = UDim2.new(1, -112, 0.5, -20),
			Text = "R$",
			TextSize = 15,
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
		local row = Kit.new("Frame", { Size = UDim2.new(1, -8, 0, 56), LayoutOrder = 100 + i, Parent = scroll }, UITheme.Tags.Card)
		Kit.label({ Size = UDim2.fromOffset(52, 56), Text = "$", TextSize = 30, TextColor3 = UITheme.Colors.Gold, Font = Enum.Font.GothamBlack, Parent = row })
		Kit.label({
			Size = UDim2.new(1, -180, 1, 0),
			Position = UDim2.fromOffset(56, 0),
			Text = ("%s  ·  +%s Clout"):format(pack.name, Format.abbreviate(pack.cloutAmount)),
			TextSize = 15,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = row,
		})
		Kit.button({
			Size = UDim2.fromOffset(100, 40),
			Position = UDim2.new(1, -112, 0.5, -20),
			Text = "R$",
			TextSize = 15,
			Parent = row,
		}, nil, function()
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
