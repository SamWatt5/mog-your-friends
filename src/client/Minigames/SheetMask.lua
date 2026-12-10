-- sp_mask "Sheet Mask": air bubbles form under a sheet mask on a face. Tap
-- each bubble to smooth it flat before its shrinking ring closes and it
-- "dries" into a wrinkle. Keyboard/gamepad: the press smooths the OLDEST
-- bubble (marked with a thick white ring + the press word), so it's a pure
-- "keep up" game there; mouse can still click bubbles directly.
-- Score = bubbles smoothed / bubbles spawned.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local DURATION = 7
local FIRST_SPAWN = 0.85
local LAST_SPAWN = DURATION - 1.6
local LIFE_START = 1.8 -- seconds before a bubble dries (shrinks over the round)
local LIFE_END = 1.25
local BUBBLE = 0.15 -- bubble diameter, stage scale
local RING_START = 2.3 -- timer ring starts this many bubble-diameters wide
local QUICK_SHARE = 0.45 -- smoothed within this share of its life = "SILKY"
local INTRO_SECONDS = 1.1

local SKIN = Color3.fromRGB(255, 205, 165)
local SKIN_EDGE = Color3.fromRGB(150, 90, 70)
local MASK = Color3.fromRGB(255, 240, 248)
local TOWEL = Color3.fromRGB(255, 140, 200)
local BUBBLE_COLOR = Color3.fromRGB(185, 235, 255)
local DRY_COLOR = Color3.fromRGB(255, 160, 80)
local WRINKLE = Color3.fromRGB(200, 120, 150)

-- Where bubbles can form (stage scale): forehead, temples, nose, cheeks,
-- chin -- clear of the eye and mouth holes.
local SPOTS = {
	Vector2.new(0.36, 0.25),
	Vector2.new(0.5, 0.22),
	Vector2.new(0.64, 0.25),
	Vector2.new(0.24, 0.44),
	Vector2.new(0.76, 0.44),
	Vector2.new(0.5, 0.53),
	Vector2.new(0.3, 0.6),
	Vector2.new(0.7, 0.6),
	Vector2.new(0.3, 0.76),
	Vector2.new(0.7, 0.76),
	Vector2.new(0.5, 0.9),
}

type Bubble = {
	spot: number,
	button: ImageButton,
	stroke: UIStroke,
	ring: Frame,
	ringStroke: UIStroke,
	keyLabel: TextLabel,
	spawnedAt: number,
	lifetime: number,
	done: boolean,
}

local function verbFor(ctx): string
	return if ctx.input == "touch" then "TAP" elseif ctx.input == "gamepad" then "Ⓐ" else "CLICK"
end

-- Big "how to play" card over the play area; returns a dismiss function.
local function showIntro(ctx, title: string, sub: string): () -> ()
	local card = Kit.new("Frame", {
		Name = "HowTo",
		Size = UDim2.fromScale(0.92, 0.26),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		ZIndex = 30,
		Parent = ctx.area,
	})
	Kit.corner(card, 16)
	Kit.stroke(card, UITheme.Colors.Magenta, 3, 0.1)
	local big = Kit.label({
		Size = UDim2.fromScale(0.94, 0.6),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.06),
		Text = title,
		TextScaled = true,
		TextColor3 = UITheme.Colors.Gold,
		TextStrokeTransparency = 0,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		ZIndex = 31,
		Parent = card,
	}, UITheme.Tags.Title)
	Kit.new("UITextSizeConstraint", { MaxTextSize = 56, Parent = big })
	local small = Kit.label({
		Size = UDim2.fromScale(0.94, 0.28),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.95),
		Text = sub,
		TextScaled = true,
		TextColor3 = UITheme.Colors.TextPrimary,
		TextStrokeTransparency = 0,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		ZIndex = 31,
		Parent = card,
	})
	Kit.new("UITextSizeConstraint", { MaxTextSize = 26, Parent = small })
	Kit.pop(card, 0.5)
	local gone = false
	return function()
		if gone then
			return
		end
		gone = true
		local scale = card:FindFirstChildOfClass("UIScale")
		if scale then
			TweenService:Create(scale, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.In), { Scale = 0 }):Play()
		end
		task.delay(0.2, function()
			card:Destroy()
		end)
	end
end

local SheetMask = {}

function SheetMask.run(ctx): number
	ctx.setPadEnabled(false)
	local area = ctx.area
	local verb = verbFor(ctx)
	local pointerOnly = ctx.input == "touch"

	local stage = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Stage",
		Size = UDim2.fromScale(1, 0.92),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.46),
		BackgroundTransparency = 1,
		Parent = area,
	})
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = stage })

	-- Stage-scale point -> area-scale UDim2 (ctx.feedback/burst live in area).
	local function toArea(p: Vector2): UDim2
		local a, s = area.AbsoluteSize, stage.AbsoluteSize
		if a.X < 1 or a.Y < 1 then
			return UDim2.fromScale(p.X, p.Y)
		end
		local offset = stage.AbsolutePosition - area.AbsolutePosition
		return UDim2.fromScale((offset.X + s.X * p.X) / a.X, (offset.Y + s.Y * p.Y) / a.Y)
	end

	-- Face + towel + mask --------------------------------------------------
	local face = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Face",
		Size = UDim2.fromScale(0.76, 0.92),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.53),
		BackgroundColor3 = SKIN,
		Parent = stage,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = face })
	Kit.stroke(face, SKIN_EDGE, 4)

	local towel = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Towel",
		Size = UDim2.fromScale(0.8, 0.17),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.1),
		BackgroundColor3 = TOWEL,
		ZIndex = 3,
		Parent = stage,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = towel })
	Kit.stroke(towel, Color3.fromRGB(200, 70, 140), 3)
	Kit.label({
		Size = UDim2.fromScale(0.2, 0.9),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.85, 0.35),
		Text = "🎀",
		TextScaled = true,
		ZIndex = 4,
		Parent = towel,
	})

	local mask = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Mask",
		Size = UDim2.fromScale(0.68, 0.8),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.57),
		BackgroundColor3 = MASK,
		BackgroundTransparency = 0.12,
		ZIndex = 2,
		Parent = stage,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.45, 0), Parent = mask })
	Kit.stroke(mask, Color3.fromRGB(255, 190, 225), 3)

	-- Eye holes with relaxed closed lids, and a mouth hole with a smile.
	for _, x in { 0.37, 0.63 } do
		local hole = Kit.new("Frame", {
			BorderSizePixel = 0,
			Size = UDim2.fromScale(0.15, 0.09),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(x, 0.41),
			BackgroundColor3 = SKIN,
			ZIndex = 3,
			Parent = stage,
		})
		Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = hole })
		local lid = Kit.new("Frame", {
			BorderSizePixel = 0,
			Size = UDim2.fromScale(0.7, 0.16),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.55),
			BackgroundColor3 = Color3.fromRGB(70, 40, 40),
			ZIndex = 4,
			Parent = hole,
		})
		Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = lid })
	end
	local mouthHole = Kit.new("Frame", {
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0.22, 0.09),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.74),
		BackgroundColor3 = SKIN,
		ZIndex = 3,
		Parent = stage,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = mouthHole })
	local lips = Kit.new("Frame", {
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0.6, 0.3),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.55),
		BackgroundColor3 = Color3.fromRGB(220, 90, 120),
		ZIndex = 4,
		Parent = mouthHole,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = lips })

	Kit.label({
		Size = UDim2.new(1, 0, 0.07, 0),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Text = if pointerOnly then "TAP bubbles before the ring closes"
			elseif ctx.input == "gamepad" then "Ⓐ = smooth the WHITE-ringed bubble"
			else "CLICK bubbles  ·  SPACE = smooth the white-ringed one",
		TextScaled = true,
		TextStrokeTransparency = 0.2,
		ZIndex = 20,
		Parent = area,
	}, UITheme.Tags.SubtleLabel)

	-- Spawn schedule (deterministic from the session seed) ----------------
	local times: { number } = {}
	local t = FIRST_SPAWN
	while t <= LAST_SPAWN do
		table.insert(times, t)
		t += ctx.rng:NextNumber(0.38, 0.55)
	end

	local bubbles: { Bubble } = {}
	local occupied: { [number]: boolean } = {}
	local smoothed = 0
	local dried = 0
	local lastSpot = 0

	local function clearBubble(bubble: Bubble)
		bubble.done = true
		occupied[bubble.spot] = nil
		bubble.ring:Destroy()
		bubble.keyLabel:Destroy()
	end

	local function smooth(bubble: Bubble, now: number)
		if bubble.done or ctx.cancelled then
			return
		end
		clearBubble(bubble)
		smoothed += 1
		local at = toArea(SPOTS[bubble.spot])
		local quick = now - bubble.spawnedAt <= bubble.lifetime * QUICK_SHARE
		if quick then
			Sound.play("pop")
			ctx.feedback("SILKY!", UITheme.Colors.Gold, at, 26)
			ctx.burst(at, UITheme.Colors.Gold, 9)
		else
			Sound.play("pop")
			ctx.feedback("SMOOTH", UITheme.Colors.TextPrimary, at, 24)
			ctx.burst(at, BUBBLE_COLOR, 7)
		end
		-- Squash flat into the mask.
		for _, child in bubble.button:GetChildren() do
			if child:IsA("GuiObject") then
				child.Visible = false
			end
		end
		local flatten = TweenService:Create(bubble.button, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = UDim2.fromScale(BUBBLE * 1.7, 0),
			BackgroundTransparency = 1,
		})
		flatten:Play()
		flatten.Completed:Connect(function()
			bubble.button:Destroy()
		end)
		ctx.setStatus(("SMOOTHED %d"):format(smoothed))
	end

	local function dry(bubble: Bubble)
		clearBubble(bubble)
		dried += 1
		local spot = SPOTS[bubble.spot]
		Sound.play("error")
		ctx.shake(4, 0.15)
		ctx.feedback("DRIED!", UITheme.Colors.Danger, toArea(spot), 24)
		bubble.button:Destroy()
		-- A wrinkle stays behind as a reminder.
		local wrinkle = Kit.label({
			Size = UDim2.fromScale(BUBBLE, BUBBLE * 0.6),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(spot.X, spot.Y),
			Text = "~~",
			TextScaled = true,
			TextColor3 = WRINKLE,
			TextTransparency = 0.15,
			ZIndex = 4,
			Parent = stage,
		})
		Kit.pop(wrinkle, 1.4)
	end

	local clock = 0
	local function spawnBubble(index: number)
		-- Random free spot, not the one just used.
		local free = {}
		for i = 1, #SPOTS do
			if not occupied[i] and i ~= lastSpot then
				table.insert(free, i)
			end
		end
		if #free == 0 then
			return
		end
		local spot = free[ctx.rng:NextInteger(1, #free)]
		occupied[spot] = true
		lastSpot = spot
		local p = SPOTS[spot]

		local button = Kit.new("ImageButton", {
			BorderSizePixel = 0,
			Name = "Bubble",
			Size = UDim2.fromScale(BUBBLE, BUBBLE),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(p.X, p.Y),
			BackgroundColor3 = BUBBLE_COLOR,
			BackgroundTransparency = 0.15,
			AutoButtonColor = false,
			Selectable = false,
			ZIndex = 6,
			Parent = stage,
		})
		Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = button })
		local stroke = Kit.stroke(button, Color3.fromRGB(90, 170, 230), 3)
		Kit.new("UIGradient", {
			Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(200, 200, 220)),
			Rotation = 60,
			Parent = button,
		})
		local shine = Kit.new("Frame", {
			BorderSizePixel = 0,
			Size = UDim2.fromScale(0.3, 0.22),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.34, 0.3),
			Rotation = -35,
			BackgroundColor3 = Color3.new(1, 1, 1),
			ZIndex = 7,
			Parent = button,
		})
		Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = shine })
		local dot = Kit.new("Frame", {
			BorderSizePixel = 0,
			Size = UDim2.fromScale(0.12, 0.12),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.6, 0.22),
			BackgroundColor3 = Color3.new(1, 1, 1),
			ZIndex = 7,
			Parent = button,
		})
		Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = dot })

		local ring = Kit.new("Frame", {
			BorderSizePixel = 0,
			Name = "Ring",
			Size = UDim2.fromScale(BUBBLE * RING_START, BUBBLE * RING_START),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(p.X, p.Y),
			BackgroundTransparency = 1,
			ZIndex = 8,
			Parent = stage,
		})
		Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = ring })
		local ringStroke = Kit.stroke(ring, UITheme.Colors.TextPrimary, 3, 0.1)

		local keyLabel = Kit.label({
			Size = UDim2.fromScale(BUBBLE * 1.6, BUBBLE * 0.42),
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(p.X, p.Y - BUBBLE * 0.55),
			Text = ctx.pressWord,
			TextScaled = true,
			TextColor3 = UITheme.Colors.TextPrimary,
			TextStrokeTransparency = 0,
			Visible = false,
			ZIndex = 9,
			Parent = stage,
		}, UITheme.Tags.Title)

		local progress = (index - 1) / math.max(#times - 1, 1)
		local bubble: Bubble = {
			spot = spot,
			button = button,
			stroke = stroke,
			ring = ring,
			ringStroke = ringStroke,
			keyLabel = keyLabel,
			spawnedAt = clock,
			lifetime = LIFE_START + (LIFE_END - LIFE_START) * progress,
			done = false,
		}
		button.InputBegan:Connect(function(input: InputObject)
			local kind = input.UserInputType
			if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
				smooth(bubble, clock)
			end
		end)
		Kit.pop(button, 0.3)
		Sound.play("click")
		table.insert(bubbles, bubble)
	end

	local function oldestLive(): Bubble?
		for _, bubble in bubbles do
			if not bubble.done then
				return bubble
			end
		end
		return nil
	end

	local dismissIntro = showIntro(
		ctx,
		if ctx.input == "gamepad" then "Ⓐ = SMOOTH BUBBLES!" else verb .. " THE BUBBLES!",
		"Smooth each one before its ring closes"
	)

	ctx.onPress(function()
		local bubble = oldestLive()
		if bubble then
			smooth(bubble, clock)
		end
	end)

	ctx.setStatus("SMOOTHED 0")
	local nextSpawn = 1
	while not ctx.cancelled do
		local dt = math.min(ctx.step(), 0.1)
		clock += dt
		if clock >= DURATION then
			break
		end
		ctx.setProgress(1 - clock / DURATION)
		if clock >= INTRO_SECONDS then
			dismissIntro()
		end

		while nextSpawn <= #times and clock >= times[nextSpawn] do
			spawnBubble(nextSpawn)
			nextSpawn += 1
		end

		local target = if pointerOnly then nil else oldestLive()
		for _, bubble in bubbles do
			if bubble.done then
				continue
			end
			local k = (clock - bubble.spawnedAt) / bubble.lifetime
			if k >= 1 then
				dry(bubble)
				continue
			end
			-- Timer ring closes in on the bubble; colour warms as it dries.
			local ringSize = BUBBLE * (RING_START + (1 - RING_START) * k)
			bubble.ring.Size = UDim2.fromScale(ringSize, ringSize)
			bubble.ringStroke.Color = UITheme.Colors.TextPrimary:Lerp(UITheme.Colors.Danger, math.clamp((k - 0.4) / 0.6, 0, 1))
			bubble.ringStroke.Thickness = 3 + k * 3
			local dryness = math.clamp((k - 0.35) / 0.65, 0, 1)
			bubble.button.BackgroundColor3 = BUBBLE_COLOR:Lerp(DRY_COLOR, dryness)
			local targeted = bubble == target
			bubble.stroke.Color = if targeted then UITheme.Colors.TextPrimary else Color3.fromRGB(90, 170, 230):Lerp(DRY_COLOR, dryness)
			bubble.stroke.Thickness = if targeted then 7 else 3
			bubble.keyLabel.Visible = targeted
		end
	end
	dismissIntro()

	local total = smoothed + dried
	for _, bubble in bubbles do
		if not bubble.done then
			total += 1 -- still alive at the buzzer: counts as not smoothed
		end
	end
	if total <= 0 then
		return 0
	end
	return math.clamp(smoothed / total, 0, 1)
end

return SheetMask
