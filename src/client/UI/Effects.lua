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

---------------------------------------------------------------- 2D VFX kit
-- Soft-texture VFX shared by the reveal / juice screens. Everything uses
-- Roblox's built-in particle textures (they ship with every client and
-- render in ImageLabels), tinted with ImageColor3:
--   sparkle -- 4-point star glint, glow -- soft radial blob, ring -- soft shockwave ring.
-- The glow blob fills ~40% of its image, so glow images are sized ~2.5x the
-- visible glow they should make.

local TEX = {
	sparkle = "rbxasset://textures/particles/sparkles_main.dds",
	glow = "rbxasset://textures/particles/explosion01_implosion_main.dds",
	ring = "rbxasset://textures/particles/explosion01_shockwave_main.dds",
}
Effects.TEX = TEX

local function vfxTween(instance: Instance, seconds: number, props, style: Enum.EasingStyle?, direction: Enum.EasingDirection?): Tween
	local t = TweenService:Create(instance, TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out), props)
	t:Play()
	return t
end

-- A soft-texture ImageLabel: kind = "glow" | "sparkle" | "ring".
function Effects.vfxImage(kind: string, props: { [string]: any }): ImageLabel
	local all = {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Image = TEX[kind] or TEX.glow,
		ScaleType = Enum.ScaleType.Stretch,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Active = false,
	}
	for key, value in props do
		all[key] = value
	end
	return Kit.new("ImageLabel", all)
end

-- One sunburst spoke through the centre: the soft glow blob stretched long
-- and thin, so it's bright in the middle and feathers out at the ends and
-- edges. Tint with ImageColor3, fade with ImageTransparency.
function Effects.makeRay(parent: Instance, rotation: number, width: number, length: number, zIndex: number): ImageLabel
	return Effects.vfxImage("glow", {
		Name = "Ray",
		Size = UDim2.fromOffset(width, length),
		Position = UDim2.fromScale(0.5, 0.5),
		Rotation = rotation,
		ImageTransparency = 1,
		ZIndex = zIndex,
		Parent = parent,
	})
end

-- A rotating sunburst (count spokes through the centre = 2*count rays).
-- opts: count, width, length, zIndex, color, transparency, spin (deg/s; 0 = still).
function Effects.sunburst(parent: Instance, position: UDim2, opts: { [string]: any }?): (Frame, { ImageLabel })
	opts = opts or {}
	local holder = Kit.new("Frame", {
		Name = "Sunburst",
		Size = UDim2.fromOffset(0, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = position,
		BackgroundTransparency = 1,
		ZIndex = opts.zIndex or 1,
		Parent = parent,
	})
	local spokes = {}
	local count = opts.count or 8
	for i = 1, count do
		local ray = Effects.makeRay(holder, i * (180 / count), opts.width or 60, opts.length or 900, opts.zIndex or 1)
		ray.ImageColor3 = opts.color or Color3.new(1, 1, 1)
		ray.ImageTransparency = opts.transparency or 0.4
		table.insert(spokes, ray)
	end
	local spin = opts.spin or 30
	if spin ~= 0 then
		TweenService:Create(holder, TweenInfo.new(360 / math.abs(spin), Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1), {
			Rotation = if spin > 0 then 360 else -360,
		}):Play()
	end
	return holder, spokes
end

-- Star glints popping out of a point and twinkling away. `center` is in
-- `parent`'s offset space. opts: radius, size, zIndex, duration, glow (bool).
function Effects.sparkleBurst(parent: Instance, center: Vector2, color: Color3, count: number, opts: { [string]: any }?)
	opts = opts or {}
	local radius = opts.radius or 90
	local size = opts.size or 34
	local zIndex = opts.zIndex or 90
	local duration = opts.duration or 0.6
	local tint = color:Lerp(Color3.new(1, 1, 1), 0.5)
	if opts.glow ~= false then
		local puff = Effects.vfxImage("glow", {
			Name = "SparkleGlow",
			Size = UDim2.fromOffset(radius * 1.2, radius * 1.2),
			Position = UDim2.fromOffset(center.X, center.Y),
			ImageColor3 = color,
			ImageTransparency = 0.15,
			ZIndex = zIndex - 1,
			Parent = parent,
		})
		vfxTween(puff, duration * 0.8, { Size = UDim2.fromOffset(radius * 3, radius * 3), ImageTransparency = 1 })
		task.delay(duration, function()
			puff:Destroy()
		end)
	end
	for i = 1, count do
		local angle = (i / count) * math.pi * 2 + math.random() * 0.6
		local reach = radius * (0.55 + math.random() * 0.6)
		local s = size * (0.6 + math.random() * 0.7)
		local star = Effects.vfxImage("sparkle", {
			Name = "Sparkle",
			Size = UDim2.fromOffset(s * 0.3, s * 0.3),
			Position = UDim2.fromOffset(center.X, center.Y),
			Rotation = math.random(0, 90),
			ImageColor3 = if i % 3 == 0 then Color3.new(1, 1, 1) else tint,
			ZIndex = zIndex,
			Parent = parent,
		})
		local life = duration * (0.75 + math.random() * 0.5)
		local target = center + Vector2.new(math.cos(angle), math.sin(angle)) * reach
		vfxTween(star, life, { Position = UDim2.fromOffset(target.X, target.Y), Rotation = star.Rotation + math.random(-120, 120) })
		vfxTween(star, life * 0.35, { Size = UDim2.fromOffset(s, s) }, Enum.EasingStyle.Back)
		task.delay(life * 0.45, function()
			if star.Parent then
				vfxTween(star, life * 0.55, { Size = UDim2.fromOffset(s * 0.2, s * 0.2), ImageTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			end
		end)
		task.delay(life + 0.05, function()
			star:Destroy()
		end)
	end
end

-- A soft, short screen flash: a big radial glow (bright centre, feathered
-- edges) plus an expanding ring, instead of a solid rectangle.
-- opts: peak (min transparency, default 0.3), duration, zIndex, white (start
-- white then settle to color), center (UDim2), ring (bool, default true).
function Effects.softFlash(parent: Instance, color: Color3, opts: { [string]: any }?)
	opts = opts or {}
	local duration = opts.duration or 0.45
	local zIndex = opts.zIndex or 100
	local center = opts.center or UDim2.fromScale(0.5, 0.5)
	local glow = Effects.vfxImage("glow", {
		Name = "SoftFlash",
		Size = UDim2.fromScale(1.6, 1.6),
		Position = center,
		ImageColor3 = if opts.white then Color3.new(1, 1, 1) else color,
		ImageTransparency = opts.peak or 0.3,
		ZIndex = zIndex,
		Parent = parent,
	})
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 1, DominantAxis = Enum.DominantAxis.Width, Parent = glow })
	vfxTween(glow, duration, { Size = UDim2.fromScale(2.6, 2.6), ImageTransparency = 1 })
	if opts.white then
		vfxTween(glow, math.min(0.15, duration * 0.4), { ImageColor3 = color })
	end
	if opts.ring ~= false then
		local ring = Effects.vfxImage("ring", {
			Name = "SoftFlashRing",
			Size = UDim2.fromScale(0.25, 0.25),
			Position = center,
			ImageColor3 = color:Lerp(Color3.new(1, 1, 1), 0.3),
			ImageTransparency = 0.1,
			ZIndex = zIndex,
			Parent = parent,
		})
		Kit.new("UIAspectRatioConstraint", { AspectRatio = 1, DominantAxis = Enum.DominantAxis.Width, Parent = ring })
		vfxTween(ring, duration * 1.2, { Size = UDim2.fromScale(1.5, 1.5), ImageTransparency = 1 })
		task.delay(duration * 1.2 + 0.05, function()
			ring:Destroy()
		end)
	end
	task.delay(duration + 0.05, function()
		glow:Destroy()
	end)
end

-- A glossy light band sweeping across `target` (a card, button...): a white
-- overlay whose UIGradient is transparent except for a soft diagonal band,
-- slid across with Offset. opts: duration, cornerRadius (UDim), zIndex,
-- repeatEvery (seconds; loops while target lives), strength (0..1).
function Effects.shineSweep(target: GuiObject, opts: { [string]: any }?): Frame
	opts = opts or {}
	local existing = target:FindFirstChild("ShineSweep")
	if existing then
		existing:Destroy()
	end
	local peak = 1 - (opts.strength or 0.6)
	local sheen = Kit.new("Frame", {
		Name = "ShineSweep",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		Active = false,
		ZIndex = opts.zIndex or target.ZIndex + 5,
		Parent = target,
	})
	if opts.cornerRadius then
		Kit.new("UICorner", { CornerRadius = opts.cornerRadius, Parent = sheen })
	end
	local gradient = Kit.new("UIGradient", {
		Rotation = 20,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.3, 1),
			NumberSequenceKeypoint.new(0.43, (1 + peak) / 2),
			NumberSequenceKeypoint.new(0.5, peak),
			NumberSequenceKeypoint.new(0.55, (1 + peak) / 2),
			NumberSequenceKeypoint.new(0.66, 1),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Offset = Vector2.new(-1, 0),
		Parent = sheen,
	})
	local duration = opts.duration or 0.55
	task.spawn(function()
		repeat
			gradient.Offset = Vector2.new(-1, 0)
			local sweep = vfxTween(gradient, duration, { Offset = Vector2.new(1, 0) }, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
			sweep.Completed:Wait()
			if not opts.repeatEvery then
				break
			end
			task.wait(opts.repeatEvery)
		until not sheen.Parent or not target.Parent
		if not opts.repeatEvery and sheen.Parent then
			sheen:Destroy()
		end
	end)
	return sheen
end

-- Big full-screen moment: tier-ups and ascensions.
function Effects.celebrate(title: string, subtitle: string, color: Color3, sound: string)
	Sound.play(sound)
	local overlay = Kit.new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 95,
		Parent = screenGui,
	})
	-- Soft backdrop: a radial colour glow behind the title (no hard
	-- rectangle), a slowly turning sunburst and a sparkle pop.
	local backdrop = Effects.vfxImage("glow", {
		Name = "CelebrateGlow",
		Size = UDim2.fromScale(1.5, 1.5),
		Position = UDim2.fromScale(0.5, 0.45),
		ImageColor3 = color,
		ImageTransparency = 0.35,
		ZIndex = 95,
		Parent = overlay,
	})
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 1.6, Parent = backdrop })
	local burst, spokes = Effects.sunburst(overlay, UDim2.fromScale(0.5, 0.42), {
		count = 8,
		width = 90,
		length = 1100,
		zIndex = 95,
		color = color:Lerp(Color3.new(1, 1, 1), 0.4),
		transparency = 0.45,
		spin = 25,
	})
	local view = screenGui.AbsoluteSize
	Effects.sparkleBurst(overlay, Vector2.new(view.X * 0.5, view.Y * 0.42), color, 14, { radius = math.min(view.X, view.Y) * 0.35, size = 46, zIndex = 97, duration = 0.9 })
	vfxTween(backdrop, 2.5, { ImageTransparency = 1 })
	for _, spoke in spokes do
		vfxTween(spoke, 2.8, { ImageTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	end
	local burstScale = Kit.new("UIScale", { Scale = 0.4, Parent = burst })
	vfxTween(burstScale, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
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
		ZIndex = 60, -- above the HUD pieces (NEXT bar, menus); below the minigame overlay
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
	-- A small star pop at the source so the earn reads as a reward.
	if screenGui and ((clout and clout > 0) or (mog and mog > 0)) then
		local color = if clout and clout > 0 then UITheme.Colors.Gold else UITheme.Colors.Magenta
		Effects.sparkleBurst(screenGui, center, color, 6, { radius = 46, size = 26, zIndex = 89, duration = 0.5 })
	end
	if clout and clout > 0 then
		Effects.floatText("+" .. Format.abbreviate(clout) .. " $", UITheme.Colors.Gold, UDim2.fromOffset(center.X - 20, center.Y - 20))
	end
	if mog and mog > 0 then
		Effects.floatText("+" .. Format.abbreviate(mog) .. " Mog", UITheme.Colors.Magenta, UDim2.fromOffset(center.X + 20, center.Y + 14))
	end
end

return Effects
