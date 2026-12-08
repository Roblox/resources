--!strict
-- The Emotes window's contents: a tile for each ice emote, drawing its shape, and a note on how they work. Picking one
-- sets the skater tracing it from where they stand, laid out to read upright from where the camera faces
-- (AutoPath.trace); the window closes as they move off, as it does whenever the skater moves.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local IceEmotes = require(ReplicatedStorage:WaitForChild("IceEmotes"))
local Glass = require(script.Parent:WaitForChild("Glass"))
local AutoPath = require(script.Parent:WaitForChild("AutoPath"))

local TILE_HEIGHT = 58
local TILE_GAP = 8
local TILE_GLASS = 0.5 -- as Glass.button's
local TILE_INSET = 10 -- pixels between a tile's edge and its shape
-- Points kept per stroke in a tile's drawing
local PREVIEW_POINTS = 40
local NOTE = "Your skater skates the shape from where you stand, and your carving draws it. Steer to stop."

local player = Players.LocalPlayer

local EmoteMenu = {}

local function perform(emote: IceEmotes.Emote)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local look = workspace.CurrentCamera.CFrame.LookVector
	local heading = Vector3.new(look.X, 0, look.Z)
	heading = if heading.Magnitude > 1e-3 then heading.Unit else Vector3.new(0, 0, -1)
	AutoPath.trace(emote, root.Position, heading)
end

-- Draws the emote's strokes into a tile, fitted inside its inset and kept in proportion. Points are placed as fractions
-- of the tile, since a Path2D's pixel offsets ignore UIScale
local function drawShape(tile: GuiObject, emote: IceEmotes.Emote, width: number, height: number)
	local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
	for _, stroke in emote.strokes do
		for _, point in stroke do
			minX, maxX = math.min(minX, point.X), math.max(maxX, point.X)
			minY, maxY = math.min(minY, point.Y), math.max(maxY, point.Y)
		end
	end
	local scale = math.min((width - 2 * TILE_INSET) / (maxX - minX), (height - 2 * TILE_INSET) / (maxY - minY))
	local centerX, centerY = (minX + maxX) / 2, (minY + maxY) / 2
	for _, stroke in emote.strokes do
		local controls = {}
		local step = math.max(1, #stroke / PREVIEW_POINTS)
		local i = 1
		while i <= #stroke do
			local point = stroke[math.floor(i)]
			-- Away from the camera is up the tile
			local x = 0.5 + (point.X - centerX) * scale / width
			local y = 0.5 - (point.Y - centerY) * scale / height
			table.insert(controls, Path2DControlPoint.new(UDim2.fromScale(x, y)))
			i += step
		end
		local last = stroke[#stroke]
		table.insert(
			controls,
			Path2DControlPoint.new(
				UDim2.fromScale(0.5 + (last.X - centerX) * scale / width, 0.5 - (last.Y - centerY) * scale / height)
			)
		)
		local path = Instance.new("Path2D")
		path.Color3 = Glass.WHITE
		path.Thickness = 1.5
		path:SetControlPoints(controls)
		path.Parent = tile
	end
end

-- Fills `section` (the Emotes window, `width` pixels wide inside) with the emote tiles and their note
function EmoteMenu.build(section: Frame, width: number)
	local grid = Instance.new("Frame")
	grid.Name = "Emotes"
	grid.BackgroundTransparency = 1
	grid.Size = UDim2.fromScale(1, 0)
	grid.AutomaticSize = Enum.AutomaticSize.Y
	grid.LayoutOrder = 1
	grid.Parent = section
	local layout = Instance.new("UIGridLayout")
	-- A pixel narrower than an exact third, so rounding never pushes the third tile onto the next row
	layout.CellSize = UDim2.new(1 / 3, -math.ceil(TILE_GAP * 2 / 3) - 1, 0, TILE_HEIGHT)
	layout.CellPadding = UDim2.fromOffset(TILE_GAP, TILE_GAP)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid
	local tileWidth = (width - 2 * TILE_GAP) / 3
	for i, emote in IceEmotes.LIST do
		local tile = Instance.new("TextButton")
		tile.Name = emote.name
		tile.Text = ""
		tile.AutoButtonColor = false
		tile.LayoutOrder = i
		Glass.frost(tile, TILE_GLASS, UDim.new(0, 12))
		drawShape(tile, emote, tileWidth, TILE_HEIGHT)
		tile.Activated:Connect(function()
			perform(emote)
		end)
		tile.Parent = grid
	end
	local note = Glass.text(section, NOTE, 12, Glass.SOFT, Enum.Font.GothamMedium)
	note.Size = UDim2.fromScale(1, 0)
	note.AutomaticSize = Enum.AutomaticSize.Y
	note.TextWrapped = true
	note.LayoutOrder = 2
end

return EmoteMenu
