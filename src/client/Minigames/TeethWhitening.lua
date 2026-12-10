-- sp_whiten "Teeth Whitening": a big grin. Yellow stains keep appearing on
-- the teeth; tap a stained (yellow) tooth to scrub it white. Clean teeth
-- sparkle -- tapping one, or the pink gums, is a penalty.
-- Keyboard/gamepad: a pink cursor box sweeps across the teeth (top row
-- left->right, bottom row right->left); press while it's on a yellow tooth.
-- Mouse can click teeth directly too.
-- Score = (stains scrubbed - 0.5 x wrong taps) / stains that appeared.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local DURATION = 7.5
local INTRO_SECONDS = 1.1
local START_STAINS = 3
local FIRST_SPAWN = 1.2
local LAST_SPAWN = DURATION - 1.4
local SPAWN_GAP_MIN = 0.42
local SPAWN_GAP_MAX = 0.62
local WRONG_PENALTY = 0.5
local CURSOR_STEP = 0.24 -- seconds per tooth for the sweeping cursor
local TEETH_PER_ROW = 6

local WHITE = Color3.fromRGB(250, 250, 255)
local STAIN = Color3.fromRGB(235, 200, 70)
local STAIN_SPOT = Color3.fromRGB(170, 120, 40)
local GUM = Color3.fromRGB(245, 125, 155)
local MOUTH = Color3.fromRGB(80, 15, 35)
local LIP = Color3.fromRGB(225, 70, 110)

type Tooth = {
	index: number,
	button: TextButton,
	stroke: UIStroke,
	spots: { Frame },
	sparkle: TextLabel,
	stained: boolean,
	cleanedAt: number,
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

local TeethWhitening = {}

function TeethWhitening.run(ctx): number
	ctx.setPadEnabled(false)
	local area = ctx.area
	local useCursor = ctx.input ~= "touch"

	local stage = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Stage",
		Size = UDim2.fromScale(1, 0.9),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.48),
		BackgroundTransparency = 1,
		Parent = area,
	})
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 1.3, Parent = stage })

	-- Stage-scale point -> area-scale UDim2 (ctx.feedback/burst live in area).
	local function toArea(x: number, y: number): UDim2
		local a, s = area.AbsoluteSize, stage.AbsoluteSize
		if a.X < 1 or a.Y < 1 then
			return UDim2.fromScale(x, y)
		end
		local offset = stage.AbsolutePosition - area.AbsolutePosition
		return UDim2.fromScale((offset.X + s.X * x) / a.X, (offset.Y + s.Y * y) / a.Y)
	end

	-- Grin ------------------------------------------------------------------
	local lips = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Lips",
		Size = UDim2.fromScale(0.96, 0.86),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = LIP,
		Parent = stage,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.42, 0), Parent = lips })
	Kit.stroke(lips, Color3.fromRGB(140, 30, 60), 4)
	local mouth = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Mouth",
		Size = UDim2.fromScale(0.9, 0.78),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = MOUTH,
		ZIndex = 2,
		Parent = stage,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.4, 0), Parent = mouth })

	local teeth: { Tooth } = {}
	local scrubbed = 0
	local wrong = 0
	local totalStains = 0
	local clock = 0
	local finished = false

	local function wrongTap(text: string, at: UDim2)
		if ctx.cancelled or finished then
			return
		end
		wrong += 1
		Sound.play("error")
		ctx.shake(7, 0.22)
		ctx.flash(UITheme.Colors.Danger, 0.25)
		ctx.feedback(text, UITheme.Colors.Danger, at, 24)
	end

	-- Gums (tappable decoys) across the top and bottom of the mouth.
	local GUM_ROWS = { { y = 0.2, name = "TopGum" }, { y = 0.8, name = "BottomGum" } }
	for _, row in GUM_ROWS do
		local gum = Kit.new("TextButton", {
			BorderSizePixel = 0,
			Name = row.name,
			Size = UDim2.fromScale(0.82, 0.1),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, row.y),
			BackgroundColor3 = GUM,
			AutoButtonColor = false,
			Selectable = false,
			Text = "",
			ZIndex = 3,
			Parent = stage,
		})
		Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = gum })
		Kit.stroke(gum, Color3.fromRGB(200, 80, 115), 2)
		gum.InputBegan:Connect(function(input: InputObject)
			local kind = input.UserInputType
			if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
				Kit.pop(gum, 0.9)
				wrongTap("OW! GUMS", toArea(0.5, row.y))
			end
		end)
	end

	-- Teeth: top row hangs from the top gum, bottom row stands on the bottom gum.
	local TOOTH_W, TOOTH_H = 0.125, 0.22
	local scrub: (tooth: Tooth) -> ()
	local function toothCenter(i: number): Vector2
		local top = i <= TEETH_PER_ROW
		local col = if top then i else i - TEETH_PER_ROW
		local x = 0.5 + (col - (TEETH_PER_ROW + 1) / 2) * (TOOTH_W + 0.012)
		return Vector2.new(x, if top then 0.25 + TOOTH_H / 2 else 0.75 - TOOTH_H / 2)
	end
	for i = 1, TEETH_PER_ROW * 2 do
		local c = toothCenter(i)
		local button = Kit.new("TextButton", {
			BorderSizePixel = 0,
			Name = "Tooth" .. i,
			Size = UDim2.fromScale(TOOTH_W, TOOTH_H),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(c.X, c.Y),
			BackgroundColor3 = WHITE,
			AutoButtonColor = false,
			Selectable = false,
			Text = "",
			ZIndex = 4,
			Parent = stage,
		})
		Kit.new("UICorner", { CornerRadius = UDim.new(0.3, 0), Parent = button })
		local stroke = Kit.stroke(button, Color3.fromRGB(190, 190, 210), 2)
		local spots: { Frame } = {}
		for s = 1, 3 do
			local spot = Kit.new("Frame", {
				BorderSizePixel = 0,
				Size = UDim2.fromScale(0.22 + s * 0.04, 0.12 + s * 0.02),
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(({ 0.35, 0.65, 0.45 })[s], ({ 0.3, 0.55, 0.78 })[s]),
				BackgroundColor3 = STAIN_SPOT,
				BackgroundTransparency = 0.25,
				Visible = false,
				ZIndex = 5,
				Parent = button,
			})
			Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = spot })
			spots[s] = spot
		end
		local sparkle = Kit.label({
			Size = UDim2.fromScale(0.55, 0.32),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.72, if i <= TEETH_PER_ROW then 0.72 else 0.28),
			Text = "✨",
			TextScaled = true,
			ZIndex = 6,
			Parent = button,
		})
		local tooth: Tooth = {
			index = i,
			button = button,
			stroke = stroke,
			spots = spots,
			sparkle = sparkle,
			stained = false,
			cleanedAt = -10,
		}
		button.InputBegan:Connect(function(input: InputObject)
			local kind = input.UserInputType
			if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
				scrub(tooth)
			end
		end)
		teeth[i] = tooth
	end

	local function setStained(tooth: Tooth, stained: boolean)
		tooth.stained = stained
		tooth.button.BackgroundColor3 = if stained then STAIN else WHITE
		for _, spot in tooth.spots do
			spot.Visible = stained
		end
		tooth.sparkle.Visible = not stained
	end
	for _, tooth in teeth do
		setStained(tooth, false)
	end

	scrub = function(tooth: Tooth)
		if ctx.cancelled or finished then
			return
		end
		local c = toothCenter(tooth.index)
		local at = toArea(c.X, c.Y)
		if not tooth.stained then
			wrongTap("ALREADY CLEAN!", at)
			return
		end
		setStained(tooth, false)
		tooth.cleanedAt = clock
		scrubbed += 1
		Sound.play("pop")
		Kit.pop(tooth.button, 1.25)
		ctx.burst(at, Color3.new(1, 1, 1), 9)
		ctx.feedback(if scrubbed % 4 == 0 then "PEARLY!" else "SCRUBBED", if scrubbed % 4 == 0 then UITheme.Colors.Gold else UITheme.Colors.TextPrimary, at, 24)
		ctx.setStatus(("SCRUBBED %d"):format(scrubbed))
	end

	local function stainRandom(): boolean
		local options = {}
		for _, tooth in teeth do
			if not tooth.stained and clock - tooth.cleanedAt > 0.5 then
				table.insert(options, tooth)
			end
		end
		if #options == 0 then
			return false
		end
		local tooth = options[ctx.rng:NextInteger(1, #options)]
		setStained(tooth, true)
		totalStains += 1
		Kit.pop(tooth.button, 0.7)
		return true
	end

	-- Sweeping cursor (keyboard/gamepad): pink ring + arrow -----------------------------------
	local SWEEP = { 1, 2, 3, 4, 5, 6, 12, 11, 10, 9, 8, 7 }
	local cursorSlot = 1
	local cursorAt = 0
	local brush = Kit.label({
		Name = "Brush",
		Size = UDim2.fromScale(0.09, 0.09),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Text = "▲",
		TextScaled = true,
		TextColor3 = UITheme.Colors.Magenta,
		TextStrokeTransparency = 0,
		Visible = useCursor,
		ZIndex = 8,
		Parent = stage,
	})
	local function cursorTooth(): Tooth
		return teeth[SWEEP[cursorSlot]]
	end

	Kit.label({
		Size = UDim2.new(1, 0, 0.07, 0),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Text = if not useCursor then "TAP yellow teeth  ·  NOT the clean ✨ ones or gums"
			elseif ctx.input == "gamepad" then "Ⓐ when the PINK box is on a YELLOW tooth"
			else "CLICK yellow teeth  ·  or SPACE when the PINK box is on one",
		TextScaled = true,
		TextStrokeTransparency = 0.2,
		ZIndex = 20,
		Parent = area,
	}, UITheme.Tags.SubtleLabel)

	local dismissIntro = showIntro(
		ctx,
		if ctx.input == "gamepad" then "Ⓐ ON YELLOW TEETH!" else verbFor(ctx) .. " YELLOW TEETH!",
		"Scrub the stains - don't touch clean teeth or gums"
	)

	ctx.onPress(function()
		if not useCursor then
			return
		end
		scrub(cursorTooth())
	end)

	-- Schedule
	local spawnTimes: { number } = {}
	local t = FIRST_SPAWN
	while t <= LAST_SPAWN do
		table.insert(spawnTimes, t)
		t += ctx.rng:NextNumber(SPAWN_GAP_MIN, SPAWN_GAP_MAX)
	end
	for _ = 1, START_STAINS do
		stainRandom()
	end

	ctx.setStatus("SCRUBBED 0")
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

		while nextSpawn <= #spawnTimes and clock >= spawnTimes[nextSpawn] do
			if stainRandom() then
				Sound.play("click")
			end
			nextSpawn += 1
		end

		-- All stains appeared and got scrubbed: done early.
		if nextSpawn > #spawnTimes then
			local any = false
			for _, tooth in teeth do
				if tooth.stained then
					any = true
					break
				end
			end
			if not any then
				finished = true
				Sound.play("reward")
				ctx.flash(UITheme.Colors.TextPrimary, 0.4)
				ctx.feedback("HOLLYWOOD SMILE", UITheme.Colors.Gold, toArea(0.5, 0.5), 32)
				ctx.wait(0.45)
				break
			end
		end

		if useCursor and clock - cursorAt >= CURSOR_STEP then
			cursorAt = clock
			cursorSlot = (cursorSlot % #SWEEP) + 1
		end
		local target = if useCursor then cursorTooth() else nil
		for _, tooth in teeth do
			local ringed = tooth == target
			tooth.stroke.Color = if ringed then UITheme.Colors.Magenta elseif tooth.stained then STAIN_SPOT else Color3.fromRGB(190, 190, 210)
			tooth.stroke.Thickness = if ringed then 6 else 2
			if not tooth.stained then
				-- Twinkle, staggered per tooth.
				local tw = 0.5 + 0.5 * math.sin(clock * 5 + tooth.index * 1.3)
				tooth.sparkle.TextTransparency = 0.15 + tw * 0.5
				tooth.sparkle.Rotation = tw * 25
			end
		end
		if target then
			local c = toothCenter(target.index)
			local top = target.index <= TEETH_PER_ROW
			-- Arrow sits in the gap between the rows, pointing at the tooth.
			brush.Position = UDim2.fromScale(c.X, 0.5)
			brush.Text = if top then "▲" else "▼"
		end
	end
	dismissIntro()

	if totalStains <= 0 then
		return 0
	end
	return math.clamp((scrubbed - wrong * WRONG_PENALTY) / totalStains, 0, 1)
end

return TeethWhitening
