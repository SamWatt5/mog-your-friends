-- Always-visible top bar: live Mog Score + tier name, plus Clout balance.
-- Tier is computed from TierConfig so thresholds live in one shared place.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local TierConfig = require(ReplicatedStorage.Shared.Config.TierConfig)

local mogScoreUpdatedRemote = Net.get("MogScoreUpdated")
local cloutUpdatedRemote = Net.get("CloutUpdated")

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
	label.Size = UDim2.new(1, -220, 1, 0)
	label.Position = UDim2.new(0, 10, 0, 0)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = 22
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = ("Mog Score: 0 (%s)"):format(TierConfig.getTierName(0))
	label.Parent = bar

	local cloutLabel = Instance.new("TextLabel")
	cloutLabel.Name = "CloutLabel"
	cloutLabel.Size = UDim2.new(0, 170, 1, 0)
	cloutLabel.Position = UDim2.new(1, -180, 0, 0)
	cloutLabel.BackgroundTransparency = 1
	cloutLabel.Font = Enum.Font.GothamBold
	cloutLabel.TextSize = 22
	cloutLabel.TextColor3 = Color3.fromRGB(255, 215, 90)
	cloutLabel.TextXAlignment = Enum.TextXAlignment.Right
	cloutLabel.Text = "Clout: 0"
	cloutLabel.Parent = bar

	mogScoreUpdatedRemote.OnClientEvent:Connect(function(mogScore: number)
		label.Text = ("Mog Score: %d (%s)"):format(math.floor(mogScore), TierConfig.getTierName(mogScore))
	end)

	cloutUpdatedRemote.OnClientEvent:Connect(function(clout: number)
		cloutLabel.Text = ("Clout: %d"):format(math.floor(clout))
	end)
end

return HUD
