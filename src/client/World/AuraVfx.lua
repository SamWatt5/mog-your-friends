-- Client-side Aura VFX for every character. The server only sets two
-- Player attributes (see server AuraGacha/AuraVisualService):
--   AuraVfx       = best equipped item id, e.g. "rizz_crown|Gold" ("" = none)
--   AuraVfxExtra  = the other equipped item ids, comma separated
-- and this module builds the recipe from Shared/Config/AuraVfxConfig on
-- every client, so spinning halos, flapping wings, rainbow cycling and
-- orbits cost zero replication. Runs on require.
--
-- Pieces: ParticleEmitters/PointLights/Trails/Beams live in attachments on
-- the character's own parts; solid pieces (rings, crowns, wings, orbs,
-- billboard carriers) are client-only anchored parts in
-- workspace.AuraVfxLocal, moved every frame with BulkMoveTo. Far
-- characters are culled and particle rates drop when many auras are on
-- screen.
--
-- Public API:
--   AuraVfx.buildPreview(viewportFrame, itemId) -> cleanup()?   3D card/inventory preview
--   AuraVfx.attach(model, itemId, extras?, options?) -> entry?  (also used by the preview)
--   AuraVfx.detach(model)

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local AuraUtil = require(ReplicatedStorage.Shared.AuraUtil)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)
local MutationConfig = require(ReplicatedStorage.Shared.Config.MutationConfig)
local AuraVfxConfig = require(ReplicatedStorage.Shared.Config.AuraVfxConfig)

local AuraVfx = {}

local ATTR_BEST = "AuraVfx"
local ATTR_EXTRA = "AuraVfxExtra"
local TAG_NAME = "AuraVfx" -- name of every instance we put inside a character
local CULL_DISTANCE = 180
local FULL_QUALITY_COUNT = 10 -- nearest N auras get full particle rates
local CROWDED_RATE = 0.5
local COLOR_INTERVAL = 0.08
local TAU = math.pi * 2
local WHITE = Color3.new(1, 1, 1)

local localPlayer = Players.LocalPlayer
local entries: { [Instance]: any } = {}
local worldFolder: Folder? = nil
local loopConnection: RBXScriptConnection? = nil
local clock = 0
local cullTimer = 0

---------------------------------------------------------------- helpers

local function getWorldFolder(): Folder
	if worldFolder and worldFolder.Parent then
		return worldFolder
	end
	local folder = Instance.new("Folder")
	folder.Name = "AuraVfxLocal"
	folder.Parent = Workspace
	worldFolder = folder
	return folder
end

local function numberSequence(pair, default: number): NumberSequence
	if type(pair) == "number" then
		return NumberSequence.new(pair)
	end
	if type(pair) ~= "table" then
		return NumberSequence.new(default)
	end
	return NumberSequence.new({
		NumberSequenceKeypoint.new(0, pair[1]),
		NumberSequenceKeypoint.new(1, pair[2]),
	})
end

local function numberRange(pair, default: number): NumberRange
	if type(pair) == "table" then
		return NumberRange.new(math.min(pair[1], pair[2]), math.max(pair[1], pair[2]))
	end
	return NumberRange.new(type(pair) == "number" and pair or default)
end

local function shiftHue(color: Color3, amount: number): Color3
	local h, s, v = color:ToHSV()
	return Color3.fromHSV((h + amount) % 1, s, v)
end

-- Resolves a color role ("primary" / "secondary" / "accent" / Color3) for
-- an entry at time t. frac spreads rainbow hues across ring elements.
local function resolve(entry, role, frac: number?): Color3
	if typeof(role) == "Color3" then
		return role
	end
	if type(role) == "table" then
		local a = resolve(entry, role[1], frac)
		local b = resolve(entry, role[2] or role[1], frac)
		return a:Lerp(b, frac or 0.5)
	end
	local base = entry.palette[role] or entry.palette.primary or WHITE
	if entry.rainbow and (role == "primary" or role == "secondary") then
		local offset = role == "secondary" and 0.33 or 0
		return Color3.fromHSV((clock * 0.25 + offset + (frac or 0) * 0.5) % 1, 0.75, 1)
	elseif entry.cycleHue and (role == "primary" or role == "secondary") then
		return shiftHue(base, (clock * 0.05 + (frac or 0) * 0.15) % 1)
	end
	return base
end

local function colorSequenceFor(entry, role): ColorSequence
	if type(role) == "table" then
		local a = resolve(entry, role[1], 0)
		local b = resolve(entry, role[2] or role[1], 0)
		if entry.rainbow then
			-- Three keypoints so a rainbow emitter shows a moving spectrum.
			local mid = resolve(entry, "primary", 0.5)
			return ColorSequence.new({
				ColorSequenceKeypoint.new(0, a),
				ColorSequenceKeypoint.new(0.5, mid),
				ColorSequenceKeypoint.new(1, b),
			})
		end
		return ColorSequence.new(a, b)
	end
	return ColorSequence.new(resolve(entry, role, 0))
end

-- Remembers which property of which instance follows which role, so
-- rainbow / hue-cycling entries can recolor everything cheaply.
local function track(entry, instance: Instance, kind: string, role, frac: number?)
	table.insert(entry.colorables, { instance = instance, kind = kind, role = role, frac = frac })
end

local function applyColor(entry, c)
	local inst = c.instance
	if c.kind == "part" then
		inst.Color = resolve(entry, c.role, c.frac)
	elseif c.kind == "seq" then -- ParticleEmitter / Trail / Beam
		inst.Color = colorSequenceFor(entry, c.role)
	elseif c.kind == "light" then
		inst.Color = resolve(entry, c.role, c.frac)
	elseif c.kind == "text" then
		inst.TextColor3 = resolve(entry, c.role, c.frac)
	elseif c.kind == "frame" then
		inst.BackgroundColor3 = resolve(entry, c.role, c.frac)
	end
end

local function applyAllColors(entry)
	for _, c in entry.colorables do
		applyColor(entry, c)
	end
end

---------------------------------------------------------------- anchors

local function anchorFrames(entry)
	local a = entry.anchors
	local root, head, torso = a.root, a.head, a.torso
	local f = entry.frames
	local rootCF = root.CFrame
	f.root = rootCF
	f.head = head.CFrame
	f.torso = torso.CFrame
	f.back = torso.CFrame * CFrame.new(0, 0.15, torso.Size.Z * 0.5 + 0.12)
	local humanoid = entry.humanoid
	if humanoid and humanoid.RigType == Enum.HumanoidRigType.R15 then
		entry.feetDrop = root.Size.Y * 0.5 + humanoid.HipHeight
	end
	f.feet = rootCF * CFrame.new(0, -entry.feetDrop, 0)
	return f
end

-- Attachment on the real character part for an anchor key (+ offset).
local function attachmentFor(entry, at: string?, offset: Vector3?): Attachment
	local a = entry.anchors
	local parent, base = a.root, Vector3.zero
	if at == "head" then
		parent = a.head
	elseif at == "torso" then
		parent = a.torso
	elseif at == "back" then
		parent = a.torso
		base = Vector3.new(0, 0.15, a.torso.Size.Z * 0.5 + 0.12)
	elseif at == "feet" then
		base = Vector3.new(0, -entry.feetDrop, 0)
	end
	local attachment = Instance.new("Attachment")
	attachment.Name = TAG_NAME
	attachment.Position = base + (offset or Vector3.zero)
	attachment.Parent = parent
	table.insert(entry.instances, attachment)
	return attachment
end

---------------------------------------------------------------- instance builders

local MATERIALS = {}
for _, item in Enum.Material:GetEnumItems() do
	MATERIALS[item.Name] = item
end
local SHAPES = { Ball = Enum.PartType.Ball, Block = Enum.PartType.Block, Cylinder = Enum.PartType.Cylinder, Wedge = Enum.PartType.Wedge }

local function makePart(entry, size: Vector3, shape: string?, material: string?, transparency: number?): BasePart
	local part = Instance.new("Part")
	part.Name = TAG_NAME
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Massless = true
	part.Locked = true
	part.Shape = SHAPES[shape or "Block"] or Enum.PartType.Block
	part.Material = MATERIALS[material or "Neon"] or Enum.Material.Neon
	part.Size = size
	part.Transparency = transparency or 0
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = entry.container
	table.insert(entry.instances, part)
	return part
end

-- Invisible anchored carrier with an emoji/text billboard. In previews
-- (ViewportFrames can't draw billboards) it becomes a small glowing orb.
local function makeTextCarrier(entry, text: string, sizeStuds: number, colorRole, font: string?): (BasePart, TextLabel?)
	if entry.preview then
		local orb = makePart(entry, Vector3.one * math.clamp(sizeStuds * 0.3, 0.2, 0.45), "Ball", "Neon")
		local role = colorRole or "primary"
		orb.Color = resolve(entry, role, 0)
		track(entry, orb, "part", role, 0)
		return orb, nil
	end
	local carrier = makePart(entry, Vector3.one * 0.2, "Block", "SmoothPlastic", 1)
	local length = utf8.len(text) or #text
	local width = if length > 2 then sizeStuds * length * 0.55 else sizeStuds
	local gui = Instance.new("BillboardGui")
	gui.Name = TAG_NAME
	gui.Size = UDim2.fromScale(width, sizeStuds)
	gui.LightInfluence = 0
	gui.MaxDistance = 140
	gui.ResetOnSpawn = false
	gui.Adornee = carrier
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Text = text
	label.TextScaled = true
	label.Font = font == "display" and Enum.Font.FredokaOne or Enum.Font.GothamBold
	label.TextColor3 = WHITE
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = Color3.new(0, 0, 0)
	stroke.Parent = label
	label.Parent = gui
	gui.Parent = carrier
	if colorRole then
		label.TextColor3 = resolve(entry, colorRole, 0)
		track(entry, label, "text", colorRole, 0)
	end
	return carrier, label
end

local function makeEmitter(entry, spec, parent: Instance, isBody: boolean?): ParticleEmitter?
	if entry.preview then
		return nil
	end
	local e = Instance.new("ParticleEmitter")
	e.Name = TAG_NAME
	e.Texture = spec.texture or AuraVfxConfig.textures.sparkle
	e.Lifetime = numberRange(spec.lifetime, 1)
	e.Speed = numberRange(spec.speed, 1)
	e.Size = numberSequence(spec.size, 0.3)
	e.Transparency = numberSequence(spec.transparency or { 0.1, 1 }, 0.2)
	local spread = spec.spread or { 180, 180 }
	e.SpreadAngle = Vector2.new(spread[1], spread[2])
	e.Acceleration = spec.accel or Vector3.zero
	e.Drag = spec.drag or 0
	e.Rotation = NumberRange.new(0, 360)
	e.RotSpeed = numberRange(spec.rotSpeed or { -60, 60 }, 0)
	e.LightEmission = spec.light or 0.8
	e.LightInfluence = spec.lightInfluence or 0
	if spec.orientation and Enum.ParticleOrientation[spec.orientation] then
		e.Orientation = Enum.ParticleOrientation[spec.orientation]
	end
	if isBody then
		e.Shape = Enum.ParticleEmitterShape.Box
		e.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	end
	e.Color = colorSequenceFor(entry, spec.color or "primary")
	track(entry, e, "seq", spec.color or "primary")
	e.Rate = 0
	e.Parent = parent
	table.insert(entry.instances, e)
	table.insert(entry.emitters, { emitter = e, rate = spec.rate or 5 })
	return e
end

local function makeTrail(entry, part: BasePart, halfHeight: number, spec): Trail?
	if entry.preview then
		return nil
	end
	local a0 = Instance.new("Attachment")
	a0.Name = TAG_NAME
	a0.Position = Vector3.new(0, halfHeight, 0)
	a0.Parent = part
	local a1 = Instance.new("Attachment")
	a1.Name = TAG_NAME
	a1.Position = Vector3.new(0, -halfHeight, 0)
	a1.Parent = part
	local trail = Instance.new("Trail")
	trail.Name = TAG_NAME
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = spec.lifetime or 0.35
	trail.LightEmission = spec.light or 1
	trail.LightInfluence = 0
	trail.FaceCamera = spec.faceCamera ~= false
	trail.Transparency = numberSequence(spec.transparency or { 0.2, 1 }, 0.5)
	trail.WidthScale = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0.1) })
	if spec.texture then
		trail.Texture = spec.texture
		trail.TextureMode = Enum.TextureMode.Stretch
	end
	trail.Color = colorSequenceFor(entry, spec.color or "primary")
	track(entry, trail, "seq", spec.color or "primary")
	trail.Parent = part
	table.insert(entry.instances, trail)
	table.insert(entry.toggles, trail)
	return trail
end

local function makeLight(entry, spec, parent: Instance)
	if entry.preview then
		return
	end
	local light = Instance.new("PointLight")
	light.Name = TAG_NAME
	light.Brightness = spec.brightness or 1
	light.Range = spec.range or 8
	light.Shadows = false
	light.Color = resolve(entry, spec.color or "primary", 0)
	track(entry, light, "light", spec.color or "primary", 0)
	light.Parent = parent
	table.insert(entry.instances, light)
	table.insert(entry.toggles, light)
	if spec.flicker then
		local base = light.Brightness
		table.insert(entry.updaters, function()
			light.Brightness = base * (0.75 + 0.5 * math.noise(clock * 6, entry.seed))
		end)
	end
end

local function pushMove(entry, part: BasePart, cf: CFrame)
	local n = entry.moveCount + 1
	entry.moveCount = n
	entry.moveParts[n] = part
	entry.moveCFrames[n] = cf
end

local function offsetCFrame(offset): CFrame
	if typeof(offset) == "CFrame" then
		return offset
	elseif typeof(offset) == "Vector3" then
		return CFrame.new(offset)
	end
	return CFrame.identity
end

---------------------------------------------------------------- element types

local Elements = {}

function Elements.emitter(entry, spec)
	if spec.body then
		makeEmitter(entry, spec, entry.anchors.root, true)
	else
		makeEmitter(entry, spec, attachmentFor(entry, spec.at, spec.offset))
	end
end

function Elements.light(entry, spec)
	if entry.preview then
		return
	end
	makeLight(entry, spec, attachmentFor(entry, spec.at, spec.offset))
end

function Elements.trail(entry, spec)
	if entry.preview then
		return
	end
	local width = spec.width or 2
	local root = entry.anchors.root
	local a0 = attachmentFor(entry, "root", Vector3.new(0, width * 0.5, 0.4))
	local a1 = attachmentFor(entry, "root", Vector3.new(0, -width * 0.5, 0.4))
	local trail = Instance.new("Trail")
	trail.Name = TAG_NAME
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = spec.lifetime or 0.6
	trail.LightEmission = spec.light or 0.5
	trail.LightInfluence = 0
	trail.Transparency = numberSequence(spec.transparency or { 0.3, 1 }, 0.5)
	if spec.texture then
		trail.Texture = spec.texture
		trail.TextureMode = Enum.TextureMode.Stretch
	end
	trail.Color = colorSequenceFor(entry, spec.color or "primary")
	track(entry, trail, "seq", spec.color or "primary")
	trail.Parent = root
	table.insert(entry.instances, trail)
	table.insert(entry.toggles, trail)
end

function Elements.ring(entry, spec)
	local count = spec.count or 8
	local radius = spec.radius or 1
	local offset = offsetCFrame(spec.offset)
	local tilt = CFrame.Angles(math.rad(spec.tilt or 0), 0, 0)
	local spin = math.rad(spec.spin or 0)
	local vertical = spec.plane == "vertical"
	local outward = math.rad(spec.outward or 0)
	local tumble = spec.tumble and math.rad(spec.tumble)
	local tumbleY = spec.tumbleY and math.rad(spec.tumbleY)
	local wave, pulse = spec.wave, spec.pulse
	local size = spec.size or Vector3.one * 0.25
	local items = {}
	for i = 1, count do
		local frac = if count > 1 then (i - 1) / (count - 1) else 0
		local part
		if spec.texts then
			local text = spec.texts[(i - 1) % #spec.texts + 1]
			part = makeTextCarrier(entry, text, spec.textSize or 1, spec.textColor, spec.font)
		else
			part = makePart(entry, size, spec.shape, spec.material, spec.transparency)
			local role = spec.color or "primary"
			part.Color = resolve(entry, role, frac)
			track(entry, part, "part", role, frac)
			if spec.trail then
				makeTrail(entry, part, math.max(size.Y, 0.2) * 0.5, { color = role, lifetime = 0.35 })
			end
		end
		if spec.emitter then
			local attachment = Instance.new("Attachment")
			attachment.Name = TAG_NAME
			attachment.Parent = part
			table.insert(entry.instances, attachment)
			makeEmitter(entry, spec.emitter, attachment)
		end
		items[i] = { part = part, angle = (i - 1) / count * TAU, odd = i % 2 == 0, seed = i * 1.7 }
	end
	local at = spec.at or "root"
	table.insert(entry.movers, function(frames, t)
		local base = frames[at] * offset * tilt
		local r = radius
		if pulse then
			r = radius * (1 + pulse.amp * math.sin(t * pulse.speed))
		end
		local spinA = t * spin
		for _, item in items do
			local a = item.angle + spinA
			local y = 0
			if wave then
				y = wave.amp * math.sin(t * wave.speed + item.angle * 2)
			end
			local cf
			if vertical then
				cf = CFrame.new(math.cos(a) * r, math.sin(a) * r + y, 0)
				if spec.faceOut then
					cf *= CFrame.Angles(0, 0, a - math.pi / 2)
				end
			else
				cf = CFrame.new(math.cos(a) * r, y, math.sin(a) * r)
				if spec.faceOut then
					cf *= CFrame.Angles(0, math.pi / 2 - a, 0) * CFrame.Angles(outward, 0, 0)
				end
			end
			if spec.alternate and item.odd then
				cf *= CFrame.Angles(math.pi / 2, 0, 0)
			end
			if tumble then
				cf *= CFrame.Angles(t * tumble + item.seed, t * tumble * 0.7 + item.seed, 0)
			end
			if tumbleY then
				cf *= CFrame.Angles(0, t * tumbleY, 0)
			end
			pushMove(entry, item.part, base * cf)
		end
	end)
end

function Elements.part(entry, spec)
	local size = spec.size or Vector3.one
	local part = makePart(entry, size, spec.shape, spec.material, spec.transparency)
	local role = spec.color or "primary"
	part.Color = resolve(entry, role, 0)
	track(entry, part, "part", role, 0)
	local offset = offsetCFrame(spec.offset)
	local spin = spec.spin and Vector3.new(math.rad(spec.spin.X), math.rad(spec.spin.Y), math.rad(spec.spin.Z))
	local pulse, bob = spec.pulse, spec.bob
	local at = spec.at or "root"
	table.insert(entry.movers, function(frames, t)
		local cf = frames[at] * offset
		if bob then
			cf = cf * CFrame.new(0, bob.amp * math.sin(t * bob.speed), 0)
		end
		if spin then
			cf = cf * CFrame.Angles(spin.X * t, spin.Y * t, spin.Z * t)
		end
		if pulse then
			part.Size = size * (1 + pulse.amp * math.sin(t * pulse.speed))
		end
		pushMove(entry, part, cf)
	end)
end

function Elements.text(entry, spec)
	local carrier, label = makeTextCarrier(entry, spec.text or "?", spec.size or 1, spec.color, spec.font)
	local offset = offsetCFrame(spec.offset)
	local bob, sway, shake = spec.bob, spec.sway, spec.shake
	local at = spec.at or "head"
	table.insert(entry.movers, function(frames, t)
		local y = 0
		if bob then
			y = bob.amp * math.sin(t * bob.speed + (bob.phase or 0))
		end
		local jitter = Vector3.zero
		if shake then
			jitter = Vector3.new(math.noise(t * 20, 1) * shake * 4, math.noise(t * 20, 2) * shake * 4, 0)
		end
		if label and sway then
			label.Rotation = sway * math.sin(t * 2)
		end
		pushMove(entry, carrier, frames[at] * offset * CFrame.new(jitter.X, y + jitter.Y, 0))
	end)
end

function Elements.wings(entry, spec)
	local feathers = spec.feathers or 5
	local length = spec.length or 3
	local width = spec.width or 0.5
	local spread = math.rad(spec.spread or 70)
	local flap = spec.flap or { amp = 15, speed = 3 }
	local colors = spec.colors or { "primary", "secondary" }
	local items = {}
	for _, side in { -1, 1 } do
		for f = 1, feathers do
			local frac = (f - 1) / math.max(feathers - 1, 1)
			local len = length * (1 - frac * 0.45)
			local part = makePart(entry, Vector3.new(width, len, 0.08), "Block", spec.material, spec.transparency)
			part.Color = resolve(entry, colors, frac)
			track(entry, part, "part", colors, frac)
			if spec.tipTrail and f == 1 then
				local a0 = Instance.new("Attachment")
				a0.Name = TAG_NAME
				a0.Position = Vector3.new(0, len * 0.5, 0)
				a0.Parent = part
				local a1 = Instance.new("Attachment")
				a1.Name = TAG_NAME
				a1.Position = Vector3.new(0, len * 0.5 - 0.7, 0)
				a1.Parent = part
				if not entry.preview then
					local trail = Instance.new("Trail")
					trail.Name = TAG_NAME
					trail.Attachment0 = a0
					trail.Attachment1 = a1
					trail.Lifetime = 0.3
					trail.LightEmission = 1
					trail.Transparency = numberSequence({ 0.2, 1 }, 0.5)
					trail.Color = colorSequenceFor(entry, colors)
					track(entry, trail, "seq", colors)
					trail.Parent = part
					table.insert(entry.toggles, trail)
				end
				table.insert(entry.instances, a0)
				table.insert(entry.instances, a1)
			end
			-- Feathers root along an arm that reaches out from the spine, so
			-- the silhouette reads as a wing instead of a fan.
			local rootOffset = Vector3.new(side * (0.15 + frac * length * 0.32), 0.5 - frac * 0.55, 0)
			items[#items + 1] = { part = part, side = side, theta = math.rad(22) + spread * frac, len = len, rootOffset = rootOffset }
		end
	end
	local at = spec.at or "back"
	table.insert(entry.movers, function(frames, t)
		local base = frames[at]
		local flapA = math.rad(flap.amp) * (0.5 + 0.5 * math.sin(t * flap.speed))
		for _, item in items do
			local s = item.side
			local cf = base
				* CFrame.Angles(0, -s * (math.rad(22) + flapA), 0)
				* CFrame.new(item.rootOffset)
				* CFrame.Angles(0, 0, -s * item.theta)
				* CFrame.new(0, item.len * 0.5, 0)
			pushMove(entry, item.part, cf)
		end
	end)
end

function Elements.lightning(entry, spec)
	if entry.preview then
		return
	end
	local hub = makePart(entry, Vector3.one * 0.1, "Block", "SmoothPlastic", 1)
	local count = spec.count or 3
	local radius = spec.radius or 2
	local height = spec.height or 3
	local bolts = {}
	for b = 1, count do
		local points = {}
		for p = 1, 4 do
			local attachment = Instance.new("Attachment")
			attachment.Name = TAG_NAME
			attachment.Parent = hub
			points[p] = attachment
		end
		local beams = {}
		for s = 1, 3 do
			local beam = Instance.new("Beam")
			beam.Name = TAG_NAME
			beam.Attachment0 = points[s]
			beam.Attachment1 = points[s + 1]
			beam.FaceCamera = true
			beam.LightEmission = 1
			beam.LightInfluence = 0
			beam.Segments = 1
			beam.Width0 = spec.width or 0.2
			beam.Width1 = (spec.width or 0.2) * 0.6
			beam.Transparency = NumberSequence.new(0)
			beam.Color = colorSequenceFor(entry, spec.color or "primary")
			track(entry, beam, "seq", spec.color or "primary")
			beam.Parent = hub
			beams[s] = beam
			table.insert(entry.toggles, beam)
		end
		bolts[b] = { points = points, beams = beams }
	end
	local rng = Random.new()
	local timer = 0
	local at = spec.at or "root"
	local function reroll()
		for _, bolt in bolts do
			local a = rng:NextNumber(0, TAU)
			local y = rng:NextNumber(-height * 0.5, height * 0.5)
			local start = Vector3.new(math.cos(a) * 0.6, y, math.sin(a) * 0.6)
			local a2 = a + rng:NextNumber(-0.9, 0.9)
			local finish = Vector3.new(math.cos(a2) * radius, y + rng:NextNumber(-1.5, 1.5), math.sin(a2) * radius)
			for p, attachment in bolt.points do
				local alpha = (p - 1) / 3
				local jitter = if p == 1 or p == 4 then Vector3.zero else rng:NextUnitVector() * 0.45
				attachment.Position = start:Lerp(finish, alpha) + jitter
			end
			local on = not entry.hidden and rng:NextNumber() < 0.75
			for _, beam in bolt.beams do
				beam.Enabled = on
			end
		end
	end
	reroll()
	table.insert(entry.movers, function(frames, _t, dt)
		timer += dt
		if timer >= (spec.interval or 0.08) then
			timer = 0
			reroll()
		end
		pushMove(entry, hub, frames[at])
	end)
end

function Elements.glitch(entry, spec)
	local count = spec.count or 6
	local colors = spec.colors or { "primary", "secondary" }
	local items = {}
	local rng = Random.new()
	for i = 1, count do
		local part = makePart(entry, Vector3.one * (spec.size or 0.3), "Block", "Neon")
		local role = colors[(i - 1) % #colors + 1]
		part.Color = resolve(entry, role, 0)
		track(entry, part, "part", role, 0)
		items[i] = { part = part, offset = CFrame.identity }
	end
	local timer = math.huge
	local radius, height, size = spec.radius or 2, spec.height or 3, spec.size or 0.3
	local at = spec.at or "root"
	table.insert(entry.movers, function(frames, _t, dt)
		timer += dt
		if timer >= (spec.interval or 0.12) then
			timer = 0
			for _, item in items do
				local a = rng:NextNumber(0, TAU)
				local r = rng:NextNumber(0.9, radius)
				item.offset = CFrame.new(math.cos(a) * r, rng:NextNumber(-height * 0.5, height * 0.5), math.sin(a) * r)
				local sx = size * rng:NextNumber(0.5, 2.2)
				item.part.Size = Vector3.new(sx, size * rng:NextNumber(0.3, 1), size * 0.3)
				item.part.Transparency = if rng:NextNumber() < 0.2 then 1 else rng:NextNumber(0, 0.3)
			end
		end
		local base = frames[at]
		for _, item in items do
			pushMove(entry, item.part, base * item.offset)
		end
	end)
end

function Elements.ripple(entry, spec)
	local rings = spec.rings or 3
	local count = spec.count or 16
	local colors = spec.colors or { "primary", "secondary" }
	local maxRadius = spec.maxRadius or 5
	local period = spec.period or 2
	local all = {}
	for k = 1, rings do
		local frac = (k - 1) / math.max(rings - 1, 1)
		local dots = {}
		for i = 1, count do
			local part = makePart(entry, Vector3.one * (spec.size or 0.25), "Ball", "Neon")
			part.Color = resolve(entry, colors, frac)
			track(entry, part, "part", colors, frac)
			dots[i] = part
		end
		all[k] = { dots = dots, offset = (k - 1) / rings }
	end
	local at = spec.at or "feet"
	table.insert(entry.movers, function(frames, t)
		local base = frames[at] * CFrame.new(0, 0.12, 0)
		for _, ring in all do
			local phase = (t / period + ring.offset) % 1
			local r = 0.6 + phase * maxRadius
			local transparency = phase ^ 1.5
			for i, part in ring.dots do
				local a = (i - 1) / count * TAU + phase
				part.Transparency = transparency
				pushMove(entry, part, base * CFrame.new(math.cos(a) * r, 0, math.sin(a) * r))
			end
		end
	end)
end

function Elements.figure8(entry, spec)
	local count = spec.count or 20
	local colors = spec.colors or { "primary", "secondary" }
	local items = {}
	for i = 1, count do
		local frac = (i - 1) / math.max(count - 1, 1)
		local size = (spec.size or 0.3) * (0.6 + 0.4 * math.sin(frac * math.pi))
		local part = makePart(entry, Vector3.one * size, "Ball", "Neon")
		part.Color = resolve(entry, colors, frac)
		track(entry, part, "part", colors, frac)
		if spec.trail and i % 4 == 1 then
			makeTrail(entry, part, size * 0.5, { color = colors, lifetime = 0.4 })
		end
		items[i] = { part = part, phase = (i - 1) / count * TAU }
	end
	local offset = offsetCFrame(spec.offset)
	local scale = (spec.scale or 4) * 0.5
	local vertical = spec.plane == "vertical"
	local at = spec.at or "root"
	table.insert(entry.movers, function(frames, t)
		local base = frames[at] * offset
		for _, item in items do
			local s = t * (spec.speed or 0.6) * TAU * 0.25 + item.phase
			local d = 1 + math.sin(s) ^ 2
			local x = scale * math.cos(s) / d
			local z = scale * math.sin(s) * math.cos(s) / d
			local cf
			if vertical then
				cf = CFrame.new(x, z, 0)
			else
				cf = CFrame.new(x, 0.35 * math.sin(2 * s), z)
			end
			pushMove(entry, item.part, base * cf)
		end
	end)
end

function Elements.bossbar(entry, spec)
	if entry.preview then
		return
	end
	local carrier = makePart(entry, Vector3.one * 0.2, "Block", "SmoothPlastic", 1)
	local gui = Instance.new("BillboardGui")
	gui.Name = TAG_NAME
	gui.Size = UDim2.fromScale(5, 1.3)
	gui.LightInfluence = 0
	gui.MaxDistance = 140
	gui.Adornee = carrier
	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Size = UDim2.fromScale(1, 0.55)
	title.Text = spec.text or "FINAL BOSS"
	title.TextScaled = true
	title.Font = Enum.Font.FredokaOne
	title.TextColor3 = resolve(entry, spec.color or "primary", 0)
	track(entry, title, "text", spec.color or "primary", 0)
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Parent = title
	title.Parent = gui
	local track_ = Instance.new("Frame")
	track_.BackgroundColor3 = Color3.fromRGB(20, 10, 12)
	track_.BorderSizePixel = 0
	track_.Position = UDim2.fromScale(0.05, 0.62)
	track_.Size = UDim2.fromScale(0.9, 0.3)
	local trackStroke = Instance.new("UIStroke")
	trackStroke.Thickness = 2
	trackStroke.Color = Color3.fromRGB(255, 230, 120)
	trackStroke.Parent = track_
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.4, 0)
	corner.Parent = track_
	local fill = Instance.new("Frame")
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = resolve(entry, spec.color or "primary", 0)
	track(entry, fill, "frame", spec.color or "primary", 0)
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0.4, 0)
	fillCorner.Parent = fill
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new(WHITE, Color3.fromRGB(150, 150, 150))
	gradient.Rotation = 90
	gradient.Parent = fill
	fill.Parent = track_
	track_.Parent = gui
	gui.Parent = carrier
	local offset = offsetCFrame(spec.offset)
	local at = spec.at or "head"
	table.insert(entry.movers, function(frames, t)
		fill.Size = UDim2.fromScale(0.82 + 0.18 * (0.5 + 0.5 * math.sin(t * 1.3)), 1)
		pushMove(entry, carrier, frames[at] * offset)
	end)
end

---------------------------------------------------------------- entries

local function rateTotal(recipe): number
	local total = 0
	for _, spec in recipe.elements do
		if spec.type == "emitter" then
			total += spec.rate or 5
		elseif spec.type == "ring" and spec.emitter then
			total += (spec.emitter.rate or 3) * (spec.count or 8)
		end
	end
	return total
end

local function addExtraOrbs(entry, extras: { string })
	if #extras == 0 then
		return
	end
	local cfg = AuraVfxConfig.extraOrb
	local orbs = {}
	for i, itemId in extras do
		local def, mutation = AuraUtil.parse(itemId)
		if def then
			local part = makePart(entry, Vector3.one * cfg.size, "Ball", "Neon")
			local mutationDef = mutation and MutationConfig.byName[mutation]
			if mutation == "Rainbow" then
				-- Own tiny rainbow, independent of the main aura's palette.
				local orbEntry = { palette = { primary = WHITE }, rainbow = true }
				table.insert(entry.updaters, function()
					part.Color = resolve(orbEntry, "primary", i * 0.2)
				end)
			else
				part.Color = mutationDef and mutationDef.color or RarityConfig[def.rarity].color
			end
			makeTrail(entry, part, cfg.size * 0.5, { color = part.Color, lifetime = 0.3 })
			table.insert(orbs, { part = part, phase = (i - 1) / #extras * TAU })
		end
	end
	table.insert(entry.movers, function(frames, t)
		local base = frames.root
		for _, orb in orbs do
			local a = orb.phase + t * math.rad(cfg.speed)
			pushMove(entry, orb.part, base * CFrame.new(math.cos(a) * cfg.radius, cfg.height + 0.35 * math.sin(t * 2 + orb.phase), math.sin(a) * cfg.radius))
		end
	end)
end

local function setHidden(entry, hidden: boolean)
	if entry.hidden == hidden then
		return
	end
	entry.hidden = hidden
	entry.container.Parent = if hidden then nil else entry.containerParent
	for _, item in entry.emitters do
		item.emitter.Enabled = not hidden
	end
	for _, inst in entry.toggles do
		inst.Enabled = not hidden
	end
end

local function setQuality(entry, quality: number)
	if entry.quality == quality then
		return
	end
	entry.quality = quality
	for _, item in entry.emitters do
		item.emitter.Rate = item.rate * entry.rateScale * quality
	end
end

local function restoreHighlight(entry)
	local h = entry.highlight
	if not h then
		return
	end
	entry.highlight = nil
	if h.created then
		h.instance:Destroy()
	elseif h.instance.Parent then
		for key, value in h.saved do
			(h.instance :: any)[key] = value
		end
	end
end

local function setupHighlight(entry)
	local model = entry.model
	local existing = model:FindFirstChild("MogAura")
	local h
	if existing and existing:IsA("Highlight") then
		-- AvatarMorphService's tier glow: drive it locally while the aura is
		-- on, put it back afterwards (only one Highlight renders per model).
		h = {
			instance = existing,
			saved = {
				OutlineColor = existing.OutlineColor,
				FillColor = existing.FillColor,
				FillTransparency = existing.FillTransparency,
				OutlineTransparency = existing.OutlineTransparency,
			},
		}
	else
		local highlight = Instance.new("Highlight")
		highlight.Name = TAG_NAME
		highlight.DepthMode = Enum.HighlightDepthMode.Occluded
		highlight.Parent = model
		h = { instance = highlight, created = true }
	end
	entry.highlight = h
	table.insert(entry.updaters, function()
		local inst = h.instance
		if entry.highlight ~= h or not inst.Parent then
			return
		end
		local primary = resolve(entry, "primary", 0)
		inst.OutlineColor = primary:Lerp(WHITE, 0.35 + 0.35 * math.sin(clock * 4))
		inst.FillColor = primary
		inst.FillTransparency = 0.9 + 0.05 * math.sin(clock * 3)
		inst.OutlineTransparency = 0
	end)
end

local function destroyEntry(entry)
	if entry.destroyed then
		return
	end
	entry.destroyed = true
	restoreHighlight(entry)
	for _, inst in entry.instances do
		inst:Destroy()
	end
	if entry.ownsContainer then
		entry.container:Destroy()
	end
	if entries[entry.model] == entry then
		entries[entry.model] = nil
	end
end

local function step(dt: number)
	clock += dt
	cullTimer += dt
	local camera = Workspace.CurrentCamera
	local camPos = camera and camera.CFrame.Position or Vector3.zero

	-- Distance culling + crowd quality, twice a second.
	if cullTimer >= 0.5 then
		cullTimer = 0
		local list = {}
		for _, entry in entries do
			if not entry.preview then
				local root = entry.anchors.root
				if not root.Parent then
					setHidden(entry, true)
				else
					local d = (root.Position - camPos).Magnitude
					if not entry.isLocal then
						setHidden(entry, d > CULL_DISTANCE)
					end
					if not entry.hidden then
						table.insert(list, { entry = entry, d = if entry.isLocal then -1 else d })
					end
				end
			end
		end
		table.sort(list, function(a, b)
			return a.d < b.d
		end)
		for i, item in list do
			setQuality(item.entry, if i <= FULL_QUALITY_COUNT then 1 else CROWDED_RATE)
		end
	end

	for _, entry in entries do
		local anchors = entry.anchors
		if anchors.root.Parent and anchors.head.Parent and anchors.torso.Parent then
			if entry.isLocal and camera then
				-- First person: get everything out of the player's face.
				setHidden(entry, (camPos - anchors.head.Position).Magnitude < 1.6)
			end
			if not entry.hidden then
				local t = clock + entry.seed
				if entry.spinRig then
					entry.model:PivotTo(CFrame.Angles(0, t * 0.6, 0))
				end
				local frames = anchorFrames(entry)
				entry.moveCount = 0
				for _, mover in entry.movers do
					mover(frames, t, dt)
				end
				local n = entry.moveCount
				if n > 0 then
					for i = n + 1, #entry.moveParts do
						entry.moveParts[i] = nil
						entry.moveCFrames[i] = nil
					end
					entry.world:BulkMoveTo(entry.moveParts, entry.moveCFrames, Enum.BulkMoveMode.FireCFrameChanged)
				end
				for _, updater in entry.updaters do
					updater()
				end
				if entry.animatedColor then
					entry.colorTimer += dt
					if entry.colorTimer >= COLOR_INTERVAL then
						entry.colorTimer = 0
						applyAllColors(entry)
					end
				end
			end
		end
	end
end

local function ensureLoop()
	if loopConnection then
		return
	end
	local signal = (RunService :: any).PreRender or RunService.RenderStepped
	loopConnection = signal:Connect(step)
end

local function splitExtras(value): { string }
	local list = {}
	if type(value) ~= "string" then
		return list
	end
	for itemId in string.gmatch(value, "[^,]+") do
		if AuraUtil.isValid(itemId) and #list < 8 then
			table.insert(list, itemId)
		end
	end
	return list
end

-- Builds the VFX for `itemId` (and orbs for `extras`) on a character-like
-- model with HumanoidRootPart + Head. options: { preview = true, world =
-- WorldRoot, container = Instance } for ViewportFrames.
function AuraVfx.attach(model: Model, itemId: string?, extras: { string }?, options: { [string]: any }?): any?
	AuraVfx.detach(model)
	options = options or {}
	local root = model:FindFirstChild("HumanoidRootPart")
	local head = model:FindFirstChild("Head")
	local torso = model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso") or root
	if not (root and head and root:IsA("BasePart") and head:IsA("BasePart") and torso:IsA("BasePart")) then
		return nil
	end
	local def, mutation = nil, nil
	if itemId then
		def, mutation = AuraUtil.parse(itemId)
	end
	extras = extras or {}
	if not def and #extras == 0 then
		return nil
	end

	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local feetDrop = 3
	if humanoid and humanoid.RigType == Enum.HumanoidRigType.R15 then
		feetDrop = root.Size.Y * 0.5 + humanoid.HipHeight
	end

	local recipe = def and AuraVfxConfig.recipes[def.id]
	local rarity = def and def.rarity or "Common"
	local rank = AuraUtil.rarityIndex(rarity)
	local mutationPalette = mutation and AuraVfxConfig.mutations[mutation]
	local palette = {
		primary = recipe and recipe.primary or (def and RarityConfig[rarity].color) or WHITE,
		secondary = recipe and recipe.secondary or WHITE,
		accent = recipe and recipe.accent or WHITE,
	}
	if mutationPalette and not mutationPalette.rainbow then
		palette.primary = mutationPalette.primary
		palette.secondary = mutationPalette.secondary
	end

	local container
	local ownsContainer = false
	if options.container then
		container = options.container
	else
		container = Instance.new("Folder")
		container.Name = model.Name
		ownsContainer = true
	end

	local entry = {
		model = model,
		itemId = itemId,
		preview = options.preview == true,
		spinRig = options.spinRig == true,
		isLocal = localPlayer ~= nil and Players:GetPlayerFromCharacter(model) == localPlayer,
		world = options.world or Workspace,
		container = container,
		containerParent = options.containerParent or getWorldFolder(),
		ownsContainer = ownsContainer,
		anchors = { root = root, head = head, torso = torso },
		frames = {},
		feetDrop = feetDrop,
		humanoid = humanoid,
		palette = palette,
		rainbow = mutationPalette ~= nil and mutationPalette.rainbow == true,
		cycleHue = recipe ~= nil and recipe.cycleHue == true,
		rank = rank,
		seed = math.random() * 100,
		instances = {},
		emitters = {},
		toggles = {},
		colorables = {},
		movers = {},
		updaters = {},
		moveParts = {},
		moveCFrames = {},
		moveCount = 0,
		colorTimer = 0,
		quality = 0,
		rateScale = 1,
		hidden = false,
	}
	entry.animatedColor = entry.rainbow or entry.cycleHue
	if options.preview then
		entry.containerParent = container.Parent
	end

	if recipe then
		for _, spec in recipe.elements do
			local build = Elements[spec.type]
			if build then
				build(entry, spec)
			end
		end
		if mutationPalette then
			Elements.emitter(entry, {
				body = true,
				texture = AuraVfxConfig.textures.sparkle,
				rate = 3 + rank * 2,
				lifetime = { 0.6, 1.2 },
				speed = { 0.5, 2 },
				size = { 0.3 + rank * 0.04, 0 },
				light = 1,
				color = if mutationPalette.rainbow then { "primary", "secondary" } else mutationPalette.sparkle,
			})
		end
		if entry.preview then
			-- Particles don't render in ViewportFrames: add glowing dust instead.
			Elements.ring(entry, {
				at = "root",
				radius = 2.3 + rank * 0.15,
				count = 3 + rank * 2,
				size = Vector3.one * 0.22,
				shape = "Ball",
				color = { "primary", "secondary" },
				spin = 50,
				wave = { amp = 1.3, speed = 1.3 },
			})
		elseif rank >= AuraVfxConfig.highlightFromRank or recipe.highlight then
			setupHighlight(entry)
		end
		local cap = AuraVfxConfig.rateCap[rarity] or 20
		local total = rateTotal(recipe) + (mutationPalette and (3 + rank * 2) or 0)
		entry.rateScale = if total > cap then cap / total else 1
	end
	if not entry.preview then
		addExtraOrbs(entry, extras)
	end

	if ownsContainer then
		container.Parent = entry.containerParent
	end
	entries[model] = entry
	setQuality(entry, 1)
	ensureLoop()
	-- Place everything immediately so nothing flashes at the origin.
	if root.Parent and head.Parent then
		local frames = anchorFrames(entry)
		entry.moveCount = 0
		for _, mover in entry.movers do
			mover(frames, clock + entry.seed, 0)
		end
		for i = 1, entry.moveCount do
			entry.moveParts[i].CFrame = entry.moveCFrames[i]
		end
	end
	return entry
end

function AuraVfx.detach(model: Instance)
	local entry = entries[model]
	if entry then
		destroyEntry(entry)
	end
end

---------------------------------------------------------------- preview

local STRIP_CLASSES = {
	"BaseScript", "ParticleEmitter", "Trail", "Beam", "Light", "Highlight", "BillboardGui",
	"SurfaceGui", "Sound", "AudioPlayer", "AudioEmitter", "ForceField", "ProximityPrompt",
	"ClickDetector", "Fire", "Smoke", "Sparkles", "Explosion",
}

local function cloneRig(character: Model): Model?
	local wasArchivable = character.Archivable
	character.Archivable = true
	local ok, clone = pcall(function()
		return character:Clone()
	end)
	character.Archivable = wasArchivable
	if not ok or not clone then
		return nil
	end
	for _, d in clone:GetDescendants() do
		local strip = d.Name == TAG_NAME and d:IsA("Attachment")
		if not strip then
			for _, className in STRIP_CLASSES do
				if d:IsA(className) then
					strip = true
					break
				end
			end
		end
		if strip then
			d:Destroy()
		elseif d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
		end
	end
	local humanoid = clone:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	end
	if not clone:FindFirstChild("HumanoidRootPart") or not clone:FindFirstChild("Head") then
		clone:Destroy()
		return nil
	end
	clone.PrimaryPart = clone:FindFirstChild("HumanoidRootPart") :: BasePart
	return clone
end

-- Renders a clone of the local character wearing `itemId`'s VFX, slowly
-- turning, inside `viewportFrame`. Returns a cleanup function, or nil when
-- no rig could be made (callers keep their icon then). Auto-cleans when the
-- ViewportFrame is destroyed. `sourceModel` overrides the local character.
function AuraVfx.buildPreview(viewportFrame: ViewportFrame, itemId: string, sourceModel: Model?): (() -> ())?
	if typeof(viewportFrame) ~= "Instance" or not viewportFrame:IsA("ViewportFrame") or not AuraUtil.isValid(itemId) then
		return nil
	end
	local source = sourceModel or (localPlayer and localPlayer.Character)
	if not source then
		return nil
	end
	local rig = cloneRig(source)
	if not rig then
		return nil
	end
	local worldModel = Instance.new("WorldModel")
	worldModel.Name = "AuraPreview"
	rig.Parent = worldModel
	rig:PivotTo(CFrame.identity)

	local def = AuraUtil.parse(itemId)
	local rank = def and AuraUtil.rarityIndex(def.rarity) or 1
	local camera = Instance.new("Camera")
	camera.FieldOfView = 40
	local distance = 12 + math.max(0, rank - 3) * 2
	camera.CFrame = CFrame.lookAt(Vector3.new(0, 1.2, -distance), Vector3.new(0, 0.6, 0))
	camera.Parent = viewportFrame
	viewportFrame.CurrentCamera = camera
	viewportFrame.Ambient = Color3.fromRGB(170, 170, 185)
	viewportFrame.LightColor = Color3.fromRGB(255, 250, 240)
	viewportFrame.LightDirection = Vector3.new(-0.4, -1, 0.6)
	worldModel.Parent = viewportFrame

	local ok, entry = pcall(AuraVfx.attach, rig, itemId, nil, {
		preview = true,
		spinRig = true,
		world = worldModel,
		container = worldModel,
	})
	if not ok or not entry then
		if not ok then
			warn("[AuraVfx] preview failed:", entry)
		end
		worldModel:Destroy()
		camera:Destroy()
		return nil
	end

	local cleaned = false
	local connection
	local function cleanup()
		if cleaned then
			return
		end
		cleaned = true
		if connection then
			connection:Disconnect()
		end
		AuraVfx.detach(rig)
		worldModel:Destroy()
		camera:Destroy()
	end
	connection = viewportFrame.Destroying:Connect(cleanup)
	return cleanup
end

---------------------------------------------------------------- players

local signatures: { [Player]: string } = {}

local function reconcile(player: Player)
	local character = player.Character
	local best = player:GetAttribute(ATTR_BEST)
	local extraRaw = player:GetAttribute(ATTR_EXTRA)
	local signature = ("%s#%s"):format(tostring(best), tostring(extraRaw))
	local entry = character and entries[character]
	local alive = character ~= nil and character:IsDescendantOf(Workspace)
		and character:FindFirstChild("HumanoidRootPart") ~= nil and character:FindFirstChild("Head") ~= nil

	-- Drop entries of old/removed characters for this player.
	for model, other in entries do
		if not other.preview and other.player == player and (model ~= character or not alive) then
			destroyEntry(other)
		end
	end
	if not alive or not character then
		signatures[player] = nil
		return
	end
	local anchorsOk = entry and entry.anchors.root.Parent == character and entry.anchors.head.Parent == character
	if entry and anchorsOk and signatures[player] == signature then
		return
	end
	signatures[player] = signature
	local bestId = if type(best) == "string" and AuraUtil.isValid(best) then best else nil
	local newEntry = AuraVfx.attach(character, bestId, splitExtras(extraRaw))
	if newEntry then
		newEntry.player = player
	end
end

local function watchPlayer(player: Player)
	player:GetAttributeChangedSignal(ATTR_BEST):Connect(function()
		reconcile(player)
	end)
	player:GetAttributeChangedSignal(ATTR_EXTRA):Connect(function()
		reconcile(player)
	end)
	player.CharacterAdded:Connect(function(character)
		-- Wait for the parts we anchor to, then build.
		task.spawn(function()
			character:WaitForChild("HumanoidRootPart", 10)
			character:WaitForChild("Head", 10)
			if player.Character == character then
				reconcile(player)
			end
		end)
	end)
	player.CharacterRemoving:Connect(function(character)
		AuraVfx.detach(character)
	end)
	reconcile(player)
end

if localPlayer and RunService:IsClient() then
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
	Players.PlayerAdded:Connect(watchPlayer)
	Players.PlayerRemoving:Connect(function(player)
		if player.Character then
			AuraVfx.detach(player.Character)
		end
		signatures[player] = nil
	end)
	-- Safety net for streaming / missed events: re-check everyone each second.
	task.spawn(function()
		while true do
			task.wait(1)
			for _, player in Players:GetPlayers() do
				reconcile(player)
			end
		end
	end)
end

-- Test hooks (Studio Edit mode has no LocalPlayer to drive the loop).
function AuraVfx._step(dt: number)
	step(dt)
end

function AuraVfx._shutdown()
	if loopConnection then
		loopConnection:Disconnect()
		loopConnection = nil
	end
	for _, entry in entries do
		destroyEntry(entry)
	end
	if worldFolder then
		worldFolder:Destroy()
		worldFolder = nil
	end
end

return AuraVfx
