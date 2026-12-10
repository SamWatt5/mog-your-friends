-- Aura Index completion rewards. The Index is data.discovered ([baseAuraId]
-- = true, set by AuraGachaService on every hatch). Each milestone in
-- IndexRewardConfig permanently adds luck / Clout bonuses (derived from the
-- discovered count, so nothing can drift) and pays a one-time reward,
-- recorded in data.indexMilestones (string keys "c3", "c6"... so the table
-- stays DataStore-safe).
--
-- Getters (pure, data -> number; cheap enough to call per income tick):
--   IndexRewardService.getLuckBonus(data)   gachaLuck units, add to luck
--   IndexRewardService.getCloutBonus(data)  fraction, multiply Clout by (1 + x)
-- Hook: AuraGachaService can call IndexRewardService.check(player) after a
-- hatch for an instant payout; a 3s poll catches it anyway.
--
-- Remotes: client RequestIndexRewards() -> server IndexRewards(state)
--   state = { discovered, total, luck, clout, milestones = { { count, luck, clout, reached, summary } } }

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local IndexRewardConfig = require(ReplicatedStorage.Shared.Config.IndexRewardConfig)
local AuraCatalog = require(ReplicatedStorage.Shared.Config.AuraCatalog)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local AnnouncementService = require(script.Parent.Parent.Social.AnnouncementService)

local IndexRewardService = {}

local requestRemote = Net.get("RequestIndexRewards")
local stateRemote = Net.get("IndexRewards")

local lastCount: { [Player]: number } = {}

local function milestoneKey(count: number): string
	return "c" .. count
end

function IndexRewardService.countDiscovered(data): number
	local n = 0
	for baseId, found in data.discovered or {} do
		if found and type(AuraCatalog[baseId]) == "table" then
			n += 1
		end
	end
	return n
end

local function sumBonus(data, field: string): number
	local count = IndexRewardService.countDiscovered(data)
	local total = 0
	for _, milestone in IndexRewardConfig.milestones do
		if count >= milestone.count then
			total += milestone[field] or 0
		end
	end
	return total
end

function IndexRewardService.getLuckBonus(data): number
	return if data then sumBonus(data, "luck") else 0
end

function IndexRewardService.getCloutBonus(data): number
	return if data then sumBonus(data, "clout") else 0
end

function IndexRewardService.sendState(player: Player)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	local RewardGrant = require(script.Parent.RewardGrant) :: any
	local count = IndexRewardService.countDiscovered(data)
	local milestones = {}
	for _, milestone in IndexRewardConfig.milestones do
		table.insert(milestones, {
			count = milestone.count,
			luck = milestone.luck,
			clout = milestone.clout,
			reached = count >= milestone.count,
			summary = RewardGrant.describe(milestone.reward),
		})
	end
	stateRemote:FireClient(player, {
		discovered = count,
		total = IndexRewardConfig.TOTAL,
		luck = IndexRewardService.getLuckBonus(data),
		clout = IndexRewardService.getCloutBonus(data),
		milestones = milestones,
	})
end

-- Pays any newly reached milestones. Safe to call any time.
function IndexRewardService.check(player: Player)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	data.indexMilestones = data.indexMilestones or {}
	local count = IndexRewardService.countDiscovered(data)
	if lastCount[player] == count then
		return
	end
	lastCount[player] = count
	local RewardGrant = require(script.Parent.RewardGrant) :: any
	for _, milestone in IndexRewardConfig.milestones do
		local key = milestoneKey(milestone.count)
		if count >= milestone.count and not data.indexMilestones[key] then
			data.indexMilestones[key] = true
			local summary = RewardGrant.grant(player, milestone.reward)
			AnnouncementService.notify(
				player,
				("📖 Index %d/%d! Permanent +%d%% luck, +%d%% Clout. %s"):format(
					milestone.count,
					IndexRewardConfig.TOTAL,
					math.floor(milestone.luck * 100 + 0.5),
					math.floor(milestone.clout * 100 + 0.5),
					summary
				),
				"reward"
			)
			if milestone.count >= IndexRewardConfig.TOTAL then
				AnnouncementService.announce(("%s COMPLETED the Aura Index!"):format(player.DisplayName), Color3.fromHex("FFD75E"))
			end
		end
	end
	IndexRewardService.sendState(player)
end

requestRemote.OnServerEvent:Connect(IndexRewardService.sendState)

PlayerDataStore.onLoaded(function(player)
	lastCount[player] = nil
	IndexRewardService.check(player)
end)

Players.PlayerRemoving:Connect(function(player)
	lastCount[player] = nil
end)

task.spawn(function()
	while true do
		task.wait(3)
		for _, player in Players:GetPlayers() do
			IndexRewardService.check(player)
		end
	end
end)

return IndexRewardService
