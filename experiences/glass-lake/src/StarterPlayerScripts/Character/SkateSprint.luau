--!strict
-- Sprinting: holding Shift (or the on-screen Sprint button; clicking the left stick toggles it on a
-- gamepad) eases WalkSpeed up to SPRINT_SPEED times normal and back down on release, and blends the
-- skating style's sprint stroke in over the run at the same point of the stride. SkateGlide's
-- momentum still applies, since it works in fractions of WalkSpeed. This module owns WalkSpeed, so
-- it also applies the short boost after a bump pirouette. Sprinting does nothing while the overhead
-- map is open. How hard the skater is sprinting (0 to 1, zero when not moving) is kept in the
-- SprintAmount player attribute on this client, for FilmCamera's sprint framing.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local SkatingStyles = require(ReplicatedStorage:WaitForChild("SkatingStyles"))

local SPRINT_SPEED = 1.8 -- WalkSpeed multiplier at full sprint
local EASE_IN = 2.5 -- per second; how quickly the sprint builds while held
local EASE_OUT = 2 -- per second; how quickly it fades after release
local BOOST = 1.25 -- WalkSpeed multiplier right after a bump pirouette
local BOOST_SECONDS = 2.5 -- time for the boost to ease back to normal
local MAX_PHASE_DRIFT = 0.02 -- fraction of a stride the sprint stroke may drift from the run
local ACTION = "SkateSprint"

local player = Players.LocalPlayer

local SkateSprint = {}

-- Starts sprinting for `character`; the returned function stops it
function SkateSprint.start(character: Model): () -> ()
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	local animator = humanoid:WaitForChild("Animator") :: Animator
	local root = character:WaitForChild("HumanoidRootPart") :: BasePart

	local baseWalkSpeed = humanoid.WalkSpeed
	local held = false
	local toggled = false
	local amount = 0 -- 0 at normal pace, 1 at full sprint
	local boostStarted = -math.huge

	local style: SkatingStyles.Style? = nil
	local stroke: AnimationTrack? = nil
	local run: AnimationTrack? = nil -- Animate's run track, replaced each time the skater sets off

	local function loadStyle()
		local current = SkatingStyles.get(player:GetAttribute("SkatingStyle"))
		if current == style then
			return
		end
		style = current
		if stroke then
			stroke:Stop(0)
			stroke:Destroy()
		end
		local animation = Instance.new("Animation")
		animation.AnimationId = current.sprint
		stroke = animator:LoadAnimation(animation)
	end

	loadStyle()
	local connections = {
		player:GetAttributeChangedSignal("SkatingStyle"):Connect(loadStyle),
		animator.AnimationPlayed:Connect(function(track)
			if style and track.Animation and track.Animation.AnimationId == style.run then
				run = track
			end
		end),
		character:GetAttributeChangedSignal("Pirouetting"):Connect(function()
			if character:GetAttribute("Pirouetting") then
				boostStarted = os.clock()
			end
		end),
	}

	local function onSprint(_action: string, state: Enum.UserInputState, input: InputObject): Enum.ContextActionResult
		if input.KeyCode == Enum.KeyCode.ButtonL3 then
			if state == Enum.UserInputState.Begin then
				toggled = not toggled
			end
		elseif state == Enum.UserInputState.Begin then
			held = true
		elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
			held = false
		end
		return Enum.ContextActionResult.Sink
	end

	ContextActionService:BindActionAtPriority(
		ACTION,
		onSprint,
		true,
		Enum.ContextActionPriority.High.Value,
		Enum.KeyCode.LeftShift,
		Enum.KeyCode.RightShift,
		Enum.KeyCode.ButtonL3
	)
	ContextActionService:SetTitle(ACTION, "Sprint")

	local function phaseOf(track: AnimationTrack): number
		return (track.TimePosition / track.Length) % 1
	end

	-- Keeps the sprint stroke at the run's point in the stride, weighted by how hard the skater sprints
	local function updateStroke(weight: number)
		local track, runTrack = stroke, run
		if not track then
			return
		end
		if weight < 0.01 or not runTrack or not runTrack.IsPlaying or runTrack.Length == 0 or track.Length == 0 then
			if track.IsPlaying then
				track:Stop(0.15)
			end
			return
		end
		if not track.IsPlaying then
			track:Play(0, weight, runTrack.Speed)
		else
			track:AdjustWeight(weight, 0)
			track:AdjustSpeed(runTrack.Speed)
		end
		local drift = math.abs(phaseOf(track) - phaseOf(runTrack))
		if math.min(drift, 1 - drift) > MAX_PHASE_DRIFT then
			track.TimePosition = phaseOf(runTrack) * track.Length
		end
	end

	table.insert(
		connections,
		RunService.Heartbeat:Connect(function(dt)
			if humanoid.MoveDirection.Magnitude == 0 then
				toggled = false
			end
			local wanted = (held or toggled) and humanoid.Health > 0 and not player:GetAttribute("MapView")
			local target = if wanted then 1 else 0
			amount += (target - amount) * (1 - math.exp(-(if target > amount then EASE_IN else EASE_OUT) * dt))
			if target == 0 and amount < 0.001 then
				amount = 0
			end

			local boostLeft = math.max(0, 1 - (os.clock() - boostStarted) / BOOST_SECONDS)
			local boost = 1 + (BOOST - 1) * boostLeft * boostLeft
			humanoid.WalkSpeed = baseWalkSpeed * (1 + (SPRINT_SPEED - 1) * amount) * boost

			-- The stroke fades out with speed, so a slow glide after letting go of the keys isn't a sprint
			local velocity = root.AssemblyLinearVelocity
			local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
			local pace = math.clamp((speed - baseWalkSpeed * 0.5) / (baseWalkSpeed * 0.5), 0, 1)
			local onIce = humanoid.FloorMaterial ~= Enum.Material.Air
			updateStroke(if onIce then amount * pace else 0)

			local sprinting = math.round(amount * pace * 100) / 100
			if sprinting ~= player:GetAttribute("SprintAmount") then
				player:SetAttribute("SprintAmount", sprinting)
			end
		end)
	)

	return function()
		for _, connection in connections do
			connection:Disconnect()
		end
		ContextActionService:UnbindAction(ACTION)
		player:SetAttribute("SprintAmount", nil)
	end
end

return SkateSprint
