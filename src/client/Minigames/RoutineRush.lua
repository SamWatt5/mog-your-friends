-- skincare variant "Routine Rush": the 5-step routine is shown on top
-- (cleanser -> toner -> serum -> moisturizer -> SPF). The bottles on the
-- shelf get shuffled every round; tap them in routine order, fast. Wrong
-- bottle = penalty. Keyboard/gamepad: a highlight ring cycles over the
-- bottles and the press picks the highlighted one (mouse also works).
-- Score = correct steps / total steps, minus wrong picks.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local STEPS = {
	{ icon = "🧼", name = "CLEANSE", color = Color3.fromRGB(120, 200, 255) },
	{ icon = "💦", name = "TONER", color = Color3.fromRGB(150, 140, 255) },
	{ icon = "💧", name = "SERUM", color = Color3.fromRGB(255, 120, 200) },
	{ icon = "🧴", name = "MOISTURIZE", color = Color3.fromRGB(255, 200, 120) },
	{ icon = "☀️", name = "SPF", color = Color3.fromRGB(255, 225, 80) },
}
local SLOTS = {
	UDim2.fromScale(0.18, 0.5),
	UDim2.fromScale(0.5, 0.5),
	UDim2.fromScale(0.82, 0.5),
	UDim2.fromScale(0.34, 0.8),
	UDim2.fromScale(0.66, 0.8),
}
local POINTER_ROUNDS = 3
local POINTER_DURATION = 8
local SCAN_ROUNDS = 2 -- the cycling-ring mode is slower, so it gets fewer rounds
local SCAN_DURATION = 9
local SCAN_INTERVAL = 0.32
local WRONG_PENALTY = 0.5

type Bottle = {
	step: number,
	button: TextButton,
	stroke: UIStroke,
	slot: number,
}

local RoutineRush = {}
RoutineRush.title = "Routine Rush"
RoutineRush.hint = "Tap the bottles in routine order - they shuffle every round!"

function RoutineRush.run(ctx): number
	ctx.setPadEnabled(false)
	local area = ctx.area
	local scanMode = ctx.input == "gamepad"
	local rounds = if scanMode then SCAN_ROUNDS else POINTER_ROUNDS
	local duration = if scanMode then SCAN_DURATION else POINTER_DURATION
	-- Gamepad starts with the cycling ring; keyboard turns it on with the
	-- first Space press (mouse players never see it).
	local useRing = scanMode

	-- Order strip ------------------------------------------------------------
	local strip = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Order",
		Size = UDim2.fromScale(0.96, 0.22),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.02),
		BackgroundColor3 = UITheme.Colors.BackgroundLight,
		BackgroundTransparency = 0.15,
		Parent = area,
	})
	Kit.corner(strip, 14)
	Kit.stroke(strip, UITheme.Colors.Violet, 2, 0.3)
	local chips: { Frame } = {}
	local chipStrokes: { UIStroke } = {}
	for i, step in STEPS do
		local chip = Kit.new("Frame", {
			BorderSizePixel = 0,
			Size = UDim2.fromScale(0.17, 0.82),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale((i - 0.5) / #STEPS, 0.5),
			BackgroundColor3 = UITheme.Colors.Card,
			ZIndex = 2,
			Parent = strip,
		})
		Kit.corner(chip, 10)
		chipStrokes[i] = Kit.stroke(chip, step.color, 2, 0.4)
		Kit.label({
			Size = UDim2.fromScale(0.9, 0.62),
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.02),
			Text = step.icon,
			TextScaled = true,
			ZIndex = 3,
			Parent = chip,
		})
		local number = Kit.label({
			Size = UDim2.fromScale(0.9, 0.32),
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(0.5, 0.98),
			Text = tostring(i),
			TextScaled = true,
			ZIndex = 3,
			Parent = chip,
		}, UITheme.Tags.Title)
		Kit.new("UITextSizeConstraint", { MaxTextSize = 20, Parent = number })
		chips[i] = chip
	end

	-- Shelf ------------------------------------------------------------------
	local bottles: { Bottle } = {}
	local picked: (bottle: Bottle) -> ()
	for i, step in STEPS do
		local button = Kit.new("TextButton", {
			BorderSizePixel = 0,
			Name = step.name,
			Size = UDim2.fromScale(0.27, 0.27),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = SLOTS[i],
			BackgroundColor3 = UITheme.Colors.Card,
			AutoButtonColor = false,
			Selectable = false,
			Text = "",
			ZIndex = 4,
			Parent = area,
		})
		Kit.corner(button, 16)
		local stroke = Kit.stroke(button, step.color, 3)
		Kit.label({
			Size = UDim2.fromScale(0.9, 0.66),
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.04),
			Text = step.icon,
			TextScaled = true,
			ZIndex = 5,
			Parent = button,
		})
		local nameLabel = Kit.label({
			Size = UDim2.fromScale(0.94, 0.26),
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(0.5, 0.97),
			Text = step.name,
			TextScaled = true,
			TextColor3 = UITheme.Colors.TextPrimary,
			ZIndex = 5,
			Parent = button,
		})
		Kit.new("UITextSizeConstraint", { MaxTextSize = 18, Parent = nameLabel })
		local bottle: Bottle = { step = i, button = button, stroke = stroke, slot = i }
		button.InputBegan:Connect(function(input: InputObject)
			local kind = input.UserInputType
			if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
				picked(bottle)
			end
		end)
		table.insert(bottles, bottle)
	end

	local function shuffle(animate: boolean)
		local order = { 1, 2, 3, 4, 5 }
		-- Fisher-Yates from the seed; reject the identity order so it visibly moves.
		repeat
			for i = #order, 2, -1 do
				local j = ctx.rng:NextInteger(1, i)
				order[i], order[j] = order[j], order[i]
			end
			local same = true
			for i, bottle in bottles do
				if bottle.slot ~= order[i] then
					same = false
				end
			end
		until not same
		for i, bottle in bottles do
			bottle.slot = order[i]
			if animate then
				TweenService:Create(bottle.button, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
					Position = SLOTS[order[i]],
				}):Play()
			else
				bottle.button.Position = SLOTS[order[i]]
			end
		end
	end

	local totalSteps = rounds * #STEPS
	local round = 1
	local nextStep = 1
	local correct = 0
	local wrong = 0
	local finished = false
	local ringSlot = 1
	local ringAt = 0
	local startClock = os.clock()

	local function refreshStrip()
		for i, chip in chips do
			local stroke = chipStrokes[i]
			if i < nextStep then
				chip.BackgroundTransparency = 0.6
				stroke.Color = UITheme.Colors.Success
				stroke.Thickness = 2
			elseif i == nextStep then
				chip.BackgroundTransparency = 0
				stroke.Color = UITheme.Colors.Gold
				stroke.Thickness = 5
			else
				chip.BackgroundTransparency = 0
				stroke.Color = STEPS[i].color
				stroke.Thickness = 2
			end
			stroke.Transparency = if i == nextStep then 0 else 0.4
		end
		ctx.setStatus(("ROUND %d/%d"):format(round, rounds))
	end

	picked = function(bottle: Bottle)
		if finished or ctx.cancelled then
			return
		end
		local at = bottle.button.Position
		if bottle.step == nextStep then
			correct += 1
			Kit.pop(bottle.button, 0.85)
			Kit.pop(chips[nextStep], 1.25)
			ctx.burst(at, STEPS[bottle.step].color, 8)
			if nextStep == #STEPS then
				Sound.play("reward")
				ctx.flash(UITheme.Colors.Success, 0.2)
				ctx.feedback(if round == rounds then "GLASS SKIN" else "ROUTINE DONE", UITheme.Colors.Gold, UDim2.fromScale(0.5, 0.33), 30)
				if round >= rounds then
					finished = true
					nextStep = #STEPS + 1
					refreshStrip()
					return
				end
				round += 1
				nextStep = 1
				shuffle(true)
			else
				Sound.play("pop")
				nextStep += 1
			end
			refreshStrip()
		else
			wrong += 1
			Sound.play("error")
			ctx.shake(7, 0.25)
			ctx.flash(UITheme.Colors.Danger, 0.25)
			ctx.feedback(("%s FIRST!"):format(STEPS[nextStep].name), UITheme.Colors.Danger, UDim2.fromScale(0.5, 0.33), 24)
		end
	end

	ctx.onPress(function()
		if not useRing then
			if ctx.input ~= "touch" then
				useRing = true
				ringAt = os.clock() - startClock
			end
			return
		end
		for _, bottle in bottles do
			if bottle.slot == ringSlot then
				picked(bottle)
				return
			end
		end
	end)

	shuffle(false)
	refreshStrip()
	startClock = os.clock()
	ringAt = 0
	while not ctx.cancelled and not finished do
		ctx.step()
		local now = os.clock() - startClock
		if now >= duration then
			break
		end
		ctx.setProgress(1 - now / duration)
		if useRing and now - ringAt >= SCAN_INTERVAL then
			ringAt = now
			ringSlot = (ringSlot % #SLOTS) + 1
		end
		for _, bottle in bottles do
			local ringed = useRing and bottle.slot == ringSlot
			bottle.stroke.Color = if ringed then UITheme.Colors.TextPrimary else STEPS[bottle.step].color
			bottle.stroke.Thickness = if ringed then 7 else 3
		end
	end
	if finished then
		ctx.wait(0.25)
	end

	return math.clamp((correct - wrong * WRONG_PENALTY) / totalSteps, 0, 1)
end

return RoutineRush
