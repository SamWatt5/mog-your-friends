-- MOG OFF: the server-wide co-op boss fight (config: Shared/Config/MogOffConfig).
--
-- Flow: idle -> intro (FINAL BOSS CHAD drops into the plaza) -> fight
-- (FIGHT_SECONDS; every task completion and MOG click deals damage) ->
-- victory (he explodes, everyone who hit him is paid by contribution share,
-- top 3 get a Mogger capsule + shout-out) or defeat (he laughs and flies
-- off, small consolation Clout) -> idle.
--
-- Task damage hooks in by wrapping MogScoreService.completeTask (both the
-- CompleteTask remote handler and Auto-Grind call it through the module
-- table), so MogScoreService itself needs no edit.
--
-- Remotes:
--   server -> all  MogOffState({ phase, hp, maxHp, endsAt, position, facing, top })
--                  phase: "intro" | "fight" | "victory" | "defeat" | nil (idle); endsAt is
--                  workspace:GetServerTimeNow() time; also sent to each joining player
--   server -> all  MogOffTick(hp, hits, top)  every TICK_SECONDS while hits happen
--                  hits = { { u = userId, d = damage, k = "task"|"click", g = gradeId?, big = bool } }
--                  top  = { { u = userId, n = displayName, d = damage } } (best first)
--   server -> all  MogOffTaunt(text)
--   server -> one  MogOffResult({ won, damage, rank, participants, clout, capsule? })
--   client -> srv  MogOffClick()   (8/s token bucket, must be near the boss)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local MogOffConfig = require(ReplicatedStorage.Shared.Config.MogOffConfig)
local EventConfig = require(ReplicatedStorage.Shared.Config.EventConfig)
local TaskConfig = require(ReplicatedStorage.Shared.Config.TaskConfig)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

local PlayerDataStore = require(script.Parent.Parent.DataStore.PlayerDataStore)
local AnnouncementService = require(script.Parent.Parent.Social.AnnouncementService)
local EventService = require(script.Parent.EventService)
local MogScoreService = require(script.Parent.Parent.MogScore.MogScoreService)
local CurrencyService = require(script.Parent.Parent.Currency.CurrencyService)
local IncomeService = require(script.Parent.Parent.Farming.IncomeService)
local Analytics = require(script.Parent.Parent.Analytics.Analytics)

local MogOffService = {}

local stateRemote = Net.get("MogOffState")
local tickRemote = Net.get("MogOffTick")
local tauntRemote = Net.get("MogOffTaunt")
local resultRemote = Net.get("MogOffResult")
local clickRemote = Net.get("MogOffClick")

type Contribution = { userId: number, name: string, damage: number }

local rng = Random.new()

local phase: string? = nil
local runToken = 0 -- bumped by every start/stop; a stale run loop exits when it sees a newer one
local hp = 0
local maxHp = 0
local endsAt = 0
local contributions: { [number]: Contribution } = {}
local pendingHits: { any } = {}
local pendingClicks: { [number]: number } = {} -- userId -> batched click damage this tick
local halfTaunted, lowTaunted = false, false
local lastHurtTauntAt = 0

local bossFolder: Folder? = nil
local bossModel: Model? = nil
local bossRoot: BasePart? = nil

local bossCFrame = CFrame.lookAt(MogOffConfig.BOSS_POSITION, Vector3.new(MogOffConfig.BOSS_FACING.X, MogOffConfig.BOSS_POSITION.Y, MogOffConfig.BOSS_FACING.Z))

---------------------------------------------------------------------------
-- Boss model: a chunky stylized giant built from parts, ~54 studs tall.
-- Local space: feet on y = 0, front = -Z. Everything is welded to an
-- anchored invisible Root at the feet, so moving Root moves the whole boss.
---------------------------------------------------------------------------

local SKIN = Color3.fromRGB(214, 158, 116)
local SKIN_DARK = Color3.fromRGB(184, 130, 92)
local HAIR = Color3.fromRGB(38, 26, 20)
local TANK = Color3.fromRGB(24, 20, 32)
local PANTS = Color3.fromRGB(42, 52, 96)
local GOLD = UITheme.Colors.Gold
local EYE = Color3.fromRGB(120, 255, 255)

local function buildBoss(): (Model, BasePart)
	local model = Instance.new("Model")
	model.Name = "FinalBossChad"
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent

	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = Vector3.new(2, 2, 2)
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanTouch = false
	root.CanQuery = false
	root.CFrame = CFrame.new()
	root.Parent = model
	model.PrimaryPart = root

	local function add(name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = cframe
		p.Color = color
		p.Material = material or Enum.Material.SmoothPlastic
		if shape then
			p.Shape = shape
		end
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Anchored = false
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.Massless = true
		p.Parent = model
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = root
		weld.Part1 = p
		weld.Parent = p
		return p
	end
	local function at(x: number, y: number, z: number, rx: number?, ry: number?, rz: number?): CFrame
		return CFrame.new(x, y, z) * CFrame.Angles(math.rad(rx or 0), math.rad(ry or 0), math.rad(rz or 0))
	end

	for _, side in { -1, 1 } do
		add("Shoe", Vector3.new(7, 3, 10), at(side * 5, 1.5, -1), Color3.fromRGB(245, 245, 250))
		add("ShoeStripe", Vector3.new(7.2, 0.8, 10.2), at(side * 5, 1.2, -1), GOLD, Enum.Material.Neon)
		add("Leg", Vector3.new(6.5, 13.5, 6.5), at(side * 5, 9.75, 0), PANTS, Enum.Material.Fabric)
		-- Shoulders / arms (biceps flare out a little)
		add("Shoulder", Vector3.new(10, 10, 10), at(side * 13.5, 31.5, 0), SKIN, nil, Enum.PartType.Ball)
		add("UpperArm", Vector3.new(7, 11, 7), at(side * 15, 24.5, 0, 0, 0, side * 8), SKIN)
		add("Bicep", Vector3.new(7, 7, 7), at(side * 15.2, 25.5, -1.6), SKIN, nil, Enum.PartType.Ball)
		add("Forearm", Vector3.new(6, 10, 6), at(side * 16.2, 15, -0.5, 0, 0, side * 3), SKIN)
		add("Wristband", Vector3.new(2, 6.6, 6.6), at(side * 16.5, 10.8, -0.5, 0, 0, 90), GOLD, Enum.Material.Neon, Enum.PartType.Cylinder)
		add("Fist", Vector3.new(7.5, 7.5, 7.5), at(side * 16.6, 7.5, -0.5), SKIN, nil, Enum.PartType.Ball)
		add("Trap", Vector3.new(10, 10, 10), at(side * 6, 34, 0.5), SKIN, nil, Enum.PartType.Ball)
		add("Ear", Vector3.new(1.2, 3.2, 2.2), at(side * 5.9, 43.5, 0.6), SKIN_DARK)
		-- Face: glowing eyes under angry brows
		local eye = add("Eye", Vector3.new(2.8, 1.1, 0.5), at(side * 2.5, 45, -5.6), EYE, Enum.Material.Neon)
		local light = Instance.new("PointLight")
		light.Color = EYE
		light.Range = 6
		light.Brightness = 0.8
		light.Parent = eye
		add("Brow", Vector3.new(3.8, 0.9, 0.9), at(side * 2.6, 46.4, -5.7, 0, 0, side * 16), HAIR)
		add("JawCorner", Vector3.new(3, 5.5, 5), at(side * 6.2, 40.2, 2.5), SKIN)
	end

	-- Hips, belt, abs, chest
	add("Hips", Vector3.new(16, 4, 7.5), at(0, 17, 0), PANTS, Enum.Material.Fabric)
	add("Belt", Vector3.new(16.6, 1.8, 8.1), at(0, 19.4, 0), Color3.fromRGB(30, 24, 20), Enum.Material.Leather)
	add("Buckle", Vector3.new(3.2, 2.2, 0.6), at(0, 19.4, -4.1), GOLD, Enum.Material.Neon)
	add("Waist", Vector3.new(14, 6.5, 7.5), at(0, 23.5, 0), SKIN)
	for row = 0, 2 do
		for col = -1, 1, 2 do
			add("Ab", Vector3.new(2.8, 1.8, 0.5), at(col * 1.7, 21.4 + row * 2.1, -3.8), SKIN_DARK)
		end
	end
	local chest = add("Chest", Vector3.new(22, 8.5, 9), at(0, 30.75, 0), TANK, Enum.Material.Fabric)
	add("UpperChest", Vector3.new(14, 2.4, 9.3), at(0, 34.2, 0), SKIN)
	add("TankTrim", Vector3.new(22.2, 0.7, 9.2), at(0, 26.6, 0), GOLD, Enum.Material.Neon)

	local chestGui = Instance.new("SurfaceGui")
	chestGui.Name = "ChestText"
	chestGui.Face = Enum.NormalId.Front
	chestGui.CanvasSize = Vector2.new(440, 170)
	chestGui.LightInfluence = 0
	chestGui.Brightness = 2
	chestGui.Parent = chest
	local chestText = Instance.new("TextLabel")
	chestText.Size = UDim2.fromScale(1, 1)
	chestText.BackgroundTransparency = 1
	chestText.Text = "CHAD"
	chestText.TextScaled = true
	chestText.Font = UITheme.Fonts.Display
	chestText.TextColor3 = GOLD
	chestText.Parent = chestGui

	-- Neck + head + the MASSIVE jaw
	add("Neck", Vector3.new(9, 5, 8), at(0, 36.5, 0.6), SKIN)
	add("Head", Vector3.new(11, 11, 11), at(0, 43.5, 0), SKIN)
	add("Jaw", Vector3.new(15, 6, 12.5), at(0, 39.6, -1), SKIN)
	add("Chin", Vector3.new(7.5, 4, 3.4), at(0, 38.4, -6.6), SKIN)
	add("ChinDimple", Vector3.new(0.5, 1.6, 0.3), at(0, 38.4, -8.35), SKIN_DARK)
	add("Stubble", Vector3.new(15.2, 1.2, 12.7), at(0, 37.1, -1), Color3.fromRGB(150, 105, 80))
	add("Nose", Vector3.new(1.7, 3, 1.6), at(0, 43.4, -6.2), SKIN_DARK)
	add("Smirk", Vector3.new(4.2, 0.55, 0.4), at(0.6, 41.1, -7.3, 0, 0, 9), Color3.fromRGB(110, 40, 40))
	add("Hair", Vector3.new(11.8, 3.2, 11.8), at(0, 50.2, 0.2), HAIR)
	add("HairSides", Vector3.new(11.9, 4.5, 11.9), at(0, 47.4, 0.7), HAIR)
	add("Quiff", Vector3.new(10, 2.6, 5), at(0, 52, -3.6, 18, 0, 0), HAIR)

	-- Floating crown
	add("Crown", Vector3.new(1.6, 10, 10), at(0, 54.6, 0, 0, 0, 90), GOLD, Enum.Material.Neon, Enum.PartType.Cylinder)
	for i = 0, 4 do
		local a = math.rad(i * 72)
		add("CrownSpike", Vector3.new(1.4, 2.6, 1.4), at(math.cos(a) * 4.3, 56.4, math.sin(a) * 4.3, 0, i * 72, 45), GOLD, Enum.Material.Neon)
	end

	-- Aura: violet flames rising off the body + gold sparkles around the chest
	local auraAttachment = Instance.new("Attachment")
	auraAttachment.Name = "Aura"
	auraAttachment.Parent = chest
	local flames = Instance.new("ParticleEmitter")
	flames.Name = "AuraFlames"
	flames.Texture = "rbxasset://textures/particles/fire_main.dds"
	flames.Color = ColorSequence.new(UITheme.Colors.Magenta, UITheme.Colors.Violet)
	flames.LightEmission = 1
	flames.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 14), NumberSequenceKeypoint.new(1, 2) })
	flames.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) })
	flames.Lifetime = NumberRange.new(1, 1.8)
	flames.Rate = 30
	flames.Speed = NumberRange.new(10, 18)
	flames.SpreadAngle = Vector2.new(40, 40)
	flames.Acceleration = Vector3.new(0, 10, 0)
	flames.Parent = auraAttachment
	local sparkles = Instance.new("ParticleEmitter")
	sparkles.Name = "AuraSparkles"
	sparkles.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparkles.Color = ColorSequence.new(GOLD)
	sparkles.LightEmission = 1
	sparkles.Size = NumberSequence.new(2.5)
	sparkles.Lifetime = NumberRange.new(1.2, 2)
	sparkles.Rate = 25
	sparkles.Speed = NumberRange.new(12, 20)
	sparkles.SpreadAngle = Vector2.new(180, 180)
	sparkles.Parent = auraAttachment
	local glow = Instance.new("PointLight")
	glow.Color = UITheme.Colors.Magenta
	glow.Range = 26
	glow.Brightness = 0.8
	glow.Parent = chest

	local outline = Instance.new("Highlight")
	outline.Name = "BossOutline"
	outline.FillColor = Color3.new(1, 1, 1)
	outline.FillTransparency = 1
	outline.OutlineColor = GOLD
	outline.OutlineTransparency = 0.2
	outline.DepthMode = Enum.HighlightDepthMode.Occluded
	outline.Parent = model

	-- "MOG" prompt for spam-click damage (server handles Triggered below).
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "MogOffPrompt"
	prompt.ActionText = "MOG HIM"
	prompt.ObjectText = MogOffConfig.BOSS_NAME
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = MogOffConfig.PROMPT_RANGE
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.Enabled = false
	prompt.Parent = root -- at the feet, where players stand

	return model, root
end

---------------------------------------------------------------------------
-- Damage
---------------------------------------------------------------------------

local function power(player: Player): number
	local score = MogScoreService.getMogScore(player)
	return 1 + math.log10(math.max(0, score) + 1)
end

local function topList(): { any }
	local list = {}
	for _, c in contributions do
		table.insert(list, c)
	end
	table.sort(list, function(a, b)
		return a.damage > b.damage
	end)
	local out = {}
	for i = 1, math.min(MogOffConfig.LEADERBOARD_SIZE, #list) do
		local c = list[i]
		table.insert(out, { u = c.userId, n = c.name, d = math.floor(c.damage) })
	end
	return out
end

local function statePayload()
	return {
		phase = phase,
		hp = hp,
		maxHp = maxHp,
		endsAt = endsAt,
		position = MogOffConfig.BOSS_POSITION,
		facing = MogOffConfig.BOSS_FACING,
		top = topList(),
	}
end

local function broadcastState()
	stateRemote:FireAllClients(statePayload())
end

local function taunt(text: string)
	tauntRemote:FireAllClients(text)
end

local function dealDamage(player: Player, amount: number, kind: string, gradeId: string?)
	if phase ~= "fight" or hp <= 0 or amount ~= amount or amount <= 0 then
		return
	end
	amount = math.min(amount, hp)
	hp -= amount
	local entry = contributions[player.UserId]
	if not entry then
		entry = { userId = player.UserId, name = player.DisplayName, damage = 0 }
		contributions[player.UserId] = entry
	end
	entry.damage += amount

	if kind == "click" then
		pendingClicks[player.UserId] = (pendingClicks[player.UserId] or 0) + amount
	else
		local big = amount >= maxHp * MogOffConfig.BIG_HIT_FRACTION
		table.insert(pendingHits, { u = player.UserId, d = math.floor(amount + 0.5), k = kind, g = gradeId, big = big })
		if big and os.clock() - lastHurtTauntAt > 4 and rng:NextNumber() < 0.5 then
			lastHurtTauntAt = os.clock()
			taunt(MogOffConfig.HURT_TAUNTS[rng:NextInteger(1, #MogOffConfig.HURT_TAUNTS)])
		end
	end

	if not halfTaunted and hp <= maxHp * 0.5 then
		halfTaunted = true
		taunt(MogOffConfig.HALF_TAUNT)
	elseif not lowTaunted and hp <= maxHp * 0.2 then
		lowTaunted = true
		taunt(MogOffConfig.LOW_TAUNT)
	end
end

local function taskWeight(taskId: string): number
	local def = TaskConfig.get(taskId)
	if not def then
		return 1
	end
	return math.clamp(math.sqrt(def.cooldownSeconds / MogOffConfig.TASK_WEIGHT_PER_COOLDOWN), 1, MogOffConfig.TASK_WEIGHT_MAX)
end

local function onTaskCompleted(player: Player, taskId: string, score: number?)
	if phase ~= "fight" then
		return
	end
	local finalScore = if type(score) == "number" and score == score then math.clamp(score, 0, 1) else 1
	local grade = TaskConfig.gradeFor(finalScore)
	local damage = MogOffConfig.TASK_BASE_DAMAGE * grade.multiplier * taskWeight(taskId) * power(player)
	dealDamage(player, damage, "task", grade.id)
end

-- Wrap completeTask so every successful completion (remote, Auto-Grind,
-- any other server caller) also hits the boss.
do
	local originalCompleteTask = MogScoreService.completeTask
	MogScoreService.completeTask = function(player: Player, taskId: string, score: number?)
		local ok, result = originalCompleteTask(player, taskId, score)
		if ok == true then
			local success, err = pcall(onTaskCompleted, player, taskId, score)
			if not success then
				warn("[MogOff] task damage failed: " .. tostring(err))
			end
		end
		return ok, result
	end
end

-- Clicks: token bucket per player.
local buckets: { [Player]: { tokens: number, at: number } } = {}

local function nearBoss(player: Player, range: number): boolean
	local character = player.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	if not rootPart or not rootPart:IsA("BasePart") then
		return false
	end
	local offset = rootPart.Position - MogOffConfig.BOSS_POSITION
	return Vector3.new(offset.X, 0, offset.Z).Magnitude <= range and math.abs(offset.Y) < 80
end

local function onClick(player: Player)
	if phase ~= "fight" then
		return
	end
	local now = os.clock()
	local bucket = buckets[player]
	if not bucket then
		bucket = { tokens = MogOffConfig.CLICKS_PER_SECOND, at = now }
		buckets[player] = bucket
	end
	bucket.tokens = math.min(MogOffConfig.CLICKS_PER_SECOND, bucket.tokens + (now - bucket.at) * MogOffConfig.CLICKS_PER_SECOND)
	bucket.at = now
	if bucket.tokens < 1 then
		return
	end
	bucket.tokens -= 1
	if not nearBoss(player, MogOffConfig.CLICK_RANGE + 10) then -- small slack for latency
		return
	end
	if not PlayerDataStore.get(player) then
		return
	end
	dealDamage(player, MogOffConfig.CLICK_DAMAGE * power(player), "click", nil)
end

clickRemote.OnServerEvent:Connect(onClick)

---------------------------------------------------------------------------
-- Boss staging
---------------------------------------------------------------------------

local function clearBoss()
	if bossFolder then
		bossFolder:Destroy()
	end
	bossFolder, bossModel, bossRoot = nil, nil, nil
end

local function setPrompt(enabled: boolean)
	local prompt = bossRoot and bossRoot:FindFirstChild("MogOffPrompt")
	if prompt and prompt:IsA("ProximityPrompt") then
		prompt.Enabled = enabled
	end
end

local function spawnBoss()
	clearBoss()
	local folder = Instance.new("Folder")
	folder.Name = "MogOff"
	local model, root = buildBoss()
	model:PivotTo(bossCFrame + Vector3.new(0, 220, 0))
	model.Parent = folder
	folder.Parent = workspace
	bossFolder, bossModel, bossRoot = folder, model, root

	local prompt = root:FindFirstChild("MogOffPrompt") :: ProximityPrompt
	prompt.Triggered:Connect(onClick)

	local fall = TweenService:Create(root, TweenInfo.new(3.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = bossCFrame })
	fall:Play()
end

local function slam()
	if not bossFolder then
		return
	end
	local ring = Instance.new("Part")
	ring.Name = "Shockwave"
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.6, 10, 10)
	ring.CFrame = CFrame.new(MogOffConfig.BOSS_POSITION + Vector3.new(0, 0.6, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Color = UITheme.Colors.Magenta
	ring.Material = Enum.Material.Neon
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanTouch = false
	ring.CanQuery = false
	ring.CastShadow = false
	ring.Transparency = 0.2
	ring.Parent = bossFolder
	TweenService:Create(ring, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.6, 120, 120),
		Transparency = 1,
	}):Play()
	task.delay(1, function()
		ring:Destroy()
	end)
	local boom = Instance.new("Explosion")
	boom.BlastPressure = 0
	boom.BlastRadius = 24
	boom.DestroyJointRadiusPercent = 0
	boom.Position = MogOffConfig.BOSS_POSITION + Vector3.new(0, 2, 0)
	boom.Parent = bossFolder
end

local function collapse()
	local model = bossModel
	if not model then
		return
	end
	setPrompt(false)
	local center = MogOffConfig.BOSS_POSITION + Vector3.new(0, 30, 0)
	for _, boom in { 0, 0.35, 0.7 } do
		task.delay(boom, function()
			if model.Parent then
				local e = Instance.new("Explosion")
				e.BlastPressure = 0
				e.BlastRadius = 24
				e.DestroyJointRadiusPercent = 0
				e.Position = center + Vector3.new(rng:NextNumber(-10, 10), rng:NextNumber(-12, 18), rng:NextNumber(-6, 6))
				e.Parent = model
			end
		end)
	end
	task.delay(0.8, function()
		if not model.Parent then
			return
		end
		for _, d in model:GetDescendants() do
			if d:IsA("WeldConstraint") then
				d:Destroy()
			end
		end
		for _, d in model:GetDescendants() do
			if d:IsA("ParticleEmitter") then
				d.Enabled = false
			elseif d:IsA("BasePart") and d.Name ~= "Root" then
				d.Anchored = false
				d.Massless = false
				local away = (d.Position - center)
				local dir = if away.Magnitude > 0.1 then away.Unit else Vector3.yAxis
				d.AssemblyLinearVelocity = dir * rng:NextNumber(40, 90) + Vector3.new(0, rng:NextNumber(40, 80), 0)
				d.AssemblyAngularVelocity = Vector3.new(rng:NextNumber(-8, 8), rng:NextNumber(-8, 8), rng:NextNumber(-8, 8))
				TweenService:Create(d, TweenInfo.new(1.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 1.5), { Transparency = 1 }):Play()
			end
		end
	end)
end

local function leave()
	local root = bossRoot
	if not root then
		return
	end
	setPrompt(false)
	TweenService:Create(root, TweenInfo.new(4, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 2.5), {
		CFrame = bossCFrame * CFrame.Angles(0, math.rad(720), 0) + Vector3.new(0, 260, 0),
	}):Play()
end

---------------------------------------------------------------------------
-- Rewards
---------------------------------------------------------------------------

local function payOut(won: boolean)
	local list = {}
	local total = 0
	for _, c in contributions do
		table.insert(list, c)
		total += c.damage
	end
	table.sort(list, function(a, b)
		return a.damage > b.damage
	end)
	local participants = #list
	local CapsuleService = require(script.Parent.Parent.AuraGacha.AuraGachaService) -- lazy: heavy module, keep it off the require graph top

	local topNames = {}
	for rank, c in list do
		local player = Players:GetPlayerByUserId(c.userId)
		local data = player and PlayerDataStore.get(player)
		if player and data then
			local cloutPerSecond = IncomeService.getRates(data)
			local clout, capsule
			if won then
				local rel = if total > 0 then math.clamp(c.damage / total * participants, 0.25, 3) else 1
				clout = (MogOffConfig.WIN_CLOUT_FLAT + cloutPerSecond * MogOffConfig.WIN_INCOME_SECONDS) * (0.5 + 0.5 * rel)
				capsule = if rank <= MogOffConfig.TOP_COUNT then MogOffConfig.TOP_CAPSULE else MogOffConfig.WIN_CAPSULE
				data.mogOffWins = (data.mogOffWins or 0) + 1
			else
				clout = MogOffConfig.LOSE_CLOUT_FLAT + cloutPerSecond * MogOffConfig.LOSE_INCOME_SECONDS
			end
			clout = math.floor(clout)
			CurrencyService.addClout(player, clout)
			Analytics.cloutSource(player, clout, Enum.AnalyticsEconomyTransactionType.Gameplay.Name, if won then "MogOffWin" else "MogOffLose")
			resultRemote:FireClient(player, {
				won = won,
				damage = math.floor(c.damage),
				rank = rank,
				participants = participants,
				clout = clout,
				capsule = capsule,
			})
			if capsule then
				-- After the victory celebration has had its moment.
				task.delay(4, function()
					if player.Parent then
						local ok, err = pcall(CapsuleService.grantCapsules, player, capsule, 1)
						if not ok then
							warn("[MogOff] capsule grant failed: " .. tostring(err))
						end
					end
				end)
			end
			if won and rank <= MogOffConfig.TOP_COUNT then
				table.insert(topNames, ("#%d %s"):format(rank, c.name))
			end
		end
	end
	if won and #topNames > 0 then
		AnnouncementService.announce("🏆 TOP MOGGERS: " .. table.concat(topNames, "  ·  ") .. " (+Mogger Capsule)", GOLD)
	end
end

---------------------------------------------------------------------------
-- The run
---------------------------------------------------------------------------

local function computeHp(): number
	local count, totalPower = 0, 0
	for _, player in Players:GetPlayers() do
		if PlayerDataStore.get(player) then
			count += 1
			totalPower += power(player)
		end
	end
	count = math.max(count, 1)
	local avgPower = if totalPower > 0 then totalPower / count else 1
	return math.floor(math.max(MogOffConfig.MIN_HP, MogOffConfig.HP_PER_POWER * avgPower * count ^ MogOffConfig.PLAYER_EXPONENT))
end

local function flushTick()
	if #pendingHits == 0 and next(pendingClicks) == nil then
		return
	end
	local hits = pendingHits
	for userId, amount in pendingClicks do
		table.insert(hits, { u = userId, d = math.floor(amount + 0.5), k = "click" })
	end
	pendingHits = {}
	pendingClicks = {}
	tickRemote:FireAllClients(hp, hits, topList())
end

local function run(token: number)
	local function alive()
		return runToken == token
	end

	-- Intro
	phase = "intro"
	contributions = {}
	pendingHits, pendingClicks = {}, {}
	halfTaunted, lowTaunted = false, false
	maxHp = computeHp()
	hp = maxHp
	endsAt = workspace:GetServerTimeNow() + MogOffConfig.INTRO_SECONDS
	spawnBoss()
	broadcastState()
	AnnouncementService.announce("💀 MOG OFF! FINAL BOSS CHAD is in the plaza! Do tasks & smash MOG to out-mog him!", UITheme.Colors.Magenta)
	task.wait(3.2)
	if not alive() then
		return
	end
	slam()
	taunt(MogOffConfig.INTRO_TAUNT)
	task.wait(MogOffConfig.INTRO_SECONDS - 3.2)
	if not alive() then
		return
	end

	-- Fight
	phase = "fight"
	endsAt = workspace:GetServerTimeNow() + MogOffConfig.FIGHT_SECONDS
	setPrompt(true)
	broadcastState()
	local nextTauntAt = os.clock() + MogOffConfig.TAUNT_SECONDS
	while alive() and hp > 0 and workspace:GetServerTimeNow() < endsAt do
		task.wait(MogOffConfig.TICK_SECONDS)
		flushTick()
		if os.clock() >= nextTauntAt then
			nextTauntAt = os.clock() + MogOffConfig.TAUNT_SECONDS
			taunt(MogOffConfig.TAUNTS[rng:NextInteger(1, #MogOffConfig.TAUNTS)])
		end
	end
	if not alive() then
		return
	end
	flushTick()

	-- Outro
	local won = hp <= 0
	phase = if won then "victory" else "defeat"
	endsAt = workspace:GetServerTimeNow() + MogOffConfig.OUTRO_SECONDS
	setPrompt(false)
	broadcastState()
	if won then
		taunt(MogOffConfig.WIN_TAUNT)
		AnnouncementService.announce("🗿 FINAL BOSS CHAD GOT MOGGED! The server wins!", GOLD)
		collapse()
	else
		taunt(MogOffConfig.LOSE_TAUNT)
		AnnouncementService.announce("😂 FINAL BOSS CHAD mogged the whole server... he'll be back.", UITheme.Colors.Danger)
		leave()
	end
	payOut(won)

	task.wait(MogOffConfig.OUTRO_SECONDS)
	if not alive() then
		return
	end
	clearBoss()
	phase = nil
	contributions = {}
	broadcastState()
end

-- Starts a MOG OFF now (replacing a running one). Returns false if one is running and force is not set.
function MogOffService.start(force: boolean?): boolean
	if phase and not force then
		return false
	end
	runToken += 1
	local token = runToken
	task.spawn(run, token)
	return true
end

-- Aborts any running MOG OFF without rewards.
function MogOffService.stop()
	runToken += 1
	clearBoss()
	phase = nil
	contributions = {}
	pendingHits, pendingClicks = {}, {}
	broadcastState()
end

-- Dev: knock his HP to 0 (the fight loop ends next tick and pays out as a win).
function MogOffService.devWin(player: Player?)
	if phase ~= "fight" then
		return
	end
	if player then
		dealDamage(player, hp, "task", "Perfect")
	else
		hp = 0
	end
end

function MogOffService.getPhase(): string?
	return phase
end

---------------------------------------------------------------------------
-- Scheduling around EventService (12 min cycle, 3 min events)
---------------------------------------------------------------------------

local TOTAL_SECONDS = MogOffConfig.INTRO_SECONDS + MogOffConfig.FIGHT_SECONDS + MogOffConfig.OUTRO_SECONDS
local nextMogOffAt = os.time() + MogOffConfig.FIRST_DELAY_SECONDS
-- EventService schedules its next event INTERVAL_SECONDS after the last one
-- started (or after server start). Mirror that here; it has no getter.
local predictedNextEventAt = os.time() + EventConfig.INTERVAL_SECONDS
local wasActive = EventService.getActive() ~= nil

EventService.onChanged(function()
	local active = EventService.getActive() ~= nil
	if active and not wasActive then
		predictedNextEventAt = os.time() + EventConfig.INTERVAL_SECONDS
	end
	wasActive = active
end)

task.spawn(function()
	while true do
		task.wait(1)
		local now = os.time()
		if not phase and now >= nextMogOffAt then
			-- Event pushed past its predicted time (e.g. still catching up): keep the prediction ahead.
			while predictedNextEventAt < now do
				predictedNextEventAt += EventConfig.INTERVAL_SECONDS
			end
			local clear = EventService.getActive() == nil
				and predictedNextEventAt - now > TOTAL_SECONDS + MogOffConfig.EVENT_MARGIN_SECONDS
			if clear and #Players:GetPlayers() > 0 then
				nextMogOffAt = now + MogOffConfig.INTERVAL_SECONDS
				MogOffService.start(false)
			end
		end
	end
end)

local function sendState(player: Player)
	stateRemote:FireClient(player, statePayload())
end

Players.PlayerAdded:Connect(sendState)
PlayerDataStore.onLoaded(function(player)
	sendState(player)
end)
Players.PlayerRemoving:Connect(function(player)
	buckets[player] = nil
end)

return MogOffService
