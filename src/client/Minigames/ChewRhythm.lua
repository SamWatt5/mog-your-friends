-- jaw_reps "Chew Rhythm": rings close in on the jaw in time with a beat;
-- press as each ring lands on the target. Score = average note accuracy.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local NOTE_COUNT = 6
local APPROACH_SECONDS = 1.1 -- ring travel time from outer edge to the target
local FIRST_HIT = APPROACH_SECONDS + 0.25
local GAPS = { 0.5, 0.6, 0.6, 0.7, 0.8 } -- beat spacing picked per note from the seed
local PERFECT_WINDOW = 0.07
local GREAT_WINDOW = 0.13
local GOOD_WINDOW = 0.21
local CATCH_WINDOW = 0.33 -- presses further than this from any note are ignored

local TARGET_SIZE = 0.3 -- fraction of the square stage
local RING_START = 1.0

type Note = {
	hitTime: number,
	ring: Frame?,
	resolved: boolean,
}

local ChewRhythm = {}

function ChewRhythm.run(ctx): number
	local stage = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Stage",
		Size = UDim2.fromScale(1, 1),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 1,
		Parent = ctx.area,
	})
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = stage })

	local target = Kit.new("Frame", {
		BorderSizePixel = 0,
		Name = "Target",
		Size = UDim2.fromScale(TARGET_SIZE, TARGET_SIZE),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = UITheme.Colors.Card,
		ZIndex = 2,
		Parent = stage,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = target })
	local targetStroke = Kit.stroke(target, UITheme.Colors.Gold, 5)
	Kit.icon({
		Size = UDim2.fromScale(0.9, 0.9),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		TextScaled = true,
		ZIndex = 3,
		Parent = target,
	}, ctx.art("jaw"), "😬")

	local notes: { Note } = {}
	local t = FIRST_HIT
	for i = 1, NOTE_COUNT do
		table.insert(notes, { hitTime = t, ring = nil, resolved = false })
		t += GAPS[ctx.rng:NextInteger(1, #GAPS)]
	end
	local endTime = notes[NOTE_COUNT].hitTime + GOOD_WINDOW + 0.35

	local total = 0
	local resolvedCount = 0
	local combo = 0
	local startClock = os.clock()
	local feedbackPos = UDim2.fromScale(0.5, 0.12)

	local function clearRing(note: Note, hit: boolean)
		local ring = note.ring
		note.ring = nil
		if not ring then
			return
		end
		local stroke = ring:FindFirstChildOfClass("UIStroke")
		if hit then
			local grow = TweenService:Create(ring, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = UDim2.fromScale(TARGET_SIZE * 1.6, TARGET_SIZE * 1.6),
			})
			grow:Play()
			if stroke then
				TweenService:Create(stroke, TweenInfo.new(0.25), { Transparency = 1 }):Play()
			end
			grow.Completed:Connect(function()
				ring:Destroy()
			end)
		else
			ring:Destroy()
		end
	end

	local function resolve(note: Note, value: number, text: string, color: Color3)
		note.resolved = true
		resolvedCount += 1
		total += value
		clearRing(note, value > 0)
		if value > 0 then
			combo += 1
			Sound.play("pop")
			Kit.pop(target, 0.78) -- chomp
			ctx.burst(UDim2.fromScale(0.5, 0.5), color, if value >= 1 then 10 else 6)
			if value >= 1 then
				ctx.flash(UITheme.Colors.Gold, 0.15)
			end
			ctx.feedback(if combo >= 3 then ("%s x%d"):format(text, combo) else text, color, feedbackPos, 32)
		else
			combo = 0
			Sound.play("error")
			ctx.shake(5, 0.2)
			ctx.feedback(text, color, feedbackPos, 32)
		end
		ctx.setStatus(("CHEWS %d/%d"):format(resolvedCount, NOTE_COUNT))
	end

	ctx.onPress(function()
		local now = os.clock() - startClock
		local best: Note? = nil
		local bestOffset = math.huge
		for _, note in notes do
			if not note.resolved then
				local offset = math.abs(now - note.hitTime)
				if offset < bestOffset then
					best, bestOffset = note, offset
				end
			end
		end
		if not best or bestOffset > CATCH_WINDOW then
			Kit.pop(target, 0.92) -- harmless air-chew
			return
		end
		if bestOffset <= PERFECT_WINDOW then
			resolve(best, 1, "PERFECT", UITheme.Colors.Gold)
		elseif bestOffset <= GREAT_WINDOW then
			resolve(best, 0.75, "GREAT", UITheme.Colors.Magenta)
		elseif bestOffset <= GOOD_WINDOW then
			resolve(best, 0.45, "OK", UITheme.Colors.Success)
		else
			resolve(best, 0, if now < best.hitTime then "EARLY" else "LATE", UITheme.Colors.Danger)
		end
	end)

	ctx.setStatus(("CHEWS 0/%d"):format(NOTE_COUNT))
	local ringColors = { UITheme.Colors.Magenta, UITheme.Colors.Violet }

	while not ctx.cancelled do
		ctx.step()
		local now = os.clock() - startClock
		if now >= endTime then
			break
		end
		ctx.setProgress(1 - now / endTime)

		local closest = math.huge
		for index, note in notes do
			if note.resolved then
				continue
			end
			local untilHit = note.hitTime - now
			closest = math.min(closest, math.abs(untilHit))
			if untilHit > APPROACH_SECONDS then
				continue
			end
			if untilHit < -GOOD_WINDOW then
				resolve(note, 0, "MISS", UITheme.Colors.Danger)
				continue
			end
			local ring = note.ring
			if not ring then
				local newRing = Kit.new("Frame", {
					BorderSizePixel = 0,
					Name = "Ring",
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5, 0.5),
					BackgroundTransparency = 1,
					ZIndex = 4,
					Parent = stage,
				})
				Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = newRing })
				Kit.stroke(newRing, ringColors[(index % 2) + 1], 7)
				note.ring = newRing
				ring = newRing
			end
			local progress = math.clamp(untilHit / APPROACH_SECONDS, -1, 1)
			local size = if progress >= 0
				then TARGET_SIZE + (RING_START - TARGET_SIZE) * progress
				else TARGET_SIZE * (1 + progress * 1.5)
			if ring then
				ring.Size = UDim2.fromScale(size, size)
			end
		end
		-- Target glows green while a note is inside the Great window.
		targetStroke.Color = if closest <= GREAT_WINDOW then UITheme.Colors.Success else UITheme.Colors.Gold
		targetStroke.Thickness = if closest <= GREAT_WINDOW then 8 else 5
	end

	return total / NOTE_COUNT
end

return ChewRhythm
