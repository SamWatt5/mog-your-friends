-- Mog Minions (pets): hatching, inventory, equipping, selling, boosts.
--
-- Saved data (PlayerDataStore DEFAULT_DATA):
--   data.pets         = { { uid = "12", petId = "sigma_seal" }, ... }
--   data.equippedPets = { uid, ... }  (at most PetConfig.MAX_EQUIPPED)
--   data.petSeq       = last uid handed out
--   data.petIndex     = { [petId] = true } discovered pets
--
-- Remotes:
--   client HatchPet(eggId, count)      count 1 or 3; costs egg.cloutCost each
--   server PetHatched(eggId, results)  results = { { uid, petId, rarity, isNew, equipped } }
--   client RequestPets()
--   server PetsUpdated(state)          { pets, equipped, max, maxPets, taskMultiplier, cloutMultiplier, index }
--   client EquipPet(uid, on?)          on true/false/nil = equip/unequip/toggle; EquipPet("best") = Equip Best
--   client SellPet(uid | { uid })      unequipped only; pays PetConfig.SELL_VALUE[rarity]
--
-- The equipped pet ids are mirrored to the Player attribute "EquippedPets"
-- ("sigma_seal,gym_rat"), which every client reads to build and animate
-- the followers locally (client/Pets/PetFollow): no per-frame replication.
-- Templates live in ReplicatedStorage.PetTemplates (PetModels).
--
-- Hatching uses PetConfig.odds(eggId), the same table PetPanel shows.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local PetConfig = require(ReplicatedStorage.Shared.Config.PetConfig)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local CurrencyService = require(script.Parent.Parent.Currency.CurrencyService)
local AnnouncementService = require(script.Parent.Parent.Social.AnnouncementService)
local QuestService = require(script.Parent.Parent.Progression.QuestService)
local PetBoosts = require(script.Parent.PetBoosts)
local PetModels = require(script.Parent.PetModels)

local PetService = {}

local HATCH_COOLDOWN = 1.2 -- seconds; also paces the client's hatch animation
local ACTION_COOLDOWN = 0.12
local MAX_SELL_BATCH = 200
local ANNOUNCE_FROM = table.find(RarityConfig.order, "Epic") or 4

local hatchRemote = Net.get("HatchPet")
local hatchedRemote = Net.get("PetHatched")
local updatedRemote = Net.get("PetsUpdated")
local equipRemote = Net.get("EquipPet")
local sellRemote = Net.get("SellPet")
local requestRemote = Net.get("RequestPets")

local rng = Random.new()
local lastHatch: { [Player]: number } = {}
local lastAction: { [Player]: number } = {}

local function rarityIndex(rarity: string): number
	return table.find(RarityConfig.order, rarity) or 1
end

-- Older saves / hand-edited data: drop unknown pets, dangling or duplicate
-- equips, and anything over the caps.
local function sanitize(data)
	if type(data.pets) ~= "table" then
		data.pets = {}
	end
	if type(data.equippedPets) ~= "table" then
		data.equippedPets = {}
	end
	if type(data.petIndex) ~= "table" then
		data.petIndex = {}
	end
	if type(data.petSeq) ~= "number" then
		data.petSeq = 0
	end
	local clean, owned = {}, {}
	for _, pet in data.pets do
		if type(pet) == "table" and type(pet.uid) == "string" and PetConfig.get(pet.petId) and not owned[pet.uid] then
			owned[pet.uid] = true
			table.insert(clean, { uid = pet.uid, petId = pet.petId })
			local n = tonumber(pet.uid)
			if n and n > data.petSeq then
				data.petSeq = n
			end
		end
	end
	data.pets = clean
	local equipped, seen = {}, {}
	for _, uid in data.equippedPets do
		if owned[uid] and not seen[uid] and #equipped < PetConfig.MAX_EQUIPPED then
			seen[uid] = true
			table.insert(equipped, uid)
		end
	end
	data.equippedPets = equipped
end

local function findPet(data, uid: any): (number?, any)
	if type(uid) ~= "string" then
		return nil, nil
	end
	for i, pet in data.pets do
		if pet.uid == uid then
			return i, pet
		end
	end
	return nil, nil
end

local function isEquipped(data, uid: string): boolean
	return table.find(data.equippedPets, uid) ~= nil
end

local function refreshIncome(player: Player)
	-- Lazy: FarmingService requires half the server.
	local ok, FarmingService = pcall(require, script.Parent.Parent.Farming.FarmingService)
	if ok and FarmingService and FarmingService.sendRates then
		task.spawn(FarmingService.sendRates, player)
	end
end

function PetService.sendState(player: Player)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	local taskMultiplier, cloutMultiplier = PetConfig.multipliers(PetBoosts.equippedIds(data))
	updatedRemote:FireClient(player, {
		pets = data.pets,
		equipped = data.equippedPets,
		max = PetConfig.MAX_EQUIPPED,
		maxPets = PetConfig.MAX_PETS,
		taskMultiplier = taskMultiplier,
		cloutMultiplier = cloutMultiplier,
		index = data.petIndex,
	})
end

-- Call after any change to equippedPets.
local function equippedChanged(player: Player, data)
	player:SetAttribute("EquippedPets", table.concat(PetBoosts.equippedIds(data), ","))
	PetService.sendState(player)
	refreshIncome(player)
end

function PetService.getTaskMultiplier(player: Player): number
	local data = PlayerDataStore.get(player)
	return if data then PetBoosts.taskMultiplier(data) else 1
end

function PetService.getCloutMultiplier(player: Player): number
	local data = PlayerDataStore.get(player)
	return if data then PetBoosts.cloutMultiplier(data) else 1
end

local function rollPet(eggId: string): string?
	local odds = PetConfig.odds(eggId)
	if #odds == 0 then
		return nil
	end
	local roll = rng:NextNumber() * 100
	local cumulative = 0
	for _, entry in odds do
		cumulative += entry.percent
		if roll < cumulative then
			return entry.petId
		end
	end
	return odds[#odds].petId
end

-- Adds one pet (no payment). Auto-equips into a free slot. Returns the
-- result row PetHatched sends, or nil when the pet is unknown / no room.
local function addPet(player: Player, data, petId: string)
	local def = PetConfig.get(petId)
	if not def or #data.pets >= PetConfig.MAX_PETS then
		return nil
	end
	data.petSeq += 1
	local uid = tostring(data.petSeq)
	table.insert(data.pets, { uid = uid, petId = petId })
	local isNew = not data.petIndex[petId]
	data.petIndex[petId] = true
	local equipped = false
	if #data.equippedPets < PetConfig.MAX_EQUIPPED then
		table.insert(data.equippedPets, uid)
		equipped = true
	end
	return { uid = uid, petId = petId, rarity = def.rarity, isNew = isNew, equipped = equipped }
end

-- Grants a specific pet (dev command, rewards, codes). Returns its uid.
function PetService.grantPet(player: Player, petId: string): string?
	local data = PlayerDataStore.get(player)
	if not data then
		return nil
	end
	local result = addPet(player, data, petId)
	if not result then
		return nil
	end
	hatchedRemote:FireClient(player, "gift", { result })
	equippedChanged(player, data)
	return result.uid
end

-- Hatches `count` pets from an egg without charging (callers handle payment).
function PetService.hatch(player: Player, eggId: string, count: number): boolean
	local egg = PetConfig.getEgg(eggId)
	local data = PlayerDataStore.get(player)
	if not egg or not data then
		return false
	end
	local results = {}
	for _ = 1, count do
		local petId = rollPet(egg.id)
		local result = petId and addPet(player, data, petId)
		if result then
			table.insert(results, result)
			local def = PetConfig.get(result.petId)
			if def and rarityIndex(def.rarity) >= ANNOUNCE_FROM then
				local info = RarityConfig[def.rarity]
				AnnouncementService.announce(
					("%s hatched a %s %s!"):format(player.DisplayName, string.upper(def.rarity), def.name),
					info and info.color or nil
				)
			end
		end
	end
	if #results == 0 then
		return false
	end
	hatchedRemote:FireClient(player, egg.id, results)
	QuestService.track(player, "petHatch", #results)
	equippedChanged(player, data)
	return true
end

hatchRemote.OnServerEvent:Connect(function(player, eggId, count)
	local egg = PetConfig.getEgg(eggId)
	if not egg or (count ~= 1 and count ~= 3) then
		return
	end
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	local now = os.clock()
	if now - (lastHatch[player] or 0) < HATCH_COOLDOWN then
		return
	end
	if #data.pets + count > PetConfig.MAX_PETS then
		AnnouncementService.notify(player, ("Pet storage full (%d)! Sell some pets first."):format(PetConfig.MAX_PETS), "error")
		return
	end
	if not CurrencyService.spendClout(player, egg.cloutCost * count) then
		AnnouncementService.notify(player, "Not enough Clout!", "error")
		return
	end
	lastHatch[player] = now
	PetService.hatch(player, egg.id, count)
end)

local function equipBest(data)
	local ranked = table.clone(data.pets)
	table.sort(ranked, function(a, b)
		local sa, sb = PetConfig.score(a.petId), PetConfig.score(b.petId)
		if sa ~= sb then
			return sa > sb
		end
		return a.uid < b.uid
	end)
	local equipped = {}
	for i = 1, math.min(PetConfig.MAX_EQUIPPED, #ranked) do
		table.insert(equipped, ranked[i].uid)
	end
	data.equippedPets = equipped
end

equipRemote.OnServerEvent:Connect(function(player, uid, on)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	local now = os.clock()
	if now - (lastAction[player] or 0) < ACTION_COOLDOWN then
		return
	end
	lastAction[player] = now

	if uid == "best" then
		equipBest(data)
		equippedChanged(player, data)
		return
	end
	if on ~= nil and type(on) ~= "boolean" then
		return
	end
	local index = findPet(data, uid)
	if not index then
		return
	end
	local slot = table.find(data.equippedPets, uid)
	local want = if on == nil then slot == nil else on
	if want and not slot then
		if #data.equippedPets >= PetConfig.MAX_EQUIPPED then
			AnnouncementService.notify(player, ("You can only equip %d pets."):format(PetConfig.MAX_EQUIPPED), "error")
			PetService.sendState(player)
			return
		end
		table.insert(data.equippedPets, uid)
	elseif not want and slot then
		table.remove(data.equippedPets, slot)
	else
		return
	end
	equippedChanged(player, data)
end)

sellRemote.OnServerEvent:Connect(function(player, arg)
	local data = PlayerDataStore.get(player)
	if not data then
		return
	end
	local now = os.clock()
	if now - (lastAction[player] or 0) < ACTION_COOLDOWN then
		return
	end
	lastAction[player] = now

	local uids = {}
	if type(arg) == "string" then
		uids[arg] = true
	elseif type(arg) == "table" then
		local n = 0
		for _, uid in arg do
			n += 1
			if n > MAX_SELL_BATCH then
				break
			end
			if type(uid) == "string" then
				uids[uid] = true
			end
		end
	else
		return
	end

	local earned, sold = 0, 0
	for i = #data.pets, 1, -1 do
		local pet = data.pets[i]
		if uids[pet.uid] and not isEquipped(data, pet.uid) then
			local def = PetConfig.get(pet.petId)
			earned += def and PetConfig.SELL_VALUE[def.rarity] or 0
			sold += 1
			table.remove(data.pets, i)
		end
	end
	if sold == 0 then
		return
	end
	if earned > 0 then
		CurrencyService.addClout(player, earned)
	end
	AnnouncementService.notify(player, ("Sold %d pet%s for %d Clout"):format(sold, if sold == 1 then "" else "s", earned), "success")
	PetService.sendState(player)
end)

requestRemote.OnServerEvent:Connect(PetService.sendState)

PlayerDataStore.onLoaded(function(player, data)
	sanitize(data)
	player:SetAttribute("EquippedPets", table.concat(PetBoosts.equippedIds(data), ","))
	PetService.sendState(player)
end)

Players.PlayerRemoving:Connect(function(player)
	lastHatch[player] = nil
	lastAction[player] = nil
end)

PetModels.build()

return PetService
