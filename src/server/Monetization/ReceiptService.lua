-- Central dispatcher for Robux purchase receipts. Roblox allows only one
-- MarketplaceService.ProcessReceipt handler for the whole game -- if two
-- modules each assigned it directly, whichever ran last would silently
-- clobber the other. Every seller (gacha, Clout packs, boosts) registers
-- a handler here by product id instead.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)

local ReceiptService = {}

local MAX_TRACKED_RECEIPTS = 50

local handlers: { [number]: (Player) -> () } = {}

function ReceiptService.registerHandler(productId: number, handler: (Player) -> ())
	handlers[productId] = handler
end

MarketplaceService.ProcessReceipt = function(receiptInfo)
	local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local data = PlayerDataStore.get(player)
	if not data then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	-- Roblox can redeliver the same receipt on retry; this is the
	-- idempotency guard so a flaky retry can't double-grant.
	data.processedPurchaseIds = data.processedPurchaseIds or {}
	if table.find(data.processedPurchaseIds, receiptInfo.PurchaseId) then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end

	local handler = handlers[receiptInfo.ProductId]
	if handler then
		handler(player)
	end

	table.insert(data.processedPurchaseIds, receiptInfo.PurchaseId)
	if #data.processedPurchaseIds > MAX_TRACKED_RECEIPTS then
		table.remove(data.processedPurchaseIds, 1)
	end

	return Enum.ProductPurchaseDecision.PurchaseGranted
end

return ReceiptService
