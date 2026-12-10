-- ForgeGUI-generated 3D props placed on the hub stations by
-- server/World/ModelLoader. Keys are station keys: TaskConfig task ids for
-- the grind stations, model names for the panel pads.
--
--   id        Roblox Model asset id (owned by the game creator so
--             InsertService:LoadAsset works in live servers). 0 = no model,
--             the primitive placeholder stays.
--   height    target height in studs; the model is uniformly scaled to it
--   footprint max horizontal extent in studs (scale shrinks further if wider)
--   scale     extra multiplier applied after the auto-fit (1 = none)
--   offset    studs, in the station's facing space, from the disc top
--   rotationY degrees of extra yaw so the model's front faces the plaza
--             (all ForgeGUI imports face model -Z, which is already the
--             station's plaza-facing LookVector, so 0 everywhere)
--
-- Source GLBs: assets/forgegui/models/<key>.glb (ForgeGUI-prepared, 1 unit
-- = 1 stud, ~9.5 studs tall, bottom-centre pivot).

-- Creator Store decor (not loaded from here): stored scrubbed (no scripts,
-- anchored, pivot = bottom centre) in ServerStorage.WorldAssets of the
-- place and cloned by server/World/WorldKit.asset, with primitive
-- fallbacks when missing. Name in WorldAssets -> source asset id:
--   TreeA/TreeB/TreeC/TreeD/TreeTall, BushA/BushB  79689531752352  Yasu's Stylized Tree Pack (mvyasu)
--   Sakura        80974560057890   Stylized Sakura Tree (DoguinTheBuilder)
--   SitPress      85148210162186   Sit Press gym machine
--   PunchingBag   139858885706740  Punching Bag
--   BenchPress    109734131044193  Bench Press
--   DumbbellRack  135828978084027  Dumbbell Rack (cube3D)
--   Crystals      73894899236917   Crystals pack
--   CrystalBig    71763728043131   Stylized crystal (union)
--   StreetLamp    15472204631      Street Lamp Light
--   Fountain      13654372733      Water fountain (Mint Cafe)
--   RockSpire     71535302908047   Sea Stack (cube3D)
--   Throne        93276497804592   Royal Lion Throne (keeps its Seat)
-- Skyboxes (ids in ZoneConfig): 110638127709480 vaporwave, 100556987073859 purple galaxy.

export type Entry = {
	id: number,
	height: number,
	footprint: number,
	scale: number,
	offset: Vector3,
	rotationY: number,
}

local ModelAssets: { [string]: Entry } = {
	-- Grind stations (disc is 16 studs wide)
	gym = { id = 108186548561945, height = 9, footprint = 14, scale = 1, offset = Vector3.zero, rotationY = 0 },
	skincare = { id = 99646156286517, height = 11, footprint = 13, scale = 1, offset = Vector3.zero, rotationY = 0 },
	sleep_schedule = { id = 77649105956429, height = 8, footprint = 14, scale = 1, offset = Vector3.zero, rotationY = 0 },
	mewing = { id = 75315155372085, height = 12, footprint = 12, scale = 1, offset = Vector3.zero, rotationY = 0 },
	jaw_reps = { id = 122051160233271, height = 9, footprint = 13, scale = 1, offset = Vector3.zero, rotationY = 0 },

	-- Panel pads (disc is 20 studs wide)
	CapsuleMachine = { id = 85540944482421, height = 16, footprint = 16, scale = 1, offset = Vector3.zero, rotationY = 0 },
	AscendAltar = { id = 129090135428486, height = 14, footprint = 16, scale = 1, offset = Vector3.zero, rotationY = 0 },
	RewardPad = { id = 72955653428513, height = 9, footprint = 15, scale = 1, offset = Vector3.zero, rotationY = 0 },
}

return ModelAssets
