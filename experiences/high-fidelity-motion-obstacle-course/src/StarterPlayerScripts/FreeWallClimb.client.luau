--[[
	FreeWallClimb
	Any part tagged "FreeClimb" (the ClimbingWall) can be climbed freely, in any direction:
	  * walk into the wall to grab it
	  * W / S climb up / down, A / D go sideways (diagonals work too), always relative to the screen
	  * jump to push off the wall
	  * climbing sideways carries you around the corners onto the neighbouring wall (e.g. all six faces of the RockClimbingTower)
	  * climbing past the top hops the avatar up onto the top edge; walking down to the floor lets go
	Speed, grab distance, etc. can be changed with the constants below.
]]
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")

local player = Players.LocalPlayer

local TAG = "FreeClimb"
local CLIMB_SPEED = 14 -- studs/s along the wall
local GRAB_DISTANCE = 2.8 -- how close to the wall you must be, walking into it, to grab on
local SURFACE_OFFSET = 1.35 -- distance from the avatar's centre to the wall surface while climbing
local PUSH_OFF_SPEED = 36 -- jumping off the wall: speed away from it
local PUSH_OFF_UP = 34 -- ... and upwards
local MANTLE_UP, MANTLE_FORWARD = 44, 8.5 -- hop over the top edge (lands about the middle of a thick wall top)
local MANTLE_HOP_SECONDS = 0.5 -- the push is kept this long
local MANTLE_REGRAB_COOLDOWN = 1.5 -- after hopping over the top, the wall can't be grabbed again for this long
local REGRAB_COOLDOWN = 0.6 -- seconds before the wall can be grabbed again after letting go
local CLIMB_ANIMATION = { R15 = "rbxassetid://507765644", R6 = "rbxassetid://180436334" } -- Roblox's default climb animations

local climbParams = RaycastParams.new()
climbParams.FilterType = Enum.RaycastFilterType.Include
local function refreshClimbables()
	climbParams.FilterDescendantsInstances = CollectionService:GetTagged(TAG)
end
refreshClimbables()
CollectionService:GetInstanceAddedSignal(TAG):Connect(refreshClimbables)
CollectionService:GetInstanceRemovedSignal(TAG):Connect(refreshClimbables)

local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude

local state = nil -- { char, hrp, hum, normal, vel, attachment, force, align, track }
local noGrabUntil = 0

local function flat(v)
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 1e-3 then f.Unit else Vector3.zero
end

local function stopClimb(hopVelocity, hopSeconds, regrabCooldown)
	local s = state
	state = nil
	if not s then
		return
	end
	for _, inst in ipairs({ s.force, s.align, s.attachment }) do
		if inst then
			inst:Destroy()
		end
	end
	if s.track then
		s.track:Stop(0.15)
		s.track:Destroy()
	end
	noGrabUntil = os.clock() + (regrabCooldown or REGRAB_COOLDOWN)
	if s.hum.Parent then
		s.hum.AutoRotate = true
		if s.hum.Health > 0 and not s.hum.PlatformStand then
			s.hum:ChangeState(Enum.HumanoidStateType.Freefall)
		end
	end
	if hopVelocity and s.hrp.Parent then
		-- the belt script's air control would flatten a horizontal push, so tell it to leave the avatar alone briefly
		s.char:SetAttribute("FreeClimbHopUntil", os.clock() + (hopSeconds or 0.5))
		s.hrp.AssemblyLinearVelocity = hopVelocity
	end
end

local function startClimb(char, hrp, hum, hit)
	local normal = flat(hit.Normal)
	local attachment = Instance.new("Attachment")
	attachment.Name = "FreeClimbAttachment"
	attachment.Parent = hrp

	-- cancel gravity, so the avatar hangs on the wall
	local force = Instance.new("VectorForce")
	force.Name = "FreeClimbHold"
	force.Attachment0 = attachment
	force.RelativeTo = Enum.ActuatorRelativeTo.World
	force.ApplyAtCenterOfMass = true
	force.Force = Vector3.new(0, hrp.AssemblyMass * workspace.Gravity, 0)
	force.Parent = hrp

	-- face the wall
	local align = Instance.new("AlignOrientation")
	align.Name = "FreeClimbFacing"
	align.Mode = Enum.OrientationAlignmentMode.OneAttachment
	align.Attachment0 = attachment
	align.RigidityEnabled = true
	align.CFrame = CFrame.lookAt(Vector3.zero, -normal)
	align.Parent = hrp

	hum.AutoRotate = false
	hum:ChangeState(Enum.HumanoidStateType.Physics) -- no walking / balancing while we drive the avatar

	local track
	local animator = hum:FindFirstChildOfClass("Animator")
	if animator then
		local anim = Instance.new("Animation")
		anim.AnimationId = CLIMB_ANIMATION[hum.RigType.Name] or CLIMB_ANIMATION.R15
		local ok, loaded = pcall(function()
			return animator:LoadAnimation(anim)
		end)
		if ok and loaded then
			track = loaded
			track.Priority = Enum.AnimationPriority.Action4
			track.Looped = true
			track:Play(0.15)
			track:AdjustSpeed(0)
		end
	end

	state = {
		char = char,
		hrp = hrp,
		hum = hum,
		normal = normal,
		vel = Vector3.zero,
		attachment = attachment,
		force = force,
		align = align,
		track = track,
	}
end

local function wallAt(origin, normal, length)
	return workspace:Raycast(origin, -normal * (length or 4), climbParams)
end

local function rotateY(v, degrees)
	local r = math.rad(degrees)
	local c, s = math.cos(r), math.sin(r)
	return Vector3.new(v.X * c + v.Z * s, 0, -v.X * s + v.Z * c)
end

-- Convex corner: when the wall we are on ends, look for the neighbouring wall that turns away by 60 degrees (hexagonal
-- towers) or 90 degrees (boxes) in either direction, so the avatar can keep climbing sideways around the corner.
-- 'travel' is the direction we are moving along the wall. The probe rays start a little ahead of us (and a little into the
-- wall), because right at the corner the neighbouring wall's end is still a stud or two out of reach of a straight ray.
local WRAP_ANGLES = { 60, -60, 90, -90 }
local function wrapAround(origin, normal, travel)
	if not travel or travel.Magnitude < 0.1 then
		return nil
	end
	local ahead = travel.Unit
	for _, deg in ipairs(WRAP_ANGLES) do
		local n2 = rotateY(normal, deg)
		if n2:Dot(ahead) > 0.2 then -- only walls that turn the way we are moving
			for _, probe in ipairs({ origin + ahead * 3, origin + ahead * 3 - normal * 3, origin }) do
				local hit = workspace:Raycast(probe, -n2 * 6, climbParams)
				if hit and math.abs(hit.Normal.Y) < 0.3 and flat(hit.Normal):Dot(n2) > 0.95 then
					return hit
				end
			end
		end
	end
	return nil
end

RunService.Stepped:Connect(function(_, dt)
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if state and (state.char ~= char or not hrp or not hum or hum.Health <= 0 or hum.PlatformStand) then
		stopClimb() -- died, respawned, or got knocked down
		return
	end
	if not hrp or not hum or hum.Health <= 0 then
		return
	end

	------------------------------------------------------------------ grabbing the wall
	if not state then
		if os.clock() < noGrabUntil or hum.PlatformStand then
			return
		end
		local move = hum.MoveDirection
		if move.Magnitude < 0.1 then
			return
		end
		local dir = flat(move)
		-- pressing 'back' (toward the camera) never grabs: it would just be 'climb down' and drop you again
		local camForward = flat(workspace.CurrentCamera.CFrame.LookVector)
		if move:Dot(camForward) < -0.3 * move.Magnitude then
			return
		end
		local hit = workspace:Raycast(hrp.Position, dir * GRAB_DISTANCE, climbParams)
		if hit and math.abs(hit.Normal.Y) < 0.3 and dir:Dot(-hit.Normal) > 0.5 then
			startClimb(char, hrp, hum, hit)
		end
		return
	end

	------------------------------------------------------------------ climbing
	local s = state
	if hum.Jump then -- jump pressed (JumpRequest below covers keyboards; this covers touch buttons and scripts)
		hum.Jump = false
		stopClimb(s.normal * PUSH_OFF_SPEED + Vector3.new(0, PUSH_OFF_UP, 0), 0.5)
		return
	end
	local hit = wallAt(hrp.Position, s.normal, 4)
	local up = Vector3.yAxis

	-- screen-relative input: W / S = up / down the wall, A / D = along the wall toward screen right / left
	local move = hum.MoveDirection
	local cam = workspace.CurrentCamera
	local camForward = flat(cam.CFrame.LookVector)
	local camRight = flat(cam.CFrame.RightVector)
	local wallRight = (-s.normal):Cross(up)
	local side = camRight:Dot(wallRight)
	side = if math.abs(side) < 0.05 then 1 else math.sign(side)
	local vertical = move:Dot(camForward)
	local along = move:Dot(camRight) * side
	local target = up * vertical * CLIMB_SPEED + wallRight * along * CLIMB_SPEED
	if target.Magnitude > CLIMB_SPEED then
		target = target.Unit * CLIMB_SPEED
	end

	if not hit then
		-- went past a corner: continue on the neighbouring wall
		local sideMove = s.vel:Dot(wallRight) + target:Dot(wallRight)
		hit = wrapAround(hrp.Position, s.normal, wallRight * sideMove)
	end
	if not hit then
		-- the wall is gone (top edge or the side of the wall)
		if target.Y > 1 then
			stopClimb(
				-s.normal * MANTLE_FORWARD + Vector3.new(0, MANTLE_UP, 0),
				MANTLE_HOP_SECONDS,
				MANTLE_REGRAB_COOLDOWN
			)
		else
			stopClimb()
		end
		return
	end
	s.normal = flat(hit.Normal)
	s.align.CFrame = CFrame.lookAt(Vector3.zero, -s.normal)

	-- top edge: the head has cleared the wall while still climbing up -> hop over onto the top
	if target.Y > 1 and not wallAt(hrp.Position + Vector3.new(0, 2.6, 0), s.normal, 4) then
		stopClimb(-s.normal * MANTLE_FORWARD + Vector3.new(0, MANTLE_UP, 0), MANTLE_HOP_SECONDS, MANTLE_REGRAB_COOLDOWN)
		return
	end

	-- side edges: don't slide off the end of the wall
	local alongAmount = target:Dot(wallRight)
	if math.abs(alongAmount) > 0.5 then
		local probe = hrp.Position + wallRight * math.sign(alongAmount) * 1.6
		if not wallAt(probe, s.normal, 4) and not wrapAround(hrp.Position, s.normal, wallRight * alongAmount) then
			target -= wallRight * alongAmount
		end
	end

	-- bottom: reached the floor going down -> let go and stand
	if target.Y < -1 then
		groundParams.FilterDescendantsInstances = { char }
		if workspace:Raycast(hrp.Position, Vector3.new(0, -3.6, 0), groundParams) then
			stopClimb()
			hum:ChangeState(Enum.HumanoidStateType.Landed)
			return
		end
	end

	s.vel = s.vel:Lerp(target, math.min(1, dt * 12))
	-- hold the avatar at a fixed distance from the wall surface
	local distance = (hrp.Position - hit.Position):Dot(s.normal)
	local correction = s.normal * math.clamp((SURFACE_OFFSET - distance) * 12, -10, 10)
	hrp.AssemblyLinearVelocity = s.vel + correction

	if s.track then
		s.track:AdjustSpeed(if s.vel.Magnitude < 0.5 then 0 else math.clamp(s.vel.Magnitude / CLIMB_SPEED, 0.3, 1.4))
	end
end)

-- jump = push off the wall
UserInputService.JumpRequest:Connect(function()
	if not state then
		return
	end
	local n = state.normal
	stopClimb(n * PUSH_OFF_SPEED + Vector3.new(0, PUSH_OFF_UP, 0), 0.5)
end)
