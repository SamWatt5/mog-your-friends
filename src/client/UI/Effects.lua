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

-- Responsive bits, pushed by UI/Layout (Effects.setLayout); defaults = 1080p.
local bannerY = 84
local toastMax = 5
local toastTextSize = 16
local toastOrder = 0

local TOAST_COLORS = {
	info = UITheme.Colors.Violet,
	success = UITheme.Colors.Success,
	error = UITheme.Colors.Danger,
	reward = UITheme.Colors.Gold,
}

function Effects.toast(text: string, kind: string?)
	local color = TOAST_COLORS[kind or "info"] or UITheme.Colors.Violet
	toastOrder += 1
	local toast = Kit.new("Frame", {
		Name = "Toast",
		LayoutOrder = toastOrder,
		Size = UDim2.fromOffset(310, 54),
		BackgroundTransparency = 0.05,
		BackgroundColor3 = UITheme.Colors.Background,
		ZIndex = 80,
		Parent = toastStack,
	})
	-- Gold-rimmed plate art with a colored accent dot for the kind; flat
	-- rounded box with a colored outline when the art is missing.
	local skinned = Kit.skin(toast, "toast")
	if not skinned then
		Kit.corner(toast, 12)
		Kit.stroke(toast, color, 2.5)
	end
	local dot = Kit.new("Frame", {
		Size = UDim2.fromOffset(12, 12),
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 16, 0.5, 0),
		BackgroundColor3 = color,
		ZIndex = 81,
		Parent = toast,
	})
	Kit.corner(dot, 6)
	Kit.stroke(dot, UITheme.Colors.Outline, 2)
	local label = Kit.label({
		Size = UDim2.new(1, -50, 1, -12),
		Position = UDim2.fromOffset(36, 6),
		Text = text,
		TextSize = toastTextSize,
		TextScaled = true,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = UITheme.Fonts.Display,
		ZIndex = 81,
		Parent = toast,
	})
	Kit.new("UITextSizeConstraint", { MaxTextSize = toastTextSize, MinTextSize = 8, Parent = label })
	Kit.textStroke(label, 2)
	-- Small screens only have room for a couple: drop the oldest.
	local live = {}
	for _, child in toastStack:GetChildren() do
		if child.Name == "Toast" and child:IsA("GuiObject") and child.Parent then
			table.insert(live, child)
		end
	end
	table.sort(live, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	for i = 1, #live - toastMax do
		live[i]:Destroy()
	end
	Kit.pop(toast, 0.5)
	Sound.play(kind == "error" and "error" or "notify")
	task.delay(3, function()
		local info = TweenInfo.new(0.3)
		for _, item in toast:GetDescendants() do
			if item:IsA("ImageLabel") then
				TweenService:Create(item, info, { ImageTransparency = 1 }):Play()
			elseif item:IsA("TextLabel") then
				TweenService:Create(item, info, { TextTransparency = 1 }):Play()
			elseif item:IsA("UIStroke") then
				TweenService:Create(item, info, { Transparency = 1 }):Play()
			elseif item:IsA("Frame") then
				TweenService:Create(item, info, { BackgroundTransparency = 1 }):Play()
			end
		end
		local fade = TweenService:Create(toast, info, { BackgroundTransparency = 1 })
		fade:Play()
		fade.Completed:Wait()
		if toast.Parent then
			toast:Destroy()
		end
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
	TweenService:Create(banner, TweenInfo.new(0.4, Enum.EasingStyle.Back), { Position = UDim2.new(0.5, 0, 0, bannerY) }):Play()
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
		TextSize = 30,
		Font = UITheme.Fonts.Display,
		TextColor3 = color,
		ZIndex = 90,
		Parent = screenGui,
	})
	local stroke = Kit.textStroke(label, 3)
	Kit.pop(label, 0.4)
	local rise = TweenService:Create(label, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = position - UDim2.fromOffset(math.random(-30, 30), 90),
		TextTransparency = 1,
	})
	TweenService:Create(stroke, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Transparency = 1 }):Play()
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
	-- Scale-sized with capped TextScaled so it fits a 360px-tall phone too.
	local titleLabel = Kit.label({
		Size = UDim2.new(0.92, 0, 0.2, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.42),
		Text = title,
		TextSize = 84,
		TextScaled = true,
		Font = UITheme.Fonts.Display,
		TextColor3 = Color3.new(1, 1, 1),
		ZIndex = 96,
		Parent = overlay,
	})
	Kit.new("UITextSizeConstraint", { MaxTextSize = 84, Parent = titleLabel })
	Kit.textStroke(titleLabel, 6, UITheme.Colors.Outline)
	Kit.new("UIGradient", {
		Color = ColorSequence.new(Color3.new(1, 1, 1), color),
		Rotation = 90,
		Parent = titleLabel,
	})
	local subtitleLabel = Kit.label({
		Size = UDim2.new(0.92, 0, 0.09, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.55),
		Text = subtitle,
		TextSize = 30,
		TextScaled = true,
		Font = UITheme.Fonts.Display,
		TextColor3 = Color3.new(1, 1, 1),
		ZIndex = 96,
		Parent = overlay,
	})
	Kit.new("UITextSizeConstraint", { MaxTextSize = 30, MinTextSize = 12, Parent = subtitleLabel })
	for _, label in overlay:GetChildren() do
		if label:IsA("TextLabel") and not label:FindFirstChildOfClass("UIStroke") then
			Kit.textStroke(label, 3)
		end
	end
	Kit.pop(titleLabel, 0.3)
	-- Wobble the title a couple of times for extra punch.
	task.spawn(function()
		for i = 1, 3 do
			local angle = if i % 2 == 0 then -4 else 4
			TweenService:Create(titleLabel, TweenInfo.new(0.12, Enum.EasingStyle.Sine), { Rotation = angle }):Play()
			task.wait(0.12)
		end
		TweenService:Create(titleLabel, TweenInfo.new(0.2, Enum.EasingStyle.Back), { Rotation = 0 }):Play()
	end)
	TweenService:Create(overlay, TweenInfo.new(2.5), { BackgroundTransparency = 1 }):Play()
	task.delay(2.5, function()
		for _, child in overlay:GetDescendants() do
			if child:IsA("TextLabel") then
				TweenService:Create(child, TweenInfo.new(0.4), { TextTransparency = 1 }):Play()
			elseif child:IsA("UIStroke") then
				TweenService:Create(child, TweenInfo.new(0.4), { Transparency = 1 }):Play()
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
		Size = UDim2.fromOffset(320, 400),
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -112, 0, 96),
		BackgroundTransparency = 1,
		Parent = screenGui,
	})
	Kit.list(toastStack, 6)

	banner = Kit.label({
		Name = "Announcement",
		Size = UDim2.fromOffset(640, 56),
		AnchorPoint = Vector2.new(0.5, 0),
		BackgroundTransparency = 0.05,
		BackgroundColor3 = UITheme.Colors.Background,
		TextSize = 22,
		Font = UITheme.Fonts.Display,
		TextWrapped = true,
		Visible = false,
		ZIndex = 85,
		Parent = screenGui,
	})
	-- Same gold-rimmed plate as toasts; Kit redraws the text above the art.
	if not Kit.skin(banner, "toast") then
		Kit.corner(banner, 14)
		Kit.stroke(banner, UITheme.Colors.Gold, 2.5)
	end
	Kit.new("UIPadding", {
		PaddingLeft = UDim.new(0, 24),
		PaddingRight = UDim.new(0, 24),
		Parent = banner,
	})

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

-- Called by UI/Layout on every re-layout: toast column position/scale and
-- how many fit, the announcement banner's drop-in height and scale.
function Effects.setLayout(m: any)
	if not toastStack then
		return
	end
	local toasts = m.toasts
	toastStack.AnchorPoint = Vector2.new(1, 0)
	toastStack.Position = UDim2.fromOffset(toasts.right, toasts.top)
	local scale = toastStack:FindFirstChildOfClass("UIScale") or Kit.new("UIScale", { Parent = toastStack })
	scale.Scale = toasts.scale
	toastMax = toasts.maxCount
	toastTextSize = toasts.textSize
	bannerY = m.announce.y
	local bannerScale = banner:FindFirstChildOfClass("UIScale") or Kit.new("UIScale", { Parent = banner })
	banner:SetAttribute("BaseScale", m.announce.scale)
	bannerScale.Scale = m.announce.scale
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
