-- Capsule shop. Every capsule shows its exact % odds (server-computed,
-- including the player's current luck) and pity progress next to the buy
-- buttons, as Roblox requires for paid random items. The Premium (Robux)
-- capsule is hidden where paid random items are restricted.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Format)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local CapsuleConfig = require(ReplicatedStorage.Shared.Config.CapsuleConfig)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)

local State = require(script.Parent.Parent.State)
local Kit = require(script.Parent.Kit)
local Art = require(script.Parent.Art)
local Panels = require(script.Parent.Panels)

local openCapsuleRemote = Net.get("OpenCapsule")
local promptProductRemote = Net.get("PromptProduct")
local requestOddsRemote = Net.get("RequestCapsuleOdds")

local CapsulePanel = {}
CapsulePanel.NAME = "Capsules"

local function percentText(percent: number): string
	if percent >= 10 then
		return ("%.1f%%"):format(percent)
	elseif percent >= 0.1 then
		return ("%.2f%%"):format(percent)
	end
	return ("%.3f%%"):format(percent)
end

local function buildCapsuleCard(parent: Instance, capsule, order: number)
	local card = Kit.new("Frame", {
		Name = capsule.id,
		Size = UDim2.new(1, -10, 0, 150),
		LayoutOrder = order,
		Parent = parent,
	}, UITheme.Tags.Card)
	Kit.stroke(card, capsule.color, 2, 0.3)

	local icon = Kit.icon({
		Size = UDim2.fromOffset(76, 76),
		Position = UDim2.fromOffset(10, 8),
		TextScaled = true,
		TextColor3 = capsule.color,
		Parent = card,
	}, Art.get("capsule", capsule.id), "💊")
	Kit.label({
		Size = UDim2.new(0, 180, 0, 26),
		Position = UDim2.fromOffset(92, 10),
		Text = capsule.name,
		TextSize = 20,
		Font = Enum.Font.GothamBlack,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = card,
	})
	Kit.label({
		Size = UDim2.new(0, 180, 0, 20),
		Position = UDim2.fromOffset(92, 36),
		Text = capsule.cloutCost and ("$ " .. Format.abbreviate(capsule.cloutCost)) or "Robux",
		TextSize = 16,
		TextColor3 = UITheme.Colors.Gold,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = card,
	})
	local pityLabel = Kit.label({
		Name = "Pity",
		Size = UDim2.new(0, 200, 0, 18),
		Position = UDim2.fromOffset(92, 58),
		Text = "",
		TextSize = 12,
		TextColor3 = UITheme.Colors.TextSecondary,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = card,
	})

	-- Odds table: one chip per rarity this capsule can drop.
	local oddsRow = Kit.new("Frame", {
		Name = "Odds",
		Size = UDim2.new(1, -24, 0, 40),
		Position = UDim2.new(0, 12, 1, -50),
		BackgroundTransparency = 1,
		Parent = card,
	})
	Kit.list(oddsRow, 6, true)

	-- Buy buttons, top-right.
	local buttons = Kit.new("Frame", {
		Size = UDim2.fromOffset(200, 40),
		Position = UDim2.new(1, -212, 0, 14),
		BackgroundTransparency = 1,
		Parent = card,
	})
	local buttonLayout = Kit.list(buttons, 8, true)
	buttonLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right

	if capsule.cloutCost then
		Kit.button({ Size = UDim2.fromOffset(90, 40), Text = "Open x1", TextSize = 15, LayoutOrder = 1, Parent = buttons }, nil, function()
			Kit.pop(icon, 0.7)
			openCapsuleRemote:FireServer(capsule.id, 1)
		end)
		Kit.button({ Size = UDim2.fromOffset(90, 40), Text = "Open x3", TextSize = 15, LayoutOrder = 2, Parent = buttons }, nil, function()
			Kit.pop(icon, 0.7)
			openCapsuleRemote:FireServer(capsule.id, 3)
		end)
	else
		Kit.button({ Size = UDim2.fromOffset(120, 40), Text = "Buy (R$)", TextSize = 15, Parent = buttons }, nil, function()
			promptProductRemote:FireServer("capsule", capsule.id)
		end)
	end

	return card, oddsRow, pityLabel
end

function CapsulePanel.init(_screenGui: ScreenGui)
	local _, content = Panels.create(CapsulePanel.NAME, "Capsules", Vector2.new(640, 560), function()
		requestOddsRemote:FireServer()
	end)

	local luckLabel = Kit.label({
		Size = UDim2.new(1, 0, 0, 20),
		Text = "",
		TextSize = 14,
		TextColor3 = UITheme.Colors.Success,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = content,
	})

	local scroll = Kit.scroll({ Size = UDim2.new(1, 0, 1, -50), Position = UDim2.fromOffset(0, 24), Parent = content })
	Kit.padding(scroll, 4)
	Kit.list(scroll, 10)

	local mutationLabel = Kit.label({
		Size = UDim2.new(1, 0, 0, 22),
		Position = UDim2.new(0, 0, 1, -22),
		Text = "",
		TextSize = 12,
		TextColor3 = UITheme.Colors.TextSecondary,
		Parent = content,
	})

	local refs = {}
	for order, capsule in CapsuleConfig.list do
		local card, oddsRow, pityLabel = buildCapsuleCard(scroll, capsule, order)
		refs[capsule.id] = { card = card, oddsRow = oddsRow, pityLabel = pityLabel, def = capsule }
	end
	-- Robux capsule stays hidden until the server confirms it's allowed (fail closed).
	refs.Premium.card.Visible = false

	State.observe("odds", function(odds)
		luckLabel.Text = odds.luck > 0 and ("🍀 Luck bonus active: +%d%%"):format(math.floor(odds.luck * 100)) or ""

		local mutationParts = {}
		for _, entry in odds.mutations do
			table.insert(mutationParts, ("%s %s"):format(entry.name, percentText(entry.percent)))
		end
		mutationLabel.Text = "Mutation chance on every hatch: " .. table.concat(mutationParts, " · ")

		for capsuleId, info in odds.capsules do
			local ref = refs[capsuleId]
			if ref then
				Kit.clear(ref.oddsRow)
				for order, entry in info.rarities do
					local chip = Kit.label({
						Size = UDim2.fromOffset(92, 38),
						LayoutOrder = order,
						BackgroundTransparency = 0,
						BackgroundColor3 = UITheme.Colors.Background,
						Text = ("%s\n%s"):format(entry.rarity, percentText(entry.percent)),
						TextSize = 12,
						TextColor3 = RarityConfig[entry.rarity].color,
						Parent = ref.oddsRow,
					})
					Kit.corner(chip, 6)
				end
				local remaining = ref.def.pityThreshold - info.pity
				ref.pityLabel.Text = ("%s+ guaranteed in %d opens"):format(ref.def.pityFloor, math.max(1, remaining))
			end
		end
	end)

	State.observe("policy", function(policy)
		local premium = refs.Premium
		if premium then
			premium.card.Visible = not policy.paidRandomItemsRestricted
		end
	end)
end

return CapsulePanel
