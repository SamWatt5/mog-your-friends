-- Studio-only test hooks. The remote is never even created outside Studio,
-- so live servers have nothing to call. Exists because code run through
-- Studio's command bar / MCP execute_luau gets its own fresh copy of every
-- ModuleScript (separate from the running game's), so tests have to go
-- through a remote into the real server modules instead of require().

local RunService = game:GetService("RunService")

if not RunService:IsStudio() then
	return {}
end

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local EventConfig = require(ReplicatedStorage.Shared.Config.EventConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local CurrencyService = require(script.Parent.Parent.Currency.CurrencyService)
local MogScoreService = require(script.Parent.Parent.MogScore.MogScoreService)
local AuraGachaService = require(script.Parent.Parent.AuraGacha.AuraGachaService)
local InventoryService = require(script.Parent.Parent.AuraGacha.InventoryService)
local EventService = require(script.Parent.Parent.Events.EventService)
local QuestService = require(script.Parent.Parent.Progression.QuestService)
local TutorialService = require(script.Parent.Parent.Progression.TutorialService)
local MogCheckService = require(script.Parent.Parent.Social.MogCheckService)

local devCommandRemote = Net.get("DevCommand")

local commands = {
	clout = function(player, amount)
		CurrencyService.addClout(player, tonumber(amount) or 0)
	end,
	mog = function(player, amount)
		MogScoreService.addMogScore(player, tonumber(amount) or 0)
	end,
	hatch = function(player, capsuleId, count)
		AuraGachaService.grantCapsules(player, capsuleId or "Standard", tonumber(count) or 1)
	end,
	give = function(player, itemId)
		local data = PlayerDataStore.get(player)
		if data and type(itemId) == "string" then
			table.insert(data.inventory, itemId)
			InventoryService.sendInventory(player)
		end
	end,
	-- event <Luck|Clout|MogRush>: start now (random if no/unknown name); "event end" stops it.
	event = function(_player, name)
		if type(name) == "string" and string.lower(name) == "end" then
			EventService.endEvent()
			return
		end
		local def = EventConfig.find(name)
		EventService.startEvent(def and def.id or nil)
	end,
	-- quests: fill every daily quest so claiming can be tested.
	quests = function(player)
		QuestService.sendState(player) -- rolls the day's quests over first if needed
		local data = PlayerDataStore.get(player)
		if data and data.quests then
			for _, quest in data.quests.list do
				quest.progress = quest.target
			end
			QuestService.sendState(player)
		end
	end,
	-- streak <n>: set the task QTE streak (multiplier preview / pill testing).
	streak = function(player, amount)
		MogScoreService.setStreak(player, tonumber(amount) or 0)
	end,
	-- tutorial reset: restart the onboarding tutorial from step 1.
	tutorial = function(player, sub)
		if sub == nil or (type(sub) == "string" and string.lower(sub) == "reset") then
			TutorialService.reset(player)
		end
	end,
	-- mogcheck <name>: start a Mog Check with that player now (no invite, no distance check).
	mogcheck = function(player, name)
		if type(name) ~= "string" or name == "" then
			return
		end
		local needle = string.lower(name)
		for _, other in game:GetService("Players"):GetPlayers() do
			if other ~= player and (string.lower(other.Name):sub(1, #needle) == needle or string.lower(other.DisplayName):sub(1, #needle) == needle) then
				MogCheckService.start(player, other)
				return
			end
		end
		warn("[dev] mogcheck: no other player matches " .. name)
	end,
	dump = function(player)
		local data = PlayerDataStore.get(player)
		if data then
			print(("[dev] %s clout=%.1f mog=%.1f asc=%d inv=%d equipped=[%s]"):format(
				player.Name,
				data.clout,
				data.mogScore,
				data.ascensions,
				#data.inventory,
				table.concat(data.equipped, ", ")
			))
		end
	end,
}

-- Retention / monetization (lazy so this file's require list stays short).
local function server(folder: string, name: string): any
	return require(script.Parent.Parent:WaitForChild(folder):WaitForChild(name) :: ModuleScript)
end
-- spin [n|reset|<segmentIndex>!]: "spin 5" banks 5 spins, "spin reset" makes the
-- free spin ready, "spin 10!" spins now and forces segment 10 (MEGA).
commands.spin = function(player, arg)
	local SpinService = server("Progression", "SpinService")
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	if arg == "reset" then
		data.lastFreeSpin = 0
		data.pendingSpin = 0
		SpinService.sendState(player)
	elseif type(arg) == "string" and string.match(arg, "^%d+!$") then
		data.spins += 1
		SpinService.spin(player, tonumber(string.sub(arg, 1, -2)))
	else
		SpinService.addSpins(player, tonumber(arg) or 1)
	end
end
-- playtime [minutes]: fast-forward this session's gift timers (default 60).
commands.playtime = function(player, minutes)
	server("Progression", "PlaytimeService").skip(player, tonumber(minutes) or 60)
end
-- code <text> | code reset: redeem without the rate limit, or forget redeemed codes.
commands.code = function(player, text)
	local data = PlayerDataStore.get(player)
	if text == "reset" and data then
		data.redeemedCodes = {}
		print("[dev] redeemed codes cleared")
		return
	end
	print("[dev] code:", server("Progression", "CodeService").redeem(player, text))
end
-- pass <key> [on|off|clear]: fake gamepass ownership (DoubleClout, VIP, AutoGrind, ExtraSlot, Lucky).
commands.pass = function(player, key, mode)
	local on: boolean? = true
	if mode == "off" then
		on = false
	elseif mode == "clear" then
		on = nil
	end
	server("Monetization", "GamepassService").devSet(player, key, on)
end
-- index [n]: mark the first n Auras (default all) discovered, to test milestones.
commands.index = function(player, count)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	local AuraCatalog = require(ReplicatedStorage.Shared.Config.AuraCatalog)
	local ids = {}
	for id, def in AuraCatalog do
		if type(def) == "table" then
			table.insert(ids, id)
		end
	end
	table.sort(ids)
	for i = 1, math.min(tonumber(count) or #ids, #ids) do
		data.discovered[ids[i]] = true
	end
	server("Progression", "IndexRewardService").check(player)
	InventoryService.sendInventory(player)
end

-- mogoff [start|end|win]: start the MOG OFF boss now (default), abort it (no rewards),
-- or knock the boss to 0 HP mid-fight (credited to you) to test the victory payout.
commands.mogoff = function(player, sub)
	local MogOffService = server("Events", "MogOffService")
	sub = if type(sub) == "string" then string.lower(sub) else "start"
	if sub == "end" or sub == "stop" then
		MogOffService.stop()
	elseif sub == "win" then
		MogOffService.devWin(player)
	else
		MogOffService.start(true)
	end
end

-- pet <petId|all|egg> [n]: grant a pet ("pet sigma_seal"), one of every pet
-- ("pet all"), or hatch n free eggs ("pet egg mogger 3"); "pet clear" wipes pets.
commands.pet = function(player, arg, extra, count)
	local PetService = server("Pets", "PetService")
	local PetConfig = require(ReplicatedStorage.Shared.Config.PetConfig)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	if arg == "clear" then
		data.pets, data.equippedPets = {}, {}
		player:SetAttribute("EquippedPets", "")
		PetService.sendState(player)
	elseif arg == "all" then
		for _, petId in PetConfig.order do
			PetService.grantPet(player, petId)
		end
	elseif arg == "egg" then
		local egg = PetConfig.getEgg(extra) or PetConfig.getEgg("bro")
		PetService.hatch(player, egg.id, math.clamp(tonumber(count) or 1, 1, 10))
	elseif PetConfig.get(arg) then
		for _ = 1, math.clamp(tonumber(extra) or 1, 1, 20) do
			PetService.grantPet(player, arg)
		end
	else
		print("[dev] pet ids: " .. table.concat(PetConfig.order, ", "))
	end
end

devCommandRemote.OnServerEvent:Connect(function(player, name, ...)
	local command = commands[name]
	if command then
		command(player, ...)
	end
end)

return {}
