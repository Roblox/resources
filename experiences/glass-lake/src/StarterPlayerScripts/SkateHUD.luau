--!strict
-- Keeps the skating screen clear, and shows nothing until the loading veil has cleared. Once the skater comes to a
-- stop, three small buttons fade in at the right edge. The skater figure opens the Skater window, for choosing a
-- skating style and trail color, fading other skaters' trails and clearing your own, and turning off the camera's
-- orbits, with the guide to the controls beside it. The folded map opens the World window, with the logical location
-- and the stations nearest first, each listing the other skaters nearest to it and with a button to fast travel or
-- skate there; until a player has seen it once, it pulses with a "Find a station" hint on their first stop or after
-- a few seconds' standing without opening it. The heart opens the Emotes window, whose tiles set the skater skating
-- a shape for their carving to draw (EmoteMenu). One window is open at a time, the world behind blurs while it is,
-- and it closes as soon as the skater moves off or you click outside it, unless it's the World window locked open
-- with the padlock in its title, which stays up unblurred to skate by. Inside a relic station, its name shows as
-- plain text in the bottom-right corner, under arrows pointing the way to the nearest other skaters, and a separate
-- button at the bottom opens its overhead view

local SkateHUD = {}
local started = false

function SkateHUD.start()
	if started then
		return
	end
	started = true

	local GuiService = game:GetService("GuiService")
	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")
	local TweenService = game:GetService("TweenService")
	local UserInputService = game:GetService("UserInputService")

	local CarveStyle = require(ReplicatedStorage:WaitForChild("CarveStyle"))
	local Stations = require(ReplicatedStorage:WaitForChild("Stations"))
	local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))
	local setCarveColor = ReplicatedStorage:WaitForChild("SetCarveColor") :: RemoteEvent
	local clearCarves = ReplicatedStorage:WaitForChild("ClearCarves") :: RemoteEvent
	local travelToStation = ReplicatedStorage:WaitForChild("TravelToStation") :: RemoteEvent
	local seenWorldHint = ReplicatedStorage:WaitForChild("SeenWorldHint") :: RemoteEvent

	local player = Players.LocalPlayer
	local playerScripts = player:WaitForChild("PlayerScripts")
	local Glass = require(playerScripts:WaitForChild("Glass"))
	local StationMap = require(playerScripts:WaitForChild("StationMap"))
	local CarveRenderer = require(playerScripts:WaitForChild("CarveRenderer"))
	local AutoPath = require(playerScripts:WaitForChild("AutoPath"))

	-- Horizontal speeds in studs/sec: under STOP_SPEED for STOP_DELAY seconds counts as stopped, and over
	-- MOVE_SPEED the skater is moving again. A released glide eases out slowly (SkateGlide), so the buttons come up
	-- while it's still drifting the last few studs rather than waiting for it to come fully to rest
	local STOP_SPEED = 3
	local STOP_DELAY = 0.25
	local MOVE_SPEED = 4

	local MARGIN = 24
	local BUTTON_SIZE = 44
	local BUTTON_GAP = 12
	-- Between the buttons' centers. They stack around the picture's vertical middle: Skater above, World in the middle,
	-- and Emotes below
	local BUTTON_STEP = BUTTON_SIZE + 4 + BUTTON_GAP
	-- Transparency of the smoked glass: windows over the blurred world, and buttons and chips over the open view
	local PANEL_GLASS = 0.38
	local BUTTON_GLASS = 0.4
	local CHIP_GLASS = 0.45
	-- Seconds standing still with the buttons showing, and the World window unopened, before its button calls itself out
	local HINT_DELAY = 5
	-- Seconds on screen, all told, after which the call to action counts as seen and is retired for good
	local HINT_SEEN_AFTER = 2
	local HINT_TEXT = "Find a station"
	local RIPPLE_PERIOD = 1.8
	local RIPPLE_GROWTH = 0.8 -- the ripple grows to this much wider than the button
	local RIPPLE_OPACITY = 0.8
	local RIPPLE_FADE_IN = 0.15 -- the share of each period the ripple takes to fade in
	-- The hint's canvas reaches this far right of the button's center, so the ripple isn't clipped
	local HINT_REACH = 46
	local PANEL_WIDTH = 300
	local LOCK_SIZE = 26
	local PADDING = 18
	local SKATER_INDENT = 28 -- skaters line up under their station's name, past its arrow
	local STATION_DISTANCE_WIDTH = 60
	local STATION_GO_WIDTH = 54
	-- How long the auto path pill lingers after the player's steering ends a path, and how it pops as it does
	local STOPPED_FLASH = 1.6
	local STOPPED_POP = 1.15
	local STOPPED_SETTLE = TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	local STATION_BUTTON_HEIGHT = 40
	-- Inside a station, the corner points the way to this many of the nearest other skaters
	local NEARBY_SKATERS = 3
	-- Every line in the corner is this tall, the station's name included, and the name's line is centered level with the
	-- station button
	local CORNER_LINE = 24
	local GUIDE_WIDTH = 270
	local GUIDE_GAP = 12
	local GUIDE_KEYS_WIDTH = 92
	local BLUR_SIZE = 12
	local SLIDE = 16
	-- A click or tap outside the open window closes it if it ends within this many pixels of where it started
	local CLICK_SLOP = 10
	local METERS_PER_STUD = 0.28 -- Roblox's own conversion
	local FADE = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	-- A choice sent to the server shows as selected until the server's attribute catches up, or this long
	local PENDING_TIMEOUT = 2
	-- How strongly other skaters' trails show, per option
	local OTHERS_FADE_NAMES = { "Full", "Soft", "Faint", "Off" }
	local OTHERS_FADES = { 1, 0.5, 0.2, 0 }
	local ROW_LABEL_WIDTH = 80
	-- Clearing your trails takes a second press within this many seconds
	local CLEAR_CONFIRM = 3
	local CLEAR_TEXT = "Clear my trails"

	-- Traveling hides the jump behind a frosted veil until the skater has arrived, or this many seconds pass
	local VEIL_IN = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	local VEIL_OUT = TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local TRAVEL_TIMEOUT = 4
	-- StationServer ignores a trip asked for within COOLDOWN (3 s) of the last, so a quick second trip waits behind the
	-- veil until it would be accepted
	local TRAVEL_COOLDOWN = 3.1
	local VEIL_COLOR = Color3.fromRGB(205, 222, 245)

	-- ReplicatedStorage.SkatingStyles comes from the animation session; the server defaults SkatingStyle to Graceful
	local DEFAULT_STYLE = "Graceful"

	type Style = { name: string, label: string, preview: string? }

	local camera = workspace.CurrentCamera

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "SkateHUDGui"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.Parent = player:WaitForChild("PlayerGui")

	-- The picture between the film camera's letterbox bars
	local picture = Instance.new("Frame")
	picture.Name = "Picture"
	picture.BackgroundTransparency = 1
	picture.Parent = screenGui

	local function applyLetterbox()
		local inset = (player:GetAttribute("LetterboxInset") :: number?) or 0
		picture.Position = UDim2.fromOffset(0, inset)
		picture.Size = UDim2.new(1, 0, 1, -2 * inset)
	end
	applyLetterbox()
	player:GetAttributeChangedSignal("LetterboxInset"):Connect(applyLetterbox)

	local function rootPart(): BasePart?
		local character = player.Character
		return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	end

	local function formatCoordinate(value: number): string
		local rounded = math.round(value)
		local grouped = tostring(math.abs(rounded)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
		if grouped:sub(1, 1) == "," then
			grouped = grouped:sub(2)
		end
		return (if rounded < 0 then "-" else "") .. grouped
	end

	local function formatDistance(studs: number): string
		local meters = studs * METERS_PER_STUD
		if meters < 999.5 then
			return string.format("%d m", math.round(meters))
		end
		return string.format("%.1f km", meters / 1000)
	end

	-- Room around a canvas's glass so its edge isn't clipped
	local function canvasPadding(group: CanvasGroup)
		local padding = Instance.new("UIPadding")
		padding.PaddingTop = UDim.new(0, 2)
		padding.PaddingBottom = UDim.new(0, 2)
		padding.PaddingLeft = UDim.new(0, 2)
		padding.PaddingRight = UDim.new(0, 2)
		padding.Parent = group
	end

	-- The windows the edge buttons open, one at a time
	type Window = "Skater" | "World" | "Emote"
	type EdgeButton = { group: CanvasGroup, disc: TextButton, edge: UIStroke }

	-- A small glass disc at the right edge, `slot` steps from the middle, in a canvas so it fades as one
	local function edgeButton(name: string, slot: number): EdgeButton
		local group = Instance.new("CanvasGroup")
		group.Name = name
		group.AnchorPoint = Vector2.new(1, 0.5)
		group.Position = UDim2.new(1, -MARGIN, 0.5, slot * BUTTON_STEP)
		group.Size = UDim2.fromOffset(BUTTON_SIZE + 4, BUTTON_SIZE + 4)
		group.BackgroundTransparency = 1
		group.GroupTransparency = 1
		group.Visible = false
		group.Parent = picture
		local disc = Instance.new("TextButton")
		disc.AnchorPoint = Vector2.new(0.5, 0.5)
		disc.Position = UDim2.fromScale(0.5, 0.5)
		disc.Size = UDim2.fromOffset(BUTTON_SIZE, BUTTON_SIZE)
		disc.Text = ""
		disc.AutoButtonColor = false
		local edge = Glass.frost(disc, BUTTON_GLASS, UDim.new(0.5, 0))
		disc.Parent = group
		return { group = group, disc = disc, edge = edge }
	end

	-- A white line through `points`, given in pixels from the center of a parent `size` pixels square. They're placed
	-- as fractions of the parent, since a Path2D's pixel offsets ignore UIScale
	local function polyline(parent: GuiObject, size: number, points: { Vector2 }, closed: boolean): Path2D
		local path = Instance.new("Path2D")
		path.Color3 = Glass.WHITE
		path.Thickness = 2
		path.Closed = closed
		local controls = {}
		for i, point in points do
			controls[i] = Path2DControlPoint.new(UDim2.fromScale(0.5 + point.X / size, 0.5 + point.Y / size))
		end
		path:SetControlPoints(controls)
		path.Parent = parent
		return path
	end

	local buttons: { [Window]: EdgeButton } = {
		Skater = edgeButton("SkaterButton", -1),
		World = edgeButton("WorldButton", 0),
		Emote = edgeButton("EmoteButton", 1),
	}

	-- The script's top level is close to Luau's limit of 200 locals, so pieces only needed while building the UI are
	-- scoped in do blocks, and related pieces are kept together in tables

	-- The Skater button: a head and shoulders
	do
		local skaterButton = buttons.Skater.disc
		Glass.circle(skaterButton, 8, Glass.WHITE, 0).Position = UDim2.new(0.5, 0, 0.5, -6)
		local shoulders = Glass.circle(skaterButton, 16, Glass.WHITE, 0)
		shoulders.Size = UDim2.fromOffset(16, 9)
		shoulders.Position = UDim2.new(0.5, 0, 0.5, 6)
	end

	-- The Emotes button: a heart
	do
		local points = {}
		for i = 0, 31 do
			local t = i / 32 * 2 * math.pi
			local x = 16 * math.sin(t) ^ 3
			local y = 13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)
			-- 18 pixels across, centered, with up on the screen
			table.insert(points, Vector2.new(x * 0.56, -(y + 2.5) * 0.56))
		end
		polyline(buttons.Emote.disc, BUTTON_SIZE, points, true)
	end

	-- The World button: a map folded in three, its panels zigzagging
	do
		local worldButton = buttons.World.disc
		local fold = 11 / 3
		polyline(worldButton, BUTTON_SIZE, {
			Vector2.new(-11, -7.5),
			Vector2.new(-fold, -9.5),
			Vector2.new(fold, -7.5),
			Vector2.new(11, -9.5),
			Vector2.new(11, 7.5),
			Vector2.new(fold, 9.5),
			Vector2.new(-fold, 7.5),
			Vector2.new(-11, 9.5),
		}, true)
		polyline(worldButton, BUTTON_SIZE, { Vector2.new(-fold, -9.5), Vector2.new(-fold, 7.5) }, false)
		polyline(worldButton, BUTTON_SIZE, { Vector2.new(fold, -7.5), Vector2.new(fold, 9.5) }, false)
	end

	-- The World button's call to action: a ripple spreading from it and a "Find a station" chip beside it, in a canvas
	-- of their own beneath the button's, which would clip the ripple
	local hint = Instance.new("CanvasGroup")
	hint.Name = "MenuHint"
	hint.AnchorPoint = Vector2.new(1, 0.5)
	hint.Position = UDim2.new(1, -(MARGIN + (BUTTON_SIZE + 4) / 2) + HINT_REACH, 0.5, 0)
	hint.Size = UDim2.fromOffset(260, 110)
	hint.BackgroundTransparency = 1
	hint.GroupTransparency = 1
	hint.ZIndex = 0
	hint.Visible = false
	hint.Parent = picture

	local ripple = Glass.circle(hint, BUTTON_SIZE, Glass.WHITE, 1)
	ripple.Position = UDim2.new(1, -HINT_REACH, 0.5, 0)
	local rippleStroke = Instance.new("UIStroke")
	rippleStroke.Color = Glass.WHITE
	rippleStroke.Thickness = 1.5
	rippleStroke.Parent = ripple

	do
		local hintChip = Instance.new("Frame")
		hintChip.AnchorPoint = Vector2.new(1, 0.5)
		hintChip.Position = UDim2.new(1, -(HINT_REACH + BUTTON_SIZE / 2 + 12), 0.5, 0)
		hintChip.Size = UDim2.fromOffset(0, 28)
		hintChip.AutomaticSize = Enum.AutomaticSize.X
		Glass.frost(hintChip, BUTTON_GLASS, UDim.new(0.5, 0))
		local hintPadding = Instance.new("UIPadding")
		hintPadding.PaddingLeft = UDim.new(0, 12)
		hintPadding.PaddingRight = UDim.new(0, 12)
		hintPadding.Parent = hintChip
		local hintLabel = Glass.text(hintChip, HINT_TEXT, 13, Glass.WHITE, Enum.Font.GothamBold)
		hintLabel.Size = UDim2.fromScale(0, 1)
		hintLabel.AutomaticSize = Enum.AutomaticSize.X
		hintChip.Parent = hint
	end

	-- The windows open beside the buttons, sliding in as they fade
	local menuX = -(MARGIN + BUTTON_SIZE + 12)
	local menuShownAt = UDim2.new(1, menuX, 0.5, 0)
	local menuHiddenAt = UDim2.new(1, menuX + SLIDE, 0.5, 0)

	-- A canvas for one window, so the window fades as one, and the scale that fits it to short screens
	type Menu = { canvas: CanvasGroup, fit: UIScale }
	local function menuCanvas(name: string): Menu
		local canvas = Instance.new("CanvasGroup")
		canvas.Name = name
		canvas.AnchorPoint = Vector2.new(1, 0.5)
		canvas.Position = menuHiddenAt
		canvas.Size = UDim2.fromOffset(PANEL_WIDTH, 0)
		canvas.AutomaticSize = Enum.AutomaticSize.Y
		canvas.BackgroundTransparency = 1
		canvas.GroupTransparency = 1
		canvas.Visible = false
		canvas.Parent = picture
		local scale = Instance.new("UIScale")
		scale.Parent = canvas
		canvasPadding(canvas)
		return { canvas = canvas, fit = scale }
	end

	-- A titled glass window filling a canvas; its sections stack inside. Returns the window and its title
	local function window(canvas: CanvasGroup, title: string): (Frame, TextLabel)
		local frame = Instance.new("Frame")
		frame.Name = title
		frame.Size = UDim2.fromScale(1, 0)
		frame.AutomaticSize = Enum.AutomaticSize.Y
		Glass.frost(frame, PANEL_GLASS, UDim.new(0, 20))
		local padding = Instance.new("UIPadding")
		padding.PaddingTop = UDim.new(0, PADDING)
		padding.PaddingBottom = UDim.new(0, PADDING)
		padding.PaddingLeft = UDim.new(0, PADDING)
		padding.PaddingRight = UDim.new(0, PADDING)
		padding.Parent = frame
		local layout = Instance.new("UIListLayout")
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, 16)
		layout.Parent = frame
		local heading = Glass.text(frame, title, 15, Glass.WHITE, Enum.Font.GothamBold)
		heading.LayoutOrder = 0
		frame.Parent = canvas
		return frame, heading
	end

	local menus: { [Window]: Menu } = {
		Skater = menuCanvas("SkaterMenu"),
		World = menuCanvas("WorldMenu"),
		Emote = menuCanvas("EmoteMenu"),
	}
	local skaterWindow = window(menus.Skater.canvas, "Skater")
	local worldWindow, worldHeading = window(menus.World.canvas, "World")

	-- The Emotes window: a tile for each ice emote, built by EmoteMenu into the window's inner width
	do
		local emoteWindow = window(menus.Emote.canvas, "Emotes")
		require(playerScripts:WaitForChild("EmoteMenu")).build(emoteWindow, PANEL_WIDTH - 4 - 2 * PADDING)
	end

	-- A padlock at the end of the World window's title. Locked, the window stays open while the skater moves, so it can
	-- be skated by
	local lockButton = Instance.new("TextButton")
	lockButton.Name = "Lock"
	lockButton.AnchorPoint = Vector2.new(1, 0.5)
	lockButton.Position = UDim2.fromScale(1, 0.5)
	lockButton.Size = UDim2.fromOffset(LOCK_SIZE, LOCK_SIZE)
	lockButton.Text = ""
	lockButton.AutoButtonColor = false
	local lockEdge = Glass.frost(lockButton, CHIP_GLASS, UDim.new(0.5, 0))
	lockButton.Parent = worldHeading
	local lockBody = Instance.new("Frame")
	lockBody.AnchorPoint = Vector2.new(0.5, 0.5)
	lockBody.Position = UDim2.fromScale(0.5, 0.5 + 2.5 / LOCK_SIZE)
	lockBody.Size = UDim2.fromScale(10 / LOCK_SIZE, 7 / LOCK_SIZE)
	lockBody.BorderSizePixel = 0
	do
		local lockBodyCorner = Instance.new("UICorner")
		lockBodyCorner.CornerRadius = UDim.new(0.25, 0)
		lockBodyCorner.Parent = lockBody
	end
	lockBody.Parent = lockButton
	-- The shackle closes into the body when locked; unlocked, it lifts clear on one side
	local shackleClosed = polyline(lockButton, LOCK_SIZE, {
		Vector2.new(-3, 0.5),
		Vector2.new(-3, -2.5),
		Vector2.new(-2.1, -4.6),
		Vector2.new(0, -5.5),
		Vector2.new(2.1, -4.6),
		Vector2.new(3, -2.5),
		Vector2.new(3, 0.5),
	}, false)
	local shackleOpen = polyline(lockButton, LOCK_SIZE, {
		Vector2.new(-3, 0.5),
		Vector2.new(-3, -4),
		Vector2.new(-2.1, -6.1),
		Vector2.new(0, -7),
		Vector2.new(2.1, -6.1),
		Vector2.new(3, -4),
		Vector2.new(3, -3),
	}, false)

	local function section(parent: Frame, title: string, order: number): (Frame, TextLabel)
		local frame = Instance.new("Frame")
		frame.Name = title
		frame.BackgroundTransparency = 1
		frame.Size = UDim2.fromScale(1, 0)
		frame.AutomaticSize = Enum.AutomaticSize.Y
		frame.LayoutOrder = order
		local layout = Instance.new("UIListLayout")
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, 8)
		layout.Parent = frame
		local header = Glass.text(frame, string.upper(title), 11, Glass.SOFT, Enum.Font.GothamBold)
		header.LayoutOrder = 0
		frame.Parent = parent
		return frame, header
	end

	-- Style: one card per style with its preview
	local styleSection = section(skaterWindow, "Style", 1)
	styleSection.Visible = false

	local styleGrid = Instance.new("Frame")
	styleGrid.BackgroundTransparency = 1
	styleGrid.Size = UDim2.fromScale(1, 0)
	styleGrid.AutomaticSize = Enum.AutomaticSize.Y
	styleGrid.LayoutOrder = 1
	styleGrid.Parent = styleSection
	do
		local gridLayout = Instance.new("UIGridLayout")
		gridLayout.CellSize = UDim2.new(0.5, -4, 0, 78)
		gridLayout.CellPadding = UDim2.fromOffset(8, 8)
		gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
		gridLayout.Parent = styleGrid
	end

	-- Trail: a row of swatches and the chosen color's name, how other skaters' trails show, and clearing your own
	local colorSection = section(skaterWindow, "Trail", 2)
	local swatchRow = Instance.new("Frame")
	swatchRow.BackgroundTransparency = 1
	swatchRow.Size = UDim2.new(1, 0, 0, 26)
	swatchRow.LayoutOrder = 1
	swatchRow.Parent = colorSection
	do
		local swatchLayout = Instance.new("UIListLayout")
		swatchLayout.FillDirection = Enum.FillDirection.Horizontal
		swatchLayout.HorizontalFlex = Enum.UIFlexAlignment.SpaceBetween
		swatchLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		swatchLayout.SortOrder = Enum.SortOrder.LayoutOrder
		swatchLayout.Parent = swatchRow
	end
	local colorName = Glass.text(colorSection, "", 12, Glass.SOFT, Enum.Font.GothamMedium)
	colorName.TextXAlignment = Enum.TextXAlignment.Center
	colorName.LayoutOrder = 2

	-- A labelled row of options; returns the options and a function that shows one as chosen
	local function optionRow(
		parent: Frame,
		label: string,
		choices: { string },
		order: number,
		onPick: (number) -> ()
	): (Frame, (number) -> ())
		local row = Instance.new("Frame")
		row.BackgroundTransparency = 1
		row.Size = UDim2.new(1, 0, 0, 28)
		row.LayoutOrder = order
		row.Parent = parent
		local text = Glass.text(row, label, 12, Glass.SOFT, Enum.Font.GothamMedium)
		text.Size = UDim2.new(0, ROW_LABEL_WIDTH, 1, 0)
		local options, choose = Glass.segmented(row, choices, onPick)
		options.Position = UDim2.fromOffset(ROW_LABEL_WIDTH, 0)
		options.Size = UDim2.new(1, -ROW_LABEL_WIDTH, 1, 0)
		return options, choose
	end

	do
		local othersFade, chooseOthersFade = optionRow(colorSection, "Others", OTHERS_FADE_NAMES, 3, function(i)
			CarveRenderer.setOthersOpacity(OTHERS_FADES[i])
		end)
		othersFade.Name = "OthersFade"
		chooseOthersFade(1)
	end

	local clearButton, clearLabel = Glass.button(colorSection, CLEAR_TEXT)
	clearButton.Name = "ClearTrails"
	clearButton.LayoutOrder = 4

	-- Camera: whether FilmCamera slowly circles a skater who's been standing idle, or who AutoPath is skating to a
	-- station, through the IdleOrbit and AutoPathOrbit attributes
	do
		local cameraSection = section(skaterWindow, "Camera", 3)
		for order, setting in { { "Orbit on idle", "IdleOrbit" }, { "Orbit on path", "AutoPathOrbit" } } do
			local options, choose = optionRow(cameraSection, setting[1], { "On", "Off" }, order, function(i)
				player:SetAttribute(setting[2], i == 1)
			end)
			options.Name = setting[2]
			choose(if player:GetAttribute(setting[2]) == false then 2 else 1)
		end
	end

	-- Location
	local locationValue =
		Glass.text(section(worldWindow, "Location", 1), "0 , 0", 18, Glass.WHITE, Enum.Font.GothamBold)
	locationValue.LayoutOrder = 1

	-- Stations, nearest first: an arrow toward each (relative to where the camera faces), how far it is, and a button
	-- to go there, with the other skaters whose nearest station it is listed beneath it
	local stationsSection = section(worldWindow, "Stations", 2)

	-- The buttons either fast travel there from anywhere, or skate there by themselves with AutoPath. The picker above
	-- the list sets which, and the note under it says how
	type TravelMode = "Fast" | "Auto"
	local travelMode: TravelMode = "Auto"
	do
		local picker, choose = Glass.segmented(stationsSection, { "Fast travel", "Auto path" }, function(i)
			travelMode = if i == 1 then "Fast" else "Auto"
		end)
		picker.Name = "TravelMode"
		picker.LayoutOrder = 1
		choose(2)
	end
	-- Both notes sit in the same place and only the current mode's shows, so the space they take is always the longer
	-- one's and switching modes doesn't resize the window
	local travelNotes: { [TravelMode]: TextLabel } = {}
	local travelNoteStroke = 0
	do
		local holder = Instance.new("Frame")
		holder.BackgroundTransparency = 1
		holder.Size = UDim2.fromScale(1, 0)
		holder.AutomaticSize = Enum.AutomaticSize.Y
		holder.LayoutOrder = 2
		holder.Parent = stationsSection
		local notes: { [TravelMode]: string } = {
			Fast = "Pick a station to <b>fast travel</b> straight there.",
			Auto = "Pick a station to <b>skate there</b> by itself. Steer to take over.",
		}
		for mode, text in notes do
			local note = Glass.text(holder, text, 12, Glass.SOFT, Enum.Font.GothamMedium)
			note.Size = UDim2.fromScale(1, 0)
			note.AutomaticSize = Enum.AutomaticSize.Y
			note.TextWrapped = true
			note.RichText = true
			note.TextYAlignment = Enum.TextYAlignment.Top
			travelNoteStroke = note.TextStrokeTransparency
			travelNotes[mode] = note
		end
	end
	local function showTravelNote()
		for mode, note in travelNotes do
			local shown = mode == travelMode
			note.TextTransparency = if shown then 0 else 1
			-- Glass text keeps a faint outline even with its text transparent
			note.TextStrokeTransparency = if shown then travelNoteStroke else 1
		end
	end
	showTravelNote()
	local pickStation: (index: number) -> ()

	local function arrow(parent: Instance): Frame
		local holder = Instance.new("Frame")
		holder.BackgroundTransparency = 1
		holder.AnchorPoint = Vector2.new(0, 0.5)
		holder.Position = UDim2.fromScale(0, 0.5)
		holder.Size = UDim2.fromOffset(18, 18)
		local function bar(x: number, y: number, length: number, rotation: number)
			local stroke = Instance.new("Frame")
			stroke.AnchorPoint = Vector2.new(0.5, 0.5)
			stroke.Position = UDim2.fromOffset(x, y)
			stroke.Size = UDim2.fromOffset(2, length)
			stroke.Rotation = rotation
			stroke.BackgroundColor3 = Glass.ICE
			stroke.BorderSizePixel = 0
			stroke.Parent = holder
		end
		-- A shaft with a chevron head, pointing up (straight ahead)
		bar(9, 9.5, 11, 0)
		bar(6.1, 7.4, 9, 40)
		bar(11.9, 7.4, 9, -40)
		holder.Parent = parent
		return holder
	end

	type StationRow = { frame: Frame, arrow: Frame, distance: TextLabel, go: TextButton, goLabel: TextLabel }
	local stationRows: { StationRow } = {}
	for i, station in Stations.LIST do
		local row = Instance.new("Frame")
		row.BackgroundTransparency = 1
		row.Size = UDim2.new(1, 0, 0, 24)
		row.LayoutOrder = i * 100
		row.Parent = stationsSection
		local name = Glass.text(row, station.name, 13, Glass.WHITE, Enum.Font.GothamBold)
		name.Position = UDim2.fromOffset(SKATER_INDENT, 0)
		name.Size = UDim2.new(1, -(SKATER_INDENT + STATION_DISTANCE_WIDTH + STATION_GO_WIDTH + 8), 1, 0)
		name.TextTruncate = Enum.TextTruncate.AtEnd
		local distance = Glass.text(row, "", 12, Glass.SOFT, Enum.Font.GothamMedium)
		distance.AnchorPoint = Vector2.new(1, 0)
		distance.Position = UDim2.new(1, -(STATION_GO_WIDTH + 8), 0, 0)
		distance.Size = UDim2.new(0, STATION_DISTANCE_WIDTH, 1, 0)
		distance.TextXAlignment = Enum.TextXAlignment.Right
		local go, goLabel = Glass.button(row, "Go", STATION_GO_WIDTH)
		go.Name = "Go"
		go.AnchorPoint = Vector2.new(1, 0.5)
		go.Position = UDim2.fromScale(1, 0.5)
		go.Size = UDim2.fromOffset(STATION_GO_WIDTH, 24)
		goLabel.TextSize = 12
		go.Activated:Connect(function()
			pickStation(i)
		end)
		stationRows[i] = { frame = row, arrow = arrow(row), distance = distance, go = go, goLabel = goLabel }
	end

	-- Rows for the skaters under each station, made as more skaters need them
	type SkaterRow = { frame: Frame, name: TextLabel }
	local skaterRows: { SkaterRow } = {}
	local function skaterRow(index: number): SkaterRow
		local existing = skaterRows[index]
		if existing then
			return existing
		end
		local row = Instance.new("Frame")
		row.BackgroundTransparency = 1
		row.Size = UDim2.new(1, 0, 0, 18)
		row.Parent = stationsSection
		local name = Glass.text(row, "", 12, Glass.SOFT, Enum.Font.GothamMedium)
		name.Position = UDim2.fromOffset(SKATER_INDENT, 0)
		name.Size = UDim2.new(1, -SKATER_INDENT, 1, 0)
		name.TextTruncate = Enum.TextTruncate.AtEnd
		local created = { frame = row, name = name }
		skaterRows[index] = created
		return created
	end

	-- Guide: a one-page summary of what a skater can do, to the left of the Skater window and shown along with it
	local guide = Instance.new("CanvasGroup")
	guide.Name = "Guide"
	guide.AnchorPoint = Vector2.new(1, 0.5)
	guide.Size = UDim2.fromOffset(GUIDE_WIDTH, 0)
	guide.AutomaticSize = Enum.AutomaticSize.Y
	guide.BackgroundTransparency = 1
	guide.GroupTransparency = 1
	guide.Visible = false
	guide.Parent = picture
	canvasPadding(guide)
	local guideFit = Instance.new("UIScale")
	guideFit.Parent = guide

	-- The guide's right edge sits just left of the Skater window, which shrinks by its own scale on short screens
	local function guidePosition(slide: number): UDim2
		return UDim2.new(1, menuX - (PANEL_WIDTH + GUIDE_GAP) * menus.Skater.fit.Scale + slide, 0.5, 0)
	end
	guide.Position = guidePosition(SLIDE)

	local guideGlass = Instance.new("Frame")
	guideGlass.Size = UDim2.fromScale(1, 0)
	guideGlass.AutomaticSize = Enum.AutomaticSize.Y
	Glass.frost(guideGlass, PANEL_GLASS, UDim.new(0, 20))
	guideGlass.Parent = guide
	do
		local guidePadding = Instance.new("UIPadding")
		guidePadding.PaddingTop = UDim.new(0, PADDING)
		guidePadding.PaddingBottom = UDim.new(0, PADDING)
		guidePadding.PaddingLeft = UDim.new(0, PADDING)
		guidePadding.PaddingRight = UDim.new(0, PADDING)
		guidePadding.Parent = guideGlass
		local guideLayout = Instance.new("UIListLayout")
		guideLayout.SortOrder = Enum.SortOrder.LayoutOrder
		guideLayout.Padding = UDim.new(0, 10)
		guideLayout.Parent = guideGlass
	end
	Glass.text(guideGlass, "GUIDE", 11, Glass.SOFT, Enum.Font.GothamBold).LayoutOrder = 0

	do
		local function keyChip(parent: Instance, key: string, order: number)
			local chip = Instance.new("Frame")
			chip.Size = UDim2.fromOffset(0, 20)
			chip.AutomaticSize = Enum.AutomaticSize.X
			chip.LayoutOrder = order
			Glass.frost(chip, CHIP_GLASS, UDim.new(0, 6))
			local padding = Instance.new("UIPadding")
			padding.PaddingLeft = UDim.new(0, 7)
			padding.PaddingRight = UDim.new(0, 7)
			padding.Parent = chip
			local label = Glass.text(chip, key, 11, Glass.WHITE, Enum.Font.GothamBold)
			label.Size = UDim2.fromScale(0, 1)
			label.AutomaticSize = Enum.AutomaticSize.X
			chip.Parent = parent
		end

		local function guideRow(keys: { string }, action: string, order: number)
			local row = Instance.new("Frame")
			row.BackgroundTransparency = 1
			row.Size = UDim2.new(1, 0, 0, 22)
			row.LayoutOrder = order
			local chips = Instance.new("Frame")
			chips.BackgroundTransparency = 1
			chips.Size = UDim2.new(0, GUIDE_KEYS_WIDTH, 1, 0)
			chips.Parent = row
			local chipLayout = Instance.new("UIListLayout")
			chipLayout.FillDirection = Enum.FillDirection.Horizontal
			chipLayout.VerticalAlignment = Enum.VerticalAlignment.Center
			chipLayout.Padding = UDim.new(0, 4)
			chipLayout.SortOrder = Enum.SortOrder.LayoutOrder
			chipLayout.Parent = chips
			for i, key in keys do
				keyChip(chips, key, i)
			end
			local label = Glass.text(row, action, 12, Glass.WHITE, Enum.Font.GothamMedium)
			label.Position = UDim2.fromOffset(GUIDE_KEYS_WIDTH + 8, 0)
			label.Size = UDim2.new(1, -(GUIDE_KEYS_WIDTH + 8), 1, 0)
			row.Parent = guideGlass
		end

		if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
			guideRow({ "Stick" }, "Skate", 1)
			guideRow({ "Jump" }, "Jump", 2)
			guideRow({ "Drag" }, "Turn the camera", 3)
		else
			guideRow({ "WASD" }, "Skate", 1)
			guideRow({ "Shift" }, "Sprint", 2)
			guideRow({ "Space" }, "Jump", 3)
			guideRow({ "Q", "E" }, "Turn (or right-drag)", 4)
			guideRow({ "Scroll" }, "Zoom", 5)
		end
	end

	-- Keeps each window, and the guide beside the Skater window, inside the picture on short screens
	local function fitWindow(menu: Menu)
		local natural = menu.canvas.AbsoluteSize.Y / menu.fit.Scale
		if natural <= 0 then
			return
		end
		local scale = math.clamp((picture.AbsoluteSize.Y - 2 * MARGIN) / natural, 0.5, 1)
		if math.abs(scale - menu.fit.Scale) > 0.01 then
			menu.fit.Scale = scale
			if menu == menus.Skater then
				guideFit.Scale = scale
				guide.Position = guidePosition(if guide.GroupTransparency < 0.5 then 0 else SLIDE)
			end
		end
	end
	local function fitWindows()
		for _, menu in menus do
			fitWindow(menu)
		end
	end
	for _, menu in menus do
		menu.canvas:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitWindows)
	end
	picture:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitWindows)

	-- The frosted veil that covers a jump between stations
	local veil = Instance.new("Frame")
	veil.Name = "TravelVeil"
	veil.Size = UDim2.fromScale(1, 1)
	veil.BackgroundColor3 = VEIL_COLOR
	veil.BackgroundTransparency = 1
	veil.BorderSizePixel = 0
	veil.ZIndex = 10
	veil.Visible = false
	veil.Parent = screenGui

	-- Station button: at the bottom whenever the skater is inside a relic station, opening its overhead view
	local stationGroup = Instance.new("CanvasGroup")
	stationGroup.Name = "StationButton"
	stationGroup.AnchorPoint = Vector2.new(0.5, 1)
	stationGroup.Position = UDim2.new(0.5, 0, 1, -MARGIN)
	stationGroup.Size = UDim2.fromOffset(0, STATION_BUTTON_HEIGHT)
	stationGroup.AutomaticSize = Enum.AutomaticSize.XY
	stationGroup.BackgroundTransparency = 1
	stationGroup.GroupTransparency = 1
	stationGroup.Visible = false
	stationGroup.Parent = picture
	canvasPadding(stationGroup)

	local stationButton = Instance.new("TextButton")
	stationButton.Text = ""
	stationButton.AutoButtonColor = false
	stationButton.Size = UDim2.fromOffset(0, STATION_BUTTON_HEIGHT)
	stationButton.AutomaticSize = Enum.AutomaticSize.X
	Glass.frost(stationButton, BUTTON_GLASS, UDim.new(0.5, 0))
	stationButton.Parent = stationGroup
	do
		local stationButtonPadding = Instance.new("UIPadding")
		stationButtonPadding.PaddingLeft = UDim.new(0, 12)
		stationButtonPadding.PaddingRight = UDim.new(0, 18)
		stationButtonPadding.Parent = stationButton
		local stationButtonLayout = Instance.new("UIListLayout")
		stationButtonLayout.FillDirection = Enum.FillDirection.Horizontal
		stationButtonLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		stationButtonLayout.Padding = UDim.new(0, 10)
		stationButtonLayout.SortOrder = Enum.SortOrder.LayoutOrder
		stationButtonLayout.Parent = stationButton

		-- An icy ring and dot
		local stationIcon = Instance.new("Frame")
		stationIcon.BackgroundTransparency = 1
		stationIcon.Size = UDim2.fromOffset(16, 16)
		stationIcon.LayoutOrder = 1
		stationIcon.Parent = stationButton
		local stationRing = Glass.circle(stationIcon, 14, Glass.ICE, 1)
		local stationRingStroke = Instance.new("UIStroke")
		stationRingStroke.Color = Glass.ICE
		stationRingStroke.Thickness = 1.5
		stationRingStroke.Parent = stationRing
		Glass.circle(stationIcon, 4, Glass.ICE, 0)
	end

	do
		local label = Glass.text(stationButton, "Overhead view", 14, Glass.WHITE, Enum.Font.GothamBold)
		label.Size = UDim2.fromScale(0, 1)
		label.AutomaticSize = Enum.AutomaticSize.X
		label.LayoutOrder = 2
	end

	-- The station's name, as plain text in the picture's bottom-right corner, while the skater is inside it. Above it, a
	-- line for each of the nearest other skaters: an arrow their way, their name, and how far, nearest first
	local stationNameGroup = Instance.new("CanvasGroup")
	stationNameGroup.Name = "StationName"
	stationNameGroup.AnchorPoint = Vector2.new(1, 1)
	stationNameGroup.Position = UDim2.new(1, -MARGIN, 1, -(MARGIN + (STATION_BUTTON_HEIGHT - CORNER_LINE) / 2))
	stationNameGroup.AutomaticSize = Enum.AutomaticSize.XY
	stationNameGroup.BackgroundTransparency = 1
	stationNameGroup.GroupTransparency = 1
	stationNameGroup.Visible = false
	stationNameGroup.Parent = picture
	canvasPadding(stationNameGroup)
	do
		local layout = Instance.new("UIListLayout")
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
		layout.Parent = stationNameGroup
	end

	type SkaterPointer = { frame: Frame, arrow: Frame, name: TextLabel, distance: TextLabel }
	local skaterPointers: { SkaterPointer } = {}
	for i = 1, NEARBY_SKATERS do
		local frame = Instance.new("Frame")
		frame.BackgroundTransparency = 1
		frame.Size = UDim2.fromOffset(0, CORNER_LINE)
		frame.AutomaticSize = Enum.AutomaticSize.X
		frame.LayoutOrder = i
		frame.Visible = false
		local layout = Instance.new("UIListLayout")
		layout.FillDirection = Enum.FillDirection.Horizontal
		layout.VerticalAlignment = Enum.VerticalAlignment.Center
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, 8)
		layout.Parent = frame
		-- A layout keeps its own children upright, so the arrow turns inside a holder of its own
		local holder = Instance.new("Frame")
		holder.BackgroundTransparency = 1
		holder.Size = UDim2.fromOffset(18, 18)
		holder.LayoutOrder = 1
		holder.Parent = frame
		local pointer = arrow(holder)
		local name = Glass.text(frame, "", 13, Glass.WHITE, Enum.Font.GothamBold)
		name.Size = UDim2.fromScale(0, 1)
		name.AutomaticSize = Enum.AutomaticSize.X
		name.LayoutOrder = 2
		local distance = Glass.text(frame, "", 12, Glass.SOFT, Enum.Font.GothamMedium)
		distance.Size = UDim2.fromScale(0, 1)
		distance.AutomaticSize = Enum.AutomaticSize.X
		distance.LayoutOrder = 3
		frame.Parent = stationNameGroup
		skaterPointers[i] = { frame = frame, arrow = pointer, name = name, distance = distance }
	end

	local stationName = Glass.text(stationNameGroup, "", 16, Glass.WHITE, Enum.Font.GothamBold)
	stationName.Size = UDim2.fromOffset(0, CORNER_LINE)
	stationName.AutomaticSize = Enum.AutomaticSize.X
	stationName.LayoutOrder = NEARBY_SKATERS + 1

	-- While AutoPath skates the player to a station or along an ice emote, a pill in the station button's place says
	-- where and how far, or which emote, its arrow pointing the way; pressing it hands control back. When the player's
	-- own steering ends the path, the pill stays until stoppedUntil to say so, its Stop turned to Stopped
	local autoPill: {
		group: CanvasGroup,
		scale: UIScale,
		edge: UIStroke,
		label: TextLabel,
		arrow: Frame,
		stop: TextLabel,
		stoppedUntil: number,
	}
	do
		local group = Instance.new("CanvasGroup")
		group.Name = "AutoPath"
		group.AnchorPoint = Vector2.new(0.5, 1)
		group.Position = UDim2.new(0.5, 0, 1, -MARGIN)
		group.Size = UDim2.fromOffset(0, STATION_BUTTON_HEIGHT)
		group.AutomaticSize = Enum.AutomaticSize.XY
		group.BackgroundTransparency = 1
		group.GroupTransparency = 1
		group.Visible = false
		group.Parent = picture
		canvasPadding(group)
		local scale = Instance.new("UIScale")
		scale.Parent = group
		local button = Instance.new("TextButton")
		button.Text = ""
		button.AutoButtonColor = false
		button.Size = UDim2.fromOffset(0, STATION_BUTTON_HEIGHT)
		button.AutomaticSize = Enum.AutomaticSize.X
		local edge = Glass.frost(button, BUTTON_GLASS, UDim.new(0.5, 0))
		button.Parent = group
		local padding = Instance.new("UIPadding")
		padding.PaddingLeft = UDim.new(0, 12)
		padding.PaddingRight = UDim.new(0, 18)
		padding.Parent = button
		local layout = Instance.new("UIListLayout")
		layout.FillDirection = Enum.FillDirection.Horizontal
		layout.VerticalAlignment = Enum.VerticalAlignment.Center
		layout.Padding = UDim.new(0, 10)
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Parent = button
		local pointer = arrow(button)
		pointer.LayoutOrder = 1
		local label = Glass.text(button, "", 14, Glass.WHITE, Enum.Font.GothamBold)
		label.Size = UDim2.fromScale(0, 1)
		label.AutomaticSize = Enum.AutomaticSize.X
		label.LayoutOrder = 2
		local stop = Glass.text(button, "Stop", 12, Glass.SOFT, Enum.Font.GothamMedium)
		stop.Size = UDim2.fromScale(0, 1)
		stop.AutomaticSize = Enum.AutomaticSize.X
		stop.LayoutOrder = 3
		button.Activated:Connect(function()
			AutoPath.stop()
		end)
		autoPill = {
			group = group,
			scale = scale,
			edge = edge,
			label = label,
			arrow = pointer,
			stop = stop,
			stoppedUntil = 0,
		}
	end

	-- Steering ends a path for good; the pill pops and its Stop turns to Stopped, in the station icon's ice, so the
	-- player sees it was their steering that ended it
	AutoPath.changed:Connect(function(index: number?, reason: string?)
		if index then
			autoPill.stoppedUntil = 0
		elseif reason == "steered" then
			autoPill.stoppedUntil = os.clock() + STOPPED_FLASH
			autoPill.stop.Text = "Stopped"
			autoPill.stop.TextColor3 = Glass.ICE
			autoPill.stop.Font = Enum.Font.GothamBold
			autoPill.label.TextTransparency = 0.45
			autoPill.edge.Color = Glass.ICE
			autoPill.edge.Transparency = 0
			autoPill.scale.Scale = STOPPED_POP
			TweenService:Create(autoPill.scale, STOPPED_SETTLE, { Scale = 1 }):Play()
		end
	end)

	local currentStation: number? = nil

	-- Style cards, built once ReplicatedStorage.SkatingStyles exists
	type StyleCard = { style: Style, edge: UIStroke }
	local styleCards: { StyleCard } = {}
	local pendingStyle: string? = nil
	local pendingStyleAt = 0

	local function chosenStyle(): string
		local current = (player:GetAttribute("SkatingStyle") :: string?) or DEFAULT_STYLE
		if pendingStyle and (pendingStyle == current or os.clock() - pendingStyleAt > PENDING_TIMEOUT) then
			pendingStyle = nil
		end
		return pendingStyle or current
	end

	local function showStyle()
		local chosen = chosenStyle()
		for _, card in styleCards do
			local selected = card.style.name == chosen
			card.edge.Thickness = if selected then 2 else 1
			card.edge.Transparency = if selected then 0 else 0.35
			local fade = card.edge:FindFirstChildOfClass("UIGradient")
			if fade then
				fade.Enabled = not selected
			end
		end
	end

	-- SkatingStyles lists style names in ORDER and keeps each style in styles[name], with a displayName and
	-- preview image; previews are rendered separately, so a style may not have one yet
	local function readStyles(module: ModuleScript): { Style }
		local styles: { Style } = {}
		local ok, data: any = pcall(require, module)
		if not ok or type(data) ~= "table" or type(data.ORDER) ~= "table" or type(data.styles) ~= "table" then
			warn("SkateHUD: couldn't read SkatingStyles", data)
			return styles
		end
		for _, name in data.ORDER do
			local entry = data.styles[name]
			if type(name) ~= "string" or type(entry) ~= "table" then
				continue
			end
			table.insert(styles, {
				name = name,
				label = if type(entry.displayName) == "string" then entry.displayName else name,
				preview = if type(entry.preview) == "string" and entry.preview ~= "" then entry.preview else nil,
			})
		end
		return styles
	end

	local function buildStyles(styles: { Style })
		for i, style in styles do
			local card = Instance.new("TextButton")
			card.Name = style.name
			card.Text = ""
			card.AutoButtonColor = false
			card.LayoutOrder = i
			local edge = Glass.frost(card, BUTTON_GLASS, UDim.new(0, 12))
			if style.preview then
				local image = Instance.new("ImageLabel")
				image.BackgroundTransparency = 1
				image.Size = UDim2.fromScale(1, 1)
				image.Image = style.preview
				image.ScaleType = Enum.ScaleType.Crop
				local corner = Instance.new("UICorner")
				corner.CornerRadius = UDim.new(0, 12)
				corner.Parent = image
				image.Parent = card
			end
			-- The name sits on a dark fade so it reads over any preview
			local shade = Instance.new("Frame")
			shade.AnchorPoint = Vector2.new(0, 1)
			shade.Position = UDim2.fromScale(0, 1)
			shade.Size = UDim2.new(1, 0, 0, 30)
			shade.BackgroundColor3 = Glass.SHADE
			shade.BorderSizePixel = 0
			local shadeCorner = Instance.new("UICorner")
			shadeCorner.CornerRadius = UDim.new(0, 12)
			shadeCorner.Parent = shade
			local shadeFade = Instance.new("UIGradient")
			shadeFade.Rotation = 90
			shadeFade.Transparency = NumberSequence.new(1, 0.45)
			shadeFade.Parent = shade
			shade.Parent = card
			local name = Glass.text(card, style.label, 13, Glass.WHITE, Enum.Font.GothamBold)
			name.AnchorPoint = Vector2.new(0, 1)
			name.Position = UDim2.new(0, 10, 1, -6)
			name.Size = UDim2.new(1, -20, 0, 16)
			card.Activated:Connect(function()
				pendingStyle, pendingStyleAt = style.name, os.clock()
				local remote = ReplicatedStorage:FindFirstChild("SetSkatingStyle")
				if remote and remote:IsA("RemoteEvent") then
					remote:FireServer(style.name)
				end
				showStyle()
			end)
			card.Parent = styleGrid
			table.insert(styleCards, { style = style, edge = edge })
		end
		styleSection.Visible = #styles > 0
		showStyle()
	end

	local function watchStyles()
		local module = ReplicatedStorage:FindFirstChild("SkatingStyles")
		if module and module:IsA("ModuleScript") then
			buildStyles(readStyles(module))
			return
		end
		local connection: RBXScriptConnection
		connection = ReplicatedStorage.ChildAdded:Connect(function(child)
			if child.Name == "SkatingStyles" and child:IsA("ModuleScript") then
				connection:Disconnect()
				buildStyles(readStyles(child))
			end
		end)
	end
	watchStyles()
	player:GetAttributeChangedSignal("SkatingStyle"):Connect(showStyle)

	-- Color swatches
	local swatchRings: { UIStroke } = {}
	local pendingColor: number? = nil
	local pendingColorAt = 0

	local function chosenColor(): number
		local current = (player:GetAttribute("CarveColor") :: number?) or CarveStyle.DEFAULT_COLOR
		if pendingColor and (pendingColor == current or os.clock() - pendingColorAt > PENDING_TIMEOUT) then
			pendingColor = nil
		end
		return pendingColor or current
	end

	local function showColor()
		local chosen = chosenColor()
		for i, swatchRing in swatchRings do
			swatchRing.Transparency = if i == chosen then 0 else 1
		end
		local entry = CarveStyle.PALETTE[chosen]
		colorName.Text = if entry then entry.name else ""
	end

	for i, entry in CarveStyle.PALETTE do
		local swatch = Instance.new("TextButton")
		swatch.Name = entry.name
		swatch.Text = ""
		swatch.AutoButtonColor = false
		swatch.LayoutOrder = i
		swatch.Size = UDim2.fromOffset(22, 22)
		swatch.BackgroundColor3 = entry.color
		swatch.BorderSizePixel = 0
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.5, 0)
		corner.Parent = swatch
		local swatchRing = Instance.new("UIStroke")
		swatchRing.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		swatchRing.Color = Glass.WHITE
		swatchRing.Thickness = 2
		swatchRing.Parent = swatch
		swatch.Activated:Connect(function()
			pendingColor, pendingColorAt = i, os.clock()
			setCarveColor:FireServer(i)
			showColor()
		end)
		swatch.Parent = swatchRow
		table.insert(swatchRings, swatchRing)
	end
	showColor()
	player:GetAttributeChangedSignal("CarveColor"):Connect(showColor)

	-- The first press asks for confirmation; a second press soon after clears every trail you've carved here
	local clearArmedAt: number? = nil
	clearButton.Activated:Connect(function()
		local now = os.clock()
		if clearArmedAt and now - clearArmedAt <= CLEAR_CONFIRM then
			clearArmedAt = nil
			clearCarves:FireServer()
			clearLabel.Text = "Trails cleared"
			task.delay(1.5, function()
				if not clearArmedAt then
					clearLabel.Text = CLEAR_TEXT
				end
			end)
			return
		end
		clearArmedAt = now
		clearLabel.Text = "Press again to clear"
		task.delay(CLEAR_CONFIRM, function()
			if clearArmedAt == now then
				clearArmedAt = nil
				clearLabel.Text = CLEAR_TEXT
			end
		end)
	end)

	-- Showing and hiding. Each fade remembers its generation so a stale one doesn't hide something reshown since
	local blur = Instance.new("BlurEffect")
	blur.Name = "MenuBlur"
	blur.Size = 0
	blur.Enabled = false
	blur.Parent = camera

	local openWindow: Window? = nil
	-- Locked open, the World window stays up while the skater moves or clicks elsewhere, without blurring the world
	local worldLocked = false
	local guideShown = false
	local guideGeneration = 0
	local traveling = false
	-- The hint calls the World button out right away until it has been seen through one stop; after that it waits
	-- for HINT_DELAY. Opening the World window settles it until the skater moves off. It's retired for good, saved by
	-- PlayerSettings as the WorldHintSeen attribute, once World has been opened or the hint has been on screen for
	-- HINT_SEEN_AFTER by the end of a stop, and it waits for that attribute to load before ever showing
	local buttonShown = false
	local firstStop = true
	local hintSeenThisStop = false
	local worldOpenedThisStop = false
	local hintShownFor = 0
	local hintRetired = false

	local function retireHint()
		if hintRetired then
			return
		end
		hintRetired = true
		if player:GetAttribute("WorldHintSeen") ~= true then
			seenWorldHint:FireServer()
		end
	end

	-- Fades a canvas in or out, sliding it between two positions if they're given
	local function fader(group: CanvasGroup, shownAt: UDim2?, hiddenAt: UDim2?): (boolean) -> ()
		local shown = false
		local generation = 0
		return function(value: boolean)
			if value == shown then
				return
			end
			shown = value
			generation += 1
			local mine = generation
			group.Visible = true
			local goal: { [string]: any } = { GroupTransparency = if value then 0 else 1 }
			if shownAt and hiddenAt then
				goal.Position = if value then shownAt else hiddenAt
			end
			local tween = TweenService:Create(group, FADE, goal)
			tween.Completed:Connect(function()
				if mine == generation and not value then
					group.Visible = false
				end
			end)
			tween:Play()
		end
	end

	-- Each window's button fade and window fade, by window
	local fadeButtons: { [Window]: (boolean) -> () } = {}
	local showMenus: { [Window]: (boolean) -> () } = {}
	for name, button in buttons do
		fadeButtons[name] = fader(button.group)
		showMenus[name] = fader(menus[name].canvas, menuShownAt, menuHiddenAt)
	end
	local setHintShown = fader(hint)
	local setStationButtonShown = fader(stationGroup)
	local setStationNameShown = fader(stationNameGroup)
	local setAutoPillShown = fader(autoPill.group)

	local function setButtonShown(value: boolean)
		if value == buttonShown then
			return
		end
		buttonShown = value
		if not value then
			if hintShownFor >= HINT_SEEN_AFTER then
				retireHint()
			end
			firstStop = firstStop and not hintSeenThisStop
			hintSeenThisStop = false
			worldOpenedThisStop = false
		end
		for _, fade in fadeButtons do
			fade(value)
		end
	end

	-- The guide slides in beside the Skater window; its position follows that window's scale, so it's tweened here
	local function showGuide(value: boolean)
		if value == guideShown then
			return
		end
		guideShown = value
		guideGeneration += 1
		local generation = guideGeneration
		guide.Visible = true
		local tween = TweenService:Create(guide, FADE, {
			GroupTransparency = if value then 0 else 1,
			Position = guidePosition(if value then 0 else SLIDE),
		})
		tween.Completed:Connect(function()
			if generation == guideGeneration and not value then
				guide.Visible = false
			end
		end)
		tween:Play()
	end
	local updatePanel: () -> ()

	-- The world blurs behind whichever window is open
	local blurGeneration = 0
	local function updateBlur()
		local wanted = openWindow ~= nil and not (openWindow == "World" and worldLocked)
		blurGeneration += 1
		local generation = blurGeneration
		blur.Enabled = true
		local tween = TweenService:Create(blur, FADE, { Size = if wanted then BLUR_SIZE else 0 })
		tween.Completed:Connect(function()
			if generation == blurGeneration and not wanted then
				blur.Enabled = false
			end
		end)
		tween:Play()
	end

	-- Opens one window, closing the others, or closes them all with nil
	local function setOpen(target: Window?)
		if target == openWindow then
			return
		end
		openWindow = target
		worldOpenedThisStop = worldOpenedThisStop or target == "World"
		if target == "World" then
			retireHint()
		end
		if target == "Skater" then
			showStyle()
			showColor()
		elseif target == "World" then
			updatePanel()
		end
		for name, show in showMenus do
			show(target == name)
			buttons[name].edge.Transparency = if target == name then 0 else 0.35
		end
		showGuide(target == "Skater")
		updateBlur()
	end

	local lastTravelRequest = -math.huge

	local function travelTo(index: number)
		local target = Stations.LIST[index]
		if traveling or not target then
			return
		end
		traveling = true
		AutoPath.stop()
		setOpen(nil)
		setButtonShown(false)
		setStationButtonShown(false)
		setStationNameShown(false)
		veil.Visible = true
		local cover = TweenService:Create(veil, VEIL_IN, { BackgroundTransparency = 0 })
		cover.Completed:Connect(function()
			local wait = lastTravelRequest + TRAVEL_COOLDOWN - os.clock()
			if wait > 0 then
				task.wait(wait)
			end
			lastTravelRequest = os.clock()
			travelToStation:FireServer(index)
			local startedAt = os.clock()
			while os.clock() - startedAt < TRAVEL_TIMEOUT do
				local root = rootPart()
				if root and Stations.offset(root.Position, target).Magnitude <= Stations.RADIUS then
					break
				end
				task.wait()
			end
			-- A moment for the new surroundings to settle before they're revealed
			task.wait(0.3)
			local reveal = TweenService:Create(veil, VEIL_OUT, { BackgroundTransparency = 1 })
			reveal.Completed:Connect(function()
				veil.Visible = false
			end)
			reveal:Play()
			traveling = false
		end)
		cover:Play()
	end

	-- A station row's button: fast travel there, or start or stop skating there by itself
	function pickStation(index: number)
		if travelMode == "Fast" then
			if currentStation ~= index then
				travelTo(index)
			end
		elseif AutoPath.target() == index then
			AutoPath.stop()
		else
			AutoPath.start(index)
		end
	end

	stationButton.Activated:Connect(function()
		local station = if currentStation then Stations.LIST[currentStation] else nil
		if station then
			setOpen(nil)
			StationMap.open(station)
		end
	end)

	type Nearby = { name: string, distance: number }

	-- Degrees clockwise from where the camera faces to a flat offset, for the arrows pointing at stations
	local function bearing(offset: Vector3): number
		local look = camera.CFrame.LookVector
		local forward = Vector3.new(look.X, 0, look.Z)
		forward = if forward.Magnitude > 1e-3 then forward.Unit else Vector3.new(0, 0, -1)
		return math.deg(math.atan2(offset:Dot(forward:Cross(Vector3.yAxis)), offset:Dot(forward)))
	end

	-- Points the corner's lines at the nearest other skaters, measured to their nearest equivalent position across the
	-- world's seam
	local function updateSkaterPointers(from: Vector3)
		local nearby: { { name: string, offset: Vector3 } } = {}
		for _, other in Players:GetPlayers() do
			local character = other.Character
			local root = if other ~= player and character
				then character:FindFirstChild("HumanoidRootPart") :: BasePart?
				else nil
			if root then
				local offset = root.Position - from
				offset += World.seamShift(offset)
				table.insert(nearby, { name = other.DisplayName, offset = Vector3.new(offset.X, 0, offset.Z) })
			end
		end
		table.sort(nearby, function(a, b)
			return a.offset.Magnitude < b.offset.Magnitude
		end)
		for i, pointer in skaterPointers do
			local skater = nearby[i]
			pointer.frame.Visible = skater ~= nil
			if skater then
				pointer.name.Text = skater.name
				pointer.distance.Text = formatDistance(skater.offset.Magnitude)
				pointer.arrow.Rotation = bearing(skater.offset)
			end
		end
	end

	-- Every station, nearest first, each followed by the other skaters whose nearest station it is (nearest to it first);
	-- distances are measured to the nearest equivalent position across the world's seam
	local function updateStations(from: Vector3)
		local skatersAt: { [number]: { Nearby } } = {}
		for _, other in Players:GetPlayers() do
			local character = other.Character
			local root = if other ~= player and character
				then character:FindFirstChild("HumanoidRootPart") :: BasePart?
				else nil
			if root then
				local nearest, nearestDistance = 1, math.huge
				for i, station in Stations.LIST do
					local distance = Stations.offset(root.Position, station).Magnitude
					if distance < nearestDistance then
						nearest, nearestDistance = i, distance
					end
				end
				local list = skatersAt[nearest] or {}
				table.insert(list, { name = other.DisplayName, distance = nearestDistance })
				skatersAt[nearest] = list
			end
		end

		local offsets: { Vector3 } = {}
		local order: { number } = {}
		for i, station in Stations.LIST do
			offsets[i] = Stations.offset(from, station)
			table.insert(order, i)
		end
		table.sort(order, function(a, b)
			return offsets[a].Magnitude < offsets[b].Magnitude
		end)

		local fastTravel = travelMode == "Fast"
		showTravelNote()
		local pathTo = AutoPath.target()
		local used = 0
		for rank, i in order do
			local row, offset = stationRows[i], offsets[i]
			local here = i == currentStation
			row.frame.LayoutOrder = rank * 100
			row.distance.Text = if here then "Here" else formatDistance(offset.Magnitude)
			row.arrow.Visible = not here
			row.arrow.Rotation = bearing(offset)
			row.go.Visible = not here
			row.goLabel.Text = if fastTravel then "Travel" elseif pathTo == i then "Stop" else "Go"
			row.goLabel.TextColor3 = if not fastTravel and pathTo == i then Glass.ICE else Glass.WHITE
			local skaters = skatersAt[i]
			if skaters then
				table.sort(skaters, function(a, b)
					return a.distance < b.distance
				end)
				for k, skater in skaters do
					used += 1
					local skaterLine = skaterRow(used)
					skaterLine.frame.LayoutOrder = rank * 100 + k
					skaterLine.name.Text = skater.name
					skaterLine.frame.Visible = true
				end
			end
		end
		for k = used + 1, #skaterRows do
			skaterRows[k].frame.Visible = false
		end
	end

	function updatePanel()
		local x = (player:GetAttribute("LogicalX") :: number?) or 0
		local z = (player:GetAttribute("LogicalZ") :: number?) or 0
		locationValue.Text = formatCoordinate(x * METERS_PER_STUD) .. "  ,  " .. formatCoordinate(z * METERS_PER_STUD)
		local root = rootPart()
		if root then
			updateStations(root.Position)
		end
	end

	-- The station's name and its overhead view button follow whichever station the skater is in, and hide in the map
	-- view, which names the station itself, and while traveling
	local function updateStation(root: BasePart?)
		local station: Stations.Station?, index: number? = nil, nil
		if root then
			station, index = Stations.at(root.Position)
		end
		currentStation = index
		local inside = station ~= nil and not StationMap.isOpen() and not traveling
		if station and stationName.Text ~= station.name then
			stationName.Text = station.name
		end
		if inside and root then
			updateSkaterPointers(root.Position)
		end
		setStationNameShown(inside)
		-- AutoPath's pill takes the button's place until the path ends, which it does on arriving inside a station, and
		-- while it lingers to say the player's steering ended it
		local pathPill = AutoPath.active() or os.clock() < autoPill.stoppedUntil
		setStationButtonShown(inside and not pathPill)
	end

	for name, button in buttons do
		button.disc.Activated:Connect(function()
			setOpen(if openWindow == name then nil else name)
		end)
	end

	local function showLock()
		local color = if worldLocked then Glass.ICE else Glass.SOFT
		lockBody.BackgroundColor3 = color
		shackleClosed.Color3 = color
		shackleOpen.Color3 = color
		shackleClosed.Visible = worldLocked
		shackleOpen.Visible = not worldLocked
		lockEdge.Transparency = if worldLocked then 0 else 0.35
	end
	showLock()

	-- Unlocking while skating lets the window close on the next frame, as it would have
	lockButton.Activated:Connect(function()
		worldLocked = not worldLocked
		showLock()
		updateBlur()
	end)

	-- Clicking or tapping outside the open window closes it. Presses on buttons are left to the buttons, and drags,
	-- like turning the camera by touch, don't count
	local pressedAt: { [any]: Vector2 } = {}

	-- Touches each keep their own input object; the mouse button is keyed by its type
	local function pressKey(input: InputObject): any
		return if input.UserInputType == Enum.UserInputType.Touch then input else input.UserInputType
	end

	-- Input positions start below the top bar, which this GUI's coordinates include
	local function screenPoint(input: InputObject): Vector2
		return Vector2.new(input.Position.X, input.Position.Y) + GuiService:GetGuiInset()
	end

	local function covers(object: GuiObject, point: Vector2): boolean
		local offset = point - object.AbsolutePosition
		return offset.X >= 0
			and offset.Y >= 0
			and offset.X <= object.AbsoluteSize.X
			and offset.Y <= object.AbsoluteSize.Y
	end

	local function overOpenMenu(point: Vector2): boolean
		return (openWindow ~= nil and covers(menus[openWindow].canvas, point))
			or (openWindow == "Skater" and covers(guide, point))
	end

	UserInputService.InputBegan:Connect(function(input, processed)
		local press = input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		if press and not processed and openWindow and not overOpenMenu(screenPoint(input)) then
			pressedAt[pressKey(input)] = screenPoint(input)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		local key = pressKey(input)
		local start = pressedAt[key]
		pressedAt[key] = nil
		if start and (screenPoint(input) - start).Magnitude <= CLICK_SLOP then
			if not (openWindow == "World" and worldLocked) then
				setOpen(nil)
			end
		end
	end)

	local stillFor = 0

	RunService.RenderStepped:Connect(function(dt)
		-- Nothing shows until LoadingVeil has cleared, so the first stop's hint comes once the world can be seen
		local loading = player:GetAttribute("LoadingVeil") == true
		local root = rootPart()
		updateStation(if loading then nil else root)
		if not root or loading or StationMap.isOpen() or traveling then
			AutoPath.stop()
			setAutoPillShown(false)
			setOpen(nil)
			setButtonShown(false)
			setHintShown(false)
			stillFor = 0
			return
		end

		local pathTo = AutoPath.target()
		local emote = AutoPath.emote()
		setAutoPillShown(pathTo ~= nil or emote ~= nil or os.clock() < autoPill.stoppedUntil)
		if pathTo or emote then
			if pathTo then
				local destination = Stations.LIST[pathTo]
				local offset = Stations.offset(root.Position, destination)
				autoPill.label.Text = "Skating to " .. destination.name .. "  ·  " .. formatDistance(offset.Magnitude)
				autoPill.arrow.Rotation = bearing(offset)
			elseif emote then
				autoPill.label.Text = emote.caption
				local way = player:GetAttribute("AutoPath")
				if typeof(way) == "Vector3" then
					autoPill.arrow.Rotation = bearing(way)
				end
			end
			autoPill.label.TextTransparency = 0
			autoPill.stop.Text = "Stop"
			autoPill.stop.TextColor3 = Glass.SOFT
			autoPill.stop.Font = Enum.Font.GothamMedium
			autoPill.edge.Color = Glass.WHITE
			autoPill.edge.Transparency = 0.35
		end

		local velocity = root.AssemblyLinearVelocity
		local speed = Vector2.new(velocity.X, velocity.Z).Magnitude
		stillFor = if speed < STOP_SPEED then stillFor + dt else 0

		if speed > MOVE_SPEED then
			setOpen(if openWindow == "World" and worldLocked then "World" else nil)
			setButtonShown(false)
		elseif stillFor >= STOP_DELAY then
			setButtonShown(true)
		end

		local wantHint = buttonShown
			and not hintRetired
			and player:GetAttribute("WorldHintSeen") == false
			and not openWindow
			and not worldOpenedThisStop
			and (firstStop or stillFor >= HINT_DELAY)
		hintSeenThisStop = hintSeenThisStop or wantHint
		if wantHint then
			hintShownFor += dt
		end
		setHintShown(wantHint)
		if hint.Visible then
			local phase = (os.clock() % RIPPLE_PERIOD) / RIPPLE_PERIOD
			local size = BUTTON_SIZE * (1 + RIPPLE_GROWTH * (1 - (1 - phase) ^ 2))
			local fadeIn = math.sin(math.min(phase / RIPPLE_FADE_IN, 1) * math.pi / 2)
			ripple.Size = UDim2.fromOffset(size, size)
			rippleStroke.Transparency = 1 - RIPPLE_OPACITY * fadeIn * (1 - phase)
		end

		if openWindow == "World" then
			updatePanel()
		end
	end)
end

return SkateHUD
