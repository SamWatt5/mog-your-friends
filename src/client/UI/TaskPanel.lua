-- Lists the 5 grind tasks from TaskConfig with a button each. The
-- cooldown shown here is a client-side approximation for feel only --
-- the server is the real authority and just no-ops an early CompleteTask.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local TaskConfig = require(ReplicatedStorage.Shared.Config.TaskConfig)

local completeTaskRemote = Net.get("CompleteTask")

local TaskPanel = {}

local TASK_ORDER = { "mewing", "jaw_reps", "skincare", "gym", "sleep_schedule" }

local READY_COLOR = Color3.fromRGB(50, 120, 60)
local COOLDOWN_COLOR = Color3.fromRGB(70, 70, 70)

local function addTaskButton(parent: Instance, taskId: string)
	local def = TaskConfig[taskId]

	local button = Instance.new("TextButton")
	button.Name = taskId
	button.Size = UDim2.new(1, 0, 0, 36)
	button.BackgroundColor3 = READY_COLOR
	button.Font = Enum.Font.Gotham
	button.TextSize = 16
	button.TextColor3 = Color3.fromRGB(255, 255, 255)
	button.Text = ("%s (+%d)"):format(def.name, def.mogScoreReward)
	button.Parent = parent

	local cooldownUntil = 0

	local function refresh()
		local remaining = cooldownUntil - os.clock()
		if remaining > 0 then
			button.Active = false
			button.BackgroundColor3 = COOLDOWN_COLOR
			button.Text = ("%s (%ds)"):format(def.name, math.ceil(remaining))
		else
			button.Active = true
			button.BackgroundColor3 = READY_COLOR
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
	frame.Size = UDim2.new(0, 220, 0, 230)
	frame.Position = UDim2.new(0, 10, 0, 60)
	frame.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	frame.BackgroundTransparency = 0.2
	frame.BorderSizePixel = 0
	frame.Parent = screenGui

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 6)
	padding.PaddingLeft = UDim.new(0, 6)
	padding.PaddingRight = UDim.new(0, 6)
	padding.Parent = frame

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 4)
	layout.Parent = frame

	for _, taskId in TASK_ORDER do
		addTaskButton(frame, taskId)
	end
end

return TaskPanel
