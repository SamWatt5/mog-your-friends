-- "Codes" panel: type a code, hit Redeem. The server validates everything
-- (CodeService); this only shows the result.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

local Kit = require(script.Parent.Kit)
local Panels = require(script.Parent.Panels)
local Effects = require(script.Parent.Effects)
local Sound = require(script.Parent.Parent.Sound)

local redeemRemote = Net.get("RedeemCode")
local resultRemote = Net.get("CodeResult")

local CodesPanel = {}
CodesPanel.NAME = "Codes"

function CodesPanel.init(_screenGui: ScreenGui)
	local box: TextBox
	local _, content = Panels.create(CodesPanel.NAME, "Codes", Vector2.new(480, 300), function()
		task.defer(function()
			if box then
				box:CaptureFocus()
			end
		end)
	end)

	local hint = Kit.label({
		Size = UDim2.new(1, 0, 0, 44),
		Position = UDim2.fromOffset(0, 4),
		Text = "🎟️ Drop a code for free Clout, capsules and spins!\nNew codes drop at like milestones!",
		TextSize = 16,
		TextWrapped = true,
		TextColor3 = UITheme.Colors.TextSecondary,
		Parent = content,
	})
	Kit.textStroke(hint, 1.5)

	local field = Kit.new("Frame", {
		Size = UDim2.new(1, -20, 0, 56),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 60),
		BackgroundColor3 = UITheme.Colors.BackgroundLight,
		Parent = content,
	}, UITheme.Tags.Card)

	box = Kit.new("TextBox", {
		Name = "CodeBox",
		Size = UDim2.new(1, -24, 1, -12),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 1,
		Text = "",
		PlaceholderText = "Enter code...",
		PlaceholderColor3 = UITheme.Colors.TextSecondary,
		TextColor3 = UITheme.Colors.TextPrimary,
		TextSize = 26,
		Font = UITheme.Fonts.Display,
		ClearTextOnFocus = false,
		ZIndex = 3,
		Parent = field,
	})

	local result = Kit.label({
		Size = UDim2.new(1, 0, 0, 26),
		Position = UDim2.fromOffset(0, 124),
		Text = "",
		TextSize = 18,
		TextWrapped = true,
		Parent = content,
	})
	Kit.textStroke(result, 2)

	local waiting = false
	local redeemButton: TextButton
	local function submit()
		local text = box.Text
		if waiting or string.gsub(text, "%s", "") == "" then
			return
		end
		waiting = true
		redeemButton.Text = "..."
		redeemRemote:FireServer(text)
		-- Unlock even if the reply never comes.
		task.delay(4, function()
			if waiting then
				waiting = false
				redeemButton.Text = "Redeem"
			end
		end)
	end

	redeemButton = Kit.button({
		Size = UDim2.fromOffset(240, 54),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -4),
		Text = "Redeem",
		TextSize = 24,
		Parent = content,
	}, UITheme.Tags.PrimaryButton, submit)

	box.FocusLost:Connect(function(enterPressed)
		if enterPressed then
			submit()
		end
	end)

	resultRemote.OnClientEvent:Connect(function(ok: boolean, message: string)
		waiting = false
		redeemButton.Text = "Redeem"
		result.Text = message
		result.TextColor3 = if ok then UITheme.Colors.Success else UITheme.Colors.Danger
		Kit.pop(result, 0.6)
		if ok then
			box.Text = ""
			Sound.play("reward")
			Effects.toast(message, "success")
		else
			Sound.play("error")
			-- Shake the field.
			task.spawn(function()
				for i = 1, 4 do
					field.Position = UDim2.new(0.5, if i % 2 == 0 then -8 else 8, 0, 60)
					task.wait(0.04)
				end
				field.Position = UDim2.new(0.5, 0, 0, 60)
			end)
		end
	end)
end

return CodesPanel
