-- Ascend (rebirth): once a player reaches the requirement they can reset
-- Mog Score and Clout to 0 in exchange for a permanent +50% income
-- multiplier and +1 equip slot. Auras are kept, so climbing back is fast
-- and every Ascend makes the next run feel stronger. The requirement
-- triples each time so there's always a next goal.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local TierConfig = require(ReplicatedStorage.Shared.Config.TierConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local CurrencyService = require(script.Parent.Parent.Currency.CurrencyService)
local MogScoreService = require(script.Parent.Parent.MogScore.MogScoreService)
local InventoryService = require(script.Parent.Parent.AuraGacha.InventoryService)
local IncomeService = require(script.Parent.Parent.Farming.IncomeService)
local AnnouncementService = require(script.Parent.Parent.Social.AnnouncementService)

local AscendService = {}

local REQUIREMENT_GROWTH = 3

local ascendRemote = Net.get("Ascend")
local requestAscendInfoRemote = Net.get("RequestAscendInfo")
local ascendInfoRemote = Net.get("AscendInfo")
local ascendedRemote = Net.get("Ascended")

local baseRequirement = TierConfig.tiers[#TierConfig.tiers].minScore

function AscendService.getRequirement(data): number
	return baseRequirement * REQUIREMENT_GROWTH ^ data.ascensions
end

function AscendService.sendInfo(player: Player)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	local nextData = table.clone(data)
	nextData.ascensions += 1
	ascendInfoRemote:FireClient(player, {
		ascensions = data.ascensions,
		requirement = AscendService.getRequirement(data),
		currentMultiplier = IncomeService.getMultiplier(data),
		nextMultiplier = IncomeService.getMultiplier(nextData),
		currentSlots = InventoryService.getMaxEquipped(data),
		nextSlots = InventoryService.getMaxEquipped(nextData),
	})
end

function AscendService.ascend(player: Player): boolean
	local data = PlayerDataStore.get(player)
	if not data or data.mogScore < AscendService.getRequirement(data) then
		return false
	end

	data.ascensions += 1
	MogScoreService.setMogScore(player, 0)
	CurrencyService.spendClout(player, data.clout)

	AnnouncementService.announce(
		("%s ASCENDED! (x%d)"):format(player.DisplayName, data.ascensions),
		Color3.fromRGB(255, 215, 94)
	)
	ascendedRemote:FireClient(player, data.ascensions)
	InventoryService.equippedChanged(player) -- slot count and income both changed
	AscendService.sendInfo(player)
	return true
end

ascendRemote.OnServerEvent:Connect(function(player)
	if not AscendService.ascend(player) then
		AnnouncementService.notify(player, "Not enough Mog Score to Ascend yet.", "error")
	end
end)

requestAscendInfoRemote.OnServerEvent:Connect(AscendService.sendInfo)
PlayerDataStore.onLoaded(AscendService.sendInfo)

return AscendService
