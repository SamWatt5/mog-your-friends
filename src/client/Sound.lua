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

local RunService = game:GetService("RunService")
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

type Track = { id: number, volume: number }

local MUSIC: Track = { id = 123019067452355, volume = 0.25 } -- ForgeGUI music_lobby (90s loop)

-- Per-area music + a quiet ambience bed (Sound.setZone, called by
-- World/ZoneClient). All of these come from Roblox's licensed libraries
-- (APM Music uploads by "APMOfficial", Pro Sound Effects uploads by
-- "ProSoundEffects"), free to use in any experience. MUSIC above is the
-- fallback: for unknown zones and for any zone track that fails to load.
local ZONE_AUDIO: { [string]: { music: Track, ambience: Track? } } = {
	plaza = {
		music = { id = 1839930857, volume = 0.22 }, -- APM "Sparkle Breeze (b)": carefree synth pop
		ambience = { id = 9112835068, volume = 0.12 }, -- PSE "Neighborhood Birds 2": morning birds, loop
	},
	gym = {
		music = { id = 1839970369, volume = 0.22 }, -- APM "Wild Out b": bass-heavy euphoric hip hop instrumental
		ambience = { id = 9112822695, volume = 0.1 }, -- PSE "Las Vegas Traffic 3": 4 PM traffic + footsteps, loop
	},
	spa = {
		music = { id = 1840718487, volume = 0.22 }, -- APM "Chilled (Ol)"
		ambience = { id = 9119647236, volume = 0.14 }, -- PSE "Stream Small River 1": flowing water
	},
	summit = {
		music = { id = 1840089632, volume = 0.22 }, -- APM "The Pinnacle A"
		ambience = { id = 9113286969, volume = 0.16 }, -- PSE "Barstow Wind Light Blustery Low Howl 2"
	},
}

local FADE_TIME = 1.5 -- crossfade length (s)
local LOAD_TIMEOUT = 20 -- s before a zone track that hasn't loaded falls back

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

-- Music + ambience -----------------------------------------------------------
-- One lazily created, looping AudioPlayer per track id. Each has a fade
-- gain (0..1) that a Heartbeat loop moves toward its target at 1/FADE_TIME
-- per second; Volume = track volume * gain * channel volume. Switching
-- zones sets the new track's target to 1 and every other track's to 0, so
-- the gains of one channel never sum above 1 (no two tracks at full
-- volume, even when zones change mid-fade). Faded-out players are stopped.

type Channel = "music" | "ambience"
type Fader = { player: AudioPlayer, track: Track, channel: Channel, gain: number, target: number }

local faders: { [number]: Fader } = {}
local current: { [Channel]: number? } = {}
local failed: { [number]: boolean } = {} -- track ids that failed to load
local musicEnabled = true
local ambienceVolume = 1
local currentZone: string? = nil
local zoneSet = false
local fadeConnection: RBXScriptConnection? = nil
local refresh: () -> ()

local function channelVolume(channel: Channel): number
	if channel == "music" then
		return if musicEnabled then 1 else 0
	end
	return ambienceVolume
end

local function applyVolume(f: Fader)
	f.player.Volume = f.track.volume * f.gain * channelVolume(f.channel)
end

local function step(dt: number)
	local busy = false
	local delta = dt / FADE_TIME
	for id, f in faders do
		if f.gain ~= f.target then
			if f.gain < f.target then
				f.gain = math.min(f.target, f.gain + delta)
			else
				f.gain = math.max(f.target, f.gain - delta)
			end
			applyVolume(f)
			busy = busy or f.gain ~= f.target
		end
		if f.gain <= 0 and f.target <= 0 and f.player.IsPlaying then
			f.player:Stop()
		end
	end
	if not busy and fadeConnection then
		fadeConnection:Disconnect()
		fadeConnection = nil
	end
end

local function startFading()
	if not fadeConnection then
		fadeConnection = RunService.Heartbeat:Connect(step)
	end
end

local function getFader(track: Track, channel: Channel): Fader
	local f = faders[track.id]
	if not f then
		local player = makePlayer(channel .. "_" .. track.id, track.id, 0)
		player.Looping = true
		f = { player = player, track = track, channel = channel, gain = 0, target = 0 }
		faders[track.id] = f
		-- A track that never loads (moderated / offline) is swapped for the
		-- lobby loop (music) or silence (ambience).
		task.spawn(function()
			local started = os.clock()
			while not player.IsReady and os.clock() - started < LOAD_TIMEOUT do
				task.wait(0.5)
			end
			if not player.IsReady and track.id ~= MUSIC.id then
				failed[track.id] = true
				if current[channel] == track.id then
					refresh()
				end
			end
		end)
	end
	return f
end

-- Point a channel at a track (nil = silence) and fade everything else out.
local function setChannel(channel: Channel, track: Track?)
	local wanted = track and track.id
	current[channel] = wanted
	for id, f in faders do
		if f.channel == channel and id ~= wanted then
			f.target = 0
		end
	end
	if track and channelVolume(channel) > 0 then
		local f = getFader(track, channel)
		f.target = 1
		if not f.player.IsPlaying then
			f.player:Play()
		end
	end
	startFading()
end

local function musicFor(zoneId: string?): Track
	local def = zoneId and ZONE_AUDIO[zoneId]
	if def and not failed[def.music.id] then
		return def.music
	end
	return MUSIC
end

local function ambienceFor(zoneId: string?): Track?
	local def = zoneId and ZONE_AUDIO[zoneId]
	local amb = def and def.ambience
	if amb and not failed[amb.id] then
		return amb
	end
	return nil
end

function refresh()
	setChannel("music", if musicEnabled then musicFor(currentZone) else nil)
	setChannel("ambience", if ambienceVolume > 0 then ambienceFor(currentZone) else nil)
end

-- Crossfade (FADE_TIME) music and ambience to an area's tracks. Unknown
-- ids get the lobby music and no ambience. Safe to call repeatedly.
function Sound.setZone(zoneId: string?)
	zoneSet = true
	if zoneId == currentZone and (current.music ~= nil or not musicEnabled) then
		return
	end
	currentZone = zoneId
	refresh()
end

function Sound.getZone(): string?
	return currentZone
end

function Sound.setMusicEnabled(on: boolean)
	if on == musicEnabled then
		return
	end
	musicEnabled = on
	for _, f in faders do
		if f.channel == "music" then
			applyVolume(f)
		end
	end
	setChannel("music", if on then musicFor(currentZone) else nil)
end

function Sound.isMusicEnabled(): boolean
	return musicEnabled
end

-- Multiplier for the ambience beds (separate from music and SFX). 0..1.
function Sound.setAmbienceVolume(volume: number)
	local was = ambienceVolume
	ambienceVolume = math.clamp(volume, 0, 1)
	for _, f in faders do
		if f.channel == "ambience" then
			applyVolume(f)
		end
	end
	if (was > 0) ~= (ambienceVolume > 0) then
		setChannel("ambience", if ambienceVolume > 0 then ambienceFor(currentZone) else nil)
	end
end

function Sound.getAmbienceVolume(): number
	return ambienceVolume
end

-- Warm the other areas' tracks in the background (creating the
-- AudioPlayer starts its download) so a later crossfade isn't waiting on it.
task.delay(5, function()
	for _, def in ZONE_AUDIO do
		getFader(def.music, "music")
		if def.ambience then
			getFader(def.ambience, "ambience")
		end
	end
end)

-- Nothing called setZone (e.g. ZoneClient failed to load): play the lobby
-- loop so the game isn't silent.
task.delay(3, function()
	if not zoneSet then
		Sound.setZone(nil)
	end
end)

return Sound
