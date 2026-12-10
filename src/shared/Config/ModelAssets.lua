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
