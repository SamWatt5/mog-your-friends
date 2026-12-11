-- Responsive layout controller: one place that decides where and how big
-- the always-on UI is for the current screen, so nothing overlaps on a
-- 800x360 phone, a 1024x768 tablet or a 1080p monitor.
--
--   Layout.compute(width, height, insets?) -> Metrics   (pure math, no instances)
--   Layout.init(screenGui)    after every UI piece is built (UI/init.lua)
--   Layout.get() -> Metrics?  latest metrics
--   Layout.onChanged(cb)      cb(metrics) now (if known) and after every re-layout
--
-- What it drives (everything is found by name under MogUI, so the names
-- the tutorial relies on -- MogUI.Menu.<Panel>, MogUI.TaskBar.<taskId>,
-- MogUI.SideMenu.<Panel> -- never change):
--   HUD row          UIScale + top offset; fits between Roblox's topbar buttons
--   EventBanner      UIScale, sits under the HUD
--   Menu / SideMenu  UIScale + UIGridLayout columns (1-3) so 8 buttons fit a
--                    360px-tall phone; each button stays >= 44px
--   TaskBar          per-card UIScale (cards keep their names), bar resized
--   StreakPill       above the TaskBar
--   Toasts / banner  Effects.setLayout (position, scale, max visible toasts)
--   Panels           Panels.setLayout (reserved margins; compact mode on phones)
--   Minigame window  Minigames.setLayout (compact header + wide window on phones)
--
-- Re-runs when the ScreenGui's AbsoluteSize changes (rotation, window
-- resize, device simulator) or Roblox's topbar inset changes. MogUI has
-- IgnoreGuiInset = true, whose ScreenInsets is DeviceSafeInsets: its
-- AbsoluteSize already excludes notches / rounded corners, but not the
-- Roblox topbar, which we read from GuiService.TopbarInset.
--
-- Nothing here requires another UI module at load time (they are required
-- inside init), so this file can be loaded on its own to test the math.

local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local Layout = {}

export type Insets = {
	topbarHeight: number, -- Roblox topbar band height (y from 0)
	topbarMinX: number, -- free topbar space starts here (Roblox buttons left of it)
	topbarMaxX: number, -- ... and ends here
	bottom: number?, -- extra bottom margin (unused by default)
	touchControls: number?, -- touch: height of Roblox's thumbstick/jump zone in the bottom corners
}

export type Column = {
	scale: number,
	cols: number,
	rows: number,
	x: number, -- left menu: left edge; side menu: right edge (screen px)
	y: number, -- vertical centre
	width: number, -- on-screen size after scaling
	height: number,
}

export type Metrics = {
	width: number,
	height: number,
	scale: number, -- global UI scale
	compact: boolean, -- short screen (phones in landscape)
	insets: Insets,
	hud: { scale: number, y: number, bottom: number, left: number, right: number },
	event: { scale: number, y: number, bottom: number },
	band: { scale: number, y: number, bottom: number }, -- extra top band (boss bar)
	menu: Column,
	side: Column,
	taskBar: { scale: number, top: number, bottom: number, width: number, height: number, margin: number },
	streak: { scale: number, bottom: number, top: number },
	toasts: { scale: number, right: number, top: number, maxCount: number, textSize: number },
	announce: { scale: number, y: number },
	panels: {
		normal: { top: number, bottom: number, left: number, right: number },
		compact: { top: number, bottom: number, left: number, right: number },
		compactBelowTopbar: number, -- compact top when the panel would hit the topbar buttons
	},
}

---------------------------------------------------------------- design sizes

-- Unscaled sizes of the pieces, as built by their modules.
local EDGE = 10 -- gap from the screen edge
local MENU_CELL = 82
local MENU_GAP = 10
local HUD_W = 584 -- 2 cards x 260 + 28 gap, plus the icon hanging off the left card
local HUD_H = 70
local HUD_TOP = 10
local EVENT_H = 34
local CARD = 96
local CARD_GAP = 10
local BAR_PAD = 12
local STREAK_H = 36
local TOAST_W = 320
local TOAST_H = 54
local TOAST_GAP = 6

-- Minimum on-screen sizes.
local TOUCH_MIN = 44 -- px, every tappable button
local MENU_MIN_SCALE = TOUCH_MIN / MENU_CELL + 0.01 -- ~0.55
local CARD_MIN_SCALE = TOUCH_MIN / CARD + 0.01 -- ~0.47
local MIN_TEXT = 12 -- px effective

Layout.TOUCH_MIN = TOUCH_MIN
Layout.MIN_TEXT = MIN_TEXT
Layout.COMPACT_HEIGHT = 520

Layout.barWidth = function(count: number): number
	return count * CARD + math.max(0, count - 1) * CARD_GAP + BAR_PAD * 2
end

-- Unscaled text size so it renders at >= MIN_TEXT px under `scale`.
function Layout.textSize(base: number, scale: number, maxSize: number?): number
	local size = math.max(base, math.ceil(MIN_TEXT / math.max(scale, 0.01)))
	return math.min(size, maxSize or size)
end

---------------------------------------------------------------- math

local function columnSize(count: number, cols: number): (number, number, number)
	local rows = math.max(1, math.ceil(count / cols))
	local w = cols * MENU_CELL + (cols - 1) * MENU_GAP
	local h = rows * MENU_CELL + (rows - 1) * MENU_GAP
	return w, h, rows
end

-- Fewest columns (1..3) that fit `zoneHeight` at `maxScale`; otherwise the
-- column count with the best scale, never below the touch-target floor.
local function fitColumn(count: number, zoneHeight: number, maxScale: number): (number, number, number, number, number)
	count = math.max(count, 1)
	local bestCols, bestScale = 1, -1
	for cols = 1, 3 do
		local _, h = columnSize(count, cols)
		local scale = math.min(maxScale, zoneHeight / h)
		if scale >= maxScale - 1e-3 then
			bestCols, bestScale = cols, scale
			break
		end
		if scale > bestScale + 1e-3 then
			bestCols, bestScale = cols, scale
		end
	end
	local scale = math.max(bestScale, MENU_MIN_SCALE)
	local w, h, rows = columnSize(count, bestCols)
	return bestCols, rows, scale, w * scale, h * scale
end

local function defaultInsets(width: number): Insets
	return { topbarHeight = 0, topbarMinX = 0, topbarMaxX = width }
end

-- counts.extraTop: unscaled height of an extra centred band under the event
-- pill (the MOG OFF boss bar while it's up); toasts and panels start below it.
function Layout.compute(
	width: number,
	height: number,
	insets: Insets?,
	counts: { menu: number?, side: number?, tasks: number?, extraTop: number? }?
): Metrics
	local W, H = math.max(width, 1), math.max(height, 1)
	local ins: Insets = insets or defaultInsets(W)
	local T = math.max(0, ins.topbarHeight)
	local minX = math.clamp(ins.topbarMinX, 0, W / 2)
	local maxX = math.clamp(if ins.topbarMaxX > 0 then ins.topbarMaxX else W, W / 2, W)
	local menuCount = counts and counts.menu or 8
	local sideCount = counts and counts.side or 4
	local taskCount = counts and counts.tasks or 5

	-- Global scale: 1 at >= 560px tall and >= 1050px wide, down to 0.5.
	-- A landscape phone (~380px tall) lands near 0.68: menu tiles ~56px and
	-- task cards ~65px, still above the 44px touch floor.
	local s = math.clamp(math.min(H / 560, W / 1050), 0.5, 1)
	local compact = H < Layout.COMPACT_HEIGHT

	-- Taskbar (bottom centre) height first: the columns may need to stop above it.
	local barW = Layout.barWidth(taskCount)
	local margin = EDGE + (ins.bottom or 0)

	local function columns(zoneTop: number, zoneBottom: number)
		local zoneH = math.max(zoneBottom - zoneTop, 1)
		local mc, mr, ms, mw, mh = fitColumn(menuCount, zoneH, s)
		local sc, sr, ss, sw, sh = fitColumn(sideCount, zoneH, s)
		local mid = (zoneTop + zoneBottom) / 2
		return {
			scale = ms, cols = mc, rows = mr, x = EDGE, y = math.max(mid, zoneTop + mh / 2), width = mw, height = mh,
		} :: Column, {
			scale = ss, cols = sc, rows = sr, x = W - EDGE, y = math.max(mid, zoneTop + sh / 2), width = sw, height = sh,
		} :: Column
	end

	-- Columns live below the topbar (Roblox's buttons sit in its corners)
	-- and, on touch screens, above the thumbstick (bottom-left) and jump
	-- button (bottom-right) -- the TaskBar sits between those, so it keeps
	-- the bottom edge.
	local zoneTop = T + 6
	local zoneBottom = H - EDGE - (ins.touchControls or 0)
	local menu, side = columns(zoneTop, zoneBottom)

	-- HUD: centred in the topbar band between Roblox's buttons, and narrow
	-- enough to clear both columns. If that would make it too small, it only
	-- clears the topbar buttons and the columns start below it instead; if
	-- even that fails (portrait), it drops below the topbar.
	local halfTopbar = math.min(W / 2 - minX, maxX - W / 2) - 8
	local halfColumns = math.min(W / 2 - (EDGE + menu.width), (W - EDGE - side.width) - W / 2) - 8
	local hudScale = math.min(s, 2 * halfTopbar / HUD_W, 2 * halfColumns / HUD_W)
	local hudY = HUD_TOP
	local pushColumns = false
	if hudScale < math.max(0.5, 0.75 * s) then
		hudScale = math.min(s, 2 * halfTopbar / HUD_W)
		pushColumns = true
		if hudScale < 0.5 then
			hudY = T + 4
			hudScale = math.clamp((W - 2 * EDGE) / HUD_W, 0.4, s)
		end
	end
	local hudBottom = hudY + HUD_H * hudScale
	local hudLeft = W / 2 - HUD_W * hudScale / 2
	local hudRight = W / 2 + HUD_W * hudScale / 2
	local eventY = hudBottom + 6 * hudScale
	local eventBottom = eventY + EVENT_H * hudScale
	local extraTop = (counts and counts.extraTop or 0) * hudScale
	local bandY = eventBottom + 4 * hudScale -- top of the extra band
	local bandBottom = if extraTop > 0 then bandY + extraTop else eventBottom

	if pushColumns and (EDGE + menu.width > hudLeft - 6 or W - EDGE - side.width < hudRight + 6) then
		zoneTop = math.max(zoneTop, eventBottom + 6)
		menu, side = columns(zoneTop, zoneBottom)
	end

	-- Taskbar fits between the columns if it can, else spans the bottom and
	-- the columns stop above it.
	local leftEdge = EDGE + menu.width
	local rightEdge = W - EDGE - side.width
	local centerHalf = math.min(W / 2 - leftEdge, rightEdge - W / 2) - 8
	local tScale = math.min(s, 2 * centerHalf / barW)
	if tScale < math.max(CARD_MIN_SCALE, 0.6 * s) then
		tScale = math.clamp((W - 2 * EDGE) / barW, CARD_MIN_SCALE, s)
		local barTop = H - margin - 120 * tScale
		local barLeft = W / 2 - barW * tScale / 2
		if barLeft < leftEdge + 6 or W - barLeft > rightEdge - 6 then
			-- Keep the touch-control reservation (thumbstick/jump) too.
			menu, side = columns(zoneTop, math.min(zoneBottom, barTop - 8))
		end
	end
	local barH = 120 * tScale
	local barTop = H - margin - barH
	local streakBottom = barTop - 8 * tScale
	local streakTop = streakBottom - STREAK_H * tScale

	-- Toasts: right side under the event pill, left of the side buttons.
	local toastScale = math.min(s, (W - side.width - 2 * EDGE - 8) / TOAST_W)
	local toastRight = W - EDGE - side.width - 8
	local toastTop = bandBottom + 6
	local toastLeft = toastRight - TOAST_W * toastScale
	local barLeft = W / 2 - barW * tScale / 2
	local toastFloor = if toastLeft < W - barLeft then streakTop - 4 else H - EDGE
	local toastMax = math.clamp(math.floor((toastFloor - toastTop + TOAST_GAP * toastScale) / ((TOAST_H + TOAST_GAP) * toastScale)), 1, 5)

	local announceScale = math.min(s, (W - 2 * EDGE) / 640)

	local sideReserve = math.max(EDGE + menu.width, side.width + EDGE) + 8
	return {
		width = W,
		height = H,
		scale = s,
		compact = compact,
		insets = { topbarHeight = T, topbarMinX = minX, topbarMaxX = maxX, bottom = ins.bottom, touchControls = ins.touchControls },
		hud = { scale = hudScale, y = hudY, bottom = hudBottom, left = hudLeft, right = hudRight },
		event = { scale = hudScale, y = eventY, bottom = eventBottom },
		band = { scale = hudScale, y = bandY, bottom = bandBottom },
		menu = menu,
		side = side,
		taskBar = { scale = tScale, top = barTop, bottom = H - margin, width = barW * tScale, height = barH, margin = margin },
		streak = { scale = tScale, bottom = streakBottom, top = streakTop },
		toasts = {
			scale = toastScale,
			right = toastRight,
			top = toastTop,
			maxCount = toastMax,
			textSize = Layout.textSize(16, toastScale, 20),
		},
		announce = { scale = announceScale, y = hudBottom + 4 },
		panels = {
			normal = { top = bandBottom + 4, bottom = H - barTop + 6, left = sideReserve, right = sideReserve },
			-- Phones: a modal may cover the HUD/taskbar (it sits above them).
			compact = { top = 6, bottom = 6, left = sideReserve, right = sideReserve },
			compactBelowTopbar = T + 4,
		},
	}
end

---------------------------------------------------------------- runtime

local current: Metrics? = nil
local listeners: { (Metrics) -> () } = {}
local extraTop = 0
local reapply: (() -> ())? = nil

-- Reserve (or release with 0) an extra centred band under the event pill,
-- in unscaled px -- e.g. the MOG OFF boss bar while a fight is on.
function Layout.setTopExtra(px: number)
	px = math.max(0, px)
	if px ~= extraTop then
		extraTop = px
		if reapply then
			reapply()
		end
	end
end

function Layout.get(): Metrics?
	return current
end

function Layout.onChanged(callback: (Metrics) -> ())
	table.insert(listeners, callback)
	if current then
		task.spawn(callback, current)
	end
end

local function readInsets(screenGui: ScreenGui, width: number): Insets
	local T, minX, maxX = 0, 0, width
	local ok, rect = pcall(function()
		return GuiService.TopbarInset
	end)
	local originX = screenGui.AbsolutePosition.X -- notch offset (DeviceSafeInsets)
	if ok and typeof(rect) == "Rect" and rect.Height > 0 then
		T = rect.Max.Y
		minX = rect.Min.X - originX
		maxX = if rect.Max.X > rect.Min.X then rect.Max.X - originX else width
	else
		local insetOk, inset = pcall(function()
			return GuiService:GetGuiInset()
		end)
		if insetOk and typeof(inset) == "Vector2" and inset.Y > 0 then
			T = inset.Y
			minX = 120 -- Roblox menu + chat buttons (unknown exactly without TopbarInset)
		end
	end
	-- Roblox's touch controls: thumbstick bottom-left, jump bottom-right,
	-- ~90px tall on phones (shorter side <= 500px), ~210px on tablets.
	local touchControls = nil
	if UserInputService.PreferredInput == Enum.PreferredInput.Touch then
		local size = screenGui.AbsoluteSize
		touchControls = if math.min(size.X, size.Y) <= 500 then 90 else 200
	end
	return { topbarHeight = T, topbarMinX = minX, topbarMaxX = maxX, touchControls = touchControls }
end

-- Scales a container through its UIScale, keeping the BaseScale attribute in
-- sync so Kit.pop / Kit.juice animate back to it.
local function setScale(gui: GuiObject, scale: number)
	local uiScale = gui:FindFirstChildOfClass("UIScale")
	if not uiScale then
		uiScale = Instance.new("UIScale")
		uiScale.Parent = gui
	end
	gui:SetAttribute("BaseScale", scale)
	uiScale.Scale = scale
end
Layout.setScale = setScale

-- Menu / SideMenu: grid columns, scale, captions readable at that scale.
local function applyColumn(column: GuiObject?, spec: Column, rightSide: boolean)
	if not column then
		return
	end
	local count = 0
	for _, child in column:GetChildren() do
		if child:IsA("GuiButton") then
			count += 1
			local caption = child:FindFirstChild("Caption")
			if caption and caption:IsA("TextLabel") then
				local size = Layout.textSize(16, spec.scale, 20)
				caption.TextSize = size
				caption.Size = UDim2.new(1, 8, 0, size + 6)
				local constraint = caption:FindFirstChildOfClass("UITextSizeConstraint")
				if constraint then
					constraint.MaxTextSize = size
				end
			end
		end
	end
	local grid = column:FindFirstChildOfClass("UIGridLayout")
	if grid then
		grid.FillDirectionMaxCells = spec.cols
	end
	local w, h = columnSize(math.max(count, 1), spec.cols)
	column.Size = UDim2.fromOffset(w + 2, h + 2)
	column.AnchorPoint = Vector2.new(if rightSide then 1 else 0, 0.5)
	column.Position = UDim2.fromOffset(if rightSide then spec.x else spec.x, spec.y)
	setScale(column, spec.scale)
end

local function applyTaskBar(screenGui: ScreenGui, m: Metrics)
	local bar = screenGui:FindFirstChild("TaskBar")
	if bar and bar:IsA("GuiObject") then
		local k = m.taskBar.scale
		local count = 0
		for _, card in bar:GetChildren() do
			if card:IsA("GuiButton") then
				count += 1
				setScale(card, k)
				-- Short cards: smaller emoji, taller name box with readable text.
				local tight = k < 0.9
				local icon = card:FindFirstChild("Icon")
				if icon and icon:IsA("TextLabel") then
					icon.Size = UDim2.new(1, 0, 0, if tight then 38 else 44)
					icon.Position = UDim2.fromOffset(0, if tight then 4 else 8)
					icon.TextSize = if tight then 30 else 34
				end
				local name = card:FindFirstChild("TaskName")
				if name and name:IsA("TextLabel") then
					local size = Layout.textSize(13, k, 20)
					name.TextSize = size
					local boxH = if tight then math.max(30, size * 2 + 6) else 30
					name.Size = UDim2.new(1, -8, 0, boxH)
					name.Position = UDim2.new(0, 4, 1, -(boxH + 6))
				end
			end
		end
		local layout = bar:FindFirstChildOfClass("UIListLayout")
		if layout then
			layout.Padding = UDim.new(0, CARD_GAP * k)
		end
		local padding = bar:FindFirstChildOfClass("UIPadding")
		local pad = BAR_PAD * k
		if padding then
			local p = UDim.new(0, pad)
			padding.PaddingTop, padding.PaddingBottom, padding.PaddingLeft, padding.PaddingRight = p, p, p, p
		end
		local width = count * CARD * k + math.max(0, count - 1) * CARD_GAP * k + pad * 2
		bar.Size = UDim2.fromOffset(width, m.taskBar.height)
		bar.AnchorPoint = Vector2.new(0.5, 1)
		bar.Position = UDim2.new(0.5, 0, 0, m.taskBar.bottom)
	end
	local pill = screenGui:FindFirstChild("StreakPill")
	if pill and pill:IsA("GuiObject") then
		pill.AnchorPoint = Vector2.new(0.5, 1)
		pill.Position = UDim2.new(0.5, 0, 0, m.streak.bottom)
		setScale(pill, m.streak.scale)
	end
end

local function applyHud(screenGui: ScreenGui, m: Metrics)
	local row = screenGui:FindFirstChild("HUD")
	if row and row:IsA("GuiObject") then
		row.AnchorPoint = Vector2.new(0.5, 0)
		row.Position = UDim2.new(0.5, 0, 0, m.hud.y)
		setScale(row, m.hud.scale)
		for _, card in row:GetChildren() do
			local sub = card:FindFirstChild("Sub")
			if sub and sub:IsA("TextLabel") then
				local size = Layout.textSize(14, m.hud.scale, 18)
				sub.TextSize = size
				local constraint = sub:FindFirstChildOfClass("UITextSizeConstraint")
				if constraint then
					constraint.MaxTextSize = size
				end
			end
		end
	end
	local pill = screenGui:FindFirstChild("EventBanner")
	if pill and pill:IsA("GuiObject") then
		pill.AnchorPoint = Vector2.new(0.5, 0)
		pill.Position = UDim2.new(0.5, 0, 0, m.event.y)
		setScale(pill, m.event.scale)
		local label = pill:FindFirstChildOfClass("TextLabel")
		if label then
			label.TextSize = Layout.textSize(16, m.event.scale, 20)
		end
	end
end

function Layout.init(screenGui: ScreenGui)
	local UI = script.Parent
	local Panels = require(UI.Panels)
	local Effects = require(UI.Effects)
	local Minigames = require(UI.Parent.Minigames)

	local function count(name: string): number
		local node = screenGui:FindFirstChild(name)
		local n = 0
		if node then
			for _, child in node:GetChildren() do
				if child:IsA("GuiButton") then
					n += 1
				end
			end
		end
		return n
	end

	local function apply()
		local size = screenGui.AbsoluteSize
		if size.X < 2 or size.Y < 2 then
			return
		end
		local m = Layout.compute(size.X, size.Y, readInsets(screenGui, size.X), {
			menu = math.max(count("Menu"), 1),
			side = math.max(count("SideMenu"), 1),
			tasks = math.max(count("TaskBar"), 1),
			extraTop = extraTop,
		})
		current = m
		applyHud(screenGui, m)
		applyColumn(screenGui:FindFirstChild("Menu") :: GuiObject?, m.menu, false)
		applyColumn(screenGui:FindFirstChild("SideMenu") :: GuiObject?, m.side, true)
		applyTaskBar(screenGui, m)
		Effects.setLayout(m)
		Panels.setLayout(m)
		Minigames.setLayout(m)
		for _, callback in listeners do
			task.spawn(callback, m)
		end
	end

	-- Coalesce bursts of size events (rotation fires several) into one pass.
	local queued = false
	local function schedule()
		if queued then
			return
		end
		queued = true
		task.defer(function()
			queued = false
			apply()
		end)
	end

	reapply = schedule
	apply()
	screenGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(schedule)
	pcall(function()
		GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(schedule)
	end)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(schedule)
	-- Menu entries added later (e.g. a new panel button) re-flow the grid.
	for _, name in { "Menu", "SideMenu", "TaskBar" } do
		local node = screenGui:FindFirstChild(name)
		if node then
			node.ChildAdded:Connect(schedule)
			node.ChildRemoved:Connect(schedule)
		end
	end
end

return Layout
