--!strict
-- Plays the effect flipbooks on this client. tools/fx bakes and packs each book into one sheet and records
-- it in FxArt.json. A BillboardGui that faces the camera shows the book's frame of the moment, with
-- LightInfluence 0, so the frame shows its own colours. A book with a glow also plays its glow book behind
-- it, on the same clock, in a second BillboardGui with its own Brightness. A book with image id 0 is not
-- uploaded yet: FxLibrary does not show it, and its handle does nothing.
--
-- Options: `mirror` flips a book left to right (books are drawn for an attack toward screen-left), `scale`
-- sizes it, `tint` colours it, `speed` plays it faster or slower, `front` draws it FRONT_STUDS nearer the
-- camera than its adornee, so it shows over the sprite it hits, and `back` draws it that many studs farther,
-- so the sprite at the same point covers it (the turn ring under a unit's feet). A perspective camera draws a book
-- that stands nearer both larger and farther from the middle of the screen (FRONT_STUDS at the battle's 60 studs:
-- 4%, which is 6 art pixels at the side of the stage). `alongSight` moves the book along the line of sight instead
-- and sizes it to match, each frame, so its pixels keep the size and the place of its adornee's sprite: a book
-- seated on a point of a sprite takes it (a charge on the head of a staff). Every book's clock also runs at
-- FxLibrary.timeScale, the slowest of the moment's FxLibrary.slow requests, so a Break's slow motion and a
-- hitstop's freeze slow what is already playing.
--
-- A floor book (FxArt `floor`) is drawn straight down and shows on a flat SurfaceGui lying on the ground at the
-- point it plays at, so the camera's own perspective lays it on the ground (a summon circle, a shockwave).
--
-- A book with a light (FxArt `light`, books.js LIGHTS: fire, holy, thunder, frost, arcane, the heavy blows and the
-- timing judgements) also lights the stage and the units round it: one of MAX_LIGHTS PointLights, without shadows,
-- follows the point the book plays at, and its brightness follows the book's own clock (it rises to its peak and
-- falls to dark; a hitstop holds it), times FxLibrary.lightScale. A new light within LIGHT_NEAR_STUDS of one that
-- shines takes its place (a skill's hits on one foe); otherwise it takes a dark light, or the dimmest. When its book
-- ends or stops, the light fades out over LIGHT_RELEASE_SECONDS (a loop's over its own `fall`). Option `light = false`
-- plays a lit book without its light (an accent beside the moment's hero book, which alone lights the stage).
--
-- FxLibrary.shining() lists the effect lights of the moment (where, what colour, how bright, how far), so BattleActors
-- can tint the sprites they reach (a sprite takes little of the engine's light: LIGHT_INFLUENCE).
--
-- Option `start` starts a one-shot book that many seconds in, its light's clock with it: an impact book played as its
-- hit's number shows (BattleFeedback) starts at its contact frame, so the hitstop holds its peak and not its wind-up.
--
-- Brightness (measured: the game lifts an unlit book's colours about 1.2 times, so a 0.85 luma fill lands at 1.0 and
-- the bloom adds to it): a pixel one-shot book draws at PIXEL_ONCE_SHARE of its FxArt brightness, which cancels the
-- lift without a rebake. FxLibrary.grade(colour) multiplies every layer's colour while the battle's stage dim cools
-- the world (BattleScreen.dim): the dim's tint, undone on the effects, so a warm burst stays warm on a cooled stage,
-- so the effects are the only warm thing under the dimmed stage.
--
-- Loading (without it, the first play of a newly uploaded book draws nothing, its sheet still on its way): preload
-- fetches every book's sheet at client start, and a scene holds the sheets it may show (FxLibrary.images,
-- TextureResidency), so each draws at once on its first play. The battle UI's own images (UiArt.json) are fetched first
-- of all (otherwise the first battle's command menu opens without its icons and its glove, their fetch queued behind
-- 241 sheets).
local ContentProvider = game:GetService("ContentProvider")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage").GameShared
local BattleData = require(Shared.Battle.BattleData)
local SharedConstants = require(Shared.Constants)
local SharedTypes = require(Shared.Types)
local FxArt = require(Shared.FxArt) :: SharedTypes.FxArt
local FxFrames = require(Shared.FxFrames)
local UiArt = require(Shared.UiArt) :: SharedTypes.UiArt
local Constants = require(script.Constants)
local Types = require(script.Types)

local BOOK_LOOKS = Constants.BOOK_LOOKS
local BOOK_MODES = Constants.BOOK_MODES

-- A PointLight reaches at most 60 studs.
local MAX_RANGE = 60
local ASSET_URI_PREFIX = SharedConstants.ASSET_URI_PREFIX

type Light = SharedTypes.FxLight
type Book = SharedTypes.FxBook

export type Handle = Types.Handle
export type Options = Types.Options
export type Shine = Types.Shine

-- A request to run every book's clock at `scale` until `untilTime` (FxLibrary.slow).
type Slow = { scale: number, untilTime: number }

type Layer = {
	-- The BillboardGui, or for a floor book the flat part that holds its SurfaceGui; and the one that draws it.
	gui: Instance,
	canvas: BillboardGui | SurfaceGui,
	label: ImageLabel,
	book: Book,
	shown: number,
	mirror: boolean,
	-- Its own colour (the play's tint) and brightness, and the grade it was last drawn at (FxLibrary.grade).
	tint: Color3,
	brightness: number,
	graded: number,
	-- A billboard's own size and offset in studs, and how far it stands toward the camera; `alongSight` as the option.
	size: Vector2,
	offset: Vector2,
	toward: number,
	alongSight: boolean,
}

type Playing = {
	layers: { Layer },
	elapsed: number,
	length: number?,
	speed: number,
	anchor: BasePart?,
	done: boolean,
	-- What its light needs: the book, where it plays, how it plays, and its clock from its start.
	book: Book,
	at: BasePart | Attachment | Vector3,
	scale: number,
	mirror: boolean,
	tint: Color3?,
	clock: number,
	seed: number,
	slot: Slot?,
}

-- One of the effect lights: the PointLight on its part, the book that drives it, and the brightness it fades
-- out from (`fade`, falling by `fadeRate` a second) once that book ends or hands the light over.
type Slot = {
	part: Part,
	light: PointLight,
	owner: Playing?,
	fade: number,
	fadeRate: number,
}

local BOOKS = FxArt.books
local playing: { Playing } = {}
local warned: { [string]: boolean } = {}
local folder: Folder? = nil
local slots: { Slot } = {}
-- The effect lights of the last frame (FxLibrary.shining).
local shine: { Shine } = {}
-- The colour every layer's own is multiplied by, and the gain on its brightness (FxLibrary.grade), and a count that
-- moves on when they change.
local gradeColour = Color3.new(1, 1, 1)
local gradeGain = 1
local gradeStamp = 0

local FxLibrary = {}

-- How fast every book's clock runs: the slowest scale that a slow request holds at the moment.
FxLibrary.timeScale = 1
-- Every effect light's brightness is its book's times this: one knob to tune them all against a capture.
FxLibrary.lightScale = 1
local slows: { Slow } = {}

-- Runs every book's clock at `scale` (0 freezes it) for `seconds`; the slowest request of the moment wins.
function FxLibrary.slow(scale: number, seconds: number)
	table.insert(slows, { scale = scale, untilTime = os.clock() + seconds })
end

local function times(a: Color3, b: Color3): Color3
	return Color3.new(a.R * b.R, a.G * b.G, a.B * b.B)
end

-- Multiplies every layer's colour, playing and to come, by `colour`, and its brightness by `gain` (white and 1: their
-- own): BattleScreen's stage dim sets them each frame it moves.
function FxLibrary.grade(colour: Color3, gain: number?)
	local was = gradeColour
	local wanted = gain or 1
	local moved = math.abs(was.R - colour.R)
		+ math.abs(was.G - colour.G)
		+ math.abs(was.B - colour.B)
		+ math.abs(gradeGain - wanted)
	-- Small steps wait until they add up, but the way back to their own always lands.
	if moved > 1e-3 or (moved > 0 and colour == Color3.new(1, 1, 1) and wanted == 1) then
		gradeColour = colour
		gradeGain = wanted
		gradeStamp += 1
	end
end

-- The effect lights of the moment: where each stands, its colour, its brightness and its range (studs).
function FxLibrary.shining(): { Shine }
	return shine
end

local function stopNothing(_: Handle) end
local NOTHING: Handle = { Stop = stopNothing }

-- The book, if it can show. A name that FxArt does not have gives one warning.
local function ready(name: string): Book?
	local book = BOOKS[name]
	if not book then
		if not warned[name] then
			warned[name] = true
			warn("FxLibrary: FxArt.json has no book " .. name)
		end
		return nil
	end
	return if book.id ~= 0 then book else nil
end

-- Frame k is in column k % columns and row k // columns, inside a clear border of pad art pixels. A
-- mirrored layer reads the cell from its right edge with a negative width.
local function showFrame(layer: Layer, frame: number)
	local book = layer.book
	local column = frame % book.columns
	local row = math.floor(frame / book.columns)
	local across = book.cell[1] + 2 * book.pad
	local down = book.cell[2] + 2 * book.pad
	local x = column * across + book.pad + (if layer.mirror then book.cell[1] else 0)
	layer.label.ImageRectOffset = Vector2.new(x, row * down + book.pad) * book.scale
	layer.shown = frame
end

-- A layer's brightness: its book's, and PIXEL_ONCE_SHARE of that for a pixel one-shot book.
local function brightnessOf(book: Book): number
	local once = book.look == BOOK_LOOKS.PIXEL and book.mode ~= BOOK_MODES.LOOP
	return book.brightness * (if once then Constants.PIXEL_ONCE_SHARE else 1)
end

local function addLayer(name: string, book: Book, adornee: Instance, behind: number, options: Options): Layer
	local size = options.scale or 1
	local mirror = options.mirror == true
	local gui = Instance.new("BillboardGui")
	gui.Name = "Fx_" .. name
	gui.Size = UDim2.fromScale(book.size[1] * size, book.size[2] * size)
	local toward = (if options.front then Constants.FRONT_STUDS else 0) - (options.back or 0) - behind
	local offset = Vector2.new(book.offset[1] * size * (if mirror then -1 else 1), book.offset[2] * size)
	gui.StudsOffset = Vector3.new(offset.X, offset.Y, toward)
	gui.LightInfluence = 0
	local brightness = brightnessOf(book)
	gui.Brightness = brightness * gradeGain
	gui.AlwaysOnTop = false
	gui.Adornee = adornee
	local tint = options.tint or Color3.new(1, 1, 1)
	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Image = ASSET_URI_PREFIX .. tostring(book.id)
	label.ImageRectSize = Vector2.new(book.cell[1] * (if mirror then -1 else 1), book.cell[2]) * book.scale
	label.ImageColor3 = times(tint, gradeColour)
	label.ResampleMode = if book.look == BOOK_LOOKS.PIXEL
		then Enum.ResamplerMode.Pixelated
		else Enum.ResamplerMode.Default
	label.Parent = gui
	local layer: Layer = {
		gui = gui,
		canvas = gui,
		label = label,
		book = book,
		shown = -1,
		mirror = mirror,
		tint = tint,
		brightness = brightness,
		graded = gradeStamp,
		size = Vector2.new(book.size[1] * size, book.size[2] * size),
		offset = offset,
		toward = toward,
		alongSight = options.alongSight == true,
	}
	gui.Parent = adornee
	return layer
end

-- Keeps an `alongSight` layer on the line of sight of its place on its adornee's plane: a billboard `toward` studs
-- nearer a perspective camera draws larger and farther from the middle of the screen by toward / depth, so the layer
-- takes that share off its size and off its distance from the camera's axis.
local function sight(layer: Layer)
	local canvas = layer.canvas
	if not canvas:IsA("BillboardGui") then
		return
	end
	local camera = workspace.CurrentCamera
	local adornee = canvas.Adornee
	if not (camera and adornee and adornee:IsA("BasePart")) then
		return
	end
	local point = camera.CFrame:PointToObjectSpace(adornee.Position)
	local depth = -point.Z
	if depth <= math.max(layer.toward, 0) + Constants.SIGHT_NEAR_STUDS then
		return
	end
	local share = layer.toward / depth
	canvas.Size = UDim2.fromScale(layer.size.X * (1 - share), layer.size.Y * (1 - share))
	canvas.StudsOffset = Vector3.new(
		layer.offset.X - share * (point.X + layer.offset.X),
		layer.offset.Y - share * (point.Y + layer.offset.Y),
		layer.toward
	)
end

local function effects(): Folder
	if not (folder and folder.Parent) then
		local made = Instance.new("Folder")
		made.Name = "ClientEffects"
		made.Parent = workspace
		folder = made
	end
	return folder :: Folder
end

-- A floor book's layer: a clear part lying at `ground`, turned so its Top face's canvas runs right toward +X
-- and up toward -Z (an unturned part's Top-face canvas has its top toward -X and its right toward -Z), with a
-- SurfaceGui that shows the book. It sits a little over the ground so it does not z-fight the floor.
local function addFloorLayer(name: string, book: Book, ground: Vector3, lift: number, options: Options): Layer
	local size = options.scale or 1
	local mirror = options.mirror == true
	local part = Instance.new("Part")
	part.Name = "Fx_" .. name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(book.size[2] * size, 0.05, book.size[1] * size)
	part.CFrame = CFrame.new(ground + Vector3.new(0, 0.06 + lift, 0)) * CFrame.Angles(0, -math.pi / 2, 0)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Top
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	local brightness = brightnessOf(book)
	gui.Brightness = brightness * gradeGain
	gui.AlwaysOnTop = false
	gui.Parent = part
	local tint = options.tint or Color3.new(1, 1, 1)
	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Image = ASSET_URI_PREFIX .. tostring(book.id)
	label.ImageRectSize = Vector2.new(book.cell[1] * (if mirror then -1 else 1), book.cell[2]) * book.scale
	label.ImageColor3 = times(tint, gradeColour)
	label.ResampleMode = if book.look == BOOK_LOOKS.PIXEL
		then Enum.ResamplerMode.Pixelated
		else Enum.ResamplerMode.Default
	label.Parent = gui
	part.Parent = effects()
	return {
		gui = part,
		canvas = gui,
		label = label,
		book = book,
		shown = -1,
		mirror = mirror,
		tint = tint,
		brightness = brightness,
		graded = gradeStamp,
		size = Vector2.new(book.size[1] * size, book.size[2] * size),
		offset = Vector2.zero,
		toward = 0,
		alongSight = false,
	}
end

local function anchorAt(position: Vector3): Part
	local part = Instance.new("Part")
	part.Name = "FxAnchor"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.one * 0.2
	part.Position = position
	part.Parent = effects()
	return part
end

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

-- A light's share of its brightness `t` seconds into its book's clock. A one-shot book's light rises over `rise`
-- (from its book's start when it names none) to its peak at `peak`, then falls to dark over `fall`; a loop's rises
-- over `rise` and holds.
local function envelope(light: Light, t: number, loop: boolean): number
	if loop then
		local rise = light.rise or 0
		return if rise > 0 then smooth(t / rise) else 1
	end
	local peak = light.peak or 0
	local rise = light.rise or peak
	if t < peak then
		return if rise > 0 then smooth((t - (peak - rise)) / rise) else 0
	end
	local fall = light.fall or 0.3
	local k = if fall > 0 then (t - peak) / fall else 1
	return if k >= 1 then 0 else (1 - k) * (1 - k)
end

-- Where a book plays: its part's or attachment's point of the moment (a flying book's carrier moves), or the point.
local function origin(entry: Playing): Vector3
	local at = entry.at
	if typeof(at) == "Vector3" then
		return at
	elseif at:IsA("Attachment") then
		return at.WorldPosition
	end
	return (at :: BasePart).Position
end

-- Where a book's light stands: `up` studs over its origin and `right` studs toward the screen's right (mirrored with
-- the book), both scaled with the book.
local function lightAt(entry: Playing, light: Light): Vector3
	local camera = workspace.CurrentCamera
	local look = if camera then camera.CFrame.RightVector else Vector3.xAxis
	local flat = Vector3.new(look.X, 0, look.Z)
	local right = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.xAxis
	local side = (light.right or 0) * entry.scale * (if entry.mirror then -1 else 1)
	return origin(entry) + right * side + Vector3.new(0, (light.up or 0) * entry.scale, 0)
end

-- The effect lights, made the first time a book needs one (and again if the effects folder went away): dark parts
-- with a PointLight each, no shadows.
local function lights(): { Slot }
	if #slots == Constants.MAX_LIGHTS and slots[1].part.Parent ~= nil then
		return slots
	end
	for _, slot in slots do
		if slot.owner then
			slot.owner.slot = nil
		end
		slot.part:Destroy()
	end
	slots = {}
	for i = 1, Constants.MAX_LIGHTS do
		local part = Instance.new("Part")
		part.Name = "FxLight" .. i
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Transparency = 1
		part.Size = Vector3.one * 0.2
		local light = Instance.new("PointLight")
		light.Shadows = false
		light.Brightness = 0
		light.Enabled = false
		light.Parent = part
		part.Parent = effects()
		slots[i] = { part = part, light = light, owner = nil, fade = 0, fadeRate = 0 }
	end
	return slots
end

-- Lets a light's book go: the light fades out from where it is, over `seconds`.
local function release(slot: Slot, seconds: number)
	local owner = slot.owner
	if owner then
		owner.slot = nil
	end
	slot.owner = nil
	slot.fade = math.max(slot.fade, slot.light.Brightness)
	slot.fadeRate = if seconds > 0 then slot.fade / seconds else math.huge
end

-- Gives a starting book with a light one of the effect lights: the light within LIGHT_NEAR_STUDS of it, else a dark
-- one, else the dimmest.
local function claim(entry: Playing, light: Light)
	local here = lightAt(entry, light)
	local all = lights()
	local pick: Slot? = nil
	for _, slot in all do
		if slot.light.Enabled and (slot.part.Position - here).Magnitude <= Constants.LIGHT_NEAR_STUDS then
			pick = slot
			break
		end
	end
	if not pick then
		for _, slot in all do
			if not slot.light.Enabled then
				pick = slot
				break
			end
		end
	end
	if not pick then
		for _, slot in all do
			if not pick or slot.light.Brightness < pick.light.Brightness then
				pick = slot
			end
		end
	end
	local slot = pick :: Slot
	release(slot, Constants.LIGHT_RELEASE_SECONDS)
	slot.owner = entry
	entry.slot = slot
	local colour = Color3.fromRGB(light.colour[1], light.colour[2], light.colour[3])
	local tint = entry.tint
	slot.light.Color = if tint then Color3.new(colour.R * tint.R, colour.G * tint.G, colour.B * tint.B) else colour
	slot.light.Range = math.min(light.range * entry.scale, MAX_RANGE)
	slot.light.Enabled = true
	slot.part.Position = here
end

-- Each frame: every light follows its book's point and clock, and a released light fades out. The lights that shine
-- are listed for FxLibrary.shining.
local function stepLights(dt: number)
	local listed: { Shine } = {}
	for _, slot in slots do
		local owner = slot.owner
		if owner and owner.done then
			local loop = owner.book.mode == BOOK_MODES.LOOP
			local light = owner.book.light :: Light
			release(
				slot,
				if loop then light.fall or Constants.LIGHT_RELEASE_SECONDS else Constants.LIGHT_RELEASE_SECONDS
			)
			owner = nil
		end
		slot.fade = math.max(0, slot.fade - slot.fadeRate * dt)
		local brightness = slot.fade
		if owner then
			local light = owner.book.light :: Light
			local loop = owner.book.mode == BOOK_MODES.LOOP
			-- A one-shot book that a loop plays (a cue's `hold`) lights each time round.
			local t = if loop then owner.clock else owner.clock % FxFrames.length(owner.book)
			local level = envelope(light, t, loop)
			local flicker = light.flicker or 0
			if flicker > 0 then
				level *= math.max(0, 1 + 2 * flicker * math.noise(owner.clock * (light.rate or 12), owner.seed))
			end
			brightness = math.max(brightness, light.brightness * level * FxLibrary.lightScale)
			slot.part.Position = lightAt(owner, light)
		end
		slot.light.Brightness = brightness
		slot.light.Enabled = owner ~= nil or brightness > 0.001
		if brightness > 0.001 then
			table.insert(listed, {
				position = slot.part.Position,
				colour = slot.light.Color,
				brightness = brightness,
				range = slot.light.Range,
			})
		end
	end
	shine = listed
end

local function finish(entry: Playing)
	entry.done = true
	for _, layer in entry.layers do
		layer.gui:Destroy()
	end
	if entry.anchor then
		entry.anchor:Destroy()
	end
end

local function showAt(entry: Playing)
	for _, layer in entry.layers do
		local frame = FxFrames.at(layer.book, entry.elapsed)
		if frame ~= layer.shown then
			showFrame(layer, frame)
		end
		if layer.alongSight then
			sight(layer)
		end
		if layer.graded ~= gradeStamp then
			layer.label.ImageColor3 = times(layer.tint, gradeColour)
			layer.canvas.Brightness = layer.brightness * gradeGain
			layer.graded = gradeStamp
		end
	end
end

local function start(name: string, at: BasePart | Attachment | Vector3, once: boolean, options: Options?): Handle
	local book = ready(name)
	if not book then
		return NOTHING
	end
	local chosen: Options = options or {}
	local glow = if book.glow then ready(book.glow) else nil
	-- A loop of a loop book starts at a random frame, so that two loops of one book do not flicker together; a
	-- one-shot book that a loop holds (a mage's charge) starts at its first frame, as its moment is drawn, or `start`
	-- seconds in (never past its last frame).
	local length = FxFrames.length(book)
	local into = math.clamp(chosen.start or 0, 0, FxFrames.lastStart(book))
	local entry: Playing = {
		layers = {},
		elapsed = if once or book.mode ~= BOOK_MODES.LOOP then into else math.random() * length,
		length = if once then length else nil,
		speed = chosen.speed or 1,
		anchor = nil,
		done = false,
		book = book,
		at = at,
		scale = chosen.scale or 1,
		mirror = chosen.mirror == true,
		tint = chosen.tint,
		clock = if once or book.mode ~= BOOK_MODES.LOOP then into else 0,
		seed = math.random() * 100 + 0.5,
		slot = nil,
	}
	if book.floor then
		local ground = if typeof(at) == "Vector3"
			then at
			elseif at:IsA("Attachment") then at.WorldPosition
			else (at :: BasePart).Position
		entry.at = ground
		if glow and book.glow then
			table.insert(entry.layers, addFloorLayer(book.glow, glow, ground, 0, chosen))
		end
		table.insert(entry.layers, addFloorLayer(name, book, ground, 0.01, chosen))
	else
		local adornee: Instance
		if typeof(at) == "Vector3" then
			local part = anchorAt(at)
			adornee = part
			entry.anchor = part
		else
			adornee = at
		end
		if glow and book.glow then
			table.insert(entry.layers, addLayer(book.glow, glow, adornee, Constants.GLOW_BEHIND_STUDS, chosen))
		end
		table.insert(entry.layers, addLayer(name, book, adornee, 0, chosen))
	end
	showAt(entry)
	if book.light and chosen.light ~= false then
		claim(entry, book.light)
	end
	table.insert(playing, entry)
	return {
		Stop = function(_: Handle)
			finish(entry)
		end,
	}
end

-- Loops a book on `at`: a part, an attachment or a point in the world. Each loop of a loop book starts at a random
-- frame, so that two loops of one book do not flicker together.
function FxLibrary.loop(name: string, at: BasePart | Attachment | Vector3, options: Options?): Handle
	return start(name, at, false, options)
end

-- Plays a book one time on a part, an attachment or a point in the world, then removes it.
function FxLibrary.play(name: string, at: BasePart | Attachment | Vector3, options: Options?): Handle
	return start(name, at, true, options)
end

local function first(name: string): boolean
	for _, pattern in Constants.FIRST_BOOK_PATTERNS do
		if string.find(name, pattern) then
			return true
		end
	end
	return false
end

-- Every book a skill or a reaction cues (BattleData), with the glows they play.
local function cued(): { [string]: boolean }
	local names: { [string]: boolean } = {}
	local function add(name: string?)
		local book = name and BOOKS[name]
		if name and book then
			names[name] = true
			if book.glow then
				names[book.glow] = true
			end
		end
	end
	for _, skill in BattleData.skills do
		local cues = skill.cues
		for _, cue in (cues and cues.fx) or {} do
			add(cue.book)
		end
	end
	for _, reaction in BattleData.reactions do
		for _, cue in reaction.fx or {} do
			add(cue.book)
		end
	end
	return names
end

-- The sheets the books `names` draw, with their glows', as content ids, for a scope to hold (TextureResidency). A book
-- that cannot show has none.
function FxLibrary.images(names: { string }): { string }
	local list: { string } = {}
	local seen: { [number]: boolean } = {}
	local function add(name: string): Book?
		local book = ready(name)
		if book and not seen[book.id] then
			seen[book.id] = true
			table.insert(list, ASSET_URI_PREFIX .. tostring(book.id))
		end
		return book
	end
	for _, name in names do
		local book = add(name)
		if book and book.glow then
			add(book.glow)
		end
	end
	return list
end

-- The books any battle may show whatever its fighters do: the judgements, the hits and the opening
-- (FIRST_BOOK_PATTERNS).
function FxLibrary.firstBooks(): { string }
	local names = {}
	for name in BOOKS do
		if first(name) then
			table.insert(names, name)
		end
	end
	table.sort(names)
	return names
end

-- Asks for every book's sheet at client start, the battle UI's images (UiArt.json) first, then the first books, then
-- every book BattleData cues, then the rest, so each is on the device when a scope holds it. Asking fetches the file
-- and loads no texture (measured: PreloadAsync of all 242 sheets added 0 MB of texture memory). A sheet is held while a
-- scene may show it (TextureResidency), not drawn once to warm it: one drawn and let go is dropped seconds later, and
-- drawing all 242 at once raised texture memory by about 290 MB.
function FxLibrary.preload()
	task.spawn(function()
		local uiIds = {}
		local images = UiArt.images
		for _, record in if type(images) == "table" then images else {} do
			local id = if type(record) == "table" then record.id else nil
			if type(id) == "number" and id ~= 0 then
				table.insert(uiIds, ASSET_URI_PREFIX .. tostring(id))
			end
		end
		pcall(ContentProvider.PreloadAsync, ContentProvider, uiIds)
		local battle = cued()
		local groups: { { string } } = { {}, {}, {} }
		local names = {}
		for name, book in BOOKS do
			if book.id ~= 0 then
				table.insert(names, name)
			end
		end
		table.sort(names)
		for _, name in names do
			table.insert(
				groups[if first(name) then 1 elseif battle[name] then 2 else 3],
				ASSET_URI_PREFIX .. tostring(BOOKS[name].id)
			)
		end
		for _, ids in groups do
			pcall(ContentProvider.PreloadAsync, ContentProvider, ids)
		end
	end)
end

RunService.RenderStepped:Connect(function(dt: number)
	local now = os.clock()
	local scale = 1
	for k = #slows, 1, -1 do
		if now >= slows[k].untilTime then
			table.remove(slows, k)
		else
			scale = math.min(scale, slows[k].scale)
		end
	end
	FxLibrary.timeScale = scale
	local i = 1
	while i <= #playing do
		local entry = playing[i]
		local step = dt * FxLibrary.timeScale * entry.speed
		entry.elapsed += step
		entry.clock += step
		local length = entry.length
		local main = entry.layers[#entry.layers]
		if entry.done or main.gui.Parent == nil or (length and entry.elapsed >= length) then
			finish(entry)
			playing[i] = playing[#playing]
			playing[#playing] = nil
		else
			showAt(entry)
			i += 1
		end
	end
	stepLights(dt)
end)

return FxLibrary
