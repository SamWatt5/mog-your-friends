-- Client side of the zones (server: World/ZoneService, Shared ZoneConfig).
--   * asks the server for this player's unlocks (ZoneUnlocks) and listens
--     for changes
--   * gate barriers (tag "ZoneBarrier", attribute ZoneId): CanCollide off
--     locally once the zone is unlocked, lock text swaps to "ENTER". The
--     server still checks everything (portal entry, trespassing).
--   * teleport pad prompts (tag "ZoneTeleportPrompt"): action text shows
--     the lock state
--   * per-zone look: when the player walks/teleports into a zone, tween
--     the Lighting atmosphere / colour grade / clock / sky to that zone's
--     ZoneConfig.look (clock, sun, ambient, atmosphere, grade, bloom,
--     clouds, sky), and back to the hub's sunny daytime on return
--   * Sigma Summit: purple lightning bolts while you're up there
--
-- Everything here is local only: Lighting edits on the client never
-- replicate, so other players keep their own zone's look.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local ZoneConfig = require(ReplicatedStorage.Shared.Config.ZoneConfig)

local Sound = require(script.Parent.Parent.Sound)
local Effects = require(script.Parent.Parent.UI.Effects)

local localPlayer = Players.LocalPlayer

local ZoneClient = {}

local unlocks: { [string]: boolean } = { [ZoneConfig.HUB] = true }
local currentZone = ZoneConfig.HUB

local zoneUnlocksRemote = Net.get("ZoneUnlocks")
local zoneTeleportedRemote = Net.get("ZoneTeleported")

function ZoneClient.isUnlocked(zoneId: string): boolean
	return unlocks[zoneId] == true
end

function ZoneClient.getCurrentZone(): string
	return currentZone
end

-- Gates -------------------------------------------------------------------

local function applyBarrier(barrier: Instance)
	if not barrier:IsA("BasePart") then
		return
	end
	local zoneId = barrier:GetAttribute("ZoneId")
	local zone = ZoneConfig.get(zoneId)
	if not zone then
		return
	end
	local open = unlocks[zone.id] == true
	barrier.CanCollide = not open
	barrier.Transparency = if open then 0.85 else 0
	barrier.Color = if open then zone.accent else Color3.fromRGB(255, 90, 120)
	local gui = barrier:FindFirstChild("LockGui")
	local lockLabel = gui and gui:FindFirstChild("LockLabel")
	if lockLabel and lockLabel:IsA("TextLabel") then
		lockLabel.Text = if open
			then ("✅ ENTER %s"):format(string.upper(zone.name))
			else ("🔒 Reach %s to enter"):format(zone.requiredTier or "?")
		lockLabel.TextColor3 = if open then zone.accent else Color3.new(1, 1, 1)
	end
end

local function applyPrompt(prompt: Instance)
	if not prompt:IsA("ProximityPrompt") then
		return
	end
	local zone = ZoneConfig.get(prompt:GetAttribute("TeleportZone"))
	if not zone then
		return
	end
	if unlocks[zone.id] then
		prompt.ActionText = if zone.id == ZoneConfig.HUB then "Back to Plaza" else "Teleport"
	else
		prompt.ActionText = ("🔒 %s needed"):format(zone.requiredTier or "?")
	end
end

local function applyAll()
	for _, barrier in CollectionService:GetTagged("ZoneBarrier") do
		applyBarrier(barrier)
	end
	for _, prompt in CollectionService:GetTagged("ZoneTeleportPrompt") do
		applyPrompt(prompt)
	end
end

CollectionService:GetInstanceAddedSignal("ZoneBarrier"):Connect(applyBarrier)
CollectionService:GetInstanceAddedSignal("ZoneTeleportPrompt"):Connect(applyPrompt)

local firstUnlocks = true
zoneUnlocksRemote.OnClientEvent:Connect(function(newUnlocks)
	if type(newUnlocks) ~= "table" then
		return
	end
	local fresh = {}
	for _, id in ZoneConfig.order do
		if newUnlocks[id] == true then
			fresh[id] = true
		end
	end
	fresh[ZoneConfig.HUB] = true
	if not firstUnlocks then
		for _, id in ZoneConfig.order do
			if fresh[id] and not unlocks[id] then
				local zone = ZoneConfig.get(id)
				if zone then
					Effects.celebrate(
						("%s UNLOCKED"):format(string.upper(zone.name)),
						("walk through the gate · stations pay x%s"):format(tostring(zone.zoneMultiplier)),
						zone.accent,
						"tierUp"
					)
				end
			end
		end
	end
	firstUnlocks = false
	unlocks = fresh
	applyAll()
end)

-- Zone looks ----------------------------------------------------------------

type Baseline = {
	lighting: { [string]: any },
	atmosphere: { [string]: any }?,
	grade: { [string]: any }?,
	bloom: { [string]: any }?,
	clouds: { [string]: any }?,
	sky: { [string]: any }?,
	hadSky: boolean,
}

local baseline: Baseline? = nil
local localSky: Sky? = nil
local LOOK_TWEEN = TweenInfo.new(1.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)

local function atmosphere(): Atmosphere?
	return Lighting:FindFirstChildOfClass("Atmosphere")
end

local function grade(): ColorCorrectionEffect?
	return Lighting:FindFirstChildOfClass("ColorCorrectionEffect")
end

local function bloom(): BloomEffect?
	return Lighting:FindFirstChildOfClass("BloomEffect")
end

local function clouds(): Clouds?
	return workspace.Terrain:FindFirstChildOfClass("Clouds")
end

local SKY_FIELDS = { "SkyboxBk", "SkyboxDn", "SkyboxFt", "SkyboxLf", "SkyboxRt", "SkyboxUp", "StarCount", "CelestialBodiesShown" }

-- Look field -> { instance getter, property } (see ZoneConfig.LookDef).
local LOOK_FIELDS: { [string]: { any } } = {
	clockTime = { "lighting", "ClockTime" },
	lightBrightness = { "lighting", "Brightness" },
	ambient = { "lighting", "Ambient" },
	outdoorAmbient = { "lighting", "OutdoorAmbient" },
	colorShiftTop = { "lighting", "ColorShift_Top" },
	atmosphereColor = { "atmosphere", "Color" },
	atmosphereDecay = { "atmosphere", "Decay" },
	atmosphereDensity = { "atmosphere", "Density" },
	atmosphereHaze = { "atmosphere", "Haze" },
	atmosphereGlare = { "atmosphere", "Glare" },
	tint = { "grade", "TintColor" },
	saturation = { "grade", "Saturation" },
	contrast = { "grade", "Contrast" },
	brightness = { "grade", "Brightness" },
	bloomIntensity = { "bloom", "Intensity" },
	cloudCover = { "clouds", "Cover" },
	cloudColor = { "clouds", "Color" },
}

local function target(kind: string): Instance?
	if kind == "lighting" then
		return Lighting
	elseif kind == "atmosphere" then
		return atmosphere()
	elseif kind == "grade" then
		return grade()
	elseif kind == "bloom" then
		return bloom()
	elseif kind == "clouds" then
		return clouds()
	end
	return nil
end

local function captureBaseline()
	if baseline then
		return
	end
	local captured: { [string]: { [string]: any } } = {}
	for _, entry in LOOK_FIELDS do
		local kind, prop = entry[1], entry[2]
		local instance = target(kind)
		if instance then
			captured[kind] = captured[kind] or {}
			captured[kind][prop] = (instance :: any)[prop]
		end
	end
	local serverSky = Lighting:FindFirstChildOfClass("Sky")
	local skyProps = nil
	if serverSky then
		skyProps = {}
		for _, field in SKY_FIELDS do
			skyProps[field] = (serverSky :: any)[field]
		end
	end
	baseline = {
		lighting = captured.lighting or {},
		atmosphere = captured.atmosphere,
		grade = captured.grade,
		bloom = captured.bloom,
		clouds = captured.clouds,
		sky = skyProps,
		hadSky = serverSky ~= nil,
	}
end

local function setSky(def: ZoneConfig.SkyDef?)
	local serverSky = Lighting:FindFirstChildOfClass("Sky")
	if localSky and localSky ~= serverSky then
		serverSky = localSky
	end
	if def then
		local sky = serverSky
		if not sky then
			sky = Instance.new("Sky")
			sky.Name = "ZoneSky"
			sky.Parent = Lighting
			localSky = sky
		end
		local s = sky :: Sky
		s.SkyboxBk, s.SkyboxDn, s.SkyboxFt = def.bk, def.dn, def.ft
		s.SkyboxLf, s.SkyboxRt, s.SkyboxUp = def.lf, def.rt, def.up
		s.StarCount = def.stars
		s.CelestialBodiesShown = def.celestial
	elseif baseline then
		if localSky then
			localSky:Destroy()
			localSky = nil
		end
		local sky = Lighting:FindFirstChildOfClass("Sky")
		if sky and baseline.sky then
			for field, value in baseline.sky do
				(sky :: any)[field] = value
			end
		end
	end
end

local function tween(instance: Instance?, goal: { [string]: any })
	if instance and next(goal) then
		TweenService:Create(instance, LOOK_TWEEN, goal):Play()
	end
end

local function applyLook(zone: ZoneConfig.ZoneDef)
	captureBaseline()
	local base = baseline :: Baseline
	local look = zone.look :: { [string]: any }
	local isHub = zone.id == ZoneConfig.HUB

	-- Start every zone from the hub baseline, then layer its look on top,
	-- so fields a zone leaves out fall back to the hub value.
	local goals: { [string]: { [string]: any } } = {
		lighting = table.clone(base.lighting),
		atmosphere = if base.atmosphere then table.clone(base.atmosphere) else {},
		grade = if base.grade then table.clone(base.grade) else {},
		bloom = if base.bloom then table.clone(base.bloom) else {},
		clouds = if base.clouds then table.clone(base.clouds) else {},
	}
	if not isHub then
		for field, entry in LOOK_FIELDS do
			local value = look[field]
			if value ~= nil then
				goals[entry[1]][entry[2]] = value
			end
		end
	end
	for kind, goal in goals do
		tween(target(kind), goal)
	end

	setSky(if isHub then nil else look.sky)
end

-- Sigma Summit lightning ------------------------------------------------------

local boltFolder: Folder? = nil

local function strike(zone: ZoneConfig.ZoneDef)
	local rng = Random.new()
	if not boltFolder or not boltFolder.Parent then
		boltFolder = Instance.new("Folder")
		boltFolder.Name = "LocalLightning"
		boltFolder.Parent = workspace
	end
	local angle = rng:NextNumber(0, math.pi * 2)
	local distance = rng:NextNumber(130, 260)
	local ground = zone.center + Vector3.new(math.cos(angle) * distance, rng:NextNumber(-60, 20), math.sin(angle) * distance)
	local top = ground + Vector3.new(rng:NextNumber(-30, 30), 220, rng:NextNumber(-30, 30))
	local segments = 9
	local last = top
	local parts = {}
	for i = 1, segments do
		local t = i / segments
		local nextPoint = top:Lerp(ground, t)
		if i < segments then
			nextPoint += Vector3.new(rng:NextNumber(-14, 14), 0, rng:NextNumber(-14, 14))
		end
		local length = (nextPoint - last).Magnitude
		local p = Instance.new("Part")
		p.Anchored = true
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.CastShadow = false
		p.Material = Enum.Material.Neon
		p.Color = if i % 2 == 0 then zone.accent else Color3.fromRGB(230, 200, 255)
		p.Size = Vector3.new(1.6, 1.6, length)
		p.CFrame = CFrame.lookAt((last + nextPoint) / 2, nextPoint)
		p.Parent = boltFolder
		table.insert(parts, p)
		last = nextPoint
	end
	local flash = Instance.new("PointLight")
	flash.Color = zone.accent
	flash.Range = 60
	flash.Brightness = 6
	flash.Parent = parts[#parts]

	local g = grade()
	if g then
		local before = g.Brightness
		g.Brightness = before + 0.12
		task.delay(0.08, function()
			if g.Parent then
				TweenService:Create(g, TweenInfo.new(0.25), { Brightness = before }):Play()
			end
		end)
	end
	task.delay(0.18, function()
		for _, p in parts do
			p:Destroy()
		end
	end)
end

local lightningRunning = false
local function lightningLoop()
	if lightningRunning then
		return
	end
	lightningRunning = true
	task.spawn(function()
		while currentZone == "summit" do
			local zone = ZoneConfig.get("summit")
			if zone then
				pcall(strike, zone)
			end
			task.wait(math.random(18, 45) / 10)
		end
		lightningRunning = false
	end)
end

-- Zone tracking ---------------------------------------------------------------

local function onZoneChanged(zone: ZoneConfig.ZoneDef, announce: boolean)
	currentZone = zone.id
	Sound.setZone(zone.id) -- crossfade to the area's music + ambience
	applyLook(zone)
	if announce then
		Sound.play("zone") -- whoosh; the banner itself slides in with overshoot (Effects.announce)
		Effects.announce(
			if zone.zoneMultiplier > 1
				then ("%s %s · stations pay x%s"):format(zone.icon, string.upper(zone.name), tostring(zone.zoneMultiplier))
				else ("%s %s"):format(zone.icon, string.upper(zone.name)),
			zone.accent
		)
	end
	if zone.id == "summit" then
		lightningLoop()
	end
end

task.spawn(function()
	while true do
		task.wait(0.5)
		local character = localPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			local zone = ZoneConfig.zoneAt(root.Position)
			if zone.id ~= currentZone then
				local ok, err = pcall(onZoneChanged, zone, true)
				if not ok then
					warn("[ZoneClient] " .. tostring(err))
				end
			end
		end
	end
end)

-- Teleport arrival: pop + a neon ring at the player's feet (local only).
local ARRIVE_INFO = TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local function arrivalRing(color: Color3)
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return
	end
	local ring = Instance.new("Part")
	ring.Name = "ArrivalRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Material = Enum.Material.Neon
	ring.Color = color
	ring.Transparency = 0.3
	ring.Size = Vector3.new(0.15, 3, 3)
	ring.CFrame = CFrame.new(root.Position - Vector3.new(0, 2.8, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Parent = workspace
	TweenService:Create(ring, ARRIVE_INFO, { Size = Vector3.new(0.15, 14, 14), Transparency = 1 }):Play()
	task.delay(ARRIVE_INFO.Time + 0.05, function()
		ring:Destroy()
	end)
end

zoneTeleportedRemote.OnClientEvent:Connect(function(zoneId)
	local zone = ZoneConfig.get(zoneId)
	if zone then
		Sound.play("pop") -- the pad prompt already whooshed; zone entry whooshes too
		arrivalRing(zone.accent or Color3.fromRGB(120, 200, 255))
	end
end)

-- Area music at spawn: the player starts in the hub (currentZone); on each
-- (re)spawn, pick the music for wherever the character actually is. The
-- poll loop above still handles the Lighting look on the next tick.
Sound.setZone(currentZone)
local function onCharacter(character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if root and root:IsA("BasePart") then
		Sound.setZone(ZoneConfig.zoneAt(root.Position).id)
	end
end
localPlayer.CharacterAdded:Connect(onCharacter)
if localPlayer.Character then
	task.spawn(onCharacter, localPlayer.Character)
end

applyAll()
zoneUnlocksRemote:FireServer()

return ZoneClient
