-- Centered modal panels, one open at a time (opening one closes the
-- rest), with a pop-in animation and a close button. Panels register an
-- onOpen callback to refresh their data when shown.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage.Shared.UITheme)
local Kit = require(script.Parent.Kit)
local Art = require(script.Parent.Art)
local Sound = require(script.Parent.Parent.Sound)

local Panels = {}

type PanelEntry = { frame: Frame, onOpen: (() -> ())?, closing: number }

local panels: { [string]: PanelEntry } = {}
local screenGui: ScreenGui

function Panels.init(gui: ScreenGui)
	screenGui = gui
end

-- Fallback reserves (before UI/Layout runs): HUD on top, TaskBar below,
-- menu columns on both sides.
local TOP_RESERVED = 84
local BOTTOM_RESERVED = 140
local LEFT_RESERVED = 110 -- menu column
local HEADER_OVERHANG = 26 -- title ribbon + close button poke out above the frame
local MIN_SCALE = 0.45
-- Below this fit (normal reserves), a panel may cover the HUD/TaskBar
-- instead: panels are modal and draw above them (ZIndex 20).
local COMPACT_BELOW = 0.85

type Reserve = { top: number, bottom: number, left: number, right: number }

local layout: any = nil -- latest UI/Layout metrics
local fitters: { () -> () } = {}

local function screenSize(): Vector2
	if screenGui and screenGui.AbsoluteSize.X > 1 then
		return screenGui.AbsoluteSize
	end
	return workspace.CurrentCamera.ViewportSize
end

local function fitIn(size: Vector2, view: Vector2, r: Reserve): number
	local freeHeight = view.Y - r.top - r.bottom
	local freeWidth = view.X - r.left - r.right
	return math.min(freeHeight / (size.Y + HEADER_OVERHANG), freeWidth / size.X)
end

-- Picks the reserves for a panel of `size`: the normal ones, or on short
-- screens the compact ones (still below Roblox's topbar buttons if the
-- panel is wide enough to reach them).
local function chooseReserve(size: Vector2, view: Vector2): (Reserve, number)
	if not layout then
		local r = { top = TOP_RESERVED, bottom = BOTTOM_RESERVED, left = LEFT_RESERVED, right = LEFT_RESERVED }
		return r, fitIn(size, view, r)
	end
	local p = layout.panels
	local normal: Reserve = p.normal
	local fitted = fitIn(size, view, normal)
	if fitted >= COMPACT_BELOW then
		return normal, fitted
	end
	local compact: Reserve = table.clone(p.compact)
	local compactFit = fitIn(size, view, compact)
	local halfWidth = size.X * math.clamp(compactFit, MIN_SCALE, 1) / 2
	local insets = layout.insets
	if view.X / 2 - halfWidth < insets.topbarMinX + 4 or view.X / 2 + halfWidth > insets.topbarMaxX - 4 then
		compact.top = p.compactBelowTopbar
		compactFit = fitIn(size, view, compact)
	end
	if compactFit > fitted then
		return compact, compactFit
	end
	return normal, fitted
end

-- Scales a panel down (never up) to fit the free area of the screen, and
-- re-fits whenever the window resizes / UI/Layout re-runs.
local function fitToScreen(frame: Frame, size: Vector2)
	local scale = Kit.new("UIScale", { Parent = frame })
	local function fit()
		local view = screenSize()
		local reserve, fitted = chooseReserve(size, view)
		fitted = math.clamp(fitted, MIN_SCALE, 1)
		scale.Scale = fitted
		frame:SetAttribute("BaseScale", fitted) -- Kit.pop animates back to this
		-- Centre the frame plus its overhanging ribbon in the free area.
		local freeHeight = view.Y - reserve.top - reserve.bottom
		local centerX = reserve.left + (view.X - reserve.left - reserve.right) / 2
		frame.Position = UDim2.fromOffset(centerX, reserve.top + freeHeight / 2 + HEADER_OVERHANG * fitted / 2)
	end
	fit()
	table.insert(fitters, fit)
	if not layout then
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			if not layout then
				fit()
			end
		end)
	end
end

-- Called by UI/Layout with fresh metrics; re-fits every panel.
function Panels.setLayout(metrics: any)
	layout = metrics
	for _, fit in fitters do
		fit()
	end
end

-- Creates the modal shell; returns the frame and its content area.
function Panels.create(name: string, title: string, size: Vector2, onOpen: (() -> ())?): (Frame, Frame)
	local frame = Kit.new("Frame", {
		Name = name,
		Size = UDim2.fromOffset(size.X, size.Y),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Visible = false,
		ZIndex = 20,
		Parent = screenGui,
	}, UITheme.Tags.Panel)
	fitToScreen(frame, size)

	-- Title: a glossy ribbon centred on the top edge (art), or the old
	-- left-aligned heading when the art is missing.
	if Art.ui("header") then
		local ribbonWidth = math.clamp(#title * 18 + 110, 220, math.max(220, math.min(420, size.X - 120)))
		local ribbon = Kit.new("Frame", {
			Name = "Ribbon",
			Size = UDim2.fromOffset(ribbonWidth, 56),
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, -HEADER_OVERHANG),
			BackgroundTransparency = 1,
			ZIndex = 23,
			Parent = frame,
		})
		Kit.skin(ribbon, "header")
		local titleLabel = Kit.label({
			Name = "Title",
			Size = UDim2.new(1, -24, 1, -10),
			Position = UDim2.fromOffset(12, 3),
			Text = title,
			TextScaled = true,
			Font = UITheme.Fonts.Display,
			ZIndex = 24,
			Parent = ribbon,
		})
		Kit.new("UITextSizeConstraint", { MaxTextSize = 30, Parent = titleLabel })
		Kit.textStroke(titleLabel, 3)
	else
		local titleLabel = Kit.label({
			Name = "Title",
			Size = UDim2.new(1, -60, 0, 44),
			Position = UDim2.fromOffset(18, 4),
			Text = title,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextSize = 26,
			Font = UITheme.Fonts.Display,
			ZIndex = 21,
			Parent = frame,
		})
		Kit.textStroke(titleLabel, 2.5)
	end

	-- Close: the red X art hanging off the top-right corner, or a flat X.
	local closeArt = Art.ui("close")
	if closeArt then
		local close = Kit.new("ImageButton", {
			Name = "Close",
			Size = UDim2.fromOffset(50, 52),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(1, -14, 0, 6),
			BackgroundTransparency = 1,
			Image = closeArt.image,
			ScaleType = Enum.ScaleType.Fit,
			ZIndex = 25,
			Parent = frame,
		})
		Kit.juice(close, 1.12)
		close:SetAttribute("NoClickSound", true) -- Panels.close plays the close sound
		close.Activated:Connect(function()
			Panels.close(name)
		end)
	else
		local close = Kit.button({
			Name = "Close",
			Size = UDim2.fromOffset(38, 38),
			Position = UDim2.new(1, -46, 0, 8),
			Text = "X",
			TextSize = 18,
			ZIndex = 22,
			Parent = frame,
		}, UITheme.Tags.DangerButton, function()
			Panels.close(name)
		end)
		close:SetAttribute("NoClickSound", true)
	end

	local content = Kit.new("Frame", {
		Name = "Content",
		Size = UDim2.new(1, -28, 1, -62),
		Position = UDim2.fromOffset(14, 50),
		BackgroundTransparency = 1,
		ZIndex = 21,
		Parent = frame,
	})

	panels[name] = { frame = frame, onOpen = onOpen, closing = 0 }
	return frame, content
end

-- Open/close reactions: open = pop-in with overshoot + whoosh; close = a
-- quick shrink (0.12s) + soft whoosh, then hide. `closing` is a token so a
-- re-open during the shrink cancels the pending hide.
local CLOSE_TIME = 0.12

local function shown(entry: PanelEntry): boolean
	return entry.frame.Visible and entry.closing == 0
end

local function hide(entry: PanelEntry, animate: boolean)
	if not shown(entry) then
		return
	end
	if not animate then
		entry.frame.Visible = false
		Kit.resetScale(entry.frame)
		return
	end
	local token = os.clock()
	entry.closing = token
	Kit.shrink(entry.frame, 0.82, CLOSE_TIME, function()
		if entry.closing ~= token then
			return
		end
		entry.closing = 0
		entry.frame.Visible = false
		Kit.resetScale(entry.frame)
	end)
end

function Panels.close(name: string)
	local entry = panels[name]
	if entry and shown(entry) then
		Sound.play("close")
		hide(entry, true)
	end
end

function Panels.open(name: string)
	for otherName, entry in panels do
		if otherName ~= name then
			hide(entry, false) -- swapping panels: the new one's pop is the reaction
		end
	end
	local entry = panels[name]
	if not entry then
		return
	end
	entry.closing = 0
	entry.frame.Visible = true
	Kit.pop(entry.frame, 0.6, 0.25)
	Sound.play("open")
	if entry.onOpen then
		entry.onOpen()
	end
end

function Panels.toggle(name: string)
	local entry = panels[name]
	if entry and shown(entry) then
		Panels.close(name)
	else
		Panels.open(name)
	end
end

function Panels.isOpen(name: string): boolean
	local entry = panels[name]
	return entry ~= nil and shown(entry)
end

-- True while any panel is showing (HUD extras hide behind modals).
function Panels.anyOpen(): boolean
	for _, entry in panels do
		if shown(entry) then
			return true
		end
	end
	return false
end

return Panels
