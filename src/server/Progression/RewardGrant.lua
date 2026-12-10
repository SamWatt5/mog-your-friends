-- Shared payout helper for Codes, the Spin Wheel, Playtime Gifts and Index
-- milestones. One reward table shape everywhere:
--   { clout = n, incomeSeconds = s, capsule = { id, n }, boost = id, spins = n }
-- Heavy services are required lazily so this module never causes a
-- require cycle (AuraGachaService may itself call into IndexRewardService).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Format = require(ReplicatedStorage.Shared.Format)
local CapsuleConfig = require(ReplicatedStorage.Shared.Config.CapsuleConfig)
local BoostConfig = require(ReplicatedStorage.Shared.Config.BoostConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)

local RewardGrant = {}

local Server = script.Parent.Parent

local function lazy(path: { string })
	local node: Instance = Server
	for _, name in path do
		node = node:WaitForChild(name)
	end
	return require(node :: ModuleScript) :: any
end

-- Clout a reward pays right now: max(flat, N seconds of current income).
function RewardGrant.cloutAmount(data, reward): number
	local flat = reward.clout or 0
	if reward.incomeSeconds and reward.incomeSeconds > 0 then
		local IncomeService = lazy({ "Farming", "IncomeService" })
		return IncomeService.scaledClout(data, flat, reward.incomeSeconds)
	end
	return math.floor(flat)
end

-- Human-readable summary without granting ("+250 Clout, 2x Chopped Capsule").
function RewardGrant.describe(reward, cloutOverride: number?): string
	local parts = {}
	local clout = cloutOverride or reward.clout
	if clout and clout > 0 then
		table.insert(parts, ("+%s Clout"):format(Format.abbreviate(clout)) .. (if reward.incomeSeconds and not cloutOverride then "+" else ""))
	end
	if reward.capsule then
		local def = CapsuleConfig.byId[reward.capsule.id]
		local n = reward.capsule.n or 1
		table.insert(parts, (if n > 1 then n .. "x " else "") .. (def and def.name or reward.capsule.id))
	end
	if reward.boost then
		local def = BoostConfig[reward.boost]
		local name = def and string.match(def.name, "^[^%(]+") or reward.boost
		table.insert(parts, (string.gsub(name, "%s+$", "")))
	end
	if reward.spins and reward.spins > 0 then
		table.insert(parts, ("+%d Spin%s"):format(reward.spins, if reward.spins == 1 then "" else "s"))
	end
	return table.concat(parts, ", ")
end

-- Pays the reward; returns the summary text (with the actual Clout paid).
-- Capsules hatch immediately (the client shows the HatchReveal).
function RewardGrant.grant(player: Player, reward): string
	local data = PlayerDataStore.get(player)
	if not data or type(reward) ~= "table" then
		return ""
	end
	local clout = 0
	if reward.clout or reward.incomeSeconds then
		clout = RewardGrant.cloutAmount(data, reward)
		if clout > 0 then
			lazy({ "Currency", "CurrencyService" }).addClout(player, clout)
		end
	end
	if reward.boost and BoostConfig[reward.boost] then
		lazy({ "Currency", "BoostService" }).grantBoost(player, reward.boost)
	end
	if reward.spins and reward.spins > 0 then
		lazy({ "Progression", "SpinService" }).addSpins(player, reward.spins)
	end
	if reward.capsule and CapsuleConfig.byId[reward.capsule.id] then
		local n = math.clamp(math.floor(reward.capsule.n or 1), 1, 10)
		lazy({ "AuraGacha", "AuraGachaService" }).grantCapsules(player, reward.capsule.id, n)
	end
	return RewardGrant.describe(reward, clout)
end

return RewardGrant
