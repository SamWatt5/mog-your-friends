-- 2D UI sound effects via the Audio API (AudioPlayer -> Wire ->
-- AudioDeviceOutput), per Roblox's current audio guidance. All ids are
-- Roblox- or APM-published sounds, which are public and usable in any
-- experience (user-uploaded audio usually isn't).

local SoundService = game:GetService("SoundService")

local Sound = {}

local SOUNDS = {
	click = { id = 15675032796, volume = 0.5 }, -- Roblox_UI_Small_Click
	open = { id = 15675024286, volume = 0.4 }, -- Roblox_UI_Whoosh_01
	pop = { id = 15675055424, volume = 0.7 }, -- Roblox_UI_Cute_Pop
	reward = { id = 15675043410, volume = 0.6 }, -- Roblox_UI_Tonal_Stinger
	shake = { id = 15675046931, volume = 0.6 }, -- Roblox_UI_Sweep
	error = { id = 15675075163, volume = 0.5 }, -- Roblox_UI_Delete
	notify = { id = 15675085146, volume = 0.4 }, -- Roblox_UI_Indicator
	legendary = { id = 9042536620, volume = 0.7 }, -- APM "Feud Warrior - Hit"
	tierUp = { id = 9043525845, volume = 0.6 }, -- APM "Put the Work In (sting a)"
	ascend = { id = 9042807093, volume = 0.7 }, -- APM "Let Me See That Fire (sting)"
}

local folder = Instance.new("Folder")
folder.Name = "UISounds"
folder.Parent = SoundService

local output = Instance.new("AudioDeviceOutput")
output.Parent = folder

local players: { [string]: AudioPlayer } = {}

for name, def in SOUNDS do
	local player = Instance.new("AudioPlayer")
	player.Name = name
	player.Asset = "rbxassetid://" .. def.id
	player.Volume = def.volume
	player.Parent = folder

	local wire = Instance.new("Wire")
	wire.SourceInstance = player
	wire.TargetInstance = output
	wire.Parent = player

	players[name] = player
end

function Sound.play(name: string)
	local player = players[name]
	if player then
		player.TimePosition = 0
		player:Play()
	end
end

return Sound
