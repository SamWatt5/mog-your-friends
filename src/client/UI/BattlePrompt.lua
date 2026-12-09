-- Visual layer on top of StareDownController's remote wiring: a full-screen
-- flash + "CLICK NOW" on BattleGo, and a winner/loser banner on
-- BattleResult. Doesn't touch the BattleReact firing -- that still happens
-- in StareDownController so this can't interfere with the actual timing.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Net = require(ReplicatedStorage.Shared.Net)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Sound = require(script.Parent.Parent.Sound)

local battleGoRemote = Net.get("BattleGo")
local battleResultRemote = Net.get("BattleResult")

local BattlePrompt = {}

local RESULT_BANNER_SECONDS = 4

function BattlePrompt.init(screenGui: ScreenGui)
	local flash = Instance.new("Frame")
	flash.Name = "BattleFlash"
	flash.Size = UDim2.new(1, 0, 1, 0)
	flash.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	flash.BackgroundTransparency = 0.3
	flash.Visible = false
	flash.ZIndex = 100
	flash.Parent = screenGui

	local goLabel = Instance.new("TextLabel")
	goLabel.Name = "GoLabel"
	goLabel.Size = UDim2.new(1, 0, 0, 100)
	goLabel.Position = UDim2.new(0, 0, 0.4, 0)
	goLabel.BackgroundTransparency = 1
	goLabel.Font = Enum.Font.GothamBold
	goLabel.TextSize = 72
	goLabel.TextColor3 = UITheme.Colors.Magenta
	goLabel.TextStrokeTransparency = 0.5
	goLabel.Text = "CLICK NOW"
	goLabel.ZIndex = 101
	goLabel.Parent = flash

	local banner = Instance.new("TextLabel")
	banner.Name = "ResultBanner"
	banner.Size = UDim2.new(0, 500, 0, 60)
	banner.Position = UDim2.new(0.5, -250, 0.1, 0)
	banner.Font = Enum.Font.GothamBold
	banner.TextSize = 24
	banner.TextColor3 = UITheme.Colors.TextPrimary
	banner.Visible = false
	banner.ZIndex = 100
	banner.Parent = screenGui
	UITheme.tag(banner, UITheme.Tags.Panel)

	local awaitingInput = false
	local inputConnection: RBXScriptConnection? = nil

	local function hideFlash()
		if not awaitingInput then
			return
		end
		awaitingInput = false
		flash.Visible = false
		if inputConnection then
			inputConnection:Disconnect()
			inputConnection = nil
		end
	end

	battleGoRemote.OnClientEvent:Connect(function()
		awaitingInput = true
		flash.Visible = true
		inputConnection = UserInputService.InputBegan:Connect(hideFlash)
	end)

	battleResultRemote.OnClientEvent:Connect(function(winnerUserId: number, loserUserId: number, stolen: number?)
		hideFlash()

		local winner = Players:GetPlayerByUserId(winnerUserId)
		local loser = Players:GetPlayerByUserId(loserUserId)
		local me = Players.LocalPlayer.UserId

		if winnerUserId == me then
			Sound.play("battleWin")
			banner.TextColor3 = UITheme.Colors.Success
			banner.Text = ("YOU MOGGED %s! +%d Mog"):format(loser and loser.DisplayName or "them", stolen or 0)
		elseif loserUserId == me then
			Sound.play("battleLose")
			banner.TextColor3 = UITheme.Colors.Danger
			banner.Text = ("%s mogged you... -%d Mog"):format(winner and winner.DisplayName or "They", stolen or 0)
		else
			banner.TextColor3 = UITheme.Colors.TextPrimary
			banner.Text = ("%s mogged %s!"):format(winner and winner.Name or "Unknown", loser and loser.Name or "Unknown")
		end
		banner.Visible = true

		task.delay(RESULT_BANNER_SECONDS, function()
			banner.Visible = false
		end)
	end)
end

return BattlePrompt
