-- Visual layer on top of StareDownController's remote wiring: a soft
-- full-screen flash (radial pop, glowing screen edges, sunburst) + "CLICK NOW" on BattleGo, and a winner/loser banner on
-- BattleResult. Doesn't touch the BattleReact firing -- that still happens
-- in StareDownController so this can't interfere with the actual timing.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Sound = require(script.Parent.Parent.Sound)
local Effects = require(script.Parent.Effects)
local Kit = require(script.Parent.Kit)
local TaskAnimator = require(script.Parent.Parent.Animations.TaskAnimator)

local battleGoRemote = Net.get("BattleGo")
local battleResultRemote = Net.get("BattleResult")

local BattlePrompt = {}

local RESULT_BANNER_SECONDS = 4

function BattlePrompt.init(screenGui: ScreenGui)
	-- Container for the GO signal: no solid rectangle, just soft light.
	local flash = Instance.new("Frame")
	flash.Name = "BattleFlash"
	flash.Size = UDim2.new(1, 0, 1, 0)
	flash.BackgroundColor3 = Color3.new(0, 0, 0)
	flash.BackgroundTransparency = 0.75 -- light dim so the signal pops
	flash.Visible = false
	flash.ZIndex = 100
	flash.Parent = screenGui

	-- Glowing screen edges (soft gradients fading toward the centre).
	local edgeSpecs = {
		{ UDim2.new(1, 0, 0.2, 0), UDim2.fromScale(0, 0), 90 },
		{ UDim2.new(1, 0, 0.2, 0), UDim2.fromScale(0, 0.8), -90 },
		{ UDim2.new(0.14, 0, 1, 0), UDim2.fromScale(0, 0), 0 },
		{ UDim2.new(0.14, 0, 1, 0), UDim2.fromScale(0.86, 0), 180 },
	}
	for i, spec in edgeSpecs do
		local edge = Instance.new("Frame")
		edge.Name = "Edge" .. i
		edge.Size = spec[1]
		edge.Position = spec[2]
		edge.BackgroundColor3 = UITheme.Colors.Magenta
		edge.BackgroundTransparency = 0.3
		edge.BorderSizePixel = 0
		edge.ZIndex = 100
		local gradient = Instance.new("UIGradient")
		gradient.Rotation = spec[3]
		gradient.Transparency = NumberSequence.new(0, 1)
		gradient.Parent = edge
		edge.Parent = flash
	end
	-- Soft glow + turning sunburst behind the words.
	local goCenter = UDim2.new(0.5, 0, 0.4, 50)
	-- Spun only while the prompt is up (an endless tween would keep running
	-- on the hidden frame for the whole session).
	local sunburst = Effects.sunburst(flash, goCenter, {
		count = 6,
		width = 120,
		length = 1400,
		zIndex = 100,
		color = Color3.fromRGB(255, 200, 245),
		transparency = 0.45,
		spin = 0,
	})
	local sunburstTween: Tween? = nil
	local function spinSunburst(on: boolean)
		if sunburstTween then
			sunburstTween:Cancel()
			sunburstTween = nil
		end
		if on then
			sunburst.Rotation = 0
			sunburstTween = TweenService:Create(sunburst, TweenInfo.new(8, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1), {
				Rotation = 360,
			})
			sunburstTween:Play()
		end
	end
	Effects.vfxImage("glow", {
		Name = "GoGlow",
		Size = UDim2.fromOffset(1100, 520),
		Position = goCenter,
		ImageColor3 = UITheme.Colors.Magenta,
		ImageTransparency = 0.4,
		ZIndex = 100,
		Parent = flash,
	})

	local goLabel = Instance.new("TextLabel")
	goLabel.Name = "GoLabel"
	goLabel.Size = UDim2.new(1, 0, 0, 100)
	goLabel.Position = UDim2.new(0, 0, 0.4, 0)
	goLabel.BackgroundTransparency = 1
	goLabel.Font = UITheme.Fonts.Display
	goLabel.TextSize = 88
	goLabel.TextScaled = true -- fits portrait phones; capped at the desktop size
	local goSizeCap = Instance.new("UITextSizeConstraint")
	goSizeCap.MaxTextSize = 88
	goSizeCap.Parent = goLabel
	goLabel.TextColor3 = UITheme.Colors.Magenta
	goLabel.Text = "CLICK NOW" -- "TAP NOW" on touch (set on each BattleGo)
	goLabel.ZIndex = 101
	goLabel.Parent = flash
	local goStroke = Instance.new("UIStroke")
	goStroke.Color = UITheme.Colors.Outline
	goStroke.Thickness = 6
	goStroke.Parent = goLabel
	local goScale = Instance.new("UIScale")
	goScale.Parent = goLabel

	local banner = Instance.new("TextLabel")
	banner.Name = "ResultBanner"
	-- 540px on desktop, shrinks to the screen width on phones.
	banner.Size = UDim2.new(0.92, 0, 0, 70)
	banner.AnchorPoint = Vector2.new(0.5, 0)
	banner.Position = UDim2.new(0.5, 0, 0.1, 0)
	banner.Font = UITheme.Fonts.Display
	banner.TextSize = 28
	banner.TextWrapped = true
	local bannerWidthCap = Instance.new("UISizeConstraint")
	bannerWidthCap.MaxSize = Vector2.new(540, math.huge)
	bannerWidthCap.Parent = banner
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
		spinSunburst(false)
		if inputConnection then
			inputConnection:Disconnect()
			inputConnection = nil
		end
	end

	battleGoRemote.OnClientEvent:Connect(function()
		awaitingInput = true
		flash.Visible = true
		goLabel.Text = Kit.pressWord(true) .. " NOW"
		spinSunburst(true)
		-- Short soft pop of light (white -> magenta), not a solid white screen.
		Effects.softFlash(flash, UITheme.Colors.Magenta, { peak = 0.1, white = true, duration = 0.35, center = goCenter, zIndex = 100 })
		goScale.Scale = 0.4
		TweenService:Create(goScale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		if inputConnection then
			inputConnection:Disconnect()
		end
		inputConnection = UserInputService.InputBegan:Connect(hideFlash)
	end)

	battleResultRemote.OnClientEvent:Connect(function(winnerUserId: number, loserUserId: number, stolen: number?)
		hideFlash()

		local winner = Players:GetPlayerByUserId(winnerUserId)
		local loser = Players:GetPlayerByUserId(loserUserId)
		local me = Players.LocalPlayer.UserId

		if winnerUserId == me then
			Sound.play("battleWin")
			TaskAnimator.emote("emote_mog")
			banner.TextColor3 = UITheme.Colors.Success
			banner.Text = ("YOU MOGGED %s! +%d Mog"):format(loser and loser.DisplayName or "them", stolen or 0)
		elseif loserUserId == me then
			Sound.play("battleLose")
			TaskAnimator.emote("emote_mogged")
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
