-- The battle UI's look in one place: its colours, faces, sizes and the builders that every part of the battle's
-- screen and the field's panels use (panels, text, bars, portraits), so a change of style is one change here. The
-- look is one identity, "gilded storybook": near-opaque ink panels in a
-- bevelled gold frame with corner rivets (tools/ui/paint_ui.py), a cream band on the chosen row, a white glove
-- cursor, and one heavy serif family, Merriweather, for every word and number. Pixel pieces (the frames, the glove,
-- the icons, the badges, the brackets, the portraits) draw at a whole number of screen pixels an art pixel, near the
-- battle sprites' own size: about 2 times UiKit.scale, rounded (UiKit.artPixels), and they follow the scale as it
-- changes.
--
-- Sizes are the UI's tokens (UiKit.SIZE): pixels of a 1080-row screen.
-- A ScreenGui's contents are laid out in those units inside UiKit.scaled's frame, whose UIScale
-- (UiKit.scale) gives every piece the same share of any screen; a layer placed in screen pixels (the big words,
-- the damage numbers' billboards) multiplies by UiKit.scale itself (UiKit.px).
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")

local Shared = ReplicatedStorage.GameShared
local SharedConstants = require(Shared.Constants)
local SharedTypes = require(Shared.Types)
local UiArt = require(Shared.UiArt) :: SharedTypes.UiArt
local Portraits = require(Shared.Portraits) :: SharedTypes.Portraits
local SpritePose = require(Shared.SpritePose)
local Sprites = require(Shared.Sprites) :: SharedTypes.Sprites
local BattleData = require(Shared.Battle.BattleData)
local BattleActors = require(script.Parent.BattleActors)
local Constants = require(script.Constants)
local Types = require(script.Types)

export type KeyHint = Types.KeyHint

-- Sizes a pixel piece for the scale of the moment.
type PixelFit = (piece: ImageLabel) -> ()

-- A part of a row of key hints: a cap or a verb, and the gap after it.
type KeyRowPart = { item: GuiObject, after: number }

-- What ContentProvider preloads: a content id, or an instance whose content it fetches.
type Preloadable = string | Instance

local ASSET_URI_PREFIX = SharedConstants.ASSET_URI_PREFIX
-- The image inside a portrait's box (portraitArt).
local PORTRAIT_ART_NAME = "Art"

local IMAGES = Constants.IMAGES
local ITEM_ICONS = Constants.ITEM_ICONS
local SIZE = Constants.SIZE

local UiKit = {}

UiKit.GOLD = Constants.GOLD
UiKit.TEXT = Constants.TEXT
UiKit.DIM = Constants.DIM
UiKit.PANEL = Constants.PANEL
UiKit.INK = Constants.INK
UiKit.CREAM = Constants.CREAM
UiKit.PARTY = Constants.PARTY
UiKit.FOE = Constants.FOE
UiKit.PAINT = Constants.PAINT
UiKit.SIZE = SIZE
UiKit.TIMING = Constants.TIMING
UiKit.BODY = Constants.BODY
UiKit.STRONG = Constants.STRONG
UiKit.SHOUT = Constants.SHOUT
UiKit.Z = Constants.Z

-- The scale: the viewport's rows over 1080, held between Constants.SCALE_MIN and Constants.SCALE_MAX.
-- Read again whenever the viewport changes.
UiKit.scale = 1

local listeners: { [number]: Types.ScaleListener } = {}
local nextListener = 0
local watched: RBXScriptConnection? = nil

local function measure()
	local camera = workspace.CurrentCamera
	local rows = if camera then camera.ViewportSize.Y else 1080
	local scale = math.clamp(rows / 1080, Constants.SCALE_MIN, Constants.SCALE_MAX)
	if scale ~= UiKit.scale then
		UiKit.scale = scale
		for _, listener in listeners do
			listener(scale)
		end
	end
end

local function watch()
	if watched then
		watched:Disconnect()
	end
	local camera = workspace.CurrentCamera
	watched = if camera then camera:GetPropertyChangedSignal("ViewportSize"):Connect(measure) else nil
	measure()
end
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watch)
watch()

-- Calls `listener(scale)` each time the scale changes; returns the function that stops it.
function UiKit.onScale(listener: Types.ScaleListener): Types.StopListening
	nextListener += 1
	local id = nextListener
	listeners[id] = listener
	return function()
		listeners[id] = nil
	end
end

-- Units to screen pixels, for a layer outside any scaled frame.
function UiKit.px(units: number): number
	return units * UiKit.scale
end

-- Screen pixels for one art pixel of the UI's pixel pieces: ART_PIXEL times the scale, rounded to a whole number,
-- so that every art pixel draws as wide as the next (Pixelated). In units, for a piece inside a scaled frame:
-- UiKit.artUnits.
function UiKit.artPixels(): number
	return math.max(1, math.round(SIZE.ART_PIXEL * UiKit.scale))
end

function UiKit.artUnits(): number
	return UiKit.artPixels() / UiKit.scale
end

-- Where a GUI object (a scaled frame, a panel) stands in the viewport, in screen pixels: its top-left corner in
-- WorldToViewportPoint's space and its size. A ScreenGui that keeps to the safe area (CoreUISafeInsets) starts
-- under Roblox's top bar, and AbsolutePosition counts from under the bar whatever the ScreenGui, while a viewport
-- point counts from the window's top: GuiService's inset joins the two.
function UiKit.area(item: GuiObject): (Vector2, Vector2)
	local inset = GuiService:GetGuiInset()
	return item.AbsolutePosition + inset, item.AbsoluteSize
end

-- The size in units of the scaled frame `root`, and whether it is a short screen: under COMPACT_ROWS units tall (a
-- phone on its side is about 430 to 520 at the smallest scale; a tablet or a full window is 1000 or more). On a short
-- screen the turn column ends higher and the defence's pads stand lower and clear of the party's rows.
function UiKit.units(root: GuiObject): Vector2
	return root.AbsoluteSize / UiKit.scale
end

function UiKit.compact(root: GuiObject): boolean
	return UiKit.units(root).Y < Constants.COMPACT_ROWS
end

-- Where the right column (the party's rows, the command list) starts under the frame's top, in units: SIZE.TOP, under
-- the settings gear; on a compact screen COMPACT_TOP, where the gear stands in the top bar instead (Settings) and
-- every row of height counts.
function UiKit.top(root: GuiObject): number
	return if UiKit.compact(root) then Constants.COMPACT_TOP else UiKit.SIZE.TOP
end

-- A point in screen pixels (WorldToViewportPoint's) as an offset inside the scaled frame `root`.
function UiKit.at(root: GuiObject, point: Vector2 | Vector3): UDim2
	local origin = UiKit.area(root)
	return UDim2.fromOffset((point.X - origin.X) / UiKit.scale, (point.Y - origin.Y) / UiKit.scale)
end

-- The size in units of `value` at TextSize `size` in `font`, wrapped at `width` units: TextService's own measure,
-- taken in a label's own units, so the UIScale above it does not count. It yields while the face loads, and gives
-- nil when it cannot measure.
function UiKit.measure(value: string, size: number, font: Font, width: number): Vector2?
	local params = Instance.new("GetTextBoundsParams")
	params.Text = value
	params.Font = font
	params.Size = size
	params.Width = width
	local ok, bounds = pcall(TextService.GetTextBoundsAsync, TextService, params)
	return if ok then bounds else nil
end

-- The narrowest width in units, up to `width`, at which `value` keeps the number of lines it takes at `width`, so its
-- last line is not a lone word (a description, a goal, a class's role). It yields while TextService measures, and gives
-- `width` for a single line or when it cannot measure.
function UiKit.balanced(value: string, size: number, font: Font, width: number): number
	local full = UiKit.measure(value, size, font, width)
	if not full or full.Y <= size * 1.5 then
		return width
	end
	local low = width * 0.5
	local high = width
	for _ = 1, 6 do
		local mid = (low + high) / 2
		local at = UiKit.measure(value, size, font, mid)
		if at and at.Y <= full.Y + 0.5 then
			high = mid
		else
			low = mid
		end
	end
	return math.min(width, math.ceil(high) + 4)
end

-- The pixel pieces on screen, each with the function that sizes it for the scale of the moment (given the piece, so
-- that it holds no reference of its own to its key); they are sized again whenever the scale changes. Strong keys,
-- each freed when its piece is destroyed: with weak keys a piece that Lua holds nowhere else can drop out of the table
-- while it is still on screen (Roblox may collect an Instance's Lua object), and keep the old scale's size.
local pixelled: { [ImageLabel]: PixelFit } = {}
local function pixel(item: ImageLabel, fit: PixelFit)
	if pixelled[item] == nil then
		item.Destroying:Once(function()
			pixelled[item] = nil
		end)
	end
	pixelled[item] = fit
	fit(item)
end
UiKit.onScale(function()
	for item, fit in pixelled do
		if item.Parent then
			fit(item)
		end
	end
end)

-- A portrait image of Portraits.json (tools/portrait_crops.py: an emblem or a hand-drawn bust) by its name, or "".
local function portraitImage(name: string): string
	local entry = Portraits.images and Portraits.images[name]
	return if entry and entry.id then `{ASSET_URI_PREFIX}{entry.id}` else ""
end

-- Field character `character`'s idle sheet, which its bust is cut from, or "".
local function bustSheet(character: string): string
	local record = Sprites.characters[character]
	local clip = record and record.clips and record.clips.idle
	local entry = clip and Sprites.images[clip.sheet]
	return if entry and entry.id ~= 0 then `{ASSET_URI_PREFIX}{entry.id}` else ""
end

-- The UI's art, the dialogue's busts (each field character's idle sheet) and the things' emblems, as content ids: what
-- any panel or conversation may open on, held for the session (TextureSets.session). Asked for only, a conversation's
-- first portraits came in a moment late.
function UiKit.images(): { string }
	local list: { string } = {}
	local seen: { [string]: boolean } = {}
	local function add(id: string)
		if id ~= "" and not seen[id] then
			seen[id] = true
			table.insert(list, id)
		end
	end
	for name in UiArt.images do
		add(UiKit.image(name))
	end
	for character in Portraits.busts or {} do
		add(bustSheet(character))
	end
	for name in Portraits.images or {} do
		add(portraitImage(name))
	end
	return list
end

-- Asks for the UI's faces and images at client start: a font family loads on first use, so without this the first
-- PERFECT of a session drew in a fallback face; and an image loads when first drawn, so the first battle's turn cards
-- and foe shields drew empty for their first frames. The images are UiKit.images and every unit's portrait sheet. It
-- runs once, the first time it is asked for: the module asks when it is first required (below), and Main.client
-- requires the panels before it calls FxLibrary.preload, so the UI's art is asked for ahead of the 242 effect sheets
-- (otherwise the first battle's command menu opens with no icons and no glove, its art behind the effects in the fetch
-- queue).
local preloaded = false
function UiKit.preload()
	if preloaded then
		return
	end
	preloaded = true
	local ContentProvider = game:GetService("ContentProvider")
	local wanted: { Preloadable } = {}
	local seen: { [string]: boolean } = {}
	for _, id in UiKit.images() do
		seen[id] = true
		table.insert(wanted, id)
	end
	for _, unit in BattleData.units do
		if type(unit.sprite) == "string" then
			local ok, sheet = pcall(BattleActors.portrait, unit.sprite, true)
			if ok and type(sheet) == "string" and sheet ~= "" and not seen[sheet] then
				seen[sheet] = true
				table.insert(wanted, sheet)
			end
		end
	end
	for _, font in { UiKit.BODY, UiKit.STRONG, UiKit.SHOUT } do
		local label = Instance.new("TextLabel")
		label.FontFace = font
		label.Text = Constants.FONT_PRELOAD_TEXT
		table.insert(wanted, label)
	end
	-- The local player's UiPreloaded attribute marks the end, for the spawn's cover (PortalFade) to wait on.
	task.spawn(function()
		pcall(ContentProvider.PreloadAsync, ContentProvider, wanted)
		local player = game:GetService("Players").LocalPlayer
		if player then
			player:SetAttribute(SharedConstants.UI_PRELOADED_ATTRIBUTE, true)
		end
	end)
end

-- Whether every one of the UI art pieces `names` has its image in hand (a piece that cannot load counts as in hand,
-- as does one with no image): a panel that draws the art at once can wait on it for a moment (CommandMenu).
function UiKit.arrived(names: { string }): boolean
	local ContentProvider = game:GetService("ContentProvider")
	for _, name in names do
		local id = UiKit.image(name)
		if id ~= "" then
			local status = ContentProvider:GetAssetFetchStatus(id)
			if status ~= Enum.AssetFetchStatus.Success and status ~= Enum.AssetFetchStatus.Failure then
				return false
			end
		end
	end
	return true
end

function UiKit.image(name: string): string
	local entry = UiArt.images[name]
	return if entry then `{ASSET_URI_PREFIX}{entry.id}` else ""
end

-- A ScreenGui for the battle. Sibling: each child draws with its parent, and ZIndex orders siblings only (a
-- ScreenGui made in code is Global, which drew a panel's children under the target focus's dim). It covers the
-- camera's viewport, which is the device's safe area (DeviceSafeInsets; with no insets it starts left of a phone's
-- notch, off the viewport's origin), so a layer placed in screen pixels takes WorldToViewportPoint's points as they
-- are; a ScreenGui of panels sets ScreenInsets to CoreUISafeInsets after.
function UiKit.screen(name: string, displayOrder: number): ScreenGui
	local made = Instance.new("ScreenGui")
	made.Name = name
	made.IgnoreGuiInset = true
	made.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	made.ResetOnSpawn = false
	made.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	made.DisplayOrder = displayOrder
	made.Parent = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
	return made
end

-- The frame that a ScreenGui's panels are laid out in, in units: 1 / scale of the screen, drawn at scale, so it
-- fills the screen and each offset and TextSize inside it is a token times the scale (crisp: text draws at its
-- final size). A frame, not a UIScale on the ScreenGui itself, so a panel at the screen's right or bottom edge
-- keeps its place. A position taken from the world goes in through UiKit.at.
function UiKit.scaled(gui: LayerCollector): Frame
	local root = Instance.new("Frame")
	root.Name = "Scaled"
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	local ui = Instance.new("UIScale")
	ui.Parent = root
	local function fit(scale: number)
		root.Size = UDim2.fromScale(1 / scale, 1 / scale)
		ui.Scale = scale
	end
	fit(UiKit.scale)
	local stop = UiKit.onScale(fit)
	root.Destroying:Connect(stop)
	root.Parent = gui
	return root
end

-- An instance of `class` with the properties `props` and the children `children`, parented last. It gives `any`: the
-- class is a string at run time, so one return type cannot hold for every caller, and a property set by its name has
-- no type either.
function UiKit.make(class: string, props: Types.Properties, children: { Instance }?): any
	local item = Instance.new(class)
	for key, value in props do
		if key ~= "Parent" then
			(item :: any)[key] = value
		end
	end
	for _, child in children or {} do
		child.Parent = item
	end
	item.Parent = props.Parent
	return item
end
local make = UiKit.make

function UiKit.text(
	parent: Instance,
	value: string,
	size: number,
	font: Font?,
	colour: Color3?,
	props: Types.Properties?
): TextLabel
	local label: TextLabel = make("TextLabel", {
		Parent = parent,
		BackgroundTransparency = 1,
		Text = value,
		TextSize = size,
		FontFace = font or UiKit.BODY,
		TextColor3 = colour or UiKit.TEXT,
		Size = UDim2.new(1, 0, 0, size + 4),
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	-- As in UiKit.make, a property set by its name has no type.
	for key, v in props or {} do
		(label :: any)[key] = v
	end
	return label
end

-- A 9-slice piece of the UI art (art/ui/slices.json, carried in UiArt.json), at the pieces' pixel scale.
function UiKit.slice(parent: Instance, name: string, size: UDim2, position: UDim2, anchor: Vector2?): ImageLabel
	local entry = UiArt.images[name]
	local centre = entry and entry.slice or { 0, 0, 1, 1 }
	local made: ImageLabel = make("ImageLabel", {
		Parent = parent,
		Size = size,
		Position = position,
		AnchorPoint = anchor or Vector2.zero,
		BackgroundTransparency = 1,
		Image = UiKit.image(name),
		ScaleType = Enum.ScaleType.Slice,
		SliceCenter = Rect.new(centre[1], centre[2], centre[3], centre[4]),
		ResampleMode = Enum.ResamplerMode.Pixelated,
		ZIndex = UiKit.Z.ui,
	})
	UiKit.pixelSlice(made)
	return made
end

-- Keeps a 9-slice image's edges at a whole number of screen pixels an art pixel, under its frame's UIScale.
local function fitSlice(image: ImageLabel)
	image.SliceScale = UiKit.artUnits() / UiKit.PAINT
end

function UiKit.pixelSlice(image: ImageLabel)
	pixel(image, fitSlice)
end

-- A near-opaque ink panel in the gilded frame. Its contents sit inside the frame's rule (SIZE.PAD).
function UiKit.panel(parent: Instance, size: UDim2, position: UDim2, anchor: Vector2?): ImageLabel
	return UiKit.slice(parent, IMAGES.FRAME_PANEL, size, position, anchor)
end

-- The skill name's plate: ink with gold rules and pointed ends.
function UiKit.plate(parent: Instance, size: UDim2, position: UDim2, anchor: Vector2?): ImageLabel
	return UiKit.slice(parent, IMAGES.PLATE_BANNER, size, position, anchor)
end

-- The cream band under a chosen row: cream that fades out at both ends, with a bright gold rule above and a dark one
-- below. Drawn in code: a 9-slice image of it draws nothing on a menu row. `rightFade` is the share of its width that
-- its right end fades over (0.06 by default), so a row's last column can stand on cream.
function UiKit.band(parent: Instance, size: UDim2, position: UDim2, rightFade: number?): Frame
	local fade = math.clamp(rightFade or 0.06, 0.01, 0.5)
	local band: Frame = make("Frame", {
		Parent = parent,
		Size = size,
		Position = position,
		BackgroundColor3 = UiKit.CREAM,
		BorderSizePixel = 0,
		ZIndex = UiKit.Z.ui,
	}, {
		make("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.06, 0),
				NumberSequenceKeypoint.new(1 - fade, 0),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}),
	})
	for _, edge in { { 0, Color3.fromRGB(240, 216, 150) }, { 1, Color3.fromRGB(132, 96, 50) } } do
		make("Frame", {
			Parent = band,
			AnchorPoint = Vector2.new(0, edge[1]),
			Position = UDim2.fromScale(0.04, edge[1]),
			Size = UDim2.new(1 - 0.04 - fade * 2 / 3, 0, 0, 1),
			BackgroundColor3 = edge[2],
			BorderSizePixel = 0,
			ZIndex = UiKit.Z.ui,
		})
	end
	return band
end

-- A pixel piece shown whole (the glove, a badge, a bracket), `artWidth` by `artHeight` art pixels, at
-- UiKit.artPixels screen pixels an art pixel: in units inside a scaled frame, or in screen pixels with `screen` (a
-- layer placed in screen pixels).
function UiKit.piece(parent: Instance, name: string, artWidth: number, artHeight: number, screen: boolean?): ImageLabel
	local made: ImageLabel = make("ImageLabel", {
		Parent = parent,
		BackgroundTransparency = 1,
		Image = UiKit.image(name),
		ResampleMode = Enum.ResamplerMode.Pixelated,
		ZIndex = UiKit.Z.ui,
	})
	pixel(made, function(piece: ImageLabel)
		local each = if screen then UiKit.artPixels() else UiKit.artUnits()
		piece.Size = UDim2.fromOffset(artWidth * each, artHeight * each)
	end)
	return made
end

-- A button: the skill plate's ink with gold rules and pointed ends, its words in cream (BODY at TEXT_MENU),
-- never a flat web button. The words are the child "Label" (UiKit.setButtonText).
function UiKit.button(parent: Instance, label: string, size: UDim2, position: UDim2, anchor: Vector2?): TextButton
	local button: TextButton = make("TextButton", {
		Parent = parent,
		AnchorPoint = anchor or Vector2.zero,
		Position = position,
		Size = size,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		ZIndex = UiKit.Z.ui,
	})
	local plate = UiKit.plate(button, UDim2.fromScale(1, 1), UDim2.fromScale(0, 0))
	plate.Name = Constants.BUTTON_PLATE_NAME
	UiKit.text(plate, label, SIZE.TEXT_MENU, UiKit.BODY, UiKit.CREAM, {
		Name = Constants.BUTTON_LABEL_NAME,
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = UiKit.Z.ui,
	})
	-- Lit while the pointer is on it.
	button.MouseEnter:Connect(function()
		plate.ImageColor3 = Color3.fromRGB(255, 236, 190)
	end)
	button.MouseLeave:Connect(function()
		plate.ImageColor3 = Color3.new(1, 1, 1)
	end)
	return button
end

-- A button's words (UiKit.button), and whether it reads as available.
function UiKit.setButtonText(button: GuiObject, value: string, available: boolean?)
	local plate = button:FindFirstChild(Constants.BUTTON_PLATE_NAME)
	local label = plate and plate:FindFirstChild(Constants.BUTTON_LABEL_NAME)
	if label and label:IsA("TextLabel") then
		label.Text = value
		label.TextColor3 = if available == false then UiKit.DIM else UiKit.CREAM
	end
	if plate and plate:IsA("ImageLabel") then
		plate.ImageTransparency = if available == false then 0.35 else 0
	end
end

-- A key's width in units at `size` in `font`, before TextService's measure is in: Merriweather's Heavy runs about
-- 0.62 of an em a character.
local function guessWidth(value: string, size: number): number
	return math.ceil(#value * size * 0.62)
end

-- A key cap: the cream cap of the field prompts (PROMPT_KEY tall, at least as wide), with the key in ink (STRONG; a
-- single character at TEXT_MENU, a word at TEXT_LABEL). Its width follows the key, measured; `resized(width)` is called
-- when the measure changes it. Returns the cap and its width in units now.
function UiKit.keyCap(parent: Instance, key: string, resized: Types.WidthListener?): (Frame, number)
	local size = if utf8.len(key) == 1 then SIZE.TEXT_MENU else SIZE.TEXT_LABEL
	local function widthOf(textWidth: number): number
		return math.max(SIZE.PROMPT_KEY, textWidth + 16)
	end
	local width = widthOf(guessWidth(key, size))
	local cap: Frame = make("Frame", {
		Name = "Key",
		Parent = parent,
		Size = UDim2.fromOffset(width, SIZE.PROMPT_KEY),
		BackgroundColor3 = UiKit.CREAM,
		BorderSizePixel = 0,
		ZIndex = UiKit.Z.ui,
	}, {
		make("UICorner", { CornerRadius = UDim.new(0, 3) }),
		make("UIStroke", { Color = UiKit.GOLD, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
		make("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(214, 200, 168)),
		}),
	})
	UiKit.text(cap, key, size, UiKit.STRONG, UiKit.INK, {
		Name = "Label",
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = UiKit.Z.ui,
	})
	task.spawn(function()
		local bounds = UiKit.measure(key, size, UiKit.STRONG, 2000)
		if bounds and cap.Parent then
			local measured = widthOf(math.ceil(bounds.X))
			if measured ~= cap.Size.X.Offset then
				cap.Size = UDim2.fromOffset(measured, SIZE.PROMPT_KEY)
				if resized then
					resized(measured)
				end
			end
		end
	end)
	return cap, width
end

-- A row of key hints: each entry's key on a key cap and its verb after it (BODY at TEXT_BODY, cream), on a soft dark
-- strip that fades at its ends. `entries` are { key?, verb } in order; a verb
-- without a key reads as a plain line. The row is a Frame anchored at its centre-top's `anchor` point (0.5, 0 by
-- default) at `position`; it lays itself out round its words as TextService measures them. A verb stands KEY_GAP
-- after its own cap's right edge and ENTRY_GAP (4 times as far) before the next key, so each verb groups with its key;
-- the layout reads every part's size as it is now, and runs again whenever a cap or a verb is resized by its measure.
function UiKit.keyRow(parent: Instance, entries: { KeyHint }, position: UDim2, anchor: Vector2?): Frame
	local height = SIZE.PROMPT_KEY + 12
	local row: Frame = make("Frame", {
		Name = "Keys",
		Parent = parent,
		AnchorPoint = anchor or Vector2.new(0.5, 0),
		Position = position,
		Size = UDim2.fromOffset(0, height),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		ZIndex = UiKit.Z.ui,
	}, {
		make("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.12, 0),
				NumberSequenceKeypoint.new(0.88, 0),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}),
	})
	-- The parts left to right: each a cap or a verb, and the gap after it. Widths are read from the parts' own sizes
	-- (units) at each layout, so a measure that lands before or after the row is built is never overwritten by a guess.
	local parts: { KeyRowPart } = {}
	local function layout()
		local x = Constants.KEY_ROW_ENDS
		for _, part in parts do
			part.item.Position = UDim2.new(0, x, 0.5, 0)
			x += part.item.Size.X.Offset + part.after
		end
		row.Size = UDim2.fromOffset(x + Constants.KEY_ROW_ENDS, height)
	end
	for i, entry in entries do
		local last = i == #entries
		local verbText = entry.verb or ""
		if entry.key and entry.key ~= "" then
			local cap = UiKit.keyCap(row, entry.key)
			cap.AnchorPoint = Vector2.new(0, 0.5)
			-- A verb follows its own key closely; a key with no verb is an entry of its own.
			table.insert(parts, {
				item = cap,
				after = if verbText ~= "" then Constants.KEY_GAP elseif last then 0 else Constants.ENTRY_GAP,
			})
			cap:GetPropertyChangedSignal("Size"):Connect(layout)
		end
		if verbText ~= "" then
			local verb = UiKit.text(row, verbText, SIZE.TEXT_BODY, UiKit.BODY, UiKit.CREAM, {
				AnchorPoint = Vector2.new(0, 0.5),
				Size = UDim2.fromOffset(math.ceil(#verbText * SIZE.TEXT_BODY * 0.52), SIZE.TEXT_BODY + 6),
				ZIndex = UiKit.Z.ui,
			})
			UiKit.outline(verb)
			table.insert(parts, { item = verb :: GuiObject, after = if last then 0 else Constants.ENTRY_GAP })
			verb:GetPropertyChangedSignal("Size"):Connect(layout)
			task.spawn(function()
				local bounds = UiKit.measure(verbText, SIZE.TEXT_BODY, UiKit.BODY, 2000)
				if bounds and verb.Parent then
					verb.Size = UDim2.fromOffset(math.ceil(bounds.X) + 2, SIZE.TEXT_BODY + 6)
				end
			end)
		end
	end
	layout()
	return row
end

-- Reads hint text into key hints: "[Space] Strike as each line crosses the gold" gives the key Space and its verb; text
-- outside brackets that follows no key is a plain line ("Rowan is choosing").
function UiKit.parseKeys(value: string): { KeyHint }
	local entries: { KeyHint } = {}
	local at = 1
	local pendingKey: string? = nil
	while at <= #value do
		local open, close, key = string.find(value, "%[([^%]]+)%]", at)
		local before = string.sub(value, at, (open or #value + 1) - 1)
		local words = (string.gsub(before, "^%s+", ""))
		words = (string.gsub(words, "%s+$", ""))
		if words ~= "" or pendingKey then
			table.insert(entries, { key = pendingKey, verb = words })
		end
		if not open then
			pendingKey = nil
			break
		end
		pendingKey = key
		at = (close :: number) + 1
	end
	if pendingKey then
		table.insert(entries, { key = pendingKey, verb = "" })
	end
	return entries
end

-- An item's icon in a square of `size` units: EXP's star, gold's coin, a material's (the goblin crest's spiked badge,
-- a herb's green gem, iron ore's grey one), a key item's page. Drawn from the UI art and in code (no art of its own
-- yet).
function UiKit.itemIcon(parent: Instance, item: string, size: number): GuiObject
	local holder: Frame = make("Frame", {
		Name = "Icon",
		Parent = parent,
		Size = UDim2.fromOffset(size, size),
		BackgroundTransparency = 1,
		ZIndex = UiKit.Z.ui,
	})
	if item == ITEM_ICONS.EXP or item == ITEM_ICONS.GOBLIN_CREST then
		-- Pixel pieces at a whole step, centred: the star glyph (an icon's art pixels) and the foes' spiked badge (15).
		local art = if item == ITEM_ICONS.EXP then Constants.ICON_ART else 15
		local image = if item == ITEM_ICONS.EXP then IMAGES.ICON_SKILL else IMAGES.BADGE_FOE
		local mark = UiKit.piece(holder, image, art, art)
		mark.AnchorPoint = Vector2.new(0.5, 0.5)
		mark.Position = UDim2.fromScale(0.5, 0.5)
	elseif item == ITEM_ICONS.GOLD then
		make("Frame", {
			Parent = holder,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.72, 0.72),
			BackgroundColor3 = Color3.fromRGB(246, 204, 92),
			BorderSizePixel = 0,
			ZIndex = UiKit.Z.ui,
		}, {
			make("UICorner", { CornerRadius = UDim.new(0.5, 0) }),
			make("UIStroke", { Color = Color3.fromRGB(110, 70, 20), Thickness = 2 }),
			make("UIGradient", {
				Rotation = 90,
				Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(196, 150, 70)),
			}),
		})
	elseif Constants.GEM_COLOURS[item] then
		make("Frame", {
			Parent = holder,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.52, 0.52),
			Rotation = 45,
			BackgroundColor3 = Constants.GEM_COLOURS[item],
			BorderSizePixel = 0,
			ZIndex = UiKit.Z.ui,
		}, {
			make("UIStroke", { Color = UiKit.INK, Thickness = 2 }),
			make("UIGradient", {
				Rotation = 90,
				Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(150, 150, 150)),
			}),
		})
	else
		-- A key item: a cream page with a gold rule.
		make("Frame", {
			Parent = holder,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.6, 0.76),
			BackgroundColor3 = UiKit.CREAM,
			BorderSizePixel = 0,
			ZIndex = UiKit.Z.ui,
		}, {
			make("UIStroke", { Color = UiKit.GOLD, Thickness = 2 }),
		})
	end
	return holder
end

-- A dark outline for text that sits over the world, so it reads on the brightest scene (XAG 102). Its colour is
-- always dark, under any fill.
function UiKit.outline(label: TextLabel, thickness: number?): UIStroke
	return make("UIStroke", {
		Parent = label,
		Color = UiKit.INK,
		Thickness = thickness or SIZE.STROKE_TEXT,
		LineJoinMode = Enum.LineJoinMode.Round,
	})
end

-- The outline's thickness for a damage number or a callout of `textSize`.
function UiKit.strokeBig(textSize: number): number
	return math.max(3, textSize / 16)
end

-- A bar: its colour between a dark rim.
function UiKit.bar(parent: Instance, size: UDim2, position: UDim2, colour: Color3): (Frame, Frame)
	-- At the UI's layer, so a panel drawn beside it (a party row's frame) never covers it.
	local back: Frame = make("Frame", {
		Parent = parent,
		Size = size,
		Position = position,
		BackgroundColor3 = Color3.fromRGB(10, 10, 16),
		BorderSizePixel = 0,
		ZIndex = UiKit.Z.ui,
	}, {
		make("UIStroke", {
			Color = UiKit.INK,
			Thickness = 1,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}),
	})
	local fill: Frame = make("Frame", {
		Parent = back,
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = colour,
		BorderSizePixel = 0,
		ZIndex = UiKit.Z.ui,
	}, {
		make("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(170, 170, 170)),
		}),
	})
	return back, fill
end

function UiKit.hpColour(share: number): Color3
	if share > 0.5 then
		return Color3.fromRGB(120, 214, 120)
	elseif share > 0.25 then
		return Color3.fromRGB(236, 200, 84)
	end
	return Color3.fromRGB(232, 92, 76)
end

-- A unit sprite's record in Portraits.json (tools/portrait_crops.py), by its battle character (S_battle when
-- Sprites.json has one, as BattleActors plays it): the crop, its eye line, and the idle figure's box.
local function portraitRecord(sprite: string): (SharedTypes.PortraitCrop?, SharedTypes.SpriteCharacter?)
	local battle = sprite .. SharedConstants.BATTLE_CHARACTER_SUFFIX
	local name = if Sprites.characters[battle] then battle else sprite
	return Portraits.characters[name], Sprites.characters[name]
end

-- The idle figure's box in unit sprite `sprite`'s frame, as shares of the frame (0 to 1: left, top, right, bottom, and
-- the face's middle across, as the sheet stands, before a battle mirrors it), or nil without a record. The target's
-- brackets close round it and its glove points at the face.
function UiKit.figureBox(sprite: string): { number }?
	local record, character = portraitRecord(sprite)
	if not (record and record.figure and character) then
		return nil
	end
	local figure = record.figure
	local width = character.cell[1] * character.scale
	local height = character.cell[2] * character.scale
	local face = (record.x + record.size / 2) / width
	return { figure[1] / width, figure[2] / height, figure[3] / width, figure[4] / height, face }
end

-- The image inside a portrait's box: centred, at a whole number of screen pixels an art pixel. The box keeps its
-- token size, its ground and its rule.
local function portraitArt(label: ImageLabel): ImageLabel
	local art = label:FindFirstChild(PORTRAIT_ART_NAME)
	if art and art:IsA("ImageLabel") then
		return art
	end
	label.Image = ""
	return make("ImageLabel", {
		Name = PORTRAIT_ART_NAME,
		Parent = label,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 1,
		ResampleMode = Enum.ResamplerMode.Pixelated,
		ZIndex = label.ZIndex,
	})
end

-- Draws a window of a sprite sheet in a portrait's art (`art`, inside a square box `box` units across): `sheet` its
-- image, `cell` and `cellSize` the frame's corner and size, `offset` and `size` the crop's corner and side (sheet
-- pixels), `eyeLine` and `figure` the crop's record (its `eye`, and `figure` for `whole`), `mirror` whether the frame
-- shows mirrored, `perArt` the sheet's pixels an art pixel, and `most` the art pixels across at most for head and
-- shoulders. The rule is UiKit.setPortrait's.
local function showWindow(
	art: ImageLabel,
	sheet: string,
	cell: Vector2,
	cellSize: Vector2,
	offset: Vector2,
	size: Vector2,
	eyeLine: number?,
	figure: { number }?,
	mirror: boolean,
	perArt: number,
	box: number,
	whole: boolean?,
	most: number
)
	local frameArt = cellSize.X / perArt
	local onScreen = box * UiKit.scale
	local zoom, want, window, across
	if whole then
		-- The figure, in sheet pixels: its top from the idle figure's box (else just under the crop's top), its feet
		-- over the frame's foot.
		local top = if figure then cell.Y + figure[2] else offset.Y + 0.08 * size.X
		local feet = cell.Y + cellSize.Y - Constants.FEET_ART * perArt
		local tall = math.max(1, (feet - top) / perArt)
		zoom = math.max(1, math.ceil(Constants.FIGURE_FILL * onScreen / tall - 1e-6))
		across = math.max(1, math.floor(onScreen / zoom + 1e-6))
		window = across * perArt
		local free = across - tall
		local above = if free >= 2 * Constants.FIGURE_HEAD then math.floor(free / 2) else Constants.FIGURE_HEAD
		want = Vector2.new(offset.X + (size.X - window) / 2, top - above * perArt)
	else
		local fewest = math.min(most, frameArt)
		zoom = math.max(1, math.ceil(onScreen / fewest - 1e-6))
		across = math.max(1, math.floor(onScreen / zoom + 1e-6))
		window = across * perArt
		-- The crop's eye line at the same share of this window as of the crop.
		local eye = eyeLine or 0
		want = Vector2.new(offset.X + (size.X - window) / 2, offset.Y + eye * (size.X - window))
	end
	-- Inside the frame, its corner on a whole art pixel, so every art pixel draws `zoom` screen pixels wide.
	local function snap(at: number, from: number, room: number): number
		return from + perArt * math.floor(math.clamp(at - from, 0, math.max(0, room - window)) / perArt)
	end
	local corner = Vector2.new(snap(want.X, cell.X, cellSize.X), snap(want.Y, cell.Y, cellSize.Y))
	local side = zoom * across / UiKit.scale
	art.Size = UDim2.fromOffset(side, side)
	art.Image = sheet
	art.ImageRectOffset = if mirror then corner + Vector2.new(window, 0) else corner
	art.ImageRectSize = if mirror then Vector2.new(-window, window) else Vector2.new(window, window)
end

-- Shows unit sprite `sprite`'s portrait in `label`, a square box `box` units across. The art draws at a whole number
-- of screen pixels to an art pixel (`zoom`, worked out from the box's size on screen, so it holds at every scale). The
-- head and shoulders (the default) take the fewest that show at most HEAD_ART art pixels across (or `most`), the same
-- for every unit in a box of one size, the window centred across the crop (Portraits.json) with the crop's eye line at
-- the same share of the window (`eye`), so the eyes of a row of portraits stand on one line. `whole` shows the figure:
-- the fewest that make it FIGURE_FILL of the box's height or more (its top from the idle figure's box, its feet
-- FEET_ART over the frame's foot), the window centred on it across, and down from just over its head, or centred on it
-- when it fits whole. It fills a whole number of art pixels, centred in the box (a few screen pixels smaller at most),
-- never past the frame. Shown again when the scale changes.
function UiKit.setPortrait(label: ImageLabel, sprite: string, box: number, whole: boolean?, most: number?)
	pixel(portraitArt(label), function(art: ImageLabel)
		local sheet, offset, size, mirror, perArt = BattleActors.portrait(sprite)
		local _, cell, cellSize = BattleActors.portrait(sprite, true)
		if sheet == "" or size.X <= 0 or cellSize.X <= 0 then
			art.Image = ""
			return
		end
		local record = portraitRecord(sprite)
		showWindow(
			art,
			sheet,
			cell,
			cellSize,
			offset,
			size,
			record and record.eye,
			record and record.figure,
			mirror,
			perArt,
			box,
			whole,
			most or Constants.HEAD_ART
		)
	end)
end

-- Fades a portrait's art (UiKit.setPortrait) to `transparency`.
function UiKit.portraitTransparency(label: ImageLabel, transparency: number)
	portraitArt(label).ImageTransparency = transparency
end

-- A unit's portrait in a square of `size` units (UiKit.setPortrait), on a dark ground in a thin gold rule.
function UiKit.portrait(parent: Instance, sprite: string, size: number, whole: boolean?): ImageLabel
	local label: ImageLabel = make("ImageLabel", {
		Parent = parent,
		Size = UDim2.fromOffset(size, size),
		BackgroundColor3 = Color3.fromRGB(26, 28, 40),
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
	}, { make("UIStroke", { Color = UiKit.GOLD, Thickness = 1, Transparency = 0.5 }) })
	UiKit.setPortrait(label, sprite, size, whole)
	return label
end

-- Shows nothing in a portrait's art, and keeps showing nothing when the scale changes (an earlier character's fit would
-- draw it again).
local function clearArt(label: ImageLabel)
	pixel(portraitArt(label), function(art: ImageLabel)
		art.Image = ""
	end)
end

-- Shows an image whole in a portrait's art: `w` by `h` art pixels, `paint` image pixels each, at the most whole screen
-- pixels an art pixel that keep it within `fill` of a box `box` units across, centred.
-- `mirror` (with the image's own pixels an art pixel, `paint`) shows it mirrored.
local function showWhole(
	art: ImageLabel,
	image: string,
	w: number,
	h: number,
	box: number,
	fill: number,
	mirror: boolean?,
	paint: number?
)
	local onScreen = box * UiKit.scale * fill
	local zoom = math.max(1, math.floor(onScreen / math.max(w, h) + 1e-6))
	art.Size = UDim2.fromOffset(w * zoom / UiKit.scale, h * zoom / UiKit.scale)
	art.Image = image
	local pixels = Vector2.new(w, h) * (paint or 1)
	art.ImageRectOffset = if mirror then Vector2.new(pixels.X, 0) else Vector2.zero
	art.ImageRectSize = if mirror then Vector2.new(-pixels.X, pixels.Y) else Vector2.zero
end

-- Shows sprite character `character`'s bust in `label`, a square box `box` units across, at a whole number of screen
-- pixels an art pixel: its hand-drawn bust when its delivery brought one (Portraits.json `drawn`), else head and chest
-- cut from its front idle frame (`busts`, tools/portrait_crops.py), the window's eye line at the crop's share; a battle
-- character (S_battle) shows its battle portrait under the same rule, turned as in battle. `mirror` mirrors a field
-- or drawn bust (one at the box's right looks into it). Gives false, and shows nothing, for a character with neither.
-- Shown again when the scale changes.
function UiKit.setBust(label: ImageLabel, character: string, box: number, mirror: boolean?): boolean
	local bust = Portraits.busts and Portraits.busts[character]
	local record = Sprites.characters[character]
	local drawn = bust and bust.drawn and portraitImage(Constants.BUST_IMAGE_PREFIX .. character)
	if drawn and drawn ~= "" then
		pixel(portraitArt(label), function(art: ImageLabel)
			showWhole(art, drawn, bust.drawn[1], bust.drawn[2], box, 1, mirror, Portraits.paint)
		end)
		return true
	end
	local sheet = bustSheet(character)
	if bust and record and sheet ~= "" then
		pixel(portraitArt(label), function(art: ImageLabel)
			local perArt = record.scale
			local row = table.find(record.facings, SpritePose.FACINGS.FRONT) or 1
			local cellSize = Vector2.new(record.cell[1], record.cell[2]) * perArt
			local cell = Vector2.new(0, (row - 1) * cellSize.Y)
			local offset = cell + Vector2.new(bust.x, bust.y)
			showWindow(
				art,
				sheet,
				cell,
				cellSize,
				offset,
				Vector2.new(bust.size, bust.size),
				bust.eye,
				nil,
				mirror == true,
				perArt,
				box,
				false,
				Constants.BUST_ART
			)
		end)
		return true
	end
	if Portraits.characters[character] then
		UiKit.setPortrait(label, character, box, false, Constants.BUST_ART)
		return true
	end
	clearArt(label)
	return false
end

-- Shows emblem `name` (Portraits.json `emblems`: a sign, a chest, the anvil ...) in `label`, a square box `box` units
-- across, whole and centred at a whole number of screen pixels an art pixel. Gives false, and shows nothing, without
-- its image. Shown again when the scale changes.
function UiKit.setEmblem(label: ImageLabel, name: string, box: number): boolean
	local size = Portraits.emblems and Portraits.emblems[name]
	local image = portraitImage(Constants.EMBLEM_IMAGE_PREFIX .. name)
	if not size or image == "" then
		clearArt(label)
		return false
	end
	pixel(portraitArt(label), function(art: ImageLabel)
		showWhole(art, image, size[1], size[2], box, Constants.EMBLEM_FILL)
	end)
	return true
end

-- The bust a story speaker shows (Portraits.json `speakers`, by the Npc of its Interactable: rowan, garrick, the forge
-- ...), whatever field sprite stands in for it, or nil for one with none.
function UiKit.speakerBust(npc: string?): string?
	local speakers = Portraits.speakers
	return if npc and speakers then speakers[npc] else nil
end

-- The Npcs that have a bust of their own (Portraits.json `speakers`), sorted.
function UiKit.speakersWithBusts(): { string }
	local out = {}
	for npc in Portraits.speakers or {} do
		table.insert(out, npc)
	end
	table.sort(out)
	return out
end

-- The emblem of an Interactable Kind (Portraits.json `kinds`), or nil.
function UiKit.emblemOf(kind: string): string?
	return Portraits.kinds and Portraits.kinds[kind] or nil
end

-- A framed portrait for the dialogue: the gilded panel round a window `box` units square, PAD inside its rule, on a
-- dusk ground (lighter at the top, so a sprite's dark outline reads against it). Gives the frame (box + 2 PAD square)
-- and the label that UiKit.setBust and UiKit.setEmblem draw in.
function UiKit.framedPortrait(parent: Instance, box: number): (ImageLabel, ImageLabel)
	local side = box + 2 * SIZE.PAD
	local frame = UiKit.panel(parent, UDim2.fromOffset(side, side), UDim2.fromOffset(0, 0))
	frame.Name = "Portrait"
	make("Frame", {
		Name = "Ground",
		Parent = frame,
		Position = UDim2.fromOffset(SIZE.PAD, SIZE.PAD),
		Size = UDim2.fromOffset(box, box),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = UiKit.Z.ui,
	}, {
		make("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new(Color3.fromRGB(92, 100, 132), Color3.fromRGB(40, 44, 66)),
		}),
	})
	local label: ImageLabel = make("ImageLabel", {
		Name = "Face",
		Parent = frame,
		Position = UDim2.fromOffset(SIZE.PAD, SIZE.PAD),
		Size = UDim2.fromOffset(box, box),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		ZIndex = UiKit.Z.ui,
	})
	return frame, label
end

-- The art a portrait label shows (UiKit.setBust, UiKit.setEmblem), or nil while it shows none: what to ask
-- ContentProvider for, or to fade in.
function UiKit.faceArt(label: ImageLabel): ImageLabel?
	local art = label:FindFirstChild(PORTRAIT_ART_NAME)
	return if art and art:IsA("ImageLabel") and art.Image ~= "" then art else nil
end

-- Whether every portrait label in `labels` has its art's image in hand (one that cannot load counts as in hand, as
-- does a label that shows none).
function UiKit.facesArrived(labels: { ImageLabel }): boolean
	local ContentProvider = game:GetService("ContentProvider")
	for _, label in labels do
		local art = UiKit.faceArt(label)
		if art then
			local status = ContentProvider:GetAssetFetchStatus(art.Image)
			if status ~= Enum.AssetFetchStatus.Success and status ~= Enum.AssetFetchStatus.Failure then
				return false
			end
		end
	end
	return true
end

-- On a client, the UI's art and faces are asked for as soon as any panel requires this module (UiKit.preload).
if game:GetService("RunService"):IsClient() and game:GetService("Players").LocalPlayer then
	UiKit.preload()
end

return UiKit
