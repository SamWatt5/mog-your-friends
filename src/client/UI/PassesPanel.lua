-- "Passes" panel: gamepass cards with Buy buttons (the server prompts the
-- purchase; passes without an id yet say "Coming soon"), an Auto-Grind
-- on/off toggle once owned, and the [VIP] chat tag (TextChatService
-- OnIncomingMessage, reads the server-set "Pass_VIP" player attribute).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")

local Net = require(ReplicatedStorage.Shared.Net)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local GamepassConfig = require(ReplicatedStorage.Shared.Config.GamepassConfig)

local Kit = require(script.Parent.Kit)
local Art = require(script.Parent.Art)
local Panels = require(script.Parent.Panels)

local requestRemote = Net.get("RequestPasses")
local stateRemote = Net.get("PassesState")
local promptRemote = Net.get("PromptPass")
local autoGrindRemote = Net.get("SetAutoGrind")

local PassesPanel = {}
PassesPanel.NAME = "Passes"

local function installChatTag()
	if TextChatService.ChatVersion ~= Enum.ChatVersion.TextChatService then
		return
	end
	TextChatService.OnIncomingMessage = function(message: TextChatMessage)
		local properties = Instance.new("TextChatMessageProperties")
		local source = message.TextSource
		local player = source and Players:GetPlayerByUserId(source.UserId)
		if player and player:GetAttribute("Pass_VIP") == true then
			properties.PrefixText = "<font color=\"#FF4DE1\">[VIP]</font> " .. message.PrefixText
		end
		return properties
	end
end

function PassesPanel.init(_screenGui: ScreenGui)
	-- VIP chat tag lives in client/Social/ChatTags.lua (OnIncomingMessage is a single slot).
	local _ = installChatTag

	local _, content = Panels.create(PassesPanel.NAME, "Gamepasses", Vector2.new(620, 470), function()
		requestRemote:FireServer()
	end)

	local list = Kit.scroll({
		Size = UDim2.fromScale(1, 1),
		ZIndex = 21,
		Parent = content,
	})
	Kit.list(list, 8)
	Kit.new("UIPadding", {
		PaddingTop = UDim.new(0, 4),
		PaddingLeft = UDim.new(0, 4),
		PaddingRight = UDim.new(0, 10),
		Parent = list,
	})

	local rows: { [string]: { buy: TextButton, toggle: TextButton? } } = {}
	local state = { owned = {}, prices = {}, autoGrind = true }

	local function refresh()
		for _, pass in GamepassConfig.list do
			local row = rows[pass.key]
			local owned = state.owned[pass.key] == true
			local text, variant
			if owned then
				text, variant = "Owned ✔", UITheme.Tags.ToggleButton
			elseif pass.id == 0 then
				text, variant = "Soon", UITheme.Tags.ToggleButton
			else
				local price = state.prices[pass.key]
				text, variant = if price then ("R$ %d"):format(price) else "Buy", UITheme.Tags.PrimaryButton
			end
			row.buy.Text = text
			if row.buy:GetAttribute("Variant") ~= variant then
				row.buy:SetAttribute("Variant", variant)
				Kit.setVariant(row.buy, variant)
			end
			if row.toggle then
				row.toggle.Visible = owned
				row.toggle.Text = if state.autoGrind then "Auto: ON" else "Auto: OFF"
				local toggleVariant = if state.autoGrind then UITheme.Tags.PrimaryButton else UITheme.Tags.DangerButton
				if row.toggle:GetAttribute("Variant") ~= toggleVariant then
					row.toggle:SetAttribute("Variant", toggleVariant)
					Kit.setVariant(row.toggle, toggleVariant)
				end
			end
		end
	end

	for order, pass in GamepassConfig.list do
		local card = Kit.new("Frame", {
			Size = UDim2.new(1, 0, 0, 82),
			LayoutOrder = order,
			BackgroundColor3 = UITheme.Colors.Card,
			ZIndex = 22,
			Parent = list,
		}, UITheme.Tags.Card)
		local icon = Kit.label({
			Size = UDim2.fromOffset(64, 64),
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 10, 0.5, 0),
			Text = pass.icon,
			TextSize = 44,
			ZIndex = 23,
			Parent = card,
		})
		Kit.textStroke(icon, 2)
		Art.setEmoji(icon, pass.icon)
		local name = Kit.label({
			Size = UDim2.new(1, -230, 0, 28),
			Position = UDim2.fromOffset(82, 8),
			Text = pass.name,
			TextSize = 22,
			TextColor3 = pass.color,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 23,
			Parent = card,
		})
		Kit.textStroke(name, 2)
		local desc = Kit.label({
			Size = UDim2.new(1, -230, 0, 40),
			Position = UDim2.fromOffset(82, 36),
			Text = pass.description,
			TextSize = 13,
			TextWrapped = true,
			TextColor3 = UITheme.Colors.TextSecondary,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			ZIndex = 23,
			Parent = card,
		})
		Kit.textStroke(desc, 1)
		local buy = Kit.button({
			Size = UDim2.fromOffset(130, 46),
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -10, 0.5, 0),
			Text = "Buy",
			TextSize = 20,
			ZIndex = 23,
			Parent = card,
		}, UITheme.Tags.PrimaryButton, function()
			if state.owned[pass.key] then
				return
			end
			promptRemote:FireServer(pass.key)
		end)
		local toggle: TextButton? = nil
		if pass.key == "AutoGrind" then
			-- Sits where the Buy button is once the pass is owned.
			toggle = Kit.button({
				Size = UDim2.fromOffset(130, 46),
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -10, 0.5, 0),
				Text = "Auto: ON",
				TextSize = 18,
				Visible = false,
				ZIndex = 24,
				Parent = card,
			}, UITheme.Tags.PrimaryButton, function()
				state.autoGrind = not state.autoGrind
				autoGrindRemote:FireServer(state.autoGrind)
				refresh()
			end)
		end
		rows[pass.key] = { buy = buy, toggle = toggle }
	end

	-- When the toggle shows, hide the Owned button under it.
	local function syncToggleCover()
		local row = rows.AutoGrind
		if row and row.toggle then
			row.buy.Visible = not row.toggle.Visible
		end
	end

	stateRemote.OnClientEvent:Connect(function(newState)
		if type(newState) == "table" then
			state.owned = newState.owned or {}
			state.prices = newState.prices or {}
			state.autoGrind = newState.autoGrind ~= false
			refresh()
			syncToggleCover()
		end
	end)
	requestRemote:FireServer()
	refresh()
	syncToggleCover()
end

return PassesPanel
