--!strict
-- Jumps hang in the air and spin: after a jump an upward force cancels HANG of gravity until the
-- skater lands, and their style's jumping pirouette plays, timed so its landing meets the ice.
-- Nothing changes while the overhead map is open.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local SkatingStyles = require(ReplicatedStorage:WaitForChild("SkatingStyles"))

local HANG = 0.25 -- fraction of gravity cancelled while airborne after a jump
-- Where each jump pirouette's landing is keyed: LAND_FRAME in blender/jump_pirouettes.py, at 30 fps
local LAND_TIME = 22 / 30
local EARLY_LANDING = 0.1 -- seconds short of LAND_TIME at which a landing cuts the spin off
local FADE_IN = 0.05
local FADE_OUT = 0.3

local player = Players.LocalPlayer

local SkateJump = {}

-- Starts hanging jumps for `character`; the returned function stops them
function SkateJump.start(character: Model): () -> ()
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	local animator = humanoid:WaitForChild("Animator") :: Animator
	local root = character:WaitForChild("HumanoidRootPart") :: BasePart

	local attachment = Instance.new("Attachment")
	attachment.Name = "JumpHangAttachment"
	attachment.Parent = root
	local hang = Instance.new("VectorForce")
	hang.Name = "JumpHang"
	hang.Attachment0 = attachment
	hang.RelativeTo = Enum.ActuatorRelativeTo.World
	hang.ApplyAtCenterOfMass = true
	hang.Enabled = false
	hang.Parent = root

	local tracks: { [string]: AnimationTrack } = {}
	local current: AnimationTrack? = nil
	local airborne = false

	local function trackFor(animationId: string): AnimationTrack
		local track = tracks[animationId]
		if not track then
			local animation = Instance.new("Animation")
			animation.AnimationId = animationId
			track = animator:LoadAnimation(animation)
			tracks[animationId] = track
		end
		return track
	end

	-- Seconds from takeoff to touching down on level ice, with the hang force on
	local function airtime(): number
		local gravity = workspace.Gravity
		local launch = if humanoid.UseJumpPower
			then humanoid.JumpPower
			else math.sqrt(2 * gravity * humanoid.JumpHeight)
		return 2 * launch / (gravity * (1 - HANG))
	end

	local function onJump()
		if player:GetAttribute("MapView") then
			return
		end
		airborne = true
		hang.Force = Vector3.new(0, root.AssemblyMass * workspace.Gravity * HANG, 0)
		hang.Enabled = true
		if current then
			current:Stop(0)
		end
		local track = trackFor(SkatingStyles.get(player:GetAttribute("SkatingStyle")).jump)
		current = track
		track:Play(FADE_IN, 1, LAND_TIME / airtime())
	end

	local function onLand()
		airborne = false
		hang.Enabled = false
		local track = current
		if not track or not track.IsPlaying then
			return
		end
		if track.TimePosition < LAND_TIME - EARLY_LANDING then
			track:Stop(0.15)
			current = nil
		else
			track:AdjustSpeed(1)
		end
	end

	local stateConnection = humanoid.StateChanged:Connect(function(_old, new)
		if new == Enum.HumanoidStateType.Jumping then
			onJump()
		elseif airborne and new ~= Enum.HumanoidStateType.Freefall then
			onLand()
		end
	end)

	local connection = RunService.Heartbeat:Connect(function()
		local track = current
		if not track then
			return
		end
		if not track.IsPlaying then
			current = nil
		elseif airborne and track.Speed > 0 and track.TimePosition >= LAND_TIME - 1 / 30 then
			-- A longer fall than level ice gives holds the pose just before the landing
			track:AdjustSpeed(0)
		elseif not airborne and track.Length > 0 and track.TimePosition >= track.Length - FADE_OUT then
			track:Stop(FADE_OUT)
			current = nil
		end
	end)

	return function()
		stateConnection:Disconnect()
		connection:Disconnect()
	end
end

return SkateJump
