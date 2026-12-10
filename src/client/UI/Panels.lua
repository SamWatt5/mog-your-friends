-- Centered modal panels, one open at a time (opening one closes the
-- rest), with a pop-in animation and a close button. Panels register an
-- onOpen callback to refresh their data when shown.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage.Shared.UITheme)
local Kit = require(script.Parent.Kit)
local Art = require(script.Parent.Art)
local Sound = require(script.Parent.Parent.Sound)

local Panels = {}

type PanelEntry = { frame: Frame, onOpen: (() -> ())? }

local panels: { [string]: PanelEntry } = {}
local screenGui: ScreenGui

function Panels.init(gui: ScreenGui)
	screenGui = gui
end

-- Space reserved for the HUD (top) and TaskBar (bottom) so panels sit between them.
local TOP_RESERVED = 84
local BOTTOM_RESERVED = 140
local LEFT_RESERVED = 110 -- menu column
local HEADER_OVERHANG = 26 -- title ribbon + close button poke out above the frame

-- Scales a panel down (never up) to fit the free area of the screen, and
-- re-fits whenever the window resizes.
local function fitToScreen(frame: Frame, size: Vector2)
	local scale = Kit.new("UIScale", { Parent = frame })
	local function fit()
		local viewport = workspace.CurrentCamera.ViewportSize
		local freeHeight = viewport.Y - TOP_RESERVED - BOTTOM_RESERVED
		local freeWidth = viewport.X - LEFT_RESERVED * 2
		local fullHeight = size.Y + HEADER_OVERHANG
		local fitted = math.clamp(math.min(freeHeight / fullHeight, freeWidth / size.X), 0.5, 1)
		scale.Scale = fitted
		frame:SetAttribute("BaseScale", fitted) -- Kit.pop animates back to this
		-- Centre the frame plus its overhanging ribbon in the free area.
		frame.Position = UDim2.fromOffset(viewport.X / 2, TOP_RESERVED + freeHeight / 2 + HEADER_OVERHANG * fitted / 2)
	end
	fit()
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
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
		close.Activated:Connect(function()
			Sound.play("click")
			Panels.close(name)
		end)
	else
		Kit.button({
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
	end

	local content = Kit.new("Frame", {
		Name = "Content",
		Size = UDim2.new(1, -28, 1, -62),
		Position = UDim2.fromOffset(14, 50),
		BackgroundTransparency = 1,
		ZIndex = 21,
		Parent = frame,
	})

	panels[name] = { frame = frame, onOpen = onOpen }
	return frame, content
end

function Panels.close(name: string)
	local entry = panels[name]
	if entry then
		entry.frame.Visible = false
	end
end

function Panels.open(name: string)
	for otherName, entry in panels do
		if otherName ~= name then
			entry.frame.Visible = false
		end
	end
	local entry = panels[name]
	if not entry then
		return
	end
	entry.frame.Visible = true
	Kit.pop(entry.frame, 0.6)
	Sound.play("open")
	if entry.onOpen then
		entry.onOpen()
	end
end

function Panels.toggle(name: string)
	local entry = panels[name]
	if entry and entry.frame.Visible then
		Panels.close(name)
	else
		Panels.open(name)
	end
end

function Panels.isOpen(name: string): boolean
	local entry = panels[name]
	return entry ~= nil and entry.frame.Visible
end

return Panels
