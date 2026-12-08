--!strict
-- Subtle speed lines: faint wind streaks that flick past any skater near the camera who's moving at
-- sprint speed. Each skater has a few short trails that switch on in brief bursts at random spots
-- around their body, so they read as broken streaks rather than ribbons. Driven by speed, which
-- replicates, so players see each other's as well as their own.

local SpeedLines = {}
local started = false

function SpeedLines.start()
	if started then
		return
	end
	started = true

	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")

	local RANGE = 150 -- studs from the camera
	local SPEED_FROM = 21 -- studs/sec where streaks start: above a bump pirouette's boost, below a sprint
	local SPEED_FULL = 28 -- studs/sec where they're strongest; a full sprint is about 28.8
	local STREAKS = 6 -- per skater
	local MAX_OPACITY = 0.55
	local OPACITY_STEPS = 10
	local LIFETIME = 0.3 -- seconds a streak takes to fade out behind the skater
	local WIDTH = 0.3
	local BURST = NumberRange.new(0.12, 0.4) -- seconds a streak draws
	local GAP = NumberRange.new(0.35, 0.7) -- seconds between bursts; longer than LIFETIME so each starts clean
	local COLOR = ColorSequence.new(Color3.fromRGB(220, 235, 255))

	type Streak = { top: Attachment, bottom: Attachment, trail: Trail, toggleAt: number }
	type Skater = { root: BasePart, streaks: { Streak }, level: number, lastPosition: Vector3 }

	-- A root that jumps more than SLIDE_STEP studs in a frame, faster than SLIDE_SPEED studs a second, has wrapped or is
	-- being slid across the world after one, as in LakeReflection; its trails would join the two spots with a streak
	-- across the lake, so they're cleared instead
	local SLIDE_STEP = 8
	local SLIDE_SPEED = 400

	local skaters: { [Model]: Skater } = {}
	local random = Random.new()

	-- Newest end of the trail first; each level is a fraction of MAX_OPACITY
	local transparencies: { NumberSequence } = {}
	for level = 0, OPACITY_STEPS do
		local opacity = MAX_OPACITY * level / OPACITY_STEPS
		transparencies[level] = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.12, 1 - opacity),
			NumberSequenceKeypoint.new(1, 1),
		})
	end

	local function between(range: NumberRange): number
		return random:NextNumber(range.Min, range.Max)
	end

	-- A fresh spot beside, above or below the body, slightly behind it (the root faces the way it's skating)
	local function place(streak: Streak)
		local side = if random:NextNumber() < 0.5 then -1 else 1
		local offset =
			Vector3.new(side * random:NextNumber(1.3, 2.6), random:NextNumber(-2.2, 2.2), random:NextNumber(0, 1.5))
		streak.top.Position = offset + Vector3.new(0, WIDTH / 2, 0)
		streak.bottom.Position = offset - Vector3.new(0, WIDTH / 2, 0)
		streak.trail:Clear()
	end

	local function addSkater(character: Model)
		local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
		if not root or not character.Parent or skaters[character] then
			return
		end
		local streaks = {}
		for _ = 1, STREAKS do
			local top = Instance.new("Attachment")
			top.Name = "SpeedLine"
			local bottom = Instance.new("Attachment")
			bottom.Name = "SpeedLine"
			local trail = Instance.new("Trail")
			trail.Name = "SpeedLine"
			trail.Attachment0 = top
			trail.Attachment1 = bottom
			trail.FaceCamera = true
			trail.Lifetime = LIFETIME
			trail.MinLength = 0.1
			trail.Color = COLOR
			trail.Transparency = transparencies[0]
			trail.WidthScale = NumberSequence.new(1, 0.25)
			trail.LightEmission = 1
			trail.LightInfluence = 0
			trail.Enabled = false
			top.Parent = root
			bottom.Parent = root
			trail.Parent = root
			table.insert(streaks, { top = top, bottom = bottom, trail = trail, toggleAt = 0 })
		end
		skaters[character] = { root = root, streaks = streaks, level = 0, lastPosition = root.Position }
	end

	local function removeSkater(character: Model)
		skaters[character] = nil
	end

	local function onPlayer(player: Player)
		if player.Character then
			task.spawn(addSkater, player.Character)
		end
		player.CharacterAdded:Connect(addSkater)
		player.CharacterRemoving:Connect(removeSkater)
	end

	Players.PlayerAdded:Connect(onPlayer)
	Players.PlayerRemoving:Connect(function(player)
		if player.Character then
			removeSkater(player.Character)
		end
	end)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end

	-- Checked just before each frame is drawn, after any wrap this frame
	RunService.PreRender:Connect(function(dt)
		for _, skater in skaters do
			local position = skater.root.Position
			local step = (position - skater.lastPosition).Magnitude
			skater.lastPosition = position
			if step > math.max(SLIDE_STEP, SLIDE_SPEED * dt) then
				for _, streak in skater.streaks do
					streak.trail:Clear()
				end
			end
		end
	end)

	RunService.Heartbeat:Connect(function()
		local camera = workspace.CurrentCamera
		local now = os.clock()
		for _, skater in skaters do
			local root = skater.root
			local velocity = root.AssemblyLinearVelocity
			local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
			local near = camera ~= nil and (root.Position - camera.CFrame.Position).Magnitude <= RANGE
			local intensity = if near then math.clamp((speed - SPEED_FROM) / (SPEED_FULL - SPEED_FROM), 0, 1) else 0

			local level = math.round(intensity * OPACITY_STEPS)
			if level ~= skater.level then
				skater.level = level
				for _, streak in skater.streaks do
					streak.trail.Transparency = transparencies[level]
				end
			end

			for _, streak in skater.streaks do
				local trail = streak.trail
				if level == 0 then
					if trail.Enabled then
						trail.Enabled = false
						streak.toggleAt = now + GAP.Min
					end
				elseif now >= streak.toggleAt then
					if trail.Enabled then
						trail.Enabled = false
						streak.toggleAt = now + between(GAP)
					elseif random:NextNumber() < intensity then
						place(streak)
						trail.Enabled = true
						streak.toggleAt = now + between(BURST)
					else
						streak.toggleAt = now + between(GAP)
					end
				end
			end
		end
	end)
end

return SpeedLines
