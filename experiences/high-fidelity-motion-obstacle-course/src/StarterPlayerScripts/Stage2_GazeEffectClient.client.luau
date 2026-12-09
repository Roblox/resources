-- Stage 2 gaze feedback: shows the player they are "locking eyes" with the Guardian statue.
-- Visual only: the catch rule itself lives in Stage2_StatueClient.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local stage2Event = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Stage2Event")
local stageModel = workspace:WaitForChild("GazeTutorial"):WaitForChild("Stage2_StatueCourtyard")
local courtyardZone = stageModel:WaitForChild("CourtyardZone")
local exitZone = stageModel:WaitForChild("ExitZone")
local statue = stageModel:WaitForChild("GuardianStatue")

local FACING_DOT_THRESHOLD = 0.45 -- keep in sync with Stage2_StatueClient
local SAFE_COLOR = Color3.fromRGB(60, 255, 140)
local DANGER_COLOR = Color3.fromRGB(255, 70, 70)

local cleared = false
local intensity = 0 -- 0 = effect hidden, 1 = fully shown
local margin = 1 -- 1 = statue well inside view, 0 = about to lose it

-- Outline around the statue (visible through walls/pillars so you can always find it)
local highlight = Instance.new("Highlight")
highlight.Name = "GazeHighlight"
highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
highlight.FillTransparency = 1
highlight.OutlineTransparency = 1
highlight.Enabled = false
highlight.Adornee = statue
highlight.Parent = statue

-- Soft vignette around the screen edges so the centre reads as the "focus" area
local gui = Instance.new("ScreenGui")
gui.Name = "GazeVignetteGui"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = -1
gui.Parent = player:WaitForChild("PlayerGui")

local edges = {}
local function makeEdge(pos, size, rotation)
	local f = Instance.new("Frame")
	f.Position = pos
	f.Size = size
	f.BorderSizePixel = 0
	f.BackgroundColor3 = SAFE_COLOR
	f.BackgroundTransparency = 1
	f.Active = false
	local g = Instance.new("UIGradient")
	g.Rotation = rotation
	g.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.5),
		NumberSequenceKeypoint.new(1, 1),
	})
	g.Parent = f
	f.Parent = gui
	table.insert(edges, f)
end
makeEdge(UDim2.fromScale(0, 0), UDim2.fromScale(0.14, 1), 0) -- left
makeEdge(UDim2.fromScale(0.86, 0), UDim2.fromScale(0.14, 1), 180) -- right
makeEdge(UDim2.fromScale(0, 0), UDim2.fromScale(1, 0.18), 90) -- top
makeEdge(UDim2.fromScale(0, 0.82), UDim2.fromScale(1, 0.18), 270) -- bottom

local function isPointInBox(point: Vector3, boxPart: BasePart): boolean
	local rel = boxPart.CFrame:PointToObjectSpace(point)
	local half = boxPart.Size * 0.5
	return math.abs(rel.X) <= half.X and math.abs(rel.Y) <= half.Y and math.abs(rel.Z) <= half.Z
end

RunService.RenderStepped:Connect(function(dt)
	local character = player.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	local statueRoot = statue.PrimaryPart
	local target = 0
	local rawMargin = 1

	if rootPart and statueRoot and not cleared then
		if isPointInBox(rootPart.Position, exitZone) then
			cleared = true
		elseif isPointInBox(rootPart.Position, courtyardZone) then
			target = 1

			local screenPos, onScreen = camera:WorldToViewportPoint(statueRoot.Position)
			local viewport = camera.ViewportSize
			local screenMargin = 0
			if onScreen and screenPos.Z > 0 then
				local edge = math.min(screenPos.X, viewport.X - screenPos.X, screenPos.Y, viewport.Y - screenPos.Y)
				screenMargin = edge / (math.min(viewport.X, viewport.Y) * 0.12)
			end

			local toStatue = statueRoot.Position - rootPart.Position
			local flatToStatue = Vector3.new(toStatue.X, 0, toStatue.Z).Unit
			local look = rootPart.CFrame.LookVector
			local flatForward = Vector3.new(look.X, 0, look.Z).Unit
			local dotMargin = (flatForward:Dot(flatToStatue) - FACING_DOT_THRESHOLD) / 0.25

			rawMargin = math.clamp(math.min(screenMargin, dotMargin), 0, 1)
		end
	end

	local k = math.min(1, dt * 6)
	intensity += (target - intensity) * k
	margin += (rawMargin - margin) * k

	local color = DANGER_COLOR:Lerp(SAFE_COLOR, margin)
	local on = intensity > 0.01
	highlight.Enabled = on
	if on then
		highlight.OutlineColor = color
		highlight.FillColor = color
		highlight.OutlineTransparency = 1 - intensity
		highlight.FillTransparency = 1 - 0.18 * intensity
	end
	for _, f in ipairs(edges) do
		f.BackgroundColor3 = color
		f.BackgroundTransparency = 1 - intensity * (0.55 + 0.45 * (1 - margin))
	end
end)

-- tutorial was reset after the player exited, so the gaze rule (and the effect) applies again
stage2Event.OnClientEvent:Connect(function(action)
	if action == "Reset" then
		cleared = false
	end
end)
