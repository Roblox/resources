-- The big words of the battle's best moments, on their own layer over the world and the UI.
-- Sizes are in units of a 1080-row screen, drawn at
-- UiKit.px on this layer, which is placed in screen pixels: PERFECT is the largest word of a hit (at most 100, its
-- chain's growth too) and holds over a soft gold glow;
-- FLAWLESS, the rating of an action whose every beat was Perfect, is TEXT_BREAK at most, on the last hit (its number
-- stands clear above it: Callouts' lift); BREAK stands across the broken foe in small capitals (its B at TEXT_BREAK /
-- SMALL_CAPS_SHARE, the rest at TEXT_BREAK), a dark steel-blue in a white halo; GOOD is silver; PARRY,
-- COUNTER, EVADE and WEAK have colours of their own. Every other word is a light fill in a dark stroke (WEAK too: a
-- light rim on its pale top once lost its letters); none is light on light. A word stamps in whole (letters that landed
-- one by one read as a broken word in any still frame), centred across on the hit with its baseline at the unit's head
-- (HEAD_STUDS over the point it is given, followed every frame as the camera moves), so the foe's marks under its feet
-- stay in view, and keeps between the turn column and the party panel (SIDE_ROOM units from each side of the screen).
-- No word holds longer than 0.9 s. A new word takes the place of the one on screen, and a new action or a new turn
-- clears the last one's (Judgements.dismiss).
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Constants = require(script.Constants)
local Types = require(script.Types)
local UiKit = require(script.Parent.UiKit)
local UiKitConstants = require(script.Parent.UiKit.Constants)

local Judgements = {}

type Style = Types.Style

-- The word on screen as it follows its point: the point, the word's height and half width in screen pixels, and when
-- its fade's lift began.
type Tracked = { holder: Frame, glow: ImageLabel?, point: Vector3?, size: number, half: number, outAt: number? }

local KINDS = Constants.KINDS
local STYLES = Constants.STYLES

local SIZE = UiKit.SIZE
-- Each word's height in units: its own, or the UiKit text size it stands at.
local HEIGHTS: { [string]: number } = {
	[KINDS.PERFECT] = Constants.PERFECT_SIZE,
	[KINDS.FLAWLESS] = SIZE.TEXT_BREAK,
	[KINDS.BREAK] = SIZE.TEXT_BREAK,
	[KINDS.PARRY] = Constants.PARRY_SIZE,
	[KINDS.COUNTER] = Constants.COUNTER_SIZE,
	[KINDS.EVADE] = SIZE.TEXT_CALLOUT,
	[KINDS.WEAK] = SIZE.TEXT_CALLOUT,
	[KINDS.GOOD] = SIZE.TEXT_CALLOUT,
}
-- The largest a word grows with its chain, in units.
local MOST: { [string]: number } = {
	[KINDS.PERFECT] = Constants.PERFECT_MOST_SIZE,
	[KINDS.FLAWLESS] = SIZE.TEXT_BREAK,
}
-- A run's two sheets by name: Judgements.silhouette tells the halo's from the fill's.
local HALO_NAME = "Halo"
local FILL_NAME = "Fill"

local gui: ScreenGui? = nil
local shown: Frame? = nil
local shownGlow: ImageLabel? = nil
local shownAt = 0
-- The word on screen follows its point every frame (its baseline at the point's head, as the camera sways, shakes and
-- punches), so a number over it (Callouts, placed in screen pixels from the same head) keeps its gap.
local tracked: Tracked? = nil
local follower: RBXScriptConnection? = nil

local function layer(): ScreenGui
	if gui and gui.Parent then
		return gui
	end
	local made = UiKit.screen("BattleJudgements", Constants.DISPLAY_ORDER)
	gui = made
	return made
end

-- One run of letters in the shout face, with a vertical gradient and a heavy dark outline; with a halo, a copy behind
-- it in the halo's colour, its stroke HALO_THICKNESS units wider (both strokes set against the holder's UIScale,
-- `fit`, so they draw at their units). Returns the run (a frame as large as its letters) and its labels.
local function letters(parent: Instance, style: Style, value: string, size: number, fit: number): (Frame, { TextLabel })
	local run: Frame = UiKit.make("Frame", {
		Parent = parent,
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		ZIndex = 2,
	})
	local thickness = if style.halo
		then math.max(2, UiKit.px(Constants.STROKE_THICKNESS)) / fit
		else UiKit.strokeBig(size)
	local labels: { TextLabel } = {}
	local function sheet(colour: Color3?, edge: Color3, width: number, z: number): TextLabel
		local label: TextLabel = UiKit.make("TextLabel", {
			Name = if colour then HALO_NAME else FILL_NAME,
			Parent = run,
			BackgroundTransparency = 1,
			AutomaticSize = Enum.AutomaticSize.XY,
			Size = UDim2.fromOffset(0, 0),
			Text = value,
			TextSize = size,
			FontFace = UiKit.SHOUT,
			TextColor3 = colour or Color3.new(1, 1, 1),
			ZIndex = z,
		})
		if not colour then
			UiKit.make("UIGradient", {
				Parent = label,
				Rotation = 90,
				Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, style.top),
					ColorSequenceKeypoint.new(0.45, style.top:Lerp(style.bottom, 0.35)),
					ColorSequenceKeypoint.new(0.55, style.bottom),
					ColorSequenceKeypoint.new(1, style.bottom:Lerp(Color3.new(0, 0, 0), 0.25)),
				}),
			})
		end
		UiKit.make("UIStroke", {
			Parent = label,
			Color = edge,
			Thickness = width,
			LineJoinMode = Enum.LineJoinMode.Round,
		})
		table.insert(labels, label)
		return label
	end
	if style.halo then
		sheet(style.halo, style.halo, thickness + UiKit.px(Constants.HALO_THICKNESS) / fit, 1)
	end
	sheet(nil, style.stroke, thickness, 2)
	return run, labels
end

-- The height in units that judgement `kind` draws at (with `count`'s growth), for a number that must clear it.
function Judgements.size(kind: string, count: number?): number
	local style = STYLES[kind]
	if not style then
		return 0
	end
	local grow = if count and count >= 2 then 1 + 0.1 * math.min(count - 1, 3) else 1
	-- Small capitals stand as tall as their capital.
	return math.min(HEIGHTS[kind] * grow, MOST[kind] or math.huge)
		/ (if style.smallCaps then Constants.SMALL_CAPS_SHARE else 1)
end

-- Takes the word on screen away at once (a new action starts).
function Judgements.dismiss()
	if shown then
		shown:Destroy()
		shown = nil
	end
	if shownGlow then
		shownGlow:Destroy()
		shownGlow = nil
	end
end

-- Lets the word on screen go when the turn passes (BattleUI, as the turn column moves): it fades now, or once it has
-- stood MIN_UP_SECONDS, so no word stands over the next actor's turn.
function Judgements.release()
	local holder = shown
	local glow = shownGlow
	if not holder then
		return
	end
	task.delay(math.max(0, shownAt + Constants.MIN_UP_SECONDS - os.clock()), function()
		if shown ~= holder or not holder.Parent then
			return
		end
		local out = TweenInfo.new(Constants.RELEASE_FADE_SECONDS)
		for _, label in holder:GetDescendants() do
			if label:IsA("TextLabel") then
				TweenService:Create(label, out, { TextTransparency = 1 }):Play()
			elseif label:IsA("UIStroke") then
				TweenService:Create(label, out, { Transparency = 1 }):Play()
			end
		end
		if glow and glow.Parent then
			TweenService:Create(glow, out, { ImageTransparency = 1 }):Play()
		end
		task.delay(Constants.RELEASE_FADE_SECONDS, function()
			if shown == holder then
				Judgements.dismiss()
			end
		end)
	end)
end

-- Where a word stands now: its middle, so that its baseline is at the head over `point` (the screen's middle without
-- one), inside SIDE_ROOM of the screen's sides (`half`: half its width) and the safe area's top and foot, less its
-- fade's lift.
local function placeWord(point: Vector3?, size: number, half: number, lift: number): Vector2
	local camera = workspace.CurrentCamera
	local viewport = camera.ViewportSize
	local centre = Vector2.new(viewport.X / 2, viewport.Y * 0.42)
	if point then
		local at = camera:WorldToViewportPoint(point + Vector3.new(0, Constants.HEAD_STUDS, 0))
		centre = Vector2.new(at.X, at.Y - Constants.BASELINE_SHARE * size)
	end
	local left = UiKit.px(Constants.SIDE_ROOM) + half
	local right = viewport.X - UiKit.px(Constants.SIDE_ROOM) - half
	return Vector2.new(
		if left > right then viewport.X / 2 else math.clamp(centre.X, left, right),
		math.clamp(centre.Y, viewport.Y * (Constants.SAFE_SHARE + 0.08), viewport.Y * (1 - Constants.SAFE_SHARE - 0.2))
			- lift
	)
end

-- Moves the word on screen to its place of the moment (every frame).
local function follow()
	local word = tracked
	if not word then
		return
	end
	if not word.holder.Parent then
		tracked = nil
		return
	end
	local t = if word.outAt then math.clamp((os.clock() - word.outAt) / Constants.OUT_SECONDS, 0, 1) else 0
	local at = placeWord(word.point, word.size, word.half, word.size * 0.5 * t * t)
	word.holder.Position = UDim2.fromOffset(at.X, at.Y)
	if word.glow and word.glow.Parent then
		word.glow.Position = UDim2.fromOffset(at.X, at.Y)
	end
end

-- Shows judgement `kind` at `point` (a world point; nil for the screen's middle). `count` (2 or more) adds the
-- chain's count, as "PERFECT x3", and makes the word bigger.
function Judgements.show(kind: string, point: Vector3?, count: number?)
	local style = STYLES[kind]
	if not style then
		return
	end
	local root = layer()
	local chain = count and count >= 2
	-- The word's height in screen pixels; its letters draw at no more than MAX_TEXT_SIZE, and the holder's UIScale
	-- makes up the rest.
	local size = math.floor(UiKit.px(Judgements.size(kind, count)))
	local textSize = math.min(size, UiKitConstants.MAX_TEXT_SIZE)
	-- Inside the sides, the whole word: its width from its letters (the chain's tail too; small capitals narrower).
	local across = if style.smallCaps then 1 + Constants.SMALL_CAPS_SHARE * (#style.word - 1) else #style.word
	local half = size * Constants.LETTER_WIDTH * (across + (if chain then 1.5 else 0)) / 2
	-- The baseline at the head: the box's middle BASELINE_SHARE of the word's height over it.
	local followed = if style.centre then nil else point
	local centre = placeWord(followed, size, half, 0)
	Judgements.dismiss()
	local holder: Frame = UiKit.make("Frame", {
		Parent = root,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(centre.X, centre.Y),
		Size = UDim2.fromOffset(0, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundTransparency = 1,
		Rotation = style.tilt,
	}, { UiKit.make("UIScale", { Scale = size / textSize }) })
	shown = holder
	shownAt = os.clock()
	local word: Tracked = { holder = holder, glow = nil, point = followed, size = size, half = half, outAt = nil }
	tracked = word
	if not follower then
		follower = RunService.RenderStepped:Connect(follow)
	end
	UiKit.make("UIListLayout", {
		Parent = holder,
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		-- Small capitals stand on their feet (each run's foot moved to its baseline by its padding); other runs
		-- centred.
		VerticalAlignment = if style.smallCaps then Enum.VerticalAlignment.Bottom else Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, -math.floor(textSize * 0.04)),
	})
	if style.glow then
		local glow: ImageLabel = UiKit.make("ImageLabel", {
			Parent = root,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(centre.X, centre.Y),
			Size = UDim2.fromOffset(size * #style.word * 0.95, size * 2.1),
			BackgroundTransparency = 1,
			Image = UiKit.image(Constants.GLOW_IMAGE),
			ImageColor3 = style.glow,
			ImageTransparency = 1,
			ZIndex = 1,
		})
		shownGlow = glow
		if tracked and tracked.holder == holder then
			tracked.glow = glow
		end
		TweenService:Create(glow, TweenInfo.new(0.12), { ImageTransparency = 0.35 }):Play()
		task.delay(0.2 + style.hold, function()
			if glow.Parent then
				TweenService:Create(glow, TweenInfo.new(0.3), { ImageTransparency = 1 }):Play()
			end
		end)
		task.delay(0.6 + style.hold, function()
			glow:Destroy()
			if shownGlow == glow then
				shownGlow = nil
			end
		end)
	end
	-- The runs of letters: the word (in small capitals, its first letter and the rest, their baselines on one line),
	-- then a chain's count.
	local parts: { Frame } = {}
	local labels: { TextLabel } = {}
	local function add(value: string, at: number): Frame
		local run, made = letters(holder, style, value, at, size / textSize)
		run.LayoutOrder = #parts + 1
		table.insert(parts, run)
		table.move(made, 1, #made, #labels + 1, labels)
		return run
	end
	if style.smallCaps then
		add(string.sub(style.word, 1, 1), textSize)
		local small = math.floor(textSize * Constants.SMALL_CAPS_SHARE)
		local rest = add(string.sub(style.word, 2), small)
		-- A line's foot lies 0.217 of its TextSize under the baseline: the smaller run stands that much higher.
		UiKit.make("UIPadding", { Parent = rest, PaddingBottom = UDim.new(0, math.floor(0.217 * (textSize - small))) })
	else
		add(style.word, textSize)
	end
	if chain then
		add(string.format(Constants.CHAIN_FORMAT, count :: number), math.floor(textSize * 0.55))
	end
	-- In: the whole word stamps from STAMP_SCALE (a slam from SLAM_SCALE) times its size, overshooting a little.
	for _, label in parts do
		local scale: UIScale = UiKit.make("UIScale", {
			Parent = label,
			Scale = if style.slam then Constants.SLAM_SCALE else Constants.STAMP_SCALE,
		})
		TweenService:Create(scale, TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.92 })
			:Play()
		task.delay(0.1, function()
			TweenService:Create(scale, TweenInfo.new(0.14, Enum.EasingStyle.Back), { Scale = 1 }):Play()
		end)
	end
	-- Out: lifts, grows a little and fades.
	local settle = 0.24
	task.delay(settle + style.hold, function()
		if not holder.Parent then
			return
		end
		local out = TweenInfo.new(Constants.OUT_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		if tracked and tracked.holder == holder then
			tracked.outAt = os.clock()
		end
		for _, label in labels do
			TweenService:Create(label, out, { TextTransparency = 1 }):Play()
			TweenService:Create(label:FindFirstChildOfClass("UIStroke") :: UIStroke, out, { Transparency = 1 }):Play()
		end
	end)
	task.delay(settle + style.hold + 0.3, function()
		holder:Destroy()
		if shown == holder then
			shown = nil
		end
	end)
end

-- A flat copy of the word on screen in `colour` (no gradient, stroke or halo, settled at its size), on `parent`, a
-- layer placed in screen pixels as this one is: an impact frame draws the word in black on its white and in white on
-- its black (BattleScreen.impact). nil when no word shows.
function Judgements.silhouette(parent: Instance, colour: Color3): GuiObject?
	local holder = shown
	if not (holder and holder.Parent) then
		return nil
	end
	local copy = holder:Clone()
	for _, item in copy:GetDescendants() do
		if item:IsA("UIGradient") or item:IsA("UIStroke") then
			item:Destroy()
		elseif item:IsA("UIScale") and item.Parent ~= copy then
			-- A run's stamp, settled.
			item.Scale = 1
		elseif item:IsA("TextLabel") then
			item.TextColor3 = colour
			item.TextTransparency = if item.Name == HALO_NAME then 1 else 0
		end
	end
	copy.Parent = parent
	return copy
end

function Judgements.clear()
	shown = nil
	shownGlow = nil
	tracked = nil
	if gui then
		gui:Destroy()
		gui = nil
	end
end

return Judgements
