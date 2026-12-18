-- A number that pops from a unit and falls away: damage, a heal, the hero's hurt, a Perfect's critical. The
-- numerals are UiKit.SHOUT's serif under a heavy dark outline; damage to a foe is pink-white in a dark red
-- outline, the party's hurt orange, a heal green, so the three never read alike. The bigger the hit, the bigger the
-- number (TEXT_DAMAGE). The number stays where the hit landed
-- (an attachment at the unit's point at that moment), so a foe that runs home after a counter leaves its number by
-- its word. It keeps the depth test (an AlwaysOnTop billboard drew nothing in the battle view), so it stands
-- NEARER_STUDS toward the camera from its point, in front of every sprite of the overlapped party, of a member who
-- lunges and of every `front` book (FxLibrary's FRONT_STUDS, 2.5), and shows where it would without (otherwise a hurt
-- "24" draws under its own flashed sprite and the archer's hood, and a goblin's slash cuts through the cleric's). A
-- billboard lies outside any scaled frame, so its sizes are UiKit.px of the tokens.
local TweenService = game:GetService("TweenService")

local Constants = require(script.Constants)
local UiKit = require(script.Parent.UiKit)
local UiKitConstants = require(script.Parent.UiKit.Constants)
local BattleActors = require(script.Parent.BattleActors)

local Callouts = {}

-- A number on screen: when it popped (os.clock), whether it stands over a word, its size in units and its figures,
-- how far the cascade set it across, and what draws it.
type Entry = {
	at: number,
	worded: boolean,
	-- A number with no word: its rise, stopped when a word comes (Callouts.lift).
	rise: Tween?,
	size: number,
	value: string,
	across: number,
	holder: BillboardGui,
	label: TextLabel,
	stroke: UIStroke,
	spot: Attachment,
	fading: boolean,
	-- When its fade ends (os.clock), once it fades.
	gone: number,
}

-- When a unit's last number popped (os.clock), and its step in the cascade.
type Cascade = { at: number, step: number }

local STYLES = Constants.STYLES
local LOOKS = Constants.LOOKS

-- Each look's height in units: its share of TEXT_DAMAGE, and a word's of TEXT_CALLOUT.
local HEIGHTS: { [string]: number } = {}
for style, look in LOOKS do
	local base = if style == STYLES.WORD then UiKit.SIZE.TEXT_CALLOUT else UiKit.SIZE.TEXT_DAMAGE
	HEIGHTS[style] = base * look.scale
end

local active = false
-- The numbers on screen by unit, newest last, and each unit's cascade (Constants.CASCADE_SECONDS).
local live: { [string]: { Entry } } = {}
local cascade: { [string]: Cascade } = {}

function Callouts.build(_root: Instance)
	active = true
	live = {}
	cascade = {}
end

-- The billboard's StudsOffsetWorldSpace for a number at `spot` that stands `up` studs over it: that height, and
-- NEARER_STUDS from there toward the camera, along the line of sight, so it shows on screen where it would stand
-- without.
local function offset(spot: Attachment, up: number): Vector3
	local lift = Vector3.new(0, up, 0)
	local camera = workspace.CurrentCamera
	if not camera then
		return lift
	end
	local toward = camera.CFrame.Position - (spot.WorldPosition + lift)
	return if toward.Magnitude > Constants.NEARER_STUDS * 2 then lift + toward.Unit * Constants.NEARER_STUDS else lift
end

-- How far over the head, in screen pixels, the middle of a number of `size` units stands over a word of `clear` units
-- (Constants.LIFT_GAP).
local function over(clear: number, size: number, value: string): number
	local foot = if string.find(value, "[34579]") then 0.42 else 0.28
	return UiKit.px(
		clear * Constants.WORD_CAP + UiKit.strokeBig(clear) + Constants.LIFT_GAP + size * foot + UiKit.strokeBig(size)
	)
end

-- Fades `entry` out over `seconds` and takes it away; a number already fading more slowly (its own hold's end) fades
-- over `seconds` from where it stands now.
local function fadeOut(key: string, entry: Entry, seconds: number)
	local now = os.clock()
	if entry.fading and entry.gone <= now + seconds then
		return
	end
	entry.fading = true
	entry.gone = now + seconds
	local out = TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	TweenService:Create(entry.label, out, { TextTransparency = 1 }):Play()
	TweenService:Create(entry.stroke, out, { Transparency = 1 }):Play()
	task.delay(seconds + 0.05, function()
		if entry.gone > os.clock() + 0.05 then
			return
		end
		entry.spot:Destroy()
		local list = live[key]
		local index = list and table.find(list, entry)
		if index then
			table.remove(list :: { Entry }, index)
		end
	end)
end

-- Pops `value` from unit `key` in the look `style` (Constants.STYLES: "damage", "weak", "crit", "heal", "hero" or
-- "word"). `clear` is the height in units of a word that shows on the same hit (Judgements.size): the number then
-- stands over the word (over) and does not rise.
function Callouts.pop(key: string, value: string, style: string?, clear: number?)
	local anchor = BattleActors.anchor(key)
	if not (active and anchor) then
		return
	end
	local known = if style and LOOKS[style] then style else STYLES.DAMAGE
	local look = LOOKS[known]
	local units = HEIGHTS[known]
	local big = look.big
	local size = UiKit.px(units)
	local textSize = math.min(size, UiKitConstants.MAX_TEXT_SIZE)
	local fit = size / textSize
	local worded = clear ~= nil and clear > 0
	-- The cascade's step, and the older numbers of this unit fade at once.
	local now = os.clock()
	local last = cascade[key]
	local step = if last and now - last.at < Constants.CASCADE_SECONDS
		then (last.step + 1) % Constants.CASCADE_STEPS
		else 0
	cascade[key] = { at = now, step = step }
	for _, entry in live[key] or {} do
		fadeOut(key, entry, Constants.SUPERSEDE_SECONDS)
	end
	local across = if worded then 0 else step * Constants.CASCADE_ACROSS * size
	-- Over a word: the head, and the number that far over it on the screen; else BASE_STUDS up, the cascade's step
	-- lower.
	local lifted = if worded then over(clear :: number, units, value) else 0
	local down = if worded then -lifted else step * Constants.CASCADE_DOWN * size
	-- The hit's point: the number stays there when the unit moves on.
	local spot = Instance.new("Attachment")
	spot.Name = "Callout"
	spot.Parent = workspace.Terrain
	spot.WorldPosition = anchor.Position
	local start = offset(spot, if worded then Constants.HEAD_STUDS else Constants.BASE_STUDS)
	-- Tall enough for the cascade's lowest step, or the lift over a word, centred on the start.
	local room = if worded then lifted else Constants.CASCADE_DOWN * size * (Constants.CASCADE_STEPS - 1)
	local holder: BillboardGui = UiKit.make("BillboardGui", {
		Parent = spot,
		Adornee = spot,
		Size = UDim2.fromOffset(size * 5, size * 1.6 + 2 * room),
		StudsOffsetWorldSpace = start,
		AlwaysOnTop = false,
		LightInfluence = 0,
	})
	-- Centred (less the cascade's step), and 1 / fit of its box, so that its UIScale (fit at rest) fills the box and
	-- the pop grows from the middle: a UIScale grows a label from its AnchorPoint.
	local label = UiKit.text(holder, value, textSize, UiKit.SHOUT, Color3.new(1, 1, 1), {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, across, 0.5, down),
		Size = UDim2.fromOffset(size * 5 / fit, size * 1.6 / fit),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	UiKit.make("UIGradient", {
		Parent = label,
		Rotation = 90,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, look.top),
			ColorSequenceKeypoint.new(0.5, look.top:Lerp(look.bottom, 0.5)),
			ColorSequenceKeypoint.new(1, look.bottom),
		}),
	})
	local stroke: UIStroke = UiKit.make("UIStroke", {
		Parent = label,
		Color = look.stroke,
		Thickness = UiKit.strokeBig(textSize),
		LineJoinMode = Enum.LineJoinMode.Round,
	})
	local scale: UIScale = UiKit.make("UIScale", { Parent = label, Scale = fit * (if big then 2.2 else 1.7) })
	TweenService:Create(scale, TweenInfo.new(if big then 0.22 else 0.16, Enum.EasingStyle.Back), { Scale = fit }):Play()
	-- A number without a word rises a little as it pops, then stands; one over a word stands still.
	local rise: Tween? = nil
	if not worded then
		local tween =
			TweenService:Create(holder, TweenInfo.new(0.35, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
				StudsOffsetWorldSpace = offset(spot, Constants.BASE_STUDS + Constants.RISE_STUDS),
			})
		tween:Play()
		rise = tween
	end
	local entry: Entry = {
		at = now,
		worded = worded,
		rise = rise,
		size = units,
		value = value,
		across = across,
		holder = holder,
		label = label,
		stroke = stroke,
		spot = spot,
		fading = false,
		gone = math.huge,
	}
	live[key] = live[key] or {}
	table.insert(live[key], entry)
	-- It holds, then fades in place.
	task.delay(if big then 0.75 else 0.55, function()
		fadeOut(key, entry, 0.3)
	end)
end

-- Lifts unit `key`'s numbers that stand now over a taller word of `clear` units that came on the same hit (a BREAK
-- after the hit's own word), so the new word never covers them.
function Callouts.lift(key: string, clear: number)
	local anchor = BattleActors.anchor(key)
	if not (active and anchor) then
		return
	end
	for _, entry in live[key] or {} do
		if not entry.fading then
			local goal = over(clear, entry.size, entry.value)
			local px = UiKit.px(entry.size)
			if not entry.worded then
				-- A number that stood with no word: now over the head, as a worded one, still nearer the camera.
				entry.worded = true
				if entry.rise then
					entry.rise:Cancel()
				end
				entry.holder.StudsOffsetWorldSpace = offset(entry.spot, Constants.HEAD_STUDS)
			elseif -entry.label.Position.Y.Offset >= goal then
				continue
			end
			entry.holder.Size = UDim2.fromOffset(px * 5, px * 1.6 + 2 * goal)
			TweenService:Create(entry.label, TweenInfo.new(0.1, Enum.EasingStyle.Quad), {
				Position = UDim2.new(0.5, entry.across, 0.5, -goal),
			}):Play()
		end
	end
end

-- Lets every number go when the turn passes (BattleUI, as the turn column moves): each fades once it has stood
-- MIN_UP_SECONDS.
function Callouts.release()
	for key, list in live do
		for _, entry in list do
			task.delay(math.max(0, entry.at + Constants.MIN_UP_SECONDS - os.clock()), function()
				fadeOut(key, entry, 0.15)
			end)
		end
	end
end

function Callouts.destroy()
	active = false
	for _, list in live do
		for _, entry in list do
			entry.spot:Destroy()
		end
	end
	live = {}
	cascade = {}
end

return Callouts
