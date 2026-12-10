-- sp_cucumber "Cucumber Eyes": a cucumber slice slides back and forth on a
-- rail above a relaxed face. Press (tap anywhere / Space / Ⓐ) to drop it;
-- land it on the glowing target: left eye, right eye, then a bonus "third
-- eye" on the forehead. A dotted guide line shows where it will land.
-- Each landing scores 1 (PERFECT) or 0.75 (NICE); a miss costs a little
-- and a new slice comes. Score = landed quality / 3 - misses.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local DURATION = 8
local INTRO_SECONDS = 1.1
local RAIL_Y = 0.13
local SWING_CENTER = 0.5
local SWING_AMPLITUDE = 0.33
local SWING_SPEEDS = { 2.9, 3.4, 4.0 } -- radians/s of the sine sweep, per target
local DROP_GRAVITY = 9 -- stage-heights / s^2
local PERFECT_DX = 0.035
local GOOD_DX = 0.085
local MISS_PENALTY = 0.1
local RESPAWN_SECONDS = 0.4
local SLICE = 0.15

local SKIN = Color3.fromRGB(255, 205, 165)
local SKIN_EDGE = Color3.fromRGB(150, 90, 70)
local TOWEL = Color3.fromRGB(255, 140, 200)
local PEEL = Color3.fromRGB(50, 140, 60)
local FLESH = Color3.fromRGB(190, 240, 150)
local SEED = Color3.fromRGB(240, 255, 215)

local TARGETS = {
	{ x = 0.37, y = 0.6, name = "LEFT EYE" },
	{ x = 0.63, y = 0.6, name = "RIGHT EYE" },
	{ x = 0.5, y = 0.44, name = "THIRD EYE" },
}

local function verbFor(ctx): string
	return if ctx.input == "touch" then "TAP" elseif ctx.input == "gamepad" then "Ⓐ" else "SPACE"
end

-- Big "how to play" card over the play area; returns a dismiss function.
local function showIntro(ctx, title: string, sub: string): () -> ()
	local card = Kit.new("Frame", {
		Name = "HowTo",
		Size = UDim2.fromScale(0.92, 0.26),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		ZIndex = 30,
		Parent = ctx.area,
	})
	Kit.corner(card, 16)
	Kit.stroke(card, UITheme.Colors.Magenta, 3, 0.1)
	local big = Kit.label({
		Size = UDim2.fromScale(0.94, 0.6),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.06),
		Text = title,
		TextScaled = true,
		TextColor3 = UITheme.Colors.Gold,
		TextStrokeTransparency = 0,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		ZIndex = 31,
		Parent = card,
	}, UITheme.Tags.Title)
	Kit.new("UITextSizeConstraint", { MaxTextSize = 56, Parent = big })
	local small = Kit.label({
		Size = UDim2.fromScale(0.94, 0.28),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.95),
		Text = sub,
		TextScaled = true,
		TextColor3 = UITheme.Colors.TextPrimary,
		TextStrokeTransparency = 0,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		ZIndex = 31,
		Parent = card,
	})
	Kit.new("UITextSizeConstraint", { MaxTextSize = 26, Parent = small })
	Kit.pop(card, 0.5)
	local gone = false
	return function()
		if gone then
			return
		end
		gone = true
		local scale = card:FindFirstChildOfClass("UIScale")
		if scale then
			TweenService:Create(scale, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.In), { Scale = 0 }):Play()
		end
		task.delay(0.2, function()
			card:Destroy()
		end)
	end
end

local function makeSlice(parent: Instance, zIndex: number): Frame
	local slice = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Cucumber",
		Size = UDim2.fromScale(SLICE, SLICE),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = PEEL,
		ZIndex = zIndex,
		Parent = parent,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = slice })
	Kit.stroke(slice, Color3.fromRGB(25, 80, 35), 3)
	local flesh = Kit.new("Frame", {
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0.8, 0.8),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = FLESH,
		ZIndex = zIndex + 1,
		Parent = slice,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = flesh })
	for i = 0, 5 do
		local angle = i / 6 * math.pi * 2
		local seed = Kit.new("Frame", {
			BorderSizePixel = 0,
			Size = UDim2.fromScale(0.13, 0.2),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5 + math.cos(angle) * 0.2, 0.5 + math.sin(angle) * 0.2),
			Rotation = math.deg(angle) + 90,
			BackgroundColor3 = SEED,
			ZIndex = zIndex + 2,
			Parent = flesh,
		})
		Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = seed })
	end
	return slice
end

local CucumberEyes = {}

function CucumberEyes.run(ctx): number
	local area = ctx.area

	local stage = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Stage",
		Size = UDim2.fromScale(1, 0.92),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.46),
		BackgroundTransparency = 1,
		Parent = area,
	})
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = stage })

	local function toArea(x: number, y: number): UDim2
		local a, s = area.AbsoluteSize, stage.AbsoluteSize
		if a.X < 1 or a.Y < 1 then
			return UDim2.fromScale(x, y)
		end
		local offset = stage.AbsolutePosition - area.AbsolutePosition
		return UDim2.fromScale((offset.X + s.X * x) / a.X, (offset.Y + s.Y * y) / a.Y)
	end

	-- Face (lying back, eyes closed) -----------------------------------------
	local face = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Face",
		Size = UDim2.fromScale(0.7, 0.66),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.64),
		BackgroundColor3 = SKIN,
		Parent = stage,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = face })
	Kit.stroke(face, SKIN_EDGE, 4)
	local towel = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Towel",
		Size = UDim2.fromScale(0.74, 0.13),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.33),
		BackgroundColor3 = TOWEL,
		ZIndex = 2,
		Parent = stage,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = towel })
	Kit.stroke(towel, Color3.fromRGB(200, 70, 140), 3)

	for i = 1, 2 do
		local target = TARGETS[i]
		local lid = Kit.new("Frame", {
			BorderSizePixel = 0,
			Size = UDim2.fromScale(0.11, 0.022),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(target.x, target.y),
			BackgroundColor3 = Color3.fromRGB(70, 40, 40),
			ZIndex = 2,
			Parent = stage,
		})
		Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = lid })
	end
	Kit.new("Frame", {
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0.03, 0.08),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.7),
		BackgroundColor3 = Color3.fromRGB(235, 175, 140),
		ZIndex = 2,
		Parent = stage,
	})
	local smile = Kit.new("Frame", {
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0.14, 0.03),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.82),
		BackgroundColor3 = Color3.fromRGB(210, 90, 110),
		ZIndex = 2,
		Parent = stage,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = smile })

	-- Third-eye mark (hidden until the bonus round).
	local thirdEye = Kit.label({
		Size = UDim2.fromScale(0.09, 0.09),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(TARGETS[3].x, TARGETS[3].y),
		Text = "👁️",
		TextScaled = true,
		TextTransparency = 0.35,
		Visible = false,
		ZIndex = 2,
		Parent = stage,
	})

	-- Target ring (pulses on the current target).
	local ring = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Target",
		Size = UDim2.fromScale(SLICE * 1.25, SLICE * 1.25),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = UITheme.Colors.Gold,
		BackgroundTransparency = 0.8,
		ZIndex = 3,
		Parent = stage,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = ring })
	local ringStroke = Kit.stroke(ring, UITheme.Colors.Gold, 4)
	local ringArrow = Kit.label({
		Size = UDim2.fromScale(0.8, 0.5),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, -0.02),
		Text = "▼",
		TextScaled = true,
		TextColor3 = UITheme.Colors.Gold,
		TextStrokeTransparency = 0,
		ZIndex = 4,
		Parent = ring,
	})

	-- Rail + guide line -------------------------------------------------------
	local rail = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Rail",
		Size = UDim2.fromScale(SWING_AMPLITUDE * 2 + SLICE, 0.018),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(SWING_CENTER, RAIL_Y - SLICE * 0.55),
		BackgroundColor3 = UITheme.Colors.Violet,
		ZIndex = 3,
		Parent = stage,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = rail })
	local guideDots: { Frame } = {}
	for i = 1, 9 do
		local dot = Kit.new("Frame", {
			BorderSizePixel = 0,
			Size = UDim2.fromScale(0.014, 0.014),
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = UITheme.Colors.TextPrimary,
			BackgroundTransparency = 0.35,
			ZIndex = 3,
			Parent = stage,
		})
		Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = dot })
		guideDots[i] = dot
	end

	local hint = Kit.label({
		Size = UDim2.new(1, 0, 0.07, 0),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Text = if ctx.input == "touch" then "TAP anywhere to drop" elseif ctx.input == "gamepad" then "Ⓐ to drop" else "SPACE or CLICK to drop",
		TextScaled = true,
		TextStrokeTransparency = 0.2,
		ZIndex = 20,
		Parent = area,
	}, UITheme.Tags.SubtleLabel)
	hint.Name = "DropHint"

	-- State -----------------------------------------------------------------
	local targetIndex = 1
	local quality = 0
	local misses = 0
	local phase = ctx.rng:NextNumber(0, math.pi * 2)
	local slice: Frame? = makeSlice(stage, 6)
	local sliceX = SWING_CENTER
	local dropping = false
	local dropX, dropY, dropVY = 0, 0, 0
	local respawnAt = -1
	local finished = false
	local clock = 0

	local function placeRing()
		local target = TARGETS[targetIndex]
		if not target then
			ring.Visible = false
			return
		end
		ring.Visible = true
		ring.Position = UDim2.fromScale(target.x, target.y)
		Kit.pop(ring, 1.6)
	end
	placeRing()

	local function land()
		local target = TARGETS[targetIndex]
		local s = slice :: Frame
		local dx = math.abs(dropX - target.x)
		if dx <= GOOD_DX then
			local perfect = dx <= PERFECT_DX
			quality += if perfect then 1 else 0.75
			s.Position = UDim2.fromScale(dropX, target.y)
			s.ZIndex = 5
			Kit.pop(s, 1.35)
			-- Ease it onto the eye.
			TweenService:Create(s, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Position = UDim2.fromScale(target.x, target.y),
			}):Play()
			local at = toArea(target.x, target.y)
			if perfect then
				Sound.play("reward")
				ctx.flash(UITheme.Colors.Success, 0.25)
				ctx.feedback("PERFECT!", UITheme.Colors.Gold, at, 30)
				ctx.burst(at, UITheme.Colors.Gold, 12)
			else
				Sound.play("pop")
				ctx.feedback("NICE", UITheme.Colors.Success, at, 26)
				ctx.burst(at, FLESH, 8)
			end
			ctx.shake(3, 0.12)
			slice = nil
			targetIndex += 1
			if targetIndex == 3 then
				thirdEye.Visible = true
				Kit.pop(thirdEye, 0.2)
				ctx.feedback("BONUS: THIRD EYE!", UITheme.Colors.Magenta, toArea(0.5, 0.3), 26)
				Sound.play("notify")
			elseif targetIndex > #TARGETS then
				finished = true
				Sound.play("legendary")
				ctx.flash(UITheme.Colors.Gold, 0.35)
				ctx.feedback("ENLIGHTENED", UITheme.Colors.Gold, toArea(0.5, 0.25), 34)
			end
			placeRing()
			ctx.setStatus(("SLICES %d/%d"):format(math.min(targetIndex - 1, #TARGETS), #TARGETS))
			respawnAt = clock + RESPAWN_SECONDS
		else
			-- Bounce off and tumble away.
			misses += 1
			Sound.play("error")
			ctx.shake(6, 0.2)
			ctx.flash(UITheme.Colors.Danger, 0.2)
			ctx.feedback("MISS", UITheme.Colors.Danger, toArea(dropX, target.y), 28)
			local side = if dropX < target.x then -1 else 1
			local tumble = TweenService:Create(s, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Position = UDim2.fromScale(dropX + side * 0.25, 1.15),
				Rotation = side * 300,
			})
			tumble:Play()
			tumble.Completed:Connect(function()
				s:Destroy()
			end)
			slice = nil
			respawnAt = clock + RESPAWN_SECONDS
		end
		dropping = false
	end

	local introDone = false
	local dismissIntro = showIntro(ctx, verbFor(ctx) .. " TO DROP!", "Land the 🥒 right on the glowing eye")

	ctx.onPress(function()
		if ctx.cancelled or finished or dropping or not slice then
			return
		end
		if not introDone then
			introDone = true
			dismissIntro()
		end
		dropping = true
		dropX = sliceX
		dropY = RAIL_Y
		dropVY = 0
		Sound.play("click")
	end)

	ctx.setStatus(("SLICES 0/%d"):format(#TARGETS))
	while not ctx.cancelled do
		local dt = math.min(ctx.step(), 0.1)
		clock += dt
		if clock >= DURATION then
			break
		end
		ctx.setProgress(1 - clock / DURATION)
		if not introDone and clock >= INTRO_SECONDS then
			introDone = true
			dismissIntro()
		end
		if finished and clock >= respawnAt then
			break
		end

		-- New slice after a landing/miss.
		if not slice and not finished and clock >= respawnAt then
			slice = makeSlice(stage, 6)
			Kit.pop(slice :: Frame, 0.3)
		end

		local speed = SWING_SPEEDS[math.min(targetIndex, #SWING_SPEEDS)]
		phase += speed * dt
		sliceX = SWING_CENTER + math.sin(phase) * SWING_AMPLITUDE

		local target = TARGETS[targetIndex]
		if slice then
			local s = slice :: Frame
			if dropping and target then
				dropVY += DROP_GRAVITY * dt
				dropY += dropVY * dt
				if dropY >= target.y then
					dropY = target.y
					s.Position = UDim2.fromScale(dropX, dropY)
					land()
				else
					s.Position = UDim2.fromScale(dropX, dropY)
					s.Rotation += 360 * dt
				end
			else
				s.Position = UDim2.fromScale(sliceX, RAIL_Y)
				s.Rotation = math.sin(phase * 2) * 8
			end
		end

		-- Guide line under the slice (hidden while it falls).
		local showGuide = slice ~= nil and not dropping and target ~= nil
		local aligned = showGuide and math.abs(sliceX - target.x) <= GOOD_DX
		for i, dot in guideDots do
			dot.Visible = showGuide
			if showGuide then
				local y0 = RAIL_Y + SLICE * 0.6
				local y = y0 + (target.y - y0) * (i / (#guideDots + 1))
				dot.Position = UDim2.fromScale(sliceX, y)
				dot.BackgroundColor3 = if aligned then UITheme.Colors.Success else UITheme.Colors.TextPrimary
			end
		end

		-- Pulse the target.
		local pulse = 0.5 + 0.5 * math.sin(clock * 9)
		ringStroke.Thickness = 3 + pulse * 3
		ringStroke.Color = if aligned then UITheme.Colors.Success else UITheme.Colors.Gold
		ringArrow.TextColor3 = ringStroke.Color
		ringArrow.Position = UDim2.fromScale(0.5, -0.02 - pulse * 0.15)
	end
	dismissIntro()

	return math.clamp(quality / #TARGETS - misses * MISS_PENALTY, 0, 1)
end

return CucumberEyes
