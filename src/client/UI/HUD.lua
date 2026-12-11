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
local Sound = require(script.Parent.Parent.Sound)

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
		if lastTierIndex and tierIndex > lastTierIndex then
			-- Tier up: big card pop + tier-coloured flash and ring (the
			-- celebration banner/sound comes from Effects).
			-- (Cards sit in a UIListLayout: no card scale, it would shove the row.)
			Kit.flash(mogCard, tier.color, 0.3)
			Kit.ripple(mogCard, nil, tier.color)
			Kit.pop(mogValue, 1.35, 0.25)
			Kit.pop(mogSub, 1.3, 0.25)
		elseif lastTierIndex and tierIndex ~= lastTierIndex then
			Kit.flash(mogCard, Color3.new(0, 0, 0), 0.6)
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

	-- Counter reactions. Passive income (a gain about the size of the
	-- per-second rate) gets a silent number bump so it feels like money
	-- printing; bigger gains (rewards, sales) bounce the number harder with
	-- a tick, throttled in Sound. Spending dips the number.
	-- The server only re-sends the rate every few seconds (and the tick that
	-- carries it arrives after that tick's CloutUpdated), so a boost/equip
	-- that raises income would make every passive tick look like a "big
	-- gain" until the refresh. Read the rate at check time, one frame later
	-- (so an IncomeUpdated from the same tick lands first), and also treat a
	-- gain equal to the previous one as steady passive income.
	local function currentRate(key: string): number
		local income = State.get("income")
		local rate = if type(income) == "table" then income[key] else nil
		return if type(rate) == "number" then rate else 0
	end
	-- Same gain as the previous one, about a farm tick (1s) later.
	local function isSteady(delta: number, previous: number?, since: number): boolean
		return previous ~= nil
			and previous > 0
			and since > 0.6
			and since < 1.6
			and math.abs(delta - previous) <= previous * 0.05
	end
	local lastClout, lastCloutGain, lastCloutAt = nil, nil, 0
	State.observe("clout", function(clout)
		if lastClout then
			local delta = clout - lastClout
			local previousGain, since = lastCloutGain, os.clock() - lastCloutAt
			lastCloutGain, lastCloutAt = if delta > 0 then delta else nil, os.clock()
			task.defer(function()
				if delta > math.max(currentRate("clout") * 1.5, 1) and not isSteady(delta, previousGain, since) then
					Kit.pop(cloutValue, 1.22, 0.22)
					Kit.flash(cloutCard, UITheme.Colors.Gold, 0.75)
					Sound.play("tick")
				elseif delta > 0 then
					Kit.pop(cloutValue, 1.08, 0.18)
				elseif delta < 0 then
					Kit.pop(cloutValue, 0.85, 0.2)
				end
			end)
		end
		lastClout = clout
	end)
	local lastMog, lastMogGain, lastMogAt = nil, nil, 0
	State.observe("mogScore", function(mogScore)
		if lastMog then
			local delta = mogScore - lastMog
			local previousGain, since = lastMogGain, os.clock() - lastMogAt
			lastMogGain, lastMogAt = if delta > 0 then delta else nil, os.clock()
			task.defer(function()
				if delta > math.max(currentRate("mog") * 1.5, 1) and not isSteady(delta, previousGain, since) then
					Kit.pop(mogValue, 1.22, 0.22)
					Sound.play("tick")
				elseif delta > 0 then
					Kit.pop(mogValue, 1.08, 0.18)
				end
			end)
		end
		lastMog = mogScore
	end)
end

return HUD
