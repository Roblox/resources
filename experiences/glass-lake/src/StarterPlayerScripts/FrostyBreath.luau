--!strict
-- Frosty breath for every skater near the camera: soft puffs from the mouth on a breathing rhythm, every few seconds
-- while standing and quicker and fuller the faster they skate, easing back only slowly once they slow down. Puffs
-- stay in the air where they were breathed, so a moving skater leaves them behind, and they take their color from
-- the light where they drift. Each has a mirrored twin under the ice for the reflection. While a skater warms their
-- hands they hold their breath, then blow one long puff into them.
-- The emitters sit on a part of their own rather than in the characters, which LakeReflection copies, and follow
-- other skaters across the world's seam the way LakeReflection's stand-ins do.

local FrostyBreath = {}
local started = false

function FrostyBreath.start()
	if started then
		return
	end
	started = true

	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")

	local SkatingStyles = require(ReplicatedStorage:WaitForChild("SkatingStyles"))
	local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))

	local ICE_Y = World.ICE_Y
	-- From tools/make_breath.py
	local TEXTURE = "rbxassetid://85654124407631"
	local RANGE = 120 -- studs from the camera
	local BRIGHTNESS = 3

	-- Seconds between breaths standing still and at full effort, each breath varying by up to BREATH_VARIATION of that
	local PERIOD_STILL, PERIOD_HARD = 3.6, 1.3
	local BREATH_VARIATION = 0.15
	-- How long each exhale lasts, how many puffs a second it breathes, and how fast they leave the mouth, standing
	-- still and at full effort
	local EXHALE_STILL, EXHALE_HARD = 0.55, 0.4
	local RATE_STILL, RATE_HARD = 9, 16
	local SPEED_STILL, SPEED_HARD = NumberRange.new(2, 3), NumberRange.new(3, 4.5)
	-- Skating speed, in studs a second, that counts as full effort. Effort rises over about EFFORT_RISE seconds and
	-- settles over about EFFORT_FALL, so a skater keeps breathing hard for a while after a sprint
	local FULL_EFFORT_SPEED = 26
	local EFFORT_RISE, EFFORT_FALL = 1.2, 6
	-- Puffs drift up this fast once the breath behind them has slowed
	local RISE = 0.8

	-- The warm-hands fidget, from blender/idle_fidgets.py at 30 frames a second: the hands are at the mouth from
	-- HANDS_UP to HANDS_DOWN seconds in, and the skater blows into them at BLOW, a slower, wider puff that billows out
	-- around them for as long as the blow in its sound
	local WARM_HANDS = SkatingStyles.idleFidgets[2].animation
	local HANDS_UP, BLOW, HANDS_DOWN = 14 / 30, 56 / 30, 98 / 30
	local BLOW_LENGTH = 0.75
	local BLOW_RATE = 14
	local BLOW_SPEED = NumberRange.new(1, 1.8)
	local BLOW_SPREAD = 35
	local SPREAD = 14

	-- Where the mouth is on the head, as shares of its size, and how far below straight ahead the breath leaves it
	local MOUTH = Vector3.new(0, -0.22, -0.5)
	local EXHALE_TILT = math.rad(15)

	type Skater = {
		head: BasePart,
		root: BasePart,
		humanoid: Humanoid,
		mouth: Attachment,
		mirror: Attachment,
		breath: ParticleEmitter,
		reflection: ParticleEmitter,
		effort: number,
		nextBreath: number,
		exhaleUntil: number,
		rate: number,
		owed: number,
		warmHands: AnimationTrack?,
		blown: boolean,
		connections: { RBXScriptConnection },
	}

	local localPlayer = Players.LocalPlayer
	local random = Random.new()
	local skaters: { [Model]: Skater } = {}

	local anchor = Instance.new("Part")
	anchor.Name = "FrostyBreath"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one
	anchor.CFrame = CFrame.new(0, ICE_Y, 0)
	anchor.Parent = workspace

	local function lerp(a: number, b: number, t: number): number
		return a + (b - a) * t
	end

	local function lerpRange(a: NumberRange, b: NumberRange, t: number): NumberRange
		return NumberRange.new(lerp(a.Min, b.Min, t), lerp(a.Max, b.Max, t))
	end

	-- Puffs grow from a quarter of the head's size to over one and a half times it as they fade
	local function sizeFor(head: BasePart): NumberSequence
		local scale = head.Size.Y
		return NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.26 * scale),
			NumberSequenceKeypoint.new(0.3, 0.85 * scale, 0.13 * scale),
			NumberSequenceKeypoint.new(1, 1.63 * scale, 0.26 * scale),
		})
	end

	local function makeEmitter(rise: number): (Attachment, ParticleEmitter)
		local attachment = Instance.new("Attachment")
		attachment.Parent = anchor
		local emitter = Instance.new("ParticleEmitter")
		emitter.Texture = TEXTURE
		emitter.Enabled = false
		emitter.Rate = 0
		emitter.EmissionDirection = Enum.NormalId.Front
		emitter.Lifetime = NumberRange.new(1.3, 1.9)
		emitter.Speed = SPEED_STILL
		emitter.SpreadAngle = Vector2.new(SPREAD, SPREAD)
		emitter.Drag = 2.5
		emitter.Acceleration = Vector3.new(0, rise, 0)
		emitter.Rotation = NumberRange.new(0, 360)
		emitter.RotSpeed = NumberRange.new(-25, 25)
		emitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.12, 0.55),
			NumberSequenceKeypoint.new(0.5, 0.75),
			NumberSequenceKeypoint.new(1, 1),
		})
		emitter.LightInfluence = 1
		emitter.LightEmission = 0
		emitter.Brightness = BRIGHTNESS
		emitter.LockedToPart = false
		emitter.Parent = attachment
		return attachment, emitter
	end

	local function removeSkater(character: Model)
		local skater = skaters[character]
		if not skater then
			return
		end
		skaters[character] = nil
		for _, connection in skater.connections do
			connection:Disconnect()
		end
		skater.mouth:Destroy()
		skater.mirror:Destroy()
	end

	local function addSkater(character: Model)
		local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
		local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
		local head = character:WaitForChild("Head", 10) :: BasePart?
		local animator = humanoid and humanoid:WaitForChild("Animator", 10) :: Animator?
		if not humanoid or not root or not head or not animator or not character.Parent or skaters[character] then
			return
		end
		local mouth, breath = makeEmitter(RISE)
		local mirror, reflection = makeEmitter(-RISE)
		local skater: Skater = {
			head = head,
			root = root,
			humanoid = humanoid,
			mouth = mouth,
			mirror = mirror,
			breath = breath,
			reflection = reflection,
			effort = 0,
			nextBreath = os.clock() + random:NextNumber(0, PERIOD_STILL),
			exhaleUntil = 0,
			rate = 0,
			owed = 0,
			warmHands = nil,
			blown = false,
			connections = {},
		}
		local function resize()
			breath.Size = sizeFor(head)
			reflection.Size = breath.Size
		end
		resize()
		table.insert(skater.connections, head:GetPropertyChangedSignal("Size"):Connect(resize))
		table.insert(
			skater.connections,
			animator.AnimationPlayed:Connect(function(track)
				if track.Animation and track.Animation.AnimationId == WARM_HANDS then
					skater.warmHands = track
					skater.blown = false
				end
			end)
		)
		table.insert(
			skater.connections,
			character.AncestryChanged:Connect(function(_, parent)
				if not parent then
					removeSkater(character)
				end
			end)
		)
		skaters[character] = skater
	end

	local function onPlayer(player: Player)
		if player.Character then
			task.spawn(addSkater, player.Character)
		end
		player.CharacterAdded:Connect(addSkater)
		player.CharacterRemoving:Connect(removeSkater)
	end

	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end

	local function exhale(skater: Skater, now: number, length: number, rate: number, speed: NumberRange, spread: number)
		skater.exhaleUntil = now + length
		skater.rate = rate
		skater.owed = 0
		for _, emitter in { skater.breath, skater.reflection } do
			emitter.Speed = speed
			emitter.SpreadAngle = Vector2.new(spread, spread)
		end
	end

	-- After the animations have posed the heads, so the breath leaves each mouth where it is this frame
	RunService:BindToRenderStep("FrostyBreath", Enum.RenderPriority.Last.Value, function(dt)
		local now = os.clock()
		local camera = workspace.CurrentCamera
		local myCharacter = localPlayer.Character
		local myPosition = if myCharacter then myCharacter:GetPivot().Position else camera.CFrame.Position

		for character, skater in skaters do
			local head = skater.head
			if not head.Parent or skater.humanoid.Health <= 0 then
				continue
			end

			local velocity = skater.root.AssemblyLinearVelocity
			local target = math.clamp(Vector3.new(velocity.X, 0, velocity.Z).Magnitude / FULL_EFFORT_SPEED, 0, 1)
			local settle = if target > skater.effort then EFFORT_RISE else EFFORT_FALL
			skater.effort += (target - skater.effort) * (1 - math.exp(-dt / settle))
			local effort = skater.effort

			local track = skater.warmHands
			local warming = if track and track.IsPlaying then track.TimePosition else nil
			if warming and warming >= BLOW and not skater.blown then
				skater.blown = true
				exhale(skater, now, BLOW_LENGTH, BLOW_RATE, BLOW_SPEED, BLOW_SPREAD)
			end
			if warming and warming >= HANDS_UP and warming < HANDS_DOWN then
				skater.nextBreath = math.max(skater.nextBreath, now + 0.5)
			elseif now >= skater.nextBreath and now >= skater.exhaleUntil then
				local length = lerp(EXHALE_STILL, EXHALE_HARD, effort)
				local rate = lerp(RATE_STILL, RATE_HARD, effort)
				exhale(skater, now, length, rate, lerpRange(SPEED_STILL, SPEED_HARD, effort), SPREAD)
				local period = lerp(PERIOD_STILL, PERIOD_HARD, effort)
				skater.nextBreath = now + period * (1 + random:NextNumber(-BREATH_VARIATION, BREATH_VARIATION))
			end

			if now >= skater.exhaleUntil then
				continue
			end
			local shift = Vector3.zero
			if character ~= myCharacter then
				shift = World.seamShift(head.Position - myPosition)
			end
			local mouth = head.CFrame * CFrame.new(MOUTH * head.Size) * CFrame.Angles(-EXHALE_TILT, 0, 0) + shift
			if (mouth.Position - camera.CFrame.Position).Magnitude > RANGE then
				continue
			end
			local p, look = mouth.Position, mouth.LookVector
			local mirrored = Vector3.new(p.X, 2 * ICE_Y - p.Y, p.Z)
			skater.mouth.WorldCFrame = mouth
			skater.mirror.WorldCFrame = CFrame.lookAt(mirrored, mirrored + Vector3.new(look.X, -look.Y, look.Z))

			skater.owed += skater.rate * dt
			local count = math.floor(skater.owed)
			if count > 0 then
				skater.owed -= count
				skater.breath:Emit(count)
				skater.reflection:Emit(count)
			end
		end
	end)
end

return FrostyBreath
