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
local Art = require(script.Parent.Art)

local EventBanner = {}

local TOP_Y = 86 -- HUD row is y=10, 70px tall
local ACTIVE_WIDTH = 250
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
	Kit.corner(pill, 16)
	local stroke = Kit.stroke(pill, UITheme.Colors.Outline, 3, 0)
	local gradient = Kit.new("UIGradient", { Enabled = false, Parent = pill })

	local label = Kit.label({
		Size = UDim2.fromScale(1, 1),
		Text = "",
		TextSize = 16,
		Font = UITheme.Fonts.Display,
		ZIndex = 6,
		Parent = pill,
	})
	Kit.textStroke(label, 2)
	-- Sticker icon hanging off the pill's left end; hidden (emoji stays in
	-- the text instead) when there's no art for the current icon.
	local icon = Kit.new("ImageLabel", {
		Name = "Icon",
		Size = UDim2.fromOffset(38, 38),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 6, 0.5, 0),
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		Visible = false,
		ZIndex = 7,
		Parent = pill,
	})

	-- "<emoji> text": the emoji goes on the sticker when it has art.
	local function show(emoji: string, text: string)
		local art = Art.emoji(emoji)
		icon.Visible = art ~= nil
		icon.Image = art or ""
		label.Text = if art then text else emoji .. " " .. text
	end

	local activeId: string? = nil
	local styled = false

	local function applyLook(def: EventConfig.EventDef?)
		if def then
			pill.BackgroundColor3 = Color3.new(1, 1, 1)
			pill.BackgroundTransparency = 0
			gradient.Color = ColorSequence.new(def.colors[1], def.colors[2] or def.colors[1])
			gradient.Enabled = true
			stroke.Color = UITheme.Colors.Outline
			stroke.Transparency = 0
			label.TextColor3 = Color3.new(1, 1, 1)
			TweenService:Create(pill, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Size = UDim2.fromOffset(ACTIVE_WIDTH, 34) }):Play()
		else
			pill.BackgroundColor3 = UITheme.Colors.Background
			pill.BackgroundTransparency = 0.1
			gradient.Enabled = false
			stroke.Color = UITheme.Colors.Outline
			stroke.Transparency = 0.1
			label.TextColor3 = UITheme.Colors.TextSecondary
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
			show(def.icon, ("%s · %s"):format(def.label, clock(state.endsAt - now)))
		elseif state.nextAt and state.nextAt > now then
			show("⏳", "Next event in " .. clock(state.nextAt - now))
		else
			show("⏳", "Event starting...")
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
