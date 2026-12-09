-- Small builders so every panel is assembled the same way. Colors/fonts
-- come from UITheme's StyleSheet via tags; Kit only sets layout.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)
local Sound = require(script.Parent.Parent.Sound)

local Kit = {}

-- Instance.new + properties + optional tag, in one call.
function Kit.new(className: string, props: { [string]: any }, tag: string?): any
	local instance = Instance.new(className)
	local parent = props.Parent
	for key, value in props do
		if key ~= "Parent" then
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
		props.Font = props.Font or Enum.Font.GothamBold
		props.TextColor3 = props.TextColor3 or UITheme.Colors.TextPrimary
	end
	return Kit.new("TextLabel", props, tag)
end

function Kit.button(props: { [string]: any }, tag: string?, onClick: (() -> ())?): TextButton
	local button = Kit.new("TextButton", props, tag or UITheme.Tags.PrimaryButton)
	if onClick then
		button.Activated:Connect(function()
			Sound.play("click")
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

function Kit.clear(container: Instance)
	for _, child in container:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

-- Quick scale "pop" for juicy feedback on anything.
function Kit.pop(gui: GuiObject, from: number?)
	local scale = gui:FindFirstChildOfClass("UIScale") or Kit.new("UIScale", { Parent = gui })
	local base = gui:GetAttribute("BaseScale") or 1
	scale.Scale = (from or 0.85) * base
	TweenService:Create(scale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = base }):Play()
end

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
function Kit.progressBar(props: { [string]: any }, color: Color3): (Frame, (number) -> ())
	props.BackgroundColor3 = UITheme.Colors.BackgroundLight
	props.BorderSizePixel = 0
	local bar = Kit.new("Frame", props)
	Kit.corner(bar, 6)
	local fill = Kit.new("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Parent = bar,
	})
	Kit.corner(fill, 6)
	Kit.new("UIGradient", {
		Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(200, 200, 200)),
		Rotation = 90,
		Parent = fill,
	})
	local function set(fraction: number)
		TweenService:Create(fill, TweenInfo.new(0.25), { Size = UDim2.fromScale(math.clamp(fraction, 0, 1), 1) }):Play()
	end
	return bar, set
end

-- Little red "!" bubble for buttons with something to claim.
function Kit.badge(parent: GuiObject): TextLabel
	local badge = Kit.label({
		Name = "Badge",
		Size = UDim2.fromOffset(22, 22),
		Position = UDim2.new(1, -14, 0, -8),
		BackgroundTransparency = 0,
		BackgroundColor3 = UITheme.Colors.Danger,
		Text = "!",
		TextSize = 14,
		Visible = false,
		ZIndex = parent.ZIndex + 5,
		Parent = parent,
	})
	Kit.corner(badge, 11)
	return badge
end

return Kit
