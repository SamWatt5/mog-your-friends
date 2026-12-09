-- 2D UI sound effects + lobby music via the Audio API (AudioPlayer -> Wire ->
-- AudioDeviceOutput), per Roblox's current audio guidance. Generic UI ids are
-- Roblox-published sounds (public, usable in any experience); the custom ones
-- (hatch, legendary, tierUp, coin, battle, music) were generated with ForgeGUI
-- and uploaded by the game's creator account. Source MP3s live in
-- assets/forgegui/audio/.

local SoundService = game:GetService("SoundService")

local Sound = {}

local SOUNDS = {
	click = { id = 15675032796, volume = 0.5 }, -- Roblox_UI_Small_Click
	open = { id = 15675024286, volume = 0.4 }, -- Roblox_UI_Whoosh_01
	pop = { id = 15675055424, volume = 0.7 }, -- Roblox_UI_Cute_Pop
	reward = { id = 105520067542267, volume = 0.6 }, -- ForgeGUI sfx_hatch_reveal
	shake = { id = 101342780555479, volume = 0.6 }, -- ForgeGUI sfx_hatch_shake
	error = { id = 15675075163, volume = 0.5 }, -- Roblox_UI_Delete
	notify = { id = 15675085146, volume = 0.4 }, -- Roblox_UI_Indicator
	legendary = { id = 91517579295481, volume = 0.7 }, -- ForgeGUI sfx_legendary
	tierUp = { id = 85647461709099, volume = 0.6 }, -- ForgeGUI sfx_tier_up
	ascend = { id = 9042807093, volume = 0.7 }, -- APM "Let Me See That Fire (sting)"
	coin = { id = 73927075652048, volume = 0.5 }, -- ForgeGUI sfx_coin
	battleWin = { id = 127632506172333, volume = 0.6 }, -- ForgeGUI sfx_battle_win
	battleLose = { id = 102573087612762, volume = 0.6 }, -- ForgeGUI sfx_battle_lose
}

local MUSIC = { id = 123019067452355, volume = 0.25 } -- ForgeGUI music_lobby (90s loop)

local folder = Instance.new("Folder")
folder.Name = "UISounds"
folder.Parent = SoundService

local output = Instance.new("AudioDeviceOutput")
output.Parent = folder

local players: { [string]: AudioPlayer } = {}

local function makePlayer(name: string, id: number, volume: number): AudioPlayer
	local player = Instance.new("AudioPlayer")
	player.Name = name
	player.Asset = "rbxassetid://" .. id
	player.Volume = volume
	player.Parent = folder

	local wire = Instance.new("Wire")
	wire.SourceInstance = player
	wire.TargetInstance = output
	wire.Parent = player

	return player
end

for name, def in SOUNDS do
	players[name] = makePlayer(name, def.id, def.volume)
end

local music = makePlayer("Music", MUSIC.id, MUSIC.volume)
music.Looping = true
music:Play()

function Sound.play(name: string)
	local player = players[name]
	if player then
		player.TimePosition = 0
		player:Play()
	end
end

function Sound.setMusicEnabled(on: boolean)
	if on then
		if not music.IsPlaying then
			music:Play()
		end
	else
		music:Stop()
	end
end

return Sound
