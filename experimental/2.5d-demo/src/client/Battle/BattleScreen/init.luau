-- Effects over the whole screen: the battle's opening (the battle_intro book, a three.js flipbook, played over
-- the view), flashes, the black-and-white impact frames of the biggest hits, the Break's slow motion and a fade.
--
-- Photosensitivity: the screen allows at most FLASH_BUDGET full-screen flashes in any one second (WCAG 2.3.1, "three
-- flashes"); an impact frame counts as two. Past the budget, or with the local player's ReduceFlashes attribute on, a
-- flash becomes a soft darkening that does not flash (an edge flash becomes nothing). A flash is at most FLASH_MOST
-- strong, except the opening's; impact frames and focus lines are only for a Break and a FLAWLESS finisher
-- (BattleFeedback), and while an impact frame shows the battle's HUD steps aside, so its words never sit as coloured
-- blots on the white. The Break keeps BREAK_RESERVE of the budget for itself: every other flash stops short of it, so a
-- parry or a Perfect just before never takes the Break's own moment (otherwise a Break after a parry shows no edge
-- flash); with too little left for its impact frame and its edge flash both, the Break keeps its edge flash. The impact
-- frame draws over every layer (IMPACT_ORDER: over the flashes and the settings gear), a flash asked for during its
-- frames waits until they end, and the big word of the moment (BREAK, FLAWLESS) draws in it flat: black on the white,
-- white on the black (a flash over the impact frame would leave a flat mauve screen with a lavender BREAK).
--
-- A battle's flashes never veil the HUD: they draw over the world and under the battle UI (the world layer,
-- DisplayOrder 15). The judgements' flash is an edge flash (the judge_edge book, tinted): light floods in from the
-- screen's edges and the middle stays clear, held for EDGE_HOLD_SECONDS, then gone over EDGE_FALL_SECONDS (a full
-- white cover, 0.65 fading over 0.35 s, reads as a milky washout with the HUD under it). Only the opening and the
-- fade cover everything.
--
-- The stage dim (BattleScreen.dim), which darkens and cools the stage under a warm effect (the stage deep
-- blue, the burst the only warm thing): a grade on the world alone (a ColorCorrectionEffect: screen GUI takes no post
-- effect, so the HUD keeps its colours) that lowers the brightness and the saturation, raises the contrast a little and
-- tints toward DIM_TINT, for a cast's span and a big hit's moment. The effect books take the tint's inverse
-- (FxLibrary.grade), so they keep their own hue on the cooled stage, and half the light it takes from them. A request
-- may name its own tint (the Break floods the stage in ice blue) and go past depth 1. A grade of -0.06 brightness
-- measured as only about 0.02 on the stage; the target is the stage band's mean falling from about 0.31 to 0.22 under
-- Fireball and Holy Light (not yet measured with these values). The dim stays subtle, so the effect reads on a lit
-- stage: every request but the Break's is taken at ViewConfig.battle.stageDim of its depth (0.5), so a spell's span and
-- a big hit only shade the stage; the Break keeps its full ice-blue flood, its own moment.
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.GameShared
local SharedConstants = require(Shared.Constants)
local SharedTypes = require(Shared.Types)
local FxArt = require(Shared.FxArt) :: SharedTypes.FxArt
local FxFrames = require(Shared.FxFrames)
local View = require(Shared.ViewConfig) :: SharedTypes.ViewConfig
local FxLibrary = require(script.Parent.Parent.FxLibrary)
local ClientConstants = require(script.Parent.Constants)
local Judgements = require(script.Parent.Judgements)
local SpriteCutout = require(script.Parent.SpriteCutout)
local Constants = require(script.Constants)

-- What BattleScreen.fadeThrough runs while the screen is black.
type DuringFade = () -> ()

local BOOKS = Constants.BOOKS
local ASSET_URI_PREFIX = SharedConstants.ASSET_URI_PREFIX
local WHITE = Color3.new(1, 1, 1)

local BattleScreen = {}

BattleScreen.FADE_OUT = Constants.FADE_OUT_SECONDS

local gui: ScreenGui? = nil
local impactGui: ScreenGui? = nil
local frameGui: ScreenGui? = nil
local hudGui: ScreenGui? = nil
local flashes: { number } = {}
-- When the impact frame of the moment ends (os.clock); a flash waits for it.
local impactUntil = 0
-- The stage dim's requests ({ depth, from, untilTime, rise }, os.clock), its level of the moment (0 to 1), its grade
-- and the step that eases it while it is on.
type Dim = { depth: number, from: number, untilTime: number, rise: number, tint: Color3 }
local dims: { Dim } = {}
local dimLevel = 0
-- The tint of the deepest request of the moment, kept while the dim lets go.
local dimTint = Constants.DIM_TINT
local dimGrade: ColorCorrectionEffect? = nil
local dimStep: RBXScriptConnection? = nil

local function screen(): ScreenGui
	if gui and gui.Parent then
		return gui
	end
	local made = Instance.new("ScreenGui")
	made.Name = "BattleScreen"
	made.IgnoreGuiInset = true
	made.ResetOnSpawn = false
	made.DisplayOrder = 50
	made.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	gui = made
	return made
end

-- The impact frame's own layer, over everything else on the screen while it shows.
local function frameScreen(): ScreenGui
	if frameGui and frameGui.Parent then
		return frameGui
	end
	local made = Instance.new("ScreenGui")
	made.Name = "BattleImpactFrame"
	made.IgnoreGuiInset = true
	made.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	made.ResetOnSpawn = false
	made.DisplayOrder = Constants.IMPACT_ORDER
	made.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	frameGui = made
	return made
end

-- The colour-split jolts and the focus lines draw over the world and under the battle UI (DisplayOrder 20), so names
-- and numbers stay.
local function impactScreen(): ScreenGui
	if impactGui and impactGui.Parent then
		return impactGui
	end
	local made = Instance.new("ScreenGui")
	made.Name = "BattleImpact"
	made.IgnoreGuiInset = true
	-- The camera's viewport (the device's safe area), so viewport points land where they point.
	made.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	made.ResetOnSpawn = false
	made.DisplayOrder = 15
	made.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	impactGui = made
	return made
end

-- The layer over the battle UI for books that play on its marks (BattleScreen.hudBook), in viewport pixels.
local function hudScreen(): ScreenGui
	if hudGui and hudGui.Parent then
		return hudGui
	end
	local made = Instance.new("ScreenGui")
	made.Name = "BattleHudFx"
	made.IgnoreGuiInset = true
	made.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	made.ResetOnSpawn = false
	made.DisplayOrder = Constants.HUD_BOOK_ORDER
	made.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	hudGui = made
	return made
end

local function cover(colour: Color3, transparency: number, parent: Instance?): Frame
	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = colour
	frame.BackgroundTransparency = transparency
	frame.BorderSizePixel = 0
	frame.Parent = parent or screen()
	return frame
end

-- The flashes left in the second's budget: for the Break (`reserved`) all of it, for anything else all but
-- BREAK_RESERVE. None with the player's ReduceFlashes on.
local function flashesLeft(reserved: boolean?): number
	if Players.LocalPlayer:GetAttribute(SharedConstants.REDUCE_FLASHES_ATTRIBUTE) then
		return 0
	end
	local now = os.clock()
	for i = #flashes, 1, -1 do
		if now - flashes[i] > 1 then
			table.remove(flashes, i)
		end
	end
	return Constants.FLASH_BUDGET - (if reserved then 0 else Constants.BREAK_RESERVE) - #flashes
end

-- Takes `count` flashes from the second's budget; false when they would pass it (all but BREAK_RESERVE of it unless
-- `reserved`, the Break's) or the player reduces flashes.
local function mayFlash(count: number, reserved: boolean?): boolean
	if count > flashesLeft(reserved) then
		return false
	end
	local now = os.clock()
	for _ = 1, count do
		table.insert(flashes, now)
	end
	return true
end

-- A dark pulse in place of a flash: the screen darkens a little and eases back over 0.3 s. A deep one is a
-- flash too (WCAG counts a fall and a rise), so above a fifth of darkness it takes the budget; past the
-- budget it stays shallow.
-- `world` draws it on the world layer, under the HUD; otherwise over everything (the opening).
local function darken(strength: number, world: boolean?)
	local depth = 0.35 * strength
	if depth > 0.2 and not mayFlash(1) then
		depth = 0.2
	end
	local frame = cover(Color3.new(0, 0, 0), 1 - depth, if world then impactScreen() else nil)
	local tween = TweenService:Create(frame, TweenInfo.new(0.3), { BackgroundTransparency = 1 })
	tween.Completed:Connect(function()
		frame:Destroy()
	end)
	tween:Play()
end

local function flashOf(colour: Color3, duration: number, strength: number, world: boolean?)
	-- Never over an impact frame: the flash comes once its frames end.
	local wait = impactUntil - os.clock()
	if wait > 0 then
		task.delay(wait, flashOf, colour, duration, strength, world)
		return
	end
	if not mayFlash(1) then
		darken(strength, world)
		return
	end
	local frame = cover(colour, 1 - strength, if world then impactScreen() else nil)
	local tween = TweenService:Create(frame, TweenInfo.new(duration), { BackgroundTransparency = 1 })
	tween.Completed:Connect(function()
		frame:Destroy()
	end)
	tween:Play()
end

-- A flash of colour that fades over `duration`, at most FLASH_MOST strong, over the world and under the HUD.
function BattleScreen.flash(colour: Color3, duration: number, strength: number?)
	flashOf(colour, duration, math.min(strength or Constants.FLASH_MOST, Constants.FLASH_MOST), true)
end

local function edgeOf(tint: Color3, strength: number, hold: number, reserved: boolean?)
	local wait = impactUntil - os.clock()
	if wait > 0 then
		task.delay(wait, edgeOf, tint, strength, hold, reserved)
		return
	end
	local book = FxArt.books[BOOKS.JUDGE_EDGE]
	if not (book and book.id ~= 0) or not mayFlash(1, reserved) then
		return
	end
	local label = Instance.new("ImageLabel")
	label.Name = "EdgeFlash"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Image = `{ASSET_URI_PREFIX}{book.id}`
	label.ImageColor3 = tint
	label.ImageTransparency = 1 - strength
	label.ImageRectSize = Vector2.new(book.cell[1], book.cell[2]) * book.scale
	label.ImageRectOffset = Vector2.new(book.pad, book.pad) * book.scale
	label.ResampleMode = Enum.ResamplerMode.Default
	label.ZIndex = 4
	label.Parent = impactScreen()
	local started = os.clock()
	local connection: RBXScriptConnection
	connection = RunService.RenderStepped:Connect(function()
		local t = os.clock() - started
		if t >= hold + Constants.EDGE_FALL_SECONDS or not label.Parent then
			connection:Disconnect()
			label:Destroy()
			return
		end
		-- Its first frame (the edges flooded) while it holds, then the book's own frames over the fall.
		local k = math.max(0, t - hold) / Constants.EDGE_FALL_SECONDS
		local frame = math.min(book.frames - 1, math.floor(k * book.frames))
		local column = frame % book.columns
		local row = math.floor(frame / book.columns)
		local across = book.cell[1] + 2 * book.pad
		local down = book.cell[2] + 2 * book.pad
		label.ImageRectOffset = Vector2.new(column * across + book.pad, row * down + book.pad) * book.scale
		label.ImageTransparency = 1 - strength * (1 - k) * (1 - k)
	end)
end

-- An edge flash in `tint`, `strength` opaque at most (EDGE_MOST), held `hold` seconds (EDGE_HOLD_SECONDS by default)
-- and gone over EDGE_FALL_SECONDS: over the world, under the HUD, the screen's middle clear. It takes one flash from
-- the second's budget and shows nothing past it or with ReduceFlashes on; asked for during an impact frame, it comes
-- as it ends.
function BattleScreen.edge(tint: Color3, strength: number?, hold: number?)
	edgeOf(tint, math.min(strength or Constants.EDGE_MOST, Constants.EDGE_MOST), hold or Constants.EDGE_HOLD_SECONDS)
end

local function smoothstep(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

-- What undoes the grade's tint `tint` on the effect books: a colour, each channel over the tint's, scaled so the
-- brightest stays 1 (an ImageColor3 cannot lift a channel), so a book keeps its hue; and a gain on the books'
-- brightness that gives back DIM_KEEP of the light the tint takes (all of it would push their cores into the bloom).
local function undoTint(tint: Color3): (Color3, number)
	local red = math.max(tint.R, 1e-3)
	local green = math.max(tint.G, 1e-3)
	local blue = math.max(tint.B, 1e-3)
	local least = math.min(red, green, blue)
	return Color3.new(least / red, least / green, least / blue), 1 + Constants.DIM_KEEP * (1 / least - 1)
end

local function stepDim(dt: number)
	local now = os.clock()
	local target = 0
	for i = #dims, 1, -1 do
		local request = dims[i]
		if now >= request.untilTime then
			table.remove(dims, i)
		elseif now >= request.from then
			local into = if request.rise > 0 then (now - request.from) / request.rise else 1
			local depth = request.depth * math.clamp(into, 0, 1)
			if depth > target then
				target = depth
				dimTint = request.tint
			end
		end
	end
	-- It follows a request's ramp in, and lets go over DIM_OUT_SECONDS.
	dimLevel = if target >= dimLevel then target else math.max(target, dimLevel - dt / Constants.DIM_OUT_SECONDS)
	local grade = dimGrade
	-- Eased up to depth 1, straight on past it.
	local k = smoothstep(dimLevel) + math.max(0, dimLevel - 1)
	local tint = Color3.new(
		math.clamp(1 + (dimTint.R - 1) * k, 0, 1),
		math.clamp(1 + (dimTint.G - 1) * k, 0, 1),
		math.clamp(1 + (dimTint.B - 1) * k, 0, 1)
	)
	if grade then
		grade.Brightness = Constants.DIM_BRIGHTNESS * k
		grade.Contrast = Constants.DIM_CONTRAST * k
		grade.Saturation = Constants.DIM_SATURATION * k
		grade.TintColor = tint
		grade.Enabled = dimLevel > 0
	end
	if dimLevel > 0 and grade then
		FxLibrary.grade(undoTint(tint))
	else
		FxLibrary.grade(WHITE, 1)
	end
	if dimLevel <= 0 and #dims == 0 and dimStep then
		dimStep:Disconnect()
		dimStep = nil
	end
end

-- A request of the stage dim, `depth` taken as it is (BattleScreen.dim takes it at ViewConfig.battle.stageDim).
local function request(from: number, to: number, depth: number, rise: number?, tint: Color3?)
	if to <= from then
		return
	end
	local now = os.clock()
	table.insert(dims, {
		depth = depth,
		from = now + from,
		untilTime = now + to,
		rise = rise or 0.1,
		tint = tint or Constants.DIM_TINT,
	})
	if not (dimGrade and dimGrade.Parent) then
		local made = Instance.new("ColorCorrectionEffect")
		made.Name = ClientConstants.STAGE_DIM_NAME
		made.Enabled = false
		made.Parent = Lighting
		dimGrade = made
	end
	if not dimStep then
		dimStep = RunService.RenderStepped:Connect(stepDim)
	end
end

-- Dims the stage from `from` to `to` seconds from now, `depth` deep (1: DIM_BRIGHTNESS, DIM_CONTRAST, DIM_SATURATION
-- and DIM_TINT; deeper goes on past them) times ViewConfig.battle.stageDim, easing in over `rise` seconds and out over
-- DIM_OUT_SECONDS once it ends, tinted `tint` (DIM_TINT by default); the deepest request of the moment wins, with its
-- tint.
function BattleScreen.dim(from: number, to: number, depth: number?, rise: number?, tint: Color3?)
	request(from, to, (depth or 1) * View.battle.stageDim, rise, tint)
end

-- Ends every stage dim at once (the battle's screen goes under a fade).
function BattleScreen.undim()
	table.clear(dims)
	dimLevel = 0
	stepDim(0)
	FxLibrary.grade(WHITE, 1)
end

-- Plays screen book `name` once in a square label centred on `centre` (screen pixels), `size` pixels across,
-- tinted `tint`, under `parent`. Returns the label, which it removes when the book ends.
function BattleScreen.screenBook(
	name: string,
	parent: Instance,
	centre: Vector2,
	size: number,
	tint: Color3
): ImageLabel?
	local book = FxArt.books[name]
	if not (book and book.id ~= 0) then
		return nil
	end
	local label = Instance.new("ImageLabel")
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromOffset(centre.X, centre.Y)
	label.Size = UDim2.fromOffset(size, size * book.cell[2] / book.cell[1])
	label.BackgroundTransparency = 1
	label.Image = `{ASSET_URI_PREFIX}{book.id}`
	label.ImageColor3 = tint
	label.ImageRectSize = Vector2.new(book.cell[1], book.cell[2]) * book.scale
	label.ResampleMode = if book.look == Constants.PIXEL_LOOK
		then Enum.ResamplerMode.Pixelated
		else Enum.ResamplerMode.Default
	label.ZIndex = 5
	label.Parent = parent
	local started = os.clock()
	local connection: RBXScriptConnection
	connection = RunService.RenderStepped:Connect(function()
		local frame = FxFrames.index(book, os.clock() - started)
		if frame >= book.frames or not label.Parent then
			connection:Disconnect()
			label:Destroy()
			return
		end
		local column = frame % book.columns
		local row = math.floor(frame / book.columns)
		local across = book.cell[1] + 2 * book.pad
		local down = book.cell[2] + 2 * book.pad
		label.ImageRectOffset = Vector2.new(column * across + book.pad, row * down + book.pad) * book.scale
	end)
	return label
end

-- Plays book `name` once over the HUD, centred on `centre` (viewport pixels), `size` pixels across: a foe's shield
-- cracking over its own shield mark (BattleFeedback), so the shards burst from the mark and are not hidden under it,
-- as a world book behind the HUD would be.
function BattleScreen.hudBook(name: string, centre: Vector2, size: number, tint: Color3?): ImageLabel?
	return BattleScreen.screenBook(name, hudScreen(), centre, size, tint or Color3.new(1, 1, 1))
end

-- An impact frame, as anime and fighting games stop on their biggest hits: for two frames the screen is white
-- with the units `keys` as black silhouettes and a black burst at `point`, then two frames black with a white
-- burst, then the scene again. `point` is the hit in the world. Past the budget it darkens instead.
local function impactOf(point: Vector3, keys: { string }, reserved: boolean?)
	if not mayFlash(2, reserved) then
		darken(1, true)
		return
	end
	local camera = workspace.CurrentCamera
	local root = frameScreen()
	local viewport = camera.ViewportSize
	local at = camera:WorldToViewportPoint(point)
	impactUntil = os.clock() + Constants.IMPACT_WHITE_SECONDS + Constants.IMPACT_BLACK_SECONDS
	-- Near the hit, inside the screen's middle: a burst at the edge covered a third of the screen.
	local edge = (1 - Constants.MIDDLE_SHARE) / 2
	local centre = Vector2.new(
		math.clamp(at.X, viewport.X * edge, viewport.X * (1 - edge)),
		math.clamp(at.Y, viewport.Y * edge, viewport.Y * (1 - edge))
	)
	local burst = viewport.Y * Constants.BURST_SHARE
	-- The HUD steps aside for the frame: its stroked words read as blots on the white.
	local player = Players.LocalPlayer
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	local hidden: { ScreenGui } = {}
	for _, name in Constants.HUD_SCREEN_NAMES do
		local layer = playerGui and playerGui:FindFirstChild(name)
		if layer and layer:IsA("ScreenGui") and layer.Enabled then
			layer.Enabled = false
			table.insert(hidden, layer)
		end
	end
	local white = cover(Color3.new(1, 1, 1), 0, root)
	white.ZIndex = 1
	local cutouts = {}
	for _, key in keys do
		local label = SpriteCutout.new(root, 3)
		if SpriteCutout.place(label, key, camera) then
			label.ImageColor3 = Color3.new(0, 0, 0)
		end
		table.insert(cutouts, label)
	end
	local star = BattleScreen.screenBook(BOOKS.IMPACT_STAR, root, centre, burst, Color3.new(0, 0, 0))
	-- The word of the moment, flat: black on the white, then white on the black.
	local word = Judgements.silhouette(root, Color3.new(0, 0, 0))
	if word then
		word.ZIndex = 6
	end
	task.delay(Constants.IMPACT_WHITE_SECONDS, function()
		white.BackgroundColor3 = Color3.new(0, 0, 0)
		for _, label in cutouts do
			label:Destroy()
		end
		if star then
			star.ImageColor3 = Color3.new(1, 1, 1)
		end
		if word then
			for _, label in word:GetDescendants() do
				if label:IsA("TextLabel") then
					label.TextColor3 = Color3.new(1, 1, 1)
				end
			end
		end
		task.delay(Constants.IMPACT_BLACK_SECONDS, function()
			white:Destroy()
			if star then
				star:Destroy()
			end
			if word then
				word:Destroy()
			end
			for _, layer in hidden do
				if layer.Parent then
					layer.Enabled = true
				end
			end
		end)
	end)
end

function BattleScreen.impact(point: Vector3, keys: { string })
	impactOf(point, keys)
end

-- A colour-split jolt on unit `key`, as the reference shakes a weakness hit: red and cyan copies of its sprite
-- jump either side of it for a few frames. Off with the local player's ColourSplit attribute false.
function BattleScreen.split(key: string)
	if Players.LocalPlayer:GetAttribute(SharedConstants.COLOUR_SPLIT_ATTRIBUTE) == false then
		return
	end
	local camera = workspace.CurrentCamera
	local root = impactScreen()
	for i, colour in { Color3.fromRGB(255, 60, 80), Color3.fromRGB(60, 230, 255) } do
		local label = SpriteCutout.new(root, 2)
		if SpriteCutout.place(label, key, camera) then
			label.ImageColor3 = colour
			label.ImageTransparency = 0.45
			label.Position += UDim2.fromOffset(if i == 1 then -6 else 6, 0)
		end
		task.delay(0.07, function()
			label:Destroy()
		end)
	end
end

-- Focus lines (anime concentration lines) that close on `point` for a moment, over the world and under the UI: only on
-- a Break and a FLAWLESS finisher (BattleFeedback). Drawn smooth (ResampleMode Default), just large enough to reach the
-- screen's farthest corner from `point`: capped at 3 screen pixels a texel (1080 pixels), the book ends in hard
-- vertical edges across a 1920-wide screen, worse than its softened dashes.
function BattleScreen.focusLines(point: Vector3, tint: Color3?)
	local camera = workspace.CurrentCamera
	local book = FxArt.books[BOOKS.FOCUS_LINES]
	if not book then
		return
	end
	local at = camera:WorldToViewportPoint(point)
	local view = camera.ViewportSize
	local reach = Vector2.new(math.max(at.X, view.X - at.X), math.max(at.Y, view.Y - at.Y)).Magnitude
	local size = 2 * reach
	local label = BattleScreen.screenBook(
		BOOKS.FOCUS_LINES,
		impactScreen(),
		Vector2.new(at.X, at.Y),
		size,
		tint or Color3.new(1, 1, 1)
	)
	if label then
		label.ResampleMode = Enum.ResamplerMode.Default
	end
end

-- The Break, its own moment (the stage floods in the blow's colour): at `point` an impact frame
-- with the units `keys` as silhouettes, then a full edge flash in break_shatter's ice white as it ends (held two
-- frames, the middle clear, the HUD untouched), both from the budget's reserve, so the hit before never takes them;
-- with room for only one, the edge flash. Under them the stage dims BREAK_DEPTH deep in BREAK_TINT for
-- BREAK_DIM_SECONDS, and slow motion holds for a moment.
function BattleScreen.breakMoment(point: Vector3?, keys: { string }?)
	if point and flashesLeft(true) >= 3 then
		impactOf(point, keys or {}, true)
	end
	edgeOf(Constants.BREAK_EDGE_COLOUR, Constants.EDGE_MOST, Constants.EDGE_HOLD_SECONDS, true)
	request(0, Constants.BREAK_DIM_SECONDS, Constants.BREAK_DEPTH, Constants.BREAK_RISE_SECONDS, Constants.BREAK_TINT)
	FxLibrary.slow(0.3, 0.45)
end

-- The opening: the battle_intro book over the whole screen, then a white flash. Yields until it ends.
function BattleScreen.intro()
	local book = FxArt.books[BOOKS.BATTLE_INTRO]
	if not (book and book.id ~= 0) then
		flashOf(Color3.new(1, 1, 1), 0.5, 1)
		task.wait(0.3)
		return
	end
	local label = Instance.new("ImageLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Image = `{ASSET_URI_PREFIX}{book.id}`
	label.ImageRectSize = Vector2.new(book.cell[1], book.cell[2]) * book.scale
	label.ResampleMode = if book.look == Constants.PIXEL_LOOK
		then Enum.ResamplerMode.Pixelated
		else Enum.ResamplerMode.Default
	label.ScaleType = Enum.ScaleType.Crop
	label.Parent = screen()
	local started = os.clock()
	local length = FxFrames.length(book)
	local connection
	connection = RunService.RenderStepped:Connect(function()
		local frame = math.min(book.frames - 1, FxFrames.index(book, os.clock() - started))
		local column = frame % book.columns
		local row = math.floor(frame / book.columns)
		local across = book.cell[1] + 2 * book.pad
		local down = book.cell[2] + 2 * book.pad
		label.ImageRectOffset = Vector2.new(column * across + book.pad, row * down + book.pad) * book.scale
	end)
	task.wait(length)
	connection:Disconnect()
	label:Destroy()
	flashOf(Color3.new(1, 1, 1), 0.45, 0.9)
end

-- Fades to black and back around `during`, which runs while the screen is black.
function BattleScreen.fadeThrough(during: DuringFade)
	local frame = cover(Color3.new(0, 0, 0), 1)
	TweenService:Create(frame, TweenInfo.new(0.35), { BackgroundTransparency = 0 }):Play()
	task.wait(0.4)
	BattleScreen.undim()
	during()
	local out = TweenService:Create(frame, TweenInfo.new(BattleScreen.FADE_OUT), { BackgroundTransparency = 1 })
	out.Completed:Connect(function()
		frame:Destroy()
	end)
	out:Play()
end

return BattleScreen
