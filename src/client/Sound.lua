-- 2D UI sound effects + lobby music via the Audio API (AudioPlayer -> Wire ->
-- AudioDeviceOutput), per Roblox's current audio guidance. Generic UI ids are
-- Roblox-published sounds (creator "Roblox", the Roblox_UI_* set, free for
-- any experience) or Roblox's licensed ProSoundEffects library; the custom
-- ones (hatch, legendary, tierUp, coin, battle, music) were generated with
-- ForgeGUI and uploaded by the game's creator account. Source MP3s live in
-- assets/forgegui/audio/.
--
-- Sound.play(name) is throttled per name (spammy hovers / counter ticks
-- don't stack) and goes through a global SFX volume (Sound.setSfxVolume).
-- A def with `layers` plays several sounds at once (purchase = coin + click).

local SoundService = game:GetService("SoundService")

local Sound = {}

-- cuts: sounds this one silences if they started in the last 0.15s (a
-- denied press shouldn't also play the generic click).
type Def = { id: number?, volume: number?, speed: number?, gap: number?, layers: { string }?, cuts: { string }? }

local SOUNDS: { [string]: Def } = {
	click = { id = 15675032796, volume = 0.5 }, -- Roblox_UI_Small_Click
	open = { id = 15675024286, volume = 0.4 }, -- Roblox_UI_Whoosh_01
	pop = { id = 15675055424, volume = 0.7 }, -- Roblox_UI_Cute_Pop
	reward = { id = 105520067542267, volume = 0.6 }, -- ForgeGUI sfx_hatch_reveal
	shake = { id = 101342780555479, volume = 0.6 }, -- ForgeGUI sfx_hatch_shake
	error = { id = 15675075163, volume = 0.5, gap = 0.12, cuts = { "click", "press" } }, -- Roblox_UI_Delete
	notify = { id = 15675085146, volume = 0.4 }, -- Roblox_UI_Indicator
	legendary = { id = 91517579295481, volume = 0.7 }, -- ForgeGUI sfx_legendary
	tierUp = { id = 85647461709099, volume = 0.6 }, -- ForgeGUI sfx_tier_up
	ascend = { id = 9042807093, volume = 0.7 }, -- APM "Let Me See That Fire (sting)"
	coin = { id = 73927075652048, volume = 0.5 }, -- ForgeGUI sfx_coin
	battleWin = { id = 127632506172333, volume = 0.6 }, -- ForgeGUI sfx_battle_win
	battleLose = { id = 102573087612762, volume = 0.6 }, -- ForgeGUI sfx_battle_lose

	-- Reaction layer (every action gets a sound).
	hover = { id = 15675059323, volume = 0.14, speed = 1.5, gap = 0.07 }, -- Roblox_UI_Bright_Click, pitched up
	press = { id = 15675032796, volume = 0.22, speed = 0.85, gap = 0.05 }, -- Roblox_UI_Small_Click, pitched down
	toggle = { id = 15675059323, volume = 0.4 }, -- Roblox_UI_Bright_Click
	tab = { id = 15675037413, volume = 0.35, gap = 0.08 }, -- Roblox_UI_Paper_Swipe
	close = { id = 15674975792, volume = 0.22, speed = 1.25 }, -- Roblox_UI_Whoosh_03
	swipe = { id = 15675046931, volume = 0.35 }, -- Roblox_UI_Sweep
	zone = { id = 15675028888, volume = 0.45, gap = 0.5 }, -- Roblox_UI_Whoosh_02
	teleport = { id = 15675012262, volume = 0.5, gap = 0.3 }, -- Roblox_UI_Whoosh_04
	tick = { id = 15675032796, volume = 0.16, speed = 1.7, gap = 0.07 }, -- Roblox_UI_Small_Click, high
	chaChingBell = { id = 15675043410, volume = 0.35 }, -- Roblox_UI_Tonal_Stinger
	purchase = { layers = { "coin", "chaChingBell" } }, -- "cha-ching"
	thud = { id = 9113437465, volume = 0.55, gap = 0.1 }, -- ProSoundEffects "Big Thuds Wall Impact 1"
	goodbye = { id = 15675081158, volume = 0.35 }, -- Roblox_UI_Cute_Goodbye (decline)
}

local DEFAULT_GAP = 0.04

local MUSIC = { id = 123019067452355, volume = 0.25 } -- ForgeGUI music_lobby (90s loop)

local folder = Instance.new("Folder")
folder.Name = "UISounds"
folder.Parent = SoundService

local output = Instance.new("AudioDeviceOutput")
output.Parent = folder

local players: { [string]: AudioPlayer } = {}
local lastPlayed: { [string]: number } = {}
local sfxVolume = 1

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
	if def.id then
		local player = makePlayer(name, def.id, (def.volume or 0.5) * sfxVolume)
		if def.speed then
			player.PlaybackSpeed = def.speed
		end
		players[name] = player
	end
end

local music = makePlayer("Music", MUSIC.id, MUSIC.volume)
music.Looping = true
music:Play()

function Sound.play(name: string)
	local def = SOUNDS[name]
	if not def then
		return
	end
	local now = os.clock()
	local last = lastPlayed[name]
	if last and now - last < (def.gap or DEFAULT_GAP) then
		return
	end
	lastPlayed[name] = now
	if def.cuts then
		for _, other in def.cuts do
			local started = lastPlayed[other]
			local player = players[other]
			if started and player and now - started < 0.15 then
				player:Stop()
			end
		end
	end
	if def.layers then
		for _, layer in def.layers do
			Sound.play(layer)
		end
		return
	end
	if sfxVolume <= 0 then
		return
	end
	local player = players[name]
	if player then
		player.TimePosition = 0
		player:Play()
	end
end

-- Global multiplier for every sound effect (music is separate). 0..1.
function Sound.setSfxVolume(volume: number)
	sfxVolume = math.clamp(volume, 0, 1)
	for name, player in players do
		player.Volume = (SOUNDS[name].volume or 0.5) * sfxVolume
	end
end

function Sound.getSfxVolume(): number
	return sfxVolume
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
