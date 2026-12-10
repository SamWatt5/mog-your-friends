-- Centralizes UI colors/fonts/corners/hover behavior into one StyleSheet
-- (Roblox's CSS-like styling engine) so every panel looks consistent
-- without each file hardcoding its own BackgroundColor3/Font/TextSize.
-- See https://create.roblox.com/docs/ui/styling.md
--
-- Opt in with CollectionService tags (UITheme.Tags.*) instead of setting
-- style properties directly. A property set on an instance always wins
-- over a style rule, so anything a panel still hardcodes on purpose (a
-- rarity color, a cooldown-state button color, an offer-row highlight)
-- keeps working exactly as before -- the theme only fills in what a
-- panel doesn't set itself.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = {}

-- Raw colors for code that can't express itself as a style rule (particle
-- colors, an accent strip drawn as a plain Frame, etc). Same values as the
-- StyleSheet's own attributes below -- kept in sync by hand since one is a
-- StyleSheet attribute and the other a Lua constant.
UITheme.Colors = {
	Background = Color3.fromHex("17141F"),
	BackgroundLight = Color3.fromHex("221E30"),
	Card = Color3.fromHex("271F38"),
	Violet = Color3.fromHex("9B5CFF"),
	Magenta = Color3.fromHex("FF4DE1"),
	Gold = Color3.fromHex("FFD75E"),
	Danger = Color3.fromHex("FF5C68"),
	DangerDim = Color3.fromHex("7A2C36"),
	Success = Color3.fromHex("3FD17E"),
	TextPrimary = Color3.fromHex("F5F3FA"),
	TextSecondary = Color3.fromHex("A79FC0"),
	Outline = Color3.fromHex("0B0812"), -- thick dark outline on text/frames (simulator look)
}

-- One chunky rounded display font everywhere (Kit remaps any Gotham font
-- passed to Kit.new/Kit.label onto these, so old call sites follow along).
UITheme.Fonts = {
	Display = Enum.Font.FredokaOne,
	Body = Enum.Font.FredokaOne,
}

UITheme.Tags = {
	Panel = "UIPanel", -- dark rounded card background (every panel/menu frame)
	Card = "UICard", -- subtle-contrast row background inside a scrolling list
	Title = "UITitle", -- panel heading ("Shop", "Top Moggers", ...)
	SectionLabel = "UISectionLabel", -- gold all-caps-ish sub-heading inside a panel
	SubtleLabel = "UISubtleLabel", -- secondary/greyed-out text
	PrimaryButton = "UIPrimaryButton", -- the panel's main call-to-action
	DangerButton = "UIDangerButton", -- decline/cancel
	ToggleButton = "UIToggleButton", -- outlined buttons that show/hide a panel
	TabButton = "UITabButton", -- the selected tab in a tab strip (gold)
	Skinned = "UISkinned", -- added by Kit when a 9-slice ForgeGUI skin is drawn behind the instance
}

local HOVER_TRANSITION = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local PRESS_TRANSITION = TweenInfo.new(0.06, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

-- Bump when the rules change so a stale sheet left in ReplicatedStorage
-- (e.g. saved into the place from a Studio session) isn't reused.
local SHEET_VERSION = 2

local function buildSheet(): StyleSheet
	local sheet = Instance.new("StyleSheet")
	sheet.Name = "MogDesignSheet"
	sheet:SetAttribute("SheetVersion", SHEET_VERSION)

	for name, color in UITheme.Colors do
		sheet:SetAttribute(name, color)
	end
	sheet:SetAttribute("PanelCorner", UDim.new(0, 16))
	sheet:SetAttribute("ButtonCorner", UDim.new(0, 12))
	sheet:SetAttribute("CardCorner", UDim.new(0, 10))
	sheet:SetAttribute("DisplayFont", UITheme.Fonts.Display)
	sheet:SetAttribute("BodyFont", UITheme.Fonts.Body)

	-- Explicit priorities, since several rules can match one button at once
	-- (the base "TextButton" rule, a tag variant, and either one's :Hover)
	-- and equal-priority ties aren't something to rely on: each layer here
	-- must beat the one before it.
	local PRIORITY_BASE = 0
	local PRIORITY_VARIANT = 10
	local PRIORITY_STATE = 20
	local PRIORITY_VARIANT_STATE = 30
	local PRIORITY_SKIN = 100

	local function rule(
		selector: string,
		props: { [string]: any },
		transitions: { [string]: TweenInfo }?,
		priority: number?
	)
		local r = Instance.new("StyleRule")
		r.Selector = selector
		r.Priority = priority or PRIORITY_BASE
		r:SetProperties(props)
		if transitions then
			r:SetPropertyTransitions(transitions)
		end
		r.Parent = sheet
		return r
	end

	-- Panels (task list, gacha, inventory, leaderboard, shop, trading, HUD, menus)
	rule("." .. UITheme.Tags.Panel, {
		BackgroundColor3 = "$Background",
		BackgroundTransparency = 0.04,
		BorderSizePixel = 0,
	})
	rule("." .. UITheme.Tags.Panel .. "::UICorner", { CornerRadius = "$PanelCorner" })
	rule("." .. UITheme.Tags.Panel .. "::UIStroke", {
		Color = "$Violet",
		Transparency = 0,
		Thickness = 3,
	})

	-- Card rows inside scrolling lists
	rule("." .. UITheme.Tags.Card, {
		BackgroundColor3 = "$Card",
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
	})
	rule("." .. UITheme.Tags.Card .. "::UICorner", { CornerRadius = "$CardCorner" })
	rule("." .. UITheme.Tags.Card .. "::UIStroke", {
		Color = "$Outline",
		Transparency = 0.2,
		Thickness = 2,
	})

	-- Chunky dark outline on all text (Contextual stroke on a text object
	-- outlines the glyphs), the signature look of top simulators.
	rule("TextLabel::UIStroke", {
		Color = "$Outline",
		Thickness = 1.5,
		Transparency = 0.1,
	})
	rule("TextLabel", { Font = "$BodyFont" })

	-- Text roles
	rule("." .. UITheme.Tags.Title, {
		Font = "$DisplayFont",
		TextSize = 22,
		TextColor3 = "$TextPrimary",
	})
	rule("." .. UITheme.Tags.SectionLabel, {
		Font = "$DisplayFont",
		TextSize = 15,
		TextColor3 = "$Gold",
	})
	rule("." .. UITheme.Tags.SubtleLabel, {
		Font = "$BodyFont",
		TextColor3 = "$TextSecondary",
	})

	-- Buttons: base look for every TextButton, then tag variants on top.
	-- AutoButtonColor is turned off because :Hover/:Press below replace it.
	rule("TextButton", {
		Font = "$DisplayFont",
		BackgroundColor3 = "$BackgroundLight",
		TextColor3 = "$TextPrimary",
		AutoButtonColor = false,
		BorderSizePixel = 0,
	})
	rule("TextButton::UICorner", { CornerRadius = "$ButtonCorner" })
	rule("TextButton::UIStroke", {
		Color = "$Outline",
		Thickness = 2,
		Transparency = 0,
	})
	rule(
		"TextButton:Hover",
		{ BackgroundColor3 = "$Violet" },
		{ BackgroundColor3 = HOVER_TRANSITION },
		PRIORITY_STATE
	)
	rule(
		"TextButton:Press",
		{ BackgroundColor3 = "$Magenta" },
		{ BackgroundColor3 = PRESS_TRANSITION },
		PRIORITY_STATE
	)

	rule("." .. UITheme.Tags.PrimaryButton, { BackgroundColor3 = "$Violet" }, nil, PRIORITY_VARIANT)
	rule(
		"." .. UITheme.Tags.PrimaryButton .. ":Hover",
		{ BackgroundColor3 = "$Magenta" },
		{ BackgroundColor3 = HOVER_TRANSITION },
		PRIORITY_VARIANT_STATE
	)

	rule("." .. UITheme.Tags.DangerButton, { BackgroundColor3 = "$DangerDim" }, nil, PRIORITY_VARIANT)
	rule(
		"." .. UITheme.Tags.DangerButton .. ":Hover",
		{ BackgroundColor3 = "$Danger" },
		{ BackgroundColor3 = HOVER_TRANSITION },
		PRIORITY_VARIANT_STATE
	)

	rule("." .. UITheme.Tags.ToggleButton, { BackgroundColor3 = "$BackgroundLight" }, nil, PRIORITY_VARIANT)
	rule(
		"." .. UITheme.Tags.ToggleButton .. ":Hover",
		{ BackgroundColor3 = "$Card" },
		{ BackgroundColor3 = HOVER_TRANSITION },
		PRIORITY_VARIANT_STATE
	)

	rule("." .. UITheme.Tags.TabButton, { BackgroundColor3 = "$Gold", TextColor3 = "$TextPrimary" }, nil, PRIORITY_VARIANT + 1)
	rule(
		"." .. UITheme.Tags.TabButton .. ":Hover",
		{ BackgroundColor3 = "$Gold" },
		{ BackgroundColor3 = HOVER_TRANSITION },
		PRIORITY_VARIANT_STATE + 1
	)

	-- ForgeGUI 9-slice skins (see Kit.skin): the art already has its own
	-- outline and rounded corners, so the flat-style stroke/background
	-- above must not draw on top of it. Kit hides the text of a skinned
	-- text object and redraws it in a child label above the art, which
	-- picks up the TextLabel outline rule.
	rule("." .. UITheme.Tags.Skinned, { BackgroundTransparency = 1 }, nil, PRIORITY_SKIN)
	rule("." .. UITheme.Tags.Skinned .. "::UIStroke", { Transparency = 1 }, nil, PRIORITY_SKIN)

	-- Scrollbars
	rule("ScrollingFrame", { ScrollBarImageColor3 = "$Violet" })

	return sheet
end

local designSheet: StyleSheet? = nil

local function getSheet(): StyleSheet
	if designSheet then
		return designSheet
	end
	local existing = ReplicatedStorage:FindFirstChild("MogDesignSheet")
	if existing and existing:IsA("StyleSheet") and existing:GetAttribute("SheetVersion") == SHEET_VERSION then
		designSheet = existing
		return designSheet
	end
	designSheet = buildSheet()
	designSheet.Parent = ReplicatedStorage
	return designSheet
end

-- Links the shared design sheet to a ScreenGui so every tagged/typed
-- GuiObject inside it picks up the rules above. Call once per ScreenGui.
function UITheme.apply(screenGui: ScreenGui)
	local link = Instance.new("StyleLink")
	link.StyleSheet = getSheet()
	link.Parent = screenGui
end

function UITheme.tag(instance: Instance, tagName: string)
	CollectionService:AddTag(instance, tagName)
end

return UITheme
