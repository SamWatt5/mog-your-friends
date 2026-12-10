-- Full-screen capsule opening. The capsule shakes harder and harder while
-- light rays leak through spreading cracks, then a rarity-colored flash
-- bursts it into one card per Aura. Each card flips from a "?" back to a
-- face showing a live 3D preview of your avatar wearing the Aura
-- (client/World/AuraVfx), falling back to the icon art.
--   Mythic+: a 2-second dramatic pause, a bigger burst and the legendary sting.
--   Secret:  full-screen rainbow rays takeover.
-- Click during the build-up to fast-forward; click (or wait) to close.
-- Results that arrive mid-animation queue up and play next.
--
-- 3D mode (default when the character is loaded): CrateCutscene takes the
-- camera, drops a 3D crate per pull in front of the player and bursts them
-- (best last); then the same cards are dealt over the still-animating
-- scene. Falls back to the 2D capsule above if the cutscene can't start.
-- The reveal lives in its own ScreenGui so MogUI can be hidden meanwhile.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local AuraUtil = require(ReplicatedStorage.Shared.AuraUtil)
local Format = require(ReplicatedStorage.Shared.Format)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local CapsuleConfig = require(ReplicatedStorage.Shared.Config.CapsuleConfig)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)
local MutationConfig = require(ReplicatedStorage.Shared.Config.MutationConfig)

local Kit = require(script.Parent.Kit)
local Effects = require(script.Parent.Effects)
local CrateCutscene = require(script.Parent.CrateCutscene)
local Art = require(script.Parent.Art)
local Sound = require(script.Parent.Parent.Sound)

local HatchReveal = {}

local MYTHIC_RANK = 5
local SECRET_RANK = 6
local RAY_COUNT = 12 -- each ray spans the full diameter, so 24 spokes
local TAKEOVER_RAYS = 18
local PREVIEW_ALL_UP_TO = 3 -- 3D previews on every card for small pulls, Epic+ only beyond

local overlay: Frame
local rays: Frame
local rayFrames: { ImageLabel } = {}
local takeover: Frame
local takeoverRays: { ImageLabel } = {}
local takeoverTitle: TextLabel
local glow: ImageLabel -- soft radial glow behind the capsule
local glowStar: ImageLabel -- slowly turning star glint inside it
local capsuleIcon: ImageLabel
local capsuleEmoji: TextLabel
local cracks: Frame
local flash: Frame
local bigTitle: TextLabel
local cardRow: Frame
local hint: TextLabel
local sceneLayer: Frame
local queue = {}
local playing = false

-- Per-play state, reset by play().
local phase = "idle" -- "charging" | "revealed" | "idle"
local skipRequested = false
local closeCurrent: (() -> ())? = nil
local previewCleanups: { () -> () } = {}
local rayState = { speed = 20, hue = false }
local animConnection: RBXScriptConnection? = nil
local cutscene = nil -- the running CrateCutscene session, if any

local auraVfxModule = nil
local function getAuraVfx()
	if auraVfxModule == nil then
		local ok, result = pcall(function()
			return require(script.Parent.Parent.World.AuraVfx)
		end)
		auraVfxModule = ok and result or false
		if not ok then
			warn("[HatchReveal] AuraVfx unavailable:", result)
		end
	end
	return auraVfxModule or nil
end

-- task.wait that returns early once the player asks to fast-forward.
local function skippableWait(seconds: number)
	local elapsed = 0
	while elapsed < seconds and not skipRequested do
		elapsed += task.wait()
	end
end

local function tween(instance: Instance, seconds: number, props, style: Enum.EasingStyle?, direction: Enum.EasingDirection?): Tween
	local t = TweenService:Create(instance, TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out), props)
	t:Play()
	return t
end

local function setRays(color: Color3, transparency: number, seconds: number)
	for _, ray in rayFrames do
		ray.ImageColor3 = color
		if seconds > 0 then
			tween(ray, seconds, { ImageTransparency = transparency })
		else
			ray.ImageTransparency = transparency
		end
	end
end

-- The glow texture's bright blob is ~40% of the image: size the image so
-- the visible glow is about `visible` px across (the old disc size).
local function glowSize(visible: number): UDim2
	return UDim2.fromOffset(visible * 2.2, visible * 2.2)
end

local function addCrack(color: Color3)
	local length = math.random(40, 95)
	local crack = Kit.new("Frame", {
		Size = UDim2.fromOffset(4, 0),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(math.random(30, 70) / 100, math.random(25, 60) / 100),
		Rotation = math.random(-80, 80),
		BackgroundColor3 = color:Lerp(Color3.new(1, 1, 1), 0.55),
		BorderSizePixel = 0,
		ZIndex = 113,
		Parent = cracks,
	})
	Kit.new("UIStroke", { Color = color, Thickness = 2, Transparency = 0.2, Parent = crack })
	tween(crack, 0.12, { Size = UDim2.fromOffset(4, length) })
end

---------------------------------------------------------------- cards

local function buildFace(result, holder: Frame, withPreview: boolean): Frame
	local def, mutation = AuraUtil.parse(result.itemId)
	local rarityColor = RarityConfig[result.rarity] and RarityConfig[result.rarity].color or Color3.new(1, 1, 1)
	local mutationDef = mutation and MutationConfig.byName[mutation]
	local accent = mutationDef and mutationDef.color or rarityColor

	-- Chunky trading-card look: thick dark outline, rarity-colored rim,
	-- rarity gradient body, and a rarity banner across the bottom.
	local card = Kit.new("Frame", {
		Size = UDim2.fromScale(1, 1),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = accent,
		ZIndex = 112,
		Visible = false,
		Parent = holder,
	})
	Kit.corner(card, 20)
	Kit.stroke(card, UITheme.Colors.Outline, 5)
	if mutation == "Rainbow" then
		local rim = Kit.new("UIGradient", {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 80, 80)),
				ColorSequenceKeypoint.new(0.33, Color3.fromRGB(255, 230, 60)),
				ColorSequenceKeypoint.new(0.66, Color3.fromRGB(70, 200, 255)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(220, 80, 255)),
			}),
			Parent = card,
		})
		card.BackgroundColor3 = Color3.new(1, 1, 1)
		card:SetAttribute("SpinGradient", true)
		rim.Name = "RainbowRim"
	end

	local body = Kit.new("Frame", {
		Name = "Body",
		Size = UDim2.new(1, -10, 1, -10),
		Position = UDim2.fromOffset(5, 5),
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = 112,
		Parent = card,
	})
	Kit.corner(body, 16)
	Kit.new("UIGradient", {
		Color = ColorSequence.new(rarityColor:Lerp(Color3.new(1, 1, 1), 0.15), UITheme.Colors.Background),
		Rotation = 90,
		Parent = body,
	})

	-- Soft radial glow behind the icon / 3D preview.
	Effects.vfxImage("glow", {
		Name = "Halo",
		Size = UDim2.fromOffset(250, 250),
		Position = UDim2.new(0.5, 0, 0, 62),
		ImageColor3 = accent,
		ImageTransparency = 0.25,
		ZIndex = 113,
		Parent = body,
	})

	local icon = Kit.icon({
		Size = UDim2.fromOffset(104, 104),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, 62),
		TextSize = 80,
		TextColor3 = accent,
		ZIndex = 114,
		Parent = body,
	}, Art.aura(result.itemId), "✨")
	if icon:IsA("TextLabel") then
		Kit.textStroke(icon, 3)
	end

	if withPreview then
		local AuraVfx = getAuraVfx()
		if AuraVfx then
			local viewport = Kit.new("ViewportFrame", {
				Size = UDim2.fromOffset(150, 128),
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0.5, 0, 0, 58),
				BackgroundTransparency = 1,
				ZIndex = 114,
				Parent = body,
			})
			local ok, cleanup = pcall(AuraVfx.buildPreview, viewport, result.itemId)
			if ok and cleanup then
				table.insert(previewCleanups, cleanup)
				icon.Visible = false
				-- Keep the art as a little badge in the corner.
				local badge = Kit.icon({
					Size = UDim2.fromOffset(40, 40),
					Position = UDim2.fromOffset(6, 6),
					TextSize = 30,
					TextColor3 = accent,
					ZIndex = 115,
					Parent = body,
				}, Art.aura(result.itemId), "✨")
				if badge:IsA("TextLabel") then
					Kit.textStroke(badge, 2)
				end
			else
				viewport:Destroy()
			end
		end
	end

	local nameLabel = Kit.label({
		Size = UDim2.new(1, -12, 0, 44),
		Position = UDim2.fromOffset(6, 114),
		Text = def and AuraUtil.displayName(result.itemId) or result.itemId,
		TextSize = 19,
		TextWrapped = true,
		Font = UITheme.Fonts.Display,
		ZIndex = 114,
		Parent = body,
	})
	Kit.textStroke(nameLabel, 2.5)
	local income = Kit.label({
		Size = UDim2.new(1, 0, 0, 20),
		Position = UDim2.fromOffset(0, 158),
		Text = ("+%s $/s"):format(Format.abbreviate(AuraUtil.income(result.itemId))),
		TextSize = 16,
		TextColor3 = UITheme.Colors.Gold,
		ZIndex = 114,
		Parent = body,
	})
	Kit.textStroke(income, 2)

	local banner = Kit.label({
		Size = UDim2.new(1, 8, 0, 30),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -10),
		BackgroundTransparency = 0,
		BackgroundColor3 = accent,
		Text = string.upper(mutation and (mutation .. " " .. result.rarity) or result.rarity),
		TextSize = 17,
		Font = UITheme.Fonts.Display,
		TextColor3 = Color3.new(1, 1, 1),
		ZIndex = 115,
		Parent = body,
	})
	Kit.corner(banner, 10)
	Kit.stroke(banner, UITheme.Colors.Outline, 3)

	local tags = {}
	if result.isNew then
		table.insert(tags, "NEW!")
	end
	if result.equipped then
		table.insert(tags, "EQUIPPED")
	end
	if #tags > 0 then
		local tagLabel = Kit.label({
			Size = UDim2.fromOffset(110, 26),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0, 2),
			BackgroundTransparency = 0,
			BackgroundColor3 = UITheme.Colors.Success,
			Text = table.concat(tags, " · "),
			TextSize = 14,
			Font = UITheme.Fonts.Display,
			ZIndex = 116,
			Parent = card,
		})
		Kit.corner(tagLabel, 13)
		Kit.stroke(tagLabel, UITheme.Colors.Outline, 2.5)
	end
	return card
end

-- A face-down card: rarity-colored back with a big "?", which squashes
-- away (the flip) to reveal the face.
local function buildCard(result, index: number, withPreview: boolean): (Frame, () -> ())
	local rarityColor = RarityConfig[result.rarity] and RarityConfig[result.rarity].color or Color3.new(1, 1, 1)
	local rank = AuraUtil.rarityIndex(result.rarity)
	local holder = Kit.new("Frame", {
		Size = UDim2.fromOffset(184, 240),
		LayoutOrder = index,
		BackgroundTransparency = 1,
		ZIndex = 112,
		Parent = cardRow,
	})
	local face = buildFace(result, holder, withPreview)

	local back = Kit.new("Frame", {
		Size = UDim2.fromScale(1, 1),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = rarityColor,
		ZIndex = 117,
		Parent = holder,
	})
	Kit.corner(back, 20)
	Kit.stroke(back, UITheme.Colors.Outline, 5)
	Kit.new("UIGradient", {
		Color = ColorSequence.new(rarityColor:Lerp(Color3.new(1, 1, 1), 0.35), rarityColor:Lerp(Color3.new(0, 0, 0), 0.35)),
		Rotation = 45,
		Parent = back,
	})
	local question = Kit.label({
		Size = UDim2.fromScale(1, 0.6),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Text = "?",
		TextScaled = true,
		Font = UITheme.Fonts.Display,
		ZIndex = 118,
		Parent = back,
	})
	Kit.textStroke(question, 4)

	holder.Rotation = if index % 2 == 0 then 8 else -8
	tween(holder, 0.4, { Rotation = 0 }, Enum.EasingStyle.Back)

	local function flip()
		if not back.Parent then
			return
		end
		local squash = tween(back, if rank >= MYTHIC_RANK then 0.2 else 0.12, { Size = UDim2.fromScale(0, 1) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		squash.Completed:Wait()
		back.Visible = false
		face.Visible = true
		Kit.pop(face, if rank >= MYTHIC_RANK then 0.4 else 0.7)
		face.Rotation = if index % 2 == 0 then -6 else 6
		tween(face, 0.45, { Rotation = 0 }, Enum.EasingStyle.Back)
		-- Glossy light sweep across the card (repeats on Epic+), and a star
		-- glint pop from its centre.
		local body = face:FindFirstChild("Body")
		if body and body:IsA("GuiObject") then
			Effects.shineSweep(body, {
				cornerRadius = UDim.new(0, 16),
				zIndex = 116,
				duration = 0.6,
				strength = if rank >= 4 then 0.7 else 0.5,
				repeatEvery = if rank >= 4 then 2.2 else nil,
			})
		end
		Effects.sparkleBurst(holder, Vector2.new(92, 120), rarityColor, 4 + rank * 2, {
			radius = 110 + rank * 8,
			size = 30 + rank * 3,
			zIndex = 119,
			duration = if rank >= MYTHIC_RANK then 0.9 else 0.6,
		})
		Sound.play(if rank >= 4 then "reward" else "pop")
	end
	return holder, flip
end

local function bestRarityIndex(results): number
	local best = 1
	for _, result in results do
		best = math.max(best, AuraUtil.rarityIndex(result.rarity))
	end
	return best
end

---------------------------------------------------------------- animation loop

local function startAnimating()
	if animConnection then
		return
	end
	local clock = 0
	local signal = (RunService :: any).PreRender or RunService.RenderStepped
	animConnection = signal:Connect(function(dt)
		clock += dt
		rays.Rotation = (rays.Rotation + dt * rayState.speed) % 360
		glowStar.Rotation = (glowStar.Rotation - dt * 90) % 360
		if takeover.Visible then
			takeover.Rotation = (takeover.Rotation + dt * 35) % 360
			for i, ray in takeoverRays do
				ray.ImageColor3 = Color3.fromHSV((i / TAKEOVER_RAYS + clock * 0.35) % 1, 0.85, 1)
			end
			takeoverTitle.TextColor3 = Color3.fromHSV((clock * 0.6) % 1, 0.6, 1)
		end
		if rayState.hue then
			local color = Color3.fromHSV((clock * 0.25) % 1, 0.7, 1)
			for _, ray in rayFrames do
				ray.ImageColor3 = color
			end
		end
		for _, holder in cardRow:GetChildren() do
			local rim = holder:IsA("Frame") and holder:FindFirstChild("RainbowRim", true)
			if rim and rim:IsA("UIGradient") then
				rim.Rotation = (rim.Rotation + dt * 120) % 360
			end
		end
	end)
end

local function stopAnimating()
	if animConnection then
		animConnection:Disconnect()
		animConnection = nil
	end
end

---------------------------------------------------------------- play

local function playCapsule2D(capsuleId: string, results)
	local capsule = CapsuleConfig.byId[capsuleId]
	local best = bestRarityIndex(results)
	local bestColor = RarityConfig[RarityConfig.order[best]].color
	local capsuleColor = capsule and capsule.color or UITheme.Colors.Violet
	local big = best >= MYTHIC_RANK
	rays.Visible = true
	setRays(capsuleColor, 1, 0)
	local rayScale = rays:FindFirstChildOfClass("UIScale") :: UIScale
	rayScale.Scale = 0.6
	startAnimating()

	capsuleIcon.Visible = true
	local capsuleArt = Art.get("capsule", capsuleId)
	capsuleIcon.Image = capsuleArt or ""
	capsuleEmoji.Visible = capsuleArt == nil
	capsuleIcon.ImageTransparency = 0
	glow.ImageColor3 = capsuleColor
	glowStar.ImageTransparency = 0.15
	glow.Size = glowSize(220)
	glow.ImageTransparency = 0.5
	glow.Visible = true
	capsuleIcon.Rotation = 0
	capsuleIcon.Size = UDim2.fromOffset(180, 180)
	capsuleIcon.Position = UDim2.fromScale(0.5, 0.45)
	hint.Text = capsule and capsule.name or ""

	-- Build-up: more (and wilder) shakes for better pulls. Rays fade in and
	-- cracks spread as it charges; the hint invites a fast-forward click.
	local shakes = 5 + math.max(0, best - 2) * 2
	Sound.play("shake")
	for i = 1, shakes do
		if skipRequested then
			break
		end
		local progress = i / shakes
		local amplitude = 6 + 24 * progress
		local angle = (i % 2 == 0 and 1 or -1) * amplitude
		local jitter = math.floor(2 + 10 * progress)
		tween(capsuleIcon, 0.07, {
			Rotation = angle,
			Position = UDim2.new(0.5, math.random(-jitter, jitter), 0.45, math.random(-jitter, jitter)),
			Size = UDim2.fromOffset(180 + 50 * progress, 180 + 50 * progress),
		})
		tween(glow, 0.07, {
			Size = glowSize(220 + 120 * progress),
			ImageTransparency = 0.5 - 0.3 * progress,
		})
		setRays(capsuleColor:Lerp(Color3.new(1, 1, 1), 0.3), 1 - 0.65 * progress, 0.07)
		rayScale.Scale = 0.6 + 0.4 * progress
		rayState.speed = 20 + 80 * progress
		if i % 2 == 0 then
			addCrack(capsuleColor)
		end
		if i == math.ceil(shakes / 2) and i > 2 then
			Sound.play("shake")
		end
		if i == 2 then
			hint.Text = "Click to skip"
		end
		task.wait(math.max(0.05, 0.13 - progress * 0.06))
	end

	-- Mythic+: dramatic pause. Lights down, rays turn the rarity color, the
	-- capsule heart-beats, then BOOM.
	if best >= MYTHIC_RANK and not skipRequested then
		tween(overlay, 0.25, { BackgroundTransparency = 0.04 })
		setRays(bestColor, 0.35, 0.3)
		rayState.speed = 8
		glow.ImageColor3 = bestColor
		hint.Text = "..."
		capsuleIcon.Rotation = 0
		capsuleIcon.Position = UDim2.fromScale(0.5, 0.45)
		for beat = 1, 4 do
			if skipRequested then
				break
			end
			addCrack(bestColor)
			tween(capsuleIcon, 0.12, { Size = UDim2.fromOffset(250, 250) }, Enum.EasingStyle.Back)
			tween(glow, 0.12, { Size = glowSize(420), ImageTransparency = 0.1 })
			skippableWait(0.14)
			tween(capsuleIcon, 0.33, { Size = UDim2.fromOffset(225, 225) })
			tween(glow, 0.33, { Size = glowSize(330), ImageTransparency = 0.4 })
			if beat == 3 then
				hint.Text = "!!!"
			end
			skippableWait(0.36)
		end
	end

	-- Burst: soft flash in the best rarity's color, rays blow out.
	phase = "burst"
	glow.ImageColor3 = bestColor
	tween(glow, 0.3, { Size = glowSize(big and 1100 or 700), ImageTransparency = 1 })
	tween(glowStar, 0.2, { ImageTransparency = 1 })
	tween(capsuleIcon, 0.2, {
		Size = UDim2.fromOffset(big and 420 or 320, big and 420 or 320),
		Rotation = 0,
		ImageTransparency = 1,
	}, Enum.EasingStyle.Back, Enum.EasingDirection.In)
	Effects.softFlash(flash, bestColor, {
		peak = if big then 0.05 else 0.25,
		white = big,
		duration = if big then 0.75 else 0.45,
		center = UDim2.fromScale(0.5, 0.45),
		zIndex = 125,
	})
	Effects.sparkleBurst(overlay, overlay.AbsoluteSize / (overlay:FindFirstChildOfClass("UIScale") :: UIScale).Scale * Vector2.new(0.5, 0.45), bestColor, if big then 16 else 9, {
		radius = if big then 300 else 200,
		size = if big then 56 else 42,
		zIndex = 120,
		duration = 0.8,
		glow = false,
	})
	setRays(bestColor, if big then 0.25 else 0.5, 0.15)
	tween(rayScale, 0.35, { Scale = if big then 1.8 else 1.25 }, Enum.EasingStyle.Back)
	rayState.speed = if big then 45 else 25
	Sound.play(if big then "legendary" elseif best >= 4 then "reward" else "pop")
	task.wait(0.2)
	capsuleIcon.Visible = false
	glow.Visible = false
	Kit.clear(cracks)

end

local function play(capsuleId: string, results)
	playing = true
	phase = "charging"
	skipRequested = false
	local best = bestRarityIndex(results)
	local bestColor = RarityConfig[RarityConfig.order[best]].color

	Kit.clear(cardRow)
	Kit.clear(cracks)
	overlay.Visible = true
	overlay.BackgroundTransparency = 1
	takeover.Visible = false
	bigTitle.Visible = false
	flash.BackgroundTransparency = 1
	rayState.speed, rayState.hue = 20, false

	-- 3D crate cutscene first; nil means "can't here" -> 2D capsule.
	cutscene = nil
	local okStart, session = pcall(CrateCutscene.start, capsuleId, results, {
		layer = sceneLayer,
		isSkipping = function()
			return skipRequested
		end,
		setHint = function(text)
			hint.Text = text
		end,
		quick = #queue > 0,
	})
	if not okStart then
		warn("[HatchReveal] cutscene failed to start:", session)
	end
	if okStart and session then
		cutscene = session
		rays.Visible = false
		capsuleIcon.Visible = false
		glow.Visible = false
		hint.Text = ""
		startAnimating()
		session:run() -- yields through drop -> charge -> bursts
		phase = "burst"
		-- Dim the scene a little so the cards read; it keeps animating behind.
		tween(overlay, 0.3, { BackgroundTransparency = 0.5 })
	else
		tween(overlay, 0.2, { BackgroundTransparency = 0.25 })
		playCapsule2D(capsuleId, results)
	end
	local big = best >= MYTHIC_RANK
	if best >= SECRET_RANK then
		-- Full-screen rainbow takeover behind the cards.
		takeover.Visible = true
		takeover.Rotation = 0
		for _, ray in takeoverRays do
			ray.ImageTransparency = 1
			tween(ray, 0.3, { ImageTransparency = 0.25 })
		end
		rayState.hue = true
		takeoverTitle.Visible = true
		Kit.pop(takeoverTitle, 0.3)
		task.delay(2.5, function()
			if takeover.Visible then
				for _, ray in takeoverRays do
					tween(ray, 0.8, { ImageTransparency = 0.7 })
				end
				tween(takeoverTitle, 0.5, { TextTransparency = 1 })
			end
		end)
		takeoverTitle.TextTransparency = 0
	elseif big then
		bigTitle.Text = string.upper(RarityConfig.order[best]) .. "!!"
		bigTitle.TextColor3 = bestColor
		bigTitle.TextTransparency = 0
		bigTitle.Visible = true
		Kit.pop(bigTitle, 0.3)
		task.delay(1.6, function()
			tween(bigTitle, 0.4, { TextTransparency = 1 })
		end)
	end

	-- Deal the cards face-down, then flip them one by one (best last).
	local flips = {}
	for index, result in results do
		local withPreview = #results <= PREVIEW_ALL_UP_TO or AuraUtil.rarityIndex(result.rarity) >= 4
		local holder, flip = buildCard(result, index, withPreview)
		Kit.pop(holder, 0.3)
		table.insert(flips, { flip = flip, rank = AuraUtil.rarityIndex(result.rarity) })
		task.wait(if skipRequested then 0.03 else 0.08)
	end
	table.sort(flips, function(a, b)
		return a.rank < b.rank
	end)
	task.wait(if skipRequested then 0.05 else 0.2)
	for _, item in flips do
		if skipRequested then
			task.spawn(item.flip)
		else
			item.flip()
			task.wait(if item.rank >= MYTHIC_RANK then 0.3 else 0.08)
		end
	end
	hint.Text = "Click anywhere to continue"
	phase = "revealed"

	-- Auto-dismiss after a moment, or on click. Faster when more are queued.
	local closed = false
	local function close()
		if closed then
			return
		end
		closed = true
		closeCurrent = nil
		phase = "idle"
		for _, cleanup in previewCleanups do
			pcall(cleanup)
		end
		table.clear(previewCleanups)
		if cutscene then
			local session = cutscene
			cutscene = nil
			pcall(session.finish, session)
		end
		Kit.clear(cardRow)
		overlay.Visible = false
		takeover.Visible = false
		takeoverTitle.Visible = false
		bigTitle.Visible = false
		stopAnimating()
		playing = false
		if #queue > 0 then
			local nextEntry = table.remove(queue, 1)
			task.spawn(play, nextEntry.capsuleId, nextEntry.results)
		end
	end
	closeCurrent = close
	local holdTime = if best >= SECRET_RANK then 7 elseif best >= 4 then 6 else 3.5
	if #queue > 0 then
		holdTime = math.min(holdTime, 2)
	end
	task.delay(holdTime, close)
end

---------------------------------------------------------------- init

-- Sunburst spoke: a soft stretched glow (Effects.makeRay), not a hard bar.
local function makeRay(parent: Instance, rotation: number, width: number, length: number, zIndex: number): ImageLabel
	return Effects.makeRay(parent, rotation, width, length, zIndex)
end

function HatchReveal.init(mogUi: ScreenGui)
	-- Own ScreenGui above MogUI: the 3D cutscene disables MogUI (HUD, menus)
	-- while it runs, and the reveal must stay up.
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "HatchRevealUI"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = mogUi.DisplayOrder + 5
	screenGui.Parent = mogUi.Parent
	UITheme.apply(screenGui)

	overlay = Kit.new("Frame", {
		Name = "HatchReveal",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.25,
		Active = true,
		Visible = false,
		ZIndex = 110,
		Parent = screenGui,
	})

	-- Secret takeover: huge rainbow spokes filling the whole screen.
	takeover = Kit.new("Frame", {
		Name = "Takeover",
		Size = UDim2.fromOffset(0, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 110,
		Parent = overlay,
	})
	for i = 1, TAKEOVER_RAYS do
		local ray = makeRay(takeover, i * (180 / TAKEOVER_RAYS), 260, 3600, 110)
		ray.ImageColor3 = Color3.fromHSV(i / TAKEOVER_RAYS, 0.85, 1)
		table.insert(takeoverRays, ray)
	end
	takeoverTitle = Kit.label({
		Size = UDim2.new(1, 0, 0, 90),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.06),
		Text = "SECRET!!",
		TextSize = 84,
		Font = UITheme.Fonts.Display,
		Visible = false,
		ZIndex = 121,
		Parent = overlay,
	})
	Kit.textStroke(takeoverTitle, 5)

	-- Sunburst behind the capsule (12 full-diameter rays = 24 spokes).
	rays = Kit.new("Frame", {
		Name = "Rays",
		Size = UDim2.fromOffset(0, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		BackgroundTransparency = 1,
		ZIndex = 111,
		Parent = overlay,
	})
	Kit.new("UIScale", { Scale = 1, Parent = rays })
	for i = 1, RAY_COUNT do
		table.insert(rayFrames, makeRay(rays, i * (180 / RAY_COUNT), 90, 1700, 111))
	end

	-- Soft radial glow behind the capsule, with a turning star glint in it.
	glow = Effects.vfxImage("glow", {
		Name = "CapsuleGlow",
		Size = glowSize(220),
		Position = UDim2.fromScale(0.5, 0.45),
		ImageTransparency = 0.5,
		Visible = false,
		ZIndex = 112,
		Parent = overlay,
	})
	glowStar = Effects.vfxImage("sparkle", {
		Name = "Glint",
		Size = UDim2.fromScale(0.55, 0.55),
		Position = UDim2.fromScale(0.5, 0.5),
		ImageTransparency = 0.15,
		ZIndex = 112,
		Parent = glow,
	})

	-- ImageLabel so capsule art can drop in; the emoji child covers capsules without art.
	capsuleIcon = Kit.new("ImageLabel", {
		Size = UDim2.fromOffset(180, 180),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		ZIndex = 113,
		Parent = overlay,
	})
	capsuleEmoji = Kit.label({
		Size = UDim2.fromScale(1, 1),
		Text = "💊",
		TextScaled = true,
		ZIndex = 113,
		Parent = capsuleIcon,
	})
	cracks = Kit.new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 113,
		Parent = capsuleIcon,
	})

	-- CrateCutscene's 2D bits (letterbox, flash) go here, under the cards.
	sceneLayer = Kit.new("Frame", {
		Name = "SceneLayer",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 111,
		Parent = overlay,
	})

	cardRow = Kit.new("Frame", {
		Size = UDim2.new(1, 0, 0, 250),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		BackgroundTransparency = 1,
		ZIndex = 114,
		Parent = overlay,
	})
	local layout = Kit.list(cardRow, 16, true)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center

	-- Fit the whole reveal (cards, capsule, titles) on short phone screens:
	-- the pieces are built at 1080p pixel sizes, so scale the overlay's
	-- contents down when the screen is shorter than ~430px or too narrow
	-- for 3 cards (UIScale on the overlay scales every child).
	local fit = Instance.new("UIScale")
	fit.Parent = overlay
	local function refit()
		local size = screenGui.AbsoluteSize
		local s = math.clamp(math.min(size.Y / 430, size.X / 640), 0.45, 1)
		fit.Scale = s
		-- UIScale also shrinks the overlay itself; oversize it so the dark
		-- backdrop still covers the full screen after scaling.
		overlay.Size = UDim2.fromScale(1 / s, 1 / s)
	end
	screenGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(refit)
	refit()

	bigTitle = Kit.label({
		Size = UDim2.new(1, 0, 0, 80),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.12), -- below the cutscene letterbox (9%)
		Text = "",
		TextSize = 72,
		Font = UITheme.Fonts.Display,
		Visible = false,
		ZIndex = 121,
		Parent = overlay,
	})
	Kit.textStroke(bigTitle, 5)

	hint = Kit.label({
		Size = UDim2.new(1, 0, 0, 30),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.72),
		Text = "",
		TextSize = 24,
		TextColor3 = UITheme.Colors.TextPrimary,
		ZIndex = 121,
		Parent = overlay,
	})
	Kit.textStroke(hint, 3)

	-- Layer for the soft burst flashes (Effects.softFlash); never solid.
	flash = Kit.new("Frame", {
		Name = "Flash",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 125,
		Parent = overlay,
	})

	-- One input handler for the whole reveal: fast-forward while charging,
	-- close once the cards are out.
	overlay.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		if phase == "charging" or phase == "burst" then
			skipRequested = true
		elseif phase == "revealed" and closeCurrent then
			closeCurrent()
		end
	end)

	Net.get("CapsuleResult").OnClientEvent:Connect(function(capsuleId: string, results)
		if playing then
			table.insert(queue, { capsuleId = capsuleId, results = results })
		else
			task.spawn(play, capsuleId, results)
		end
	end)
end

return HatchReveal
