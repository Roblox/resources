--!strict
-- Film-style follow camera: near-isometric angle that turns left and right and tilts a little, wide lens, clamped zoom,
-- letterbox and vignette. Each new character's view starts behind it, facing the way it faces.
-- Sprinting draws the camera in, centers the character more, and closes the letterbox a little. After a while with no
-- input and the skater standing still, counted from when the loading veil clears (LoadingVeil sets the attribute of
-- that name until then), the camera slowly circles them until they're back, unless they've turned that off in the
-- menu (SkateHUD sets the IdleOrbit attribute false). It circles the same way while AutoPath skates them to a station,
-- once a few seconds pass without input, unless that's off too (the AutoPathOrbit attribute). While AutoPath traces an
-- ice emote (the IceEmote attribute), and a moment after, it looks down from high above so the shape reads.

local FilmCamera = {}
local started = false

function FilmCamera.start()
	if started then
		return
	end
	started = true

	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local UserInputService = game:GetService("UserInputService")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")

	local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))

	local FIELD_OF_VIEW = 90
	local PITCH = math.rad(12)
	local MIN_PITCH, MAX_PITCH = math.rad(4), math.rad(22) -- how far vertical drags and the right stick can tilt it
	local DRAG_TILT = math.rad(0.15) -- per pixel of vertical right-mouse or touch drag
	local STICK_TILT_SPEED = math.rad(40) -- per second at full right-stick tilt
	local HEADING = Vector3.new(-0.917, 0, -0.399).Unit -- toward the setting sun, until a character arrives
	local MIN_DISTANCE, MAX_DISTANCE = 20, 42
	local START_DISTANCE = 40
	local ZOOM_STEP = 3
	local FOLLOW_RATE = 5
	local ZOOM_RATE = 6
	local SNAP_DISTANCE = 200
	local SWAY_DEGREES = 0.25
	local LETTERBOX_ASPECT = 2.0
	local SPRINT_LETTERBOX_ASPECT = 2.2 -- the bars close in to this at full sprint
	local SPRINT_ZOOM = 0.2 -- fraction closer the camera comes at full sprint
	local SPRINT_RATE = 3 -- how quickly the sprint framing follows SkateSprint's SprintAmount
	local FOCUS_OFFSET = Vector3.new(0, 8, 0)
	local SPRINT_FOCUS_OFFSET = Vector3.new(0, 5, 0)
	local FRAME_SHIFT = 0.1 -- fraction of screen height to push the character toward the bottom
	local SPRINT_FRAME_SHIFT = 0.04
	local SPRINT_FOLLOW_RATE = 8 -- a tighter follow, so a fast skater doesn't run ahead of the frame
	local DRAG_TURN = math.rad(0.4) -- per pixel of right-mouse or touch drag
	local KEY_TURN_SPEED = math.rad(120) -- per second while a turn key or the right stick is held
	local TURN_RATE = 12
	local MAX_TURN_SPEED = math.rad(56) -- per second; the view never turns faster than this
	-- How far the turn target may run ahead of the view, so a fast drag doesn't keep the view spinning after release:
	-- about half a second's catching up at MAX_TURN_SPEED
	local MAX_TURN_LEAD = math.rad(28)
	local IDLE_ORBIT_DELAY = 15 -- seconds without input or movement before the camera starts circling
	local IDLE_ORBIT_SPEED = math.rad(4.2) -- per second, about a lap every 86 seconds
	local IDLE_ORBIT_EASE = 0.5 -- per second; how gently the orbit gets going
	local IDLE_SPEED = 1 -- studs/sec under which the skater counts as standing still
	local PATH_ORBIT_DELAY = 3 -- seconds without input into an auto path before the camera starts circling
	-- The view from above while an ice emote is traced, held EMOTE_VIEW_HOLD seconds after so the finished shape shows:
	-- pitched down to EMOTE_PITCH and pulled back EMOTE_ZOOM times as far, so a whole shape fits, easing there and back
	-- at EMOTE_VIEW_RATE per second
	local EMOTE_PITCH = math.rad(50)
	local EMOTE_ZOOM = 1.8
	local EMOTE_VIEW_HOLD = 2.5
	local EMOTE_VIEW_RATE = 2
	local STICK_DEADZONE = 0.2
	local TURN_LEFT_KEYS = { Enum.KeyCode.Q, Enum.KeyCode.Left }
	local TURN_RIGHT_KEYS = { Enum.KeyCode.E, Enum.KeyCode.Right }

	local player = Players.LocalPlayer
	local camera = workspace.CurrentCamera

	local function frameTilt(shift: number): CFrame
		return CFrame.Angles(math.atan(2 * shift * math.tan(math.rad(FIELD_OF_VIEW / 2))), 0, 0)
	end
	local targetDistance = START_DISTANCE
	local distance = START_DISTANCE
	local targetYaw = math.atan2(-HEADING.X, -HEADING.Z)
	local yaw = targetYaw
	local targetPitch = PITCH
	local pitch = PITCH
	local focus: Vector3? = nil
	local sprint = 0
	local idleFor = 0
	local quietFor = 0 -- seconds since the last input
	local orbitSpeed = 0
	local emoteViewUntil = 0
	local emoteBlend = 0 -- 0 in the usual view, 1 in the emote view
	local dragging = false
	local stickX = 0
	local stickY = 0
	local dragTouches: { [InputObject]: boolean } = {}

	local depthOfField = Instance.new("DepthOfFieldEffect")
	depthOfField.Name = "FilmDepthOfField"
	depthOfField.InFocusRadius = 12
	depthOfField.NearIntensity = 0.4
	-- Faint, so the stars stay sharp points
	depthOfField.FarIntensity = 0.05
	depthOfField.Parent = camera

	-- Overlay sits beneath the HUD; gradients start at their transparent end so glass panels ignore them when sampling
	local overlay = Instance.new("ScreenGui")
	overlay.Name = "FilmOverlay"
	overlay.IgnoreGuiInset = true
	-- The picture fills the whole screen, round a phone's notch and under its status bar too, so the vignette and bars do
	-- as well; the HUD keeps to the safe area
	overlay.ScreenInsets = Enum.ScreenInsets.None
	overlay.ResetOnSpawn = false
	overlay.DisplayOrder = -1
	overlay.Parent = player:WaitForChild("PlayerGui")

	local function vignetteEdge(size: UDim2, position: UDim2, anchorPoint: Vector2, rotation: number)
		local edge = Instance.new("Frame")
		edge.BorderSizePixel = 0
		edge.BackgroundColor3 = Color3.new(0, 0, 0)
		edge.Size = size
		edge.Position = position
		edge.AnchorPoint = anchorPoint
		local gradient = Instance.new("UIGradient")
		gradient.Rotation = rotation
		gradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.6, 0.8),
			NumberSequenceKeypoint.new(1, 0.35),
		})
		gradient.Parent = edge
		edge.Parent = overlay
	end
	vignetteEdge(UDim2.fromScale(1, 0.32), UDim2.fromScale(0, 0), Vector2.zero, 270)
	vignetteEdge(UDim2.fromScale(1, 0.32), UDim2.fromScale(0, 1), Vector2.new(0, 1), 90)
	vignetteEdge(UDim2.fromScale(0.26, 1), UDim2.fromScale(0, 0), Vector2.zero, 180)
	vignetteEdge(UDim2.fromScale(0.26, 1), UDim2.fromScale(1, 0), Vector2.new(1, 0), 0)

	local function letterboxBar(anchorY: number): Frame
		local bar = Instance.new("Frame")
		bar.BorderSizePixel = 0
		bar.BackgroundColor3 = Color3.new(0, 0, 0)
		bar.AnchorPoint = Vector2.new(0, anchorY)
		bar.Position = UDim2.fromScale(0, anchorY)
		bar.ZIndex = 2
		bar.Parent = overlay
		return bar
	end
	local topBar = letterboxBar(0)
	local bottomBar = letterboxBar(1)

	local function barHeight(aspect: number, screen: Vector2): number
		return math.max(0, math.floor((screen.Y - screen.X / aspect) / 2))
	end

	local function layoutLetterbox()
		local inset =
			barHeight(LETTERBOX_ASPECT + (SPRINT_LETTERBOX_ASPECT - LETTERBOX_ASPECT) * sprint, overlay.AbsoluteSize)
		topBar.Size = UDim2.new(1, 0, 0, inset)
		bottomBar.Size = UDim2.new(1, 0, 0, inset)
	end

	-- UI lays itself out against the resting bars, so it holds still while a sprint closes them in
	local function publishInset()
		player:SetAttribute("LetterboxInset", barHeight(LETTERBOX_ASPECT, camera.ViewportSize))
	end

	layoutLetterbox()
	publishInset()
	local function onResize()
		layoutLetterbox()
		publishInset()
	end
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(onResize)
	overlay:GetPropertyChangedSignal("AbsoluteSize"):Connect(onResize)

	local function zoom(steps: number)
		targetDistance = math.clamp(targetDistance - steps * ZOOM_STEP, MIN_DISTANCE, MAX_DISTANCE)
	end

	-- Positive turns the view to the right
	local function turn(radians: number)
		targetYaw -= radians
	end

	-- Positive raises the camera to look down more steeply, within its small range
	local function tilt(radians: number)
		targetPitch = math.clamp(targetPitch + radians, MIN_PITCH, MAX_PITCH)
	end

	local function held(keys: { Enum.KeyCode }): number
		for _, key in keys do
			if UserInputService:IsKeyDown(key) then
				return 1
			end
		end
		return 0
	end

	-- The mobile thumbstick doesn't mark its touches as processed, so touches that start on it must be skipped by position
	local function onThumbstick(position: Vector3): boolean
		local playerGui = player:FindFirstChildOfClass("PlayerGui")
		local touchGui = playerGui and playerGui:FindFirstChild("TouchGui") :: ScreenGui?
		if not touchGui or not touchGui.Enabled then
			return false
		end
		local frame = touchGui:FindFirstChild("DynamicThumbstickFrame", true) :: GuiObject?
		if not frame then
			return false
		end
		local offset = Vector2.new(position.X, position.Y) - frame.AbsolutePosition
		return offset.X >= 0 and offset.Y >= 0 and offset.X <= frame.AbsoluteSize.X and offset.Y <= frame.AbsoluteSize.Y
	end

	local function stopDragging()
		if dragging then
			dragging = false
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
	end

	-- The station map takes over the camera and its input while it's open
	local function mapOpen(): boolean
		return player:GetAttribute("MapView") == true
	end

	UserInputService.InputChanged:Connect(function(input, processed)
		-- The stick is tracked even while the map is open, so letting go of it there isn't missed
		if input.KeyCode == Enum.KeyCode.Thumbstick2 then
			stickX = if math.abs(input.Position.X) > STICK_DEADZONE then input.Position.X else 0
			stickY = if math.abs(input.Position.Y) > STICK_DEADZONE then input.Position.Y else 0
			return
		end
		if mapOpen() then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement then
			if dragging then
				turn(input.Delta.X * DRAG_TURN)
				tilt(input.Delta.Y * DRAG_TILT)
			end
		elseif input.UserInputType == Enum.UserInputType.Touch then
			if dragTouches[input] then
				turn(input.Delta.X * DRAG_TURN)
				tilt(input.Delta.Y * DRAG_TILT)
			end
		elseif input.UserInputType == Enum.UserInputType.MouseWheel and not processed then
			zoom(input.Position.Z)
		end
	end)
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or mapOpen() then
			return
		end
		if input.KeyCode == Enum.KeyCode.I then
			zoom(1)
		elseif input.KeyCode == Enum.KeyCode.O then
			zoom(-1)
		elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
			dragging = true
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition
		elseif input.UserInputType == Enum.UserInputType.Touch and not onThumbstick(input.Position) then
			dragTouches[input] = true
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton2 then
			stopDragging()
		elseif input.UserInputType == Enum.UserInputType.Touch then
			dragTouches[input] = nil
		end
	end)
	UserInputService.WindowFocusReleased:Connect(stopDragging)

	-- Any input counts as the player being there, except a resting stick's drift
	local function markActive(input: InputObject)
		if input.KeyCode == Enum.KeyCode.Thumbstick1 or input.KeyCode == Enum.KeyCode.Thumbstick2 then
			if Vector2.new(input.Position.X, input.Position.Y).Magnitude < STICK_DEADZONE then
				return
			end
		end
		idleFor = 0
		quietFor = 0
	end
	UserInputService.InputBegan:Connect(markActive)
	UserInputService.InputChanged:Connect(markActive)

	-- Each new character's view starts behind it, facing the way it faces; StationServer turns it away from the stations
	local function faceCharacter(character: Model)
		local root = character:WaitForChild("HumanoidRootPart", 5) :: BasePart?
		if not root then
			return
		end
		local look = root.CFrame.LookVector
		if Vector3.new(look.X, 0, look.Z).Magnitude > 1e-3 then
			targetYaw = math.atan2(-look.X, -look.Z)
			yaw = targetYaw
		end
	end
	player.CharacterAdded:Connect(faceCharacter)
	if player.Character then
		task.spawn(faceCharacter, player.Character)
	end

	RunService:BindToRenderStep("FilmCamera", Enum.RenderPriority.Camera.Value + 1, function(dt)
		if mapOpen() then
			idleFor = 0
			orbitSpeed = 0
			return
		end
		camera.CameraType = Enum.CameraType.Scriptable
		camera.FieldOfView = FIELD_OF_VIEW

		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root then
			return
		end

		local sprintTarget = (player:GetAttribute("SprintAmount") :: number?) or 0
		if sprint ~= sprintTarget then
			sprint += (sprintTarget - sprint) * (1 - math.exp(-SPRINT_RATE * dt))
			if math.abs(sprintTarget - sprint) < 0.001 then
				sprint = sprintTarget
			end
			layoutLetterbox()
		end

		local target = root.Position + FOCUS_OFFSET:Lerp(SPRINT_FOCUS_OFFSET, sprint)
		if focus then
			focus -= World.seamShift(target - focus)
		end
		if not focus or (target - focus).Magnitude > SNAP_DISTANCE then
			focus = target
		else
			local followRate = FOLLOW_RATE + (SPRINT_FOLLOW_RATE - FOLLOW_RATE) * sprint
			focus = focus:Lerp(target, 1 - math.exp(-followRate * dt))
		end
		distance += (targetDistance - distance) * (1 - math.exp(-ZOOM_RATE * dt))
		local viewDistance = distance * (1 - SPRINT_ZOOM * sprint)

		local velocity = root.AssemblyLinearVelocity
		local moving = Vector3.new(velocity.X, 0, velocity.Z).Magnitude > IDLE_SPEED
		idleFor = if moving or player:GetAttribute("LoadingVeil") then 0 else idleFor + dt
		quietFor += dt
		local tracing = player:GetAttribute("IceEmote") ~= nil
		if tracing then
			emoteViewUntil = os.clock() + EMOTE_VIEW_HOLD
		end
		local emoteView = os.clock() < emoteViewUntil
		emoteBlend += ((if emoteView then 1 else 0) - emoteBlend) * (1 - math.exp(-EMOTE_VIEW_RATE * dt))
		viewDistance *= 1 + (EMOTE_ZOOM - 1) * emoteBlend
		local idleOrbit = idleFor >= IDLE_ORBIT_DELAY and player:GetAttribute("IdleOrbit") ~= false
		-- An emote doesn't turn under the camera while it's drawn
		local pathOrbit = player:GetAttribute("AutoPath") ~= nil
			and not tracing
			and quietFor >= PATH_ORBIT_DELAY
			and player:GetAttribute("AutoPathOrbit") ~= false
		if idleOrbit or pathOrbit then
			orbitSpeed += (IDLE_ORBIT_SPEED - orbitSpeed) * (1 - math.exp(-IDLE_ORBIT_EASE * dt))
		else
			orbitSpeed = 0
		end

		local keys = if UserInputService:GetFocusedTextBox() then 0 else held(TURN_RIGHT_KEYS) - held(TURN_LEFT_KEYS)
		turn((keys + stickX) * KEY_TURN_SPEED * dt + orbitSpeed * dt)
		targetYaw = yaw + math.clamp(targetYaw - yaw, -MAX_TURN_LEAD, MAX_TURN_LEAD)
		local step = (targetYaw - yaw) * (1 - math.exp(-TURN_RATE * dt))
		yaw += math.clamp(step, -MAX_TURN_SPEED * dt, MAX_TURN_SPEED * dt)
		tilt(-stickY * STICK_TILT_SPEED * dt)
		pitch += (targetPitch - pitch) * (1 - math.exp(-TURN_RATE * dt))
		local viewPitch = pitch + (EMOTE_PITCH - pitch) * emoteBlend
		local heading = CFrame.Angles(0, yaw, 0).LookVector
		local toCamera = -heading * math.cos(viewPitch) + Vector3.yAxis * math.sin(viewPitch)

		local t = os.clock()
		local sway = CFrame.Angles(
			math.rad(SWAY_DEGREES * math.noise(t * 0.3, 0.1)),
			math.rad(SWAY_DEGREES * math.noise(t * 0.3, 5.3)),
			math.rad(SWAY_DEGREES * 0.6 * math.noise(t * 0.25, 9.7))
		)
		local f = focus :: Vector3
		local frameShift = frameTilt(FRAME_SHIFT + (SPRINT_FRAME_SHIFT - FRAME_SHIFT) * sprint)
		camera.CFrame = CFrame.lookAt(f + toCamera * viewDistance, f) * frameShift * sway
		camera.Focus = CFrame.new(f)
		depthOfField.FocusDistance = viewDistance
	end)
end

return FilmCamera
