--!strict
-- While the skater stands still, plays one of the idle fidgets every 11.2 to 16.8 seconds, never the
-- same one twice in a row, and cuts it short the moment they move. SkateSounds plays the matching
-- sound when it sees the animation start.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local SkatingStyles = require(ReplicatedStorage:WaitForChild("SkatingStyles"))

local INTERVAL = NumberRange.new(11.2, 16.8) -- seconds of standing still before a fidget
local STILL_SPEED = 0.75 -- studs/sec; the default Animate script's idle threshold
local FADE = 0.3

local IdleFidgets = {}

-- Starts idle fidgets for `character`; the returned function stops them
function IdleFidgets.start(character: Model): () -> ()
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	local animator = humanoid:WaitForChild("Animator") :: Animator
	local root = character:WaitForChild("HumanoidRootPart") :: BasePart

	local tracks: { AnimationTrack } = {}
	for _, fidget in SkatingStyles.idleFidgets do
		local animation = Instance.new("Animation")
		animation.AnimationId = fidget.animation
		table.insert(tracks, animator:LoadAnimation(animation))
	end

	local random = Random.new()
	local stillFor = 0
	local waitFor = random:NextNumber(INTERVAL.Min, INTERVAL.Max)
	local current: AnimationTrack? = nil
	local lastIndex = 0

	local function isStill(): boolean
		local velocity = root.AssemblyLinearVelocity
		return humanoid.Health > 0
			and not humanoid.Sit
			and humanoid.MoveDirection.Magnitude == 0
			and humanoid.FloorMaterial ~= Enum.Material.Air
			and Vector3.new(velocity.X, 0, velocity.Z).Magnitude < STILL_SPEED
			and not character:GetAttribute("Pirouetting")
	end

	local function pickIndex(): number
		if lastIndex == 0 or #tracks < 2 then
			return random:NextInteger(1, #tracks)
		end
		local index = random:NextInteger(1, #tracks - 1)
		return if index >= lastIndex then index + 1 else index
	end

	local connection = RunService.Heartbeat:Connect(function(dt)
		local playing = current
		if playing then
			if playing.IsPlaying then
				if not isStill() then
					playing:Stop(FADE)
				end
				return
			end
			current = nil
			stillFor = 0
		end
		if not isStill() then
			stillFor = 0
			return
		end
		stillFor += dt
		if stillFor < waitFor then
			return
		end
		lastIndex = pickIndex()
		current = tracks[lastIndex]
		tracks[lastIndex]:Play(FADE)
		waitFor = random:NextNumber(INTERVAL.Min, INTERVAL.Max)
	end)

	return function()
		connection:Disconnect()
	end
end

return IdleFidgets
