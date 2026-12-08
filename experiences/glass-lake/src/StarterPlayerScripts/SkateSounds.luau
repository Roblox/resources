--!strict
-- Skating sounds for every skater within earshot, played at their position: a blade hiss that
-- follows their speed, a carve at each push of their stride, and the sound paired with each idle
-- fidget or pirouette. Everything is driven by the animations this client sees playing, so players
-- hear each other as well as themselves.

local SkateSounds = {}
local started = false

function SkateSounds.start()
	if started then
		return
	end
	started = true

	local Debris = game:GetService("Debris")
	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")

	local SkatingStyles = require(ReplicatedStorage:WaitForChild("SkatingStyles"))

	local HEARING_RANGE = 120 -- studs from the camera
	local ONE_SHOT_LIMIT = 10 -- seconds before a one-shot is cleaned up even if it never ends; the longest is under 5
	local GLIDE_VOLUME = 0.5
	local GLIDE_FULL_SPEED = 24 -- studs/sec at which the glide hiss is at full volume
	local PUSH_VOLUME = 0.42
	-- Each push differs a little from the last: never the same sample twice running, and its loudness and pitch vary
	-- by up to these fractions
	local PUSH_VOLUME_VARIATION = 0.15
	local PUSH_PITCH_VARIATION = 0.07
	local PIROUETTE_VOLUME = 0.8
	local FIDGET_VOLUME = 0.4

	local sounds = SkatingStyles.sounds
	local oneShotSounds: { [string]: { id: string, volume: number } } = {}
	for _, fidget in SkatingStyles.idleFidgets do
		oneShotSounds[fidget.animation] = { id = fidget.sound, volume = FIDGET_VOLUME }
	end
	oneShotSounds[SkatingStyles.pirouette.animation] = { id = SkatingStyles.pirouette.sound, volume = PIROUETTE_VOLUME }

	type Skater = {
		root: BasePart,
		humanoid: Humanoid,
		animator: Animator,
		glide: Sound,
		phase: number?, -- position in the stride cycle last frame, 0 to 1
		lastPush: number?, -- index into sounds.pushes
		connections: { RBXScriptConnection },
	}

	local skaters: { [Model]: Skater } = {}
	local random = Random.new()

	local function makeSound(soundId: string, parent: Instance, volume: number): Sound
		local sound = Instance.new("Sound")
		sound.SoundId = soundId
		sound.Volume = volume
		sound.RollOffMode = Enum.RollOffMode.InverseTapered
		sound.RollOffMinDistance = 12
		sound.RollOffMaxDistance = HEARING_RANGE
		sound.Parent = parent
		return sound
	end

	local function playOnce(soundId: string, parent: Instance, volume: number, pitch: number): Sound
		local sound = makeSound(soundId, parent, volume)
		sound.PlaybackSpeed = pitch
		sound.Ended:Once(function()
			sound:Destroy()
		end)
		-- A sound that fails to load never ends
		Debris:AddItem(sound, ONE_SHOT_LIMIT)
		sound:Play()
		return sound
	end

	local function onAnimationPlayed(skater: Skater, track: AnimationTrack)
		local oneShot = track.Animation and oneShotSounds[track.Animation.AnimationId]
		if not oneShot then
			return
		end
		local sound = playOnce(oneShot.id, skater.root, oneShot.volume, 1)
		local startedAt = os.clock()
		track.Stopped:Once(function()
			local interrupted = track.Length > 0 and os.clock() - startedAt < track.Length - 0.2
			if interrupted and sound.Parent then
				sound:Destroy()
			end
		end)
	end

	-- The default character sounds play running footsteps, which don't belong on ice
	local function muteFootsteps(child: Instance)
		if child.Name == "Running" and child:IsA("Sound") then
			child.Volume = 0
		end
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
		skater.glide:Destroy()
	end

	local function addSkater(character: Model)
		local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
		local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
		local animator = humanoid and humanoid:WaitForChild("Animator", 10) :: Animator?
		if not humanoid or not root or not animator or not character.Parent or skaters[character] then
			return
		end
		local glide = makeSound(sounds.glide, root, 0)
		glide.Looped = true
		glide:Play()
		local skater: Skater = {
			root = root,
			humanoid = humanoid,
			animator = animator,
			glide = glide,
			phase = nil,
			lastPush = nil,
			connections = {},
		}
		table.insert(
			skater.connections,
			animator.AnimationPlayed:Connect(function(track)
				onAnimationPlayed(skater, track)
			end)
		)
		for _, child in root:GetChildren() do
			muteFootsteps(child)
		end
		table.insert(skater.connections, root.ChildAdded:Connect(muteFootsteps))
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

	-- The walk/run track carrying most of the blend, and the style it belongs to
	local function dominantStride(animator: Animator): (AnimationTrack?, SkatingStyles.Style?)
		local best, bestStyle, bestWeight = nil, nil, 0
		for _, track in animator:GetPlayingAnimationTracks() do
			local style = track.Animation and SkatingStyles.styleForAnimation(track.Animation.AnimationId)
			if style and track.Length > 0 and track.WeightCurrent > bestWeight then
				best, bestStyle, bestWeight = track, style, track.WeightCurrent
			end
		end
		return best, bestStyle
	end

	RunService.Heartbeat:Connect(function(dt)
		local camera = workspace.CurrentCamera
		local listener = if camera then camera.CFrame.Position else nil
		for _, skater in skaters do
			local root = skater.root
			local velocity = root.AssemblyLinearVelocity
			local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
			local audible = listener ~= nil and (root.Position - listener).Magnitude <= HEARING_RANGE
			local skating = audible and skater.humanoid.FloorMaterial ~= Enum.Material.Air

			local amount = if skating then math.clamp(speed / GLIDE_FULL_SPEED, 0, 1) else 0
			local glide = skater.glide
			glide.Volume += (GLIDE_VOLUME * amount - glide.Volume) * (1 - math.exp(-8 * dt))
			glide.PlaybackSpeed = 0.85 + 0.35 * amount

			local stride, style = dominantStride(skater.animator)
			if not skating or speed < 1 or not stride or not style then
				skater.phase = nil
				continue
			end
			-- Each style's cycle starts a push at its start and halfway point, one per leg
			local phase = (stride.TimePosition / stride.Length) % 1
			local last = skater.phase
			if last and (phase < last or (last < 0.5 and phase >= 0.5)) then
				local volume = PUSH_VOLUME * style.pushVolume * (0.5 + 0.5 * math.clamp(speed / 16, 0, 1))
				volume *= 1 + random:NextNumber(-PUSH_VOLUME_VARIATION, PUSH_VOLUME_VARIATION)
				local count = #sounds.pushes
				local previous = skater.lastPush
				local index = random:NextInteger(1, count)
				if previous and count > 1 then
					index = random:NextInteger(1, count - 1)
					if index >= previous then
						index += 1
					end
				end
				skater.lastPush = index
				local pitch = style.pushPitch * (1 + random:NextNumber(-PUSH_PITCH_VARIATION, PUSH_PITCH_VARIATION))
				playOnce(sounds.pushes[index], root, volume, pitch)
			end
			skater.phase = phase
		end
	end)
end

return SkateSounds
