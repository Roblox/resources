-- The rain in the world on this client, around the camera's focus (the field camera's, or the battle camera's on a
-- stage): streaks that fall from above the view and lean with workspace.GlobalWind, splashes where the view meets
-- the ground (with a ripple on water), and mist low over the ground. It is three clear parts under the camera that
-- follow the focus, made at the first shower and out of the world between showers. The streaks, splashes and mist
-- take the scene's light (LightInfluence 1), so the rain is lit as the field is. The streak and mist emitters follow
-- Roblox's weather-island (github.com/Roblox/resources, experiences/weather-island, RainField and MistField),
-- Copyright (c) 2021 Roblox Corporation, under the MIT License.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.GameShared
local Types = require(Shared.Types)
local SharedConstants = require(Shared.Constants)
local RainBallistics = require(Shared.RainBallistics)
local WeatherConfig = require(Shared.WeatherConfig) :: Types.WeatherConfig
local Constants = require(script.Constants)

local DROP = WeatherConfig.drop
local DENSITY = WeatherConfig.density
-- A splash's attachment moves on one step and bursts on the next, and it does not move on the step it bursts, so
-- the burst starts where it belongs whether Emit reads the attachment at once or at the frame's end.
local PHASES = {
	FREE = "free",
	MOVED = "moved",
	BURST = "burst",
}

type Splash = { at: Attachment, drops: ParticleEmitter, ring: ParticleEmitter, water: boolean, phase: string }
type Parts = {
	folder: Folder,
	rain: Part,
	streaks: ParticleEmitter,
	mistBox: Part,
	mist: ParticleEmitter,
	splashes: { Splash },
}

-- The ground's height where it was last measured.
type Ground = { at: Vector3, y: number }

local RainField = {}

local parts: Parts? = nil
local active = false
local lingering = 0
local credit = 0
local ground: Ground? = nil
local random = Random.new()
local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Include

local function key(time: number, value: number): NumberSequenceKeypoint
	return NumberSequenceKeypoint.new(time, value)
end

local function clearPart(name: string, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.one
	part.Parent = parent
	return part
end

local function splashSlot(holder: BasePart): Splash
	local at = Instance.new("Attachment")
	at.Name = "Splash"
	local drops = Instance.new("ParticleEmitter")
	drops.Name = "Drops"
	drops.Texture = Constants.STREAK_TEXTURE
	drops.Color = Constants.WATER_COLOUR
	drops.Size = NumberSequence.new({ key(0, 0.06), key(1, 0.02) })
	drops.Transparency = NumberSequence.new({ key(0, 0.3), key(1, 1) })
	drops.LightInfluence = 1
	drops.EmissionDirection = Enum.NormalId.Top
	drops.Speed = NumberRange.new(3, 6)
	drops.SpreadAngle = Vector2.new(40, 40)
	drops.Acceleration = Vector3.new(0, -60, 0)
	drops.Lifetime = NumberRange.new(0.18, 0.3)
	drops.Enabled = false
	drops.Parent = at
	local ring = Instance.new("ParticleEmitter")
	ring.Name = "Ring"
	ring.Texture = Constants.RING_TEXTURE
	ring.Color = Constants.WATER_COLOUR
	ring.Size = NumberSequence.new({ key(0, 0.08), key(1, 0.45) })
	ring.Transparency = NumberSequence.new({ key(0, 0.35), key(1, 1) })
	ring.LightInfluence = 1
	-- Emitted straight up at a crawl, a VelocityPerpendicular particle lies flat on the water.
	ring.Orientation = Enum.ParticleOrientation.VelocityPerpendicular
	ring.EmissionDirection = Enum.NormalId.Top
	ring.Speed = NumberRange.new(0.01)
	ring.Lifetime = NumberRange.new(0.45, 0.6)
	ring.Enabled = false
	ring.Parent = at
	at.Parent = holder
	return { at = at, drops = drops, ring = ring, water = false, phase = PHASES.FREE }
end

local function make(): Parts
	if parts then
		return parts
	end
	local folder = Instance.new("Folder")
	folder.Name = "Weather"
	local rain = clearPart("Rain", folder)
	local streaks = Instance.new("ParticleEmitter")
	streaks.Name = "Streaks"
	streaks.Texture = Constants.STREAK_TEXTURE
	streaks.Color = Constants.WATER_COLOUR
	streaks.Size = NumberSequence.new(0.12)
	-- Under VelocityParallel a negative squash stretches a streak along its fall.
	streaks.Squash = NumberSequence.new(-3)
	streaks.Transparency = NumberSequence.new({ key(0, 1), key(0.1, 0.5), key(1, 0.5) })
	streaks.Orientation = Enum.ParticleOrientation.VelocityParallel
	streaks.LightInfluence = 1
	streaks.LightEmission = 0.15
	streaks.Shape = Enum.ParticleEmitterShape.Box
	streaks.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	streaks.EmissionDirection = Enum.NormalId.Bottom
	streaks.Speed = NumberRange.new(DROP.speed)
	streaks.SpreadAngle = Vector2.new(3, 3)
	streaks.Acceleration = Vector3.new(0, -DROP.gravity, 0)
	streaks.Drag = DROP.drag
	streaks.WindAffectsDrag = true
	streaks.Lifetime =
		NumberRange.new(RainBallistics.seconds(DROP, Constants.STREAK_HEIGHT_STUDS + Constants.STREAK_BELOW_STUDS, 3))
	streaks.Rate = 0
	streaks.Parent = rain

	local mistBox = clearPart("Mist", folder)
	local mist = Instance.new("ParticleEmitter")
	mist.Name = "Mist"
	mist.Texture = Constants.PUFF_TEXTURE
	mist.Color = Constants.MIST_COLOUR
	mist.Size = NumberSequence.new({ key(0, 1.6), key(1, 3) })
	-- Clear at both ends, so a puff comes and goes instead of popping.
	mist.Transparency = NumberSequence.new({ key(0, 1), key(0.3, 0.9), key(0.7, 0.9), key(1, 1) })
	mist.LightInfluence = 1
	mist.Orientation = Enum.ParticleOrientation.FacingCamera
	mist.Shape = Enum.ParticleEmitterShape.Box
	mist.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	mist.EmissionDirection = Enum.NormalId.Top
	mist.Speed = NumberRange.new(0.2, 0.5)
	mist.Lifetime = NumberRange.new(5, 8)
	mist.Rotation = NumberRange.new(0, 360)
	mist.RotSpeed = NumberRange.new(-8, 8)
	mist.Rate = 0
	mist.Parent = mistBox

	local holder = clearPart("Splashes", folder)
	local slots = {}
	for _ = 1, Constants.SPLASH_POOL_SIZE do
		table.insert(slots, splashSlot(holder))
	end
	local made: Parts =
		{ folder = folder, rain = rain, streaks = streaks, mistBox = mistBox, mist = mist, splashes = slots }
	parts = made
	return made
end

-- The part a ray lands on, if it is ground the rain can splash on.
local function landing(hit: RaycastResult?): BasePart?
	if not hit or hit.Normal.Y < Constants.SPLASH_FACING_UP then
		return nil
	end
	local part = hit.Instance
	if part:IsA("BasePart") and part.Transparency < Constants.CLEAR_TRANSPARENCY then
		return part
	end
	return nil
end

local function isWater(part: BasePart): boolean
	return part.Name == Constants.WATER_PART_NAME or part.MaterialVariant == Constants.WATER_MATERIAL_VARIANT
end

-- The height of the ground under the focus, measured again once the focus has moved 4 studs.
local function groundUnder(focus: Vector3): number
	local known = ground
	if known and Vector2.new(focus.X - known.at.X, focus.Z - known.at.Z).Magnitude < 4 then
		return known.y
	end
	local hit = workspace:Raycast(focus + Vector3.new(0, 3, 0), Vector3.new(0, -40, 0), params)
	local y = if hit and landing(hit) then hit.Position.Y else focus.Y - 2
	ground = { at = focus, y = y }
	return y
end

-- Lays the rain's box over the focus, upwind by the streaks' drift, and the mist's box on the ground under the
-- focus; gives the rain box's area in square studs.
local function place(p: Parts, camera: Camera): number
	local focus = camera.Focus.Position
	local eye = camera.CFrame.Position
	local flat = Vector3.new(focus.X - eye.X, 0, focus.Z - eye.Z)
	local ahead = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)
	local viewport = camera.ViewportSize
	local aspect = if viewport.Y > 0 then viewport.X / viewport.Y else 16 / 9
	local reach = (focus - eye).Magnitude + Constants.BOX_FAR_STUDS
	local width = 2 * (reach * math.tan(math.rad(camera.FieldOfView / 2)) * aspect + Constants.BOX_MARGIN_STUDS)
	local wind = workspace.GlobalWind
	local driftX, driftZ = RainBallistics.drift(DROP, Constants.STREAK_HEIGHT_STUDS, wind.X, wind.Z)
	local centre = focus
		+ ahead * ((Constants.BOX_FAR_STUDS - Constants.BOX_NEAR_STUDS) / 2)
		+ Vector3.new(-driftX, Constants.STREAK_HEIGHT_STUDS, -driftZ)
	p.rain.Size = Vector3.new(width, 1, Constants.BOX_NEAR_STUDS + Constants.BOX_FAR_STUDS)
	p.rain.CFrame = CFrame.lookAt(centre, centre + ahead)
	local floor = Vector3.new(focus.X, groundUnder(focus) + Constants.MIST_LIFT_STUDS, focus.Z)
		+ ahead * ((Constants.MIST_FAR_STUDS - Constants.MIST_NEAR_STUDS) / 2)
	p.mistBox.Size = Vector3.new(width, 1.2, Constants.MIST_NEAR_STUDS + Constants.MIST_FAR_STUDS)
	p.mistBox.CFrame = CFrame.lookAt(floor, floor + ahead)
	return width * (Constants.BOX_NEAR_STUDS + Constants.BOX_FAR_STUDS)
end

-- `full` is the emitter's rate at level 1.
local function rate(emitter: ParticleEmitter, full: number, level: number)
	local wanted = full * math.floor(level / Constants.RATE_STEP + 0.5) * Constants.RATE_STEP
	if math.abs(emitter.Rate - wanted) > 0.01 then
		emitter.Rate = wanted
	end
end

-- Bursts the splashes moved last step, then moves free ones to new points where the view meets the ground, at
-- `level` times DENSITY.splashes a second.
local function splash(p: Parts, camera: Camera, dt: number, level: number)
	for _, slot in p.splashes do
		if slot.phase == PHASES.MOVED then
			slot.drops:Emit(if slot.water then 2 else 3)
			if slot.water then
				slot.ring:Emit(1)
			end
			slot.phase = PHASES.BURST
		elseif slot.phase == PHASES.BURST then
			slot.phase = PHASES.FREE
		end
	end
	credit = math.min(credit + DENSITY.splashes * level * dt, Constants.SPLASH_POOL_SIZE)
	local viewport = camera.ViewportSize
	for _, slot in p.splashes do
		if credit < 1 then
			break
		end
		if slot.phase == PHASES.FREE then
			credit -= 1
			local ray = camera:ViewportPointToRay(random:NextNumber() * viewport.X, random:NextNumber() * viewport.Y)
			local hit = workspace:Raycast(ray.Origin, ray.Direction * Constants.SPLASH_REACH_STUDS, params)
			local part = landing(hit)
			if hit and part then
				slot.at.WorldPosition = hit.Position + Vector3.new(0, 0.05, 0)
				slot.water = isWater(part)
				slot.phase = PHASES.MOVED
			end
		end
	end
end

-- One step of a shower: `rain` and `misty` are its rain and mist levels (WeatherSchedule.levels), `quality` the
-- share of the density drawn.
function RainField.update(dt: number, rain: number, misty: number, quality: number)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local p = make()
	if not active then
		active = true
		lingering += 1
		local areas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
		params.FilterDescendantsInstances = if areas then { areas } else {}
		ground = nil
		p.folder.Parent = camera
	end
	local area = place(p, camera)
	rate(p.streaks, DENSITY.streaks * area / 1000 * quality, rain)
	rate(p.mist, DENSITY.mist * quality, misty)
	local wind = workspace.GlobalWind
	local drift = Vector3.new(wind.X, 0, wind.Z) * Constants.MIST_DRIFT
	if (p.mist.Acceleration - drift).Magnitude > 0.01 then
		p.mist.Acceleration = drift
	end
	splash(p, camera, dt, rain * quality)
end

function RainField.stop()
	local p = parts
	if not (active and p) then
		return
	end
	active = false
	credit = 0
	p.streaks.Rate = 0
	p.mist.Rate = 0
	for _, slot in p.splashes do
		slot.phase = PHASES.FREE
	end
	lingering += 1
	local mine = lingering
	task.delay(Constants.LINGER_SECONDS, function()
		if mine == lingering then
			p.folder.Parent = nil
		end
	end)
end

return RainField
