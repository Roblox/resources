-- Opens the courtyard back wall (and the alcove wall beyond it) when a player clears Stage 2,
-- then resets the whole GazeTutorial once the player has walked out through the exit.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local stage1Event = remotes:WaitForChild("Stage1Event")
local stage2Event = remotes:WaitForChild("Stage2Event")
local resetEvent = ServerScriptService:WaitForChild("GazeTutorialReset")

local stage = workspace:WaitForChild("GazeTutorial"):WaitForChild("Stage2_StatueCourtyard")
local exitZone = stage:WaitForChild("ExitZone")
local exitOutZone = stage:WaitForChild("ExitOutZone")
local statue = stage:WaitForChild("GuardianStatue")
local statusLabel = stage:WaitForChild("ExitStatus"):WaitForChild("SurfaceGui"):WaitForChild("StatusText")
local indicators = stage:WaitForChild("ExitIndicators")

local GREEN = Color3.fromRGB(60, 255, 140)
local SLIDE = 6.1
local isOpen = false
local isResetting = false
local statueHome = statue:GetPivot()

-- every door piece, how far it slides (world x) and the delay when opening / closing
local movers = {
	{ part = stage:WaitForChild("ExitDoorL"), dx = -SLIDE, openDelay = 0, closeDelay = 0.8 },
	{ part = stage:WaitForChild("ExitDoorR"), dx = SLIDE, openDelay = 0, closeDelay = 0.8 },
	{ part = stage:WaitForChild("ExitDoorLight_L"), dx = -SLIDE, openDelay = 0, closeDelay = 0.8 },
	{ part = stage:WaitForChild("ExitDoorLight_R"), dx = SLIDE, openDelay = 0, closeDelay = 0.8 },
	{ part = stage:WaitForChild("AlcoveDoorL"), dx = -SLIDE, openDelay = 0.8, closeDelay = 0 },
	{ part = stage:WaitForChild("AlcoveDoorR"), dx = SLIDE, openDelay = 0.8, closeDelay = 0 },
}
-- each door slides away from the doorway centre along the exit zone's own right axis, so it works however the tutorial is rotated
local slideAxis = exitZone.CFrame.RightVector
for _, m in ipairs(movers) do
	m.closed = m.part.CFrame
	local side = (m.part.Position - exitZone.Position):Dot(slideAxis)
	m.offset = slideAxis * (side >= 0 and SLIDE or -SLIDE)
end

-- remember the locked-state look so a reset can restore it exactly
local accents, eyes, panels = {}, {}, {}
for _, d in ipairs(stage:GetDescendants()) do
	if d:GetAttribute("ExitAccent") or d:GetAttribute("SuccessGlow") then
		if d:IsA("BasePart") or d:IsA("PointLight") then
			accents[d] = d.Color
		end
	end
	if d.Name == "ExitPanel" and d:IsA("BasePart") then
		panels[d] = d.Transparency
	end
end
for _, d in ipairs(statue:GetDescendants()) do
	if d:IsA("BasePart") and d.Name == "Eye" then
		eyes[d] = { Color = d.Color, Material = d.Material }
	end
end
local lockedText, lockedTextColor = statusLabel.Text, statusLabel.TextColor3

local function tween(inst, info, goal)
	TweenService:Create(inst, info, goal):Play()
end

local function inBox(player, boxPart, margin)
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not root then
		return false
	end
	local rel = boxPart.CFrame:PointToObjectSpace(root.Position)
	local half = boxPart.Size * 0.5 + Vector3.new(margin, margin, margin)
	return math.abs(rel.X) <= half.X and math.abs(rel.Y) <= half.Y and math.abs(rel.Z) <= half.Z
end

local enteredStage1 = setmetatable({}, { __mode = "k" }) -- players who walked into Stage 1 since the last reset

local function resetTutorial()
	if isResetting then
		return
	end
	isResetting = true
	table.clear(enteredStage1)

	-- doors slide shut again (alcove wall first, then the courtyard wall)
	for _, m in ipairs(movers) do
		task.delay(m.closeDelay, function()
			tween(m.part, TweenInfo.new(1.4, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), { CFrame = m.closed })
		end)
	end

	-- lights, sign, panel, guardian eyes, chevrons back to the locked look
	for inst, color in pairs(accents) do
		tween(inst, TweenInfo.new(0.6), { Color = color })
	end
	for part, t in pairs(panels) do
		tween(part, TweenInfo.new(0.8), { Transparency = t })
	end
	statusLabel.Text = lockedText
	statusLabel.TextColor3 = lockedTextColor
	for eye, o in pairs(eyes) do
		eye.Material = o.Material
		tween(eye, TweenInfo.new(0.6), { Color = o.Color })
	end
	for _, c in ipairs(indicators:GetChildren()) do
		tween(c, TweenInfo.new(0.3), { Transparency = 1 })
	end
	statue:PivotTo(statueHome)

	-- Stage 1: bulkhead closes (server) and every client clears its local progress (nodes, beam, latches)
	resetEvent:Fire()
	stage1Event:FireAllClients("Reset")
	stage2Event:FireAllClients("Reset")

	task.delay(2.5, function()
		isOpen = false
		isResetting = false
	end)
end

stage2Event.OnServerEvent:Connect(function(player, action)
	if action ~= "StageCleared" or isOpen or isResetting then
		return
	end
	-- the client fires the instant it enters the zone; give its position up to ~1.5s to replicate before judging
	local deadline = os.clock() + 1.5
	while not inBox(player, exitZone, 6) do
		if os.clock() > deadline or isOpen then
			return
		end
		task.wait(0.1)
	end
	if isOpen then
		return
	end
	isOpen = true

	-- tell the player they succeeded (banner, flash, chime)
	stage2Event:FireClient(player, "StageCleared")

	-- locked (red) -> unlocked (green): frame, panel, door seams, alcove light, floor ring
	for inst in pairs(accents) do
		tween(inst, TweenInfo.new(0.5), { Color = GREEN })
	end
	statusLabel.Text = "EXIT OPEN"
	statusLabel.TextColor3 = GREEN

	-- Guardian powers down: eyes go dark
	for eye in pairs(eyes) do
		eye.Material = Enum.Material.SmoothPlastic
		tween(eye, TweenInfo.new(0.6), { Color = Color3.fromRGB(50, 56, 66) })
	end

	-- sparkle burst at the doorway
	local burst = Instance.new("Part")
	burst.Name = "ExitBurst"
	burst.Anchored = true
	burst.CanCollide = false
	burst.CanQuery = false
	burst.CanTouch = false
	burst.Transparency = 1
	burst.Size = Vector3.new(10, 1, 1)
	burst.Position = (exitZone.CFrame * CFrame.new(0, 1, 9)).Position
	burst.Parent = stage
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	pe.Color = ColorSequence.new(GREEN)
	pe.LightEmission = 1
	pe.Rate = 0
	pe.Lifetime = NumberRange.new(1.2, 2)
	pe.Speed = NumberRange.new(10, 22)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.9), NumberSequenceKeypoint.new(1, 0) })
	pe.Parent = burst
	pe:Emit(70)
	game:GetService("Debris"):AddItem(burst, 3)

	-- doors slide apart (courtyard wall first, alcove wall right after)
	for _, m in ipairs(movers) do
		task.delay(m.openDelay, function()
			tween(
				m.part,
				TweenInfo.new(1.4, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
				{ CFrame = m.closed + m.offset }
			)
		end)
	end
	-- the alcove's glowing back panel fades away so the way out is visibly open
	for part in pairs(panels) do
		task.delay(0.8, function()
			tween(part, TweenInfo.new(1.2), { Transparency = 1 })
		end)
	end

	-- green chevrons light up in sequence, leading out
	local chevrons = indicators:GetChildren()
	for i, c in ipairs(chevrons) do
		task.delay(0.25 + (c:GetAttribute("Order") or i) * 0.18, function()
			tween(c, TweenInfo.new(0.25), { Transparency = 0.05 })
		end)
	end
end)

-- once the player has walked out through the exit, reset the whole tutorial behind them
task.spawn(function()
	while true do
		task.wait(0.2)
		if isOpen and not isResetting then
			for _, p in ipairs(Players:GetPlayers()) do
				if inBox(p, exitOutZone, 0) then
					task.wait(1.0) -- let them get clear of the doors first
					resetTutorial()
					break
				end
			end
		end
	end
end)

-- if the player runs back out through the entrance after stepping into Stage 1, reset the whole tutorial
local stage1 = workspace:WaitForChild("GazeTutorial"):WaitForChild("Stage1_OpticalScanner")
local entranceIn = stage1:WaitForChild("EntranceInZone")
local entranceOut = stage1:WaitForChild("EntranceOutZone")
task.spawn(function()
	while true do
		task.wait(0.2)
		if not isResetting then
			for _, p in ipairs(Players:GetPlayers()) do
				if inBox(p, entranceIn, 0) then
					enteredStage1[p] = true
				elseif enteredStage1[p] and inBox(p, entranceOut, 0) then
					resetTutorial()
					break
				end
			end
		end
	end
end)
