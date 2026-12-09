local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local stage1Event = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Stage1Event")

local stageModel = workspace:WaitForChild("GazeTutorial"):WaitForChild("Stage1_OpticalScanner")
local activationZone = stageModel:WaitForChild("ActivationZone")
local scannerEye = stageModel:WaitForChild("ScannerEye")
local eyeAttachment = scannerEye:WaitForChild("EyeAttachment")
local scannerBeam = scannerEye:WaitForChild("ScannerBeam")
local nodesFolder = stageModel:WaitForChild("Nodes")

-- "ding" played when a platform is cleared (Roblox-owned asset: electronicpingshort.wav, creator Roblox / user id 1)
local dingSound = Instance.new("Sound")
dingSound.Name = "NodeDing"
dingSound.SoundId = "rbxassetid://12221990"
dingSound.Volume = 0.5
dingSound.PlaybackSpeed = 0.85 -- a little lower = rounder, bell-like
dingSound.Parent = game:GetService("SoundService")

-- soften it: roll off the harsh highs and add a short, gentle bell tail
local eq = Instance.new("EqualizerSoundEffect")
eq.HighGain = -10
eq.MidGain = 0
eq.LowGain = 2
eq.Parent = dingSound

local reverb = Instance.new("ReverbSoundEffect")
reverb.DecayTime = 1.6
reverb.Density = 0.8
reverb.Diffusion = 0.9
reverb.DryLevel = -2
reverb.WetLevel = -7
reverb.Parent = dingSound

local GAZE_DOT_THRESHOLD = 0.819 -- cos(35 degrees)
local NODE_ORDER = { "Node_1", "Node_2", "Node_3" }

local isActive = false
local isResetting = false
local currentStep = 1
local stageCompleted = false

local function updateNodeVisuals()
	for i, nodeName in ipairs(NODE_ORDER) do
		local node = nodesFolder:FindFirstChild(nodeName)
		if node then
			if stageCompleted or i < currentStep then
				node.Color = Color3.fromRGB(60, 220, 120) -- Completed (Green)
			elseif i == currentStep then
				node.Color = Color3.fromRGB(0, 190, 255) -- Active Target (Cyan)
			else
				node.Color = Color3.fromRGB(90, 95, 105) -- Locked (Slate)
			end
		end
	end
end

local function isPointInBox(point: Vector3, boxPart: BasePart): boolean
	local rel = boxPart.CFrame:PointToObjectSpace(point)
	local half = boxPart.Size * 0.5
	return math.abs(rel.X) <= half.X and math.abs(rel.Y) <= half.Y and math.abs(rel.Z) <= half.Z
end

local function triggerGazeBreak()
	if isResetting or stageCompleted then
		return
	end
	isResetting = true
	currentStep = 1
	scannerBeam.Color = ColorSequence.new(Color3.fromRGB(255, 55, 55))
	stage1Event:FireServer("GazeBroken")
	updateNodeVisuals()

	task.delay(0.8, function()
		scannerBeam.Color = ColorSequence.new(Color3.fromRGB(0, 210, 255))
		isResetting = false
	end)
end

updateNodeVisuals()

RunService.RenderStepped:Connect(function()
	if stageCompleted then
		return
	end

	local character = player.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	local head = character and character:FindFirstChild("Head")
	if not (rootPart and head) then
		return
	end

	local inZone = isPointInBox(rootPart.Position, activationZone)

	if inZone and not isActive then
		isActive = true
		local headAtt = head:FindFirstChild("FaceCenterAttachment") or head:FindFirstChildOfClass("Attachment")
		scannerBeam.Attachment0 = eyeAttachment
		scannerBeam.Attachment1 = headAtt
		scannerBeam.Enabled = true
	elseif not inZone and isActive then
		isActive = false
		scannerBeam.Enabled = false
		if currentStep > 1 then
			currentStep = 1
			updateNodeVisuals()
		end
	end

	if not isActive or isResetting then
		return
	end

	-- 1. Check Gaze Lock Angle (Torso must face ScannerEye within 35 degrees)
	local toEye = (scannerEye.Position - rootPart.Position)
	local flatToEye = Vector3.new(toEye.X, 0, toEye.Z).Unit
	local forward = rootPart.CFrame.LookVector
	local flatForward = Vector3.new(forward.X, 0, forward.Z).Unit

	if flatForward:Dot(flatToEye) < GAZE_DOT_THRESHOLD then
		triggerGazeBreak()
		return
	end

	-- 2. Check Active Floor Node Overlap
	local targetNode = nodesFolder:FindFirstChild(NODE_ORDER[currentStep])
	if targetNode then
		local distXZ = (Vector3.new(rootPart.Position.X, 0, rootPart.Position.Z) - Vector3.new(
			targetNode.Position.X,
			0,
			targetNode.Position.Z
		)).Magnitude

		-- nodes are flat cylinders (Size.X is only the thickness), so use the largest horizontal extent for the radius
		if distXZ <= (math.max(targetNode.Size.X, targetNode.Size.Z) * 0.5) then
			currentStep += 1
			updateNodeVisuals()
			stage1Event:FireServer("NodeCleared", currentStep - 1)
			dingSound:Play()

			if currentStep > #NODE_ORDER then
				stageCompleted = true
				scannerBeam.Enabled = false
				stage1Event:FireServer("StageComplete")
			end
		end
	end
end)

-- reset: the tutorial was reset after the player exited, so start Stage 1 from scratch
stage1Event.OnClientEvent:Connect(function(action)
	if action ~= "Reset" then
		return
	end
	stageCompleted = false
	currentStep = 1
	isResetting = false
	isActive = false
	scannerBeam.Enabled = false
	scannerBeam.Color = ColorSequence.new(Color3.fromRGB(0, 210, 255))
	updateNodeVisuals()
end)
