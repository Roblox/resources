local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local stage2Event = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Stage2Event")

local stageModel = workspace:WaitForChild("GazeTutorial"):WaitForChild("Stage2_StatueCourtyard")
local courtyardZone = stageModel:WaitForChild("CourtyardZone")
local spawnPoint = stageModel:WaitForChild("SpawnPoint")
local exitZone = stageModel:WaitForChild("ExitZone")
local statue = stageModel:WaitForChild("GuardianStatue")

local FACING_DOT_THRESHOLD = 0.45 -- ~63-degree forward cone
local isCaught = false
local stageCleared = false

-- Optional screen flash for crisp, low-friction reset
local flashGui = Instance.new("ScreenGui")
flashGui.Name = "ResetFlashGui"
flashGui.IgnoreGuiInset = true
flashGui.Parent = player:WaitForChild("PlayerGui")

local flashFrame = Instance.new("Frame")
flashFrame.Size = UDim2.fromScale(1, 1)
flashFrame.BackgroundColor3 = Color3.new(1, 1, 1)
flashFrame.BackgroundTransparency = 1
flashFrame.Parent = flashGui

local function isPointInBox(point: Vector3, boxPart: BasePart): boolean
	local rel = boxPart.CFrame:PointToObjectSpace(point)
	local half = boxPart.Size * 0.5
	return math.abs(rel.X) <= half.X and math.abs(rel.Y) <= half.Y and math.abs(rel.Z) <= half.Z
end

local function triggerStatueCatch(character: Model)
	if isCaught or stageCleared then
		return
	end
	isCaught = true

	stage2Event:FireServer("PlayerCaught")

	-- Snap flash in, teleport cleanly to courtyard entrance, fade flash out
	flashFrame.BackgroundTransparency = 0.15
	task.wait(0.18)

	character:PivotTo(spawnPoint.CFrame + Vector3.new(0, 3, 0))

	local fadeTween = TweenService:Create(
		flashFrame,
		TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ BackgroundTransparency = 1 }
	)
	fadeTween:Play()

	task.wait(0.35)
	isCaught = false
end

RunService.RenderStepped:Connect(function()
	if stageCleared or isCaught then
		return
	end

	local character = player.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	local statueRoot = statue.PrimaryPart
	if not (rootPart and statueRoot) then
		return
	end

	-- Check if player reached the exit behind the statue
	if isPointInBox(rootPart.Position, exitZone) then
		stageCleared = true
		stage2Event:FireServer("StageCleared")
		return
	end

	-- Only enforce gaze lock while inside the courtyard boundaries
	if not isPointInBox(rootPart.Position, courtyardZone) then
		return
	end

	-- 1. Check Camera Frustum Visibility (is the statue inside screen bounds and in front of camera?)
	local screenPos, onScreen = camera:WorldToViewportPoint(statueRoot.Position)
	local inViewport = onScreen
		and screenPos.Z > 0
		and screenPos.X >= 0
		and screenPos.X <= camera.ViewportSize.X
		and screenPos.Y >= 0
		and screenPos.Y <= camera.ViewportSize.Y

	-- 2. Check Torso/Strafe Orientation (prevents turning back in 3rd-person while keeping camera rotated)
	local toStatue = (statueRoot.Position - rootPart.Position)
	local flatToStatue = Vector3.new(toStatue.X, 0, toStatue.Z).Unit
	local flatForward = Vector3.new(rootPart.CFrame.LookVector.X, 0, rootPart.CFrame.LookVector.Z).Unit
	local isFacing = flatForward:Dot(flatToStatue) >= FACING_DOT_THRESHOLD

	if not (inViewport and isFacing) then
		task.spawn(triggerStatueCatch, character)
	end
end)

-- reset: the tutorial was reset after the player exited, so the gaze rule applies again
stage2Event.OnClientEvent:Connect(function(action)
	if action ~= "Reset" then
		return
	end
	stageCleared = false
	isCaught = false
end)
