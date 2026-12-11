-- Left-side column of big square menu buttons (simulator style), each
-- toggling one centered panel. Buttons can show a "!" badge when there's
-- something to do (claimable rewards, Ascend ready).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Kit)
local Panels = require(script.Parent.Panels)
local Art = require(script.Parent.Art)

local Menu = {}

local badges: { [string]: TextLabel } = {}

-- entries: { { panel = "Capsules", icon = "💊", label = "Capsules", color = Color3 } }
-- An entry may instead give { name = "X", onClick = fn } for a tile that
-- does something other than open a panel (e.g. the Hide/Menu toggle).
-- Uses the uploaded menu art for that panel when it exists (Art.get("menu", panel)).
function Menu.init(screenGui: ScreenGui, entries)
	-- Size/position/scale/column count are set by Layout (1 column on tall
	-- screens, a 2-3 column grid on phones); these are the 1080p defaults.
	local column = Kit.new("Frame", {
		Name = "Menu",
		Size = UDim2.fromOffset(84, #entries * 92),
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 14, 0.5, 0),
		BackgroundTransparency = 1,
		Parent = screenGui,
	})
	Kit.new("UIGridLayout", {
		CellSize = UDim2.fromOffset(82, 82),
		CellPadding = UDim2.fromOffset(10, 10),
		FillDirection = Enum.FillDirection.Horizontal,
		FillDirectionMaxCells = 1,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = column,
	})

	for order, entry in entries do
		local button = Kit.button({
			Name = entry.panel or entry.name,
			Size = UDim2.fromOffset(82, 82),
			LayoutOrder = order,
			Text = "",
			Parent = column,
		}, UITheme.Tags.ToggleButton, function()
			if entry.onClick then
				entry.onClick()
			else
				Panels.toggle(entry.panel)
			end
		end)
		-- Glossy magenta tile art; flat fallback keeps the colored outline.
		if not Kit.skin(button, "sideButton") then
			Kit.stroke(button, entry.color, 2.5, 0.1)
		end
		-- Uploaded menu art first, else the emoji's sticker, else the emoji.
		local art = (entry.panel and Art.get("menu", entry.panel)) or Art.emoji(entry.icon)
		local icon = Kit.icon({
			Size = UDim2.fromOffset(58, 58),
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, -4),
			TextSize = 34,
			TextColor3 = entry.color,
			Font = UITheme.Fonts.Display,
			ZIndex = 2,
			Parent = button,
		}, art, entry.icon)
		if not art then
			Kit.textStroke(icon, 2.5)
		end
		local caption = Kit.label({
			Name = "Caption",
			TextScaled = true, -- long labels shrink instead of spilling (Layout sets the max)
			Size = UDim2.new(1, 8, 0, 22),
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -3),
			Text = entry.label,
			TextSize = 16,
			Font = UITheme.Fonts.Display,
			ZIndex = 3,
			Parent = button,
		})
		Kit.new("UITextSizeConstraint", { MaxTextSize = 16, MinTextSize = 8, Parent = caption })
		Kit.textStroke(caption, 2.5)
		if entry.panel then
			badges[entry.panel] = Kit.badge(button)
		end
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
