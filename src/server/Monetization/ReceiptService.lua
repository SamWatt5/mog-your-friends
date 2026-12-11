-- Central dispatcher for Robux purchase receipts. Roblox allows only one
-- MarketplaceService.ProcessReceipt handler for the whole game -- if two
-- modules each assigned it directly, whichever ran last would silently
-- clobber the other. Every seller (gacha, Clout packs, boosts) registers
-- a handler here by product id instead.
--
-- Receipt rules (Roblox redelivers until it gets PurchaseGranted):
--   * Player not here / data not loaded       -> NotProcessedYet
--   * No handler for the product id           -> NotProcessedYet (never take
--                                                Robux without granting)
--   * PurchaseId already in the player's save -> PurchaseGranted (no regrant)
--   * Otherwise grant, record the PurchaseId in data.processedPurchaseIds,
--     save, and only return PurchaseGranted once that save landed. If the
--     save fails the grant stays in memory with the id recorded, so a retry
--     in this session won't double-grant; if the session dies unsaved,
--     nothing was persisted and the next delivery grants again.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")

local ReceiptService = {}

local MAX_TRACKED_RECEIPTS = 100
local DATA_WAIT_SECONDS = 10

local handlers: { [number]: (Player) -> () } = {}

function ReceiptService.registerHandler(productId: number, handler: (Player) -> ())
	handlers[productId] = handler
end

-- Builds the ProcessReceipt callback against a data API (injectable for
-- tests): { getPlayer(userId), waitForData(player, timeout), saveNow(player) }
function ReceiptService.makeProcessor(api)
	local inFlight: { [string]: boolean } = {}
	local unsaved: { [string]: boolean } = {} -- granted in memory, not yet persisted

	return function(receiptInfo)
		local player = api.getPlayer(receiptInfo.PlayerId)
		if not player then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end

		local data = api.waitForData(player, DATA_WAIT_SECONDS)
		if not data then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end

		local purchaseId = tostring(receiptInfo.PurchaseId)
		if inFlight[purchaseId] then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		inFlight[purchaseId] = true

		local decision = Enum.ProductPurchaseDecision.NotProcessedYet
		local ok, err = pcall(function()
			if type(data.processedPurchaseIds) ~= "table" then
				data.processedPurchaseIds = {}
			end
			local ids = data.processedPurchaseIds

			if table.find(ids, purchaseId) or table.find(ids, receiptInfo.PurchaseId) then
				-- Already granted. If it came from the save it's persisted;
				-- if it was granted this session, make sure it's saved first.
				if not unsaved[purchaseId] or api.saveNow(player) then
					unsaved[purchaseId] = nil
					decision = Enum.ProductPurchaseDecision.PurchaseGranted
				end
				return
			end

			local handler = handlers[receiptInfo.ProductId]
			if not handler then
				warn(("[ReceiptService] no handler for product %s; leaving receipt %s unprocessed"):format(
					tostring(receiptInfo.ProductId),
					purchaseId
				))
				return
			end

			-- Record the purchase even if the handler throws partway: its grant
			-- (e.g. Clout) usually lands before a later side effect errors, and
			-- the next autosave would persist it, so a redelivery must not
			-- grant again.
			local handlerOk, handlerErr = pcall(handler, player)
			if not handlerOk then
				warn(("[ReceiptService] handler for product %s errored (receipt %s kept as granted): %s"):format(
					tostring(receiptInfo.ProductId),
					purchaseId,
					tostring(handlerErr)
				))
			end

			table.insert(ids, purchaseId)
			while #ids > MAX_TRACKED_RECEIPTS do
				table.remove(ids, 1)
			end
			unsaved[purchaseId] = true

			if api.saveNow(player) then
				unsaved[purchaseId] = nil
				decision = Enum.ProductPurchaseDecision.PurchaseGranted
			end
		end)
		inFlight[purchaseId] = nil

		if not ok then
			warn(("[ReceiptService] receipt %s failed: %s"):format(purchaseId, tostring(err)))
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		return decision
	end
end

-- Lazy so tests can require a clone of this module without wiring the
-- real data module or claiming ProcessReceipt.
function ReceiptService.start()
	local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
	MarketplaceService.ProcessReceipt = ReceiptService.makeProcessor({
		getPlayer = function(userId)
			return Players:GetPlayerByUserId(userId)
		end,
		waitForData = PlayerDataStore.waitForData,
		saveNow = PlayerDataStore.saveNow,
	})
end

if not script:GetAttribute("TestClone") then
	ReceiptService.start()
end

return ReceiptService
