-- Daily quests: three goals that reset every UTC day plus area quests
-- for the player's unlocked areas (shown with the area's icon and name),
-- each with a Clout or capsule reward. The menu button shows a "!" badge while any quest is
-- finished but unclaimed (see onClaimableChanged).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Format)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local ZoneConfig = require(ReplicatedStorage.Shared.Config.ZoneConfig)

local State = require(script.Parent.Parent.State)
local Kit = require(script.Parent.Kit)
local Art = require(script.Parent.Art)
local Panels = require(script.Parent.Panels)
local Sound = require(script.Parent.Parent.Sound)

local claimQuestRemote = Net.get("ClaimQuest")
local requestQuestsRemote = Net.get("RequestQuests")

local QuestPanel = {}
QuestPanel.NAME = "Quests"

local KIND_ICONS = {
	task = "💪",
	capsule = "💊",
	epicHatch = "✨",
	clout = "💰",
	battleWin = "⚔️",
	zoneMog = "🔥",
	visit = "✨",
}
local GRADE_ICONS = {
	Perfect = "🎯",
}

local function kindIcon(quest): string
	return (quest.grade and GRADE_ICONS[quest.grade]) or KIND_ICONS[quest.kind] or "📜"
end

local claimableListeners: { (boolean) -> () } = {}
local lastClaimable: boolean? = nil

-- Also calls back right away if the state is already known, so it doesn't
-- matter whether this is hooked up before or after the first QuestsState.
function QuestPanel.onClaimableChanged(callback: (boolean) -> ())
	table.insert(claimableListeners, callback)
	if lastClaimable ~= nil then
		task.spawn(callback, lastClaimable)
	end
end

type Card = {
	frame: Frame,
	icon: TextLabel,
	kindBadge: TextLabel,
	title: TextLabel,
	reward: TextLabel,
	progressText: TextLabel,
	setProgress: (number) -> (),
	button: TextButton,
	stroke: UIStroke,
	questIndex: number?,
	claimable: boolean,
}

function QuestPanel.init(_screenGui: ScreenGui)
	local _, content = Panels.create(QuestPanel.NAME, "Daily Quests", Vector2.new(560, 460), function()
		requestQuestsRemote:FireServer()
	end)

	local resetLabel = Kit.label({
		Size = UDim2.new(1, 0, 0, 22),
		Text = "",
		TextSize = 17,
		Font = UITheme.Fonts.Display,
		TextColor3 = UITheme.Colors.Gold,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = content,
	})

	-- Scrolls: 3 daily + up to 2 area quests don't fit on small screens.
	local list = Kit.scroll({
		Size = UDim2.new(1, 0, 1, -30),
		Position = UDim2.fromOffset(0, 30),
		Parent = content,
	})
	Kit.list(list, 8)

	local emptyLabel = Kit.label({
		Size = UDim2.new(1, 0, 0, 40),
		Text = "Loading quests...",
		TextSize = 15,
		TextColor3 = UITheme.Colors.TextSecondary,
		Visible = false,
		Parent = list,
	})

	local cards: { Card } = {}

	local function makeCard(position: number): Card
		local frame = Kit.new("Frame", {
			Size = UDim2.new(1, -10, 0, 96), -- -10: room for the scroll bar
			LayoutOrder = position,
			Parent = list,
		}, UITheme.Tags.Card)
		frame:SetAttribute("KeepStroke", true) -- gold outline = ready to claim
		local stroke = Kit.stroke(frame, UITheme.Colors.Violet, 1.5, 0.6)

		local icon = Kit.label({
			Size = UDim2.fromOffset(50, 50),
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 8, 0.5, 0),
			Text = "📜",
			TextSize = 34,
			Parent = frame,
		})
		Art.setEmoji(icon, "📜")
		-- Area quests: the area is the big icon, the quest kind a corner badge.
		local kindBadge = Kit.label({
			Size = UDim2.fromOffset(26, 26),
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, 6, 1, 6),
			Text = "",
			TextSize = 18,
			Visible = false,
			ZIndex = icon.ZIndex + 3,
			Parent = icon,
		})
		local title = Kit.label({
			Size = UDim2.new(1, -210, 0, 24),
			Position = UDim2.fromOffset(66, 10),
			Text = "",
			TextSize = 19,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Parent = frame,
		})
		local reward = Kit.label({
			Size = UDim2.new(1, -210, 0, 18),
			Position = UDim2.fromOffset(66, 36),
			Text = "",
			TextSize = 13,
			RichText = true,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextColor3 = UITheme.Colors.Gold,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = frame,
		})
		local bar, setProgress = Kit.progressBar({
			Size = UDim2.new(1, -210, 0, 20),
			Position = UDim2.fromOffset(66, 62),
			Parent = frame,
		}, UITheme.Colors.Magenta)
		local progressText = Kit.label({
			Size = UDim2.fromScale(1, 1),
			Text = "",
			TextSize = 13,
			ZIndex = bar.ZIndex + 2,
			Parent = bar,
		})

		local card: Card
		local button = Kit.button({
			Size = UDim2.fromOffset(126, 48),
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0),
			Text = "",
			TextSize = 19,
			Parent = frame,
		}, UITheme.Tags.PrimaryButton, function()
			if card.claimable and card.questIndex then
				card.claimable = false -- no double-fire while the server answers
				claimQuestRemote:FireServer(card.questIndex)
				Sound.play("reward")
			end
		end)

		card = {
			frame = frame,
			icon = icon,
			kindBadge = kindBadge,
			title = title,
			reward = reward,
			progressText = progressText,
			setProgress = setProgress,
			button = button,
			stroke = stroke,
			questIndex = nil,
			claimable = false,
		}
		return card
	end

	local function updateCard(card: Card, quest)
		local done = quest.progress >= quest.target
		local claimable = done and not quest.claimed
		card.frame.Visible = true
		card.questIndex = quest.index
		card.claimable = claimable
		local zone = ZoneConfig.get(quest.zone)
		card.title.Text = quest.text
		if zone then
			Art.setEmoji(card.icon, zone.icon)
			Art.setEmoji(card.kindBadge, kindIcon(quest))
			card.kindBadge.Visible = true
			card.reward.Text = ('<font color="#%s"><b>%s %s</b></font>  •  Reward: %s'):format(
				zone.accent:ToHex(),
				zone.icon,
				string.upper(zone.name),
				quest.rewardText
			)
		else
			Art.setEmoji(card.icon, kindIcon(quest))
			card.kindBadge.Visible = false
			card.reward.Text = "Reward: " .. quest.rewardText
		end
		card.progressText.Text = ("%s / %s"):format(Format.abbreviate(quest.progress), Format.abbreviate(quest.target))
		card.setProgress(quest.target > 0 and quest.progress / quest.target or 1)

		-- Art: green when claimable, violet otherwise (dimmed once claimed).
		Kit.setVariant(card.button, if claimable then UITheme.Tags.PrimaryButton else UITheme.Tags.ToggleButton)
		if quest.claimed then
			card.button.Text = "Claimed ✔"
			card.button.BackgroundColor3 = UITheme.Colors.BackgroundLight
			card.button.BackgroundTransparency = 0.5
			card.button.TextColor3 = UITheme.Colors.TextSecondary
			card.stroke.Color = UITheme.Colors.Violet
			card.stroke.Transparency = 0.8
			card.stroke.Thickness = 1.5
			card.frame.BackgroundTransparency = 0.5
		elseif claimable then
			card.button.Text = "CLAIM!"
			card.button.BackgroundColor3 = UITheme.Colors.Success
			card.button.BackgroundTransparency = 0
			card.button.TextColor3 = UITheme.Colors.TextPrimary
			card.stroke.Color = UITheme.Colors.Gold
			card.stroke.Transparency = 0
			card.stroke.Thickness = 3
			card.frame.BackgroundTransparency = 0.1
		else
			card.button.Text = "In progress"
			card.button.BackgroundColor3 = UITheme.Colors.BackgroundLight
			card.button.BackgroundTransparency = 0
			card.button.TextColor3 = UITheme.Colors.TextSecondary
			card.stroke.Color = UITheme.Colors.Violet
			card.stroke.Transparency = 0.6
			card.stroke.Thickness = 1.5
			card.frame.BackgroundTransparency = 0.1
		end
	end

	local resetRequested = false

	local function refresh()
		local state = State.get("quests")
		if not state then
			emptyLabel.Visible = true
			return
		end
		local quests = state.quests or {}
		emptyLabel.Visible = #quests == 0
		emptyLabel.Text = "No quests today. Check back soon!"

		local anyClaimable = false
		for position, quest in quests do
			local card = cards[position]
			if not card then
				card = makeCard(position)
				cards[position] = card
			end
			updateCard(card, quest)
			anyClaimable = anyClaimable or (quest.progress >= quest.target and not quest.claimed)
		end
		for position = #quests + 1, #cards do
			cards[position].frame.Visible = false
		end

		if anyClaimable ~= lastClaimable then
			lastClaimable = anyClaimable
			for _, callback in claimableListeners do
				callback(anyClaimable)
			end
		end
	end

	local function tickReset()
		local state = State.get("quests")
		if not state then
			resetLabel.Text = ""
			return
		end
		local remaining = state.secondsUntilReset - (os.clock() - state.receivedAt)
		resetLabel.Text = "NEW QUESTS IN " .. string.upper(Format.duration(remaining))
		-- Day rolled over while playing: ask for the new set once.
		if remaining <= 0 and not resetRequested then
			resetRequested = true
			requestQuestsRemote:FireServer()
		elseif remaining > 0 then
			resetRequested = false
		end
	end

	State.observe("quests", function()
		refresh()
		tickReset()
	end)
	task.spawn(function()
		while true do
			task.wait(1)
			tickReset()
		end
	end)
end

return QuestPanel
