-- Global top-20 Mog Score leaderboard. Requests fresh data from
-- LeaderboardService every time the panel is opened; no local caching,
-- same pattern as InventoryPanel.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

local getLeaderboardRemote = Net.get("GetLeaderboard")
local leaderboardDataRemote = Net.get("LeaderboardData")

local Kit = require(script.Parent.Kit)
local Panels = require(script.Parent.Panels)
local Format = require(ReplicatedStorage.Shared.Format)

local LeaderboardPanel = {}
LeaderboardPanel.NAME = "Leaderboard"

local function buildRow(parent: Instance, rank: number, entry)
	local row = Instance.new("Frame")
	row.Name = "Rank" .. rank
	row.Size = UDim2.new(1, -8, 0, 34)
	row.Parent = parent
	UITheme.tag(row, UITheme.Tags.Card)

	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 8)
	padding.PaddingRight = UDim.new(0, 8)
	padding.Parent = row

	local rankLabel = Instance.new("TextLabel")
	rankLabel.Size = UDim2.new(0, 30, 1, 0)
	rankLabel.BackgroundTransparency = 1
	rankLabel.Font = Enum.Font.GothamBold
	rankLabel.TextSize = 14
	rankLabel.TextColor3 = rank <= 3 and UITheme.Colors.Gold or UITheme.Colors.TextSecondary
	rankLabel.Text = "#" .. rank
	rankLabel.Parent = row

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Size = UDim2.new(1, -120, 1, 0)
	nameLabel.Position = UDim2.new(0, 30, 0, 0)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Enum.Font.Gotham
	nameLabel.TextSize = 14
	nameLabel.TextXAlignment = Enum.TextXAlignment.Left
	nameLabel.TextColor3 = UITheme.Colors.TextPrimary
	nameLabel.Text = entry.name
	nameLabel.Parent = row

	local scoreLabel = Instance.new("TextLabel")
	scoreLabel.Size = UDim2.new(0, 90, 1, 0)
	scoreLabel.Position = UDim2.new(1, -90, 0, 0)
	scoreLabel.BackgroundTransparency = 1
	scoreLabel.Font = Enum.Font.GothamBold
	scoreLabel.TextSize = 14
	scoreLabel.TextXAlignment = Enum.TextXAlignment.Right
	scoreLabel.TextColor3 = UITheme.Colors.TextSecondary
	scoreLabel.Text = Format.abbreviate(entry.mogScore)
	scoreLabel.Parent = row
end

function LeaderboardPanel.init(_screenGui: ScreenGui)
	local _, content = Panels.create(LeaderboardPanel.NAME, "Top Moggers", Vector2.new(420, 480), function()
		getLeaderboardRemote:FireServer()
	end)

	local scroll = Kit.scroll({ Name = "List", Size = UDim2.fromScale(1, 1), Parent = content })
	Kit.padding(scroll, 4)
	Kit.list(scroll, 4)

	local function render(entries)
		for _, child in scroll:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end
		for rank, entry in entries do
			buildRow(scroll, rank, entry)
		end
	end

	leaderboardDataRemote.OnClientEvent:Connect(render)
end

return LeaderboardPanel
