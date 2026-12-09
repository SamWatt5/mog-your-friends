-- Small pill under the HUD: the running server event with a countdown
-- ("🍀 2x LUCK · 2:31"), or how long until the next one. Times come from
-- the server's os.time, compared against workspace:GetServerTimeNow() so
-- a skewed client clock doesn't matter.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)
local EventConfig = require(ReplicatedStorage.Shared.Config.EventConfig)

local State = require(script.Parent.Parent.State)
local Kit = require(script.Parent.Kit)

local EventBanner = {}

local TOP_Y = 84 -- HUD row is y=10, 64px tall
local ACTIVE_WIDTH = 230
local IDLE_WIDTH = 210

local function clock(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	return ("%d:%02d"):format(seconds // 60, seconds % 60)
end

function EventBanner.init(screenGui: ScreenGui)
	local pill = Kit.new("Frame", {
		Name = "EventBanner",
		Size = UDim2.fromOffset(IDLE_WIDTH, 30),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, TOP_Y),
		BackgroundColor3 = UITheme.Colors.Background,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 5, -- under panels (20) and the announcement banner (85)
		Parent = screenGui,
	})
	Kit.corner(pill, 15)
	local stroke = Kit.stroke(pill, UITheme.Colors.Violet, 2, 0.4)
	local gradient = Kit.new("UIGradient", { Enabled = false, Parent = pill })

	local label = Kit.label({
		Size = UDim2.fromScale(1, 1),
		Text = "",
		TextSize = 15,
		Font = Enum.Font.GothamBlack,
		TextStrokeTransparency = 0.6,
		ZIndex = 6,
		Parent = pill,
	})

	local activeId: string? = nil
	local styled = false

	local function applyLook(def: EventConfig.EventDef?)
		if def then
			pill.BackgroundColor3 = Color3.new(1, 1, 1)
			pill.BackgroundTransparency = 0
			gradient.Color = ColorSequence.new(def.colors[1], def.colors[2] or def.colors[1])
			gradient.Enabled = true
			stroke.Color = Color3.new(1, 1, 1)
			stroke.Transparency = 0.2
			label.TextColor3 = Color3.new(1, 1, 1)
			label.TextStrokeTransparency = 0.3
			TweenService:Create(pill, TweenInfo.new(0.25), { Size = UDim2.fromOffset(ACTIVE_WIDTH, 32) }):Play()
		else
			pill.BackgroundColor3 = UITheme.Colors.Background
			pill.BackgroundTransparency = 0.1
			gradient.Enabled = false
			stroke.Color = UITheme.Colors.Violet
			stroke.Transparency = 0.4
			label.TextColor3 = UITheme.Colors.TextSecondary
			label.TextStrokeTransparency = 1
			TweenService:Create(pill, TweenInfo.new(0.25), { Size = UDim2.fromOffset(IDLE_WIDTH, 30) }):Play()
		end
	end

	local function refresh()
		local state = State.get("event")
		if not state then
			return
		end
		pill.Visible = true
		local now = workspace:GetServerTimeNow()
		local def = state.name and EventConfig.byId[state.name]
		if def and state.endsAt then
			label.Text = ("%s %s · %s"):format(def.icon, def.label, clock(state.endsAt - now))
		elseif state.nextAt and state.nextAt > now then
			label.Text = "⏳ Next event in " .. clock(state.nextAt - now)
		else
			label.Text = "⏳ Event starting..."
		end
	end

	State.observe("event", function(state)
		local def = state.name and EventConfig.byId[state.name] or nil
		local id = def and def.id or nil
		if id ~= activeId or not styled then
			activeId = id
			styled = true
			applyLook(def)
			if def then
				Kit.pop(pill, 0.6)
			end
		end
		refresh()
	end)

	-- Slowly spin the gradient while an event is live so it reads as "hot".
	RunService.RenderStepped:Connect(function()
		if gradient.Enabled then
			gradient.Rotation = (os.clock() * 60) % 360
		end
	end)

	task.spawn(function()
		while true do
			task.wait(0.25)
			refresh()
		end
	end)
end

return EventBanner
