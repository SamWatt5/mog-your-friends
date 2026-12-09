-- Left-side column of big square menu buttons (simulator style), each
-- toggling one centered panel. Buttons can show a "!" badge when there's
-- something to do (claimable rewards, Ascend ready).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Kit)
local Panels = require(script.Parent.Panels)

local Menu = {}

local badges: { [string]: TextLabel } = {}

-- entries: { { panel = "Capsules", icon = "💊", image = "rbxassetid://…"?, label = "Capsules", color = Color3 } }
-- image (when set) replaces the emoji icon.
function Menu.init(screenGui: ScreenGui, entries)
	local column = Kit.new("Frame", {
		Name = "Menu",
		Size = UDim2.fromOffset(84, #entries * 92),
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 14, 0.5, 0),
		BackgroundTransparency = 1,
		Parent = screenGui,
	})
	Kit.list(column, 10)

	for order, entry in entries do
		local button = Kit.button({
			Name = entry.panel,
			Size = UDim2.fromOffset(82, 82),
			LayoutOrder = order,
			Text = "",
			Parent = column,
		}, UITheme.Tags.ToggleButton, function()
			Panels.toggle(entry.panel)
		end)
		Kit.stroke(button, entry.color, 2, 0.15)
		if entry.image then
			Kit.new("ImageLabel", {
				Size = UDim2.fromOffset(52, 52),
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.new(0.5, 0, 0, 2),
				BackgroundTransparency = 1,
				Image = entry.image,
				ScaleType = Enum.ScaleType.Fit,
				Parent = button,
			})
		else
			Kit.label({
				Size = UDim2.new(1, 0, 0, 44),
				Position = UDim2.fromOffset(0, 6),
				Text = entry.icon,
				TextSize = 32,
				TextColor3 = entry.color,
				Font = Enum.Font.GothamBlack,
				Parent = button,
			})
		end
		Kit.label({
			Size = UDim2.new(1, 0, 0, 20),
			Position = UDim2.new(0, 0, 1, -26),
			Text = entry.label,
			TextSize = 13,
			Font = Enum.Font.GothamBlack,
			Parent = button,
		})
		badges[entry.panel] = Kit.badge(button)
	end
end

-- Shows/hides a bouncing "!" on a menu button.
function Menu.setBadge(panel: string, on: boolean)
	local badge = badges[panel]
	if not badge then
		return
	end
	badge.Visible = on
	if on then
		local bounce = TweenService:Create(
			badge,
			TweenInfo.new(0.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
			{ Position = badge.Position - UDim2.fromOffset(0, 5) }
		)
		bounce:Play()
		badge:SetAttribute("Bouncing", true)
	end
end

return Menu
