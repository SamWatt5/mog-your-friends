-- Reshapes/relights a player's character to match their current Mog
-- Score tier (see TierConfig). No custom meshes/assets needed: a slight
-- body scale increase, a tier-colored Highlight glow, and a PointLight
-- that gets brighter each tier, with sparkle VFX only at the top tier.
--
-- Doesn't duplicate TierConfig's getTierName logic into that shared
-- file -- just walks the list locally -- to avoid touching a file the
-- GUI work is also landing changes in.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local TierConfig = require(ReplicatedStorage.Shared.Config.TierConfig)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)

local AvatarMorphService = {}

-- One color per TierConfig entry, in the same order: drab grey -> gold.
local TIER_COLORS = {
	Color3.fromRGB(120, 120, 120), -- Chopped
	Color3.fromRGB(150, 170, 150), -- Mewing Mid
	Color3.fromRGB(110, 190, 130), -- Gym Pilled
	Color3.fromRGB(80, 160, 230), -- Looksmaxxer
	Color3.fromRGB(170, 90, 230), -- Sigma
	Color3.fromRGB(230, 60, 90), -- Mogger
	Color3.fromRGB(255, 200, 40), -- Rizzler God
}

local MAX_SCALE_BONUS = 0.12 -- total extra height/width by the final tier

local function getTierIndex(mogScore: number): number
	local index = 1
	for i, tier in TierConfig.tiers do
		if mogScore >= tier.minScore then
			index = i
		end
	end
	return index
end

local function setScale(humanoid: Humanoid, tierIndex: number, tierCount: number)
	local fraction = (tierIndex - 1) / math.max(tierCount - 1, 1)
	local bonus = 1 + MAX_SCALE_BONUS * fraction

	local heightScale = humanoid:FindFirstChild("BodyHeightScale") :: NumberValue?
	local widthScale = humanoid:FindFirstChild("BodyWidthScale") :: NumberValue?
	if heightScale then
		heightScale.Value = bonus
	end
	if widthScale then
		widthScale.Value = 1 + (bonus - 1) * 0.5
	end
end

local function setGlow(character: Model, tierIndex: number, tierCount: number)
	local color = TIER_COLORS[tierIndex] or TIER_COLORS[1]
	local fraction = (tierIndex - 1) / math.max(tierCount - 1, 1)

	local highlight = character:FindFirstChild("MogAura") :: Highlight?
	if not highlight then
		highlight = Instance.new("Highlight")
		highlight.Name = "MogAura"
		highlight.Parent = character
	end
	highlight.OutlineColor = color
	highlight.FillColor = color
	highlight.FillTransparency = 1 - (0.05 + 0.35 * fraction)
	highlight.OutlineTransparency = 0

	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not rootPart then
		return
	end

	local light = rootPart:FindFirstChild("MogAuraLight") :: PointLight?
	if not light then
		light = Instance.new("PointLight")
		light.Name = "MogAuraLight"
		light.Parent = rootPart
	end
	light.Color = color
	light.Brightness = 1 + 3 * fraction
	light.Range = 4 + 6 * fraction

	local isMaxTier = tierIndex == tierCount
	local sparkle = rootPart:FindFirstChild("MogAuraSparkle") :: ParticleEmitter?
	if isMaxTier then
		if not sparkle then
			sparkle = Instance.new("ParticleEmitter")
			sparkle.Name = "MogAuraSparkle"
			sparkle.Parent = rootPart
			sparkle.Rate = 12
			sparkle.Lifetime = NumberRange.new(0.6, 1.2)
			sparkle.Speed = NumberRange.new(2, 4)
			sparkle.Size = NumberSequence.new(0.3)
		end
		sparkle.Color = ColorSequence.new(color)
	elseif sparkle then
		sparkle:Destroy()
	end
end

function AvatarMorphService.refresh(player: Player)
	local data = PlayerDataStore.get(player)
	local character = player.Character
	if not data or not character then
		return
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end

	local tierIndex = getTierIndex(data.mogScore)
	local tierCount = #TierConfig.tiers

	setScale(humanoid, tierIndex, tierCount)
	setGlow(character, tierIndex, tierCount)
end

local function onCharacterAdded(player: Player)
	-- Data may not be loaded yet on the very first join; a couple
	-- retries covers the normal PlayerDataStore.load() race.
	task.defer(function()
		for _ = 1, 5 do
			if PlayerDataStore.get(player) then
				AvatarMorphService.refresh(player)
				return
			end
			task.wait(0.5)
		end
	end)
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(function()
		onCharacterAdded(player)
	end)
	if player.Character then
		onCharacterAdded(player)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)

-- PlayerAdded never fires for a player already in the game when this
-- connects (e.g. Studio's Play Solo test player), so cover that case too.
for _, player in Players:GetPlayers() do
	onPlayerAdded(player)
end

return AvatarMorphService
