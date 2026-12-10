-- mewing variant "Mew Stack": a stacker. A tongue block slides back and
-- forth above the stack; press to drop it. Whatever hangs past the block
-- below gets chopped off, so the stack (and your margin) shrinks. Six
-- layers reach the palate. Score = average overlap per drop.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local DROPS = 6
local START_WIDTH = 0.42 -- fraction of the stage width
local LAYER_HEIGHT = 0.1
local BASE_TOP = 0.86 -- top edge of the jaw base (scale Y)
local SPEEDS = { 0.55, 0.65, 0.75, 0.85, 0.97, 1.1 } -- stage widths / second
local SNAP = 0.018 -- this close counts as a perfect, no chop
local DROP_TIMEOUT = 2.4 -- auto-drops if you never press
local SETTLE = 0.22
local MIN_WIDTH = 0.03

local TONGUE = Color3.fromRGB(255, 120, 160)
local TONGUE_DARK = Color3.fromRGB(150, 40, 80)

local MewStack = {}
MewStack.title = "Mew Stack"
MewStack.hint = "Drop each tongue block right on top - overhang gets chopped!"

local function block(parent: Instance, left: number, top: number, width: number, color: Color3): Frame
	local frame = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Block",
		Size = UDim2.fromScale(width, LAYER_HEIGHT - 0.008),
		Position = UDim2.fromScale(left, top),
		BackgroundColor3 = color,
		ZIndex = 4,
		Parent = parent,
	})
	Kit.corner(frame, 8)
	Kit.stroke(frame, TONGUE_DARK, 3)
	Kit.label({
		Name = "Icon",
		Size = UDim2.fromScale(1, 0.8),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Text = "👅",
		TextScaled = true,
		ZIndex = 5,
		Parent = frame,
	})
	return frame
end

function MewStack.run(ctx): number
	local area = ctx.area

	local stage = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Stage",
		Size = UDim2.fromScale(0.86, 1),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		BackgroundColor3 = UITheme.Colors.BackgroundLight,
		BackgroundTransparency = 0.2,
		Parent = area,
	})
	Kit.corner(stage, 14)
	Kit.stroke(stage, UITheme.Colors.Violet, 3, 0.2)

	-- Palate at the top: the goal.
	local palateTop = BASE_TOP - LAYER_HEIGHT * DROPS
	local palate = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Palate",
		Size = UDim2.new(1, -16, 0, 0),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, palateTop, -4),
		BackgroundColor3 = UITheme.Colors.Magenta,
		BackgroundTransparency = 0.6,
		ZIndex = 2,
		Parent = stage,
	})
	palate.Size = UDim2.new(1, -16, palateTop - 0.02, -4)
	Kit.corner(palate, 10)
	local palateStroke = Kit.stroke(palate, UITheme.Colors.Magenta, 3, 0.2)
	local palateLabel = Kit.label({
		Size = UDim2.fromScale(0.9, 0.7),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Text = "👄 PALATE",
		TextScaled = true,
		ZIndex = 3,
		Parent = palate,
	}, UITheme.Tags.Title)
	Kit.new("UITextSizeConstraint", { MaxTextSize = 30, Parent = palateLabel })

	-- Jaw base.
	local baseLeft = (1 - START_WIDTH) / 2
	local base = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Base",
		Size = UDim2.fromScale(START_WIDTH, 1 - BASE_TOP - 0.02),
		Position = UDim2.fromScale(baseLeft, BASE_TOP),
		BackgroundColor3 = UITheme.Colors.Card,
		ZIndex = 3,
		Parent = stage,
	})
	Kit.corner(base, 8)
	Kit.stroke(base, UITheme.Colors.Gold, 3)
	Kit.label({
		Size = UDim2.fromScale(1, 0.8),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Text = "🦷 JAW",
		TextScaled = true,
		ZIndex = 4,
		Parent = base,
	})

	local pressed = false
	ctx.onPress(function()
		pressed = true
	end)

	local prevLeft = baseLeft
	local width = START_WIDTH
	local placed = 0 -- layers on the stack
	local totalAcc = 0
	local perfectRun = 0

	for drop = 1, DROPS do
		if ctx.cancelled then
			break
		end
		local top = BASE_TOP - LAYER_HEIGHT * (placed + 1)
		local fromLeft = drop % 2 == 1
		local left = if fromLeft then 0 else 1 - width
		local dir = if fromLeft then 1 else -1
		local speed = SPEEDS[drop] or SPEEDS[#SPEEDS]
		local moving = block(stage, left, top, width, TONGUE)
		Kit.pop(moving, 0.7)
		ctx.setStatus(("LAYER %d/%d"):format(drop, DROPS))

		pressed = false
		local waited = 0
		while not ctx.cancelled and not pressed and waited < DROP_TIMEOUT do
			local dt = math.min(ctx.step(), 0.1)
			waited += dt
			left += dir * speed * dt
			if left <= 0 then
				left, dir = 0, 1
			elseif left >= 1 - width then
				left, dir = 1 - width, -1
			end
			moving.Position = UDim2.fromScale(left, top)
			-- Hint: outline goes gold while the block lines up.
			local stroke = moving:FindFirstChildOfClass("UIStroke")
			if stroke then
				stroke.Color = if math.abs(left - prevLeft) <= SNAP * 1.6 then UITheme.Colors.Gold else TONGUE_DARK
			end
			ctx.setProgress(1 - (drop - 1 + math.min(waited / DROP_TIMEOUT, 1)) / DROPS)
		end
		if ctx.cancelled then
			break
		end

		local offset = left - prevLeft
		local feedbackPos = UDim2.fromScale(0.5, math.max(top - 0.08, 0.1))
		if math.abs(offset) <= SNAP then
			-- Perfect: snap into place, no chop.
			perfectRun += 1
			totalAcc += 1
			left = prevLeft
			moving.Position = UDim2.fromScale(left, top)
			moving.BackgroundColor3 = UITheme.Colors.Gold
			TweenService:Create(moving, TweenInfo.new(0.35), { BackgroundColor3 = TONGUE }):Play()
			Sound.play("pop")
			ctx.flash(UITheme.Colors.Gold, 0.18)
			ctx.burst(UDim2.fromScale(0.5, top + 0.05), UITheme.Colors.Gold, 10)
			ctx.feedback(if perfectRun >= 2 then ("PERFECT MEW x%d"):format(perfectRun) else "PERFECT MEW", UITheme.Colors.Gold, feedbackPos, 30)
			placed += 1
		else
			perfectRun = 0
			local overlap = width - math.abs(offset)
			if overlap < MIN_WIDTH then
				-- Whiff: the whole block falls off; the next one tries the same layer.
				Sound.play("error")
				ctx.shake(7, 0.25)
				ctx.feedback("WHIFF", UITheme.Colors.Danger, feedbackPos, 30)
				local fall = TweenService:Create(moving, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
					Position = UDim2.fromScale(left, 1.1),
					Rotation = dir * 40,
				})
				fall:Play()
				fall.Completed:Connect(function()
					moving:Destroy()
				end)
			else
				totalAcc += overlap / width
				-- Keep the overlapping part, drop the overhang.
				local keepLeft = math.max(left, prevLeft)
				local chopLeft = if offset > 0 then prevLeft + width else left
				local chopWidth = math.abs(offset)
				moving.Size = UDim2.fromScale(overlap, LAYER_HEIGHT - 0.008)
				moving.Position = UDim2.fromScale(keepLeft, top)
				local chop = block(stage, chopLeft, top, chopWidth, TONGUE)
				local icon = chop:FindFirstChild("Icon")
				if icon then
					icon:Destroy()
				end
				local fall = TweenService:Create(chop, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
					Position = UDim2.fromScale(chopLeft + (if offset > 0 then 0.08 else -0.08), 1.1),
					Rotation = if offset > 0 then 50 else -50,
					BackgroundTransparency = 0.5,
				})
				fall:Play()
				fall.Completed:Connect(function()
					chop:Destroy()
				end)
				local acc = overlap / width
				Sound.play("click")
				ctx.shake(3, 0.15)
				if acc >= 0.8 then
					ctx.feedback("CLEAN", UITheme.Colors.Success, feedbackPos, 26)
				elseif acc >= 0.5 then
					ctx.feedback("CHOPPED", UITheme.Colors.TextPrimary, feedbackPos, 26)
				else
					ctx.feedback("SLOPPY", UITheme.Colors.Danger, feedbackPos, 26)
				end
				width = overlap
				prevLeft = keepLeft
				placed += 1
			end
		end
		ctx.wait(SETTLE)
	end

	if not ctx.cancelled and placed >= DROPS then
		palateStroke.Color = UITheme.Colors.Gold
		palate.BackgroundTransparency = 0.25
		palateLabel.Text = "👄 MEW LOCKED"
		Kit.pop(palate, 0.8)
		Sound.play("reward")
		ctx.wait(0.3)
	end

	local mean = totalAcc / DROPS
	return math.clamp((mean - 0.25) / 0.7, 0, 1)
end

return MewStack
