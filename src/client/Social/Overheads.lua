-- Overhead nametags for every player, rendered locally from the Player
-- attributes OverheadService replicates (MogScore, TierName, TierColor,
-- Title, AuraName, AuraColor, Ascensions). Replaces Roblox's default
-- name/health display.
--
-- Each tag is a BillboardGui in PlayerGui adorned to the character's Head,
-- sized in studs so it shrinks with distance, hidden past MAX_DISTANCE,
-- and occluded by walls (AlwaysOnTop = false). Runs on require.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Format = require(ReplicatedStorage.Shared.Format)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Overheads = {}

local MAX_DISTANCE = 80
local SIZE = UDim2.fromScale(6.5, 2.9) -- studs
local OFFSET = Vector3.new(0, 3.2, 0) -- above the Head's centre
local FONT = UITheme.Fonts.Display
local OUTLINE = UITheme.Colors.Outline

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

type Tag = { gui: BillboardGui, refresh: () -> (), connections: { RBXScriptConnection } }
local tags: { [Player]: Tag } = {}
local playerConnections: { [Player]: { RBXScriptConnection } } = {}

local WATCHED = { "MogScore", "TierName", "TierColor", "Title", "AuraName", "AuraColor", "Ascensions", "IsVIP" }

local function text(parent: Instance, name: string, height: number, order: number, maxSize: number): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Size = UDim2.fromScale(1, height)
	label.LayoutOrder = order
	label.BackgroundTransparency = 1
	label.Font = FONT
	label.TextScaled = true
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 1
	label.Text = ""
	local stroke = Instance.new("UIStroke")
	stroke.Color = OUTLINE
	stroke.Thickness = 2
	stroke.Parent = label
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = maxSize
	limit.MinTextSize = 6
	limit.Parent = label
	label.Parent = parent
	return label
end

local function destroyTag(player: Player)
	local tag = tags[player]
	tags[player] = nil
	if tag then
		for _, connection in tag.connections do
			connection:Disconnect()
		end
		tag.gui:Destroy()
	end
end

local function buildTag(player: Player, character: Model)
	destroyTag(player)

	local head = character:WaitForChild("Head", 10)
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not head or not head:IsA("BasePart") or character.Parent == nil or player.Character ~= character then
		return
	end
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end

	local gui = Instance.new("BillboardGui")
	gui.Name = "Overhead_" .. player.UserId
	gui.Adornee = head
	gui.Size = SIZE
	gui.StudsOffset = OFFSET
	gui.MaxDistance = MAX_DISTANCE
	gui.AlwaysOnTop = false
	gui.LightInfluence = 0
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Bottom
	layout.Parent = gui

	-- Tier badge: colored pill
	local badge = Instance.new("Frame")
	badge.Name = "TierBadge"
	badge.Size = UDim2.fromScale(0.62, 0.17)
	badge.LayoutOrder = 1
	badge.BorderSizePixel = 0
	badge.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = badge
	local badgeStroke = Instance.new("UIStroke")
	badgeStroke.Color = OUTLINE
	badgeStroke.Thickness = 2
	badgeStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	badgeStroke.Parent = badge
	local badgeText = text(badge, "Text", 1, 1, 28)
	badgeText.Size = UDim2.fromScale(0.92, 0.9)
	badgeText.AnchorPoint = Vector2.new(0.5, 0.5)
	badgeText.Position = UDim2.fromScale(0.5, 0.5)

	local nameLabel = text(gui, "PlayerName", 0.25, 2, 40)
	local scoreLabel = text(gui, "Score", 0.2, 3, 32)
	scoreLabel.TextColor3 = UITheme.Colors.Gold
	local titleLabel = text(gui, "Title", 0.17, 4, 26)
	local auraLabel = text(gui, "Aura", 0.15, 5, 22)

	local function refresh()
		local tierName = player:GetAttribute("TierName")
		local tierColor = player:GetAttribute("TierColor")
		local score = player:GetAttribute("MogScore")
		local ascensions = player:GetAttribute("Ascensions")
		local color = if typeof(tierColor) == "Color3" then tierColor else Color3.fromRGB(120, 120, 120)

		badge.BackgroundColor3 = color
		badge.Visible = type(tierName) == "string"
		local ascText = if type(ascensions) == "number" and ascensions > 0 then ("  ⏫%d"):format(ascensions) else ""
		badgeText.Text = string.upper(if type(tierName) == "string" then tierName else "") .. ascText

		local vip = player:GetAttribute("IsVIP") == true
		nameLabel.Text = (if vip then "⭐ " else "") .. player.DisplayName
		scoreLabel.Text = "💎 " .. (if type(score) == "number" then Format.abbreviate(score) else "...")

		local title = player:GetAttribute("Title")
		titleLabel.Text = if type(title) == "string" then title else ""
		titleLabel.TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.35)
		titleLabel.Visible = titleLabel.Text ~= ""

		local auraName = player:GetAttribute("AuraName")
		local auraColor = player:GetAttribute("AuraColor")
		auraLabel.Visible = type(auraName) == "string" and auraName ~= ""
		auraLabel.Text = if auraLabel.Visible then "✨ " .. auraName else ""
		auraLabel.TextColor3 = if typeof(auraColor) == "Color3" then auraColor else Color3.new(1, 1, 1)
	end

	local connections = {}
	for _, attribute in WATCHED do
		table.insert(connections, player:GetAttributeChangedSignal(attribute):Connect(refresh))
	end
	table.insert(connections, player:GetPropertyChangedSignal("DisplayName"):Connect(refresh))
	-- Head can be replaced (avatar morph / scaling); rebuild if it goes away.
	table.insert(connections, head.AncestryChanged:Connect(function()
		if not head:IsDescendantOf(workspace) and player.Character == character and character.Parent then
			task.defer(function()
				if player.Character == character and character.Parent then
					buildTag(player, character)
				end
			end)
		end
	end))

	refresh()
	gui.Parent = playerGui
	tags[player] = { gui = gui, refresh = refresh, connections = connections }
end

local function onPlayer(player: Player)
	local connections = {
		player.CharacterAdded:Connect(function(character)
			buildTag(player, character)
		end),
		player.CharacterRemoving:Connect(function()
			destroyTag(player)
		end),
	}
	playerConnections[player] = connections
	if player.Character then
		task.spawn(buildTag, player, player.Character)
	end
end

for _, player in Players:GetPlayers() do
	onPlayer(player)
end
Players.PlayerAdded:Connect(onPlayer)
Players.PlayerRemoving:Connect(function(player)
	destroyTag(player)
	for _, connection in playerConnections[player] or {} do
		connection:Disconnect()
	end
	playerConnections[player] = nil
end)

-- The Head a player's tag is adorned to (MogCheck uses it for stamps).
function Overheads.getHead(player: Player): BasePart?
	local tag = tags[player]
	local adornee = tag and tag.gui.Adornee
	return if adornee and adornee:IsA("BasePart") then adornee else nil
end

return Overheads
