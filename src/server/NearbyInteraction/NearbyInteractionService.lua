-- Gives every character a ProximityPrompt so nearby players can interact
-- with them. The server never decides what the interaction *is* -- it
-- just tells the triggering player's client who they targeted, and the
-- client's menu fires whichever RequestBattle/RequestRhythmBattle/
-- RequestTrade remote the player actually picks.

local ProximityPromptService = game:GetService("ProximityPromptService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)

local PROMPT_NAME = "MogInteract"
local MAX_ACTIVATION_DISTANCE = 10

local showInteractMenuRemote = Net.get("ShowInteractMenu")

local function attachPrompt(character: Model)
	local root = character:WaitForChild("HumanoidRootPart")
	if root:FindFirstChild(PROMPT_NAME) then
		return
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = PROMPT_NAME
	prompt.ActionText = "Interact"
	prompt.ObjectText = character.Name
	prompt.MaxActivationDistance = MAX_ACTIVATION_DISTANCE
	prompt.RequiresLineOfSight = false
	prompt.Parent = root
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(attachPrompt)
	if player.Character then
		attachPrompt(player.Character)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)

-- PlayerAdded never fires for a player already in the game when this
-- connects (e.g. Studio's Play Solo test player), so cover that case too.
for _, player in Players:GetPlayers() do
	onPlayerAdded(player)
end

ProximityPromptService.PromptTriggered:Connect(function(prompt, triggeringPlayer)
	if prompt.Name ~= PROMPT_NAME then
		return
	end

	local root = prompt.Parent
	local character = root and root.Parent
	local targetPlayer = character and Players:GetPlayerFromCharacter(character)
	if not targetPlayer or targetPlayer == triggeringPlayer then
		return
	end

	showInteractMenuRemote:FireClient(triggeringPlayer, targetPlayer.UserId)
end)

return {}
