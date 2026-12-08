--!strict
-- Covers a brand-new load. Roblox's own loading screen lifts as soon as the place's instances arrive, before the
-- scenery is built, its textures are fetched, or the automatic graphics quality has climbed, so the first seconds
-- look blocky. Instead a veil covers the screen with "Loading" in the corner: opaque until the skater stands on the
-- ice and the aurora and mountains exist, then thinner over a heavily blurred world while their textures and the
-- sky's load, and then it clears and the blur pulls into focus. It clears after MAX_WAIT whatever is still loading.
-- The LoadingVeil player attribute is true until it has cleared, so FilmCamera's idle orbit counts from then.

local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local TweenService = game:GetService("TweenService")

local VEIL_COLOR = Color3.new(0, 0, 0)
local LABEL = "Loading"
local LABEL_COLOR = Color3.fromRGB(218, 226, 246)
local LABEL_MARGIN = 24
local FROSTED = 0.45 -- the veil's transparency while the blurred world shows through
local BLUR_SIZE = 56 -- BlurEffect's largest
-- Seconds after everything has loaded, for full-resolution textures and the graphics quality to catch up
local SETTLE = 1.5
local MAX_WAIT = 15 -- seconds from the start
local SCENERY = { "Aurora", "Landscape" } -- built in the workspace by their client scripts
local GROUND_PROBE = 12 -- studs below the skater to look for ice
local BREATH = TweenInfo.new(1.4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
local REVEAL = TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local THAW = TweenInfo.new(1.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local FOCUS = TweenInfo.new(2.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local started = os.clock()
local player = Players.LocalPlayer

local gui = Instance.new("ScreenGui")
gui.Name = "LoadingVeil"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 100

local veil = Instance.new("Frame")
veil.Size = UDim2.fromScale(1, 1)
veil.BackgroundColor3 = VEIL_COLOR
veil.BorderSizePixel = 0
veil.Parent = gui

local label = Instance.new("TextLabel")
label.AnchorPoint = Vector2.new(1, 1)
label.Position = UDim2.new(1, -LABEL_MARGIN, 1, -LABEL_MARGIN)
label.Size = UDim2.fromOffset(200, 20)
label.BackgroundTransparency = 1
label.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Medium)
label.TextSize = 14
label.TextColor3 = LABEL_COLOR
label.TextXAlignment = Enum.TextXAlignment.Right
label.Text = LABEL
label.Parent = gui

player:SetAttribute("LoadingVeil", true)
gui.Parent = player:WaitForChild("PlayerGui")
ReplicatedFirst:RemoveDefaultLoadingScreen()

local breathing = TweenService:Create(label, BREATH, { TextTransparency = 0.5 })
breathing:Play()

local blur = Instance.new("BlurEffect")
blur.Name = "LoadingBlur"
blur.Size = BLUR_SIZE
blur.Parent = Lighting

-- Waits until `ready` holds, `limit` seconds pass, or MAX_WAIT runs out
local function waitUntil(ready: () -> boolean, limit: number)
	local deadline = math.min(os.clock() + limit, started + MAX_WAIT)
	while not ready() and os.clock() < deadline do
		task.wait(0.1)
	end
end

local function standingOnIce(): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local lake = workspace:FindFirstChild("AuroraLake")
	local surface = lake and lake:FindFirstChild("Surface")
	if not root or not surface then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { surface }
	return workspace:Raycast(root.Position, Vector3.new(0, -GROUND_PROBE, 0), params) ~= nil
end

local function sceneryBuilt(): boolean
	for _, name in SCENERY do
		if not workspace:FindFirstChild(name) then
			return false
		end
	end
	return true
end

waitUntil(function()
	return game:IsLoaded() and standingOnIce() and sceneryBuilt()
end, MAX_WAIT)

TweenService:Create(veil, REVEAL, { BackgroundTransparency = FROSTED }):Play()

local loaded = false
task.spawn(function()
	local content: { Instance } = { Lighting }
	for _, name in SCENERY do
		local holder = workspace:FindFirstChild(name)
		if holder then
			table.insert(content, holder)
		end
	end
	pcall(ContentProvider.PreloadAsync, ContentProvider, content)
	loaded = true
end)
waitUntil(function()
	return loaded
end, MAX_WAIT)
task.wait(math.min(SETTLE, math.max(0, started + MAX_WAIT - os.clock())))

breathing:Cancel()
TweenService:Create(veil, THAW, { BackgroundTransparency = 1 }):Play()
TweenService:Create(label, THAW, { TextTransparency = 1 }):Play()
local focus = TweenService:Create(blur, FOCUS, { Size = 0 })
focus.Completed:Connect(function()
	blur:Destroy()
	gui:Destroy()
	player:SetAttribute("LoadingVeil", nil)
end)
focus:Play()
