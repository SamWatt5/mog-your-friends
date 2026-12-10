-- sleep_schedule "Phone Purge": notifications keep popping onto your phone
-- as the clock ticks toward 10:00 PM. Swipe (tap) them away before they
-- suck you in; leave the 6 AM alarm alone. Keyboard/gamepad dismisses the
-- OLDEST card (outlined), so an alarm at the front of the queue is a trap.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local DURATION = 6.5
local SPAWN_UNTIL = DURATION - 0.9
local START_INTERVAL = 0.62
local END_INTERVAL = 0.3
local NOTIFICATION_LIFETIME = 1.7
local ALARM_LIFETIME = 1.25
local ALARM_CHANCE = 0.14
local ALARM_PENALTY = 1
local EMPTY_PRESS_PENALTY = 0.25

local CARD_COLOR = Color3.fromRGB(78, 58, 130)
local CARD_TEXT = Color3.fromRGB(255, 255, 255)
local ALARM_COLOR = Color3.fromRGB(40, 140, 90)
local SCREEN_COLOR = Color3.fromRGB(42, 30, 74)

local MESSAGES: { { string } } = {
	{ "💬", "1 new DM 👀" },
	{ "📱", "doomscroll? just 5 min" },
	{ "🔥", "47 new memes dropped" },
	{ "😳", "ur ex liked ur post" },
	{ "📰", "NEW mewing technique LEAKED" },
	{ "🗿", "Chad posted a story" },
	{ "👥", "Group chat (99+)" },
	{ "🤔", "rate my jawline??" },
	{ "⚔️", "someone wants to mog battle" },
	{ "🌙", "you up?" },
	{ "🎮", "one more game?" },
	{ "📈", "sigma grindset at 3AM?" },
	{ "🍕", "late night pizza deal" },
	{ "😂", "lol look at this" },
}

type Card = {
	button: ImageButton,
	stroke: UIStroke,
	isAlarm: boolean,
	spawnedAt: number,
	lifetime: number,
	done: boolean,
}

local PhonePurge = {}

function PhonePurge.run(ctx): number
	ctx.setPadEnabled(false)
	local area = ctx.area

	local phone: GuiObject
	local phoneArt = ctx.art("phone")
	if phoneArt then
		phone = Kit.new("ImageLabel", {
			BorderSizePixel = 0,
			Name = "Phone",
			BackgroundTransparency = 1,
			Image = phoneArt,
			ScaleType = Enum.ScaleType.Stretch,
			Parent = area,
		})
	else
		phone = Kit.new("Frame", {
			BorderSizePixel = 0,
			Name = "Phone",
			BackgroundColor3 = Color3.fromRGB(14, 12, 20),
			Parent = area,
		})
		Kit.corner(phone, 26)
		Kit.stroke(phone, Color3.fromRGB(70, 66, 90), 4)
	end
	phone.Size = UDim2.fromScale(0.62, 1)
	phone.AnchorPoint = Vector2.new(0.5, 0.5)
	phone.Position = UDim2.fromScale(0.5, 0.5)
	-- The art is 512x768 (2:3); the plain fallback is a slimmer phone.
	Kit.new("UIAspectRatioConstraint", { AspectRatio = if phoneArt then 2 / 3 else 0.56, Parent = phone })

	local screen = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Screen",
		-- With art, sit inside the drawn screen (below its notch) and let it show through.
		Size = if phoneArt then UDim2.fromScale(0.62, 0.76) else UDim2.fromScale(0.86, 0.84),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = if phoneArt then UDim2.fromScale(0.5, 0.52) else UDim2.fromScale(0.5, 0.52),
		BackgroundColor3 = SCREEN_COLOR,
		BackgroundTransparency = if phoneArt then 1 else 0,
		ClipsDescendants = true,
		Parent = phone,
	})
	Kit.corner(screen, 16)

	local clock = Kit.label({
		Name = "Clock",
		Size = UDim2.fromScale(0.9, 0.11),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.02),
		Text = "9:54 PM",
		TextScaled = true,
		ZIndex = 2,
		Parent = screen,
	}, UITheme.Tags.Title)

	local cards: { Card } = {}
	local dismissed = 0
	local leaked = 0
	local penalties = 0
	local useReticle = ctx.input ~= "touch"

	local function updateStatus()
		ctx.setStatus(if leaked > 0 then ("CLEARED %d · 😵 %d"):format(dismissed, leaked) else ("CLEARED %d"):format(dismissed))
	end

	local function removeCard(card: Card, toX: number)
		card.done = true
		local out = TweenService:Create(card.button, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Position = UDim2.new(toX, 0, card.button.Position.Y.Scale, 0),
			BackgroundTransparency = 1,
		})
		out:Play()
		out.Completed:Connect(function()
			card.button:Destroy()
		end)
	end

	local function dismiss(card: Card)
		if card.done then
			return
		end
		local at = card.button.Position
		local feedbackPos = UDim2.fromScale(0.5, 0.15)
		if card.isAlarm then
			penalties += ALARM_PENALTY
			Sound.play("error")
			ctx.shake(8, 0.25)
			ctx.flash(UITheme.Colors.Danger, 0.3)
			ctx.feedback("NOO THE ALARM", UITheme.Colors.Danger, feedbackPos, 26)
		else
			dismissed += 1
			Sound.play("pop")
			ctx.burst(UDim2.fromScale(0.5, at.Y.Scale * 0.84 + 0.1), UITheme.Colors.Violet, 6)
			if dismissed % 5 == 0 then
				ctx.feedback(("%d CLEARED!"):format(dismissed), UITheme.Colors.Success, feedbackPos, 26)
			end
		end
		removeCard(card, -0.6)
		updateStatus()
	end

	local function spawnCard(now: number, index: number)
		local isAlarm = index > 2 and ctx.rng:NextNumber() < ALARM_CHANCE
		local message = MESSAGES[ctx.rng:NextInteger(1, #MESSAGES)]
		local y = ctx.rng:NextNumber(0.15, 0.8)
		local button = Kit.new("ImageButton", {
			BorderSizePixel = 0,
			Name = if isAlarm then "Alarm" else "Notification",
			Size = UDim2.fromScale(0.94, 0.14),
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(1.5, y),
			BackgroundColor3 = if isAlarm then ALARM_COLOR else CARD_COLOR,
			AutoButtonColor = false,
			Selectable = false,
			ZIndex = 3 + index,
			Parent = screen,
		})
		Kit.corner(button, 10)
		local stroke = Kit.stroke(button, Color3.fromRGB(0, 0, 0), 2, 0.6)
		Kit.label({
			Size = UDim2.fromScale(0.2, 0.8),
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.02, 0.5),
			Text = if isAlarm then "⏰" else message[1],
			TextScaled = true,
			ZIndex = 3 + index,
			Parent = button,
		})
		Kit.label({
			Size = UDim2.fromScale(0.74, 0.8),
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.24, 0.5),
			Text = if isAlarm then "Alarm 6:00 AM ✅ KEEP" else message[2],
			TextScaled = true,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = CARD_TEXT,
			ZIndex = 3 + index,
			Parent = button,
		})
		TweenService:Create(button, TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Position = UDim2.fromScale(0.5, y),
		}):Play()

		local card: Card = {
			button = button,
			stroke = stroke,
			isAlarm = isAlarm,
			spawnedAt = now,
			lifetime = if isAlarm then ALARM_LIFETIME else NOTIFICATION_LIFETIME,
			done = false,
		}
		button.Activated:Connect(function()
			dismiss(card)
		end)
		table.insert(cards, card)
		if not isAlarm then
			Sound.play("notify")
		end
	end

	local function oldestLive(): Card?
		for _, card in cards do
			if not card.done then
				return card
			end
		end
		return nil
	end

	ctx.onPress(function()
		local card = oldestLive()
		if card then
			dismiss(card)
		else
			penalties += EMPTY_PRESS_PENALTY -- spamming the key on an empty screen
		end
	end)

	updateStatus()
	local startClock = os.clock()
	local nextSpawnAt = 0.15
	local spawned = 0
	local lastMinute = -1
	while not ctx.cancelled do
		ctx.step()
		local now = os.clock() - startClock
		if now >= DURATION then
			break
		end
		local alpha = now / DURATION
		ctx.setProgress(1 - alpha)

		local minute = math.min(math.floor(alpha * 6), 5)
		if minute ~= lastMinute then
			lastMinute = minute
			clock.Text = ("9:%02d PM"):format(54 + minute)
			Kit.pop(clock, 0.85)
		end

		if now >= nextSpawnAt and now <= SPAWN_UNTIL then
			spawned += 1
			spawnCard(now, spawned)
			local interval = START_INTERVAL + (END_INTERVAL - START_INTERVAL) * alpha
			nextSpawnAt = now + interval * ctx.rng:NextNumber(0.8, 1.2)
		end

		local target = if useReticle then oldestLive() else nil
		for _, card in cards do
			if card.done then
				continue
			end
			local age = now - card.spawnedAt
			if age >= card.lifetime then
				if card.isAlarm then
					removeCard(card, 1.6) -- alarm slides back out, no harm done
				else
					-- Leaked: you got sucked into the feed.
					leaked += 1
					Sound.play("error")
					ctx.flash(UITheme.Colors.Danger, 0.18)
					ctx.feedback("DOOMSCROLLED", UITheme.Colors.Danger, UDim2.fromScale(0.5, 0.15), 24)
					card.button.BackgroundColor3 = UITheme.Colors.Danger
					removeCard(card, 0.5)
					updateStatus()
				end
				continue
			end
			-- Late cards blush red as a warning.
			if not card.isAlarm and age > card.lifetime * 0.6 then
				local k = (age - card.lifetime * 0.6) / (card.lifetime * 0.4)
				card.button.BackgroundColor3 = CARD_COLOR:Lerp(Color3.fromRGB(210, 50, 90), k)
			end
			local targeted = card == target
			card.stroke.Color = if targeted then UITheme.Colors.Gold else Color3.fromRGB(0, 0, 0)
			card.stroke.Thickness = if targeted then 4 else 2
			card.stroke.Transparency = if targeted then 0 else 0.6
		end
	end

	if not ctx.cancelled then
		-- Lights out.
		clock.Text = "10:00 PM"
		Kit.pop(clock, 0.6)
		local night = Kit.label({
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 0,
			BackgroundColor3 = Color3.new(0, 0, 0),
			Text = "😴",
			TextScaled = true,
			ZIndex = 200,
			Parent = screen,
		})
		Kit.new("UIPadding", {
			PaddingTop = UDim.new(0.3, 0),
			PaddingBottom = UDim.new(0.3, 0),
			Parent = night,
		})
	end

	local resolved = dismissed + leaked
	if resolved <= 0 then
		return 0
	end
	return math.clamp((dismissed - penalties) / resolved, 0, 1)
end

return PhonePurge
