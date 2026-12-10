-- 3D crate-opening cutscene (Pet Sim / Anime Defenders style), driven by
-- HatchReveal. The camera takes over, one chunky crate per pull
-- (client/World/CrateModels) slams down in front of the player, bounces,
-- rocks harder and harder while its seams glow the colour of what's inside,
-- then the crates burst one by one (best last): pieces fly apart, sparkles,
-- confetti, emoji, light rays, a light pillar for Epic+, a coloured screen
-- flash, camera shake, and a floating rarity banner per reward.
--   Mythic+: lights go down and the crates heart-beat before the burst.
--   Secret:  rays and pillar cycle through the rainbow.
--
-- API (HatchReveal owns queueing and the 2D cards that follow):
--   CrateCutscene.start(capsuleId, results, ctx) -> Session?
--     ctx = { layer: Frame (full-screen 2D layer), isSkipping: () -> boolean,
--             setHint: (string) -> (), quick: boolean? }
--     nil when the cutscene can't run (no character, already in a camera
--     cutscene, boxed in by walls): HatchReveal falls back to the 2D reveal.
--   session:run()    yields through drop -> charge -> bursts; the scene
--                    keeps animating behind the cards afterwards.
--   session:finish() destroys everything and gives the camera/UI back.
--                    Idempotent; also runs on respawn/death and from a
--                    watchdog, so the camera can never stay stuck.
--
-- Everything 3D is local (client-created) and lives in one Workspace folder.
-- Debris/confetti/emoji run on a tiny anchored "sim" (custom gravity +
-- BulkMoveTo) instead of physics, so it's cheap and identical on phones.
-- The voxel models shatter into cubes of a few cells on burst.
--
-- Pluggable "kinds": the stage planning, camera, drop -> charge -> burst
-- timeline, effects, safety nets and cleanup are shared; what gets opened and
-- what it reveals come from a kind table. The crate kind is the default;
-- client/UI/EggCutscene passes an egg kind (voxel eggs + hatched pet):
--   CrateCutscene.startKind(kind, id, results, ctx) -> Session?
--   kind = {
--     name: string,                          -- Workspace folder name
--     build: (id) -> (Model, CrateInfo),     -- see CrateModels
--     rank: (result) -> number,              -- RarityConfig.order index
--     rarity: (result) -> string,
--     title: (id) -> string,                 -- hint while dropping
--     banner: (crate, big) -> { title, name, sub, accent, rainbow, offsetY },
--     emoji: { string }?, wobble: number?, hold: ((best) -> number)?,
--     onBurst: ((session, crate, fx: BasePart, isBest) -> ())?,
--     onStep: ((session, dt) -> ())?,
--   }
-- Only one cutscene (any kind) runs at a time: CrateCutscene.isActive().

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local AuraUtil = require(ReplicatedStorage.Shared.AuraUtil)
local Format = require(ReplicatedStorage.Shared.Format)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local CapsuleConfig = require(ReplicatedStorage.Shared.Config.CapsuleConfig)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)
local MutationConfig = require(ReplicatedStorage.Shared.Config.MutationConfig)

local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Effects = require(script.Parent.Effects)
local CrateModels = require(script.Parent.Parent.World.CrateModels)

local CrateCutscene = {}

local MYTHIC_RANK = 5
local SECRET_RANK = 6
local MAX_CRATES = 10
local PER_ROW = 5
local SPACING = 6.4
local ROW_DEPTH = 6.5
local FOV = 55
local MAX_BITS = 260 -- live debris + confetti + emoji, all crates together
local WATCHDOG = 45 -- seconds: hard cap on any one cutscene
local BIND_NAME = "CrateCutsceneCamera"

local TEX = {
	sparkle = "rbxasset://textures/particles/sparkles_main.dds",
	sparks = "rbxasset://textures/particles/fire_sparks_main.dds",
	core = "rbxasset://textures/particles/explosion01_core_main.dds",
	shock = "rbxasset://textures/particles/explosion01_shockwave_main.dds",
	smoke = "rbxasset://textures/particles/smoke_main.dds",
	glow = "rbxasset://textures/particles/explosion01_implosion_main.dds", -- soft radial: beam light
}

-- Soft light beam (rays, pillar): additive, camera-facing, the radial glow
-- texture stretched along it so it feathers at the edges and both ends.
local function softBeam(parent: Instance, a0: Attachment, a1: Attachment, color: Color3, width: number): Beam
	local beam = Instance.new("Beam")
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.Texture = TEX.glow
	beam.TextureMode = Enum.TextureMode.Stretch
	beam.TextureLength = 1
	beam.TextureSpeed = 0
	beam.FaceCamera = true
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.Segments = 1
	beam.Width0 = width
	beam.Width1 = width
	beam.Color = ColorSequence.new(color)
	beam.Transparency = NumberSequence.new(0)
	beam.Parent = parent
	return beam
end

local EMOJI = { "✨", "💎", "🔥", "⭐", "💰", "🗿", "💪", "👑", "🤑", "😎", "🪙", "💯" }
local CONFETTI = {
	Color3.fromRGB(255, 80, 110),
	Color3.fromRGB(255, 220, 70),
	Color3.fromRGB(80, 220, 255),
	Color3.fromRGB(120, 255, 140),
	Color3.fromRGB(200, 110, 255),
	Color3.new(1, 1, 1),
}

local active = nil -- the running Session, if any

local function rarityColor(rarity: string): Color3
	local info = RarityConfig[rarity]
	return info and info.color or Color3.new(1, 1, 1)
end

-- The default kind: capsule crates revealing Auras.
local CRATE_KIND = {
	name = "CrateCutscene",
	build = CrateModels.build,
	rank = function(result)
		return AuraUtil.rarityIndex(result.rarity)
	end,
	rarity = function(result)
		return result.rarity
	end,
	title = function(capsuleId: string): string
		local capsule = CapsuleConfig.byId[capsuleId]
		return capsule and capsule.name or ""
	end,
	banner = function(crate, big: boolean)
		local result = crate.result
		local _, mutation = AuraUtil.parse(result.itemId)
		local mutationDef = mutation and MutationConfig.byName[mutation]
		return {
			title = string.upper(if mutation then mutation .. " " .. result.rarity else result.rarity),
			name = AuraUtil.displayName(result.itemId),
			sub = ("+%s $/s"):format(Format.abbreviate(AuraUtil.income(result.itemId))) .. (if result.isNew then "  NEW!" else ""),
			accent = mutationDef and mutationDef.color or crate.color,
			rainbow = crate.rank >= SECRET_RANK or mutation == "Rainbow",
			offsetY = crate.info.height * 0.5 + (if big then 1.9 else 1.6),
		}
	end,
	emoji = EMOJI,
	hold = function(best: number): number
		return if best >= MYTHIC_RANK then 1.2 else 0.8
	end,
}
CrateCutscene.CRATE_KIND = CRATE_KIND

---------------------------------------------------------------- helpers

local soundModule = nil
local function sfx(name: string)
	if soundModule == nil then
		local ok, result = pcall(function()
			return require(script.Parent.Parent.Sound)
		end)
		soundModule = ok and result or false
	end
	if soundModule then
		pcall(soundModule.play, name)
	end
end

local function tween(instance: Instance, seconds: number, props, style: Enum.EasingStyle?, direction: Enum.EasingDirection?): Tween
	local t = TweenService:Create(instance, TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out), props)
	t:Play()
	return t
end

local function rand(a: number, b: number): number
	return a + math.random() * (b - a)
end

local function anchorPart(parent: Instance, cf: CFrame, size: number?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	p.Size = Vector3.one * (size or 0.2)
	p.CFrame = cf
	p.Parent = parent
	return p
end

local function emitter(parent: Instance, props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Enabled = false
	e.LightEmission = 1
	e.LightInfluence = 0
	e.SpreadAngle = Vector2.new(180, 180)
	e.Rotation = NumberRange.new(0, 360)
	for key, value in props do
		(e :: any)[key] = value
	end
	e.Parent = parent
	return e
end

local function ns(a: number, b: number, c: number?): NumberSequence
	if c then
		return NumberSequence.new({
			NumberSequenceKeypoint.new(0, a),
			NumberSequenceKeypoint.new(0.3, b),
			NumberSequenceKeypoint.new(1, c),
		})
	end
	return NumberSequence.new(a, b)
end

-- Breaks a voxel model's merged boxes into cubes of a few cells (at least
-- two voxel cells; bigger when the model would exceed `budget` pieces).
-- Invisible decal holders stay whole so their painted text flies too.
-- Returns the pieces; the original boxes are destroyed.
local function shatter(parts: { BasePart }, budget: number, unit: number): { BasePart }
	local c0 = math.max(unit * 2, 0.5)
	local function cells(size: Vector3, c: number): (number, number, number)
		-- Thin rows/plates break into shorter bits so pieces stay cube-ish
		-- (relaxed along with c when over budget).
		local thin = math.min(size.X, size.Y, size.Z)
		local cc = math.min(c, math.max(unit * 2, thin * 2.5) * (c / c0))
		return math.max(1, math.ceil(size.X / cc - 0.05)), math.max(1, math.ceil(size.Y / cc - 0.05)), math.max(1, math.ceil(size.Z / cc - 0.05))
	end
	local c = c0
	for _ = 1, 14 do
		local n = 0
		for _, p in parts do
			if p.Transparency >= 1 then
				n += 1
			else
				local nx, ny, nz = cells(p.Size, c)
				n += nx * ny * nz
			end
		end
		if n <= budget then
			break
		end
		c *= 1.25
	end
	local out = {}
	for _, p in parts do
		local nx, ny, nz = cells(p.Size, c)
		if p.Transparency >= 1 or nx * ny * nz == 1 then
			table.insert(out, p)
			continue
		end
		local piece = p.Size / Vector3.new(nx, ny, nz)
		local half = Vector3.new(nx, ny, nz) * 0.5
		for ix = 1, nx do
			for iy = 1, ny do
				for iz = 1, nz do
					local q = Instance.new("Part")
					q.Anchored = true
					q.CanCollide = false
					q.CanQuery = false
					q.CanTouch = false
					q.CastShadow = false
					q.TopSurface = Enum.SurfaceType.Smooth
					q.BottomSurface = Enum.SurfaceType.Smooth
					q.Color = p.Color
					q.Material = p.Material
					q.Transparency = p.Transparency
					q.Reflectance = p.Reflectance
					q.Size = piece
					q.CFrame = p.CFrame * CFrame.new((Vector3.new(ix, iy, iz) - Vector3.new(0.5, 0.5, 0.5) - half) * piece)
					q.Parent = p.Parent
					table.insert(out, q)
				end
			end
		end
		p:Destroy()
	end
	-- Still over (many tiny boxes): drop random extras, they vanish in the flash.
	while #out > budget do
		local i = math.random(#out)
		out[i]:Destroy()
		out[i] = out[#out]
		out[#out] = nil
	end
	return out
end

---------------------------------------------------------------- sim

-- Anchored "particles" with custom gravity, drag, a ground bounce and a fade.
local Sim = {}
Sim.__index = Sim

function Sim.new()
	return setmetatable({ bits = {} }, Sim)
end

function Sim:count(): number
	return #self.bits
end

-- opts: gravity, drag, bounce, ground (world Y), life, fade, label (TextLabel to fade)
function Sim:add(part: BasePart, velocity: Vector3, spin: Vector3, opts)
	table.insert(self.bits, {
		part = part,
		pos = part.Position,
		rot = part.CFrame.Rotation,
		vel = velocity,
		spin = spin,
		age = 0,
		life = opts.life or 2,
		fade = opts.fade or 0.5,
		gravity = opts.gravity or 60,
		drag = opts.drag or 0,
		bounce = opts.bounce or 0.3,
		ground = opts.ground,
		half = math.min(part.Size.X, part.Size.Y, part.Size.Z) * 0.5,
		baseTransparency = part.Transparency,
		label = opts.label,
	})
end

function Sim:step(dt: number)
	local parts, cframes = {}, {}
	local bits = self.bits
	local i = 1
	while i <= #bits do
		local b = bits[i]
		b.age += dt
		if b.age >= b.life or not b.part.Parent then
			b.part:Destroy()
			bits[i] = bits[#bits]
			bits[#bits] = nil
			continue
		end
		local vel = b.vel + Vector3.new(0, -b.gravity * dt, 0)
		if b.drag > 0 then
			vel *= math.max(0, 1 - b.drag * dt)
		end
		local pos = b.pos + vel * dt
		if b.ground and pos.Y < b.ground + b.half then
			pos = Vector3.new(pos.X, b.ground + b.half, pos.Z)
			vel = Vector3.new(vel.X * 0.55, math.abs(vel.Y) * b.bounce, vel.Z * 0.55)
			b.spin *= 0.5
		end
		b.vel, b.pos = vel, pos
		local spinMag = b.spin.Magnitude
		if spinMag > 1e-3 then
			b.rot = CFrame.fromAxisAngle(b.spin / spinMag, spinMag * dt) * b.rot
		end
		table.insert(parts, b.part)
		table.insert(cframes, b.rot + pos)
		local remaining = b.life - b.age
		if remaining < b.fade then
			local k = 1 - remaining / b.fade
			if b.label then
				b.label.TextTransparency = k
			else
				b.part.Transparency = b.baseTransparency + (1 - b.baseTransparency) * k
			end
		end
		i += 1
	end
	if #parts > 0 then
		workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

function Sim:clear()
	for _, b in self.bits do
		b.part:Destroy()
	end
	table.clear(self.bits)
end

---------------------------------------------------------------- session

local Session = {}
Session.__index = Session

-- opts: folder (parent for 3D), layer (2D Frame or nil), compact (phones),
-- viewCf (camera CFrame provider for rays), silent (no sounds; Edit tests)
local function newSession(opts)
	local self = setmetatable({}, Session)
	self.kind = opts.kind or CRATE_KIND
	self.folder = opts.folder
	self.layer = opts.layer
	self.compact = opts.compact or false
	self.silent = opts.silent or false
	self.sim = Sim.new()
	self.crates = {}
	self.rays = {} -- { beam, a0, a1, angle, len, speed, rainbow }
	self.pillars = {} -- { beam, rainbow }
	self.billboards = {} -- { gui, bob }
	self.charge = 0
	self.chargeRate = 0
	self.clock = 0
	self.rainbow = false
	self.trauma = 0 -- camera shake energy
	self.punch = 0 -- FOV punch-in (degrees)
	self.viewCf = opts.viewCf or CFrame.new()
	self.dead = false
	return self
end

function Session:sound(name: string)
	if not self.silent then
		sfx(name)
	end
end

-- slotCf: ground point under the crate, -Z facing the camera.
function Session:addCrate(id: string, slotCf: CFrame, result, dropHeight: number)
	local kind = self.kind
	local model, info = kind.build(id)
	local rank = kind.rank(result)
	local crate = {
		model = model,
		info = info,
		slotCf = slotCf,
		result = result,
		rank = rank,
		color = rarityColor(kind.rarity(result) or "Common"),
		mutation = result.mutation,
		dropHeight = dropHeight,
		dropStart = math.huge,
		dropDur = 0.55,
		landed = false,
		popped = false,
		beat = 0,
		seed = math.random() * 100,
	}
	model:PivotTo(slotCf * CFrame.new(0, dropHeight, 0))
	model.Parent = self.folder
	table.insert(self.crates, crate)
	return crate
end

function Session:land(crate)
	local fx = anchorPart(self.folder, crate.slotCf * CFrame.new(0, 0.3, 0))
	local dust = emitter(fx, {
		Texture = TEX.smoke,
		LightEmission = 0,
		LightInfluence = 1,
		Color = ColorSequence.new(Color3.fromRGB(230, 225, 215)),
		Size = ns(1.2, 3.2),
		Transparency = ns(0.35, 1),
		Lifetime = NumberRange.new(0.5, 0.8),
		Speed = NumberRange.new(9, 14),
		Drag = 6,
		SpreadAngle = Vector2.new(85, 85),
		EmissionDirection = Enum.NormalId.Top,
	})
	dust:Emit(if self.compact then 5 else 9)
	task.delay(1.2, function()
		fx:Destroy()
	end)
	self.trauma = math.min(1, (self.trauma or 0) + 0.35)
	self:sound("thud")
end

-- Sunburst behind a burst crate: `count` soft spokes, drawn as count/2
-- beams through the centre (each beam's texture is brightest in the middle).
function Session:addRays(center: Vector3, color: Color3, count: number, len: number, rainbow: boolean)
	local anchor = anchorPart(self.folder, CFrame.new(center))
	local beams = math.max(3, math.ceil(count / 2))
	for i = 1, beams do
		local a0 = Instance.new("Attachment")
		a0.Parent = anchor
		local a1 = Instance.new("Attachment")
		a1.Parent = anchor
		local maxLen = len * 2.2 * rand(0.8, 1.15) -- the visible spoke is ~40% of the beam
		local beam = softBeam(anchor, a0, a1, color:Lerp(Color3.new(1, 1, 1), 0.25), maxLen * 0.17 * rand(0.8, 1.2))
		beam.Transparency = NumberSequence.new(0.2)
		local ray = {
			beam = beam,
			a0 = a0,
			a1 = a1,
			center = center,
			angle = (i / beams) * math.pi + rand(-0.12, 0.12),
			len = 0.5,
			maxLen = maxLen,
			width = beam.Width0,
			speed = 0.35,
			rainbow = rainbow,
			hueOffset = i / beams,
		}
		table.insert(self.rays, ray)
	end
end

function Session:addPillar(ground: Vector3, color: Color3, rainbow: boolean)
	local anchor = anchorPart(self.folder, CFrame.new(ground))
	-- Half the radial texture (TextureLength 0.5, top -> ground): brightest
	-- at the crate, feathering out up into the sky.
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 60, 0)
	a0.Parent = anchor
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -0.3, 0)
	a1.Parent = anchor
	local beam = softBeam(anchor, a0, a1, color, 1)
	beam.TextureLength = 0.5
	beam.Transparency = NumberSequence.new(0.05)
	tween(beam, 0.35, { Width0 = 9, Width1 = 9 }, Enum.EasingStyle.Back)
	table.insert(self.pillars, { beam = beam, rainbow = rainbow })
end

-- A floating reward banner over a burst crate (text from kind.banner).
function Session:addBanner(anchor: BasePart, crate, big: boolean)
	local spec = self.kind.banner(crate, big)
	local accent = spec.accent or crate.color
	local gui = Instance.new("BillboardGui")
	gui.Name = "RewardBanner"
	gui.Size = if big then UDim2.fromScale(7, 3.2) else UDim2.fromScale(5, 2.4)
	gui.StudsOffset = Vector3.new(0, 0, 0)
	gui.AlwaysOnTop = false -- (AlwaysOnTop billboards didn't render in testing)
	gui.LightInfluence = 0
	gui.MaxDistance = 500
	gui.ResetOnSpawn = false
	gui.Adornee = anchor
	gui.Parent = anchor

	local holder = Kit.new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = gui })
	local scale = Kit.new("UIScale", { Scale = 0.2, Parent = holder })
	local banner = Kit.label({
		Size = UDim2.fromScale(1, 0.4),
		BackgroundTransparency = 0,
		BackgroundColor3 = accent,
		Text = spec.title,
		TextScaled = true,
		Font = UITheme.Fonts.Display,
		Parent = holder,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.3, 0), Parent = banner })
	Kit.new("UIStroke", { Color = UITheme.Colors.Outline, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = banner })
	Kit.textStroke(banner, 3)
	Kit.new("UIPadding", { PaddingLeft = UDim.new(0.06, 0), PaddingRight = UDim.new(0.06, 0), PaddingTop = UDim.new(0.06, 0), PaddingBottom = UDim.new(0.06, 0), Parent = banner })
	if spec.rainbow then
		banner.BackgroundColor3 = Color3.new(1, 1, 1)
		Kit.new("UIGradient", {
			Name = "Rainbow",
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 80, 80)),
				ColorSequenceKeypoint.new(0.33, Color3.fromRGB(255, 230, 60)),
				ColorSequenceKeypoint.new(0.66, Color3.fromRGB(70, 200, 255)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(220, 80, 255)),
			}),
			Parent = banner,
		})
	end
	local name = Kit.label({
		Size = UDim2.fromScale(1, 0.34),
		Position = UDim2.fromScale(0, 0.42),
		Text = spec.name,
		TextScaled = true,
		Parent = holder,
	})
	Kit.textStroke(name, 3)
	local income = Kit.label({
		Size = UDim2.fromScale(1, 0.24),
		Position = UDim2.fromScale(0, 0.76),
		Text = spec.sub or "",
		TextScaled = true,
		TextColor3 = UITheme.Colors.Gold,
		Parent = holder,
	})
	Kit.textStroke(income, 2.5)

	tween(scale, 0.45, { Scale = 1 }, Enum.EasingStyle.Back)
	tween(gui, 0.6, { StudsOffset = Vector3.new(0, spec.offsetY or (crate.info.height * 0.5 + 1.6), 0) }, Enum.EasingStyle.Back)
	table.insert(self.billboards, { gui = gui, seed = crate.seed, gradient = banner:FindFirstChild("Rainbow") })
end

-- The big moment for one crate.
function Session:burst(crate, opts)
	opts = opts or {}
	if crate.popped then
		return
	end
	crate.popped = true
	local single = #self.crates == 1
	local isBest = opts.isBest or single
	local budget = if self.compact then 0.6 else 1
	if opts.skipping then
		budget *= 0.5
	end
	local rank = crate.rank
	local color = crate.color
	local groundY = crate.slotCf.Position.Y
	local center = (crate.slotCf * CFrame.new(0, crate.info.height * 0.5, 0)).Position
	local rainbow = rank >= SECRET_RANK

	-- Pieces fly apart: the voxel boxes shatter into cubes, within a share
	-- of the debris budget (leaving room for confetti/emoji and later crates).
	-- Fixed share per crate, keeping ~110 bits for confetti/emoji (the best
	-- crate's go last and must not be starved), and never past what's left.
	local share = math.floor((MAX_BITS - 110) / math.max(1, #self.crates))
	share = math.min(share, MAX_BITS - self.sim:count() - 60)
	local pieceBudget = math.clamp(share, 12, if self.compact then 45 else 80)
	if opts.skipping then
		pieceBudget = math.floor(pieceBudget * 0.6)
	end
	local boxes = {}
	for _, part in crate.model:GetDescendants() do
		if part:IsA("BasePart") and part ~= crate.info.core then
			table.insert(boxes, part)
		end
	end
	for _, part in shatter(boxes, pieceBudget, crate.info.unit or 0.3) do
		-- (Invisible decal holders fly too, so their painted text goes with the debris.)
		if self.sim:count() < MAX_BITS then
			local away = part.Position - center
			away = if away.Magnitude > 0.05 then away.Unit else Vector3.yAxis
			-- Don't fling big chunks into the lens: damp the toward-camera part.
			local toCam = -self.viewCf.LookVector
			away -= toCam * math.max(0, away:Dot(toCam)) * 0.85
			local vel = away * rand(10, 18) + Vector3.new(0, rand(10, 18), 0)
			self.sim:add(part, vel, Vector3.new(rand(-9, 9), rand(-9, 9), rand(-9, 9)), {
				gravity = 70,
				bounce = 0.35,
				ground = groundY,
				life = rand(1.1, 1.6),
				fade = 0.45,
			})
		else
			part:Destroy() -- over the debris budget: just vanish in the flash
		end
	end
	crate.info.core:Destroy()

	-- Particles: flash core, shockwave, sparkles, sparks.
	local fx = anchorPart(self.folder, CFrame.new(center))
	local attachment = Instance.new("Attachment")
	attachment.Parent = fx
	local light = Instance.new("PointLight")
	light.Color = color
	light.Brightness = if rank >= MYTHIC_RANK then 12 else 7
	light.Range = 26
	light.Shadows = false
	light.Parent = fx
	tween(light, 1.2, { Brightness = 1.2, Range = 12 })
	emitter(attachment, {
		Texture = TEX.core,
		Color = ColorSequence.new(color:Lerp(Color3.new(1, 1, 1), 0.4)),
		Size = ns(4, if isBest then 12 else 8),
		Transparency = ns(0, 1),
		Lifetime = NumberRange.new(0.35, 0.45),
		Speed = NumberRange.new(0),
	}):Emit(1)
	emitter(attachment, {
		Texture = TEX.shock,
		Color = ColorSequence.new(color),
		Size = ns(1, if isBest then 18 else 11),
		Transparency = ns(0.1, 1),
		Lifetime = NumberRange.new(0.5, 0.55),
		Speed = NumberRange.new(0),
	}):Emit(1)
	emitter(attachment, {
		Texture = TEX.sparkle,
		Color = ColorSequence.new(color:Lerp(Color3.new(1, 1, 1), 0.5), color),
		Size = ns(0, 0.9, 0),
		Transparency = ns(0, 0.6),
		Lifetime = NumberRange.new(0.8, 1.6),
		Speed = NumberRange.new(14, 30),
		Drag = 3,
		Acceleration = Vector3.new(0, -6, 0),
		RotSpeed = NumberRange.new(-200, 200),
	}):Emit(math.floor((if isBest then 55 else 22) * budget))
	if rank >= 4 or isBest then
		emitter(attachment, {
			Texture = TEX.sparks,
			Color = ColorSequence.new(Color3.fromRGB(255, 230, 140), color),
			Size = ns(0.6, 0.1),
			Lifetime = NumberRange.new(0.6, 1.1),
			Speed = NumberRange.new(20, 40),
			Drag = 2,
			Acceleration = Vector3.new(0, -30, 0),
		}):Emit(math.floor(30 * budget))
	end
	if crate.mutation and MutationConfig.byName[crate.mutation] then
		emitter(attachment, {
			Texture = TEX.sparkle,
			Color = ColorSequence.new(MutationConfig.byName[crate.mutation].color),
			Size = ns(0, 1.3, 0),
			Lifetime = NumberRange.new(1, 1.8),
			Speed = NumberRange.new(6, 16),
			Drag = 2,
		}):Emit(math.floor(30 * budget))
	end

	-- Confetti (spinning 3D paper bits).
	local confettiCount = math.floor((if isBest then 36 else 10) * budget)
	for _ = 1, confettiCount do
		if self.sim:count() >= MAX_BITS then
			break
		end
		local bit = Instance.new("Part")
		bit.Anchored = true
		bit.CanCollide = false
		bit.CanQuery = false
		bit.CanTouch = false
		bit.CastShadow = false
		bit.Material = Enum.Material.Neon
		bit.Size = Vector3.new(0.38, 0.05, 0.26)
		bit.Color = if math.random() < 0.35 then color else CONFETTI[math.random(#CONFETTI)]
		bit.CFrame = CFrame.new(center) * CFrame.Angles(rand(0, 6), rand(0, 6), rand(0, 6))
		bit.Parent = self.folder
		local dir = Vector3.new(rand(-1, 1), rand(0.9, 1.8), rand(-1, 1)).Unit
		self.sim:add(bit, dir * rand(16, 30), Vector3.new(rand(-14, 14), rand(-14, 14), rand(-14, 14)), {
			gravity = 16,
			drag = 1.6,
			bounce = 0,
			ground = groundY,
			life = rand(2.2, 3.4),
			fade = 0.6,
		})
	end

	-- Emoji + coins flying out.
	local emojiList = self.kind.emoji or EMOJI
	local emojiCount = math.floor((if isBest then 12 else 3) * budget + 0.5)
	for _ = 1, emojiCount do
		if self.sim:count() >= MAX_BITS then
			break
		end
		local carrier = anchorPart(self.folder, CFrame.new(center), 0.3)
		local gui = Instance.new("BillboardGui")
		local s = rand(1.3, 2.2)
		gui.Size = UDim2.fromScale(s, s)
		gui.LightInfluence = 0
		gui.Adornee = carrier
		gui.Parent = carrier
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.TextScaled = true
		label.Text = emojiList[math.random(#emojiList)]
		label.Parent = gui
		local dir = Vector3.new(rand(-1, 1), rand(0.8, 1.6), rand(-1, 1)).Unit
		self.sim:add(carrier, dir * rand(14, 24), Vector3.zero, {
			gravity = 22,
			drag = 0.8,
			bounce = 0.25,
			ground = groundY,
			life = rand(2, 3),
			fade = 0.6,
			label = label,
		})
	end

	-- Light rays, pillar, banner.
	if isBest or rank >= 3 then
		self:addRays(center, color, if isBest then (if self.compact then 8 else 12) else 6, if isBest then 15 else 6, rainbow)
	end
	if rank >= 4 then
		self:addPillar(crate.slotCf.Position, color, rainbow)
	end
	if rainbow then
		self.rainbow = true
	end
	if self.kind.onBurst then
		self.kind.onBurst(self, crate, fx, isBest)
	end
	self:addBanner(fx, crate, single)

	-- Screen juice.
	self.trauma = math.min(1, (self.trauma or 0) + (if isBest then 0.55 + rank * 0.06 else 0.3))
	self.punch = (self.punch or 0) + (if isBest then 9 else 4)
	if self.flash then
		-- Soft radial flash (bright centre, feathered edges) + a ring.
		Effects.softFlash(self.flash, color, {
			peak = if isBest then (if rank >= MYTHIC_RANK then 0.05 else 0.2) else 0.5,
			white = rank >= MYTHIC_RANK and isBest,
			duration = if rank >= MYTHIC_RANK then 0.75 else 0.45,
			ring = isBest,
			zIndex = 112,
		})
	end
	self:sound(if rank >= MYTHIC_RANK then "legendary" elseif rank >= 4 then "reward" else "pop")
	if isBest then
		task.delay(0.15, function()
			self:sound("coin")
		end)
	end
end

-- Per-frame: crates, sim, rays, banners.
function Session:step(dt: number)
	self.clock += dt
	local now = self.clock
	if self.chargeRate > 0 then
		self.charge = math.min(1, self.charge + self.chargeRate * dt)
	end
	local k = self.charge
	for _, c in self.crates do
		if c.popped then
			continue
		end
		local y = 0
		local t = now - c.dropStart
		if t < 0 then
			y = c.dropHeight
		elseif t < c.dropDur then
			local u = t / c.dropDur
			y = c.dropHeight * (1 - u * u)
		else
			if not c.landed then
				c.landed = true
				self:land(c)
			end
			local u = (t - c.dropDur) / 0.45
			if u < 1 then
				y = math.abs(math.sin(u * math.pi * 1.5)) * 1.1 * (1 - u)
			end
		end
		local amp = ((k ^ 1.6) * 0.17 + c.beat * 0.06) * (self.kind.wobble or 1)
		local n = now * 22 + c.seed
		local rot = CFrame.Angles(math.noise(n, 1.3) * amp * 2, math.noise(n, 2.7) * amp, math.noise(n, 4.1) * amp * 2)
		if k > 0.55 then
			y += math.max(0, math.sin(now * 13 + c.seed)) * 0.35 * (k - 0.55)
		end
		y += c.beat * 0.45
		c.model:PivotTo(c.slotCf * CFrame.new(0, y, 0) * rot)
		local glow = c.info.accent:Lerp(c.color, math.min(1, k * 1.4))
		for _, part in c.info.glow do
			part.Color = glow
		end
		c.info.light.Color = glow
		c.info.light.Brightness = 1.2 + k * 5 + c.beat * 6
		c.info.light.Range = 10 + k * 8
		c.info.sparkle.Rate = 6 + k * 40
		c.info.sparkle.Color = ColorSequence.new(glow:Lerp(Color3.new(1, 1, 1), 0.3))
		local leak = c.info.leak
		if leak then
			-- Light spills out of the lid as it charges, flaring on heart-beats.
			leak.Color = ColorSequence.new(glow)
			leak.Transparency = NumberSequence.new(math.clamp(1 - (k * 1.1 + c.beat * 0.6), 0, 1))
		end
		local cracks = c.info.cracks
		if cracks then
			-- Eggs: crack lines light up in the rarity colour as the charge
			-- passes each one's threshold (and flash on heart-beats).
			for _, crack in cracks do
				if not crack.base then
					crack.base = crack.part.Color
					crack.baseMaterial = crack.part.Material
				end
				local lit = k >= crack.at or c.beat > 0.5
				if lit ~= crack.lit then
					crack.lit = lit
					crack.part.Material = if lit then Enum.Material.Neon else crack.baseMaterial
					if not lit then
						crack.part.Color = crack.base
					end
				end
				if lit then
					crack.part.Color = c.color:Lerp(Color3.new(1, 1, 1), 0.1 + c.beat * 0.4)
				end
			end
		end
		c.beat = math.max(0, c.beat - dt * 3)
	end

	self.sim:step(dt)
	if self.kind.onStep then
		self.kind.onStep(self, dt)
	end

	-- Rays: grow out, then slowly turn in the camera's plane.
	if #self.rays > 0 then
		local right, up = self.viewCf.RightVector, self.viewCf.UpVector
		local hue = now * 0.3
		for _, ray in self.rays do
			ray.len += (ray.maxLen - ray.len) * math.min(1, dt * 8)
			ray.angle += ray.speed * dt
			local dir = right * math.cos(ray.angle) + up * math.sin(ray.angle)
			ray.a0.WorldPosition = ray.center - dir * ray.len
			ray.a1.WorldPosition = ray.center + dir * ray.len
			local w = ray.width * (ray.len / ray.maxLen)
			ray.beam.Width0 = w
			ray.beam.Width1 = w
			if ray.rainbow then
				ray.beam.Color = ColorSequence.new(Color3.fromHSV((hue + ray.hueOffset) % 1, 0.8, 1))
			end
		end
	end
	for _, pillar in self.pillars do
		if pillar.rainbow then
			pillar.beam.Color = ColorSequence.new(Color3.fromHSV((now * 0.4) % 1, 0.75, 1))
		end
	end
	for _, b in self.billboards do
		local base = b.gui.StudsOffset
		b.gui.StudsOffset = Vector3.new(base.X, base.Y + math.sin(now * 3 + b.seed) * 0.004, base.Z)
		if b.gradient then
			b.gradient.Rotation = (b.gradient.Rotation + dt * 120) % 360
		end
	end
end

function Session:destroyScene()
	self.sim:clear()
	table.clear(self.rays)
	table.clear(self.pillars)
	table.clear(self.billboards)
	if self.folder then
		self.folder:Destroy()
	end
end

---------------------------------------------------------------- staging

local function flat(v: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 1e-3 then f.Unit else Vector3.new(0, 0, -1)
end

local function groundBelow(position: Vector3, params: RaycastParams): number?
	local hit = workspace:Raycast(position + Vector3.new(0, 6, 0), Vector3.new(0, -40, 0), params)
	return hit and hit.Position.Y
end

-- Where to put the crates and the camera. nil if boxed in.
local function planStage(root: BasePart, count: number, viewport: Vector2, params: RaycastParams)
	local rows = if count > PER_ROW then 2 else 1
	local perRow = math.min(count, PER_ROW)
	local rowWidth = (perRow - 1) * SPACING
	local aspect = math.max(0.6, viewport.X / math.max(1, viewport.Y))
	local tanH = math.tan(math.rad(FOV / 2)) * aspect
	local dist = math.max(15, (rowWidth / 2 + 7.5) / tanH + (rows - 1) * 3) -- room for crate width + charge zoom
	local need = dist + 2 + (rows - 1) * ROW_DEPTH + 3

	local look = flat(root.CFrame.LookVector)
	local origin = root.Position + Vector3.new(0, 0.5, 0)
	local bestDir, bestFree = look, -1
	for _, degrees in { 0, 40, -40, 90, -90, 140, -140, 180 } do
		local dir = CFrame.Angles(0, math.rad(degrees), 0):VectorToWorldSpace(look)
		local hit = workspace:Raycast(origin, dir * need, params)
		local free = if hit then hit.Distance else need
		if free >= need then
			bestDir, bestFree = dir, free
			break
		elseif free > bestFree then
			bestDir, bestFree = dir, free
		end
	end
	if bestFree < 10 then
		return nil
	end
	dist = math.min(dist, bestFree - 5)

	local groundY = groundBelow(root.Position, params) or (root.Position.Y - 3)
	local base = Vector3.new(root.Position.X, groundY, root.Position.Z)
	local forward = bestDir
	local rightVec = forward:Cross(Vector3.yAxis).Unit
	local center = base + forward * (dist + 2)
	local camPos = center - forward * dist + Vector3.new(0, 2.6 + dist * 0.2, 0)
	local lookAt = center + Vector3.new(0, 1.8, 0) + forward * ((rows - 1) * ROW_DEPTH * 0.5)

	local slots = {}
	for i = 1, count do
		local row = math.floor((i - 1) / PER_ROW)
		local col = (i - 1) % PER_ROW
		local inRow = math.min(PER_ROW, count - row * PER_ROW)
		local x = (col - (inRow - 1) / 2) * SPACING
		local spot = center + rightVec * x + forward * (row * ROW_DEPTH)
		local y = groundBelow(Vector3.new(spot.X, groundY + 2, spot.Z), params) or groundY
		if math.abs(y - groundY) > 6 then
			y = groundY
		end
		local ground = Vector3.new(spot.X, y, spot.Z)
		local ceiling = workspace:Raycast(ground + Vector3.new(0, 1, 0), Vector3.new(0, 30, 0), params)
		local dropHeight = if ceiling then math.max(4, ceiling.Distance - 6) else 26
		local facing = Vector3.new(camPos.X, y, camPos.Z)
		if (facing - ground).Magnitude < 0.1 then
			facing = ground - forward
		end
		table.insert(slots, { cf = CFrame.lookAt(ground, facing), dropHeight = dropHeight })
	end
	return {
		slots = slots,
		camPos = camPos,
		lookAt = lookAt,
		forward = forward,
		dist = dist,
	}
end

---------------------------------------------------------------- live cutscene

function CrateCutscene.isActive(): boolean
	return active ~= nil
end

function CrateCutscene.start(capsuleId: string, results, ctx)
	return CrateCutscene.startKind(CRATE_KIND, capsuleId, results, ctx)
end

function CrateCutscene.startKind(kind, capsuleId: string, results, ctx)
	if active or type(results) ~= "table" or #results == 0 then
		return nil
	end
	local player = Players.LocalPlayer
	local camera = workspace.CurrentCamera
	local character = player and player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not camera or not root or not root:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return nil
	end
	if camera.CameraType == Enum.CameraType.Scriptable then
		return nil -- another cutscene (MogCheck) owns the camera
	end

	local exclude = {}
	for _, other in Players:GetPlayers() do
		if other.Character then
			table.insert(exclude, other.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	params.IgnoreWater = false
	params.RespectCanCollide = true -- skip invisible zone/trigger boxes

	local count = math.min(#results, MAX_CRATES)
	local stage = planStage(root, count, camera.ViewportSize, params)
	if not stage then
		return nil
	end

	local metrics = Layout.get()
	local folder = Instance.new("Folder")
	folder.Name = kind.name or "CrateCutscene"
	local self = newSession({
		kind = kind,
		folder = folder,
		layer = ctx.layer,
		compact = (metrics and metrics.compact) or false,
	})
	self.ctx = ctx
	self.capsuleId = capsuleId
	self.results = results
	self.stage = stage
	self.quick = ctx.quick or false

	-- Save + take over: camera, character, HUD.
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	local mogUi = playerGui and playerGui:FindFirstChild("MogUI")
	self.saved = {
		cameraType = camera.CameraType,
		fov = camera.FieldOfView,
		root = root,
		rootWasAnchored = root.Anchored,
		mogUi = if mogUi and mogUi:IsA("ScreenGui") then mogUi else nil,
		mogUiEnabled = if mogUi and mogUi:IsA("ScreenGui") then mogUi.Enabled else true,
	}
	self.camera = camera
	active = self

	local ok, err = pcall(function()
		folder.Parent = workspace
		for i = 1, count do
			local slot = stage.slots[i]
			self:addCrate(capsuleId, slot.cf, results[i], slot.dropHeight)
		end
		root.AssemblyLinearVelocity = Vector3.zero
		root.Anchored = true
		if self.saved.mogUi then
			self.saved.mogUi.Enabled = false
		end

		-- 2D bits: letterbox bars and a flash, inside HatchReveal's layer.
		if ctx.layer then
			local ui = Kit.new("Frame", {
				Name = "CrateCutsceneUI",
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				ZIndex = 111,
				Parent = ctx.layer,
			})
			self.ui = ui
			local top = Kit.new("Frame", { Size = UDim2.fromScale(1, 0.09), Position = UDim2.fromScale(0, -0.09), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, ZIndex = 111, Parent = ui })
			local bottom = Kit.new("Frame", { Size = UDim2.fromScale(1, 0.09), Position = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, ZIndex = 111, Parent = ui })
			tween(top, 0.35, { Position = UDim2.fromScale(0, 0) })
			tween(bottom, 0.35, { Position = UDim2.fromScale(0, 0.91) })
			-- Layer for the soft burst flashes (Effects.softFlash).
			self.flash = Kit.new("Frame", { Name = "Flash", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 112, Parent = ui })
		end

		local cc = Instance.new("ColorCorrectionEffect")
		cc.Name = "CrateCutsceneCC"
		cc.Parent = camera
		self.cc = cc

		-- Camera: blend from where it is into the shot.
		local startCf = camera.CFrame
		self.cam = {
			pos = startCf.Position,
			look = startCf.Position + startCf.LookVector * 10,
			targetPos = stage.camPos,
			targetLook = stage.lookAt,
			speed = 5,
			fov = camera.FieldOfView,
		}
		self.viewCf = startCf
		camera.CameraType = Enum.CameraType.Scriptable
		RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value + 1, function(dt)
			self:frame(dt)
		end)
	end)
	if not ok then
		warn("[CrateCutscene] start failed:", err)
		self:finish()
		return nil
	end

	-- Safety nets: respawn/death or a stuck caller can't strand the camera.
	self.connections = {
		player.CharacterAdded:Connect(function()
			self:finish()
		end),
		humanoid.Died:Connect(function()
			self:finish()
		end),
	}
	task.delay(WATCHDOG, function()
		if not self.dead then
			warn("[CrateCutscene] watchdog restore")
			self:finish()
		end
	end)
	return self
end

function Session:frame(dt: number)
	if self.dead then
		return
	end
	local ok, err = pcall(function()
		local cam = self.cam
		local a = 1 - math.exp(-cam.speed * dt)
		cam.pos = cam.pos:Lerp(cam.targetPos, a)
		cam.look = cam.look:Lerp(cam.targetLook, a)
		self.trauma = math.max(0, (self.trauma or 0) - dt * 1.6)
		self.punch = (self.punch or 0) * math.exp(-dt * 6)
		local shake = (self.trauma ^ 2) * 0.06
		local t = self.clock * 30
		local cf = CFrame.lookAt(cam.pos, cam.look)
			* CFrame.Angles(math.noise(t, 0.5) * shake, math.noise(t, 9.5) * shake, math.noise(t, 19.5) * shake * 0.6)
		self.camera.CFrame = cf
		self.camera.FieldOfView = math.clamp(FOV - self.punch, 30, 80)
		self.viewCf = cf
		self:step(dt)
	end)
	if not ok then
		warn("[CrateCutscene] frame error:", err)
		self:finish()
	end
end

-- Yields through the whole show. Never errors (finish() still restores).
function Session:run()
	local ok, err = pcall(function()
		self:_run()
	end)
	if not ok then
		warn("[CrateCutscene] run error:", err)
		self:finish()
	end
end

function Session:_run()
	local ctx = self.ctx
	local timeScale = if self.quick then 0.55 else 1
	local function skipping(): boolean
		return ctx.isSkipping ~= nil and ctx.isSkipping()
	end
	local function hint(text: string)
		if ctx.setHint then
			pcall(ctx.setHint, text)
		end
	end
	-- Waits `seconds` of cutscene time; cut short by a skip or finish().
	local function wait(seconds: number)
		local elapsed, target = 0, seconds * timeScale
		while elapsed < target and not self.dead do
			if skipping() then
				target = math.min(target, 0.03)
			end
			elapsed += task.wait()
		end
		return not self.dead
	end

	local crates = self.crates
	local best = 1
	for _, c in crates do
		best = math.max(best, c.rank)
	end
	hint(self.kind.title and self.kind.title(self.capsuleId) or "")

	-- 1. Drop: staggered slams.
	self:sound("open")
	local dropTotal = 0
	for i, c in crates do
		c.dropDur = 0.55 * timeScale
		c.dropStart = self.clock + 0.2 * timeScale + (i - 1) * 0.11 * timeScale
		dropTotal = math.max(dropTotal, c.dropStart - self.clock + c.dropDur)
	end
	if not wait(dropTotal / timeScale + 0.35) then
		return
	end
	if skipping() then
		for _, c in crates do
			c.dropStart = math.min(c.dropStart, self.clock - c.dropDur - 1)
		end
	end
	hint("Tap to skip")

	-- 2. Charge: rocking harder, seams glowing the rarity colour.
	local cam = self.cam
	local stage = self.stage
	local chargeTime = (1.1 + 0.22 * (best - 1)) * timeScale
	self.chargeRate = 1 / chargeTime
	cam.speed = 1.2
	cam.targetPos = stage.lookAt + (stage.camPos - stage.lookAt) * 0.86
	self:sound("shake")
	local halfDone = false
	while self.charge < 1 and not self.dead do
		if skipping() then
			self.charge = 1
			break
		end
		if not halfDone and self.charge > 0.5 then
			halfDone = true
			self:sound("shake")
		end
		task.wait()
	end
	if self.dead then
		return
	end

	-- 3. Mythic+: lights down, heartbeat.
	if best >= MYTHIC_RANK and not skipping() then
		hint("...")
		local bestColor = rarityColor(RarityConfig.order[best])
		tween(self.cc, 0.35, { Brightness = -0.22, Saturation = -0.6, Contrast = 0.15, TintColor = Color3.new(1, 1, 1):Lerp(bestColor, 0.25) })
		cam.speed = 2
		cam.targetPos = stage.lookAt + (stage.camPos - stage.lookAt) * 0.7
		for beat = 1, 4 do
			for _, c in crates do
				if c.rank >= MYTHIC_RANK then
					c.beat = 1
				end
			end
			self.punch += 3
			self.trauma = math.min(1, (self.trauma or 0) + 0.15)
			self:sound("pop")
			if beat == 3 then
				hint("!!!")
			end
			if not wait(0.45) then
				return
			end
		end
	end

	-- 4. Bursts, ascending rarity (best last).
	local order = {}
	for i, c in crates do
		table.insert(order, { crate = c, index = i })
	end
	table.sort(order, function(a, b)
		if a.crate.rank ~= b.crate.rank then
			return a.crate.rank < b.crate.rank
		end
		return a.index < b.index
	end)
	cam.speed = 3
	for k, entry in order do
		local isLast = k == #order
		if isLast then
			tween(self.cc, 0.3, { Brightness = 0.05, Saturation = 0.15, Contrast = 0.05, TintColor = Color3.new(1, 1, 1) })
		end
		-- Nudge the camera toward the crate that's popping.
		local c = entry.crate
		local center = (c.slotCf * CFrame.new(0, c.info.height * 0.5, 0)).Position
		cam.targetLook = stage.lookAt:Lerp(center, if #crates == 1 then 0 else 0.3)
		self:burst(c, { isBest = isLast, skipping = skipping() })
		if not isLast then
			local nextRank = order[k + 1].crate.rank
			local gap = if k + 1 == #order and nextRank >= 4 then 0.7 else 0.3
			if not wait(gap) then
				return
			end
		end
	end
	hint("")
	cam.targetLook = stage.lookAt
	cam.speed = 1
	cam.targetPos = stage.lookAt + (stage.camPos - stage.lookAt) * 1.05
	wait(if self.kind.hold then self.kind.hold(best) else (if best >= MYTHIC_RANK then 1.2 else 0.8))
end

function Session:finish()
	if self.dead then
		return
	end
	self.dead = true
	if active == self then
		active = nil
	end
	pcall(RunService.UnbindFromRenderStep, RunService, BIND_NAME)
	for _, connection in self.connections or {} do
		connection:Disconnect()
	end
	pcall(function()
		self:destroyScene()
	end)
	if self.cc then
		self.cc:Destroy()
	end
	if self.ui then
		self.ui:Destroy()
	end
	self.flash = nil
	local s = self.saved
	if s then
		pcall(function()
			local camera = self.camera
			local player = Players.LocalPlayer
			local humanoid = player and player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			camera.CameraType = if s.cameraType == Enum.CameraType.Scriptable then Enum.CameraType.Custom else s.cameraType
			if humanoid then
				camera.CameraSubject = humanoid
			end
			camera.FieldOfView = if s.fov > 1 and s.fov < 120 then s.fov else 70
		end)
		if s.root and s.root.Parent and not s.rootWasAnchored then
			s.root.Anchored = false
		end
		if s.mogUi then
			s.mogUi.Enabled = s.mogUiEnabled
		end
	end
end

---------------------------------------------------------------- testing

-- For Edit-mode previews: a session with no camera/player takeover. Build
-- crates with session:addCrate, then drive session:step / session:burst.
-- `kind` defaults to the crate kind (EggCutscene._debugSession passes eggs).
function CrateCutscene._debugSession(folder: Instance, viewCf: CFrame, kind)
	return newSession({ folder = folder, viewCf = viewCf, silent = true, kind = kind })
end

return CrateCutscene
