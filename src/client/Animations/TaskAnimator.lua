-- Plays task/emote animations on the local character.
--   TaskAnimator.play(key)  -- looping task animation; freezes movement while active
--   TaskAnimator.stop()     -- fades out the task animation and restores movement
--   TaskAnimator.emote(key) -- one-shot emote; does not freeze movement
-- Keys map to ids in Shared.Config.AnimationAssets; unknown/missing ids are no-ops.
-- Tracks are cached per Animator, so a respawn (new character/Animator) reloads them.
-- Works with both Motor6D and AnimationConstraint (Avatar Joint Upgrade) R15
-- joints, since everything goes through the Humanoid's Animator.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AnimationAssets = require(ReplicatedStorage.Shared.Config.AnimationAssets)

local FADE = 0.15
local player = Players.LocalPlayer

local TaskAnimator = {}

local cachedAnimator: Animator? = nil
local trackCache: { [string]: AnimationTrack } = {}
local currentTrack: AnimationTrack? = nil
local currentEmote: AnimationTrack? = nil

-- Movement freeze state: original values plus the Humanoid they belong to.
local frozenHumanoid: Humanoid? = nil
local savedMovement: { WalkSpeed: number, JumpPower: number, JumpHeight: number }? = nil

local function getHumanoid(): Humanoid?
	local character = player.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

local function getAnimator(): Animator?
	local humanoid = getHumanoid()
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		return nil
	end
	if animator ~= cachedAnimator then
		-- New character (respawn): drop tracks that belonged to the old Animator.
		cachedAnimator = animator
		table.clear(trackCache)
		currentTrack = nil
		currentEmote = nil
	end
	return animator
end

-- Area tasks borrow the plaza animation that fits best.
local ALIASES: { [string]: string } = {
	gd_bench = "gym", gd_protein = "gym", gd_deadlift = "gym", gd_punch = "gym", gd_sprint = "gym",
	sp_routine = "skincare", sp_mask = "skincare", sp_cucumber = "skincare", sp_iceroller = "skincare", sp_whiten = "skincare",
	sm_plunge = "sleep_schedule", sm_stare = "mewing", sm_monk = "mewing", sm_wake = "sleep_schedule", sm_throne = "mewing",
}

local function getTrack(key: string): AnimationTrack?
	key = ALIASES[key] or key
	local id = AnimationAssets[key]
	if type(id) ~= "string" or id == "" then
		return nil
	end
	local animator = getAnimator()
	if not animator then
		return nil
	end
	local track = trackCache[key]
	if not track then
		local animation = Instance.new("Animation")
		animation.AnimationId = id
		local ok, result = pcall(function()
			return animator:LoadAnimation(animation)
		end)
		if not ok then
			warn("[TaskAnimator] failed to load", key, result)
			return nil
		end
		track = result
		track.Priority = Enum.AnimationPriority.Action
		trackCache[key] = track
	end
	return track
end

local function freezeMovement()
	local humanoid = getHumanoid()
	if not humanoid then
		return
	end
	if frozenHumanoid == humanoid and savedMovement then
		return -- already frozen; keep the original values
	end
	frozenHumanoid = humanoid
	savedMovement = {
		WalkSpeed = humanoid.WalkSpeed,
		JumpPower = humanoid.JumpPower,
		JumpHeight = humanoid.JumpHeight,
	}
	humanoid.WalkSpeed = 0
	humanoid.JumpPower = 0
	humanoid.JumpHeight = 0
end

local function restoreMovement()
	local humanoid, saved = frozenHumanoid, savedMovement
	frozenHumanoid, savedMovement = nil, nil
	if not humanoid or not saved or not humanoid.Parent then
		return
	end
	-- Only restore values we zeroed; if something else changed them meanwhile, leave it.
	if humanoid.WalkSpeed == 0 then
		humanoid.WalkSpeed = saved.WalkSpeed
	end
	if humanoid.JumpPower == 0 then
		humanoid.JumpPower = saved.JumpPower
	end
	if humanoid.JumpHeight == 0 then
		humanoid.JumpHeight = saved.JumpHeight
	end
end

function TaskAnimator.play(key: string)
	-- Hold still for every minigame, animated or not (walking out of an area
	-- mid-game would drop the area's pay multiplier).
	freezeMovement()
	local track = getTrack(key)
	if not track then
		return
	end
	if currentTrack and currentTrack ~= track then
		currentTrack:Stop(FADE)
	end
	if currentEmote then
		currentEmote:Stop(FADE)
		currentEmote = nil
	end
	currentTrack = track
	track.Looped = true
	if not track.IsPlaying then
		track:Play(FADE)
	end
	freezeMovement()
end

function TaskAnimator.stop()
	if currentTrack then
		currentTrack:Stop(FADE)
		currentTrack = nil
	end
	restoreMovement()
end

function TaskAnimator.emote(key: string)
	local track = getTrack(key)
	if not track then
		return
	end
	if currentEmote and currentEmote ~= track then
		currentEmote:Stop(FADE)
	end
	currentEmote = track
	track.Looped = false
	track:Play(FADE)
	track.Stopped:Once(function()
		if currentEmote == track then
			currentEmote = nil
		end
	end)
end

-- A new character spawns with default movement; forget any freeze/tracks
-- tied to the old one so nothing gets "restored" onto the wrong Humanoid.
player.CharacterAdded:Connect(function()
	frozenHumanoid, savedMovement = nil, nil
	currentTrack, currentEmote = nil, nil
	cachedAnimator = nil
	table.clear(trackCache)
end)

return TaskAnimator
