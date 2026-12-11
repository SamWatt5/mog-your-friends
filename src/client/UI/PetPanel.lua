-- Mog Minions (pets) panel, NAME "Pets". Two tabs:
--   Hatch    one card per egg with its exact per-pet % odds (shown before
--            every purchase; the server rolls PetConfig.odds, the same
--            numbers) and Hatch x1 / x3 buttons.
--   My Pets  equipped slots (click to unequip), total boosts, Equip Best,
--            Sell Dupes, and a grid of owned pets grouped by species with
--            live 3D icons and Equip / Sell buttons.
-- Also owns the hatch reveal: the 3D egg cutscene (EggCutscene: voxel eggs
-- drop, wobble, crack open, the pet pops out) when the character is loaded,
-- else the 2D egg-shake -> burst; then the pet cards. Lives in its own
-- ScreenGui ("PetHatchUI") because the 3D cutscene hides MogUI meanwhile.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local Format = require(ReplicatedStorage.Shared.Format)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local PetConfig = require(ReplicatedStorage.Shared.Config.PetConfig)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)

local Kit = require(script.Parent.Kit)
local Art = require(script.Parent.Art)
local Panels = require(script.Parent.Panels)
local Sound = require(script.Parent.Parent.Sound)
local PetViewport = require(script.Parent.Parent.Pets.PetViewport)
local EggCutscene = require(script.Parent.EggCutscene)

local hatchRemote = Net.get("HatchPet")
local hatchedRemote = Net.get("PetHatched")
local updatedRemote = Net.get("PetsUpdated")
local equipRemote = Net.get("EquipPet")
local sellRemote = Net.get("SellPet")
local requestRemote = Net.get("RequestPets")

local PetPanel = {}
PetPanel.NAME = "Pets"

local latest = nil -- last PetsUpdated state
local changedCallbacks: { (any) -> () } = {}

local function rarityColor(rarity: string): Color3
	local info = RarityConfig[rarity]
	return if info then info.color else UITheme.Colors.TextPrimary
end

local function rarityIndex(rarity: string): number
	return table.find(RarityConfig.order, rarity) or 1
end

local function percentText(percent: number): string
	if percent >= 10 then
		return ("%.1f%%"):format(percent)
	elseif percent >= 1 then
		return ("%.2f%%"):format(percent)
	end
	return ("%.2f%%"):format(percent)
end

local function boostText(def): string
	return ("+%d%% tasks · +%d%% $"):format(math.floor((def.taskBoost - 1) * 100 + 0.5), math.floor((def.cloutBoost - 1) * 100 + 0.5))
end

-- Fires with the latest state whenever the server sends one (e.g. for a
-- Menu badge or HUD).
function PetPanel.onChanged(callback: (any) -> ())
	table.insert(changedCallbacks, callback)
	if latest then
		task.spawn(callback, latest)
	end
end

function PetPanel.getState()
	return latest
end

--------------------------------------------------------------------------
-- Hatch animation
--------------------------------------------------------------------------

local overlay: Frame
local eggLabel: TextLabel
local glow: Frame
local cardRow: Frame
local hint: TextLabel
local sceneLayer: Frame
local queue = {}
local playing = false
local phase = "idle" -- "charging" | "burst" | "revealed" | "idle"
local skipRequested = false
local closeCurrent: (() -> ())? = nil

local function skippableWait(seconds: number)
	local elapsed = 0
	while elapsed < seconds and not skipRequested do
		elapsed += task.wait()
	end
end

local function buildRevealCard(result, index: number)
	local def = PetConfig.get(result.petId)
	if not def then
		return
	end
	local color = rarityColor(def.rarity)
	local card = Kit.new("Frame", {
		Size = UDim2.fromOffset(190, 250),
		LayoutOrder = index,
		BackgroundColor3 = color,
		ZIndex = 122,
		Parent = cardRow,
	})
	Kit.corner(card, 20)
	Kit.stroke(card, UITheme.Colors.Outline, 5)
	local body = Kit.new("Frame", {
		Size = UDim2.new(1, -10, 1, -10),
		Position = UDim2.fromOffset(5, 5),
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = 122,
		Parent = card,
	})
	Kit.corner(body, 16)
	Kit.new("UIGradient", {
		Color = ColorSequence.new(color:Lerp(Color3.new(1, 1, 1), 0.2), UITheme.Colors.Background),
		Rotation = 90,
		Parent = body,
	})
	PetViewport.new(def.id, {
		Size = UDim2.fromOffset(150, 128),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 6),
		ZIndex = 123,
		Parent = body,
	}, true)
	local nameLabel = Kit.label({
		Size = UDim2.new(1, -12, 0, 30),
		Position = UDim2.fromOffset(6, 134),
		Text = def.name,
		TextSize = 20,
		TextWrapped = true,
		ZIndex = 124,
		Parent = body,
	})
	Kit.textStroke(nameLabel, 2.5)
	local boost = Kit.label({
		Size = UDim2.new(1, -8, 0, 20),
		Position = UDim2.fromOffset(4, 164),
		Text = boostText(def),
		TextSize = 14,
		TextColor3 = UITheme.Colors.Gold,
		ZIndex = 124,
		Parent = body,
	})
	Kit.textStroke(boost, 2)
	local banner = Kit.label({
		Size = UDim2.new(1, 8, 0, 30),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -10),
		BackgroundTransparency = 0,
		BackgroundColor3 = color,
		Text = string.upper(def.rarity),
		TextSize = 17,
		TextColor3 = Color3.new(1, 1, 1),
		ZIndex = 125,
		Parent = body,
	})
	Kit.corner(banner, 10)
	Kit.stroke(banner, UITheme.Colors.Outline, 3)

	local tags = {}
	if result.isNew then
		table.insert(tags, "NEW!")
	end
	if result.equipped then
		table.insert(tags, "EQUIPPED")
	end
	if #tags > 0 then
		local tag = Kit.label({
			Size = UDim2.fromOffset(120, 26),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0, 2),
			BackgroundTransparency = 0,
			BackgroundColor3 = UITheme.Colors.Success,
			Text = table.concat(tags, " · "),
			TextSize = 14,
			ZIndex = 126,
			Parent = card,
		})
		Kit.corner(tag, 13)
		Kit.stroke(tag, UITheme.Colors.Outline, 2.5)
	end
	card.Rotation = if index % 2 == 0 then 8 else -8
	TweenService:Create(card, TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Rotation = 0 }):Play()
	Kit.pop(card, 0.3)
end

-- The 2D fallback: emoji egg shakes, glow bursts.
local function play2D(egg, best: number)
	Art.setEmoji(eggLabel, if egg then "🥚" else "🎁")
	eggLabel.Visible = true
	eggLabel.Rotation = 0
	eggLabel.Size = UDim2.fromOffset(170, 170)
	glow.BackgroundColor3 = if egg then egg.color else UITheme.Colors.Violet
	glow.Size = UDim2.fromOffset(220, 220)
	glow.BackgroundTransparency = 0.5
	glow.Visible = true
	hint.Text = if egg then egg.name else "A pet appears!"

	-- Wobble harder (and longer) for better pulls.
	local shakes = 5 + math.max(0, best - 2) * 2
	Sound.play("shake")
	for i = 1, shakes do
		local angle = (if i % 2 == 0 then 1 else -1) * (6 + i * 2.5)
		TweenService:Create(eggLabel, TweenInfo.new(0.08), { Rotation = angle }):Play()
		skippableWait(0.09 + i * 0.012)
	end
	glow.BackgroundColor3 = rarityColor(RarityConfig.order[best])
	TweenService:Create(glow, TweenInfo.new(0.22), { Size = UDim2.fromOffset(900, 900), BackgroundTransparency = 1 }):Play()
	TweenService:Create(eggLabel, TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.In), {
		Size = UDim2.fromOffset(300, 300),
		Rotation = 0,
	}):Play()
	task.wait(0.2)
	eggLabel.Visible = false
	glow.Visible = false
	Sound.play(if best >= 4 then "legendary" else "reward")
end

local function play(eggId: string, results)
	playing = true
	phase = "charging"
	skipRequested = false
	local egg = PetConfig.getEgg(eggId)
	local best = 1
	for _, result in results do
		local def = PetConfig.get(result.petId)
		if def then
			best = math.max(best, rarityIndex(def.rarity))
		end
	end

	Kit.clear(cardRow)
	overlay.Visible = true
	overlay.BackgroundTransparency = 1
	eggLabel.Visible = false
	glow.Visible = false
	hint.Text = ""

	-- 3D cutscene first; nil means "can't here" -> 2D egg.
	local session = nil
	local okStart, started = pcall(EggCutscene.start, eggId, results, {
		layer = sceneLayer,
		isSkipping = function()
			return skipRequested
		end,
		setHint = function(text)
			hint.Text = text
		end,
		quick = #queue > 0,
	})
	if not okStart then
		warn("[PetPanel] egg cutscene failed to start:", started)
	end
	if okStart and started then
		session = started
		session:run() -- yields through drop -> charge -> hatch
		phase = "burst"
		-- Dim the scene a little so the cards read; the pets keep spinning behind.
		TweenService:Create(overlay, TweenInfo.new(0.3), { BackgroundTransparency = 0.5 }):Play()
	else
		TweenService:Create(overlay, TweenInfo.new(0.2), { BackgroundTransparency = 0.25 }):Play()
		play2D(egg, best)
	end

	phase = "burst"
	for index, result in results do
		buildRevealCard(result, index)
		task.wait(if skipRequested then 0.03 else 0.12)
	end
	hint.Text = Kit.pressWord() .. " anywhere to continue"
	phase = "revealed"

	local closed = false
	local function close()
		if closed then
			return
		end
		closed = true
		closeCurrent = nil
		phase = "idle"
		if session then
			pcall(session.finish, session)
			session = nil
		end
		overlay.Visible = false
		Kit.clear(cardRow)
		playing = false
		if #queue > 0 then
			local nextEntry = table.remove(queue, 1)
			task.spawn(play, nextEntry.eggId, nextEntry.results)
		end
	end
	closeCurrent = close
	local holdTime = if best >= 4 then 6 else 3.5
	if #queue > 0 then
		holdTime = math.min(holdTime, 2)
	end
	task.delay(holdTime, close)
end

local function buildOverlay(mogUi: ScreenGui)
	-- Own ScreenGui above MogUI: the 3D cutscene disables MogUI (HUD, menus)
	-- while it runs, and the reveal must stay up.
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "PetHatchUI"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = mogUi.DisplayOrder + 5
	screenGui.Parent = mogUi.Parent
	UITheme.apply(screenGui)

	overlay = Kit.new("Frame", {
		Name = "PetHatchReveal",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.25,
		Active = true,
		Visible = false,
		ZIndex = 120,
		Parent = screenGui,
	})
	-- EggCutscene's 2D bits (letterbox, flash) go here, under the cards.
	sceneLayer = Kit.new("Frame", {
		Name = "SceneLayer",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 111,
		Parent = overlay,
	})
	-- Fit three cards on short/narrow phone screens.
	local fit = Instance.new("UIScale")
	fit.Parent = overlay
	local function refit()
		local size = screenGui.AbsoluteSize
		local scale = math.clamp(math.min(size.Y / 430, size.X / 640), 0.45, 1)
		fit.Scale = scale
		overlay.Size = UDim2.fromScale(1 / scale, 1 / scale)
	end
	screenGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(refit)
	refit()
	-- One input handler: fast-forward while hatching, close once the cards are out.
	overlay.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		if phase == "charging" or phase == "burst" then
			skipRequested = true
		elseif phase == "revealed" and closeCurrent then
			closeCurrent()
		end
	end)
	glow = Kit.new("Frame", {
		Size = UDim2.fromOffset(220, 220),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		BackgroundTransparency = 0.5,
		Visible = false,
		ZIndex = 120,
		Parent = overlay,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = glow })
	Kit.stroke(glow, Color3.new(1, 1, 1), 4, 0.4)
	eggLabel = Kit.label({
		Size = UDim2.fromOffset(170, 170),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Text = "🥚",
		TextScaled = true,
		ZIndex = 121,
		Parent = overlay,
	})
	cardRow = Kit.new("Frame", {
		Size = UDim2.new(1, 0, 0, 260),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		BackgroundTransparency = 1,
		ZIndex = 121,
		Parent = overlay,
	})
	local layout = Kit.list(cardRow, 16, true)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	hint = Kit.label({
		Size = UDim2.new(1, 0, 0, 30),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.74),
		Text = "",
		TextSize = 24,
		ZIndex = 121,
		Parent = overlay,
	})
	Kit.textStroke(hint, 3)

	hatchedRemote.OnClientEvent:Connect(function(eggId, results)
		if type(results) ~= "table" or #results == 0 then
			return
		end
		if playing then
			table.insert(queue, { eggId = eggId, results = results })
		else
			task.spawn(play, eggId, results)
		end
	end)
end

--------------------------------------------------------------------------
-- Hatch tab
--------------------------------------------------------------------------

local CHIP_W, CHIP_H, CHIPS_PER_ROW = 80, 44, 7

local function buildEggCard(parent: Instance, egg, order: number)
	local odds = PetConfig.odds(egg.id)
	local rows = math.max(1, math.ceil(#odds / CHIPS_PER_ROW))
	local card = Kit.new("Frame", {
		Name = egg.id,
		Size = UDim2.new(1, -10, 0, 78 + rows * (CHIP_H + 6) + 6),
		LayoutOrder = order,
		Parent = parent,
	}, UITheme.Tags.Card)
	card:SetAttribute("KeepStroke", true)
	Kit.stroke(card, egg.color, 3, 0.1)

	local icon = Kit.label({
		Size = UDim2.fromOffset(64, 64),
		Position = UDim2.fromOffset(10, 6),
		Text = egg.emoji,
		TextScaled = true,
		Parent = card,
	})
	Art.setEmoji(icon, egg.emoji)
	local nameLabel = Kit.label({
		Size = UDim2.fromOffset(260, 28),
		Position = UDim2.fromOffset(84, 8),
		Text = egg.name,
		TextSize = 24,
		TextColor3 = egg.color,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = card,
	})
	Kit.textStroke(nameLabel, 2.5)
	local price = Kit.label({
		Size = UDim2.fromOffset(260, 22),
		Position = UDim2.fromOffset(84, 38),
		Text = ("$ %s Clout each"):format(Format.abbreviate(egg.cloutCost)),
		TextSize = 18,
		TextColor3 = UITheme.Colors.Gold,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = card,
	})
	Kit.textStroke(price, 2)

	local buttons = Kit.new("Frame", {
		Size = UDim2.fromOffset(240, 46),
		Position = UDim2.new(1, -252, 0, 12),
		BackgroundTransparency = 1,
		Parent = card,
	})
	local buttonLayout = Kit.list(buttons, 8, true)
	buttonLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	for i, count in PetConfig.HATCH_COUNTS do
		Kit.button({
			Size = UDim2.fromOffset(112, 46),
			Text = ("Hatch x%d"):format(count),
			TextSize = 18,
			LayoutOrder = i,
			Parent = buttons,
		}, if i == 1 then nil else UITheme.Tags.TabButton, function()
			Kit.pop(icon, 0.7)
			hatchRemote:FireServer(egg.id, count)
		end)
	end

	local grid = Kit.new("Frame", {
		Size = UDim2.new(1, -20, 0, rows * (CHIP_H + 6)),
		Position = UDim2.fromOffset(10, 76),
		BackgroundTransparency = 1,
		Parent = card,
	})
	Kit.new("UIGridLayout", {
		CellSize = UDim2.fromOffset(CHIP_W, CHIP_H),
		CellPadding = UDim2.fromOffset(4, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = grid,
	})
	for i, entry in odds do
		local def = PetConfig.get(entry.petId)
		if def then
			local color = rarityColor(def.rarity)
			local chip = Kit.new("Frame", {
				LayoutOrder = i,
				BackgroundColor3 = UITheme.Colors.Background,
				Parent = grid,
			})
			Kit.corner(chip, 10)
			Kit.stroke(chip, color, 2, 0.3)
			PetViewport.new(def.id, {
				Size = UDim2.fromOffset(34, 34),
				Position = UDim2.fromOffset(2, 5),
				Parent = chip,
			})
			Kit.label({
				Size = UDim2.new(1, -38, 0, 20),
				Position = UDim2.fromOffset(36, 3),
				Text = percentText(entry.percent),
				TextSize = 14,
				TextColor3 = color,
				TextXAlignment = Enum.TextXAlignment.Left,
				Parent = chip,
			})
			Kit.label({
				Size = UDim2.new(1, -38, 0, 18),
				Position = UDim2.fromOffset(36, 22),
				Text = def.name,
				TextSize = 10,
				TextWrapped = true,
				TextColor3 = UITheme.Colors.TextSecondary,
				TextXAlignment = Enum.TextXAlignment.Left,
				Parent = chip,
			})
		end
	end
end

--------------------------------------------------------------------------
-- My Pets tab
--------------------------------------------------------------------------

local function groupPets(state)
	local equippedSet = {}
	for _, uid in state.equipped do
		equippedSet[uid] = true
	end
	local groups: { [string]: { petId: string, uids: { string }, free: { string }, equipped: number } } = {}
	for _, pet in state.pets do
		if PetConfig.get(pet.petId) then
			local group = groups[pet.petId]
			if not group then
				group = { petId = pet.petId, uids = {}, free = {}, equipped = 0 }
				groups[pet.petId] = group
			end
			table.insert(group.uids, pet.uid)
			if equippedSet[pet.uid] then
				group.equipped += 1
			else
				table.insert(group.free, pet.uid)
			end
		end
	end
	return groups
end

-- Two-tap confirm for destructive buttons.
local function confirmButton(button: TextButton, label: string, action: () -> ())
	local armedUntil = 0
	button.Activated:Connect(function()
		Sound.play("click")
		if os.clock() < armedUntil then
			armedUntil = 0
			button.Text = label
			action()
		else
			armedUntil = os.clock() + 3
			button.Text = "Sure?"
			task.delay(3, function()
				if button.Parent and os.clock() >= armedUntil then
					button.Text = label
				end
			end)
		end
	end)
end

function PetPanel.init(screenGui: ScreenGui)
	local _, content = Panels.create(PetPanel.NAME, "Mog Minions", Vector2.new(720, 560), function()
		requestRemote:FireServer()
	end)

	local tabs = Kit.new("Frame", { Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1, Parent = content })
	Kit.list(tabs, 10, true)
	local hatchPage = Kit.new("Frame", {
		Size = UDim2.new(1, 0, 1, -48),
		Position = UDim2.fromOffset(0, 48),
		BackgroundTransparency = 1,
		Parent = content,
	})
	local petsPage = hatchPage:Clone()
	petsPage.Visible = false
	petsPage.Parent = content
	Kit.tabs(tabs, { "Hatch", "My Pets" }, Vector2.new(130, 40), function(index)
		hatchPage.Visible = index == 1
		petsPage.Visible = index == 2
	end)

	-- Hatch page
	local hatchScroll = Kit.scroll({ Size = UDim2.new(1, 0, 1, -24), Parent = hatchPage })
	Kit.padding(hatchScroll, 4)
	Kit.list(hatchScroll, 10)
	for order, eggId in PetConfig.eggOrder do
		local egg = PetConfig.getEgg(eggId)
		if egg then
			buildEggCard(hatchScroll, egg, order)
		end
	end
	Kit.label({
		Size = UDim2.new(1, 0, 0, 20),
		Position = UDim2.new(0, 0, 1, -20),
		Text = "Eggs cost Clout. Odds shown are exact. Pets boost task rewards and Clout income.",
		TextSize = 13,
		TextColor3 = UITheme.Colors.TextSecondary,
		Parent = hatchPage,
	})

	-- My Pets page
	local header = Kit.label({
		Size = UDim2.new(1, -330, 0, 22),
		Text = "",
		TextSize = 15,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = petsPage,
	})
	local boostLabel = Kit.label({
		Size = UDim2.new(1, -330, 0, 20),
		Position = UDim2.fromOffset(0, 22),
		Text = "",
		TextSize = 15,
		TextColor3 = UITheme.Colors.Gold,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = petsPage,
	})
	Kit.button({
		Size = UDim2.fromOffset(150, 38),
		Position = UDim2.new(1, -310, 0, 0),
		Text = "⚡ Equip Best",
		TextSize = 17,
		Parent = petsPage,
	}, nil, function()
		equipRemote:FireServer("best")
	end)
	local sellDupes = Kit.button({
		Size = UDim2.fromOffset(150, 38),
		Position = UDim2.new(1, -150, 0, 0),
		Text = "Sell Dupes",
		TextSize = 17,
		Parent = petsPage,
	}, UITheme.Tags.DangerButton)
	confirmButton(sellDupes, "Sell Dupes", function()
		if not latest then
			return
		end
		-- Every unequipped copy beyond one of each species.
		local uids = {}
		for _, group in groupPets(latest) do
			local keep = if group.equipped > 0 then 0 else 1
			for i = keep + 1, #group.free do
				table.insert(uids, group.free[i])
			end
		end
		if #uids > 0 then
			sellRemote:FireServer(uids)
		end
	end)

	-- Equipped slots.
	local slots = Kit.new("Frame", {
		Size = UDim2.new(1, 0, 0, 74),
		Position = UDim2.fromOffset(0, 48),
		BackgroundTransparency = 1,
		Parent = petsPage,
	})
	Kit.list(slots, 10, true)

	local grid = Kit.scroll({ Size = UDim2.new(1, 0, 1, -132), Position = UDim2.fromOffset(0, 130), Parent = petsPage })
	Kit.padding(grid, 4)
	Kit.new("UIGridLayout", {
		CellSize = UDim2.fromOffset(160, 206),
		CellPadding = UDim2.fromOffset(10, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = grid,
	})
	local emptyLabel = Kit.label({
		Size = UDim2.new(1, 0, 0, 60),
		Position = UDim2.fromOffset(0, 180),
		Text = "No pets yet! Hatch an egg to get your first Mog Minion 🥚",
		TextSize = 18,
		TextColor3 = UITheme.Colors.TextSecondary,
		Visible = false,
		Parent = petsPage,
	})

	local petIdByUid: { [string]: string } = {}

	local function renderSlots(state)
		Kit.clear(slots)
		for i = 1, state.max do
			local uid = state.equipped[i]
			local petId = uid and petIdByUid[uid]
			local def = petId and PetConfig.get(petId)
			local slot = Kit.button({
				Size = UDim2.fromOffset(216, 72),
				Text = "",
				LayoutOrder = i,
				Parent = slots,
			}, UITheme.Tags.ToggleButton, function()
				if uid then
					equipRemote:FireServer(uid, false)
				end
			end)
			slot:SetAttribute("Skin", "card")
			if def then
				slot:SetAttribute("KeepStroke", true)
				Kit.stroke(slot, rarityColor(def.rarity), 3)
				PetViewport.new(def.id, { Size = UDim2.fromOffset(62, 62), Position = UDim2.fromOffset(6, 5), ZIndex = 2, Parent = slot })
				Kit.label({
					Size = UDim2.new(1, -76, 0, 24),
					Position = UDim2.fromOffset(72, 8),
					Text = def.name,
					TextSize = 16,
					TextXAlignment = Enum.TextXAlignment.Left,
					ZIndex = 2,
					Parent = slot,
				})
				Kit.label({
					Size = UDim2.new(1, -76, 0, 18),
					Position = UDim2.fromOffset(72, 32),
					Text = boostText(def),
					TextSize = 12,
					TextColor3 = UITheme.Colors.Gold,
					TextXAlignment = Enum.TextXAlignment.Left,
					ZIndex = 2,
					Parent = slot,
				})
				Kit.label({
					Size = UDim2.new(1, -76, 0, 14),
					Position = UDim2.fromOffset(72, 51),
					Text = Kit.pressWord():lower() .. " to unequip",
					TextSize = 11,
					TextColor3 = UITheme.Colors.TextSecondary,
					TextXAlignment = Enum.TextXAlignment.Left,
					ZIndex = 2,
					Parent = slot,
				})
			else
				Kit.label({
					Size = UDim2.fromScale(1, 1),
					Text = ("Empty slot %d"):format(i),
					TextSize = 15,
					TextColor3 = UITheme.Colors.TextSecondary,
					ZIndex = 2,
					Parent = slot,
				})
			end
		end
	end

	local function renderGrid(state)
		Kit.clear(grid)
		local groups = groupPets(state)
		local ids = {}
		for petId in groups do
			table.insert(ids, petId)
		end
		table.sort(ids, function(a, b)
			local sa, sb = PetConfig.score(a), PetConfig.score(b)
			if sa ~= sb then
				return sa > sb
			end
			return a < b
		end)
		emptyLabel.Visible = #ids == 0
		local full = #state.equipped >= state.max

		for order, petId in ids do
			local def = PetConfig.get(petId)
			local group = groups[petId]
			if def and group then
				local color = rarityColor(def.rarity)
				local tile = Kit.new("Frame", { LayoutOrder = order, Parent = grid }, UITheme.Tags.Card)
				tile:SetAttribute("KeepStroke", true)
				Kit.stroke(tile, color, if group.equipped > 0 then 4 else 2.5)
				PetViewport.new(def.id, {
					Size = UDim2.fromOffset(110, 92),
					AnchorPoint = Vector2.new(0.5, 0),
					Position = UDim2.new(0.5, 0, 0, 4),
					ZIndex = 2,
					Parent = tile,
				})
				Kit.label({
					Size = UDim2.fromOffset(44, 20),
					Position = UDim2.new(1, -48, 0, 4),
					Text = "x" .. #group.uids,
					TextSize = 16,
					TextColor3 = UITheme.Colors.TextPrimary,
					ZIndex = 3,
					Parent = tile,
				})
				if group.equipped > 0 then
					local badge = Kit.label({
						Size = UDim2.fromOffset(28, 22),
						Position = UDim2.fromOffset(6, 4),
						BackgroundTransparency = 0,
						BackgroundColor3 = UITheme.Colors.Success,
						Text = "E" .. (if group.equipped > 1 then tostring(group.equipped) else ""),
						TextSize = 13,
						ZIndex = 3,
						Parent = tile,
					})
					Kit.corner(badge, 8)
				end
				local nameLabel = Kit.label({
					Size = UDim2.new(1, -8, 0, 22),
					Position = UDim2.fromOffset(4, 96),
					Text = def.name,
					TextSize = 16,
					TextScaled = false,
					ZIndex = 2,
					Parent = tile,
				})
				Kit.textStroke(nameLabel, 2)
				Kit.label({
					Size = UDim2.new(1, -8, 0, 16),
					Position = UDim2.fromOffset(4, 118),
					Text = def.rarity,
					TextSize = 13,
					TextColor3 = color,
					ZIndex = 2,
					Parent = tile,
				})
				Kit.label({
					Size = UDim2.new(1, -8, 0, 16),
					Position = UDim2.fromOffset(4, 134),
					Text = boostText(def),
					TextSize = 12,
					TextColor3 = UITheme.Colors.Gold,
					ZIndex = 2,
					Parent = tile,
				})

				local row = Kit.new("Frame", {
					Size = UDim2.new(1, -12, 0, 40),
					Position = UDim2.new(0, 6, 1, -46),
					BackgroundTransparency = 1,
					ZIndex = 2,
					Parent = tile,
				})
				local rowLayout = Kit.list(row, 6, true)
				rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
				if #group.free > 0 then
					Kit.button({
						Size = UDim2.fromOffset(70, 38),
						Text = "Equip",
						TextSize = 15,
						LayoutOrder = 1,
						ZIndex = 3,
						Parent = row,
					}, if full then UITheme.Tags.ToggleButton else nil, function()
						equipRemote:FireServer(group.free[1], true)
					end)
					local sell = Kit.button({
						Size = UDim2.fromOffset(70, 38),
						Text = ("$%s"):format(Format.abbreviate(PetConfig.SELL_VALUE[def.rarity] or 0)),
						TextSize = 14,
						LayoutOrder = 2,
						ZIndex = 3,
						Parent = row,
					}, UITheme.Tags.DangerButton)
					local sellText = sell.Text
					confirmButton(sell, sellText, function()
						sellRemote:FireServer(group.free[1])
					end)
				else
					local equippedUid = nil
					for _, uid in state.equipped do
						if petIdByUid[uid] == petId then
							equippedUid = uid
							break
						end
					end
					Kit.button({
						Size = UDim2.fromOffset(120, 38),
						Text = "Unequip",
						TextSize = 15,
						LayoutOrder = 1,
						ZIndex = 3,
						Parent = row,
					}, UITheme.Tags.ToggleButton, function()
						if equippedUid then
							equipRemote:FireServer(equippedUid, false)
						end
					end)
				end
			end
		end
	end

	local function render(state)
		petIdByUid = {}
		for _, pet in state.pets do
			petIdByUid[pet.uid] = pet.petId
		end
		header.Text = ("Equipped %d/%d  ·  Stored %d/%d"):format(#state.equipped, state.max, #state.pets, state.maxPets)
		boostLabel.Text = ("⚡ Tasks x%.2f   💰 Clout income x%.2f"):format(state.taskMultiplier, state.cloutMultiplier)
		renderSlots(state)
		renderGrid(state)
	end

	updatedRemote.OnClientEvent:Connect(function(state)
		if type(state) ~= "table" or type(state.pets) ~= "table" or type(state.equipped) ~= "table" then
			return
		end
		latest = state
		render(state)
		for _, callback in changedCallbacks do
			task.spawn(callback, state)
		end
	end)

	buildOverlay(screenGui)
	requestRemote:FireServer()
end

return PetPanel
