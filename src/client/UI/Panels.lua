-- Centered modal panels, one open at a time (opening one closes the
-- rest), with a pop-in animation and a close button. Panels register an
-- onOpen callback to refresh their data when shown.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage.Shared.UITheme)
local Kit = require(script.Parent.Kit)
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

-- Scales a panel down (never up) to fit the free area of the screen, and
-- re-fits whenever the window resizes.
local function fitToScreen(frame: Frame, size: Vector2)
	local scale = Kit.new("UIScale", { Parent = frame })
	local function fit()
		local viewport = workspace.CurrentCamera.ViewportSize
		local freeHeight = viewport.Y - TOP_RESERVED - BOTTOM_RESERVED
		local freeWidth = viewport.X - LEFT_RESERVED * 2
		local fitted = math.clamp(math.min(freeHeight / size.Y, freeWidth / size.X), 0.5, 1)
		scale.Scale = fitted
		frame:SetAttribute("BaseScale", fitted) -- Kit.pop animates back to this
		frame.Position = UDim2.fromOffset(viewport.X / 2, TOP_RESERVED + freeHeight / 2)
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

	Kit.label({
		Name = "Title",
		Size = UDim2.new(1, -60, 0, 44),
		Position = UDim2.fromOffset(18, 4),
		Text = title,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextSize = 24,
		Font = Enum.Font.GothamBlack,
		ZIndex = 21,
		Parent = frame,
	})

	Kit.button({
		Name = "Close",
		Size = UDim2.fromOffset(34, 34),
		Position = UDim2.new(1, -44, 0, 9),
		Text = "X",
		TextSize = 16,
		ZIndex = 22,
		Parent = frame,
	}, UITheme.Tags.DangerButton, function()
		Panels.close(name)
	end)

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
	Kit.pop(entry.frame, 0.8)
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
