-- Full-screen capsule opening: the capsule shakes harder and harder, then
-- bursts into one card per Aura, colored by rarity. Rare+ pulls get a
-- longer build-up and a bigger sound, the dopamine beat of every hatching sim.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local AuraUtil = require(ReplicatedStorage.Shared.AuraUtil)
local Format = require(ReplicatedStorage.Shared.Format)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local CapsuleConfig = require(ReplicatedStorage.Shared.Config.CapsuleConfig)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)
local MutationConfig = require(ReplicatedStorage.Shared.Config.MutationConfig)

local Kit = require(script.Parent.Kit)
local Art = require(script.Parent.Art)
local Sound = require(script.Parent.Parent.Sound)

local HatchReveal = {}

local overlay: Frame
local capsuleIcon: ImageLabel
local capsuleEmoji: TextLabel
local glow: Frame
local cardRow: Frame
local hint: TextLabel
local queue = {}
local playing = false

local function buildCard(result, index: number): Frame
	local def, mutation = AuraUtil.parse(result.itemId)
	local rarityColor = RarityConfig[result.rarity] and RarityConfig[result.rarity].color or Color3.new(1, 1, 1)

	local card = Kit.new("Frame", {
		Size = UDim2.fromOffset(180, 230),
		LayoutOrder = index,
		BackgroundColor3 = UITheme.Colors.Card,
		ZIndex = 112,
		Parent = cardRow,
	})
	Kit.corner(card, 16)
	Kit.stroke(card, mutation and MutationConfig.byName[mutation].color or rarityColor, 4)
	Kit.new("UIGradient", {
		Color = ColorSequence.new(rarityColor:Lerp(Color3.new(0, 0, 0), 0.55), UITheme.Colors.Background),
		Rotation = 90,
		Parent = card,
	})

	Kit.icon({
		Size = UDim2.fromOffset(100, 100),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 6),
		TextSize = 80,
		TextColor3 = mutation and MutationConfig.byName[mutation].color or rarityColor,
		ZIndex = 113,
		Parent = card,
	}, Art.aura(result.itemId), "✨")
	Kit.label({
		Size = UDim2.new(1, -12, 0, 44),
		Position = UDim2.fromOffset(6, 108),
		Text = def and AuraUtil.displayName(result.itemId) or result.itemId,
		TextSize = 18,
		TextWrapped = true,
		Font = Enum.Font.GothamBlack,
		ZIndex = 113,
		Parent = card,
	})
	Kit.label({
		Size = UDim2.new(1, 0, 0, 22),
		Position = UDim2.fromOffset(0, 154),
		Text = string.upper(result.rarity),
		TextSize = 16,
		Font = Enum.Font.GothamBlack,
		TextColor3 = rarityColor,
		ZIndex = 113,
		Parent = card,
	})
	Kit.label({
		Size = UDim2.new(1, 0, 0, 20),
		Position = UDim2.fromOffset(0, 178),
		Text = ("+%s $/s"):format(Format.abbreviate(AuraUtil.income(result.itemId))),
		TextSize = 14,
		TextColor3 = UITheme.Colors.Gold,
		ZIndex = 113,
		Parent = card,
	})
	local tags = {}
	if result.isNew then
		table.insert(tags, "NEW!")
	end
	if result.equipped then
		table.insert(tags, "EQUIPPED")
	end
	Kit.label({
		Size = UDim2.new(1, 0, 0, 20),
		Position = UDim2.fromOffset(0, 202),
		Text = table.concat(tags, " · "),
		TextSize = 13,
		TextColor3 = UITheme.Colors.Success,
		ZIndex = 113,
		Parent = card,
	})
	return card
end

local function bestRarityIndex(results): number
	local best = 1
	for _, result in results do
		best = math.max(best, AuraUtil.rarityIndex(result.rarity))
	end
	return best
end

local function play(capsuleId: string, results)
	playing = true
	local capsule = CapsuleConfig.byId[capsuleId]
	local best = bestRarityIndex(results)

	Kit.clear(cardRow)
	overlay.Visible = true
	overlay.BackgroundTransparency = 1
	TweenService:Create(overlay, TweenInfo.new(0.2), { BackgroundTransparency = 0.25 }):Play()

	capsuleIcon.Visible = true
	local capsuleArt = Art.get("capsule", capsuleId)
	capsuleIcon.Image = capsuleArt or ""
	capsuleEmoji.Visible = capsuleArt == nil
	glow.BackgroundColor3 = capsule and capsule.color or UITheme.Colors.Violet
	glow.Size = UDim2.fromOffset(220, 220)
	glow.BackgroundTransparency = 0.5
	glow.Visible = true
	capsuleIcon.Rotation = 0
	capsuleIcon.Size = UDim2.fromOffset(180, 180)
	hint.Text = capsule and capsule.name or ""

	-- Shake: more wobbles and a longer build-up for better pulls.
	local shakes = 4 + math.max(0, best - 2) * 2
	Sound.play("shake")
	for i = 1, shakes do
		local angle = (i % 2 == 0 and 1 or -1) * (8 + i * 2)
		TweenService:Create(capsuleIcon, TweenInfo.new(0.08), { Rotation = angle }):Play()
		task.wait(0.09 + i * 0.01)
	end
	-- Flash in the best rarity's color right before the burst.
	local bestColor = RarityConfig[RarityConfig.order[best]].color
	glow.BackgroundColor3 = bestColor
	TweenService:Create(glow, TweenInfo.new(0.2), { Size = UDim2.fromOffset(900, 900), BackgroundTransparency = 1 }):Play()
	TweenService:Create(capsuleIcon, TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.In), {
		Size = UDim2.fromOffset(320, 320),
		Rotation = 0,
	}):Play()
	task.wait(0.2)
	capsuleIcon.Visible = false
	glow.Visible = false

	Sound.play(best >= 4 and "legendary" or "reward")
	for index, result in results do
		local card = buildCard(result, index)
		Kit.pop(card, 0.3)
		task.wait(0.12)
	end
	hint.Text = "Click anywhere to continue"

	-- Auto-dismiss after a moment, or on click.
	local closed = false
	local function close()
		if closed then
			return
		end
		closed = true
		overlay.Visible = false
		playing = false
		if #queue > 0 then
			local nextEntry = table.remove(queue, 1)
			task.spawn(play, nextEntry.capsuleId, nextEntry.results)
		end
	end
	local connection
	connection = overlay.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			connection:Disconnect()
			close()
		end
	end)
	task.delay(best >= 4 and 6 or 3.5, function()
		connection:Disconnect()
		close()
	end)
end

function HatchReveal.init(screenGui: ScreenGui)
	overlay = Kit.new("Frame", {
		Name = "HatchReveal",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.25,
		Active = true,
		Visible = false,
		ZIndex = 110,
		Parent = screenGui,
	})

	glow = Kit.new("Frame", {
		Size = UDim2.fromOffset(220, 220),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		BackgroundTransparency = 0.5,
		Visible = false,
		ZIndex = 110,
		Parent = overlay,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = glow })
	Kit.stroke(glow, Color3.new(1, 1, 1), 4, 0.4)

	-- ImageLabel so capsule art can drop in; the emoji child covers capsules without art.
	capsuleIcon = Kit.new("ImageLabel", {
		Size = UDim2.fromOffset(180, 180),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		ZIndex = 111,
		Parent = overlay,
	})
	capsuleEmoji = Kit.label({
		Size = UDim2.fromScale(1, 1),
		Text = "💊",
		TextScaled = true,
		ZIndex = 111,
		Parent = capsuleIcon,
	})

	cardRow = Kit.new("Frame", {
		Size = UDim2.new(1, 0, 0, 240),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		BackgroundTransparency = 1,
		ZIndex = 111,
		Parent = overlay,
	})
	local layout = Kit.list(cardRow, 16, true)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center

	hint = Kit.label({
		Size = UDim2.new(1, 0, 0, 30),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.72),
		Text = "",
		TextSize = 20,
		TextColor3 = UITheme.Colors.TextSecondary,
		ZIndex = 111,
		Parent = overlay,
	})

	Net.get("CapsuleResult").OnClientEvent:Connect(function(capsuleId: string, results)
		if playing then
			table.insert(queue, { capsuleId = capsuleId, results = results })
		else
			task.spawn(play, capsuleId, results)
		end
	end)
end

return HatchReveal
