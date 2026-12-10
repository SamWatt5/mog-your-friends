-- 3D egg-hatch cutscene for pets, driven by PetPanel. Runs on CrateCutscene's
-- engine (stage planning, camera, drop -> charge -> burst timeline, debris
-- sim, rays/pillar/flash, safety nets, cleanup) with an egg "kind":
--   * voxel eggs (client/World/EggModels) drop in front of the player and
--     wobble harder and harder while their crack line lights up in the
--     colour of what's inside (front first, then round the sides),
--   * each egg bursts into voxel shell cubes + confetti/sparkles/rays (best
--     last), and the hatched pet (a clone of ReplicatedStorage.PetTemplates
--     /<petId>, built by server/Pets/PetModels) pops out, hops, spins and
--     idles under a rarity banner while PetPanel's cards come up.
--
-- API (PetPanel owns queueing, skipping and the 2D cards that follow):
--   EggCutscene.start(eggId, results, ctx) -> Session?
--     results = PetHatched rows { uid, petId, rarity, isNew, equipped }
--     ctx = { layer: Frame, isSkipping: () -> boolean, setHint: (string) -> (), quick: boolean? }
--     nil when it can't run (no character, another cutscene owns the camera,
--     boxed in by walls): PetPanel falls back to its 2D egg reveal.
--   session:run()    yields through the show; the pets keep spinning after.
--   session:finish() restores camera/HUD/character; idempotent, also runs on
--                    death/respawn and from the engine's watchdog.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PetConfig = require(ReplicatedStorage.Shared.Config.PetConfig)
local RarityConfig = require(ReplicatedStorage.Shared.Config.RarityConfig)

local CrateCutscene = require(script.Parent.CrateCutscene)
local EggModels = require(script.Parent.Parent.World.EggModels)

local EggCutscene = {}

local TEMPLATE_FOLDER = "PetTemplates" -- server/Pets/PetModels.build()

local function rarityOf(result): string
	if type(result.rarity) == "string" and RarityConfig[result.rarity] then
		return result.rarity
	end
	local def = PetConfig.get(result.petId)
	return def and def.rarity or "Common"
end

local function boostText(def): string
	return ("+%d%% tasks · +%d%% $"):format(math.floor((def.taskBoost - 1) * 100 + 0.5), math.floor((def.cloutBoost - 1) * 100 + 0.5))
end

local function backOut(u: number): number
	local c1 = 1.70158
	local c3 = c1 + 1
	return 1 + c3 * (u - 1) ^ 3 + c1 * (u - 1) ^ 2
end

-- A local, anchored, non-colliding copy of the pet's template, or an emoji
-- billboard if the templates haven't replicated.
local function makePet(petId: string, height: number): Model
	local folder = ReplicatedStorage:FindFirstChild(TEMPLATE_FOLDER)
	local template = folder and folder:FindFirstChild(petId)
	if template and template:IsA("Model") then
		local pet = template:Clone()
		for _, d in pet:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored = true
				d.CanCollide = false
				d.CanQuery = false
				d.CanTouch = false
			elseif d:IsA("BaseScript") or d:IsA("ProximityPrompt") then
				d:Destroy()
			end
		end
		if not pet.PrimaryPart then
			pet.PrimaryPart = pet:FindFirstChild("Root") :: BasePart?
		end
		pet:PivotTo(CFrame.identity)
		local measured = pet:GetExtentsSize().Y
		if measured > 0.05 then
			pet:ScaleTo(pet:GetScale() * height / measured)
		end
		return pet
	end
	local def = PetConfig.get(petId)
	local pet = Instance.new("Model")
	pet.Name = petId
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Anchored = true
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	root.Transparency = 1
	root.Size = Vector3.new(1, 0.2, 1)
	root.Parent = pet
	pet.PrimaryPart = root
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromScale(height, height)
	gui.StudsOffset = Vector3.new(0, height * 0.5, 0)
	gui.LightInfluence = 0
	gui.Adornee = root
	gui.Parent = root
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.TextScaled = true
	label.Text = def and def.emoji or "🐾"
	label.Parent = gui
	return pet
end

local EGG_KIND = {
	name = "EggCutscene",
	build = EggModels.build,
	rarity = rarityOf,
	rank = function(result): number
		return table.find(RarityConfig.order, rarityOf(result)) or 1
	end,
	title = function(eggId: string): string
		local egg = PetConfig.getEgg(eggId)
		return egg and egg.name or ""
	end,
	emoji = { "🐣", "✨", "🎉", "⭐", "💖", "🐾", "🥚", "💯", "🔥", "😎" },
	wobble = 1.5,
	hold = function(best: number): number
		return if best >= 5 then 1.9 else 1.4
	end,
}

function EGG_KIND.onBurst(session, crate, _fx: BasePart, isBest: boolean)
	local height = 2.5 + crate.rank * 0.15 + (if isBest then 0.3 else 0)
	local ok, pet = pcall(makePet, crate.result.petId, height)
	if not ok then
		warn("[EggCutscene] pet model failed:", pet)
		return
	end
	local scale = pet:GetScale()
	pet:ScaleTo(scale * 0.1)
	pet:PivotTo(crate.slotCf)
	pet.Parent = session.folder
	crate.petHeight = height
	session.pets = session.pets or {}
	table.insert(session.pets, {
		model = pet,
		slotCf = crate.slotCf,
		born = session.clock,
		scale = scale,
		seed = crate.seed,
	})
end

-- Pop (scale with overshoot), hop out of the shell, two fast spins, then a
-- gentle bob + sway facing the camera.
function EGG_KIND.onStep(session, _dt: number)
	for _, p in session.pets or {} do
		local model = p.model
		if not model.Parent then
			continue
		end
		local a = session.clock - p.born
		if a < 0.45 then
			model:ScaleTo(p.scale * math.max(0.05, backOut(a / 0.45)))
		elseif not p.full then
			p.full = true
			model:ScaleTo(p.scale)
		end
		local y
		if a < 0.7 then
			local u = a / 0.7
			y = 4 * 2.4 * u * (1 - u)
		else
			y = 0.2 + (math.sin((a - 0.7) * 3 + p.seed) * 0.5 + 0.5) * 0.25
		end
		local yaw = if a < 1.1 then (1 - (1 - a / 1.1) ^ 3) * math.pi * 4 else math.sin((a - 1.1) * 1.6) * 0.35
		model:PivotTo(p.slotCf * CFrame.new(0, y, 0) * CFrame.Angles(0, yaw, 0))
	end
end

function EGG_KIND.banner(crate, big: boolean)
	local result = crate.result
	local def = PetConfig.get(result.petId)
	local rarity = rarityOf(result)
	local sub = if def then boostText(def) else ""
	if result.isNew then
		sub ..= "  NEW!"
	end
	-- Above the hatched pet (the banner hangs off the egg's centre).
	local petTop = 0.45 + (crate.petHeight or 2.5)
	return {
		title = string.upper(rarity),
		name = if def then def.name else tostring(result.petId),
		sub = sub,
		accent = crate.color,
		rainbow = crate.rank >= 6,
		offsetY = petTop - crate.info.height * 0.5 + (if big then 1.9 else 1.5),
	}
end

EggCutscene.EGG_KIND = EGG_KIND

function EggCutscene.isActive(): boolean
	return CrateCutscene.isActive()
end

function EggCutscene.start(eggId: string, results, ctx)
	return CrateCutscene.startKind(EGG_KIND, eggId, results, ctx)
end

-- Edit-mode previews: no camera/player takeover; drive with
-- session:addCrate(eggId, slotCf, result, dropHeight) / step / burst.
function EggCutscene._debugSession(folder: Instance, viewCf: CFrame)
	return CrateCutscene._debugSession(folder, viewCf, EGG_KIND)
end

return EggCutscene
