local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local stage1Event = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Stage1Event")
local stageModel = workspace:WaitForChild("GazeTutorial"):WaitForChild("Stage1_OpticalScanner")
local bulkhead = stageModel:WaitForChild("BulkheadDoor")
local activationZone = stageModel:WaitForChild("ActivationZone")

local closedCFrame = bulkhead.CFrame
local openCFrame = closedCFrame * CFrame.new(0, bulkhead.Size.Y + 0.5, 0)
local isOpen = false

stage1Event.OnServerEvent:Connect(function(player, action)
	if action == "StageComplete" and not isOpen then
		-- sanity check: the sender must actually be standing in the scanner area (small margin for latency)
		local character = player.Character
		local rootPart = character and character:FindFirstChild("HumanoidRootPart")
		if not rootPart then
			return
		end
		local rel = activationZone.CFrame:PointToObjectSpace(rootPart.Position)
		local half = activationZone.Size * 0.5 + Vector3.new(6, 6, 6)
		if math.abs(rel.X) > half.X or math.abs(rel.Y) > half.Y or math.abs(rel.Z) > half.Z then
			return
		end

		isOpen = true
		local tween = TweenService:Create(
			bulkhead,
			TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ CFrame = openCFrame }
		)
		tween:Play()
	end
end)

-- reset: close the bulkhead again when the tutorial is reset (player left through the exit)
local resetEvent = game:GetService("ServerScriptService"):WaitForChild("GazeTutorialReset")
resetEvent.Event:Connect(function()
	TweenService
		:Create(
			bulkhead,
			TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
			{ CFrame = closedCFrame }
		)
		:Play()
	isOpen = false
end)
