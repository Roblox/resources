-- The timing bar, a dodge-and-parry timing bar, for both sides of a battle: a horizontal track at the bottom of the
-- screen with a zone at its middle, and one vertical line for each hit time of an action, which sweeps the track end to
-- end in SWEEP_SECONDS and crosses the zone's middle at its hit's time. The gold inner zone is the hit's parry window
-- (a foe's attack) or Perfect window (the hero's beat); the wider zone around it is the dodge or Good window. A press
-- stops the line where it stands, coloured by the same judge the server uses (Timing.luau). A line runs toward the side
-- that takes the blow: left to right on a foe's attack, right to left on the hero's.
--
-- A feint's line (a skill's `cues.bait`) reaches HOLD_GAP units short of the zone at the bait's time and
-- shivers there, then moves on in time for the real hit: a press during the shiver lands outside the zone and
-- spends the hit, as the judge rules. The bar is laid out in UiKit's units (its sizes are
-- UiKit.TIMING), so the track keeps its share of any screen. It is of the HUD's gilded family:
-- the panel is UiKit.panel (the gold rule and rivets), the gold zone a gold gradient under a light top edge, the wider
-- zones the party's blue, and each line cream in an ink edge.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.GameShared
local BattleConstants = require(Shared.Battle.Constants)
local BattleTypes = require(Shared.Battle.Types)
local Timing = require(Shared.Battle.Timing)
local ClientConstants = require(script.Parent.Constants)
local UiKit = require(script.Parent.UiKit)
local UiKitTypes = require(script.Parent.UiKit.Types)
local Constants = require(script.Constants)
local Types = require(script.Types)

export type Hit = Types.Hit

type Line = {
	at: number,
	inner: number,
	outer: number,
	bait: number?,
	open: number,
	close: number,
	frame: Frame,
	grade: BattleTypes.Judgement?,
	stoppedAt: number?,
	x: number,
}

local INPUT_MODES = BattleConstants.INPUT_MODES
local JUDGEMENTS = BattleConstants.JUDGEMENTS
local PRESSES = BattleConstants.PRESSES

local T = UiKit.TIMING
local TRACK = T.TRACK
-- The zones of the bar and the flash inside each, which a press finds by name.
local INNER_ZONE_NAME = "Inner"
local OUTER_ZONE_NAME = "Outer"
local FLASH_NAME = "Flash"

local TimingBar = {}

local gui: ScreenGui? = nil
local root: Frame? = nil
local bar: ImageLabel? = nil
local connection: RBXScriptConnection? = nil
local lines: { Line } = {}
local kind = INPUT_MODES.BEAT
local direction = 1
local clock: Types.Clock = os.clock

-- An instance of `class` with the properties `props`, parented last. The caller names the class it asked for.
local function make(class: string, props: UiKitTypes.Properties): Instance
	local instance = Instance.new(class)
	for key, value in props do
		if key ~= "Parent" then
			-- A property set by its name has no type.
			(instance :: any)[key] = value
		end
	end
	instance.Parent = props.Parent
	return instance
end

-- The time along the track that a line shows at clock time t, and whether it waits: the clock itself,
-- except for a feint's line, which runs ahead to the hold point by the bait's time, waits there, and then
-- runs on the clock.
local function trackTime(line: Line, t: number): (number, boolean)
	local bait = line.bait
	if not bait then
		return t, false
	end
	local hold = line.at - (line.outer + T.HOLD_GAP / Constants.LINE_SPEED)
	if t >= hold then
		return t, false
	elseif t >= bait then
		return hold, true
	end
	return t + (hold - bait), false
end

-- The bar's layer: its ScreenGui's scaled frame.
local function mount(): Frame
	if gui and root then
		return root
	end
	local made = make("ScreenGui", {
		Name = ClientConstants.TIMING_SCREEN_NAME,
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 21,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	}) :: ScreenGui
	connection = RunService.RenderStepped:Connect(function()
		local now = clock()
		for i = #lines, 1, -1 do
			local line = lines[i]
			if line.grade then
				local since = now - (line.stoppedAt or now)
				if since > Constants.FADE_SECONDS + 0.3 then
					line.frame:Destroy()
					table.remove(lines, i)
				end
			else
				local shown, waiting = trackTime(line, now)
				local x = direction * Constants.LINE_SPEED * (shown - line.at)
				if waiting then
					x += math.noise(now * 40, i + 0.37) * T.SHIVER
				end
				line.x = x
				line.frame.Position = UDim2.new(0.5, x, 0.5, 0)
				line.frame.Visible = math.abs(x) <= TRACK / 2
				-- Past its window unpressed: the line dims and runs on to the end.
				if now > line.close then
					line.frame.BackgroundTransparency = 0.55
				end
				if direction * x > TRACK / 2 and now > line.close then
					line.frame:Destroy()
					table.remove(lines, i)
				end
			end
		end
	end)
	gui = made
	local scaled = UiKit.scaled(made)
	root = scaled
	return scaled
end

local function clearBar()
	for _, line in lines do
		line.frame:Destroy()
	end
	lines = {}
	if bar then
		bar:Destroy()
		bar = nil
	end
end

-- Shows the bar for one action. `mode` is "defend" (a foe's attack: parry and dodge) or "beat" (the hero's
-- hits); `dir` is 1 when the lines run left to right; `hits` hold each hit time once, on the clock `now`
-- (the battle's server clock), with its inner and outer half windows and a feint's bait time; `from` is the
-- action's start on that clock, before which no press counts.
function TimingBar.show(mode: string, dir: number, hits: { Hit }, now: Types.Clock, from: number)
	local parent = mount()
	clearBar()
	kind = mode
	direction = dir
	clock = now
	-- The gilded panel, as every HUD piece's.
	local made = UiKit.panel(
		parent,
		UDim2.fromOffset(T.PANEL_W, T.PANEL_H),
		UDim2.new(0.5, 0, 1, -T.BOTTOM),
		Vector2.new(0.5, 1)
	)
	made.Name = "Bar"
	make("Frame", {
		Name = "Track",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(TRACK, T.RULE),
		BackgroundColor3 = UiKit.GOLD,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		ZIndex = UiKit.Z.ui,
		Parent = made,
	})
	for _, side in { -1, 1 } do
		make("Frame", {
			Name = "End",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, side * TRACK / 2, 0.5, 0),
			Size = UDim2.fromOffset(T.RULE, T.TICK),
			BackgroundColor3 = UiKit.GOLD,
			BackgroundTransparency = 0.2,
			BorderSizePixel = 0,
			ZIndex = UiKit.Z.ui,
			Parent = made,
		})
	end
	-- The zones, from the first hit's windows (one action's hits share them).
	local first = hits[1]
	if first then
		-- The wider zone (the dodge, or a beat's Good) in the party's blue, darker at its foot.
		local outer = make("Frame", {
			Name = OUTER_ZONE_NAME,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(2 * first.outer * Constants.LINE_SPEED, T.ZONE),
			BackgroundColor3 = Constants.OUTER_ZONE_COLOUR,
			BackgroundTransparency = Constants.OUTER_ZONE_TRANSPARENCY,
			BorderSizePixel = 0,
			ZIndex = UiKit.Z.ui,
			Parent = made,
		})
		make("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(150, 150, 170)),
			Parent = outer,
		})
		make("UIStroke", { Color = Constants.LINE_EDGE_COLOUR, Thickness = 1, Transparency = 0.2, Parent = outer })
		make("Frame", {
			Name = FLASH_NAME,
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = UiKit.Z.ui,
			Parent = outer,
		})
		-- The gold zone (the parry, or a beat's Perfect): a gold gradient under a light top edge, in an ink edge.
		local inner = make("Frame", {
			Name = INNER_ZONE_NAME,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(2 * first.inner * Constants.LINE_SPEED, T.ZONE),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 0,
			BorderSizePixel = 0,
			ZIndex = UiKit.Z.ui,
			Parent = made,
		})
		make("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new(Constants.ZONE_TOP_COLOUR, Constants.ZONE_BOTTOM_COLOUR),
			Parent = inner,
		})
		make("UIStroke", { Color = Constants.LINE_EDGE_COLOUR, Thickness = 1, Parent = inner })
		make("Frame", {
			Name = FLASH_NAME,
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = UiKit.Z.ui,
			Parent = inner,
		})
		make("Frame", {
			Name = "Edge",
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = Constants.ZONE_EDGE_COLOUR,
			BorderSizePixel = 0,
			ZIndex = UiKit.Z.ui,
			Parent = inner,
		})
	end
	bar = made
	-- Each line owns the presses from the close of the line before it to the close of its own window, as
	-- Timing.judge gives each hit time its range.
	local open = from
	for _, hit in hits do
		local frame = make("Frame", {
			Name = "Line",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, -direction * TRACK, 0.5, 0),
			Size = UDim2.fromOffset(T.LINE_W, T.LINE_H),
			BackgroundColor3 = Constants.LINE_COLOUR,
			BackgroundTransparency = 0,
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = UiKit.Z.ui + 1,
			Parent = made,
		}) :: Frame
		make("UIStroke", { Color = Constants.LINE_EDGE_COLOUR, Thickness = 1, Parent = frame })
		local close = hit.at + hit.outer
		table.insert(lines, {
			at = hit.at,
			inner = hit.inner,
			outer = hit.outer,
			bait = hit.bait,
			open = open,
			close = close,
			frame = frame,
			x = -direction * TRACK,
		})
		open = close
	end
end

-- A press at clock time `at`, of `pressKind` ("attack", "parry" or "dodge"). It stops the line that owns the
-- press and returns that line's grade, or nil when the press counts for no line (outside every range, the
-- wrong kind for the bar, or a line already decided: a later press in a range does nothing).
function TimingBar.press(at: number, pressKind: BattleTypes.PressKind): BattleTypes.Judgement?
	if not bar then
		return nil
	end
	local counts = if kind == INPUT_MODES.DEFEND
		then pressKind == PRESSES.PARRY or pressKind == PRESSES.DODGE
		else pressKind == PRESSES.ATTACK
	if not counts then
		return nil
	end
	for i, line in lines do
		local owns = if i == 1 then at >= line.open else at > line.open
		if owns and at <= line.close then
			if line.grade then
				return nil
			end
			local offset = at - line.at
			local grade = if kind == INPUT_MODES.DEFEND
				then Timing.defend(pressKind, offset, { parry = line.inner, dodge = line.outer })
				else Timing.beat(offset, { perfect = line.inner, good = line.outer })
			line.grade = grade
			line.stoppedAt = clock()
			line.frame.BackgroundColor3 = Constants.GRADE_COLOURS[grade] or Constants.GRADE_COLOURS[JUDGEMENTS.MISS]
			line.frame.Size = UDim2.fromOffset(T.PRESSED_W, T.PRESSED_H)
			TweenService:Create(line.frame, TweenInfo.new(0.16, Enum.EasingStyle.Quad), {
				Size = UDim2.fromOffset(T.LINE_W, T.LINE_H),
			}):Play()
			task.delay(0.3, function()
				if line.frame.Parent then
					local fade = TweenInfo.new(Constants.FADE_SECONDS)
					TweenService:Create(line.frame, fade, { BackgroundTransparency = 1 }):Play()
				end
			end)
			-- The zone that took the press lights up white and eases back.
			local inner = grade == JUDGEMENTS.PERFECT or grade == JUDGEMENTS.PARRY
			local zone = bar:FindFirstChild(if inner then INNER_ZONE_NAME else OUTER_ZONE_NAME)
			local flash = zone and zone:FindFirstChild(FLASH_NAME)
			if flash and flash:IsA("Frame") and grade ~= JUDGEMENTS.MISS then
				flash.BackgroundTransparency = 0.35
				TweenService:Create(flash, TweenInfo.new(0.3), { BackgroundTransparency = 1 }):Play()
			end
			return grade
		end
	end
	return nil
end

-- Fades the bar out once the action ends; its lines go with it.
function TimingBar.hide()
	local fading = bar
	if not fading then
		return
	end
	bar = nil
	local old = lines
	lines = {}
	for _, item in fading:GetDescendants() do
		if item:IsA("Frame") then
			TweenService:Create(item, TweenInfo.new(0.25), { BackgroundTransparency = 1 }):Play()
		elseif item:IsA("UIStroke") then
			TweenService:Create(item, TweenInfo.new(0.25), { Transparency = 1 }):Play()
		end
	end
	TweenService:Create(fading, TweenInfo.new(0.25), { ImageTransparency = 1 }):Play()
	task.delay(0.3, function()
		fading:Destroy()
		for _, line in old do
			line.frame:Destroy()
		end
	end)
end

function TimingBar.clear()
	clearBar()
	if connection then
		connection:Disconnect()
		connection = nil
	end
	if gui then
		gui:Destroy()
		gui = nil
		root = nil
	end
end

return TimingBar
