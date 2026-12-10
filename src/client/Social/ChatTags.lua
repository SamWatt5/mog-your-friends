-- Chat flair: a tier-colored "[Gigachad]" style prefix in front of every
-- player's chat name, read from the TierName/TierColor attributes that
-- OverheadService replicates. Top tiers get a little emoji too.
--
-- TextChatService.OnIncomingMessage is a single callback slot: if any other
-- client script sets it, merge into this one instead. Runs on require.

local Players = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")

local ChatTags = {}

-- By TierIndex (TierConfig.tiers order); missing = no emoji.
local TIER_EMOJI = {
	[5] = "🐺",
	[6] = "🗿",
	[7] = "👑",
}

-- Rich-text safe: tier names are ours, but escape anyway.
local function escape(s: string): string
	return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"):gsub("'", "&apos;"))
end

function ChatTags.prefixFor(player: Player): string?
	local tierName = player:GetAttribute("TierName")
	local tierColor = player:GetAttribute("TierColor")
	if type(tierName) ~= "string" or tierName == "" then
		return nil
	end
	local color = if typeof(tierColor) == "Color3" then tierColor else Color3.new(1, 1, 1)
	local tierIndex = player:GetAttribute("TierIndex")
	local emoji = if type(tierIndex) == "number" then TIER_EMOJI[tierIndex] else nil
	return ('<font color="#%s">[%s%s]</font>'):format(color:ToHex(), if emoji then emoji .. " " else "", escape(tierName))
end

if TextChatService.ChatVersion == Enum.ChatVersion.TextChatService then
	TextChatService.OnIncomingMessage = function(message: TextChatMessage)
		local properties = Instance.new("TextChatMessageProperties")
		local source = message.TextSource
		local player = source and Players:GetPlayerByUserId(source.UserId)
		local prefix = player and ChatTags.prefixFor(player)
		if player and player:GetAttribute("Pass_VIP") == true then
			prefix = '<font color="#FF4DE1">[VIP]</font>' .. (if prefix then " " .. prefix else "")
		end
		if prefix then
			properties.PrefixText = prefix .. " " .. message.PrefixText
		end
		return properties
	end
end

return ChatTags
