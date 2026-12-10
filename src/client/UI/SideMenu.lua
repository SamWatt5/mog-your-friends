-- Right-side column of big square buttons (simulator style), mirroring the
-- left Menu: Spin / Gifts / Codes / Passes. Same art (sideButton tile, menu
-- icons from ImageAssets.menu, else the emoji sticker, else the emoji) and the same
-- bouncing "!" badge when something is claimable.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Kit)
local Panels = require(script.Parent.Panels)
local Art = require(script.Parent.Art)
local SpinPanel = require(script.Parent.SpinPanel)
local PlaytimePanel = require(script.Parent.PlaytimePanel)
local CodesPanel = require(script.Parent.CodesPanel)
local PassesPanel = require(script.Parent.PassesPanel)

local SideMenu = {}

SideMenu.WIDTH = 110 -- reserve this much on the right edge (same as the left Menu)

local BUTTON = 82
local GAP = 10

local badges: { [string]: TextLabel } = {}
local bounces: { [string]: Tween } = {}

local ENTRIES = {
	{ panel = SpinPanel.NAME, icon = "🎡", label = "Spin", color = UITheme.Colors.Magenta },
	{ panel = PlaytimePanel.NAME, icon = "🎁", label = "Gifts", color = UITheme.Colors.Success },
	{ panel = CodesPanel.NAME, icon = "🎟️", label = "Codes", color = UITheme.Colors.Violet },
	{ panel = PassesPanel.NAME, icon = "🎫", label = "Passes", color = UITheme.Colors.Gold },
}

-- Shows/hides a bouncing "!" on a side button.
function SideMenu.setBadge(panel: string, on: boolean)
	local badge = badges[panel]
	if not badge then
		return
	end
	badge.Visible = on
	local bounce = bounces[panel]
	if on and not bounce then
		local base = badge.Position
		bounce = TweenService:Create(
			badge,
			TweenInfo.new(0.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
			{ Position = base - UDim2.fromOffset(0, 5) }
		)
		bounces[panel] = bounce
		bounce:Play()
	elseif not on and bounce then
		bounce:Cancel()
		bounces[panel] = nil
		badge.Position = UDim2.new(1, -16, 0, -10)
	end
end

function SideMenu.init(screenGui: ScreenGui)
	local column = Kit.new("Frame", {
		Name = "SideMenu",
		Size = UDim2.fromOffset(BUTTON + 2, #ENTRIES * (BUTTON + GAP)),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		BackgroundTransparency = 1,
		Parent = screenGui,
	})
	-- Layout sets size/position/scale/columns for the current screen.
	Kit.new("UIGridLayout", {
		CellSize = UDim2.fromOffset(BUTTON, BUTTON),
		CellPadding = UDim2.fromOffset(GAP, GAP),
		FillDirection = Enum.FillDirection.Horizontal,
		FillDirectionMaxCells = 1,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = column,
	})

	for order, entry in ENTRIES do
		local button = Kit.button({
			Name = entry.panel,
			Size = UDim2.fromOffset(BUTTON, BUTTON),
			LayoutOrder = order,
			Text = "",
			Parent = column,
		}, UITheme.Tags.ToggleButton, function()
			Panels.toggle(entry.panel)
		end)
		if not Kit.skin(button, "sideButton") then
			Kit.stroke(button, entry.color, 2.5, 0.1)
		end
		-- Uploaded menu art first, else the emoji's sticker, else the emoji.
		local art = Art.get("menu", entry.panel) or Art.emoji(entry.icon)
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
			TextScaled = true, -- Layout sets the max size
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
		badges[entry.panel] = Kit.badge(button)
		-- The wheel icon idles with a slow rock to draw the eye (a full spin
		-- would turn the ferris wheel sticker upside down).
		if entry.panel == SpinPanel.NAME then
			icon.Rotation = -10
			TweenService:Create(icon, TweenInfo.new(1.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Rotation = 10 }):Play()
		end
	end

	SpinPanel.onClaimableChanged(function(on)
		SideMenu.setBadge(SpinPanel.NAME, on)
	end)
	PlaytimePanel.onClaimableChanged(function(on)
		SideMenu.setBadge(PlaytimePanel.NAME, on)
	end)
end

return SideMenu
