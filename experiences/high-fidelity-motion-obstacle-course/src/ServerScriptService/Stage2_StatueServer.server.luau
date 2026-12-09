local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local stage2Event = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Stage2Event")
local stageModel = workspace:WaitForChild("GazeTutorial"):WaitForChild("Stage2_StatueCourtyard")
local statue = stageModel:WaitForChild("GuardianStatue")

local homeCFrame = statue:GetPivot()
local isLunging = false

-- Electronic "power-down" wave on reset, played from the statue (Roblox-owned asset: ufofly.wav, creator Roblox / user id 1).
-- Only the first second is used: it starts low, sinks lower, and fades out, with the highs rolled off to keep it mellow.
local resetWave = Instance.new("Sound")
resetWave.Name = "ResetWave"
resetWave.SoundId = "rbxassetid://12221842"
resetWave.RollOffMode = Enum.RollOffMode.InverseTapered
resetWave.RollOffMinDistance = 20
resetWave.RollOffMaxDistance = 140
resetWave.Parent = statue.PrimaryPart

local resetWaveEq = Instance.new("EqualizerSoundEffect")
resetWaveEq.HighGain = -14
resetWaveEq.MidGain = -2
resetWaveEq.LowGain = 4
resetWaveEq.Parent = resetWave

local function playResetWave()
	resetWave:Stop()
	resetWave.TimePosition = 0
	resetWave.PlaybackSpeed = 0.7
	resetWave.Volume = 0.6
	resetWave:Play()
	TweenService:Create(
		resetWave,
		TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ PlaybackSpeed = 0.35, Volume = 0 }
	):Play()
	task.delay(0.95, function()
		resetWave:Stop()
	end)
end

stage2Event.OnServerEvent:Connect(function(player, action)
	if action ~= "PlayerCaught" or isLunging then
		return
	end

	local character = player.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	if not rootPart then
		return
	end

	isLunging = true

	-- Lunge statue to 4 studs in front of the player
	local toPlayer = (rootPart.Position - homeCFrame.Position)
	local flatDir = Vector3.new(toPlayer.X, 0, toPlayer.Z).Unit
	local lungePos = rootPart.Position - (flatDir * 4)
	lungePos = Vector3.new(lungePos.X, homeCFrame.Position.Y, lungePos.Z)
	local lungeCFrame = CFrame.lookAt(lungePos, lungePos + flatDir)

	local lungeProxy = Instance.new("CFrameValue")
	lungeProxy.Value = statue:GetPivot()
	local conn = lungeProxy.Changed:Connect(function(cf)
		statue:PivotTo(cf)
	end)

	local lungeTween = TweenService:Create(
		lungeProxy,
		TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Value = lungeCFrame }
	)
	lungeTween:Play()
	playResetWave()
	lungeTween.Completed:Wait()

	task.wait(0.25)
	statue:PivotTo(homeCFrame)
	conn:Disconnect()
	lungeProxy:Destroy()
	isLunging = false
end)
