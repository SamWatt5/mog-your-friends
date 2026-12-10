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
