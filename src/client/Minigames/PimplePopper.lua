-- skincare "Pimple Popper": spots pop up on a cartoon face; tap them before
-- they fade. Golden spots are worth double; cucumber slices are a trap.
-- Keyboard/gamepad: the press pops the NEWEST thing on the face (shown
-- with a white target ring), so you still have to wait out cucumbers.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local DURATION = 6.2
local LAST_SPAWN = DURATION - 1.35
local CUCUMBERS = 2
local GOLDEN = 1
local CUCUMBER_PENALTY = 0.75 -- in spot-values

local SKIN = Color3.fromRGB(255, 205, 160)
local SPOT = Color3.fromRGB(226, 72, 84)
local SPOT_HEAD = Color3.fromRGB(255, 240, 200)
local CUCUMBER = Color3.fromRGB(120, 200, 90)

type Kind = "spot" | "golden" | "cucumber"
type Item = {
	kind: Kind,
	button: ImageButton,
	spawnedAt: number,
	lifetime: number,
	done: boolean,
	position: UDim2,
	border: UIStroke,
	borderColor: Color3,
}

local PimplePopper = {}

function PimplePopper.run(ctx): number
	ctx.setPadEnabled(false)

	local stage = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Stage",
		Size = UDim2.fromScale(1, 1),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 1,
		Parent = ctx.area,
	})
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = stage })

	local faceArt = ctx.art("face")
	if faceArt then
		Kit.new("ImageLabel", {
			BorderSizePixel = 0,
			Name = "Face",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Image = faceArt,
			ScaleType = Enum.ScaleType.Fit,
			Parent = stage,
		})
	else
		local face = Kit.new("Frame", {
			BorderSizePixel = 0,
			Name = "Face",
			Size = UDim2.fromScale(0.78, 0.9),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			BackgroundColor3 = SKIN,
			Parent = stage,
		})
		Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = face })
		Kit.stroke(face, Color3.fromRGB(120, 70, 50), 4)
		Kit.label({
			Size = UDim2.fromScale(0.6, 0.18),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.36),
			Text = "👁️  👁️",
			TextScaled = true,
			Parent = face,
		})
		Kit.label({
			Size = UDim2.fromScale(0.3, 0.12),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.74),
			Text = "👄",
			TextScaled = true,
			Parent = face,
		})
	end

	-- Spawn schedule (deterministic from the session seed).
	local times: { number } = {}
	local t = 0.25
	while t <= LAST_SPAWN do
		table.insert(times, t)
		t += ctx.rng:NextNumber(0.3, 0.48)
	end
	local kinds: { Kind } = table.create(#times, "spot")
	local function placeSpecial(kind: Kind)
		for _ = 1, 20 do
			local index = ctx.rng:NextInteger(2, #times)
			if kinds[index] == "spot" then
				kinds[index] = kind
				return
			end
		end
	end
	for _ = 1, CUCUMBERS do
		placeSpecial("cucumber")
	end
	for _ = 1, GOLDEN do
		placeSpecial("golden")
	end

	local totalValue = 0
	for _, kind in kinds do
		totalValue += if kind == "golden" then 2 elseif kind == "spot" then 1 else 0
	end

	local items: { Item } = {}
	local popped = 0
	local penalties = 0
	local missed = 0
	local useReticle = ctx.input ~= "touch"

	local function finish(item: Item, popScale: number)
		item.done = true
		local button = item.button
		local grow = TweenService:Create(button, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = UDim2.fromScale(0.15 * popScale, 0.15 * popScale),
			BackgroundTransparency = 1,
		})
		for _, child in button:GetChildren() do
			if child:IsA("TextLabel") then
				child.Visible = false
			elseif child:IsA("Frame") then
				child.Visible = false
			end
		end
		grow:Play()
		grow.Completed:Connect(function()
			button:Destroy()
		end)
	end

	local function hit(item: Item)
		if item.done then
			return
		end
		if item.kind == "cucumber" then
			penalties += 1
			Sound.play("error")
			ctx.shake(8, 0.25)
			ctx.flash(UITheme.Colors.Danger, 0.3)
			ctx.burst(item.position, CUCUMBER, 8)
			ctx.feedback("NOT THE CUCUMBER", UITheme.Colors.Danger, item.position, 24)
		elseif item.kind == "golden" then
			popped += 2
			Sound.play("reward")
			ctx.flash(UITheme.Colors.Gold, 0.25)
			ctx.burst(item.position, UITheme.Colors.Gold, 14)
			ctx.feedback("GOLDEN! +2", UITheme.Colors.Gold, item.position, 28)
		else
			popped += 1
			Sound.play("pop")
			ctx.burst(item.position, SPOT_HEAD, 7)
			ctx.feedback("POP", UITheme.Colors.TextPrimary, item.position, 24)
		end
		finish(item, 1.8)
		ctx.setStatus(("POPPED %d"):format(popped))
	end

	local function spawn(kind: Kind, now: number)
		local angle = ctx.rng:NextNumber(0, math.pi * 2)
		-- Lower-middle of the head: cheeks, forehead line, chin (not the hair).
		local radius = math.sqrt(ctx.rng:NextNumber()) * 0.26
		local position = UDim2.fromScale(0.5 + math.cos(angle) * radius, 0.6 + math.sin(angle) * radius * 0.8)
		local color = if kind == "cucumber" then CUCUMBER elseif kind == "golden" then UITheme.Colors.Gold else SPOT
		local button = Kit.new("ImageButton", {
			BorderSizePixel = 0,
			Name = kind,
			Size = UDim2.fromScale(0.15, 0.15),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = position,
			BackgroundColor3 = color,
			AutoButtonColor = false,
			Selectable = false,
			ZIndex = 5,
			Parent = stage,
		})
		Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = button })
		local borderColor = if kind == "cucumber" then Color3.fromRGB(40, 110, 40) else Color3.fromRGB(110, 30, 40)
		local border = Kit.stroke(button, borderColor, 3)
		if kind == "spot" then
			local head = Kit.new("Frame", {
				BorderSizePixel = 0,
				Size = UDim2.fromScale(0.4, 0.4),
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.45, 0.42),
				BackgroundColor3 = SPOT_HEAD,
				ZIndex = 6,
				Parent = button,
			})
			Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = head })
		else
			Kit.label({
				Size = UDim2.fromScale(0.8, 0.8),
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Text = if kind == "cucumber" then "🥒" else "✨",
				TextScaled = true,
				ZIndex = 6,
				Parent = button,
			})
		end
		Kit.pop(button, 0.2)

		local item: Item = {
			kind = kind,
			button = button,
			spawnedAt = now,
			lifetime = if kind == "golden" then 0.95 elseif kind == "cucumber" then 1.4 else 1.25,
			done = false,
			position = position,
			border = border,
			borderColor = borderColor,
		}
		button.Activated:Connect(function()
			hit(item)
		end)
		table.insert(items, item)
	end

	local function newestLive(): Item?
		for i = #items, 1, -1 do
			if not items[i].done then
				return items[i]
			end
		end
		return nil
	end

	ctx.onPress(function()
		local item = newestLive()
		if item then
			hit(item)
		end
	end)

	ctx.setStatus("POPPED 0")
	local startClock = os.clock()
	local nextSpawn = 1
	while not ctx.cancelled do
		ctx.step()
		local now = os.clock() - startClock
		if now >= DURATION then
			break
		end
		ctx.setProgress(1 - now / DURATION)

		while nextSpawn <= #times and now >= times[nextSpawn] do
			spawn(kinds[nextSpawn], now)
			if kinds[nextSpawn] ~= "cucumber" then
				Sound.play("click")
			end
			nextSpawn += 1
		end

		local target = if useReticle then newestLive() else nil
		for _, item in items do
			if item.done then
				continue
			end
			local age = now - item.spawnedAt
			if age >= item.lifetime then
				if item.kind ~= "cucumber" then
					missed += 1
				end
				finish(item, 0.2)
				continue
			end
			-- Fade/shrink over the last 40% of its life as a "hurry" cue.
			local fadeStart = item.lifetime * 0.6
			if age > fadeStart then
				local k = (age - fadeStart) / (item.lifetime - fadeStart)
				item.button.BackgroundTransparency = k * 0.7
				item.button.Size = UDim2.fromScale(0.15 * (1 - k * 0.4), 0.15 * (1 - k * 0.4))
			end
			-- Keyboard/gamepad target ring: the border turns thick white.
			local targeted = item == target
			item.border.Color = if targeted then UITheme.Colors.TextPrimary else item.borderColor
			item.border.Thickness = if targeted then 6 else 3
		end
	end

	if totalValue <= 0 then
		return 0
	end
	return math.clamp((popped - penalties * CUCUMBER_PENALTY) / totalValue, 0, 1)
end

return PimplePopper
