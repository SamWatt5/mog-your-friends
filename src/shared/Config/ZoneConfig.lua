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
-- (client/World/ZoneClient). The hub's entry is "no change": the golden
-- hour Lighting WorldBuilder sets up is restored as-is.
export type LookDef = {
	clockTime: number?,
	atmosphereColor: Color3?,
	atmosphereDecay: Color3?,
	atmosphereDensity: number?,
	tint: Color3?,
	saturation: number?,
	contrast: number?,
	brightness: number?, -- ColorCorrection brightness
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
	floorColor: Color3,
	floorMaterial: Enum.Material,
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
		floorColor = Color3.fromRGB(48, 38, 66),
		floorMaterial = Enum.Material.Marble,
		look = {}, -- the hub keeps WorldBuilder's golden-hour Lighting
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
		floorColor = Color3.fromRGB(28, 32, 36),
		floorMaterial = Enum.Material.DiamondPlate,
		look = {
			clockTime = 19.2,
			atmosphereColor = Color3.fromRGB(120, 255, 170),
			atmosphereDecay = Color3.fromRGB(40, 90, 60),
			atmosphereDensity = 0.34,
			tint = Color3.fromRGB(225, 255, 230),
			saturation = 0.3,
			contrast = 0.14,
			brightness = 0,
			sky = SKY_VAPORWAVE, -- synthwave grid: neon gym energy
		},
	},
	spa = {
		id = "spa",
		name = "Glow-Up Spa",
		tagline = "exfoliate. hydrate. dominate.",
		icon = "🧖",
		requiredTier = "Looksmaxxer",
		zoneMultiplier = 2.5,
		center = Vector3.new(640, 0, 0),
		radius = 105,
		accent = Color3.fromRGB(255, 170, 220),
		accent2 = Color3.fromRGB(140, 230, 255),
		floorColor = Color3.fromRGB(250, 228, 240),
		floorMaterial = Enum.Material.Marble,
		look = {
			clockTime = 15.5,
			atmosphereColor = Color3.fromRGB(255, 200, 235),
			atmosphereDecay = Color3.fromRGB(200, 150, 230),
			atmosphereDensity = 0.3,
			tint = Color3.fromRGB(255, 238, 250),
			saturation = 0.05,
			contrast = 0.02,
			brightness = 0.05,
		},
	},
	summit = {
		id = "summit",
		name = "Sigma Summit",
		tagline = "the air is thin. so are your rivals.",
		icon = "🗿",
		requiredTier = "Sigma",
		zoneMultiplier = 4,
		center = Vector3.new(0, 90, -680), -- plateau on top of the mountain
		radius = 100,
		accent = Color3.fromRGB(170, 80, 255),
		accent2 = Color3.fromRGB(255, 215, 94),
		floorColor = Color3.fromRGB(30, 26, 40),
		floorMaterial = Enum.Material.Basalt,
		look = {
			clockTime = 0.5,
			atmosphereColor = Color3.fromRGB(120, 70, 200),
			atmosphereDecay = Color3.fromRGB(30, 10, 60),
			atmosphereDensity = 0.42,
			tint = Color3.fromRGB(225, 205, 255),
			saturation = 0.2,
			contrast = 0.2,
			brightness = -0.02,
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
