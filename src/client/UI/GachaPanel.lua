-- Standard capsule button + a short result popup colored by rarity.
-- Premium capsules aren't client-fireable (Robux receipt only), so there's
-- no button for that here.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local AuraCatalog = require(ReplicatedStorage.Shared.Config.AuraCatalog)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)

local openCapsuleRemote = Net.get("OpenCapsule")
local capsuleResultRemote = Net.get("CapsuleResult")

local GachaPanel = {}

local POPUP_SECONDS = 3

function GachaPanel.init(screenGui: ScreenGui)
	local frame = Instance.new("Frame")
	frame.Name = "GachaPanel"
	frame.Size = UDim2.new(0, 220, 0, 50)
	frame.Position = UDim2.new(0, 10, 0, 300)
	frame.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	frame.BackgroundTransparency = 0.2
	frame.BorderSizePixel = 0
	frame.Parent = screenGui

	local button = Instance.new("TextButton")
	button.Name = "OpenCapsule"
	button.Size = UDim2.new(1, -12, 1, -12)
	button.Position = UDim2.new(0, 6, 0, 6)
	button.BackgroundColor3 = Color3.fromRGB(120, 90, 50)
	button.Font = Enum.Font.GothamBold
	button.TextSize = 16
	button.TextColor3 = Color3.fromRGB(255, 255, 255)
	button.Text = "Open Standard Capsule"
	button.Parent = frame

	local popup = Instance.new("TextLabel")
	popup.Name = "ResultPopup"
	popup.Size = UDim2.new(0, 260, 0, 60)
	popup.Position = UDim2.new(0, 240, 0, 300)
	popup.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	popup.BackgroundTransparency = 0.1
	popup.BorderSizePixel = 0
	popup.Font = Enum.Font.GothamBold
	popup.TextSize = 18
	popup.TextWrapped = true
	popup.Visible = false
	popup.Parent = screenGui

	button.MouseButton1Click:Connect(function()
		openCapsuleRemote:FireServer("Standard")
	end)

	-- Token guards against an older popup's delayed hide clobbering a
	-- newer result if capsules are opened back-to-back.
	local hideToken = 0
	capsuleResultRemote.OnClientEvent:Connect(function(auraId: string, rarity: string)
		local def = AuraCatalog[auraId]
		local rarityInfo = RarityConfig[rarity]

		popup.TextColor3 = rarityInfo and rarityInfo.color or Color3.fromRGB(255, 255, 255)
		popup.Text = ("%s!\n%s"):format(rarity, def and def.name or auraId)
		popup.Visible = true

		hideToken += 1
		local myToken = hideToken
		task.delay(POPUP_SECONDS, function()
			if myToken == hideToken then
				popup.Visible = false
			end
		end)
	end)
end

return GachaPanel
