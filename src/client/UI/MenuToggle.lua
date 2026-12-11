-- "Hide" / "Menu" tile, the last cell of the left menu grid (see UI/init).
-- Hiding collapses the left menu to just this tile and hides the right
-- SideMenu, for a clean screen; tapping it again brings everything back.
-- While hidden the tile shows "!" if any menu button has a claimable badge.
-- Session-only (resets on rejoin).

local MenuToggle = {}

MenuToggle.NAME = "MenuToggle"

local hidden = false
local screenGui: ScreenGui? = nil

local function columns(): (GuiObject?, GuiObject?)
	if not screenGui then
		return nil, nil
	end
	return screenGui:FindFirstChild("Menu") :: GuiObject?, screenGui:FindFirstChild("SideMenu") :: GuiObject?
end

local function hasBadge(): boolean
	for _, column in { columns() } do
		for _, d in column:GetDescendants() do
			if d:IsA("TextLabel") and d.Text == "!" and d.Visible and d.Parent and d.Parent.Name ~= MenuToggle.NAME then
				return true
			end
		end
	end
	return false
end

local function refresh()
	local menu, side = columns()
	if not menu then
		return
	end
	for _, child in menu:GetChildren() do
		if child:IsA("GuiButton") and child.Name ~= MenuToggle.NAME then
			child.Visible = not hidden
		end
	end
	if side then
		side.Visible = not hidden
	end
	local tile = menu:FindFirstChild(MenuToggle.NAME)
	local caption = tile and tile:FindFirstChild("Caption")
	if caption and caption:IsA("TextLabel") then
		caption.Text = if hidden then (if hasBadge() then "Menu !" else "Menu") else "Hide"
	end
end

function MenuToggle.toggle()
	hidden = not hidden
	refresh()
end

function MenuToggle.init(gui: ScreenGui)
	screenGui = gui
	refresh()
	-- Badges change rarely; a slow poll keeps the "!" honest while hidden.
	task.spawn(function()
		while gui.Parent do
			task.wait(1)
			if hidden then
				refresh()
			end
		end
	end)
end

return MenuToggle
