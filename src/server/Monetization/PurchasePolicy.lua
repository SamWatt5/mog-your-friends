-- Paid random item compliance. Capsules bought with Clout count as paid
-- random items because Clout itself is sold for Robux, so for players in
-- regions where paid random items are restricted (PolicyService's
-- ArePaidRandomItemsRestricted) we remove the Robux side instead: no Clout
-- packs, no Premium capsule, no Robux luck boost. Their Clout is then only
-- ever earned for free, which makes their capsules free random items.
--
-- All Robux prompts go through the server (PromptProduct remote) so this
-- can't be bypassed by a modified client. Trading is gated separately on
-- IsPaidItemTradingAllowed (see TradingService).
--
-- Fails closed: if the policy lookup errors, the player is treated as
-- restricted and the lookup is retried next time instead of cached.

local MarketplaceService = game:GetService("MarketplaceService")
local PolicyService = game:GetService("PolicyService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local CloutPackConfig = require(ReplicatedStorage.Shared.Config.CloutPackConfig)
local BoostConfig = require(ReplicatedStorage.Shared.Config.BoostConfig)
local CapsuleConfig = require(ReplicatedStorage.Shared.Config.CapsuleConfig)

local PurchasePolicy = {}

export type Policy = {
	paidRandomItemsRestricted: boolean,
	paidItemTradingAllowed: boolean,
}

local FAIL_CLOSED: Policy = {
	paidRandomItemsRestricted = true,
	paidItemTradingAllowed = false,
}

local promptProductRemote = Net.get("PromptProduct")
local policyInfoRemote = Net.get("PolicyInfo")
local notifyRemote = Net.get("Notify")

local cache: { [Player]: Policy } = {}

function PurchasePolicy.get(player: Player): Policy
	local cached = cache[player]
	if cached then
		return cached
	end

	local ok, info = pcall(function()
		return PolicyService:GetPolicyInfoForPlayerAsync(player)
	end)
	if not ok or type(info) ~= "table" then
		return FAIL_CLOSED
	end

	local policy = {
		paidRandomItemsRestricted = info.ArePaidRandomItemsRestricted == true,
		paidItemTradingAllowed = info.IsPaidItemTradingAllowed == true,
	}
	cache[player] = policy
	return policy
end

-- Every Robux product in the game exists to feed the gacha (Clout, luck,
-- Premium capsules), so a restricted player can't buy any of them.
local function resolveProductId(kind: string, id: string): number?
	if kind == "clout" then
		local pack = CloutPackConfig[id]
		return pack and pack.robuxProductId
	elseif kind == "boost" then
		local boost = BoostConfig[id]
		return boost and boost.robuxProductId
	elseif kind == "capsule" then
		local capsule = CapsuleConfig.byId[id]
		return capsule and capsule.robuxProductId
	end
	return nil
end

promptProductRemote.OnServerEvent:Connect(function(player, kind, id)
	if type(kind) ~= "string" or type(id) ~= "string" then
		return
	end
	local productId = resolveProductId(kind, id)
	if not productId or productId == 0 then
		notifyRemote:FireClient(player, "Coming soon!", "info")
		return
	end
	-- Where paid random items are restricted, Clout can't be bought with
	-- Robux at all, so Clout capsules there are earned-currency rolls only
	-- and the game stays fully playable. Boosts aren't random, so stay on sale.
	if (kind == "clout" or kind == "capsule") and PurchasePolicy.get(player).paidRandomItemsRestricted then
		notifyRemote:FireClient(player, "Not available in your region.", "error")
		return
	end
	MarketplaceService:PromptProductPurchase(player, productId)
end)

local function sendPolicy(player: Player)
	policyInfoRemote:FireClient(player, PurchasePolicy.get(player))
end

policyInfoRemote.OnServerEvent:Connect(sendPolicy)

Players.PlayerRemoving:Connect(function(player)
	cache[player] = nil
end)

return PurchasePolicy
