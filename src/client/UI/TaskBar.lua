-- Bottom-center hotbar of grind tasks. Each card shows its cooldown as a
-- draining overlay; completions pop floating +Clout/+Mog numbers from
-- the card (amounts come from the server's TaskCompleted, never guessed).
-- The cooldown here is cosmetic -- the server is the authority.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local TaskConfig = require(ReplicatedStorage.Shared.Config.TaskConfig)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Kit)
local Effects = require(script.Parent.Effects)
local Sound = require(script.Parent.Parent.Sound)

local completeTaskRemote = Net.get("CompleteTask")
local taskCompletedRemote = Net.get("TaskCompleted")

local TaskBar = {}

-- Shortest cooldown first, so the cards read as a ladder.
local TASK_ORDER = { "jaw_reps", "mewing", "skincare", "gym", "sleep_schedule" }
TaskBar.ORDER = TASK_ORDER

local cards: { [string]: TextButton } = {}
local triggers: { [string]: () -> () } = {}

-- Same as clicking the card; used by the world's walk-up task stations.
function TaskBar.trigger(taskId: string)
	local trigger = triggers[taskId]
	if trigger then
		trigger()
	end
end

local function buildCard(parent: Instance, order: number, taskId: string, icon: string)
	local def = TaskConfig[taskId]

	local card = Kit.button({
		Name = taskId,
		Size = UDim2.fromOffset(96, 96),
		LayoutOrder = order,
		Text = "",
		ClipsDescendants = true,
		Parent = parent,
	}, UITheme.Tags.PrimaryButton)
	Kit.stroke(card, UITheme.Colors.Magenta, 2, 0.4)

	Kit.label({
		Size = UDim2.new(1, 0, 0, 44),
		Position = UDim2.fromOffset(0, 8),
		Text = icon,
		TextSize = 34,
		Font = Enum.Font.GothamBold,
		ZIndex = 3,
		Parent = card,
	})
	Kit.label({
		Size = UDim2.new(1, -8, 0, 30),
		Position = UDim2.new(0, 4, 1, -36),
		Text = def.name,
		TextSize = 13,
		TextWrapped = true,
		ZIndex = 3,
		Parent = card,
	})
	-- Dark overlay that drains top-down as the cooldown runs out.
	local overlay = Kit.new("Frame", {
		Name = "Cooldown",
		Size = UDim2.fromScale(1, 0),
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		ZIndex = 4,
		Parent = card,
	})
	local timer = Kit.label({
		Size = UDim2.fromScale(1, 1),
		Text = "",
		TextSize = 26,
		Font = Enum.Font.GothamBlack,
		ZIndex = 5,
		Parent = card,
	})

	local readyAt = 0

	local function activate()
		if os.clock() < readyAt then
			Sound.play("error")
			return
		end
		Sound.play("click")
		Kit.pop(card, 0.85)
		completeTaskRemote:FireServer(taskId)

		readyAt = os.clock() + def.cooldownSeconds
		overlay.Size = UDim2.fromScale(1, 1)
		TweenService:Create(overlay, TweenInfo.new(def.cooldownSeconds, Enum.EasingStyle.Linear), {
			Size = UDim2.fromScale(1, 0),
		}):Play()
		task.spawn(function()
			while os.clock() < readyAt do
				timer.Text = tostring(math.ceil(readyAt - os.clock()))
				task.wait(0.2)
			end
			timer.Text = ""
			Kit.pop(card, 1.12)
		end)
	end

	card.Activated:Connect(activate)
	triggers[taskId] = activate
	cards[taskId] = card
end

function TaskBar.init(screenGui: ScreenGui)
	local bar = Kit.new("Frame", {
		Name = "TaskBar",
		Size = UDim2.fromOffset(5 * 96 + 4 * 10 + 24, 120),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -14),
		Parent = screenGui,
	}, UITheme.Tags.Panel)
	Kit.padding(bar, 12)
	local layout = Kit.list(bar, 10, true)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center

	for order, taskId in TASK_ORDER do
		buildCard(bar, order, taskId, TaskConfig[taskId].icon)
	end

	taskCompletedRemote.OnClientEvent:Connect(function(taskId: string, mogGain: number, cloutGain: number)
		local card = cards[taskId]
		if card then
			Sound.play("coin")
			Effects.rewardBurst(card, cloutGain, mogGain)
		end
	end)
end

return TaskBar
