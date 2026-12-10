-- Renders the hub's big leaderboards (server: World/WorldLeaderboards).
-- Each board part is tagged "WorldLeaderboard" with attributes
--   Stat     "mog" | "clout" | "ascensions"
--   Title    header text
--   Accent   Color3
--   Entries  JSON [{ u = userId, n = name, v = value }] (top 10)
-- The SurfaceGui is built here so avatar headshots
-- (Players:GetUserThumbnailAsync) load on the client. Boards that stream
-- out and back in are simply rebuilt.

local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Format = require(ReplicatedStorage.Shared.Format)

local ROWS = 10
local RANK_COLORS = {
	Color3.fromRGB(255, 215, 94),
	Color3.fromRGB(215, 225, 240),
	Color3.fromRGB(235, 150, 90),
}

local thumbnails: { [number]: string } = {}
local pending: { [number]: { ImageLabel } } = {}

local function headshot(userId: number, image: ImageLabel)
	if thumbnails[userId] then
		image.Image = thumbnails[userId]
		return
	end
	image.Image = ""
	if pending[userId] then
		table.insert(pending[userId], image)
		return
	end
	pending[userId] = { image }
	task.spawn(function()
		local ok, content = pcall(Players.GetUserThumbnailAsync, Players, userId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
		local waiting = pending[userId] or {}
		pending[userId] = nil
		if ok and type(content) == "string" then
			thumbnails[userId] = content
			for _, img in waiting do
				if img.Parent and img:GetAttribute("UserId") == userId then
					img.Image = content
				end
			end
		end
	end)
end

local function text(parent: Instance, props: { [string]: any }): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.3
	for key, value in props do
		(label :: any)[key] = value
	end
	label.Parent = parent
	return label
end

type Row = { frame: Frame, rank: TextLabel, avatar: ImageLabel, name: TextLabel, value: TextLabel }

local boards: { [BasePart]: { rows: { Row }, connection: RBXScriptConnection } } = {}

local function render(board: BasePart)
	local state = boards[board]
	if not state then
		return
	end
	local raw = board:GetAttribute("Entries")
	local entries = {}
	if type(raw) == "string" then
		local ok, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
		if ok and type(decoded) == "table" then
			entries = decoded
		end
	end
	local stat = board:GetAttribute("Stat")
	for i, row in state.rows do
		local entry = entries[i]
		if type(entry) == "table" and tonumber(entry.u) then
			local userId = tonumber(entry.u) :: number
			row.frame.Visible = true
			row.name.Text = tostring(entry.n or ("Player_" .. userId))
			local value = tonumber(entry.v) or 0
			row.value.Text = if stat == "ascensions" then ("x%d"):format(value) else Format.abbreviate(value)
			row.avatar:SetAttribute("UserId", userId)
			headshot(userId, row.avatar)
			local me = Players.LocalPlayer
			if me and userId == me.UserId then
				row.frame.BackgroundColor3 = Color3.fromRGB(70, 50, 100)
			else
				row.frame.BackgroundColor3 = Color3.fromRGB(34, 26, 50)
			end
		else
			row.frame.Visible = i == 1
			if i == 1 then
				row.name.Text = "be the first to mog"
				row.value.Text = "-"
				row.avatar.Image = ""
			end
		end
	end
end

local function build(board: Instance)
	if not board:IsA("BasePart") or boards[board] then
		return
	end
	local accent = board:GetAttribute("Accent")
	if typeof(accent) ~= "Color3" then
		accent = Color3.fromRGB(255, 77, 225)
	end

	local gui = Instance.new("SurfaceGui")
	gui.Name = "BoardGui"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 20
	gui.LightInfluence = 0
	gui.Brightness = 1.4
	gui.MaxDistance = 260
	gui.ResetOnSpawn = false

	local root = Instance.new("Frame")
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = Color3.new(1, 1, 1)
	root.BackgroundTransparency = 0.05
	root.Parent = gui
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new(accent:Lerp(Color3.new(0, 0, 0), 0.55), Color3.fromRGB(16, 12, 26))
	gradient.Rotation = 90
	gradient.Parent = root

	local title = text(root, {
		Text = tostring(board:GetAttribute("Title") or "LEADERBOARD"),
		Size = UDim2.fromScale(0.92, 0.1),
		Position = UDim2.fromScale(0.04, 0.02),
		TextColor3 = accent,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		TextStrokeTransparency = 0,
	})
	title.Name = "Title"
	text(root, {
		Text = "all servers · updates every minute",
		Size = UDim2.fromScale(0.92, 0.035),
		Position = UDim2.fromScale(0.04, 0.12),
		TextColor3 = Color3.fromRGB(200, 190, 220),
	})

	local list = Instance.new("Frame")
	list.BackgroundTransparency = 1
	list.Size = UDim2.fromScale(0.94, 0.8)
	list.Position = UDim2.fromScale(0.03, 0.17)
	list.Parent = root
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0.008, 0)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	local rows: { Row } = {}
	for i = 1, ROWS do
		local frame = Instance.new("Frame")
		frame.Name = "Row" .. i
		frame.LayoutOrder = i
		frame.Size = UDim2.fromScale(1, 0.092)
		frame.BackgroundColor3 = Color3.fromRGB(34, 26, 50)
		frame.BackgroundTransparency = 0.15
		local stroke = Instance.new("UIStroke")
		stroke.Color = accent
		stroke.Thickness = 2
		stroke.Transparency = 0.4
		stroke.Parent = frame
		frame.Visible = false
		frame.Parent = list
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.25, 0)
		corner.Parent = frame

		local rank = text(frame, {
			Text = "#" .. i,
			Size = UDim2.fromScale(0.13, 0.8),
			Position = UDim2.fromScale(0.01, 0.1),
			TextColor3 = RANK_COLORS[i] or Color3.fromRGB(235, 230, 245),
		})
		local avatar = Instance.new("ImageLabel")
		avatar.BackgroundColor3 = Color3.fromRGB(30, 24, 42)
		avatar.Size = UDim2.fromScale(0.13, 0.9)
		avatar.Position = UDim2.fromScale(0.15, 0.05)
		avatar.SizeConstraint = Enum.SizeConstraint.RelativeYY
		avatar.Parent = frame
		local avatarCorner = Instance.new("UICorner")
		avatarCorner.CornerRadius = UDim.new(0.5, 0)
		avatarCorner.Parent = avatar
		local name = text(frame, {
			Text = "",
			Size = UDim2.fromScale(0.44, 0.7),
			Position = UDim2.fromScale(0.27, 0.15),
			TextXAlignment = Enum.TextXAlignment.Left,
		})
		local value = text(frame, {
			Text = "",
			Size = UDim2.fromScale(0.26, 0.7),
			Position = UDim2.fromScale(0.72, 0.15),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = RANK_COLORS[1],
		})
		rows[i] = { frame = frame, rank = rank, avatar = avatar, name = name, value = value }
	end

	gui.Parent = board
	boards[board] = {
		rows = rows,
		connection = board:GetAttributeChangedSignal("Entries"):Connect(function()
			render(board)
		end),
	}
	render(board)
end

local function unbuild(board: Instance)
	local state = boards[board :: BasePart]
	if state then
		state.connection:Disconnect()
		boards[board :: BasePart] = nil
	end
end

for _, board in CollectionService:GetTagged("WorldLeaderboard") do
	task.spawn(build, board)
end
CollectionService:GetInstanceAddedSignal("WorldLeaderboard"):Connect(build)
CollectionService:GetInstanceRemovedSignal("WorldLeaderboard"):Connect(unbuild)

return {}
