-- gym variant "Rep Rhythm": a 3-lane rhythm game. Dumbbells fall down
-- three lanes in time with a beat; hit each lane as its note crosses the
-- line. Touch/mouse: tap the lane. Keyboard: A S D (or ← ↓ →, J K L,
-- 1 2 3; Space = middle). Gamepad: D-pad left/down/right (Ⓐ = middle).
-- Score = average note accuracy, minus a little for whiffed presses.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Parent.UI.Kit)
local Sound = require(script.Parent.Parent.Sound)

local NOTE_COUNT = 12
local FALL_SECONDS = 1.05 -- spawn at the top -> reaches the hit line
local FIRST_HIT = FALL_SECONDS + 0.2
local BEAT = 0.42
local GAPS = { 1, 1, 1, 1, 2 } -- in beats, picked per note from the seed
local PERFECT_WINDOW = 0.07
local GREAT_WINDOW = 0.13
local GOOD_WINDOW = 0.2
local CATCH_WINDOW = 0.3
local WHIFF_PENALTY = 0.25 -- in note-values, for pressing an empty lane

local LANE_X = { 1 / 6, 0.5, 5 / 6 }
local HIT_Y = 0.8
local SPAWN_Y = -0.08
local NOTE_SIZE = 0.15 -- of the stage width

local LANE_COLORS = {
	Color3.fromRGB(255, 77, 225), -- magenta
	Color3.fromRGB(255, 215, 94), -- gold
	Color3.fromRGB(80, 200, 255), -- cyan
}

local LANE_KEYS: { { Enum.KeyCode } } = {
	{ Enum.KeyCode.A, Enum.KeyCode.Left, Enum.KeyCode.J, Enum.KeyCode.One, Enum.KeyCode.DPadLeft },
	{ Enum.KeyCode.S, Enum.KeyCode.Down, Enum.KeyCode.K, Enum.KeyCode.Two, Enum.KeyCode.DPadDown },
	{ Enum.KeyCode.D, Enum.KeyCode.Right, Enum.KeyCode.L, Enum.KeyCode.Three, Enum.KeyCode.DPadRight },
}

type Note = {
	lane: number,
	hitTime: number,
	gui: GuiObject?,
	resolved: boolean,
}

local RepRhythm = {}
RepRhythm.title = "Rep Rhythm"
RepRhythm.hint = "Hit each lane as the weight crosses the line - on the beat!"

-- A higher-priority InputContext for the lane keys (sinks them so A/S/D
-- don't walk the character mid-set). Returns a cleanup function.
local function bindLaneKeys(onLane: (lane: number) -> ()): () -> ()
	local ok, result = pcall(function(): InputContext
		local folder = ReplicatedStorage:FindFirstChild("MinigameInputs")
		if not folder then
			folder = Instance.new("Folder")
			folder.Name = "MinigameInputs"
			folder.Parent = ReplicatedStorage
		end
		local context = Instance.new("InputContext")
		context.Name = "RepRhythmLanes"
		context.Priority = 2100
		context.Sink = true
		context.Enabled = false
		for lane, keys in LANE_KEYS do
			local action = Instance.new("InputAction")
			action.Name = "Lane" .. lane
			action.Type = Enum.InputActionType.Bool
			action.Parent = context
			for _, keyCode in keys do
				local binding = Instance.new("InputBinding")
				binding.Name = keyCode.Name
				binding.KeyCode = keyCode
				binding.Parent = action
			end
			action.Pressed:Connect(function()
				onLane(lane)
			end)
		end
		context.Parent = folder
		context.Enabled = true
		return context
	end)
	if ok then
		local context = result
		return function()
			context:Destroy()
		end
	end
	warn("[RepRhythm] InputContext unavailable, using UserInputService fallback:", result)
	local connection = UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		for lane, keys in LANE_KEYS do
			if table.find(keys, input.KeyCode) then
				onLane(lane)
				return
			end
		end
	end)
	return function()
		connection:Disconnect()
	end
end

function RepRhythm.run(ctx): number
	ctx.setPadEnabled(false)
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
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 0.95, Parent = stage })

	local keyHints = if ctx.input == "touch"
		then { "", "", "" }
		elseif ctx.input == "gamepad" then { "<", "v", ">" }
		else { "A", "S", "D" }

	local lanes: { GuiButton } = {}
	local targets: { Frame } = {}
	local targetStrokes: { UIStroke } = {}
	for lane, x in LANE_X do
		local column = Kit.new("TextButton", {
			BorderSizePixel = 0,
			Name = "Lane" .. lane,
			Size = UDim2.new(1 / 3, -8, 1, 0),
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(x, 0),
			BackgroundColor3 = UITheme.Colors.BackgroundLight,
			BackgroundTransparency = 0.25,
			AutoButtonColor = false,
			Selectable = false,
			Text = "",
			ZIndex = 2,
			Parent = stage,
		})
		Kit.corner(column, 12)
		Kit.stroke(column, LANE_COLORS[lane], 2, 0.55)
		lanes[lane] = column

		local target = Kit.new("Frame", {
			BorderSizePixel = 0,
			Name = "Target",
			Size = UDim2.fromScale(NOTE_SIZE * 1.15, NOTE_SIZE * 1.15),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(x, HIT_Y),
			BackgroundColor3 = UITheme.Colors.Card,
			ZIndex = 3,
			Parent = stage,
		})
		Kit.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = target })
		Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = target })
		targetStrokes[lane] = Kit.stroke(target, LANE_COLORS[lane], 5)
		targets[lane] = target
		Kit.label({
			Size = UDim2.fromScale(0.7, 0.7),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Text = keyHints[lane],
			TextScaled = true,
			TextColor3 = UITheme.Colors.TextPrimary,
			ZIndex = 4,
			Parent = target,
		}, UITheme.Tags.Title)
	end

	local repLabel = Kit.label({
		Size = UDim2.fromScale(0.6, 0.08),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.9),
		Text = "💪 REPS 0",
		TextScaled = true,
		ZIndex = 6,
		Parent = stage,
	}, UITheme.Tags.Title)
	Kit.new("UITextSizeConstraint", { MaxTextSize = 28, Parent = repLabel })

	-- Chart (seeded): one note per step, never 3 in a row in the same lane.
	local notes: { Note } = {}
	local t = FIRST_HIT
	local lastLane, runLength = 0, 0
	for _ = 1, NOTE_COUNT do
		local lane = ctx.rng:NextInteger(1, 3)
		if lane == lastLane and runLength >= 2 then
			lane = (lane % 3) + 1
		end
		runLength = if lane == lastLane then runLength + 1 else 1
		lastLane = lane
		table.insert(notes, { lane = lane, hitTime = t, gui = nil, resolved = false })
		t += BEAT * GAPS[ctx.rng:NextInteger(1, #GAPS)]
	end
	local endTime = notes[NOTE_COUNT].hitTime + GOOD_WINDOW + 0.35

	local total = 0
	local whiffs = 0
	local reps = 0
	local combo = 0
	local startClock = os.clock()

	local function clearNote(note: Note, hit: boolean)
		local gui = note.gui
		note.gui = nil
		if not gui then
			return
		end
		if hit then
			local grow = TweenService:Create(gui, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = UDim2.fromScale(NOTE_SIZE * 1.8, NOTE_SIZE * 1.8),
				BackgroundTransparency = 1,
			})
			for _, child in gui:GetChildren() do
				if child:IsA("TextLabel") then
					child.Visible = false
				end
			end
			grow:Play()
			grow.Completed:Connect(function()
				gui:Destroy()
			end)
		else
			gui:Destroy()
		end
	end

	local function resolve(note: Note, value: number, text: string, color: Color3)
		note.resolved = true
		total += value
		clearNote(note, value > 0)
		local lane = note.lane
		local at = UDim2.fromScale(LANE_X[lane], HIT_Y - 0.14)
		if value > 0 then
			combo += 1
			reps += 1
			repLabel.Text = ("💪 REPS %d"):format(reps)
			Sound.play(if value >= 1 then "coin" else "pop")
			Kit.pop(targets[lane], 0.8)
			ctx.burst(UDim2.fromScale(LANE_X[lane], HIT_Y), color, if value >= 1 then 10 else 6)
			ctx.feedback(if combo >= 4 then ("%s x%d"):format(text, combo) else text, color, at, 24)
		else
			combo = 0
			Sound.play("error")
			ctx.shake(4, 0.15)
			ctx.feedback(text, color, at, 24)
		end
		ctx.setStatus(("COMBO %d"):format(combo))
	end

	local function onLane(lane: number)
		if ctx.cancelled then
			return
		end
		local now = os.clock() - startClock
		lanes[lane].BackgroundTransparency = 0
		TweenService:Create(lanes[lane], TweenInfo.new(0.2), { BackgroundTransparency = 0.25 }):Play()
		local best: Note? = nil
		local bestOffset = math.huge
		for _, note in notes do
			if note.lane == lane and not note.resolved then
				local offset = math.abs(now - note.hitTime)
				if offset < bestOffset then
					best, bestOffset = note, offset
				end
			end
		end
		if not best or bestOffset > CATCH_WINDOW then
			whiffs += 1
			Kit.pop(targets[lane], 0.9)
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
	end

	for lane, column in lanes do
		column.InputBegan:Connect(function(input: InputObject)
			local kind = input.UserInputType
			if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
				onLane(lane)
			end
		end)
	end
	ctx.onPress(function()
		onLane(2) -- Space / Ⓐ = middle lane
	end)
	local unbind = bindLaneKeys(onLane)

	ctx.setStatus("COMBO 0")
	local ok, err = pcall(function()
		while not ctx.cancelled do
			ctx.step()
			local now = os.clock() - startClock
			if now >= endTime then
				break
			end
			ctx.setProgress(1 - now / endTime)

			local near = { false, false, false }
			for _, note in notes do
				if note.resolved then
					continue
				end
				local untilHit = note.hitTime - now
				if untilHit > FALL_SECONDS then
					continue
				end
				if untilHit < -GOOD_WINDOW then
					resolve(note, 0, "MISS", UITheme.Colors.Danger)
					continue
				end
				if math.abs(untilHit) <= GREAT_WINDOW then
					near[note.lane] = true
				end
				local gui = note.gui
				if not gui then
					local newGui = Kit.new("Frame", {
						BorderSizePixel = 0,
						Name = "Note",
						Size = UDim2.fromScale(NOTE_SIZE, NOTE_SIZE),
						AnchorPoint = Vector2.new(0.5, 0.5),
						BackgroundColor3 = LANE_COLORS[note.lane],
						ZIndex = 5,
						Parent = stage,
					})
					Kit.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = newGui })
					Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = newGui })
					Kit.stroke(newGui, UITheme.Colors.Outline, 3)
					Kit.label({
						Size = UDim2.fromScale(0.78, 0.78),
						AnchorPoint = Vector2.new(0.5, 0.5),
						Position = UDim2.fromScale(0.5, 0.5),
						Text = "🏋️",
						TextScaled = true,
						ZIndex = 6,
						Parent = newGui,
					})
					note.gui = newGui
					gui = newGui
				end
				local progress = 1 - untilHit / FALL_SECONDS -- 0 at spawn, 1 on the line
				if gui then
					gui.Position = UDim2.fromScale(LANE_X[note.lane], SPAWN_Y + (HIT_Y - SPAWN_Y) * progress)
				end
			end
			for lane = 1, 3 do
				targetStrokes[lane].Thickness = if near[lane] then 9 else 5
				targetStrokes[lane].Color = if near[lane] then UITheme.Colors.TextPrimary else LANE_COLORS[lane]
			end
		end
	end)
	unbind()
	if not ok then
		error(err, 0)
	end

	return math.clamp((total - whiffs * WHIFF_PENALTY) / NOTE_COUNT, 0, 1)
end

return RepRhythm
