-- Uploaded image asset ids (generated with ForgeGUI, published to the
-- owner's Roblox account). Source PNGs live in /assets/forgegui.
-- Anything missing here falls back to an emoji in the UI.

return {
	menu = {
		Capsules = "rbxassetid://132506795027011",
		Auras = "rbxassetid://78799112161487",
		Rewards = "rbxassetid://74353559665583",
		Ascend = "rbxassetid://101957127592442",
		Shop = "rbxassetid://98286570201111",
		Top = "rbxassetid://97417006102210",
	},
	capsule = {
		Standard = "rbxassetid://124098113839242",
		Gym = "rbxassetid://126828341656217",
		Sigma = "rbxassetid://102325451736897",
		Mogger = "rbxassetid://129421333325492",
		Premium = "rbxassetid://122193816568909",
	},
	currency = {
		Clout = "rbxassetid://139639046898031",
		Mog = "rbxassetid://106504017136317",
	},
	-- 9-slice UI kit (source PNGs in /assets/forgegui/ui). Read by Kit.skin:
	--   image  asset id
	--   size   source image pixel size (needed to fit slices)
	--   slice  SliceCenter rect in source pixels (nil = draw stretched/fit)
	--   scale  SliceScale for the border; fit = "height" instead scales the
	--          border so the art's full height matches the element (pills)
	-- A missing entry just means that element keeps its flat fallback look.
	ui = {
		panel = {
			image = "rbxassetid://119630990762727",
			size = Vector2.new(512, 280),
			slice = Rect.new(40, 40, 472, 240),
			scale = 0.7,
		},
		header = {
			image = "rbxassetid://135783006321377",
			size = Vector2.new(512, 171),
			slice = Rect.new(70, 80, 442, 92),
			fit = "height",
		},
		primary = {
			image = "rbxassetid://107536715417198",
			size = Vector2.new(512, 196),
			slice = Rect.new(56, 96, 456, 104),
			fit = "height",
		},
		secondary = {
			image = "rbxassetid://113150808998282",
			size = Vector2.new(512, 161),
			slice = Rect.new(52, 78, 460, 86),
			fit = "height",
		},
		danger = {
			image = "rbxassetid://82489279294193",
			size = Vector2.new(512, 195),
			slice = Rect.new(56, 96, 456, 104),
			fit = "height",
		},
		tab = {
			image = "rbxassetid://101259388566529",
			size = Vector2.new(512, 188),
			slice = Rect.new(52, 92, 460, 100),
			fit = "height",
		},
		close = {
			image = "rbxassetid://119901444072084",
			size = Vector2.new(244, 256),
		},
		card = {
			image = "rbxassetid://111414621544514",
			size = Vector2.new(512, 221),
			slice = Rect.new(36, 36, 476, 185),
			scale = 0.5,
		},
		barFrame = {
			image = "rbxassetid://94317344376747",
			size = Vector2.new(512, 66),
			slice = Rect.new(33, 32, 479, 34),
			fit = "height",
		},
		barFill = { -- white, tinted per bar via ImageColor3
			image = "rbxassetid://130920628568451",
			size = Vector2.new(512, 78),
			slice = Rect.new(39, 38, 473, 40),
			fit = "height",
		},
		statPlate = {
			image = "rbxassetid://139526707223436",
			size = Vector2.new(512, 163),
			slice = Rect.new(80, 78, 432, 86),
			fit = "height",
		},
		sideButton = {
			image = "rbxassetid://72942472219430",
			size = Vector2.new(250, 256), -- square button: drawn stretched, no slicing
		},
		toast = {
			image = "rbxassetid://89490773207472",
			size = Vector2.new(512, 146),
			slice = Rect.new(48, 48, 464, 98),
			scale = 0.6,
		},
	},
}
