-- Lists the 5 grind tasks from TaskConfig with a button each. The
-- cooldown shown here is a client-side approximation for feel only --
-- the server is the real authority and just no-ops an early CompleteTask.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local TaskConfig = require(ReplicatedStorage.Shared.Config.TaskConfig)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

local completeTaskRemote = Net.get("CompleteTask")

local TaskPanel = {}

local TASK_ORDER = { "mewing", "jaw_reps", "skincare", "gym", "sleep_schedule" }

local function addTaskButton(parent: Instance, taskId: string)
	local def = TaskConfig[taskId]

	local button = Instance.new("TextButton")
	button.Name = taskId
	button.Size = UDim2.new(1, 0, 0, 36)
	button.TextSize = 15
	button.Text = ("%s (+%d)"):format(def.name, def.mogScoreReward)
	button.Parent = parent
	UITheme.tag(button, UITheme.Tags.PrimaryButton)

	local cooldownUntil = 0

	-- Ready uses the PrimaryButton tag's color (and its hover highlight);
	-- cooldown overrides it directly, which also disables hover since
	-- Active = false stops the button from entering the Hover/Press state.
	local function refresh()
		local remaining = cooldownUntil - os.clock()
		if remaining > 0 then
			button.Active = false
			button.BackgroundColor3 = UITheme.Colors.BackgroundLight
			button.Text = ("%s (%ds)"):format(def.name, math.ceil(remaining))
		else
			button.Active = true
			button:ResetPropertyToDefault("BackgroundColor3")
			button.Text = ("%s (+%d)"):format(def.name, def.mogScoreReward)
		end
	end

	button.MouseButton1Click:Connect(function()
		if cooldownUntil > os.clock() then
			return
		end

		completeTaskRemote:FireServer(taskId)

		cooldownUntil = os.clock() + def.cooldownSeconds
		refresh()

		task.spawn(function()
			while os.clock() < cooldownUntil do
				refresh()
				task.wait(1)
			end
			refresh()
		end)
	end)
end

function TaskPanel.init(screenGui: ScreenGui)
	local frame = Instance.new("Frame")
	frame.Name = "TaskPanel"
	frame.Size = UDim2.new(0, 220, 0, 254)
	frame.Position = UDim2.new(0, 10, 0, 62)
	frame.Parent = screenGui
	UITheme.tag(frame, UITheme.Tags.Panel)

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 10)
	padding.PaddingLeft = UDim.new(0, 8)
	padding.PaddingRight = UDim.new(0, 8)
	padding.Parent = frame

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, 0, 0, 20)
	title.BackgroundTransparency = 1
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = "Daily Grind"
	title.Parent = frame
	UITheme.tag(title, UITheme.Tags.Title)

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.Parent = frame

	for _, taskId in TASK_ORDER do
		addTaskButton(frame, taskId)
	end
end

return TaskPanel
