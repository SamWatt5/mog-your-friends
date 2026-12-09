-- Shows each equipped Aura as a particle effect around the character, so
-- other players can see (and want) what you've got. Rarer Auras emit
-- more and bigger particles; mutations recolor them (Rainbow cycles).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AuraUtil = require(ReplicatedStorage.Shared.AuraUtil)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)
local MutationConfig = require(ReplicatedStorage.Shared.Config.MutationConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local InventoryService = require(script.Parent.InventoryService)

local AuraVisualService = {}

local ATTACHMENT_NAME = "AuraFX"

local RAINBOW = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 80, 80)),
	ColorSequenceKeypoint.new(0.2, Color3.fromRGB(255, 200, 60)),
	ColorSequenceKeypoint.new(0.4, Color3.fromRGB(90, 230, 110)),
	ColorSequenceKeypoint.new(0.6, Color3.fromRGB(70, 170, 255)),
	ColorSequenceKeypoint.new(0.8, Color3.fromRGB(170, 90, 255)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 80, 200)),
})

local function colorFor(itemId: string): ColorSequence
	local def, mutation = AuraUtil.parse(itemId)
	if mutation == "Rainbow" then
		return RAINBOW
	elseif mutation then
		return ColorSequence.new(MutationConfig.byName[mutation].color)
	end
	return ColorSequence.new(def and RarityConfig[def.rarity].color or Color3.new(1, 1, 1))
end

local function buildEmitter(itemId: string, slot: number): ParticleEmitter?
	local def, mutation = AuraUtil.parse(itemId)
	if not def then
		return nil
	end
	local rank = AuraUtil.rarityIndex(def.rarity) -- 1..6

	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "Aura" .. slot
	emitter.Texture = def.particle
	emitter.Color = colorFor(itemId)
	emitter.LightEmission = 0.8
	emitter.Rate = 3 + rank * 3 + (mutation and 6 or 0)
	emitter.Lifetime = NumberRange.new(0.8, 1.6)
	emitter.Speed = NumberRange.new(0.5, 1.5 + rank * 0.3)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.RotSpeed = NumberRange.new(-90, 90)
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15 + rank * 0.05),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.LockedToPart = false
	return emitter
end

function AuraVisualService.refresh(player: Player)
	local data = PlayerDataStore.get(player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not data or not root then
		return
	end

	local old = root:FindFirstChild(ATTACHMENT_NAME)
	if old then
		old:Destroy()
	end

	local attachment = Instance.new("Attachment")
	attachment.Name = ATTACHMENT_NAME
	for slot, itemId in data.equipped do
		local emitter = buildEmitter(itemId, slot)
		if emitter then
			emitter.Parent = attachment
		end
	end
	attachment.Parent = root
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(function(character)
		character:WaitForChild("HumanoidRootPart", 10)
		AuraVisualService.refresh(player)
	end)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	onPlayerAdded(player)
end

InventoryService.onEquippedChanged(AuraVisualService.refresh)

return AuraVisualService
