-- jaw_reps variant "Jawline Slice": carve a chiseled jawline. Drag (mouse
-- or finger) along the dotted line from ear to ear; every dot you pass is
-- cut. Three faces, each a different jaw shape; faces 2-3 have a 💎
-- beauty mark sitting on the line that you must NOT cut (lift or go
-- around). Keyboard/gamepad: HOLD Space/Ⓐ and the blade glides along the
-- line by itself -- release to hop over the beauty mark.
-- Score per face = dots cut, minus beauty-mark hits and off-line scribbles.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local FACES = 3
local FACE_TIME = 2.5
local BETWEEN = 0.35
local DOTS = 17
local CUT_RADIUS = 0.065 -- stage units (the stage is square)
local OFF_LINE = 0.11 -- further than this from the line counts as scribbling
local OFF_PENALTY = 0.7 -- per path-length of scribble
local GEM_RADIUS = 0.055
local GEM_PENALTY = 0.4
local GEM_SKIP = 0.09 -- dots this close (in u) to the gem don't need cutting
local AUTO_SPEED = 0.62 -- u per second while holding the key
local SAMPLES = 60

local SKIN = Color3.fromRGB(255, 205, 160)
local SKIN_EDGE = Color3.fromRGB(120, 70, 50)
local DOT = Color3.fromRGB(255, 255, 255)

local SHAPES = { "U", "V", "SQUARE" }

local JawlineSlice = {}
JawlineSlice.title = "Jawline Slice"
JawlineSlice.hint = "DRAG along the dotted jawline - don't cut the 💎 beauty mark!"

local function pathPoint(shape: string, depth: number, u: number): Vector2
	local x = 0.16 + 0.68 * u
	local f
	if shape == "V" then
		f = (1 - math.abs(2 * u - 1)) ^ 0.75
	elseif shape == "SQUARE" then
		f = math.min(1, math.sin(math.pi * u) * 1.7)
	else
		f = math.sin(math.pi * u)
	end
	return Vector2.new(x, 0.5 + depth * f)
end

local function segment(parent: Instance, a: Vector2, b: Vector2, color: Color3, thickness: number, z: number): Frame
	local mid = (a + b) / 2
	local delta = b - a
	local line = Kit.new("Frame", {
		BorderSizePixel = 0,
		Size = UDim2.new(delta.Magnitude, 2, 0, thickness),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(mid.X, mid.Y),
		Rotation = math.deg(math.atan2(delta.Y, delta.X)),
		BackgroundColor3 = color,
		ZIndex = z,
		Parent = parent,
	})
	Kit.corner(line, thickness)
	return line
end

function JawlineSlice.run(ctx): number
	local area = ctx.area

	local stage = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Stage",
		Size = UDim2.fromScale(1, 1),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 1,
		Parent = area,
	})
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = stage })

	local face = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Face",
		Size = UDim2.fromScale(0.74, 0.86),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.46),
		BackgroundColor3 = SKIN,
		Parent = stage,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.48, 0), Parent = face })
	Kit.stroke(face, SKIN_EDGE, 4)
	Kit.label({
		Size = UDim2.fromScale(0.62, 0.16),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.33),
		Text = "👁️  👁️",
		TextScaled = true,
		ZIndex = 2,
		Parent = face,
	})
	local mouth = Kit.label({
		Size = UDim2.fromScale(0.3, 0.12),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.62),
		Text = "👄",
		TextScaled = true,
		ZIndex = 2,
		Parent = face,
	})

	local blade = Kit.label({
		Name = "Blade",
		Size = UDim2.fromScale(0.12, 0.12),
		AnchorPoint = Vector2.new(0.3, 0.7),
		Text = "🔪",
		TextScaled = true,
		Visible = false,
		ZIndex = 12,
		Parent = stage,
	})

	-- Keyboard/gamepad: faded blade shows where the gliding blade is while not cutting.
	local ghost = Kit.label({
		Name = "Ghost",
		Size = UDim2.fromScale(0.1, 0.1),
		AnchorPoint = Vector2.new(0.3, 0.7),
		Text = "🔪",
		TextScaled = true,
		TextTransparency = 0.55,
		Visible = false,
		ZIndex = 11,
		Parent = stage,
	})

	-- Pointer tracking (mouse/touch), in stage units ------------------------
	local pointerDown = false
	local pointerPos: Vector2? = nil -- screen pixels, same space as AbsolutePosition (IgnoreGuiInset)
	local function screenPos(input: InputObject): Vector2
		if input.UserInputType == Enum.UserInputType.Touch then
			local inset = GuiService:GetGuiInset()
			return Vector2.new(input.Position.X, input.Position.Y) + inset
		end
		return UserInputService:GetMouseLocation()
	end
	local connections = {}
	table.insert(connections, UserInputService.InputBegan:Connect(function(input)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			local pos = screenPos(input)
			local topLeft, size = area.AbsolutePosition, area.AbsoluteSize
			if pos.X >= topLeft.X and pos.Y >= topLeft.Y and pos.X <= topLeft.X + size.X and pos.Y <= topLeft.Y + size.Y then
				pointerDown = true
				pointerPos = pos
			end
		end
	end))
	table.insert(connections, UserInputService.InputChanged:Connect(function(input)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseMovement or kind == Enum.UserInputType.Touch then
			pointerPos = screenPos(input)
		end
	end))
	table.insert(connections, UserInputService.InputEnded:Connect(function(input)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			pointerDown = false
		end
	end))
	local function toStage(pixels: Vector2): Vector2
		local size = stage.AbsoluteSize.X
		if size < 1 then
			return Vector2.new(-1, -1)
		end
		return (pixels - stage.AbsolutePosition) / size
	end

	local faceScores: { number } = {}
	local shapeOrder = { SHAPES[1], SHAPES[2], SHAPES[3] }
	for i = #shapeOrder, 2, -1 do
		local j = ctx.rng:NextInteger(1, i)
		shapeOrder[i], shapeOrder[j] = shapeOrder[j], shapeOrder[i]
	end

	local ok, err = pcall(function()
		for faceIndex = 1, FACES do
			if ctx.cancelled then
				break
			end
			local shape = shapeOrder[faceIndex]
			local depth = ctx.rng:NextNumber(0.3, 0.36)
			local layer = Kit.new("Frame", {
				BorderSizePixel = 0,
				Name = "Jaw" .. faceIndex,
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				ZIndex = 3,
				Parent = stage,
			})
			mouth.Text = "👄"

			-- Dense samples for distance checks + the path length.
			local samples: { Vector2 } = {}
			local pathLength = 0
			for s = 0, SAMPLES do
				local p = pathPoint(shape, depth, s / SAMPLES)
				if s > 0 then
					pathLength += (p - samples[#samples]).Magnitude
				end
				table.insert(samples, p)
			end
			local function distanceToPath(p: Vector2): number
				local best = math.huge
				for _, q in samples do
					best = math.min(best, (p - q).Magnitude)
				end
				return best
			end

			-- Beauty mark (faces 2+).
			local gemU: number? = if faceIndex >= 2 then ctx.rng:NextNumber(0.3, 0.7) else nil
			local gemPos = if gemU then pathPoint(shape, depth, gemU) else nil
			local gemLabel: TextLabel? = nil
			local gemHit = false

			type Dot = { u: number, pos: Vector2, gui: Frame, cut: boolean, required: boolean }
			local dots: { Dot } = {}
			local required = 0
			for d = 0, DOTS - 1 do
				local u = d / (DOTS - 1)
				local pos = pathPoint(shape, depth, u)
				local needed = not (gemU and math.abs(u - gemU) < GEM_SKIP)
				local gui = Kit.new("Frame", {
					BorderSizePixel = 0,
					Size = UDim2.fromScale(0.03, 0.03),
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(pos.X, pos.Y),
					BackgroundColor3 = DOT,
					BackgroundTransparency = if needed then 0 else 1,
					ZIndex = 5,
					Parent = layer,
				})
				Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = gui })
				if needed then
					Kit.stroke(gui, UITheme.Colors.Outline, 2)
					required += 1
				end
				table.insert(dots, { u = u, pos = pos, gui = gui, cut = false, required = needed })
			end
			if gemPos then
				local gem = Kit.label({
					Name = "BeautyMark",
					Size = UDim2.fromScale(0.09, 0.09),
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(gemPos.X, gemPos.Y),
					Text = "💎",
					TextScaled = true,
					ZIndex = 7,
					Parent = layer,
				})
				Kit.pop(gem, 0.4)
				gemLabel = gem
			end
			ctx.setStatus(("JAW %d/%d  ·  %s"):format(faceIndex, FACES, shape))

			local cutCount = 0
			local offLength = 0
			local lastBlade: Vector2? = nil
			local autoU = 0
			local autoStarted = false
			local lastCut: Dot? = nil
			local started = os.clock()

			local function cutAt(p: Vector2)
				for _, dot in dots do
					if not dot.cut and (dot.pos - p).Magnitude <= CUT_RADIUS then
						dot.cut = true
						if dot.required then
							cutCount += 1
						end
						dot.gui.BackgroundColor3 = UITheme.Colors.Gold
						dot.gui.BackgroundTransparency = 0
						if lastCut and math.abs(lastCut.u - dot.u) < 0.09 then
							segment(layer, lastCut.pos, dot.pos, UITheme.Colors.Gold, 6, 4)
						end
						lastCut = dot
						if cutCount % 3 == 0 then
							Sound.play("click")
						end
					end
				end
				if gemPos and gemLabel and not gemHit and (gemPos - p).Magnitude <= GEM_RADIUS then
					gemHit = true
					Sound.play("error")
					ctx.shake(8, 0.25)
					ctx.flash(UITheme.Colors.Danger, 0.3)
					ctx.feedback("NOT THE BEAUTY MARK", UITheme.Colors.Danger, UDim2.fromScale(0.5, 0.2), 24)
					gemLabel.Text = "💔"
					Kit.pop(gemLabel, 1.4)
				end
			end

			while not ctx.cancelled do
				local dt = math.min(ctx.step(), 0.1)
				local elapsed = os.clock() - started
				if elapsed >= FACE_TIME or cutCount >= required then
					break
				end
				ctx.setProgress(1 - (faceIndex - 1 + elapsed / FACE_TIME) / FACES)

				local bladePos: Vector2? = nil
				if pointerDown and pointerPos then
					bladePos = toStage(pointerPos)
				else
					-- Key/gamepad: after the first hold the blade glides along the
					-- line on its own; it only cuts while the key is held.
					local held = ctx.isHeld()
					if held then
						autoStarted = true
					end
					if autoStarted then
						autoU = math.min(autoU + AUTO_SPEED * dt, 1)
						ghost.Visible = not held
						local ghostPos = pathPoint(shape, depth, autoU)
						ghost.Position = UDim2.fromScale(ghostPos.X, ghostPos.Y)
					end
					if held then
						bladePos = pathPoint(shape, depth, autoU)
					else
						lastBlade = nil
					end
				end

				if bladePos then
					blade.Visible = true
					blade.Position = UDim2.fromScale(bladePos.X, bladePos.Y)
					-- Interpolate fast swipes so no dot is skipped.
					local from = lastBlade or bladePos
					local steps = math.max(1, math.ceil((bladePos - from).Magnitude / 0.02))
					for s = 1, steps do
						local p = from:Lerp(bladePos, s / steps)
						cutAt(p)
					end
					if lastBlade and distanceToPath(bladePos) > OFF_LINE then
						offLength += (bladePos - lastBlade).Magnitude
					end
					lastBlade = bladePos
				else
					blade.Visible = false
				end
			end
			blade.Visible = false
			ghost.Visible = false
			lastBlade = nil
			if ctx.cancelled then
				break
			end

			local fraction = if required > 0 then cutCount / required else 1
			local scribble = math.min(offLength / math.max(pathLength, 0.01) * OFF_PENALTY, 0.6)
			local value = math.clamp(fraction - (if gemHit then GEM_PENALTY else 0) - scribble, 0, 1)
			table.insert(faceScores, value)

			if value >= 0.9 then
				mouth.Text = "🗿"
				Sound.play("reward")
				ctx.flash(UITheme.Colors.Gold, 0.25)
				ctx.burst(UDim2.fromScale(0.5, 0.8), UITheme.Colors.Gold, 14)
				ctx.feedback("CHISELED", UITheme.Colors.Gold, UDim2.fromScale(0.5, 0.18), 34)
			elseif value >= 0.6 then
				Sound.play("pop")
				ctx.feedback("SHARP", UITheme.Colors.Magenta, UDim2.fromScale(0.5, 0.18), 30)
			elseif scribble > 0.2 then
				Sound.play("error")
				ctx.feedback("STOP SCRIBBLING", UITheme.Colors.Danger, UDim2.fromScale(0.5, 0.18), 26)
			else
				Sound.play("error")
				ctx.feedback("SOFT JAW...", UITheme.Colors.Danger, UDim2.fromScale(0.5, 0.18), 28)
			end
			Kit.pop(face, 1.06)
			ctx.wait(BETWEEN)
			layer:Destroy()
		end
	end)
	for _, connection in connections do
		connection:Disconnect()
	end
	if not ok then
		error(err, 0)
	end

	local sum = 0
	for _, value in faceScores do
		sum += value
	end
	return math.clamp(sum / FACES, 0, 1)
end

return JawlineSlice
