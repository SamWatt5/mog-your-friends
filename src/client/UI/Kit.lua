-- Small builders so every panel is assembled the same way. Colors/fonts
-- come from UITheme's StyleSheet via tags; Kit only sets layout.
--
-- Skins: any GuiObject tagged Panel / Card / PrimaryButton / ToggleButton /
-- DangerButton / TabButton automatically gets a ForgeGUI 9-slice image
-- (ImageAssets.ui) drawn behind its content -- including ones built with
-- plain Instance.new elsewhere, since this listens on CollectionService.
-- Set the "Skin" attribute to a specific kit piece ("statPlate", "toast",
-- "card", ...) or to "none" to opt out. Missing art = the old flat look.
-- Buttons with those tags (and every Kit.button) also get the reaction
-- layer: hover/press/release shape + sound + ring (see Kit.juice).

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)
local Sound = require(script.Parent.Parent.Sound)
local Art = require(script.Parent.Art)

local Kit = {}

-- Old call sites ask for Gotham by name; route them all to the display font
-- so the whole UI shares one chunky typeface.
local FONT_REMAP = {
	[Enum.Font.Gotham] = UITheme.Fonts.Body,
	[Enum.Font.GothamMedium] = UITheme.Fonts.Body,
	[Enum.Font.GothamBold] = UITheme.Fonts.Display,
	[Enum.Font.GothamBlack] = UITheme.Fonts.Display,
}

local TEXT_CLASSES = { TextLabel = true, TextButton = true, TextBox = true }

-- Instance.new + properties + optional tag, in one call.
function Kit.new(className: string, props: { [string]: any }, tag: string?): any
	local instance = Instance.new(className)
	local parent = props.Parent
	for key, value in props do
		if key ~= "Parent" then
			if key == "Font" and TEXT_CLASSES[className] and FONT_REMAP[value] then
				value = FONT_REMAP[value]
			end
			(instance :: any)[key] = value
		end
	end
	if tag then
		UITheme.tag(instance, tag)
	end
	instance.Parent = parent
	return instance
end

function Kit.label(props: { [string]: any }, tag: string?): TextLabel
	props.BackgroundTransparency = props.BackgroundTransparency or 1
	if not tag then
		props.Font = props.Font or UITheme.Fonts.Display
		props.TextColor3 = props.TextColor3 or UITheme.Colors.TextPrimary
	end
	return Kit.new("TextLabel", props, tag)
end

function Kit.button(props: { [string]: any }, tag: string?, onClick: (() -> ())?): TextButton
	local button = Kit.new("TextButton", props, tag or UITheme.Tags.PrimaryButton)
	Kit.juice(button) -- hover/press/pop + click sound (opt out with attributes, see Kit.juice)
	if onClick then
		button.Activated:Connect(function()
			if button:GetAttribute("Disabled") then
				return -- Kit.juice plays the deny reaction
			end
			onClick()
		end)
	end
	return button
end

function Kit.corner(parent: Instance, radius: number)
	return Kit.new("UICorner", { CornerRadius = UDim.new(0, radius), Parent = parent })
end

function Kit.stroke(parent: Instance, color: Color3, thickness: number, transparency: number?)
	return Kit.new("UIStroke", {
		Color = color,
		Thickness = thickness,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = parent,
	})
end

-- Thick dark outline around the glyphs of a text object (the simulator look).
function Kit.textStroke(parent: Instance, thickness: number?, color: Color3?)
	return Kit.new("UIStroke", {
		Color = color or UITheme.Colors.Outline,
		Thickness = thickness or 2,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
		Parent = parent,
	})
end

function Kit.padding(parent: Instance, px: number)
	return Kit.new("UIPadding", {
		PaddingTop = UDim.new(0, px),
		PaddingBottom = UDim.new(0, px),
		PaddingLeft = UDim.new(0, px),
		PaddingRight = UDim.new(0, px),
		Parent = parent,
	})
end

function Kit.list(parent: Instance, gap: number, horizontal: boolean?)
	return Kit.new("UIListLayout", {
		Padding = UDim.new(0, gap),
		FillDirection = horizontal and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = parent,
	})
end

function Kit.scroll(props: { [string]: any }): ScrollingFrame
	props.BackgroundTransparency = 1
	props.BorderSizePixel = 0
	props.ScrollBarThickness = props.ScrollBarThickness or 6
	props.CanvasSize = UDim2.new()
	props.AutomaticCanvasSize = props.AutomaticCanvasSize or Enum.AutomaticSize.Y
	return Kit.new("ScrollingFrame", props)
end

-- "Tap" on touch screens, "Click" otherwise (UserInputService.PreferredInput,
-- per Roblox guidance; not TouchEnabled). `upper` -> "TAP"/"CLICK".
function Kit.pressWord(upper: boolean?): string
	local touch = game:GetService("UserInputService").PreferredInput == Enum.PreferredInput.Touch
	local word = if touch then "Tap" else "Click"
	return if upper then string.upper(word) else word
end

function Kit.clear(container: Instance)
	for _, child in container:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

--------------------------------------------------------------------------
-- Reactions: every action gets a sound, a pop and a shape change
--------------------------------------------------------------------------
-- Scale composes with UI/Layout: Layout (and Panels/Effects) own a gui's
-- BaseScale attribute and write its UIScale directly. Reactions animate a
-- separate multiplier channel and always write UIScale = BaseScale * mult,
-- re-applying whenever BaseScale changes, so a Layout re-scale mid-tween
-- is picked up instead of overwritten (and vice versa).
--
-- Per-button attributes (read at event time, so set them any time):
--   NoJuice       no hover/press/release shape reaction (button animates itself)
--   NoClickSound  no click on Activated (caller plays its own sound)
--   NoRipple      no ring / colour flash
--   NoTilt        no rotation (implied by ClipsDescendants: rotated
--                 objects stop clipping their children)
--   Disabled      a press shakes + error sound; Kit.button skips onClick

local Debris = game:GetService("Debris")
local UserInputService = game:GetService("UserInputService")

local function getScale(gui: GuiObject): UIScale
	return gui:FindFirstChildOfClass("UIScale") or Kit.new("UIScale", { Parent = gui })
end

-- Product of every UIScale on the way up, so slice borders (which UIScale
-- also scales) are sized in the element's own unscaled pixels.
local function cumulativeScale(gui: Instance): number
	local total = 1
	local node: Instance? = gui
	while node and not node:IsA("LayerCollector") do
		local scale = node:FindFirstChildOfClass("UIScale")
		if scale and scale.Scale > 0 then
			total *= scale.Scale
		end
		node = node.Parent
	end
	return total
end

local function hasLayout(gui: Instance): boolean
	return gui:FindFirstChildWhichIsA("UIGridStyleLayout") ~= nil
end

type Channel = { value: NumberValue, tween: Tween?, apply: () -> () }
local channels: { [GuiObject]: Channel } = setmetatable({}, { __mode = "k" }) :: any

local function channelFor(gui: GuiObject): Channel
	local existing = channels[gui]
	if existing then
		return existing
	end
	local value = Instance.new("NumberValue")
	value.Value = 1
	local function apply()
		getScale(gui).Scale = (gui:GetAttribute("BaseScale") or 1) * value.Value
	end
	local channel: Channel = { value = value, tween = nil, apply = apply }
	channels[gui] = channel
	value.Changed:Connect(apply)
	gui:GetAttributeChangedSignal("BaseScale"):Connect(apply)
	gui.Destroying:Connect(function()
		channels[gui] = nil
		value:Destroy()
	end)
	return channel
end

local function scaleTo(gui: GuiObject, target: number, info: TweenInfo)
	local channel = channelFor(gui)
	if channel.tween then
		channel.tween:Cancel()
	end
	local tween = TweenService:Create(channel.value, info, { Value = target })
	channel.tween = tween
	tween:Play()
end

local function scaleSet(gui: GuiObject, value: number)
	local channel = channelFor(gui)
	if channel.tween then
		channel.tween:Cancel()
		channel.tween = nil
	end
	channel.value.Value = value
	channel.apply()
end

-- Rotation reactions are relative to the rotation the gui had the first
-- time it reacted.
local restRotation: { [GuiObject]: number } = setmetatable({}, { __mode = "k" }) :: any
local rotationTweens: { [GuiObject]: Tween } = setmetatable({}, { __mode = "k" }) :: any

local function canTilt(gui: GuiObject): boolean
	return not gui.ClipsDescendants and not gui:GetAttribute("NoTilt")
end

local function rotate(gui: GuiObject, degrees: number, info: TweenInfo): Tween
	local rest = restRotation[gui]
	if rest == nil then
		rest = gui.Rotation
		restRotation[gui] = rest
	end
	local old = rotationTweens[gui]
	if old then
		old:Cancel()
	end
	local tween = TweenService:Create(gui, info, { Rotation = (rest :: number) + degrees })
	rotationTweens[gui] = tween
	tween:Play()
	return tween
end

local function tiltTo(gui: GuiObject, degrees: number, info: TweenInfo)
	if canTilt(gui) then
		rotate(gui, degrees, info)
	end
end

-- Overlays (ring, flash) are children of the gui, so they ride along with
-- its scale/tilt. Not on guis with a layout (they'd become layout cells).
local function overlayHost(gui: GuiObject): GuiObject?
	if gui:GetAttribute("NoRipple") or hasLayout(gui) or gui.AbsoluteSize.X <= 0 then
		return nil
	end
	return gui
end

local function paddingOf(gui: GuiObject): (number, number, number, number)
	local padding = gui:FindFirstChildOfClass("UIPadding")
	if not padding then
		return 0, 0, 0, 0
	end
	return padding.PaddingLeft.Offset, padding.PaddingTop.Offset, padding.PaddingRight.Offset, padding.PaddingBottom.Offset
end

local FLASH_INFO = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local RING_INFO = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

-- Quick colour flash over a gui (white by default).
function Kit.flash(gui: GuiObject, color: Color3?, from: number?)
	local host = overlayHost(gui)
	if not host then
		return
	end
	local l, t, r, b = paddingOf(host)
	local flash = Instance.new("Frame")
	flash.Name = "ReactFlash"
	flash.BorderSizePixel = 0
	flash.BackgroundColor3 = color or Color3.new(1, 1, 1)
	flash.BackgroundTransparency = from or 0.7
	flash.Position = UDim2.fromOffset(-l, -t)
	flash.Size = UDim2.new(1, l + r, 1, t + b)
	flash.ZIndex = host.ZIndex + 4 -- ScreenGuis here use Global ZIndex: stay just above the host's content
	flash.Active = false
	local corner = Instance.new("UICorner")
	local hostCorner = host:FindFirstChildOfClass("UICorner")
	corner.CornerRadius = if hostCorner then hostCorner.CornerRadius else UDim.new(0, 12)
	corner.Parent = flash
	flash.Parent = host
	TweenService:Create(flash, FLASH_INFO, { BackgroundTransparency = 1 }):Play()
	Debris:AddItem(flash, FLASH_INFO.Time + 0.05)
end

-- Expanding ring from a screen point (the press point) or the centre.
function Kit.ripple(gui: GuiObject, point: Vector2?, color: Color3?)
	local host = overlayHost(gui)
	if not host then
		return
	end
	local scale = cumulativeScale(host)
	local size = host.AbsoluteSize / scale
	local at = size / 2
	if point then
		local rel = (point - host.AbsolutePosition) / scale
		-- Outside the box (e.g. inset mismatch): fall back to the centre.
		if rel.X >= -4 and rel.Y >= -4 and rel.X <= size.X + 4 and rel.Y <= size.Y + 4 then
			at = rel
		end
	end
	local l, t = paddingOf(host)
	local d = math.min(size.X, size.Y)
	local ring = Instance.new("Frame")
	ring.Name = "ReactRing"
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromOffset(at.X - l, at.Y - t)
	ring.Size = UDim2.fromOffset(d * 0.3, d * 0.3)
	ring.BackgroundColor3 = color or Color3.new(1, 1, 1)
	ring.BackgroundTransparency = 0.6
	ring.BorderSizePixel = 0
	ring.ZIndex = host.ZIndex + 5
	ring.Active = false
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = ring
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = color or Color3.new(1, 1, 1)
	stroke.Thickness = 3
	stroke.Transparency = 0.1
	stroke.Parent = ring
	ring.Parent = host
	TweenService:Create(ring, RING_INFO, { Size = UDim2.fromOffset(d * 1.6, d * 1.6), BackgroundTransparency = 1 }):Play()
	TweenService:Create(stroke, RING_INFO, { Transparency = 1 }):Play()
	Debris:AddItem(ring, RING_INFO.Time + 0.05)
end

local POP_INFO = TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

-- Quick scale "pop" for juicy feedback on anything: jumps to `from` (x the
-- gui's BaseScale) and springs back with overshoot.
function Kit.pop(gui: GuiObject, from: number?, duration: number?)
	scaleSet(gui, from or 0.85)
	scaleTo(gui, 1, if duration then TweenInfo.new(duration, Enum.EasingStyle.Back, Enum.EasingDirection.Out) else POP_INFO)
end

-- Shrinks a gui away (used by panel close); calls done when finished.
-- Leaves the multiplier at `to`: the next Kit.pop resets it.
function Kit.shrink(gui: GuiObject, to: number?, duration: number?, done: (() -> ())?)
	scaleTo(gui, to or 0.8, TweenInfo.new(duration or 0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.In))
	if done then
		task.delay(duration or 0.12, done)
	end
end

-- Snaps the reaction multiplier back to 1 (no animation).
function Kit.resetScale(gui: GuiObject)
	scaleSet(gui, 1)
end

local DENY_STEPS = { -7, 6, -4, 2, 0 }
local DENY_STEP = TweenInfo.new(0.045, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)

-- "Nope": head-shake wiggle, red flash, squash and the error sound.
function Kit.deny(gui: GuiObject)
	Sound.play("error")
	Kit.flash(gui, UITheme.Colors.Danger or Color3.fromRGB(255, 70, 70), 0.5)
	local parent = gui.Parent
	if not (parent and parent:FindFirstChildOfClass("UIListLayout")) then
		scaleSet(gui, 0.93)
		scaleTo(gui, 1, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out))
	end
	task.spawn(function()
		for _, degrees in DENY_STEPS do
			local tween = rotate(gui, degrees, DENY_STEP)
			tween.Completed:Wait()
			if tween.PlaybackState ~= Enum.PlaybackState.Completed then
				break -- a hover/press took over
			end
		end
	end)
end

-- Hover grows + tilts, press squashes (+ counter-tilt) with a soft tick,
-- release/activate springs back with overshoot, a click, a ring at the
-- press point and a flash. Gamepad selection counts as hover. Safe to call
-- twice; every tagged button (PrimaryButton etc.) and every Kit.button
-- gets it.
local HOVER_INFO = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local PRESS_INFO = TweenInfo.new(0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local RELEASE_INFO = TweenInfo.new(0.24, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local HOVER_TILT = -2
local PRESS_TILT = 1.5
local PRESS_SCALE = 0.9

local PRESS_INPUTS = {
	[Enum.UserInputType.MouseButton1] = true,
	[Enum.UserInputType.Touch] = true,
}
local PRESS_KEYS = {
	[Enum.KeyCode.ButtonA] = true,
	[Enum.KeyCode.Return] = true,
}

local function touchPreferred(): boolean
	local ok, result = pcall(function()
		return UserInputService.PreferredInput == Enum.PreferredInput.Touch
	end)
	return ok and result == true
end

-- A UIListLayout sizes cells from each child's *scaled* size, so scaling a
-- list child pushes its siblings around. Those buttons react with tilt,
-- dim/flash, ring and sound instead (UIGridLayout cells are fixed: fine).
local function inFlowLayout(button: GuiObject): boolean
	local parent = button.Parent
	return parent ~= nil and parent:FindFirstChildOfClass("UIListLayout") ~= nil
end

local function isPress(input: InputObject): boolean
	return PRESS_INPUTS[input.UserInputType] == true or PRESS_KEYS[input.KeyCode] == true
end

function Kit.juice(button: GuiButton, hoverScale: number?)
	if button:GetAttribute("Juiced") then
		return
	end
	button:SetAttribute("Juiced", true)
	local hover = hoverScale or 1.06
	local hovering = false
	local pressing = false
	local sawPress = false
	local pressPoint: Vector2? = nil

	local function off(): boolean
		return button:GetAttribute("NoJuice") == true
	end
	local function rest(): (number, number)
		if hovering then
			return hover, HOVER_TILT
		end
		return 1, 0
	end

	local function enter()
		if hovering or off() then
			return
		end
		hovering = true
		if pressing then
			return
		end
		if not inFlowLayout(button) then
			scaleTo(button, hover, HOVER_INFO)
		end
		tiltTo(button, HOVER_TILT, HOVER_INFO)
		Sound.play("hover")
	end
	local function leave()
		if not hovering and not pressing then
			return
		end
		hovering = false
		pressing = false
		if off() then
			return
		end
		if not inFlowLayout(button) then
			scaleTo(button, 1, HOVER_INFO)
		end
		tiltTo(button, 0, HOVER_INFO)
	end

	button.MouseEnter:Connect(function()
		-- Taps fire MouseEnter without a matching MouseLeave: no sticky hover on touch.
		if not touchPreferred() then
			enter()
		end
	end)
	button.MouseLeave:Connect(leave)
	button.SelectionGained:Connect(enter)
	button.SelectionLost:Connect(leave)

	button.InputBegan:Connect(function(input)
		if not isPress(input) or off() then
			return
		end
		pressing = true
		sawPress = true
		pressPoint = if PRESS_INPUTS[input.UserInputType] then Vector2.new(input.Position.X, input.Position.Y) else nil
		if inFlowLayout(button) then
			Kit.flash(button, Color3.new(0, 0, 0), 0.75) -- dim instead of squash
		else
			scaleTo(button, PRESS_SCALE, PRESS_INFO)
		end
		tiltTo(button, PRESS_TILT, PRESS_INFO)
		Sound.play("press")
	end)
	button.InputEnded:Connect(function(input)
		if not pressing or not isPress(input) then
			return
		end
		pressing = false
		if off() then
			return
		end
		local scale, tilt = rest()
		if not inFlowLayout(button) then
			scaleTo(button, scale, RELEASE_INFO)
		end
		tiltTo(button, tilt, RELEASE_INFO)
	end)

	button.Activated:Connect(function()
		if button:GetAttribute("Disabled") then
			sawPress, pressPoint = false, nil
			Kit.deny(button)
			return
		end
		if not button:GetAttribute("NoClickSound") then
			Sound.play("click")
		end
		if off() then
			return
		end
		pressing = false
		local scale, tilt = rest()
		if not inFlowLayout(button) then
			if not sawPress then
				scaleSet(button, PRESS_SCALE) -- gamepad/keyboard activate: no press seen
			end
			scaleTo(button, scale, RELEASE_INFO)
		end
		tiltTo(button, tilt, RELEASE_INFO)
		Kit.ripple(button, pressPoint)
		Kit.flash(button)
		sawPress, pressPoint = false, nil
	end)
end

--------------------------------------------------------------------------
-- 9-slice skins
--------------------------------------------------------------------------

local SKIN_NAME = "MogSkin"
local TEXT_NAME = "MogSkinText"

-- First matching tag wins.
local TAG_SKINS = {
	{ UITheme.Tags.DangerButton, "danger" },
	{ UITheme.Tags.TabButton, "tab" },
	{ UITheme.Tags.PrimaryButton, "primary" },
	{ UITheme.Tags.ToggleButton, "secondary" },
	{ UITheme.Tags.Panel, "panel" },
	{ UITheme.Tags.Card, "card" },
}

local BUTTON_TAGS = {
	[UITheme.Tags.DangerButton] = true,
	[UITheme.Tags.TabButton] = true,
	[UITheme.Tags.PrimaryButton] = true,
	[UITheme.Tags.ToggleButton] = true,
}

-- Text properties copied from a skinned text object onto the label drawn
-- above the art (the host's own text would render under its children).
local MIRRORED = {
	"Text",
	"TextColor3",
	"TextSize",
	"FontFace",
	"TextScaled",
	"TextWrapped",
	"TextXAlignment",
	"TextYAlignment",
	"RichText",
	"TextTruncate",
	"LineHeight",
}

type SkinState = {
	connections: { RBXScriptConnection },
	image: ImageLabel,
	backdrop: boolean, -- art drawn as a sibling (host has a layout) instead of a child
	originalTextTransparency: number?,
	disabledStrokes: { UIStroke },
	settingTransparency: boolean,
	variant: string?,
}

local states: { [Instance]: SkinState } = setmetatable({}, { __mode = "k" }) :: any

local function resolveVariant(gui: GuiObject): string?
	local attr = gui:GetAttribute("Skin")
	if attr == "none" then
		return nil
	end
	if type(attr) == "string" and attr ~= "" then
		return attr
	end
	for _, pair in TAG_SKINS do
		if CollectionService:HasTag(gui, pair[1]) then
			return pair[2]
		end
	end
	return nil
end

local function sliceScaleFor(gui: GuiObject, skin: Art.UISkin): number
	local slice = skin.slice
	if not slice then
		return 1
	end
	local size = gui.AbsoluteSize / cumulativeScale(gui)
	if size.X <= 0 or size.Y <= 0 then
		return skin.scale or 1
	end
	local left, top = slice.Min.X, slice.Min.Y
	local right, bottom = skin.size.X - slice.Max.X, skin.size.Y - slice.Max.Y
	local scale = skin.scale or 1
	if skin.fit == "height" then
		scale = size.Y / skin.size.Y
	end
	-- Never let the border slices overflow the element.
	local maxX = size.X * 0.98 / math.max(1, left + right)
	local maxY = size.Y * 0.98 / math.max(1, top + bottom)
	return math.max(0.02, math.min(scale, maxX, maxY))
end


-- Child mode: cover the whole box, ignoring the host's UIPadding.
-- Backdrop mode: copy the host's placement onto the sibling image.
local function layoutSkin(gui: GuiObject, state: SkinState)
	local image = state.image
	if state.backdrop then
		image.AnchorPoint = gui.AnchorPoint
		image.Position = gui.Position
		image.Size = gui.Size
		image.Rotation = gui.Rotation
		image.Visible = gui.Visible
		image.ZIndex = gui.ZIndex - 1
		image.LayoutOrder = gui.LayoutOrder
		return
	end
	local padding = gui:FindFirstChildOfClass("UIPadding")
	local l, r, t, b = 0, 0, 0, 0
	if padding then
		l, r = padding.PaddingLeft.Offset, padding.PaddingRight.Offset
		t, b = padding.PaddingTop.Offset, padding.PaddingBottom.Offset
	end
	image.Position = UDim2.fromOffset(-l, -t)
	image.Size = UDim2.new(1, l + r, 1, t + b)
end

local refresh: (gui: GuiObject) -> ()

-- Text drawn over glossy art needs to be light: dark caller colors (e.g. an
-- unselected tab's slate text) are lifted toward white, keeping their hue.
local function readable(color: Color3): Color3
	local luminance = 0.299 * color.R + 0.587 * color.G + 0.114 * color.B
	if luminance < 0.55 then
		return color:Lerp(Color3.new(1, 1, 1), 0.85)
	end
	return color
end

local function mirrorProp(gui: GuiObject, label: TextLabel, prop: string)
	local ok, value = pcall(function()
		return (gui :: any)[prop]
	end)
	if ok then
		if prop == "TextColor3" then
			value = readable(value)
		end
		pcall(function()
			(label :: any)[prop] = value
		end)
	end
end

local function syncText(gui: GuiObject, label: TextLabel)
	for _, prop in MIRRORED do
		mirrorProp(gui, label, prop)
	end
end

local function unskin(gui: GuiObject)
	local state = states[gui]
	if not state then
		return
	end
	states[gui] = nil
	for _, connection in state.connections do
		connection:Disconnect()
	end
	state.image:Destroy()
	local text = gui:FindFirstChild(TEXT_NAME)
	if text then
		text:Destroy()
	end
	if state.originalTextTransparency ~= nil then
		(gui :: any).TextTransparency = state.originalTextTransparency
	end
	for _, stroke in state.disabledStrokes do
		stroke.Enabled = true
	end
	CollectionService:RemoveTag(gui, UITheme.Tags.Skinned)
	-- Let the stylesheet's flat background come back.
	gui:ResetPropertyToDefault("BackgroundTransparency")
end

-- Code that dims a skinned element by raising BackgroundTransparency
-- (claimed rewards, a disabled button) dims the art instead.
local function dimFor(value: number): number
	return if value <= 0.15 then 0 else math.min(value, 0.9) * 0.85
end

local function onBackgroundTransparency(gui: GuiObject, state: SkinState)
	if state.settingTransparency then
		return
	end
	local value = gui.BackgroundTransparency
	if value >= 0.999 then
		return
	end
	state.image.ImageTransparency = dimFor(value)
	state.settingTransparency = true
	gui.BackgroundTransparency = 1
	state.settingTransparency = false
end

-- Flat-style border strokes would draw a square-ish line over the art's
-- own outline; switch them off while skinned (KeepStroke attribute opts out).
local function maybeDisableStroke(gui: GuiObject, state: SkinState, child: Instance)
	if gui:GetAttribute("KeepStroke") then
		return
	end
	if child:IsA("UIStroke") and child.ApplyStrokeMode == Enum.ApplyStrokeMode.Border and child.Enabled then
		child.Enabled = false
		table.insert(state.disabledStrokes, child)
	end
end

local function attachText(gui: GuiObject, state: SkinState)
	local host = gui :: any
	-- Re-skinning (variant change) must not stack a second mirror label or
	-- record the already-hidden transparency as the original.
	local existing = gui:FindFirstChild(TEXT_NAME)
	if existing then
		existing:Destroy()
		if state.originalTextTransparency == nil then
			state.originalTextTransparency = 0
		end
	else
		state.originalTextTransparency = host.TextTransparency
	end
	local label = Instance.new("TextLabel")
	label.Name = TEXT_NAME
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.ZIndex = 1
	label.Active = false
	label.TextTransparency = state.originalTextTransparency or 0
	local outline = Instance.new("UIStroke")
	outline.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	outline.Color = UITheme.Colors.Outline or Color3.fromRGB(20, 12, 30)
	outline.Thickness = 2
	outline.Parent = label
	syncText(gui, label)
	label.Parent = gui
	host.TextTransparency = 1
	for _, prop in MIRRORED do
		local ok, signal = pcall(function()
			return gui:GetPropertyChangedSignal(prop)
		end)
		if ok then
			table.insert(state.connections, signal:Connect(function()
				mirrorProp(gui, label, prop)
			end))
		end
	end
	-- Style rules (font, color) land once the object joins a styled tree;
	-- re-copy then so the mirror matches.
	local function resync()
		task.defer(function()
			if label.Parent then
				syncText(gui, label)
			end
		end)
	end
	table.insert(state.connections, gui.AncestryChanged:Connect(resync))
	resync()
end

local function createSkin(gui: GuiObject, backdrop: boolean): SkinState
	local image = Instance.new("ImageLabel")
	image.Name = SKIN_NAME
	image.BackgroundTransparency = 1
	image.BorderSizePixel = 0
	image.ZIndex = 0 -- under every sibling (content defaults to 1+)
	image.Active = false

	local state: SkinState = {
		connections = {},
		image = image,
		backdrop = backdrop,
		disabledStrokes = {},
		settingTransparency = false,
		variant = nil,
	}
	states[gui] = state
	local connections = state.connections

	-- Dim state from whatever the element had when it was skinned.
	local startTransparency = gui.BackgroundTransparency
	if startTransparency > 0.3 and startTransparency < 0.999 then
		image.ImageTransparency = dimFor(startTransparency)
	end
	state.settingTransparency = true
	gui.BackgroundTransparency = 1
	state.settingTransparency = false

	if backdrop then
		image.Name = SKIN_NAME .. "_" .. gui.Name
		image.Parent = gui.Parent
		for _, prop in { "AnchorPoint", "Position", "Size", "Rotation", "Visible", "ZIndex", "LayoutOrder" } do
			table.insert(connections, gui:GetPropertyChangedSignal(prop):Connect(function()
				layoutSkin(gui, state)
			end))
		end
		table.insert(connections, gui.AncestryChanged:Connect(function()
			if image.Parent ~= gui.Parent then
				image.Parent = gui.Parent
			end
		end))
		table.insert(connections, gui.Destroying:Connect(function()
			image:Destroy()
		end))
	else
		image.Parent = gui
		table.insert(connections, gui.ChildAdded:Connect(function(child)
			if child:IsA("UIGridStyleLayout") then
				refresh(gui) -- switch to backdrop mode
			elseif child:IsA("UIPadding") then
				layoutSkin(gui, state)
			end
		end))
	end
	layoutSkin(gui, state)

	table.insert(connections, gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		local current = state.variant and Art.ui(state.variant)
		if current and current.slice then
			image.SliceScale = sliceScaleFor(gui, current)
		end
	end))
	table.insert(connections, gui:GetPropertyChangedSignal("BackgroundTransparency"):Connect(function()
		onBackgroundTransparency(gui, state)
	end))
	for _, child in gui:GetChildren() do
		maybeDisableStroke(gui, state, child)
	end
	table.insert(connections, gui.ChildAdded:Connect(function(child)
		maybeDisableStroke(gui, state, child)
	end))

	if not backdrop and TEXT_CLASSES[gui.ClassName] and not gui:IsA("TextBox") then
		attachText(gui, state)
	end

	CollectionService:AddTag(gui, UITheme.Tags.Skinned)
	return state
end

refresh = function(gui: GuiObject)
	if not gui:IsA("GuiObject") or gui:IsA("ScrollingFrame") then
		return
	end
	local variant = resolveVariant(gui)
	local skin = variant and Art.ui(variant)
	local backdrop = hasLayout(gui)
	-- A backdrop needs a parent without its own layout, or the art would
	-- become a layout cell.
	if backdrop and (not gui.Parent or hasLayout(gui.Parent)) then
		skin = nil
	end
	local state = states[gui]
	if state and (not skin or state.backdrop ~= backdrop) then
		unskin(gui)
		state = nil
	end
	if not variant or not skin then
		return
	end
	if not state then
		state = createSkin(gui, backdrop)
	end
	assert(state)
	state.variant = variant
	local image = state.image
	image.Image = skin.image
	if skin.slice then
		image.ScaleType = Enum.ScaleType.Slice
		image.SliceCenter = skin.slice
		image.SliceScale = sliceScaleFor(gui, skin)
	else
		image.ScaleType = Enum.ScaleType.Stretch
	end
end

-- Re-skin when the Skin attribute changes after the first pass (tag
-- signals can fire before a call site sets the attribute).
local watched: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local function watchAttribute(gui: GuiObject)
	if watched[gui] then
		return
	end
	watched[gui] = true
	gui:GetAttributeChangedSignal("Skin"):Connect(function()
		refresh(gui)
	end)
end

-- Explicitly skin anything (a toast, a stat plate...) with a kit piece, or
-- pass "none" to strip it. Returns true when art is actually drawn, so the
-- caller can add a flat fallback otherwise.
function Kit.skin(gui: GuiObject, variant: string): boolean
	watchAttribute(gui)
	if gui:GetAttribute("Skin") == variant then
		refresh(gui)
	else
		gui:SetAttribute("Skin", variant) -- fires the watcher (refresh)
		refresh(gui) -- and refresh now in case signals are deferred
	end
	return states[gui] ~= nil
end

function Kit.hasSkin(variant: string): boolean
	return Art.ui(variant) ~= nil
end

-- Swap a button's look ("PrimaryButton" -> "DangerButton", etc.) by tag.
function Kit.setVariant(button: GuiObject, tag: string)
	UITheme.tag(button, tag)
	for buttonTag in BUTTON_TAGS do
		if buttonTag ~= tag and CollectionService:HasTag(button, buttonTag) then
			CollectionService:RemoveTag(button, buttonTag)
		end
	end
	refresh(button)
end

local function onTagged(instance: Instance, tag: string)
	if not instance:IsA("GuiObject") then
		return
	end
	if BUTTON_TAGS[tag] and instance:IsA("GuiButton") then
		Kit.juice(instance)
	end
	watchAttribute(instance)
	refresh(instance)
end

for _, pair in TAG_SKINS do
	local tag = pair[1]
	CollectionService:GetInstanceAddedSignal(tag):Connect(function(instance)
		onTagged(instance, tag)
	end)
	CollectionService:GetInstanceRemovedSignal(tag):Connect(function(instance)
		if instance:IsA("GuiObject") then
			refresh(instance)
		end
	end)
	for _, instance in CollectionService:GetTagged(tag) do
		task.spawn(onTagged, instance, tag)
	end
end

--------------------------------------------------------------------------

local TEXT_ONLY = {
	Text = true, TextSize = true, TextScaled = true, TextColor3 = true, Font = true,
	TextStrokeTransparency = true, TextStrokeColor3 = true, TextWrapped = true,
	TextXAlignment = true, TextYAlignment = true,
}

-- An image when one is available, otherwise a text/emoji label with the
-- same layout. Lets art drop in later without touching call sites.
function Kit.icon(props: { [string]: any }, image: string?, fallbackText: string): GuiObject
	if image then
		local imageProps = {}
		for key, value in props do
			if not TEXT_ONLY[key] then
				imageProps[key] = value
			end
		end
		imageProps.BackgroundTransparency = 1
		imageProps.Image = image
		imageProps.ScaleType = Enum.ScaleType.Fit
		return Kit.new("ImageLabel", imageProps)
	end
	props.Text = fallbackText
	return Kit.label(props)
end

-- Horizontal progress bar; returns the bar and a setter taking 0..1.
-- With art: a dark pill track with a glossy fill tinted `color`.
function Kit.progressBar(props: { [string]: any }, color: Color3): (Frame, (number) -> ())
	props.BackgroundColor3 = UITheme.Colors.BackgroundLight
	props.BorderSizePixel = 0
	local bar = Kit.new("Frame", props)
	local fillArt = Art.ui("barFill")
	local skinned = Kit.skin(bar, "barFrame")

	local fill: GuiObject
	if skinned and fillArt then
		-- Inset so the fill sits inside the track's outline.
		local inner = Kit.new("Frame", {
			Name = "Inner",
			Size = UDim2.new(1, -6, 0.64, 0),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			BackgroundTransparency = 1,
			ZIndex = 1,
			Parent = bar,
		})
		local fillImage = Kit.new("ImageLabel", {
			Name = "Fill",
			Size = UDim2.fromScale(0, 1),
			BackgroundTransparency = 1,
			Image = fillArt.image,
			ImageColor3 = color,
			ScaleType = fillArt.slice and Enum.ScaleType.Slice or Enum.ScaleType.Stretch,
			ZIndex = 1,
			Parent = inner,
		})
		if fillArt.slice then
			fillImage.SliceCenter = fillArt.slice
			local function fit()
				local height = inner.AbsoluteSize.Y / cumulativeScale(inner)
				if height > 0 then
					fillImage.SliceScale = math.max(0.02, height / fillArt.size.Y)
				end
			end
			inner:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
			fit()
		end
		fill = fillImage
	else
		Kit.corner(bar, 6)
		Kit.stroke(bar, UITheme.Colors.Outline, 2)
		local fillFrame = Kit.new("Frame", {
			Size = UDim2.fromScale(0, 1),
			BackgroundColor3 = color,
			BorderSizePixel = 0,
			Parent = bar,
		})
		Kit.corner(fillFrame, 6)
		Kit.new("UIGradient", {
			Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(200, 200, 200)),
			Rotation = 90,
			Parent = fillFrame,
		})
		fill = fillFrame
	end

	local function set(fraction: number)
		fraction = math.clamp(fraction, 0, 1)
		-- Hide a near-empty fill rather than squash its rounded ends.
		fill.Visible = fraction > 0.02
		TweenService:Create(fill, TweenInfo.new(0.25), { Size = UDim2.fromScale(fraction, 1) }):Play()
	end
	return bar, set
end

-- Little red "!" bubble for buttons with something to claim.
function Kit.badge(parent: GuiObject): TextLabel
	local badge = Kit.label({
		Name = "Badge",
		Size = UDim2.fromOffset(26, 26),
		Position = UDim2.new(1, -16, 0, -10),
		BackgroundTransparency = 0,
		BackgroundColor3 = UITheme.Colors.Danger,
		Text = "!",
		TextSize = 18,
		Visible = false,
		ZIndex = parent.ZIndex + 5,
		Parent = parent,
	})
	Kit.corner(badge, 13)
	Kit.stroke(badge, UITheme.Colors.Outline, 2.5)
	return badge
end

-- A row of tabs: the selected one is gold (TabButton), the rest violet.
-- Returns a select(index) function. onSelect(index) fires on clicks and on
-- the initial selection.
function Kit.tabs(parent: Instance, names: { string }, size: Vector2, onSelect: (number) -> ()): (number) -> ()
	local buttons = {}
	local current = 0
	local function select(index: number, clicked: boolean?)
		for i, button in buttons do
			Kit.setVariant(button, if i == index then UITheme.Tags.TabButton else UITheme.Tags.ToggleButton)
		end
		local button = buttons[index]
		if clicked and index ~= current and button then
			Sound.play("tab")
			if inFlowLayout(button) then
				Kit.ripple(button) -- tab rows are lists: no scale, it would shove the row
			else
				Kit.pop(button, 0.85, 0.22)
			end
		end
		current = index
		onSelect(index)
	end
	for index, name in names do
		buttons[index] = Kit.button({
			Size = UDim2.fromOffset(size.X, size.Y),
			Text = name,
			TextSize = 17,
			LayoutOrder = index,
			Parent = parent,
		}, UITheme.Tags.ToggleButton, function()
			select(index, true)
		end)
		buttons[index]:SetAttribute("NoClickSound", true) -- the tab swipe plays instead
	end
	select(1)
	return select
end

return Kit
