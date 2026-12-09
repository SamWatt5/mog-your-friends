-- Global top-20 Mog Score leaderboard. Requests fresh data from
-- LeaderboardService every time the panel is opened; no local caching,
-- same pattern as InventoryPanel.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)

local getLeaderboardRemote = Net.get("GetLeaderboard")
local leaderboardDataRemote = Net.get("LeaderboardData")

local LeaderboardPanel = {}

local function buildRow(parent: Instance, rank: number, entry)
	local row = Instance.new("Frame")
	row.Name = "Rank" .. rank
	row.Size = UDim2.new(1, -8, 0, 28)
	row.BackgroundTransparency = 1
	row.Parent = parent

	local rankLabel = Instance.new("TextLabel")
	rankLabel.Size = UDim2.new(0, 30, 1, 0)
	rankLabel.BackgroundTransparency = 1
	rankLabel.Font = Enum.Font.GothamBold
	rankLabel.TextSize = 14
	rankLabel.TextColor3 = Color3.fromRGB(230, 200, 60)
	rankLabel.Text = "#" .. rank
	rankLabel.Parent = row

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Size = UDim2.new(1, -120, 1, 0)
	nameLabel.Position = UDim2.new(0, 30, 0, 0)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Enum.Font.Gotham
	nameLabel.TextSize = 14
	nameLabel.TextXAlignment = Enum.TextXAlignment.Left
	nameLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	nameLabel.Text = entry.name
	nameLabel.Parent = row

	local scoreLabel = Instance.new("TextLabel")
	scoreLabel.Size = UDim2.new(0, 90, 1, 0)
	scoreLabel.Position = UDim2.new(1, -90, 0, 0)
	scoreLabel.BackgroundTransparency = 1
	scoreLabel.Font = Enum.Font.GothamBold
	scoreLabel.TextSize = 14
	scoreLabel.TextXAlignment = Enum.TextXAlignment.Right
	scoreLabel.TextColor3 = Color3.fromRGB(200, 200, 200)
	scoreLabel.Text = tostring(entry.mogScore)
	scoreLabel.Parent = row
end

function LeaderboardPanel.init(screenGui: ScreenGui)
	local toggleButton = Instance.new("TextButton")
	toggleButton.Name = "LeaderboardToggle"
	toggleButton.Size = UDim2.new(0, 120, 0, 36)
	toggleButton.Position = UDim2.new(0, 10, 0, 410)
	toggleButton.BackgroundColor3 = Color3.fromRGB(110, 90, 30)
	toggleButton.Font = Enum.Font.GothamBold
	toggleButton.TextSize = 16
	toggleButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	toggleButton.Text = "Leaderboard"
	toggleButton.Parent = screenGui

	local panel = Instance.new("Frame")
	panel.Name = "LeaderboardPanel"
	panel.Size = UDim2.new(0, 280, 0, 320)
	panel.Position = UDim2.new(0, 140, 0, 410)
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
	title.Text = "Top Moggers"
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
	layout.Padding = UDim.new(0, 2)
	layout.Parent = scroll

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

	toggleButton.MouseButton1Click:Connect(function()
		panel.Visible = not panel.Visible
		if panel.Visible then
			getLeaderboardRemote:FireServer()
		end
	end)

	leaderboardDataRemote.OnClientEvent:Connect(render)
end

return LeaderboardPanel
