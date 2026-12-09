-- Peer-to-peer Aura trading. Invite/accept mirrors AuraBattleService's
-- pattern. Each side builds an offer (list of owned Aura ids), locks it,
-- and once both are locked the swap executes atomically server-side.
--
-- Monetization lever: free players get a daily trade cap; a Robux
-- gamepass (TradeBoostGamepassId) removes it. No Robux changes hands in
-- the trade itself -- Roblox has no way to "tax" a free p2p item swap,
-- so the cut has to come from a pass that unlocks unlimited trading
-- instead of a literal percentage of the trade.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")

local Net = require(ReplicatedStorage.Shared.Net)
local AuraUtil = require(ReplicatedStorage.Shared.AuraUtil)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local PurchasePolicy = require(script.Parent.Parent.Monetization.PurchasePolicy)
local AnnouncementService = require(script.Parent.Parent.Social.AnnouncementService)
local InventoryService = require(script.Parent.Parent.AuraGacha.InventoryService)

local TradingService = {}

-- Fill in once created in the Creator Dashboard.
local TRADE_BOOST_GAMEPASS_ID = 0

local DAILY_TRADE_CAP = 5

local requestTradeRemote = Net.get("RequestTrade")
local tradeInviteRemote = Net.get("TradeInvite")
local setTradeOfferRemote = Net.get("SetTradeOffer")
local tradeOfferUpdatedRemote = Net.get("TradeOfferUpdated")
local lockTradeOfferRemote = Net.get("LockTradeOffer")
local cancelTradeRemote = Net.get("CancelTrade")
local tradeResultRemote = Net.get("TradeResult")

local pendingInvites: { [number]: Player } = {} -- [targetUserId] = challenger

type TradeSession = {
	players: { Player },
	offers: { [number]: { string } }, -- [UserId] = list of auraIds offered
	locked: { [number]: boolean },
}

local activeSessions: { [number]: TradeSession } = {} -- keyed by each participant's UserId, same table shared by both

local function today(): string
	return os.date("%Y-%m-%d")
end

local function hasUnlimitedTrades(player: Player): boolean
	if TRADE_BOOST_GAMEPASS_ID == 0 then
		return false
	end
	local ok, owns = pcall(function()
		return MarketplaceService:UserOwnsGamePassAsync(player.UserId, TRADE_BOOST_GAMEPASS_ID)
	end)
	return ok and owns
end

local function canStartTrade(player: Player): boolean
	local data = PlayerDataStore.get(player)
	if not data then
		return false
	end
	if hasUnlimitedTrades(player) then
		return true
	end
	if data.tradesDay ~= today() then
		data.tradesDay = today()
		data.tradesToday = 0
	end
	return (data.tradesToday or 0) < DAILY_TRADE_CAP
end

local function consumeTradeCount(player: Player)
	if hasUnlimitedTrades(player) then
		return
	end
	local data = PlayerDataStore.get(player)
	data.tradesToday = (data.tradesToday or 0) + 1
	data.tradesDay = today()
end

local function endSession(session: TradeSession, reason: string)
	for _, player in session.players do
		activeSessions[player.UserId] = nil
		tradeResultRemote:FireClient(player, reason)
	end
end

local function countOf(list: { string }, id: string): number
	local n = 0
	for _, v in list do
		if v == id then
			n += 1
		end
	end
	return n
end

-- Verifies the offering player still owns at least as many unequipped
-- copies of each offered Aura as they're putting up (guards against
-- double-offering the same copy, trading away an equipped Aura, or
-- something traded away mid-session).
local function offerIsValid(data, offer: { string }): boolean
	local needed: { [string]: number } = {}
	for _, id in offer do
		needed[id] = (needed[id] or 0) + 1
	end
	for id, count in needed do
		if countOf(data.inventory, id) - countOf(data.equipped, id) < count then
			return false
		end
	end
	return true
end

-- Auras come from capsules bought with Robux-purchasable Clout, so they're
-- paid items: trading needs IsPaidItemTradingAllowed for both sides.
local function tradingAllowed(player: Player): boolean
	if PurchasePolicy.get(player).paidItemTradingAllowed then
		return true
	end
	AnnouncementService.notify(player, "Trading isn't available in your region.", "error")
	return false
end

local function broadcastOffers(session: TradeSession)
	for _, player in session.players do
		local other = session.players[1] == player and session.players[2] or session.players[1]
		tradeOfferUpdatedRemote:FireClient(
			player,
			session.offers[player.UserId],
			session.locked[player.UserId] or false,
			session.offers[other.UserId],
			session.locked[other.UserId] or false
		)
	end
end

local function removeItems(inventory: { string }, items: { string })
	local toRemove: { [string]: number } = {}
	for _, id in items do
		toRemove[id] = (toRemove[id] or 0) + 1
	end
	for i = #inventory, 1, -1 do
		local id = inventory[i]
		if toRemove[id] and toRemove[id] > 0 then
			table.remove(inventory, i)
			toRemove[id] -= 1
		end
	end
end

local function executeTrade(session: TradeSession)
	local a, b = session.players[1], session.players[2]
	local dataA, dataB = PlayerDataStore.get(a), PlayerDataStore.get(b)
	if not dataA or not dataB then
		endSession(session, "error")
		return
	end

	local offerA, offerB = session.offers[a.UserId], session.offers[b.UserId]

	if not offerIsValid(dataA, offerA) or not offerIsValid(dataB, offerB) then
		endSession(session, "invalid offer, trade cancelled")
		return
	end

	removeItems(dataA.inventory, offerA)
	removeItems(dataB.inventory, offerB)
	for _, id in offerA do
		table.insert(dataB.inventory, id)
	end
	for _, id in offerB do
		table.insert(dataA.inventory, id)
	end

	consumeTradeCount(a)
	consumeTradeCount(b)

	endSession(session, "success")
	InventoryService.sendInventory(a)
	InventoryService.sendInventory(b)
end

local function newSession(a: Player, b: Player)
	local session: TradeSession = {
		players = { a, b },
		offers = { [a.UserId] = {}, [b.UserId] = {} },
		locked = {},
	}
	activeSessions[a.UserId] = session
	activeSessions[b.UserId] = session
	broadcastOffers(session)
end

requestTradeRemote.OnServerEvent:Connect(function(player, targetUserId)
	if type(targetUserId) ~= "number" then
		return
	end
	local target = Players:GetPlayerByUserId(targetUserId)
	if not target or target == player then
		return
	end
	if activeSessions[player.UserId] or activeSessions[target.UserId] then
		return
	end
	if not tradingAllowed(player) then
		return
	end
	if not PurchasePolicy.get(target).paidItemTradingAllowed then
		AnnouncementService.notify(player, "That player can't trade.", "error")
		return
	end
	if not canStartTrade(player) then
		AnnouncementService.notify(player, "Daily trade limit reached.", "error")
		return
	end

	if pendingInvites[player.UserId] == target then
		pendingInvites[player.UserId] = nil
		if not canStartTrade(target) then
			return
		end
		newSession(player, target)
		return
	end

	pendingInvites[target.UserId] = player
	tradeInviteRemote:FireClient(target, player.UserId)
end)

setTradeOfferRemote.OnServerEvent:Connect(function(player, auraIds)
	local session = activeSessions[player.UserId]
	if not session or session.locked[player.UserId] then
		return
	end
	if type(auraIds) ~= "table" then
		return
	end

	local data = PlayerDataStore.get(player)
	local cleaned = {}
	for _, id in auraIds do
		if AuraUtil.isValid(id) then
			table.insert(cleaned, id)
		end
	end
	if not offerIsValid(data, cleaned) then
		return
	end

	session.offers[player.UserId] = cleaned
	broadcastOffers(session)
end)

lockTradeOfferRemote.OnServerEvent:Connect(function(player)
	local session = activeSessions[player.UserId]
	if not session then
		return
	end
	session.locked[player.UserId] = true
	broadcastOffers(session)

	local a, b = session.players[1], session.players[2]
	if session.locked[a.UserId] and session.locked[b.UserId] then
		executeTrade(session)
	end
end)

cancelTradeRemote.OnServerEvent:Connect(function(player)
	local session = activeSessions[player.UserId]
	if not session then
		return
	end
	endSession(session, "cancelled")
end)

Players.PlayerRemoving:Connect(function(player)
	pendingInvites[player.UserId] = nil
	local session = activeSessions[player.UserId]
	if session then
		endSession(session, "cancelled")
	end
end)

return TradingService
