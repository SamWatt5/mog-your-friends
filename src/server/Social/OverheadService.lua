-- Keeps the replicated Player attributes that every client's overhead
-- nametag (client/Social/Overheads) and chat tag (client/Social/ChatTags)
-- render from:
--   MogScore      number   floor(data.mogScore)
--   TierName      string   TierConfig tier name
--   TierColor     Color3   tier color
--   TierIndex     number   1..#TierConfig.tiers
--   Title         string   short flex line ("🗿 Certified Mogger")
--   AuraName      string   best equipped Aura's display name ("" when none)
--   AuraColor     Color3   that Aura's rarity color
--   StreakBest    number   data.bestStreak
--   Ascensions    number   data.ascensions
--   IsVIP         boolean  placeholder (false) until a VIP pass exists
--
-- No polling and no hooks into MogScoreService: FarmingService rewrites the
-- player's leaderstats "Mog" IntValue every second (and on load), so its
-- .Changed signal is the "score changed" event. Equip changes come from
-- InventoryService.onEquippedChanged. Anything else can call
-- OverheadService.refresh(player).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TierConfig = require(ReplicatedStorage.Shared.Config.TierConfig)
local AuraUtil = require(ReplicatedStorage.Shared.AuraUtil)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local InventoryService = require(script.Parent.Parent.AuraGacha.InventoryService)

local OverheadService = {}

-- One per tier, by index (TierConfig.tiers order).
local TIER_TITLES = {
	"🥀 Chopped Unc",
	"🤫 Mewing Apprentice",
	"💪 Gym Rat",
	"✨ Looksmaxxing Prodigy",
	"🐺 Sigma Grindset",
	"🗿 Certified Mogger",
	"👑 Rizzler Deity",
}

local connections: { [Player]: { RBXScriptConnection } } = {}

local function titleFor(tierIndex: number, data): string
	if (data.bestStreak or 0) >= 50 then
		return "🔥 Streak Demon" -- earned flex beats the tier title
	end
	return TIER_TITLES[tierIndex] or TIER_TITLES[1]
end

local function bestAura(data): string?
	local best, bestIncome = nil, -1
	for _, itemId in data.equipped do
		local income = AuraUtil.income(itemId)
		if income > bestIncome then
			best, bestIncome = itemId, income
		end
	end
	return best
end

local function setIfChanged(player: Player, name: string, value: any)
	if player:GetAttribute(name) ~= value then
		player:SetAttribute(name, value)
	end
end

-- Score-derived attributes only (cheap; runs every second for farming players).
local function refreshScore(player: Player, data)
	local score = math.max(0, math.floor(data.mogScore))
	local tierIndex = TierConfig.getTierIndex(score)
	local tier = TierConfig.tiers[tierIndex]
	setIfChanged(player, "MogScore", score)
	setIfChanged(player, "TierIndex", tierIndex)
	setIfChanged(player, "TierName", tier.name)
	setIfChanged(player, "TierColor", tier.color)
	setIfChanged(player, "Title", titleFor(tierIndex, data))
	setIfChanged(player, "StreakBest", data.bestStreak or 0)
	setIfChanged(player, "Ascensions", data.ascensions or 0)
end

local function refreshAura(player: Player, data)
	local itemId = bestAura(data)
	if itemId then
		setIfChanged(player, "AuraName", AuraUtil.displayName(itemId))
		setIfChanged(player, "AuraColor", AuraUtil.rarityColor(itemId))
	else
		setIfChanged(player, "AuraName", "")
		setIfChanged(player, "AuraColor", Color3.new(1, 1, 1))
	end
end

function OverheadService.refresh(player: Player)
	local data = PlayerDataStore.get(player)
	if not data or player.Parent ~= Players then
		return
	end
	refreshScore(player, data)
	refreshAura(player, data)
	if player:GetAttribute("IsVIP") == nil then
		player:SetAttribute("IsVIP", false)
	end
end

local function disconnect(player: Player)
	local list = connections[player]
	connections[player] = nil
	if list then
		for _, connection in list do
			connection:Disconnect()
		end
	end
end

local function watchLeaderstats(player: Player)
	local folder = player:WaitForChild("leaderstats", 30)
	local mog = folder and folder:WaitForChild("Mog", 10)
	if not mog or player.Parent ~= Players then
		return
	end
	disconnect(player)
	connections[player] = {
		(mog :: IntValue).Changed:Connect(function()
			local data = PlayerDataStore.get(player)
			if data then
				refreshScore(player, data)
			end
		end),
	}
end

PlayerDataStore.onLoaded(function(player)
	OverheadService.refresh(player)
	watchLeaderstats(player)
end)

InventoryService.onEquippedChanged(function(player)
	local data = PlayerDataStore.get(player)
	if data then
		refreshAura(player, data)
	end
end)

Players.PlayerRemoving:Connect(disconnect)

return OverheadService
