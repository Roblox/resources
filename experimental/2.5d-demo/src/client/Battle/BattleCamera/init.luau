-- The battle camera: the stage in a wide view held still, and who acts shown by a slight push toward that unit.
--
-- The wide view is home: ViewConfig.battle's angle, lens and distance over the stage's focus, with a slow sway of the
-- yaw, swept in when the battle opens. It never turns, cuts to a unit or follows one. On a turn (a party member's
-- prompt, or a foe's action until its blow) the camera pushes toward that unit along the line from the lens through its
-- middle, so the unit holds its place on the screen and grows by ViewConfig.battle.turnGrow, easing in over easeIn:
-- 1.17, a tenth of the growth of a full close-up (from 0.146 of the view's height to 0.4), and with no turn. With the
-- ring at the unit's feet, its step out of the line, its light and a light dim on the rest (BattleActors), that push is
-- how the turn reads. Once the command is chosen the push eases back to the wide view over easeWide and the action
-- plays there in full (BattleClient): no cut to the target, no tracking of a dash, no punch-in at each hit.
--
-- Impacts move it three ways, all small. Shake follows Squirrel Eiserloh's trauma model (GDC 2016, "Juicing Your
-- Cameras With Math"): a hit adds trauma (0 to 1), the shake is trauma squared, it follows smooth noise in the screen
-- plane and in roll, and trauma falls at a steady rate. A kick pushes the view along the blow and springs back (Jan
-- Willem Nijman, "The Art of Screenshake"). A zoom punch (BattleFeedback's, on a Perfect, a counter or a Break) pushes
-- in along the view for a moment, taken at ViewConfig.battle.punchScale of what it asks. All three are sized for the
-- wide view. The local player's ShakeScale attribute (src/client/Settings: 1, 0.5 or 0) scales all three, and
-- CameraMoves false holds the camera on the wide view (no push, no zoom).
--
-- The party stands clear of the party panel (otherwise the cleric stands wholly under its own row): the camera slides
-- along its right until each party slot's right edge stands left of the panel's clear line (PartyPanel.clearLine), and
-- a push or a zoom punch takes whatever slide more it needs to keep the line (a push toward a foe spreads the party
-- rightward).
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.GameShared
local CameraFrame = require(Shared.CameraFrame)
local SharedConstants = require(Shared.Constants)
local SharedTypes = require(Shared.Types)
local View = require(Shared.ViewConfig) :: SharedTypes.ViewConfig

local BattleActors = require(script.Parent.BattleActors)
local Constants = require(script.Constants)
local Types = require(script.Types)

export type Clear = Types.Clear

-- The mood's depth of field as the battle found it: its InFocusRadius and its FarIntensity.
type MoodBlur = { radius: number, far: number }

local BIND = "BattleCamera"
-- The moment the camera pushes toward: none (the wide view), a unit's turn, or the party's victory.
local LOOKS = { WIDE = "wide", TURN = "turn", VICTORY = "victory" }
-- A frame counts as this long at most.
local MAX_STEP = 0.1
-- The kick's spring is stepped in parts this long at most.
local KICK_STEP = 1 / 240
-- A critically damped spring is within 5 percent of its goal after SETTLE / omega seconds: so an ease of 0.45 s is
-- omega 10.5.
local SETTLE = 4.74

local BattleCamera = {}

local battle = View.battle
local active = false
local base: Vector3 = Vector3.zero
local started = 0
-- What the camera pushes toward: the moment's name ("wide", "turn" or "victory") and the units whose middle it pushes
-- toward (none in the wide view).
local look = LOOKS.WIDE
local keys: { string } = {}
-- The push of the moment: the camera's offset from the wide view (studs), and its rate (a spring).
local push = Vector3.zero
local pushRate = Vector3.zero
local trauma = 0
local kickAt = Vector3.zero
local kickVelocity = Vector3.zero
local zoomStart = 0
local zoomStuds = 0
local zoomLength = 0
local clear: Types.Clear? = nil
-- How far the camera stands slid along its right now (studs), easing toward clearShift's.
local clearNow = 0
-- The mood's depth of field, put back when the battle ends.
local moodBlur: MoodBlur? = nil
-- Whether the push has arrived (false from a new push until a frame finds it there).
local settled = true

local function depthOfField(): DepthOfFieldEffect?
	return Lighting:FindFirstChild(SharedConstants.LOOK_DEPTH_OF_FIELD_NAME) :: DepthOfFieldEffect?
end

local function scale(): number
	local value = Players.LocalPlayer:GetAttribute(SharedConstants.SHAKE_SCALE_ATTRIBUTE)
	return if typeof(value) == "number" then math.clamp(value, 0, 1) else 1
end

local function moves(): boolean
	return Players.LocalPlayer:GetAttribute(SharedConstants.CAMERA_MOVES_ATTRIBUTE) ~= false
end

-- One step of a critically damped spring toward `goal` at `omega`, exact for a goal that holds still over the step:
-- the new value and rate.
local function spring(value: Vector3, rate: Vector3, goal: Vector3, omega: number, dt: number): (Vector3, Vector3)
	local fall = math.exp(-omega * dt)
	local off = value - goal
	local carry = (rate + off * omega) * dt
	return goal + (off + carry) * fall, (rate - carry * omega) * fall
end

-- The zoom punch's studs at `now` (as sized for the wide view): in fast over its first 15 percent, out slowly.
local function zoomed(now: number): number
	if zoomStuds <= 0 or zoomLength <= 0 then
		return 0
	end
	local t = (now - zoomStart) / zoomLength
	local rise = Constants.ZOOM_IN_SHARE
	return if t < rise then zoomStuds * t / rise elseif t < 1 then zoomStuds * (1 - (t - rise) / (1 - rise)) ^ 2 else 0
end

-- Adds trauma: about 0.2 for a light hit, 0.4 for a heavy one, 0.6 to 1 for a Perfect or a Break.
function BattleCamera.trauma(amount: number)
	trauma = math.clamp(trauma + amount * scale(), 0, 1)
end

-- Kicks the view `studs` along `direction` (the way the blow travels); it springs back within about 0.3 s.
function BattleCamera.kick(direction: Vector3, studs: number)
	if direction.Magnitude > 0 then
		local omega = math.sqrt(Constants.KICK_STIFFNESS)
		-- At this damping a spring that starts at rest peaks at about half of v / omega.
		kickVelocity += direction.Unit * studs * omega * 2 * scale()
	end
end

-- Pushes the camera `studs` nearer along the view for `length` seconds (sized for the wide view), taken at
-- ViewConfig.battle.punchScale: in fast, out slowly. A weaker punch than the one under way leaves it be, so a hit's
-- punch never cuts a Perfect's short.
function BattleCamera.zoom(studs: number, length: number)
	local studsNow = if moves() then studs * battle.punchScale * scale() else 0
	local now = os.clock()
	if studsNow >= zoomed(now) then
		zoomStart = now
		zoomStuds = studsNow
		zoomLength = length
	end
end

-- Pushes toward the middle of `units` (none: back to the wide view), named `name`. The same push again changes
-- nothing.
local function toward(name: string, units: { string })
	if name == look and table.concat(units, ",") == table.concat(keys, ",") then
		return
	end
	look = name
	keys = units
	settled = false
end

-- The wide view: the whole stage, as between turns and through every action.
function BattleCamera.wide()
	toward(LOOKS.WIDE, {})
end

-- A turn: a party member's while it chooses (it steps out of the line: BattleActors.forward), or a foe's before its
-- blow; the slight push toward that unit.
function BattleCamera.turn(key: string)
	toward(LOOKS.TURN, { key })
end

-- The party that stands, for its victory poses: the same slight push toward its middle.
function BattleCamera.victory(units: { string })
	toward(LOOKS.VICTORY, table.clone(units))
end

-- Whether the push has arrived, or the camera holds none of its own.
function BattleCamera.settled(): boolean
	return settled or not active or not moves()
end

-- Yields until the push has arrived, `most` seconds at most: the command menu waits for the turn's push: the camera
-- comes onto the member first and the commands rise after (with the menu raised at once, a third of the turns open it
-- before the member has stepped out).
function BattleCamera.waitSettled(most: number)
	local began = os.clock()
	repeat
		task.wait()
	until BattleCamera.settled() or os.clock() - began >= most
end

-- Where a point shows in the view `frame` (its lens from `view`): its x and y in viewport pixels and the pixels a stud
-- at its depth; nil behind the camera.
local function onScreen(
	view: SharedTypes.CameraView,
	frame: CFrame,
	viewport: Vector2,
	point: Vector3
): (number?, number?, number?)
	local p = frame:PointToObjectSpace(point)
	if p.Z > -1 then
		return nil, nil, nil
	end
	local perStud = viewport.Y / (2 * CameraFrame.halfHeight(view, -p.Z))
	return viewport.X / 2 + p.X * perStud, viewport.Y / 2 - p.Y * perStud, perStud
end

-- How far the camera slides along the right of the view `frame` (studs) so that each party slot's right edge stands
-- left of the clear line, counting only members whose heads stand higher than the line's lowest y; 0 when none reaches
-- past it or there is no line.
local function clearShift(view: SharedTypes.CameraView, frame: CFrame, viewport: Vector2): number
	local keep = clear
	if not keep or viewport.Y <= 0 then
		return 0
	end
	local limit, bottom = keep.line()
	if not (limit and bottom) then
		return 0
	end
	local shift = 0
	for _, home in keep.homes do
		local edge = home + frame.RightVector * Constants.MEMBER_HALF_WIDTH_STUDS
		local head = edge + Vector3.new(0, Constants.MEMBER_HEIGHT_STUDS, 0)
		local _, top = onScreen(view, frame, viewport, head)
		if top and top < bottom then
			for _, point in { edge, head } do
				local x, _, perStud = onScreen(view, frame, viewport, point)
				if x and perStud then
					shift = math.max(shift, (x - limit) / perStud)
				end
			end
		end
	end
	return shift
end

-- The middle of the push's units (their anchors, about their middles); nil in the wide view or when they are gone.
local function middle(): Vector3?
	local sum = Vector3.zero
	local count = 0
	for _, key in keys do
		local anchor = BattleActors.anchor(key)
		if anchor then
			sum += anchor.Position
			count += 1
		end
	end
	return if count > 0 then sum / count else nil
end

-- Starts the battle's camera over the stage's focus; `keep` holds the party clear of the party panel.
function BattleCamera.begin(focus: Vector3, keep: Types.Clear?)
	base = focus
	started = os.clock()
	look = LOOKS.WIDE
	keys = {}
	settled = true
	push = Vector3.zero
	pushRate = Vector3.zero
	trauma = 0
	kickAt = Vector3.zero
	kickVelocity = Vector3.zero
	zoomStuds = 0
	clear = keep
	clearNow = 0
	if active then
		return
	end
	active = true
	local view = table.clone(battle)
	local dof = depthOfField()
	if dof then
		moodBlur = { radius = dof.InFocusRadius, far = dof.FarIntensity }
		dof.InFocusRadius = battle.focusRadius
		dof.FarIntensity = battle.farBlur
	end
	RunService:BindToRenderStep(BIND, Enum.RenderPriority.Camera.Value + 2, function(dt: number)
		local camera = workspace.CurrentCamera
		local viewport = camera.ViewportSize
		local now = os.clock()
		local step = math.min(dt, MAX_STEP)
		-- The wide view, swept in at the start, with its slow sway.
		local intro = math.clamp((now - started) / Constants.INTRO_SECONDS, 0, 1)
		local ease = 1 - (1 - intro) ^ 3
		view.yaw = battle.yaw + battle.swayYaw * math.sin(2 * math.pi * now / battle.swayPeriod)
		view.pitch = battle.pitch
		view.distance = battle.distance + Constants.INTRO_BACK_STUDS * (1 - ease)
		local aim = base + Vector3.new(0, battle.lookHeight - Constants.LOOK_HEIGHT_BASE_STUDS, 0)
		-- The party clear of its panel, measured on the wide view, so that a push or a punch does not swing it
		-- sideways.
		local frame = CameraFrame.frame(view, aim)
		local slide = clearShift(view, frame, viewport)
		clearNow += (slide - clearNow) * (1 - math.exp(-battle.punchRate * step))
		frame += frame.RightVector * clearNow
		-- The push: along the line from the lens through the units' middle, so they hold their place on the screen and
		-- grow by turnGrow (their depth falls to 1 / turnGrow of what it was); none in the wide view.
		local point = if moves() then middle() else nil
		local goal = if point then (point - frame.Position) * (1 - 1 / battle.turnGrow) else Vector3.zero
		local omega = SETTLE / (if point then battle.easeIn else battle.easeWide)
		push, pushRate = spring(push, pushRate, goal, omega, step)
		settled = (goal - push).Magnitude <= math.max(Constants.SETTLED_SHARE * goal.Magnitude, Constants.SETTLED_STUDS)
		frame += push
		-- The zoom punch, along the view; then whatever slide more the push and the punch need to keep the line (round
		-- 4: the cleric's hem under the panel in 4 of 129 frames, all on a punch).
		local punch = zoomed(now)
		if punch > 0 then
			frame += frame.LookVector * punch
		end
		local more = clearShift(view, frame, viewport)
		if more > 0 then
			frame += frame.RightVector * more
		end
		-- The kick's spring, stepped in small parts so a long frame cannot make it ring.
		local left = step
		while left > 0 do
			local h = math.min(left, KICK_STEP)
			local omegaKick = math.sqrt(Constants.KICK_STIFFNESS)
			local pull = -Constants.KICK_STIFFNESS * kickAt - 2 * Constants.KICK_DAMPING * omegaKick * kickVelocity
			kickVelocity += pull * h
			kickAt += kickVelocity * h
			left -= h
		end
		local shake = trauma * trauma
		if shake > 0 then
			local t = now * Constants.SHAKE_FREQUENCY
			-- math.noise gives about -0.5 to 0.5, so twice it spans the full size.
			frame *= CFrame.new(
				2 * Constants.SHAKE_MAX_OFFSET_STUDS * shake * math.noise(t, 1.7),
				2 * Constants.SHAKE_MAX_OFFSET_STUDS * shake * math.noise(t, 5.3),
				0
			) * CFrame.Angles(0, 0, 2 * Constants.SHAKE_MAX_ROLL * shake * math.noise(t, 9.1))
		end
		trauma = math.max(0, trauma - Constants.TRAUMA_DECAY * dt)
		frame += kickAt
		camera.CameraType = Enum.CameraType.Scriptable
		CameraFrame.lens(view, camera)
		camera.CFrame = frame
		camera.Focus = CFrame.new(aim)
		-- The stage's plane stays in focus through a push.
		local blur = depthOfField()
		if blur then
			blur.FocusDistance = math.max(1, (aim - frame.Position):Dot(frame.LookVector))
			blur.InFocusRadius = battle.focusRadius
		end
	end)
end

function BattleCamera.finish()
	if active then
		RunService:UnbindFromRenderStep(BIND)
		active = false
	end
	local dof = depthOfField()
	if dof and moodBlur then
		dof.InFocusRadius = moodBlur.radius
		dof.FarIntensity = moodBlur.far
	end
	moodBlur = nil
	clear = nil
	clearNow = 0
	look = LOOKS.WIDE
	keys = {}
	settled = true
	push = Vector3.zero
	pushRate = Vector3.zero
end

return BattleCamera
