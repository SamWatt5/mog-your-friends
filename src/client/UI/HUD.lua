-- Top-center stat cluster, simulator style: a big Clout counter with its
-- live "+X/s" farm rate, and the Mog Score with tier name and a progress
-- bar to the next tier. Numbers count up smoothly instead of snapping,
-- which makes passive income feel alive.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local TierConfig = require(ReplicatedStorage.Shared.Config.TierConfig)
local Format = require(ReplicatedStorage.Shared.Format)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

local State = require(script.Parent.Parent.State)
local Kit = require(script.Parent.Kit)
local Art = require(script.Parent.Art)

local HUD = {}

-- Position and scale are owned by UI/Layout (fits between Roblox's topbar
-- buttons on phones).

-- Exposed so floating "+N" numbers can fly toward the counters.
HUD.cloutAnchor = nil :: GuiObject?
HUD.mogAnchor = nil :: GuiObject?

local CARD_WIDTH = 260
local CARD_HEIGHT = 70

local function statCard(parent: Instance, order: number, accent: Color3, icon: string, image: string?): (Frame, TextLabel, TextLabel)
	local card = Kit.new("Frame", {
		Size = UDim2.fromOffset(CARD_WIDTH, CARD_HEIGHT),
		LayoutOrder = order,
		Parent = parent,
	}, UITheme.Tags.Panel)
	-- Glossy pill plate (PS99-style currency counter); flat fallback keeps the accent outline.
	if not Kit.skin(card, "statPlate") then
		Kit.stroke(card, accent, 2.5, 0.1)
	end

	-- Big icon hanging off the left end of the plate.
	if image then
		Kit.icon({
			Size = UDim2.fromOffset(70, 70),
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, -18, 0.5, 0),
			ZIndex = 3,
			Parent = card,
		}, image, icon)
	else
		local iconLabel = Kit.label({
			Size = UDim2.fromOffset(52, 52),
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, -10, 0.5, 0),
			BackgroundTransparency = 0,
			BackgroundColor3 = accent,
			Text = icon,
			TextSize = 30,
			Font = UITheme.Fonts.Display,
			TextColor3 = UITheme.Colors.TextPrimary,
			ZIndex = 3,
			Parent = card,
		})
		Kit.corner(iconLabel, 26)
		Kit.stroke(iconLabel, UITheme.Colors.Outline, 3)
	end

	local value = Kit.label({
		Name = "Value",
		Size = UDim2.new(1, -74, 0, 30),
		Position = UDim2.fromOffset(58, 4),
		Text = "0",
		TextSize = 30,
		Font = UITheme.Fonts.Display,
		TextColor3 = accent,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 2,
		Parent = card,
	})
	Kit.textStroke(value, 3)
	local sub = Kit.label({
		Name = "Sub",
		Size = UDim2.new(1, -74, 0, 18),
		Position = UDim2.fromOffset(58, 32),
		Text = "",
		TextSize = 14,
		TextScaled = true, -- shrinks long tier lines; Layout raises the cap on small screens
		Font = UITheme.Fonts.Display,
		TextColor3 = UITheme.Colors.TextSecondary,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 2,
		Parent = card,
	})
	Kit.new("UITextSizeConstraint", { MaxTextSize = 14, MinTextSize = 8, Parent = sub })
	Kit.textStroke(sub, 2)
	return card, value, sub
end

function HUD.init(screenGui: ScreenGui)
	local row = Kit.new("Frame", {
		Name = "HUD",
		Size = UDim2.fromOffset(CARD_WIDTH * 2 + 40, CARD_HEIGHT),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 10),
		BackgroundTransparency = 1,
		Parent = screenGui,
	})
	local layout = Kit.list(row, 28, true)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center

	local cloutCard, cloutValue, cloutSub = statCard(row, 1, UITheme.Colors.Gold, "$", Art.get("currency", "Clout"))
	local mogCard, mogValue, mogSub = statCard(row, 2, UITheme.Colors.Magenta, "M", Art.get("currency", "Mog"))
	HUD.cloutAnchor = cloutCard
	HUD.mogAnchor = mogCard

	-- Progress to next tier, along the bottom edge of the Mog card.
	local _, setProgress = Kit.progressBar({
		Size = UDim2.new(1, -78, 0, 12),
		Position = UDim2.fromOffset(56, 51),
		ZIndex = 2,
		Parent = mogCard,
	}, UITheme.Colors.Magenta)

	-- Smooth count-up: displayed values chase the real ones every frame.
	local shownClout, targetClout = 0, 0
	local shownMog, targetMog = 0, 0
	local lastTierIndex = nil

	RunService.RenderStepped:Connect(function(dt)
		local alpha = math.clamp(dt * 8, 0, 1)
		shownClout += (targetClout - shownClout) * alpha
		shownMog += (targetMog - shownMog) * alpha
		if math.abs(targetClout - shownClout) < 0.5 then
			shownClout = targetClout
		end
		if math.abs(targetMog - shownMog) < 0.5 then
			shownMog = targetMog
		end
		cloutValue.Text = Format.abbreviate(math.floor(shownClout))
		mogValue.Text = Format.abbreviate(math.floor(shownMog))
	end)

	State.observe("clout", function(clout)
		targetClout = clout
	end)

	State.observe("mogScore", function(mogScore)
		targetMog = mogScore
		local tierIndex = TierConfig.getTierIndex(mogScore)
		local tier = TierConfig.tiers[tierIndex]
		local nextThreshold = TierConfig.getNextThreshold(mogScore)
		if nextThreshold then
			setProgress((mogScore - tier.minScore) / (nextThreshold - tier.minScore))
			mogSub.Text = ("%s  ·  next %s"):format(tier.name, Format.abbreviate(nextThreshold))
		else
			setProgress(1)
			mogSub.Text = tier.name .. "  ·  MAX — Ascend!"
		end
		mogSub.TextColor3 = tier.color
		if lastTierIndex and tierIndex ~= lastTierIndex then
			Kit.pop(mogCard, 1.25)
		end
		lastTierIndex = tierIndex
	end)

	State.observe("income", function(income)
		local text = ("+%s/s"):format(Format.abbreviate(income.clout))
		if income.multiplier and income.multiplier > 1.001 then
			text ..= ("  (x%.2f)"):format(income.multiplier)
		end
		cloutSub.Text = text
	end)

	-- Subtle pulse each time passive income lands, so it feels like money printing.
	local lastClout = nil
	State.observe("clout", function(clout)
		if lastClout and clout > lastClout then
			Kit.pop(cloutCard, 0.96)
		end
		lastClout = clout
	end)
end

return HUD
