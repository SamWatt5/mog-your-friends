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
	-- Sticker icons keyed by the emoji they replace (Noto Emoji 3D art,
	-- Apache-2.0, re-rendered with the dark ForgeGUI-style outline + drop
	-- shadow; source PNGs in /assets/icons, named by codepoint). Uploaded to
	-- the owner's account. Read via Art.emoji(e), which ignores the U+FE0F
	-- variation selector, so "🏋️" and "🏋" both hit the same entry. Any emoji
	-- missing here just renders as text.
	emoji = {
		["🤫"] = "rbxassetid://96161127017421", -- U+1F92B
		["💪"] = "rbxassetid://131617192046879", -- U+1F4AA
		["🧴"] = "rbxassetid://76323570850924", -- U+1F9F4
		["🏋"] = "rbxassetid://120152881803232", -- U+1F3CB
		["😴"] = "rbxassetid://88311171911482", -- U+1F634
		["🥤"] = "rbxassetid://85953912221394", -- U+1F964
		["🔩"] = "rbxassetid://93791179968873", -- U+1F529
		["🥊"] = "rbxassetid://134670393610923", -- U+1F94A
		["🏃"] = "rbxassetid://130848579460742", -- U+1F3C3
		["🎭"] = "rbxassetid://102258533661527", -- U+1F3AD
		["🥒"] = "rbxassetid://128545624474290", -- U+1F952
		["🧊"] = "rbxassetid://133766742786978", -- U+1F9CA
		["🦷"] = "rbxassetid://79419798347213", -- U+1F9B7
		["🥶"] = "rbxassetid://119806427660443", -- U+1F976
		["👁"] = "rbxassetid://121984663766520", -- U+1F441
		["📵"] = "rbxassetid://81157692757446", -- U+1F4F5
		["⏰"] = "rbxassetid://96591846944014", -- U+23F0
		["🗿"] = "rbxassetid://116369217228281", -- U+1F5FF
		["🎡"] = "rbxassetid://133919162961912", -- U+1F3A1
		["🎁"] = "rbxassetid://77335096697756", -- U+1F381
		["🎟"] = "rbxassetid://102122479429464", -- U+1F39F
		["🎫"] = "rbxassetid://82820605281180", -- U+1F3AB
		["💰"] = "rbxassetid://136863552653669", -- U+1F4B0
		["🍀"] = "rbxassetid://116448739720709", -- U+1F340
		["💊"] = "rbxassetid://107197206807141", -- U+1F48A
		["🤑"] = "rbxassetid://104833124843176", -- U+1F911
		["✨"] = "rbxassetid://97356603162000", -- U+2728
		["⚡"] = "rbxassetid://130094910309335", -- U+26A1
		["🤖"] = "rbxassetid://71578781209199", -- U+1F916
		["🔥"] = "rbxassetid://82973399351416", -- U+1F525
		["💎"] = "rbxassetid://85724985984334", -- U+1F48E
		["👑"] = "rbxassetid://79888872167538", -- U+1F451
		["🧖"] = "rbxassetid://137846081397487", -- U+1F9D6
		["⚔"] = "rbxassetid://115645977138049", -- U+2694
		["🛡"] = "rbxassetid://127701906307833", -- U+1F6E1
		["🥚"] = "rbxassetid://123722771311175", -- U+1F95A
		["📦"] = "rbxassetid://72488587198106", -- U+1F4E6
		["✅"] = "rbxassetid://140597461114411", -- U+2705
		["📜"] = "rbxassetid://76410381827726", -- U+1F4DC
		["🔒"] = "rbxassetid://135389683940387", -- U+1F512
		["⏳"] = "rbxassetid://127372599198495", -- U+23F3
		["❗"] = "rbxassetid://110264640979848", -- U+2757
		["🎯"] = "rbxassetid://102615404165177", -- U+1F3AF
		["🏆"] = "rbxassetid://136195998543541", -- U+1F3C6
		["🐾"] = "rbxassetid://125985604348544", -- U+1F43E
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
