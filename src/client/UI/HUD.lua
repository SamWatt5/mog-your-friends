-- Always-visible top bar: live Mog Score + tier name. Tier is computed
-- from TierConfig so thresholds live in one shared place, not here.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local TierConfig = require(ReplicatedStorage.Shared.Config.TierConfig)

local mogScoreUpdatedRemote = Net.get("MogScoreUpdated")

local HUD = {}

function HUD.init(screenGui: ScreenGui)
	local bar = Instance.new("Frame")
	bar.Name = "HUD"
	bar.Size = UDim2.new(1, 0, 0, 50)
	bar.Position = UDim2.new(0, 0, 0, 0)
	bar.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	bar.BackgroundTransparency = 0.2
	bar.BorderSizePixel = 0
	bar.Parent = screenGui

	local label = Instance.new("TextLabel")
	label.Name = "ScoreLabel"
	label.Size = UDim2.new(1, -20, 1, 0)
	label.Position = UDim2.new(0, 10, 0, 0)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = 22
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = ("Mog Score: 0 (%s)"):format(TierConfig.getTierName(0))
	label.Parent = bar

	mogScoreUpdatedRemote.OnClientEvent:Connect(function(mogScore: number)
		label.Text = ("Mog Score: %d (%s)"):format(math.floor(mogScore), TierConfig.getTierName(mogScore))
	end)
end

return HUD
