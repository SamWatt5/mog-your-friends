-- Lookup for uploaded image art (ForgeGUI-generated). Returns nil when an
-- image doesn't exist yet so callers fall back to emoji/text.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage.Shared.Config

local function load(name: string): { [string]: any }
	local module = Config:FindFirstChild(name)
	if not module then
		return {}
	end
	local ok, result = pcall(require, module)
	return ok and result or {}
end

local images = load("ImageAssets")
local auraImages = load("AuraImages")

local Art = {}

function Art.get(category: string, key: string): string?
	local group = images[category]
	return group and group[key]
end

-- Sticker image for an emoji icon ("🎁", "🏋️", ...), or nil when there's no
-- art for it so the caller keeps the emoji text. The U+FE0F variation
-- selector is ignored.
function Art.emoji(emoji: string?): string?
	local group = images.emoji
	if type(emoji) ~= "string" or type(group) ~= "table" then
		return nil
	end
	return group[emoji] or group[(string.gsub(emoji, "\u{FE0F}", ""))]
end

-- Shows `emoji` on a text icon label as its sticker image: a child
-- ImageLabel ("Art") filling the label, with the label's text cleared. The
-- label itself stays (same name/size), so Layout tweaks and Kit.pop on it
-- still apply. With no art the emoji is shown as text, as before. Safe to
-- call again to swap the icon. Returns the image child (or nil).
function Art.setEmoji(label: TextLabel, emoji: string): ImageLabel?
	local image = Art.emoji(emoji)
	local child = label:FindFirstChild("Art")
	if not image then
		if child then
			child:Destroy()
		end
		label.Text = emoji
		return nil
	end
	if not (child and child:IsA("ImageLabel")) then
		child = Instance.new("ImageLabel")
		child.Name = "Art"
		child.BackgroundTransparency = 1
		child.Size = UDim2.fromScale(1, 1)
		child.ScaleType = Enum.ScaleType.Fit
		child.ZIndex = label.ZIndex
		-- Rotation/scale/visibility carry to children, but text fades don't:
		-- mirror the label's TextTransparency onto the image.
		local mirror = child :: ImageLabel
		mirror.ImageTransparency = label.TextTransparency
		label:GetPropertyChangedSignal("TextTransparency"):Connect(function()
			mirror.ImageTransparency = label.TextTransparency
		end)
		child.Parent = label
	end
	label.Text = ""
	local art = child :: ImageLabel
	art.Image = image
	return art
end

export type UISkin = {
	image: string,
	size: Vector2,
	slice: Rect?,
	scale: number?,
	fit: string?,
}

-- 9-slice skin data for a UI kit piece ("panel", "primary", ...), or nil
-- when it's missing or malformed so the caller keeps its flat look.
function Art.ui(key: string): UISkin?
	local group = images.ui
	local entry = type(group) == "table" and group[key]
	if type(entry) ~= "table" or type(entry.image) ~= "string" or entry.image == "" then
		return nil
	end
	if typeof(entry.size) ~= "Vector2" then
		return nil
	end
	return entry
end

-- itemId may carry a mutation suffix ("rizz_crown|Gold"); icons are per base Aura.
function Art.aura(itemId: string): string?
	local baseId = string.match(itemId, "^([^|]+)")
	return baseId and auraImages[baseId]
end

return Art
