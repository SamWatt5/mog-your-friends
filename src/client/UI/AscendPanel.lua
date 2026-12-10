-- Ascend (rebirth): reset Mog Score and Clout for a permanent income
-- multiplier and an extra Aura slot. Auras and the Index are kept, so it
-- never feels like losing what you collected.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Format)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

local State = require(script.Parent.Parent.State)
local Kit = require(script.Parent.Kit)
local Panels = require(script.Parent.Panels)

local ascendRemote = Net.get("Ascend")
local requestAscendInfoRemote = Net.get("RequestAscendInfo")

local AscendPanel = {}
AscendPanel.NAME = "Ascend"

local readyListeners: { (boolean) -> () } = {}

function AscendPanel.onReadyChanged(callback: (boolean) -> ())
	table.insert(readyListeners, callback)
end

function AscendPanel.init(_screenGui: ScreenGui)
	local _, content = Panels.create(AscendPanel.NAME, "Ascend", Vector2.new(460, 420), function()
		requestAscendInfoRemote:FireServer()
	end)

	local countLabel = Kit.label({
		Size = UDim2.new(1, 0, 0, 30),
		Text = "",
		TextSize = 28,
		Font = UITheme.Fonts.Display,
		TextColor3 = UITheme.Colors.Gold,
		Parent = content,
	})

	local function compareRow(y: number, title: string): TextLabel
		local row = Kit.new("Frame", { Size = UDim2.new(1, 0, 0, 52), Position = UDim2.fromOffset(0, y), Parent = content }, UITheme.Tags.Card)
		Kit.label({ Size = UDim2.new(0.45, 0, 1, 0), Position = UDim2.fromOffset(14, 0), Text = title, TextSize = 17, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = UITheme.Colors.TextSecondary, Parent = row })
		return Kit.label({ Size = UDim2.new(0.55, -14, 1, 0), Position = UDim2.fromScale(0.45, 0), Text = "", TextSize = 22, Font = UITheme.Fonts.Display, TextXAlignment = Enum.TextXAlignment.Right, Parent = row })
	end

	local multiplierLabel = compareRow(40, "Income multiplier")
	local slotsLabel = compareRow(100, "Aura slots")

	Kit.label({
		Size = UDim2.new(1, 0, 0, 40),
		Position = UDim2.fromOffset(0, 160),
		Text = "Resets your Mog Score and Clout.\nYou KEEP every Aura and your Index.",
		TextSize = 13,
		TextColor3 = UITheme.Colors.TextSecondary,
		Parent = content,
	})

	local _, setProgress = Kit.progressBar({ Size = UDim2.new(1, 0, 0, 20), Position = UDim2.fromOffset(0, 210), Parent = content }, UITheme.Colors.Gold)
	local progressLabel = Kit.label({
		Size = UDim2.new(1, 0, 0, 22),
		Position = UDim2.fromOffset(0, 234),
		Text = "",
		TextSize = 16,
		Parent = content,
	})

	local confirming = false
	local ascendButton
	ascendButton = Kit.button({
		Size = UDim2.new(1, 0, 0, 52),
		Position = UDim2.new(0, 0, 1, -56),
		Text = "ASCEND",
		TextSize = 28,
		Font = UITheme.Fonts.Display,
		Parent = content,
	}, nil, function()
		if not ascendButton.Active then
			return
		end
		if not confirming then
			confirming = true
			ascendButton.Text = "Tap again to confirm"
			task.delay(3, function()
				confirming = false
				ascendButton.Text = "ASCEND"
			end)
			return
		end
		confirming = false
		ascendButton.Text = "ASCEND"
		ascendRemote:FireServer()
		Panels.close(AscendPanel.NAME)
	end)

	local lastReady = nil
	local function refresh()
		local info = State.get("ascend")
		local mog = State.get("mogScore") or 0
		if not info then
			return
		end
		countLabel.Text = ("Ascension %d"):format(info.ascensions)
		multiplierLabel.Text = ("x%.2f  →  x%.2f"):format(info.currentMultiplier, info.nextMultiplier)
		slotsLabel.Text = ("%d  →  %d"):format(info.currentSlots, info.nextSlots)
		setProgress(mog / info.requirement)
		progressLabel.Text = ("%s / %s Mog"):format(Format.abbreviate(math.floor(mog)), Format.abbreviate(info.requirement))

		local ready = mog >= info.requirement
		ascendButton.Active = ready
		ascendButton.BackgroundTransparency = ready and 0 or 0.6
		if ready ~= lastReady then
			lastReady = ready
			for _, callback in readyListeners do
				callback(ready)
			end
		end
	end

	State.observe("ascend", refresh)
	State.observe("mogScore", refresh)
end

return AscendPanel
