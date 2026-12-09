-- Shared stakes for both battle modes: the winner steals a slice of the
-- loser's Mog Score. Battles only start when both players challenge each
-- other, so nobody can be farmed without agreeing to the fight.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Format = require(ReplicatedStorage.Shared.Format)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local MogScoreService = require(script.Parent.Parent.MogScore.MogScoreService)
local AnnouncementService = require(script.Parent.Parent.Social.AnnouncementService)
local QuestService = require(script.Parent.Parent.Progression.QuestService)

local BattleRewards = {}

local STEAL_FRACTION = 0.03
local ANNOUNCE_FROM_STOLEN = 10000

-- Moves Mog Score from loser to winner; returns the amount stolen.
function BattleRewards.settle(winner: Player, loser: Player): number
	QuestService.track(winner, "battleWin", 1)
	local loserData = PlayerDataStore.get(loser)
	if not loserData then
		return 0
	end
	local stolen = math.floor(loserData.mogScore * STEAL_FRACTION)
	if stolen <= 0 then
		return 0
	end
	MogScoreService.addMogScore(loser, -stolen)
	MogScoreService.addMogScore(winner, stolen)
	if stolen >= ANNOUNCE_FROM_STOLEN then
		AnnouncementService.announce(
			("%s MOGGED %s and stole %s Mog!"):format(winner.DisplayName, loser.DisplayName, Format.abbreviate(stolen)),
			Color3.fromRGB(255, 92, 104)
		)
	end
	return stolen
end

return BattleRewards
