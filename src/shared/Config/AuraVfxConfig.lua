-- Per-Aura on-character VFX recipes, built on every client by
-- client/World/AuraVfx.lua from the "AuraVfx" Player attribute (set by the
-- server's AuraVisualService). Pure data: no instances here.
--
-- Color roles: "primary" / "secondary" get recolored by mutations (Gold,
-- Diamond, Rainbow cycles on the client); "accent" and literal Color3s never
-- change. A two-role table like { "primary", "secondary" } is a gradient
-- (ColorSequence for emitters, spread across the elements of a ring).
--
-- Anchors (`at`): "root" (HumanoidRootPart), "head", "torso", "back"
-- (behind the upper torso), "feet" (ground under the character).
--
-- Element types (see AuraVfx.lua for every field):
--   emitter   ParticleEmitter (attachment, or `body = true` = whole root volume)
--   light     PointLight (optional flicker)
--   trail     Trail on the root
--   ring      N parts (or emoji billboards via `texts`) around an anchor
--   part      one neon/glass/etc part with spin/pulse/bob
--   text      one BillboardGui emoji/label, optional `swap` list
--   wings     feathered wings on the back, flapping
--   lightning flickering Beams around the body
--   ripple    expanding dot rings at the feet
--   figure8   orbs tracing an infinity sign
--   glitch    jittering pixels around the body
--   bossbar   "FINAL BOSS" style health bar billboard
--
-- Emitter `rate`s are pre-cap; AuraVfx scales a recipe's total down to
-- `rateCap[rarity]` (and further when many auras are on screen), so 20
-- players stay cheap. Particles use only built-in rbxasset textures.

local T = {
	sparkle = "rbxasset://textures/particles/sparkles_main.dds",
	fire = "rbxasset://textures/particles/fire_main.dds",
	sparks = "rbxasset://textures/particles/fire_sparks_main.dds",
	smoke = "rbxasset://textures/particles/smoke_main.dds",
	glow = "rbxasset://textures/particles/forcefield_glow_main.dds",
	vortex = "rbxasset://textures/particles/forcefield_vortex_main.dds",
	core = "rbxasset://textures/particles/explosion01_core_main.dds",
	implode = "rbxasset://textures/particles/explosion01_implosion_main.dds",
	shockwave = "rbxasset://textures/particles/explosion01_shockwave_main.dds",
	boom = "rbxasset://textures/particles/explosion01_smoke_main.dds",
}

local rgb = Color3.fromRGB

local AuraVfxConfig = {}

AuraVfxConfig.textures = T

-- Total particles/sec a single aura may emit, by rarity.
AuraVfxConfig.rateCap = {
	Common = 8,
	Uncommon = 16,
	Rare = 26,
	Epic = 40,
	Mythic = 60,
	Secret = 90,
}

-- Mutation palettes. Rainbow has no fixed palette: the client cycles hues.
AuraVfxConfig.mutations = {
	Gold = { primary = rgb(255, 205, 60), secondary = rgb(255, 240, 170), sparkle = rgb(255, 225, 120) },
	Diamond = { primary = rgb(120, 230, 255), secondary = rgb(235, 250, 255), sparkle = rgb(255, 255, 255) },
	Rainbow = { rainbow = true, sparkle = rgb(255, 255, 255) },
}

-- Highlight rim glow from this rarity up (index into RarityConfig.order).
AuraVfxConfig.highlightFromRank = 5

-- Small orbiting orb added for each equipped aura that isn't the best one.
AuraVfxConfig.extraOrb = { radius = 2.4, height = 0.6, speed = 70, size = 0.4 }

AuraVfxConfig.recipes = {
	---------------------------------------------------------------- Common
	ice_cube_halo = {
		primary = rgb(170, 230, 255),
		secondary = rgb(255, 255, 255),
		elements = {
			{ type = "ring", at = "head", offset = Vector3.new(0, 1.25, 0), radius = 0.8, count = 8, size = Vector3.new(0.26, 0.26, 0.26), shape = "Block", material = "Ice", transparency = 0.15, color = { "primary", "secondary" }, spin = 45, tumble = 120, wave = { amp = 0.06, speed = 3 } },
			{ type = "emitter", at = "head", offset = Vector3.new(0, 1.2, 0), texture = T.sparkle, rate = 5, lifetime = { 0.8, 1.4 }, speed = { 0.2, 0.6 }, size = { 0.18, 0 }, spread = { 180, 180 }, accel = Vector3.new(0, -2, 0), light = 0.8, color = { "primary", "secondary" } },
			{ type = "light", at = "head", brightness = 0.6, range = 6, color = "primary" },
		},
	},
	npc_glow = {
		primary = rgb(255, 225, 70),
		secondary = rgb(200, 200, 200),
		elements = {
			{ type = "text", at = "head", offset = Vector3.new(0, 2.1, 0), text = "!", size = 1.6, color = "primary", bob = { amp = 0.15, speed = 3 }, font = "display" },
			{ type = "emitter", body = true, texture = T.glow, rate = 3, lifetime = { 1, 1.6 }, speed = { 0.1, 0.3 }, size = { 0.9, 1.6 }, transparency = { 0.75, 1 }, light = 0.6, color = "secondary" },
			{ type = "emitter", at = "head", offset = Vector3.new(0, 2.1, 0), texture = T.sparkle, rate = 3, lifetime = { 0.5, 0.9 }, speed = { 0.4, 1 }, size = { 0.2, 0 }, spread = { 180, 180 }, light = 1, color = "primary" },
		},
	},
	mewing_streak = {
		primary = rgb(120, 200, 255),
		secondary = rgb(255, 255, 255),
		elements = {
			-- Glowing jawline "V" under the chin.
			{ type = "part", at = "head", offset = CFrame.new(-0.32, -0.42, -0.42) * CFrame.Angles(0, math.rad(-35), math.rad(-28)), size = Vector3.new(0.62, 0.06, 0.06), color = "primary", transparency = 0.1, pulse = { amp = 0.15, speed = 4 } },
			{ type = "part", at = "head", offset = CFrame.new(0.32, -0.42, -0.42) * CFrame.Angles(0, math.rad(35), math.rad(28)), size = Vector3.new(0.62, 0.06, 0.06), color = "primary", transparency = 0.1, pulse = { amp = 0.15, speed = 4 } },
			{ type = "text", at = "head", offset = Vector3.new(1.5, 0.4, 0), text = "🤫", size = 1.1, bob = { amp = 0.12, speed = 2.5 } },
			{ type = "emitter", at = "head", offset = Vector3.new(0, -0.45, -0.4), texture = T.sparkle, rate = 6, lifetime = { 0.4, 0.8 }, speed = { 1, 2 }, size = { 0.16, 0 }, spread = { 30, 180 }, light = 1, color = { "primary", "secondary" } },
		},
	},

	---------------------------------------------------------------- Uncommon
	jawline_chain = {
		primary = rgb(235, 165, 20),
		secondary = rgb(255, 215, 90),
		elements = {
			{ type = "ring", at = "head", offset = Vector3.new(0, -0.95, -0.05), radius = 0.98, count = 16, size = Vector3.new(0.38, 0.2, 0.09), shape = "Block", material = "Neon", color = { "primary", "secondary" }, faceOut = true, alternate = true, tilt = -22 },
			{ type = "part", at = "head", offset = CFrame.new(0, -1.62, -0.95) * CFrame.Angles(0, 0, math.rad(45)), size = Vector3.new(0.42, 0.42, 0.14), material = "Glass", color = rgb(110, 230, 255), transparency = 0.05, spin = Vector3.new(0, 90, 0) },
			{ type = "emitter", at = "head", offset = Vector3.new(0, -1, -0.5), texture = T.sparkle, rate = 7, lifetime = { 0.4, 0.9 }, speed = { 0.5, 1.5 }, size = { 0.22, 0 }, spread = { 180, 180 }, light = 1, color = { "primary", "secondary" } },
			{ type = "emitter", body = true, texture = T.glow, rate = 4, lifetime = { 1, 1.5 }, speed = { 0.2, 0.4 }, size = { 1.2, 2 }, transparency = { 0.8, 1 }, light = 0.8, color = "primary" },
			{ type = "light", at = "torso", brightness = 1, range = 8, color = "primary" },
		},
	},
	fanum_tax_field = {
		primary = rgb(90, 220, 110),
		secondary = rgb(200, 255, 150),
		elements = {
			{ type = "ring", at = "root", offset = Vector3.new(0, 0.2, 0), radius = 2.6, count = 4, texts = { "🍔", "🍟", "🍕", "🌭" }, textSize = 1.1, spin = 50, wave = { amp = 0.35, speed = 2 } },
			{ type = "part", at = "feet", offset = CFrame.new(0, 0.05, 0) * CFrame.Angles(0, 0, math.rad(90)), size = Vector3.new(0.05, 6, 6), shape = "Cylinder", color = "primary", transparency = 0.7, pulse = { amp = 0.06, speed = 2 } },
			{ type = "ring", at = "feet", offset = Vector3.new(0, 0.12, 0), radius = 3, count = 16, size = Vector3.new(0.2, 0.2, 0.2), shape = "Ball", color = { "primary", "secondary" }, spin = -30 },
			{ type = "emitter", at = "feet", texture = T.vortex, rate = 6, lifetime = { 1, 1.6 }, speed = { 1.5, 3 }, size = { 0.6, 0 }, spread = { 20, 20 }, light = 0.8, color = { "primary", "secondary" } },
			{ type = "emitter", at = "feet", texture = T.sparkle, rate = 6, lifetime = { 0.8, 1.2 }, speed = { 2, 4 }, size = { 0.25, 0 }, spread = { 35, 35 }, light = 1, color = "secondary" },
		},
	},
	delulu_bubble = {
		primary = rgb(255, 130, 220),
		secondary = rgb(190, 150, 255),
		elements = {
			{ type = "part", at = "root", offset = CFrame.new(0, 0.3, 0), size = Vector3.new(6.4, 6.4, 6.4), shape = "Ball", material = "ForceField", color = "primary", transparency = 0, pulse = { amp = 0.05, speed = 1.6 } },
			{ type = "text", at = "head", offset = Vector3.new(-1.3, 1.5, 0), text = "💭", size = 1.2, bob = { amp = 0.2, speed = 1.8 } },
			{ type = "text", at = "head", offset = Vector3.new(1.4, 1.1, 0), text = "💖", size = 0.9, bob = { amp = 0.2, speed = 2.3 } },
			{ type = "emitter", body = true, texture = T.glow, rate = 8, lifetime = { 1.4, 2.2 }, speed = { 0.6, 1.4 }, size = { 0.2, 0.6 }, transparency = { 0.1, 1 }, accel = Vector3.new(0, 1.5, 0), light = 0.6, color = { "primary", "secondary" } },
			{ type = "emitter", at = "head", texture = T.sparkle, rate = 5, lifetime = { 0.6, 1 }, speed = { 1, 2 }, size = { 0.25, 0 }, spread = { 180, 180 }, light = 1, color = "secondary" },
			{ type = "light", at = "root", brightness = 1, range = 9, color = "primary" },
		},
	},

	---------------------------------------------------------------- Rare
	sigma_smoke = {
		primary = rgb(90, 90, 110),
		secondary = rgb(210, 210, 235),
		elements = {
			{ type = "emitter", at = "feet", offset = Vector3.new(0, 0.4, 0), texture = T.smoke, rate = 10, lifetime = { 1.6, 2.6 }, speed = { 0.6, 1.4 }, size = { 1.6, 4.5 }, transparency = { 0.35, 1 }, spread = { 60, 60 }, rotSpeed = { -40, 40 }, light = 0, lightInfluence = 1, color = "primary" },
			{ type = "emitter", body = true, texture = T.sparkle, rate = 7, lifetime = { 0.5, 1 }, speed = { 0.4, 1 }, size = { 0.22, 0 }, light = 1, color = "secondary" },
			{ type = "trail", at = "root", width = 2.6, lifetime = 0.7, texture = T.smoke, transparency = { 0.4, 1 }, color = { "primary", "secondary" }, light = 0.2 },
			{ type = "ring", at = "root", offset = Vector3.new(0, 0.6, 0), radius = 2.2, count = 3, size = Vector3.new(0.45, 0.45, 0.45), shape = "Ball", material = "Neon", color = "secondary", transparency = 0.2, spin = 110, wave = { amp = 0.8, speed = 1.4 }, trail = true },
			{ type = "text", at = "head", offset = Vector3.new(1.6, 0.9, 0.4), text = "🗿", size = 1.2, bob = { amp = 0.15, speed = 1.2 } },
			{ type = "light", at = "root", brightness = 0.8, range = 9, color = "secondary" },
		},
	},
	ohio_static = {
		primary = rgb(120, 255, 240),
		secondary = rgb(255, 80, 255),
		elements = {
			{ type = "lightning", at = "root", count = 3, radius = 2.2, height = 3, interval = 0.08, width = 0.18, color = "primary" },
			{ type = "glitch", at = "root", count = 8, radius = 2, height = 3, size = 0.32, interval = 0.12, colors = { "primary", "secondary" } },
			{ type = "emitter", body = true, texture = T.sparks, rate = 12, lifetime = { 0.2, 0.5 }, speed = { 3, 7 }, size = { 0.35, 0 }, light = 1, color = { "primary", "secondary" } },
			{ type = "emitter", at = "head", texture = T.glow, rate = 4, lifetime = { 0.3, 0.6 }, speed = { 0, 0.2 }, size = { 2.4, 3.4 }, transparency = { 0.7, 1 }, light = 1, color = "secondary" },
			{ type = "light", at = "root", brightness = 2, range = 10, color = "primary", flicker = true },
		},
	},
	glazed_drip = {
		primary = rgb(255, 150, 205),
		secondary = rgb(255, 245, 250),
		elements = {
			{ type = "ring", at = "head", offset = Vector3.new(0, 0.62, 0), radius = 0.62, count = 10, size = Vector3.new(0.34, 0.2, 0.34), shape = "Ball", material = "Glass", color = { "secondary", "primary" }, transparency = 0.05 },
			{ type = "emitter", at = "head", offset = Vector3.new(0, 0.4, 0), texture = T.glow, rate = 10, lifetime = { 0.8, 1.2 }, speed = { 0.2, 0.6 }, size = { 0.3, 0.12 }, transparency = { 0, 0.4 }, spread = { 180, 20 }, accel = Vector3.new(0, -16, 0), light = 0.5, lightInfluence = 0.3, color = { "secondary", "primary" } },
			{ type = "ring", at = "head", offset = Vector3.new(0, 0.6, 0), radius = 2, count = 3, texts = { "🍩", "💧", "🍩" }, textSize = 1, spin = 70, wave = { amp = 0.3, speed = 2.2 } },
			{ type = "emitter", body = true, texture = T.sparkle, rate = 8, lifetime = { 0.5, 1 }, speed = { 0.5, 1.2 }, size = { 0.3, 0 }, light = 1, color = "primary" },
			{ type = "light", at = "head", brightness = 1.4, range = 10, color = "primary" },
		},
	},

	---------------------------------------------------------------- Epic
	gyatt_wings = {
		primary = rgb(255, 90, 200),
		secondary = rgb(110, 70, 255),
		elements = {
			{ type = "wings", at = "back", feathers = 7, length = 3.8, width = 0.55, spread = 85, flap = { amp = 18, speed = 3 }, colors = { "primary", "secondary" }, transparency = 0.1, tipTrail = true },
			{ type = "emitter", at = "back", texture = T.sparkle, rate = 16, lifetime = { 0.8, 1.4 }, speed = { 1, 3 }, size = { 0.35, 0 }, spread = { 80, 80 }, light = 1, color = { "primary", "secondary" } },
			{ type = "emitter", at = "back", texture = T.glow, rate = 8, lifetime = { 1.5, 2.5 }, speed = { 0.5, 1.5 }, size = { 0.35, 0.1 }, accel = Vector3.new(0, -1.5, 0), rotSpeed = { -180, 180 }, light = 0.8, color = "primary" },
			{ type = "emitter", body = true, texture = T.glow, rate = 6, lifetime = { 1, 1.5 }, speed = { 0.1, 0.3 }, size = { 2, 3 }, transparency = { 0.82, 1 }, light = 1, color = "secondary" },
			{ type = "light", at = "back", brightness = 2, range = 12, color = "primary" },
		},
	},
	boat_dance_aura = {
		primary = rgb(60, 170, 255),
		secondary = rgb(190, 245, 255),
		elements = {
			{ type = "ripple", at = "feet", rings = 3, count = 18, maxRadius = 5, period = 2.4, size = 0.28, colors = { "secondary", "primary" } },
			{ type = "text", at = "root", offset = Vector3.new(2.4, -0.6, 0), text = "🛶", size = 1.4, bob = { amp = 0.3, speed = 2 }, sway = 15 },
			{ type = "text", at = "head", offset = Vector3.new(-1.6, 1.2, 0), text = "🎶", size = 1, bob = { amp = 0.25, speed = 2.6 } },
			{ type = "emitter", at = "feet", texture = T.sparkle, rate = 16, lifetime = { 0.6, 1.1 }, speed = { 4, 7 }, size = { 0.35, 0 }, spread = { 40, 40 }, accel = Vector3.new(0, -14, 0), light = 1, color = { "secondary", "primary" } },
			{ type = "emitter", at = "feet", offset = Vector3.new(0, 0.3, 0), texture = T.smoke, rate = 8, lifetime = { 1.2, 2 }, speed = { 0.5, 1.2 }, size = { 1.5, 3.5 }, transparency = { 0.6, 1 }, spread = { 80, 80 }, light = 0.4, color = "secondary" },
			{ type = "light", at = "root", brightness = 2, range = 12, color = "primary" },
		},
	},
	six_seven_sigil = {
		primary = rgb(190, 90, 255),
		secondary = rgb(255, 210, 80),
		elements = {
			{ type = "ring", at = "feet", offset = Vector3.new(0, 0.12, 0), radius = 3.2, count = 20, size = Vector3.new(0.5, 0.08, 0.16), shape = "Block", color = "primary", spin = 40 },
			{ type = "ring", at = "feet", offset = Vector3.new(0, 0.14, 0), radius = 2.2, count = 7, size = Vector3.new(0.3, 0.08, 0.3), shape = "Block", color = "secondary", spin = -70, tumbleY = 180 },
			{ type = "part", at = "feet", offset = CFrame.new(0, 0.06, 0) * CFrame.Angles(0, 0, math.rad(90)), size = Vector3.new(0.05, 7, 7), shape = "Cylinder", color = "primary", transparency = 0.75, pulse = { amp = 0.05, speed = 3 } },
			{ type = "text", at = "root", offset = Vector3.new(1.9, 0.4, -0.6), text = "6", size = 1.6, color = "secondary", bob = { amp = 0.45, speed = 4 }, font = "display" },
			{ type = "text", at = "root", offset = Vector3.new(-1.9, 0.4, -0.6), text = "7", size = 1.6, color = "secondary", bob = { amp = 0.45, speed = 4, phase = math.pi }, font = "display" },
			{ type = "emitter", at = "feet", texture = T.vortex, rate = 14, lifetime = { 1, 1.6 }, speed = { 3, 6 }, size = { 0.8, 0 }, spread = { 12, 12 }, light = 1, color = { "primary", "secondary" } },
			{ type = "emitter", body = true, texture = T.sparkle, rate = 10, lifetime = { 0.5, 1 }, speed = { 0.5, 1.5 }, size = { 0.3, 0 }, light = 1, color = "secondary" },
			{ type = "light", at = "feet", offset = Vector3.new(0, 1, 0), brightness = 2.5, range = 12, color = "primary" },
		},
	},

	---------------------------------------------------------------- Mythic
	rizz_crown = {
		primary = rgb(255, 200, 50),
		secondary = rgb(255, 120, 180),
		highlight = true,
		elements = {
			-- Crown: band + outward spikes + jewel + spike-tip pearls.
			{ type = "ring", at = "head", offset = Vector3.new(0, 0.72, 0), radius = 0.62, count = 14, size = Vector3.new(0.3, 0.22, 0.12), shape = "Block", color = "primary", faceOut = true },
			{ type = "ring", at = "head", offset = Vector3.new(0, 1.02, 0), radius = 0.64, count = 7, size = Vector3.new(0.14, 0.5, 0.14), shape = "Block", color = "primary", outward = 14, faceOut = true },
			{ type = "ring", at = "head", offset = Vector3.new(0, 1.3, 0), radius = 0.7, count = 7, size = Vector3.new(0.17, 0.17, 0.17), shape = "Ball", color = "secondary", wave = { amp = 0.03, speed = 5 } },
			{ type = "part", at = "head", offset = CFrame.new(0, 0.78, -0.66) * CFrame.Angles(0, 0, math.rad(45)), size = Vector3.new(0.26, 0.26, 0.1), material = "Glass", color = rgb(255, 40, 90), spin = Vector3.new(0, 0, 60) },
			{ type = "ring", at = "root", offset = Vector3.new(0, 0.5, 0), radius = 2.8, count = 4, texts = { "💖", "😏", "💖", "👑" }, textSize = 1.1, spin = 60, wave = { amp = 0.5, speed = 1.6 } },
			{ type = "emitter", at = "head", offset = Vector3.new(0, 1, 0), texture = T.sparkle, rate = 18, lifetime = { 0.6, 1.2 }, speed = { 1, 3 }, size = { 0.4, 0 }, spread = { 50, 50 }, light = 1, color = { "primary", "secondary" } },
			{ type = "emitter", body = true, texture = T.sparkle, rate = 18, lifetime = { 0.8, 1.4 }, speed = { 0.5, 1.5 }, size = { 0.35, 0 }, accel = Vector3.new(0, 1, 0), light = 1, color = "primary" },
			{ type = "emitter", body = true, texture = T.glow, rate = 8, lifetime = { 1, 1.6 }, speed = { 0.1, 0.4 }, size = { 3, 4.5 }, transparency = { 0.85, 1 }, light = 1, color = "primary" },
			{ type = "light", at = "head", brightness = 3, range = 14, color = "primary" },
		},
	},
	mogger_eclipse = {
		primary = rgb(170, 70, 255),
		secondary = rgb(255, 150, 60),
		highlight = true,
		elements = {
			-- Black sun behind the head with a pulsing corona.
			{ type = "part", at = "head", offset = CFrame.new(0, 0.3, 1.1) * CFrame.Angles(0, math.rad(90), 0), size = Vector3.new(0.1, 3, 3), shape = "Cylinder", material = "SmoothPlastic", color = rgb(8, 6, 14) },
			{ type = "ring", at = "head", offset = Vector3.new(0, 0.3, 1.16), plane = "vertical", radius = 1.65, count = 18, size = Vector3.new(0.12, 0.55, 0.06), shape = "Block", color = { "secondary", "primary" }, faceOut = true, pulse = { amp = 0.12, speed = 3 }, spin = 20 },
			{ type = "ring", at = "head", offset = Vector3.new(0, 0.3, 1.18), plane = "vertical", radius = 2.25, count = 10, size = Vector3.new(0.16, 0.16, 0.16), shape = "Ball", color = "primary", spin = -45 },
			{ type = "emitter", at = "feet", offset = Vector3.new(0, 0.5, 0), texture = T.smoke, rate = 14, lifetime = { 1.5, 2.5 }, speed = { 1, 2.5 }, size = { 2, 5 }, transparency = { 0.4, 1 }, spread = { 50, 50 }, rotSpeed = { -60, 60 }, light = 0, lightInfluence = 0, color = rgb(25, 10, 40) },
			{ type = "emitter", at = "head", offset = Vector3.new(0, 0.3, 1.1), texture = T.sparks, rate = 18, lifetime = { 0.4, 0.9 }, speed = { 3, 6 }, size = { 0.4, 0 }, spread = { 180, 180 }, light = 1, color = { "secondary", "primary" } },
			{ type = "emitter", body = true, texture = T.implode, rate = 6, lifetime = { 0.8, 1.2 }, speed = { 0, 0.2 }, size = { 5, 0 }, transparency = { 0.6, 1 }, light = 1, color = "primary" },
			{ type = "text", at = "head", offset = Vector3.new(-1.8, 1, 0), text = "🗿", size = 1.3, bob = { amp = 0.2, speed = 1.4 } },
			{ type = "light", at = "head", brightness = 3, range = 14, color = "primary" },
		},
	},
	cooked_inferno = {
		primary = rgb(255, 120, 30),
		secondary = rgb(255, 40, 20),
		highlight = true,
		elements = {
			{ type = "emitter", body = true, texture = T.fire, rate = 24, lifetime = { 0.5, 0.9 }, speed = { 2, 4 }, size = { 2.4, 0.4 }, transparency = { 0.15, 1 }, accel = Vector3.new(0, 6, 0), rotSpeed = { -90, 90 }, light = 1, color = { "primary", "secondary" } },
			{ type = "ring", at = "feet", offset = Vector3.new(0, 0.3, 0), radius = 2.6, count = 6, size = Vector3.new(0.3, 0.3, 0.3), shape = "Ball", color = "primary", transparency = 0.3, spin = 60, emitter = { texture = T.fire, rate = 3, lifetime = { 0.4, 0.7 }, speed = { 2, 4 }, size = { 1.2, 0.2 }, light = 1, color = { "primary", "secondary" } } },
			{ type = "emitter", body = true, texture = T.sparks, rate = 14, lifetime = { 0.8, 1.6 }, speed = { 3, 7 }, size = { 0.3, 0 }, accel = Vector3.new(0, 4, 0), light = 1, color = "primary" },
			{ type = "emitter", at = "head", offset = Vector3.new(0, 2, 0), texture = T.smoke, rate = 4, lifetime = { 2, 3 }, speed = { 1, 2 }, size = { 2, 5 }, transparency = { 0.5, 1 }, light = 0, lightInfluence = 1, color = rgb(60, 50, 50) },
			{ type = "text", at = "head", offset = Vector3.new(0, 2.2, 0), text = "COOKED 🔥", size = 1, color = "primary", bob = { amp = 0.12, speed = 6 }, font = "display", shake = 0.06 },
			{ type = "light", at = "root", brightness = 4, range = 16, color = "primary", flicker = true },
		},
	},

	---------------------------------------------------------------- Secret
	goated_halo_666 = {
		primary = rgb(255, 30, 50),
		secondary = rgb(255, 190, 60),
		highlight = true,
		elements = {
			{ type = "ring", at = "head", offset = Vector3.new(0, 1.45, 0), radius = 1.15, count = 24, size = Vector3.new(0.22, 0.22, 0.22), shape = "Ball", color = "primary", spin = 90, wave = { amp = 0.05, speed = 6 } },
			{ type = "ring", at = "head", offset = Vector3.new(0, 1.45, 0), radius = 1.5, count = 24, size = Vector3.new(0.3, 0.06, 0.12), shape = "Block", color = "secondary", spin = -50, faceOut = true },
			{ type = "ring", at = "head", offset = Vector3.new(0, 2.15, 0), radius = 1, count = 3, texts = { "6", "6", "6" }, textSize = 1.3, textColor = "primary", spin = 120, font = "display" },
			-- Goat horns.
			{ type = "part", at = "head", offset = CFrame.new(-0.45, 0.6, 0) * CFrame.Angles(0, 0, math.rad(35)), size = Vector3.new(0.18, 0.7, 0.18), shape = "Block", color = "primary" },
			{ type = "part", at = "head", offset = CFrame.new(-0.72, 1.02, 0.05) * CFrame.Angles(0, 0, math.rad(65)), size = Vector3.new(0.13, 0.5, 0.13), shape = "Block", color = "secondary" },
			{ type = "part", at = "head", offset = CFrame.new(0.45, 0.6, 0) * CFrame.Angles(0, 0, math.rad(-35)), size = Vector3.new(0.18, 0.7, 0.18), shape = "Block", color = "primary" },
			{ type = "part", at = "head", offset = CFrame.new(0.72, 1.02, 0.05) * CFrame.Angles(0, 0, math.rad(-65)), size = Vector3.new(0.13, 0.5, 0.13), shape = "Block", color = "secondary" },
			{ type = "ring", at = "feet", offset = Vector3.new(0, 0.12, 0), radius = 3.6, count = 24, size = Vector3.new(0.6, 0.08, 0.14), shape = "Block", color = "primary", spin = 25 },
			-- Giant cursed halo wheel behind the body.
			{ type = "ring", at = "torso", offset = Vector3.new(0, 0.6, 1.6), plane = "vertical", radius = 3.4, count = 30, size = Vector3.new(0.12, 0.7, 0.08), shape = "Block", color = { "primary", "secondary" }, faceOut = true, spin = 30, pulse = { amp = 0.06, speed = 2.5 } },
			{ type = "text", at = "root", offset = Vector3.new(2.6, 1.6, 0), text = "🐐", size = 1.5, bob = { amp = 0.3, speed = 1.5 } },
			{ type = "emitter", body = true, texture = T.fire, rate = 26, lifetime = { 0.5, 1 }, speed = { 2, 5 }, size = { 2.8, 0.4 }, transparency = { 0.2, 1 }, accel = Vector3.new(0, 7, 0), rotSpeed = { -90, 90 }, light = 1, color = { "primary", rgb(80, 0, 10) } },
			{ type = "emitter", at = "head", offset = Vector3.new(0, 1.45, 0), texture = T.sparks, rate = 20, lifetime = { 0.5, 1 }, speed = { 2, 5 }, size = { 0.4, 0 }, spread = { 180, 30 }, light = 1, color = { "secondary", "primary" } },
			{ type = "emitter", at = "feet", texture = T.vortex, rate = 12, lifetime = { 1, 1.6 }, speed = { 5, 9 }, size = { 1.2, 0 }, spread = { 10, 10 }, light = 1, color = "primary" },
			{ type = "emitter", at = "feet", offset = Vector3.new(0, 0.2, 0), texture = T.smoke, rate = 10, lifetime = { 2, 3 }, speed = { 0.8, 1.6 }, size = { 3, 6 }, transparency = { 0.4, 1 }, spread = { 70, 70 }, light = 0, lightInfluence = 0, color = rgb(30, 0, 5) },
			{ type = "light", at = "head", brightness = 5, range = 20, color = "primary", flicker = true },
		},
	},
	final_boss_aura = {
		primary = rgb(230, 20, 40),
		secondary = rgb(255, 230, 120),
		highlight = true,
		elements = {
			{ type = "bossbar", at = "head", offset = Vector3.new(0, 2.6, 0), text = "FINAL BOSS", color = "primary" },
			-- Arena debris orbiting the body.
			{ type = "ring", at = "root", offset = Vector3.new(0, 0, 0), radius = 4.2, count = 8, size = Vector3.new(0.7, 0.55, 0.6), shape = "Block", material = "Slate", color = rgb(60, 50, 55), spin = 35, tumble = 70, wave = { amp = 1.2, speed = 1.1 } },
			{ type = "ripple", at = "feet", rings = 2, count = 24, maxRadius = 7, period = 1.6, size = 0.32, colors = { "secondary", "primary" } },
			{ type = "lightning", at = "root", count = 2, radius = 3.2, height = 4, interval = 0.1, width = 0.25, color = "primary" },
			{ type = "emitter", body = true, texture = T.fire, rate = 24, lifetime = { 0.6, 1 }, speed = { 2, 5 }, size = { 3, 0.4 }, transparency = { 0.2, 1 }, accel = Vector3.new(0, 7, 0), rotSpeed = { -90, 90 }, light = 1, color = { "primary", rgb(60, 0, 0) } },
			{ type = "emitter", at = "feet", offset = Vector3.new(0, 0.1, 0), texture = T.shockwave, rate = 1.2, lifetime = { 0.9, 0.9 }, speed = { 0.01, 0.01 }, size = { 0, 14 }, transparency = { 0.2, 1 }, spread = { 0, 0 }, orientation = "VelocityPerpendicular", light = 1, color = "secondary" },
			{ type = "emitter", body = true, texture = T.sparks, rate = 20, lifetime = { 0.6, 1.2 }, speed = { 4, 8 }, size = { 0.4, 0 }, light = 1, color = { "secondary", "primary" } },
			{ type = "emitter", at = "feet", offset = Vector3.new(0, 0.3, 0), texture = T.boom, rate = 8, lifetime = { 1.5, 2.5 }, speed = { 1, 2 }, size = { 3, 7 }, transparency = { 0.5, 1 }, spread = { 80, 80 }, light = 0, lightInfluence = 0, color = rgb(40, 10, 10) },
			{ type = "light", at = "root", brightness = 5, range = 20, color = "primary", flicker = true },
		},
	},
	infinite_aura = {
		primary = rgb(120, 220, 255),
		secondary = rgb(200, 120, 255),
		highlight = true,
		cycleHue = true, -- slowly shifts through cosmic hues even unmutated
		elements = {
			{ type = "figure8", at = "root", offset = Vector3.new(0, 0.4, 0), count = 30, scale = 6.5, speed = 0.6, size = 0.5, colors = { "primary", "secondary" }, trail = true },
			{ type = "figure8", at = "head", offset = Vector3.new(0, 1.7, 0), plane = "vertical", count = 18, scale = 2.4, speed = 1.2, size = 0.26, colors = { "secondary", "primary" } },
			{ type = "ring", at = "root", offset = Vector3.new(0, 0.2, 0), radius = 1.8, count = 6, size = Vector3.new(0.22, 0.22, 0.22), shape = "Ball", color = rgb(255, 255, 255), spin = 240, wave = { amp = 1.4, speed = 2.5 }, trail = true },
			{ type = "emitter", body = true, texture = T.sparkle, rate = 30, lifetime = { 1, 2 }, speed = { 1, 4 }, size = { 0.55, 0 }, light = 1, color = { "primary", "secondary" } },
			{ type = "emitter", at = "feet", offset = Vector3.new(0, 0.1, 0), texture = T.vortex, rate = 4, lifetime = { 1.6, 1.6 }, speed = { 0.01, 0.01 }, size = { 6, 9 }, transparency = { 0.4, 1 }, spread = { 0, 0 }, orientation = "VelocityPerpendicular", rotSpeed = { 60, 120 }, light = 1, color = { "secondary", "primary" } },
			{ type = "emitter", body = true, texture = T.glow, rate = 8, lifetime = { 1, 1.6 }, speed = { 0.1, 0.4 }, size = { 4, 6 }, transparency = { 0.85, 1 }, light = 1, color = "primary" },
			{ type = "emitter", at = "head", offset = Vector3.new(0, 1.7, 0), texture = T.core, rate = 3, lifetime = { 0.6, 1 }, speed = { 0, 0.2 }, size = { 1, 3 }, transparency = { 0.5, 1 }, light = 1, color = "secondary" },
			{ type = "light", at = "root", brightness = 5, range = 20, color = "primary" },
		},
	},
}

return AuraVfxConfig
