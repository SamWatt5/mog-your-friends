-- Feedback layer: toasts (Notify), the server-wide shout-out banner
-- (Announce), floating "+N" numbers, and full-screen celebrations for
-- tier-ups and ascensions.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Format)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local TierConfig = require(ReplicatedStorage.Shared.Config.TierConfig)

local Kit = require(script.Parent.Kit)
local Sound = require(script.Parent.Parent.Sound)

local Effects = {}

local screenGui: ScreenGui
local toastStack: Frame
local bannerQueue: { { text: string, color: Color3 } } = {}
local bannerBusy = false
local banner: TextLabel

local TOAST_COLORS = {
	info = UITheme.Colors.Violet,
	success = UITheme.Colors.Success,
	error = UITheme.Colors.Danger,
	reward = UITheme.Colors.Gold,
}

function Effects.toast(text: string, kind: string?)
	local color = TOAST_COLORS[kind or "info"] or UITheme.Colors.Violet
	local toast = Kit.label({
		Size = UDim2.fromOffset(300, 40),
		BackgroundTransparency = 0.05,
		BackgroundColor3 = UITheme.Colors.Background,
		Text = text,
		TextSize = 15,
		TextWrapped = true,
		ZIndex = 80,
		Parent = toastStack,
	})
	Kit.corner(toast, 10)
	Kit.stroke(toast, color, 2)
	Kit.pop(toast, 0.6)
	Sound.play(kind == "error" and "error" or "notify")
	task.delay(3, function()
		local fade = TweenService:Create(toast, TweenInfo.new(0.3), { TextTransparency = 1, BackgroundTransparency = 1 })
		fade:Play()
		fade.Completed:Wait()
		toast:Destroy()
	end)
end

local function showNextBanner()
	if bannerBusy or #bannerQueue == 0 then
		return
	end
	bannerBusy = true
	local entry = table.remove(bannerQueue, 1)
	banner.Text = entry.text
	banner.TextColor3 = entry.color
	banner.Position = UDim2.new(0.5, 0, 0, -60)
	banner.Visible = true
	TweenService:Create(banner, TweenInfo.new(0.4, Enum.EasingStyle.Back), { Position = UDim2.new(0.5, 0, 0, 84) }):Play()
	task.delay(4, function()
		local out = TweenService:Create(banner, TweenInfo.new(0.3), { Position = UDim2.new(0.5, 0, 0, -60) })
		out:Play()
		out.Completed:Wait()
		banner.Visible = false
		bannerBusy = false
		showNextBanner()
	end)
end

function Effects.announce(text: string, color: Color3?)
	table.insert(bannerQueue, { text = text, color = color or UITheme.Colors.Gold })
	showNextBanner()
end

-- "+123" that floats up from a screen point and fades out.
function Effects.floatText(text: string, color: Color3, position: UDim2)
	local label = Kit.label({
		Size = UDim2.fromOffset(200, 34),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = position,
		Text = text,
		TextSize = 26,
		Font = Enum.Font.GothamBlack,
		TextColor3 = color,
		TextStrokeTransparency = 0.3,
		ZIndex = 90,
		Parent = screenGui,
	})
	Kit.pop(label, 0.4)
	local rise = TweenService:Create(label, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = position - UDim2.fromOffset(math.random(-30, 30), 90),
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	})
	rise:Play()
	rise.Completed:Connect(function()
		label:Destroy()
	end)
end

-- Big full-screen moment: tier-ups and ascensions.
function Effects.celebrate(title: string, subtitle: string, color: Color3, sound: string)
	Sound.play(sound)
	local overlay = Kit.new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = color,
		BackgroundTransparency = 0.6,
		ZIndex = 95,
		Parent = screenGui,
	})
	local titleLabel = Kit.label({
		Size = UDim2.new(1, 0, 0, 90),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.42),
		Text = title,
		TextSize = 72,
		Font = Enum.Font.GothamBlack,
		TextColor3 = Color3.new(1, 1, 1),
		TextStrokeColor3 = color,
		TextStrokeTransparency = 0,
		ZIndex = 96,
		Parent = overlay,
	})
	Kit.label({
		Size = UDim2.new(1, 0, 0, 40),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.53),
		Text = subtitle,
		TextSize = 28,
		Font = Enum.Font.GothamBold,
		TextColor3 = Color3.new(1, 1, 1),
		TextStrokeTransparency = 0.4,
		ZIndex = 96,
		Parent = overlay,
	})
	Kit.pop(titleLabel, 0.3)
	TweenService:Create(overlay, TweenInfo.new(2.5), { BackgroundTransparency = 1 }):Play()
	task.delay(2.5, function()
		for _, child in overlay:GetDescendants() do
			if child:IsA("TextLabel") then
				TweenService:Create(child, TweenInfo.new(0.4), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
			end
		end
		task.wait(0.45)
		overlay:Destroy()
	end)
end

function Effects.init(gui: ScreenGui)
	screenGui = gui

	toastStack = Kit.new("Frame", {
		Name = "Toasts",
		Size = UDim2.fromOffset(300, 400),
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 90),
		BackgroundTransparency = 1,
		Parent = screenGui,
	})
	Kit.list(toastStack, 6)

	banner = Kit.label({
		Name = "Announcement",
		Size = UDim2.fromOffset(620, 46),
		AnchorPoint = Vector2.new(0.5, 0),
		BackgroundTransparency = 0.05,
		BackgroundColor3 = UITheme.Colors.Background,
		TextSize = 20,
		Font = Enum.Font.GothamBlack,
		TextWrapped = true,
		Visible = false,
		ZIndex = 85,
		Parent = screenGui,
	})
	Kit.corner(banner, 12)
	Kit.stroke(banner, UITheme.Colors.Gold, 2)

	Net.get("Notify").OnClientEvent:Connect(function(text: string, kind: string?)
		Effects.toast(text, kind)
	end)

	Net.get("Announce").OnClientEvent:Connect(function(text: string, color: Color3?)
		Effects.announce(text, color)
	end)

	Net.get("TierUp").OnClientEvent:Connect(function(tierName: string)
		local color = UITheme.Colors.Magenta
		for _, tier in TierConfig.tiers do
			if tier.name == tierName then
				color = tier.color
			end
		end
		Effects.celebrate("TIER UP!", ("You are now %s"):format(tierName), color, "tierUp")
	end)

	Net.get("Ascended").OnClientEvent:Connect(function(ascensions: number)
		Effects.celebrate(
			"ASCENDED!",
			("Ascension %d · permanent income boost + 1 Aura slot"):format(ascensions),
			UITheme.Colors.Gold,
			"ascend"
		)
	end)

	Net.get("BattleInvite").OnClientEvent:Connect(function(challengerUserId: number, mode: string)
		local challenger = Players:GetPlayerByUserId(challengerUserId)
		local name = challenger and challenger.DisplayName or "Someone"
		local modeName = mode == "rhythm" and "a Rhythm Battle" or "a Stare-Down"
		Effects.toast(("%s challenged you to %s! Walk up and accept."):format(name, modeName), "reward")
	end)
end

-- Shared helper for anything that earns: floats +Clout / +Mog over a GUI.
function Effects.rewardBurst(fromGui: GuiObject, clout: number?, mog: number?)
	local center = fromGui.AbsolutePosition + fromGui.AbsoluteSize / 2
	if clout and clout > 0 then
		Effects.floatText("+" .. Format.abbreviate(clout) .. " $", UITheme.Colors.Gold, UDim2.fromOffset(center.X - 20, center.Y - 20))
	end
	if mog and mog > 0 then
		Effects.floatText("+" .. Format.abbreviate(mog) .. " Mog", UITheme.Colors.Magenta, UDim2.fromOffset(center.X + 20, center.Y + 14))
	end
end

return Effects
