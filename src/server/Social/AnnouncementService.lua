-- Server-wide shout-outs ("X just hatched a RAINBOW Rizz Crown!"). Rare
-- moments broadcast to everyone are what make a server feel alive and
-- make other players want the same thing.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)

local AnnouncementService = {}

local announceRemote = Net.get("Announce")
local notifyRemote = Net.get("Notify")

function AnnouncementService.announce(text: string, color: Color3?)
	announceRemote:FireAllClients(text, color or Color3.new(1, 1, 1))
end

-- Private toast for one player. kind: "info" | "success" | "error".
function AnnouncementService.notify(player: Player, text: string, kind: string?)
	notifyRemote:FireClient(player, text, kind or "info")
end

return AnnouncementService
