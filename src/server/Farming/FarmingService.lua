-- "Aura Farming": equipped Auras earn Clout and Mog Score every second,
-- plus a cut of that while offline. Also owns the player-list leaderstats.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Format)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local CurrencyService = require(script.Parent.Parent.Currency.CurrencyService)
local MogScoreService = require(script.Parent.Parent.MogScore.MogScoreService)
local InventoryService = require(script.Parent.Parent.AuraGacha.InventoryService)
local AnnouncementService = require(script.Parent.Parent.Social.AnnouncementService)
local IncomeService = require(script.Parent.IncomeService)
local EventService = require(script.Parent.Parent.Events.EventService)

local FarmingService = {}

local TICK_SECONDS = 1
local OFFLINE_RATE = 0.25
local OFFLINE_CAP_SECONDS = 4 * 3600
local OFFLINE_MIN_SECONDS = 60

local incomeUpdatedRemote = Net.get("IncomeUpdated")

local function setupLeaderstats(player: Player)
	local folder = Instance.new("Folder")
	folder.Name = "leaderstats"

	local mog = Instance.new("IntValue")
	mog.Name = "Mog"
	mog.Parent = folder

	local clout = Instance.new("IntValue")
	clout.Name = "Clout"
	clout.Parent = folder

	local ascends = Instance.new("IntValue")
	ascends.Name = "Ascends"
	ascends.Parent = folder

	folder.Parent = player
end

local function updateLeaderstats(player: Player, data)
	local folder = player:FindFirstChild("leaderstats")
	if not folder then
		return
	end
	folder.Mog.Value = math.floor(data.mogScore)
	folder.Clout.Value = math.floor(data.clout)
	folder.Ascends.Value = data.ascensions
end

function FarmingService.sendRates(player: Player)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	local cloutPerSecond, mogPerSecond = IncomeService.getRates(data)
	incomeUpdatedRemote:FireClient(player, cloutPerSecond, mogPerSecond, IncomeService.getMultiplier(data))
end

local function grantOfflineEarnings(player: Player, data)
	if data.lastOnline <= 0 then
		return
	end
	local away = math.min(os.time() - data.lastOnline, OFFLINE_CAP_SECONDS)
	if away < OFFLINE_MIN_SECONDS then
		return
	end
	local cloutPerSecond, mogPerSecond = IncomeService.getRates(data)
	local clout = math.floor(cloutPerSecond * away * OFFLINE_RATE)
	local mog = mogPerSecond * away * OFFLINE_RATE
	if clout <= 0 and mog <= 0 then
		return
	end
	CurrencyService.addClout(player, clout)
	MogScoreService.addMogScore(player, mog)
	AnnouncementService.notify(
		player,
		("Your Auras farmed %s Clout while you were away (%s)!"):format(Format.abbreviate(clout), Format.duration(away)),
		"success"
	)
end

PlayerDataStore.onLoaded(function(player, data)
	setupLeaderstats(player)
	updateLeaderstats(player, data)
	grantOfflineEarnings(player, data)
	FarmingService.sendRates(player)
end)

InventoryService.onEquippedChanged(FarmingService.sendRates)
EventService.onChanged(function()
	for _, player in Players:GetPlayers() do
		FarmingService.sendRates(player)
	end
end)

-- Boosts expire and battle debuffs wear off without an event, so the HUD's
-- rate readout is refreshed on a slow timer as well as on equip changes.
local RATE_REFRESH_TICKS = 5

task.spawn(function()
	local tick = 0
	while true do
		task.wait(TICK_SECONDS)
		tick += 1
		local refreshRates = tick % RATE_REFRESH_TICKS == 0
		for _, player in Players:GetPlayers() do
			local data = PlayerDataStore.get(player)
			if data then
				local cloutPerSecond, mogPerSecond = IncomeService.getRates(data)
				if cloutPerSecond > 0 then
					CurrencyService.addClout(player, cloutPerSecond * TICK_SECONDS)
				end
				if mogPerSecond > 0 then
					MogScoreService.addMogScore(player, mogPerSecond * TICK_SECONDS)
				end
				updateLeaderstats(player, data)
				if refreshRates then
					FarmingService.sendRates(player)
				end
			end
		end
	end
end)

return FarmingService
