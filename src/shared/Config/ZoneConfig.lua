-- The world's zones. Zone 1 is the hub ("Looksmax Plaza"); the others are
-- reached through glowing gates in the hub (or teleport pads) once the
-- player has reached the zone's Mog tier. Each zone has its own copies of
-- the five grind stations, and a completion done at a zone's station pays
-- zoneMultiplier x the normal reward (server: World/ZoneService
-- .getTaskMultiplier, read by MogScoreService).
--
-- Unlocks are permanent: once a player reaches a zone's tier it stays open
-- after Ascending (PlayerDataStore data.unlockedZones), and any player
-- with an ascension has every zone open.
--
-- Lookups from client strings must go through ZoneConfig.get(id), which
-- only returns real zone definitions (never a helper function). Iterate
-- zones with ZoneConfig.order, never the module table itself.

local TierConfig = require(script.Parent.TierConfig)

export type SkyDef = {
	bk: string,
	dn: string,
	ft: string,
	lf: string,
	rt: string,
	up: string,
	stars: number,
	celestial: boolean,
}

-- Per-zone look, tweened in on the client when the player enters the zone
-- (client/World/ZoneClient). The hub's entry is "no change": the sunny
-- daytime Lighting WorldBuilder sets up is restored as-is. Every field is
-- optional; anything left out keeps the hub value.
export type LookDef = {
	clockTime: number?,
	lightBrightness: number?, -- Lighting.Brightness
	ambient: Color3?, -- Lighting.Ambient
	outdoorAmbient: Color3?, -- Lighting.OutdoorAmbient
	colorShiftTop: Color3?, -- Lighting.ColorShift_Top (sun tint)
	atmosphereColor: Color3?,
	atmosphereDecay: Color3?,
	atmosphereDensity: number?,
	atmosphereHaze: number?,
	atmosphereGlare: number?,
	tint: Color3?,
	saturation: number?,
	contrast: number?,
	brightness: number?, -- ColorCorrection brightness
	bloomIntensity: number?,
	cloudCover: number?, -- Terrain.Clouds
	cloudColor: Color3?,
	sky: SkyDef?,
}

export type ZoneDef = {
	id: string,
	name: string,
	tagline: string, -- meme subtitle on the gate / zone sign
	icon: string,
	requiredTier: string?, -- TierConfig tier name; nil = always open
	zoneMultiplier: number,
	center: Vector3, -- ground-level centre of the zone floor
	radius: number, -- walkable radius; trespass checks use radius + TRESPASS_MARGIN
	accent: Color3,
	accent2: Color3,
	floorColor: Color3, -- fallback floor disc (zones without a terrain theme)
	floorMaterial: Enum.Material,
	stone: Color3, -- station / pad plinths in this zone
	stoneMaterial: Enum.Material,
	gateColor: Color3, -- this zone's gate pillars in the hub
	gateMaterial: Enum.Material,
	look: LookDef,
}

local SKY_VAPORWAVE: SkyDef = {
	-- Creator Store "Vaporwave Sky Gradient Sunset Pink Purple Cloud" (110638127709480)
	bk = "rbxassetid://8981170042",
	dn = "rbxassetid://8981164689",
	ft = "rbxassetid://8981168658",
	lf = "rbxassetid://8981170042",
	rt = "rbxassetid://8981170042",
	up = "rbxassetid://8981163371",
	stars = 3000,
	celestial = false,
}

local SKY_SUNSET: SkyDef = {
	-- Creator Store "Classical Sunset Sky Skybox Sunset Orange Clouds" (73710860495981)
	bk = "rbxassetid://15502525195",
	dn = "rbxassetid://15502522797",
	ft = "rbxassetid://15502524520",
	lf = "rbxassetid://15502522129",
	rt = "rbxassetid://15502523711",
	up = "rbxassetid://15502526102",
	stars = 0,
	celestial = false,
}

local SKY_GALAXY: SkyDef = {
	-- Creator Store "Purple Galaxy Skybox" (100556987073859)
	bk = "rbxassetid://99468191699832",
	dn = "rbxassetid://121098906941255",
	ft = "rbxassetid://106290292308760",
	lf = "rbxassetid://102557334804626",
	rt = "rbxassetid://97361097874537",
	up = "rbxassetid://138727520721658",
	stars = 5000,
	celestial = true,
}

local zones: { [string]: ZoneDef } = {
	plaza = {
		id = "plaza",
		name = "Looksmax Plaza",
		tagline = "where every glow-up begins",
		icon = "✨",
		requiredTier = nil,
		zoneMultiplier = 1,
		center = Vector3.new(0, 0, 0),
		radius = 100,
		accent = Color3.fromRGB(255, 77, 225),
		accent2 = Color3.fromRGB(155, 92, 255),
		floorColor = Color3.fromRGB(238, 230, 218),
		floorMaterial = Enum.Material.Pavement,
		stone = Color3.fromRGB(246, 240, 232),
		stoneMaterial = Enum.Material.Marble,
		gateColor = Color3.fromRGB(246, 240, 232),
		gateMaterial = Enum.Material.Marble,
		look = {}, -- the hub keeps WorldBuilder's sunny daytime Lighting
	},
	gym = {
		id = "gym",
		name = "Gym District",
		tagline = "no pain no mog",
		icon = "🏋️",
		requiredTier = "Gym Pilled",
		zoneMultiplier = 1.5,
		center = Vector3.new(-640, 0, 0),
		radius = 105,
		accent = Color3.fromRGB(60, 255, 140),
		accent2 = Color3.fromRGB(255, 140, 40),
		floorColor = Color3.fromRGB(56, 56, 62),
		floorMaterial = Enum.Material.Asphalt,
		stone = Color3.fromRGB(120, 118, 116),
		stoneMaterial = Enum.Material.Concrete,
		gateColor = Color3.fromRGB(150, 76, 58),
		gateMaterial = Enum.Material.Brick,
		look = {
			-- Gritty street at sunset: low orange sun, warm smoggy haze.
			clockTime = 17.3,
			lightBrightness = 3.2,
			ambient = Color3.fromRGB(150, 116, 104),
			outdoorAmbient = Color3.fromRGB(196, 146, 124),
			colorShiftTop = Color3.fromRGB(255, 170, 100),
			atmosphereColor = Color3.fromRGB(255, 176, 120),
			atmosphereDecay = Color3.fromRGB(150, 80, 60),
			atmosphereDensity = 0.36,
			atmosphereHaze = 2.2,
			atmosphereGlare = 0.8,
			tint = Color3.fromRGB(255, 228, 205),
			saturation = 0.08,
			contrast = 0.16,
			brightness = 0,
			bloomIntensity = 0.45,
			cloudCover = 0.62,
			cloudColor = Color3.fromRGB(255, 200, 170),
			sky = SKY_SUNSET,
		},
	},
	spa = {
		id = "spa",
		name = "Glow-Up Spa",
		tagline = "exfoliate. hydrate. dominate.",
		icon = "🧖",
		requiredTier = "Looksmaxxer",
		zoneMultiplier = 2,
		center = Vector3.new(640, 0, 0),
		radius = 105,
		accent = Color3.fromRGB(255, 170, 220),
		accent2 = Color3.fromRGB(140, 230, 255),
		floorColor = Color3.fromRGB(255, 226, 236),
		floorMaterial = Enum.Material.Marble,
		stone = Color3.fromRGB(255, 244, 248),
		stoneMaterial = Enum.Material.Marble,
		gateColor = Color3.fromRGB(255, 226, 238),
		gateMaterial = Enum.Material.Marble,
		look = {
			-- Soft pink afternoon in a steamy garden.
			clockTime = 15.2,
			lightBrightness = 2.8,
			ambient = Color3.fromRGB(140, 120, 135),
			outdoorAmbient = Color3.fromRGB(190, 160, 180),
			colorShiftTop = Color3.fromRGB(255, 215, 230),
			atmosphereColor = Color3.fromRGB(255, 205, 230),
			atmosphereDecay = Color3.fromRGB(255, 160, 205),
			atmosphereDensity = 0.36,
			atmosphereHaze = 2.4,
			atmosphereGlare = 0.3,
			tint = Color3.fromRGB(255, 236, 246),
			saturation = 0.08,
			contrast = 0.02,
			brightness = 0.05,
			bloomIntensity = 0.4,
			cloudCover = 0.5,
			cloudColor = Color3.fromRGB(255, 225, 240),
			sky = SKY_VAPORWAVE, -- pastel pink-purple clouds
		},
	},
	summit = {
		id = "summit",
		name = "Sigma Summit",
		tagline = "the air is thin. so are your rivals.",
		icon = "🗿",
		requiredTier = "Sigma",
		zoneMultiplier = 3,
		center = Vector3.new(0, 90, -680), -- plateau on top of the mountain
		radius = 100,
		accent = Color3.fromRGB(170, 80, 255),
		accent2 = Color3.fromRGB(255, 215, 94),
		floorColor = Color3.fromRGB(238, 244, 255),
		floorMaterial = Enum.Material.Snow,
		stone = Color3.fromRGB(86, 96, 120),
		stoneMaterial = Enum.Material.Slate,
		gateColor = Color3.fromRGB(110, 122, 148),
		gateMaterial = Enum.Material.Slate,
		look = {
			-- Night on the peak: galaxy sky, cold blue moonlight on snow.
			clockTime = 0.3,
			lightBrightness = 2,
			ambient = Color3.fromRGB(70, 84, 130),
			outdoorAmbient = Color3.fromRGB(96, 116, 170),
			colorShiftTop = Color3.fromRGB(150, 185, 255),
			atmosphereColor = Color3.fromRGB(120, 150, 230),
			atmosphereDecay = Color3.fromRGB(40, 50, 110),
			atmosphereDensity = 0.36,
			atmosphereHaze = 1.4,
			atmosphereGlare = 0,
			tint = Color3.fromRGB(215, 228, 255),
			saturation = 0.12,
			contrast = 0.16,
			brightness = 0,
			bloomIntensity = 0.6,
			cloudCover = 0,
			sky = SKY_GALAXY,
		},
	},
}

local ZoneConfig = {}

ZoneConfig.order = { "plaza", "gym", "spa", "summit" }
ZoneConfig.HUB = "plaza"
ZoneConfig.STATION_RADIUS = 20 -- a task only gets a zone's multiplier within this many studs of that zone's station
ZoneConfig.TRESPASS_MARGIN = 25

-- Safe lookup for ids coming from the client.
function ZoneConfig.get(id: any): ZoneDef?
	if type(id) ~= "string" then
		return nil
	end
	local zone = zones[id]
	if type(zone) == "table" then
		return zone
	end
	return nil
end

-- TierConfig index a zone needs (1 = open to everyone).
function ZoneConfig.requiredTierIndex(zone: ZoneDef): number
	if not zone.requiredTier then
		return 1
	end
	for index, tier in TierConfig.tiers do
		if tier.name == zone.requiredTier then
			return index
		end
	end
	return 1
end

function ZoneConfig.requiredScore(zone: ZoneDef): number
	return TierConfig.tiers[ZoneConfig.requiredTierIndex(zone)].minScore
end

-- The non-hub zone whose area contains `position` (horizontal distance),
-- or the hub when it's in none of them.
function ZoneConfig.zoneAt(position: Vector3): ZoneDef
	for _, id in ZoneConfig.order do
		local zone = zones[id]
		if id ~= ZoneConfig.HUB then
			local flat = Vector3.new(position.X - zone.center.X, 0, position.Z - zone.center.Z)
			if flat.Magnitude <= zone.radius + ZoneConfig.TRESPASS_MARGIN then
				return zone
			end
		end
	end
	return zones[ZoneConfig.HUB]
end

return ZoneConfig
