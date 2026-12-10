-- MinigameRunner: plays a task's quick-time event and returns its score.
--
--   Minigames.init(screenGui)                 once (TaskBar.init does it)
--   Minigames.run(taskId, seed, onScored?) -> score 0..1, or nil if the
--       player quit (close button / gamepad B). onScored fires the moment
--       the score is known, before the grade animation, so the caller can
--       report it to the server without waiting on the celebration.
--
-- Each task module (one per task, see MODULES) exports
--   run(ctx: Context) -> number
-- and builds its visuals inside ctx.area. It must poll ctx.cancelled (via
-- ctx.step / ctx.wait) and return promptly once it is true.
--
-- Input is device-agnostic: one "press" (tap/click on the play area,
-- Space, gamepad A) and one "held" state. Keys go through the Input Action
-- System (an InputContext that sinks Space/ButtonA so the character doesn't
-- jump mid-minigame); taps/clicks come from a transparent pad over the play
-- area, which modules that need tappable targets can switch off.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local TaskConfig = require(ReplicatedStorage.Shared.Config.TaskConfig)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.UI.Kit)
local Art = require(script.Parent.UI.Art)
local Sound = require(script.Parent.Sound)

export type Context = {
	taskId: string,
	rng: Random,
	area: Frame, -- the play field; build everything in here (scale coordinates)
	input: string, -- "touch" | "gamepad" | "kbm"
	pressWord: string, -- "TAP" / "Ⓐ" / "SPACE" -- for in-game prompts
	cancelled: boolean,
	onPress: (callback: () -> ()) -> (),
	isHeld: () -> boolean,
	setPadEnabled: (enabled: boolean) -> (),
	setProgress: (fraction: number) -> (), -- timer bar, 1 = full
	setStatus: (text: string) -> (), -- small line under the hint ("3/6", "REP 2/4")
	feedback: (text: string, color: Color3, position: UDim2, size: number?) -> (),
	burst: (position: UDim2, color: Color3, count: number?) -> (),
	shake: (intensity: number, duration: number?) -> (),
	flash: (color: Color3, strength: number?) -> (),
	art: (key: string) -> string?,
	step: () -> number, -- yields one frame, returns dt
	wait: (seconds: number) -> boolean, -- false if cancelled meanwhile
}

type Module = { run: (ctx: Context) -> number }

-- Variants per task: the server's seed picks one (seed % #list), so the
-- choice is deterministic per run and needs no server change. A variant
-- module may export `title` / `hint` to replace TaskConfig's qte text.
local MODULES: { [string]: { string } } = {
	-- Looksmax Plaza
	jaw_reps = { "ChewRhythm" }, -- JawlineSlice removed: Sam found it confusing
	mewing = { "TonguePosture", "MewStack" },
	skincare = { "PimplePopper" },
	gym = { "PRAttempt" },
	sleep_schedule = { "PhonePurge", "CountSheep" },
	-- Gym District
	gd_bench = { "RepRhythm" },
	gd_protein = { "ProteinChug" },
	gd_deadlift = { "DeadliftGrip" },
	gd_punch = { "BagCombo" },
	gd_sprint = { "TreadmillSprint" },
	-- Glow-Up Spa
	sp_routine = { "RoutineRush" },
	sp_mask = { "SheetMask" },
	sp_cucumber = { "CucumberEyes" },
	sp_iceroller = { "IceRoller" },
	sp_whiten = { "TeethWhitening" },
	-- Sigma Summit
	sm_plunge = { "ColdPlunge" },
	sm_stare = { "StareDown" },
	sm_monk = { "MonkMode" },
	sm_wake = { "FourAM" },
	sm_throne = { "ThronePose" },
}
-- Used while an area's own minigame module isn't built yet.
local FALLBACK_MODULES = { "ChewRhythm", "PRAttempt", "PimplePopper" }

local function pickModule(taskId: string, seed: number?): string?
	local list = {}
	for _, name in MODULES[taskId] or {} do
		if script:FindFirstChild(name) then
			table.insert(list, name)
		end
	end
	if #list == 0 then
		list = FALLBACK_MODULES
	end
	-- Studio testing: set a "ForceVariant" number attribute on this module.
	local forced = script:GetAttribute("ForceVariant")
	if type(forced) == "number" and list[forced] then
		return list[forced]
	end
	local n = if type(seed) == "number" and seed == seed and math.abs(seed) < 2 ^ 52 then math.floor(math.abs(seed)) else 0
	return list[(n % #list) + 1]
end

local OVERLAY_Z = 70 -- above panels/HUD, below toasts (80) and floating numbers (90)
local RESULT_HOLD_SECONDS = 1.25

local Minigames = {}

local screenGui: ScreenGui? = nil
local active = false
local layout: any = nil -- UI/Layout metrics (Minigames.setLayout)
local relayout: (() -> ())? = nil -- re-fits the open window

-- Called by UI/Layout on every re-layout (rotation / resize).
function Minigames.setLayout(metrics: any)
	layout = metrics
	if relayout then
		relayout()
	end
end

-- Art ids (optional module; any missing entry falls back to shapes/emoji).
local artIds: { [string]: string? } = {}
do
	local module = ReplicatedStorage.Shared.Config:FindFirstChild("MinigameArt")
	if module and module:IsA("ModuleScript") then
		local ok, result = pcall(require, module)
		if ok and type(result) == "table" then
			artIds = result
		end
	end
end

local function getArt(key: string): string?
	local id = artIds[key]
	if type(id) == "string" and id ~= "" then
		return id
	end
	return nil
end

-- Character animation hook (Animations/TaskAnimator, owned by another
-- module and optional): play when a minigame starts, stop when it ends.
local function getAnimator(): any
	local folder = script.Parent:FindFirstChild("Animations")
	local module = folder and folder:FindFirstChild("TaskAnimator")
	if not (module and module:IsA("ModuleScript")) then
		return nil
	end
	local ok, result = pcall(require, module)
	return if ok and type(result) == "table" then result else nil
end

local function animate(method: string, taskId: string?)
	local animator = getAnimator()
	local fn = animator and animator[method]
	if type(fn) == "function" then
		local ok, err = pcall(fn, taskId)
		if not ok then
			warn("[Minigames] TaskAnimator." .. method .. " failed:", err)
		end
	end
end

------------------------------------------------------------------------
-- Input
------------------------------------------------------------------------

local pressHandlers: { () -> () } = {}
local keyHeld = false
local padHeld = false
local accepting = false -- presses only count while a module is running
local quitRequested: (() -> ())? = nil

local inputContext: InputContext? = nil

local function firePress()
	if not accepting then
		return
	end
	for _, handler in pressHandlers do
		task.spawn(handler)
	end
end

local function preferredInput(): string
	local ok, value = pcall(function()
		local preferred = UserInputService.PreferredInput
		if preferred == Enum.PreferredInput.Touch then
			return "touch"
		elseif preferred == Enum.PreferredInput.Gamepad then
			return "gamepad"
		end
		return "kbm"
	end)
	if ok and type(value) == "string" then
		return value
	end
	return if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then "touch" else "kbm"
end

local PRESS_WORDS = { touch = "TAP", gamepad = "Ⓐ", kbm = "SPACE" }

local function buildInputContext()
	local ok, result = pcall(function(): InputContext
		local folder = ReplicatedStorage:FindFirstChild("MinigameInputs")
		if not folder then
			folder = Instance.new("Folder")
			folder.Name = "MinigameInputs"
			folder.Parent = ReplicatedStorage
		end

		local context = Instance.new("InputContext")
		context.Name = "MinigameContext"
		context.Priority = 2000
		context.Sink = true -- Space/ButtonA don't also jump the character
		context.Enabled = false

		local press = Instance.new("InputAction")
		press.Name = "MinigamePress"
		press.Type = Enum.InputActionType.Bool
		press.Parent = context
		for _, keyCode in { Enum.KeyCode.Space, Enum.KeyCode.ButtonA } do
			local binding = Instance.new("InputBinding")
			binding.Name = keyCode.Name
			binding.KeyCode = keyCode
			binding.Parent = press
		end

		local quit = Instance.new("InputAction")
		quit.Name = "MinigameQuit"
		quit.Type = Enum.InputActionType.Bool
		quit.Parent = context
		local quitBinding = Instance.new("InputBinding")
		quitBinding.Name = "ButtonB"
		quitBinding.KeyCode = Enum.KeyCode.ButtonB
		quitBinding.Parent = quit

		press.Pressed:Connect(function()
			keyHeld = true
			firePress()
		end)
		press.Released:Connect(function()
			keyHeld = false
		end)
		quit.Pressed:Connect(function()
			if quitRequested then
				quitRequested()
			end
		end)

		context.Parent = folder
		return context
	end)
	if ok then
		inputContext = result
		return
	end

	-- Fallback if the Input Action System is unavailable: plain key events.
	warn("[Minigames] InputContext unavailable, using UserInputService fallback:", result)
	UserInputService.InputBegan:Connect(function(input, processed)
		if not active or processed then
			return
		end
		if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonA then
			keyHeld = true
			firePress()
		elseif input.KeyCode == Enum.KeyCode.ButtonB and quitRequested then
			quitRequested()
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonA then
			keyHeld = false
		end
	end)
end

-- A finger/mouse can leave the pad before letting go; release anywhere counts.
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		padHeld = false
	end
end)

------------------------------------------------------------------------
-- Overlay
------------------------------------------------------------------------

local function bigLabel(props: { [string]: any }): TextLabel
	props.TextStrokeTransparency = props.TextStrokeTransparency or 0.2
	props.TextStrokeColor3 = props.TextStrokeColor3 or Color3.new(0, 0, 0)
	return Kit.label(props, UITheme.Tags.Title)
end

local function confetti(parent: GuiObject, count: number)
	local colors = { UITheme.Colors.Gold, UITheme.Colors.Magenta, UITheme.Colors.Violet, UITheme.Colors.Success }
	for i = 1, count do
		local piece = Kit.new("Frame", {
			Size = UDim2.fromOffset(math.random(8, 14), math.random(8, 14)),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.45),
			Rotation = math.random(0, 360),
			BackgroundColor3 = colors[(i % #colors) + 1],
			BorderSizePixel = 0,
			ZIndex = 20,
			Parent = parent,
		})
		local angle = math.random() * math.pi * 2
		local distance = 0.25 + math.random() * 0.35
		local tween = TweenService:Create(
			piece,
			TweenInfo.new(0.9 + math.random() * 0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				Position = UDim2.fromScale(0.5 + math.cos(angle) * distance, 0.45 + math.sin(angle) * distance + 0.15),
				Rotation = piece.Rotation + math.random(-360, 360),
				BackgroundTransparency = 1,
			}
		)
		tween:Play()
		tween.Completed:Connect(function()
			piece:Destroy()
		end)
	end
end

function Minigames.isActive(): boolean
	return active
end

function Minigames.init(gui: ScreenGui)
	screenGui = gui
	if not inputContext then
		buildInputContext()
	end
end

function Minigames.run(taskId: string, seed: number?, onScored: ((score: number) -> ())?): number?
	local def = TaskConfig.get(taskId)
	local moduleName = pickModule(taskId, seed)
	local moduleScript = moduleName and script:FindFirstChild(moduleName)
	if active or not screenGui or not def or not (moduleScript and moduleScript:IsA("ModuleScript")) then
		return nil
	end
	local loaded, module = pcall(require, moduleScript)
	if not loaded or type(module) ~= "table" or type((module :: any).run) ~= "function" then
		warn("[Minigames] could not load", moduleName, module)
		return nil
	end
	active = true

	local input = preferredInput()
	-- Area tasks always show their own name; plaza variants may rename themselves.
	local qteTitle = if type((module :: any).title) == "string" and not def.zone then (module :: any).title else def.qte.title
	local qteHint = if type((module :: any).hint) == "string" then (module :: any).hint else def.qte.hint

	-- Backdrop + window ---------------------------------------------------
	local overlay = Kit.new("Frame", {
		Name = "Minigame",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		Active = true,
		ZIndex = OVERLAY_Z,
		Parent = screenGui,
	})
	local window = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Window",
		Size = UDim2.fromScale(0.94, 0.86),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		ClipsDescendants = true,
		Parent = overlay,
	}, UITheme.Tags.Panel)
	Kit.corner(window, 18)
	Kit.stroke(window, UITheme.Colors.Magenta, 3, 0.15)
	local aspect = Kit.new("UIAspectRatioConstraint", { AspectRatio = 1.15, Parent = window })
	local maxSize = Kit.new("UISizeConstraint", { MaxSize = Vector2.new(640, 560), Parent = window })
	Kit.pop(window, 0.6)
	Sound.play("open")

	local titleLabel = bigLabel({
		Name = "Title",
		Size = UDim2.new(1, -70, 0, 34),
		Position = UDim2.fromOffset(16, 10),
		Text = ("%s  %s"):format(def.icon, string.upper(qteTitle)),
		TextSize = 26,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = window,
	})
	local hintLabel = Kit.label({
		Name = "Hint",
		Size = UDim2.new(1, -230, 0, 20),
		Position = UDim2.fromOffset(16, 44),
		Text = qteHint,
		TextSize = 15,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = window,
	}, UITheme.Tags.SubtleLabel)
	local status = Kit.label({
		Name = "Status",
		Size = UDim2.fromOffset(160, 22),
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -60, 0, 44), -- clear of the close button
		Text = "",
		TextSize = 16,
		TextXAlignment = Enum.TextXAlignment.Right,
		Parent = window,
	}, UITheme.Tags.SectionLabel)

	-- Same red X art as the panels; "X" text fallback ("✕" isn't in the UI font).
	local closeArt = Art.ui("close")
	local closeButton: GuiButton
	if closeArt then
		closeButton = Kit.new("ImageButton", {
			Name = "Close",
			Size = UDim2.fromOffset(46, 48),
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -6, 0, 6),
			BackgroundTransparency = 1,
			Image = closeArt.image,
			ScaleType = Enum.ScaleType.Fit,
			ZIndex = 30,
			Parent = window,
		})
		Kit.juice(closeButton, 1.12)
	else
		closeButton = Kit.button({
			Name = "Close",
			Size = UDim2.fromOffset(38, 38),
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -10, 0, 10),
			Text = "X",
			TextSize = 20,
			ZIndex = 30,
			Parent = window,
		}, UITheme.Tags.DangerButton)
	end

	-- Timer bar
	local timerBack = Kit.new("Frame", {
		Name = "Timer",
		Size = UDim2.new(1, -32, 0, 8),
		Position = UDim2.fromOffset(16, 72),
		BackgroundColor3 = UITheme.Colors.BackgroundLight,
		BorderSizePixel = 0,
		Parent = window,
	})
	Kit.corner(timerBack, 4)
	local timerFill = Kit.new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = UITheme.Colors.Violet,
		BorderSizePixel = 0,
		Parent = timerBack,
	})
	Kit.corner(timerFill, 4)

	local area = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Area",
		Size = UDim2.new(1, -24, 1, -98),
		Position = UDim2.fromOffset(12, 88),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Parent = window,
	})

	-- Short screens (phones in landscape): a wide window using nearly the
	-- full height, with a tighter header, so the play area stays big. It
	-- stays clear of Roblox's topbar buttons; re-fits on rotation/resize.
	local windowHome = UDim2.fromScale(0.5, 0.5) -- where shakes settle back to
	local function fitWindow()
		local view = overlay.AbsoluteSize
		local compact = view.Y > 1 and view.Y < 520
		if not compact then
			window.Size = UDim2.fromScale(0.94, 0.86)
			windowHome = UDim2.fromScale(0.5, 0.5)
			window.Position = windowHome
			aspect.Parent = window
			maxSize.MaxSize = Vector2.new(640, 560)
			titleLabel.Size = UDim2.new(1, -70, 0, 34)
			titleLabel.Position = UDim2.fromOffset(16, 10)
			hintLabel.Size = UDim2.new(1, -230, 0, 20) -- leave room for Status on the right
			hintLabel.Position = UDim2.fromOffset(16, 44)
			status.Position = UDim2.new(1, -60, 0, 44)
			timerBack.Position = UDim2.fromOffset(16, 72)
			area.Size = UDim2.new(1, -24, 1, -98)
			area.Position = UDim2.fromOffset(12, 88)
			return
		end
		local insets = layout and layout.insets
		local topbar = if insets then insets.topbarHeight else 0
		local minX = if insets then insets.topbarMinX else 0
		local maxX = if insets then insets.topbarMaxX else view.X
		-- Full height if the window fits between the topbar buttons, else below them.
		local halfFree = math.min(view.X / 2 - minX, maxX - view.X / 2) - 6
		local height = view.Y - 12
		local width = math.min(height * 1.5, view.X - 16, 640)
		if width / 2 > halfFree then
			if halfFree * 2 >= height * 1.15 then
				width = halfFree * 2
			else
				height = view.Y - topbar - 8
				width = math.min(height * 1.5, view.X - 16, 640)
			end
		end
		aspect.Parent = nil
		maxSize.MaxSize = Vector2.new(math.huge, math.huge)
		window.Size = UDim2.fromOffset(math.floor(width), math.floor(height))
		windowHome = UDim2.new(0.5, 0, 0.5, if height < view.Y - 12 then topbar / 2 else 0)
		window.Position = windowHome
		titleLabel.Size = UDim2.new(1, -70, 0, 26)
		titleLabel.Position = UDim2.fromOffset(14, 6)
		hintLabel.Size = UDim2.new(1, -230, 0, 16)
		hintLabel.Position = UDim2.fromOffset(14, 33)
		status.Position = UDim2.new(1, -56, 0, 31)
		timerBack.Position = UDim2.fromOffset(14, 53)
		area.Size = UDim2.new(1, -20, 1, -70)
		area.Position = UDim2.fromOffset(10, 64)
	end
	fitWindow()
	relayout = fitWindow
	local resizeConnection = overlay:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitWindow)

	-- Transparent tap pad on top of the play area (modules may disable it).
	local pad = Kit.new("TextButton", {
		Name = "Pad",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 50,
		Parent = area,
	})
	pad.InputBegan:Connect(function(inputObject: InputObject)
		local kind = inputObject.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			padHeld = true
			firePress()
		end
	end)

	local flashFrame = Kit.new("Frame", {
		Name = "Flash",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 40,
		Parent = window,
	})

	-- Context ---------------------------------------------------------------
	local ctx: Context
	local shakeToken = 0

	ctx = {
		taskId = taskId,
		rng = Random.new(seed or os.time()),
		area = area,
		input = input,
		pressWord = PRESS_WORDS[input] or "TAP",
		cancelled = false,
		onPress = function(callback: () -> ())
			table.insert(pressHandlers, callback)
		end,
		isHeld = function(): boolean
			return keyHeld or padHeld
		end,
		setPadEnabled = function(enabled: boolean)
			pad.Visible = enabled
			if not enabled then
				padHeld = false
			end
		end,
		setProgress = function(fraction: number)
			local f = math.clamp(fraction, 0, 1)
			timerFill.Size = UDim2.fromScale(f, 1)
			timerFill.BackgroundColor3 = if f < 0.25 then UITheme.Colors.Danger else UITheme.Colors.Violet
		end,
		setStatus = function(text: string)
			status.Text = text
		end,
		feedback = function(text: string, color: Color3, position: UDim2, size: number?)
			local label = bigLabel({
				Size = UDim2.fromOffset(260, (size or 30) + 8),
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = position,
				Text = text,
				TextSize = size or 30,
				TextColor3 = color,
				ZIndex = 45,
				Parent = area,
			})
			Kit.pop(label, 0.4)
			local rise = TweenService:Create(label, TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Position = position - UDim2.fromScale(0, 0.12),
				TextTransparency = 1,
				TextStrokeTransparency = 1,
			})
			rise:Play()
			rise.Completed:Connect(function()
				label:Destroy()
			end)
		end,
		burst = function(position: UDim2, color: Color3, count: number?)
			for _ = 1, count or 6 do
				local size = math.random(6, 12)
				local dot = Kit.new("Frame", {
					Size = UDim2.fromOffset(size, size),
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = position,
					BackgroundColor3 = color,
					BorderSizePixel = 0,
					ZIndex = 44,
					Parent = area,
				})
				Kit.corner(dot, size)
				local angle = math.random() * math.pi * 2
				local reach = 0.05 + math.random() * 0.08
				local tween = TweenService:Create(dot, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Position = position + UDim2.fromScale(math.cos(angle) * reach, math.sin(angle) * reach),
					BackgroundTransparency = 1,
				})
				tween:Play()
				tween.Completed:Connect(function()
					dot:Destroy()
				end)
			end
		end,
		shake = function(intensity: number, duration: number?)
			shakeToken += 1
			local token = shakeToken
			local endsAt = os.clock() + (duration or 0.3)
			task.spawn(function()
				while os.clock() < endsAt and token == shakeToken and window.Parent do
					local falloff = (endsAt - os.clock()) / (duration or 0.3)
					window.Position = windowHome
						+ UDim2.fromOffset(
							math.random(-100, 100) / 100 * intensity * falloff,
							math.random(-100, 100) / 100 * intensity * falloff
						)
					RunService.Heartbeat:Wait()
				end
				if token == shakeToken then
					window.Position = windowHome
				end
			end)
		end,
		flash = function(color: Color3, strength: number?)
			flashFrame.BackgroundColor3 = color
			flashFrame.BackgroundTransparency = 1 - (strength or 0.5)
			TweenService:Create(flashFrame, TweenInfo.new(0.35), { BackgroundTransparency = 1 }):Play()
		end,
		art = getArt,
		step = function(): number
			return RunService.Heartbeat:Wait()
		end,
		wait = function(seconds: number): boolean
			local endsAt = os.clock() + seconds
			while os.clock() < endsAt do
				if ctx.cancelled then
					return false
				end
				RunService.Heartbeat:Wait()
			end
			return not ctx.cancelled
		end,
	}

	local function cancel()
		if not ctx.cancelled then
			ctx.cancelled = true
			accepting = false
			Sound.play("click")
		end
	end
	closeButton.Activated:Connect(cancel)
	quitRequested = cancel

	if inputContext then
		inputContext.Enabled = true
	end
	animate("play", taskId)

	-- Countdown -------------------------------------------------------------
	local countdown = bigLabel({
		Size = UDim2.fromScale(1, 0.3),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Text = "READY?",
		TextSize = 64,
		TextColor3 = UITheme.Colors.Gold,
		ZIndex = 46,
		Parent = area,
	})
	local inputHint = Kit.label({
		Size = UDim2.fromScale(1, 0.1),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.62),
		Text = if input == "touch" then "TAP the screen" elseif input == "gamepad" then "Press Ⓐ  ·  Ⓑ to quit" else "CLICK or press SPACE",
		TextSize = 20,
		ZIndex = 46,
		Parent = area,
	}, UITheme.Tags.SectionLabel)
	Kit.pop(countdown, 0.5)
	Sound.play("notify")
	ctx.wait(0.75)
	if not ctx.cancelled then
		countdown.Text = "GO!"
		countdown.TextColor3 = UITheme.Colors.Success
		Kit.pop(countdown, 0.4)
		Sound.play("pop")
		ctx.wait(0.35)
	end
	countdown:Destroy()
	inputHint:Destroy()

	-- Play ------------------------------------------------------------------
	local score: number? = nil
	if not ctx.cancelled then
		accepting = true
		local ok, result = pcall((module :: Module).run, ctx)
		accepting = false
		if not ok then
			warn("[Minigames]", moduleName, "errored:", result)
		elseif not ctx.cancelled and type(result) == "number" and result == result then
			score = math.clamp(result, 0, 1)
		end
	end
	table.clear(pressHandlers)
	keyHeld = false
	padHeld = false
	quitRequested = nil
	if inputContext then
		inputContext.Enabled = false
	end
	animate("stop", nil)

	-- Result ----------------------------------------------------------------
	if score then
		if onScored then
			task.spawn(onScored, score)
		end
		local grade = TaskConfig.gradeFor(score)
		pad.Visible = false
		closeButton.Visible = false
		ctx.setProgress(0)

		local dim = Kit.new("Frame", {
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 0.35,
			BorderSizePixel = 0,
			ZIndex = 18,
			Parent = window,
		})
		local gradeLabel = bigLabel({
			Size = UDim2.fromScale(1, 0.22),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.42),
			Text = grade.label,
			TextSize = 84,
			TextScaled = true,
			TextColor3 = grade.color,
			ZIndex = 21,
			Parent = window,
		})
		Kit.new("UITextSizeConstraint", { MaxTextSize = 96, Parent = gradeLabel })
		local subtitle = if grade.id == "Perfect"
			then "MOG MOMENT!"
			elseif grade.id == "Miss" then ("x%.1f reward... lock in"):format(grade.multiplier)
			else ("x%.1f reward"):format(grade.multiplier)
		local subLabel = bigLabel({
			Size = UDim2.fromScale(1, 0.1),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.58),
			Text = subtitle,
			TextSize = 30,
			TextColor3 = if grade.id == "Perfect" then UITheme.Colors.Gold else UITheme.Colors.TextPrimary,
			ZIndex = 21,
			Parent = window,
		})
		Kit.pop(gradeLabel, 0.25)
		Kit.pop(subLabel, 0.5)
		TweenService:Create(dim, TweenInfo.new(0.2), { BackgroundTransparency = 0.25 }):Play()

		if grade.id == "Perfect" then
			Sound.play("legendary")
			ctx.flash(UITheme.Colors.Gold, 0.75)
			ctx.shake(14, 0.5)
			confetti(window, 28)
			-- Slow pulse on the grade text while it holds.
			TweenService:Create(gradeLabel, TweenInfo.new(0.3, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
				Rotation = 4,
			}):Play()
		elseif grade.id == "Great" then
			Sound.play("reward")
			ctx.flash(UITheme.Colors.Magenta, 0.35)
			ctx.shake(5, 0.25)
			confetti(window, 12)
		elseif grade.id == "Good" then
			Sound.play("coin")
		else
			Sound.play("battleLose")
			ctx.flash(UITheme.Colors.Danger, 0.35)
		end
		task.wait(RESULT_HOLD_SECONDS)
	end

	-- Out -------------------------------------------------------------------
	local scale = window:FindFirstChildOfClass("UIScale")
	if scale then
		TweenService:Create(scale, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0 }):Play()
	end
	TweenService:Create(overlay, TweenInfo.new(0.18), { BackgroundTransparency = 1 }):Play()
	task.wait(0.2)
	resizeConnection:Disconnect()
	relayout = nil
	overlay:Destroy()
	active = false
	return score
end

return Minigames
