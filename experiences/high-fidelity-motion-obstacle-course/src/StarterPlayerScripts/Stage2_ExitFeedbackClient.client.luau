-- Success feedback when the server confirms Stage 2 was cleared: chime, green flash, banner.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local SoundService = game:GetService("SoundService")

local player = Players.LocalPlayer
local stage2Event = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Stage2Event")

local GREEN = Color3.fromRGB(60, 255, 140)

local gui = Instance.new("ScreenGui")
gui.Name = "Stage2ClearGui"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 20
gui.Parent = player:WaitForChild("PlayerGui")

local flash = Instance.new("Frame")
flash.Size = UDim2.fromScale(1, 1)
flash.BackgroundColor3 = GREEN
flash.BackgroundTransparency = 1
flash.BorderSizePixel = 0
flash.Parent = gui

local banner = Instance.new("Frame")
banner.AnchorPoint = Vector2.new(0.5, 0)
banner.Position = UDim2.fromScale(0.5, -0.25)
banner.Size = UDim2.fromScale(0.42, 0.17)
banner.BackgroundColor3 = Color3.fromRGB(14, 22, 32)
banner.BackgroundTransparency = 0.15
banner.Parent = gui
Instance.new("UICorner", banner).CornerRadius = UDim.new(0, 14)
local stroke = Instance.new("UIStroke")
stroke.Color = GREEN
stroke.Thickness = 3
stroke.Parent = banner

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.Size = UDim2.fromScale(1, 0.58)
title.Position = UDim2.fromScale(0, 0.08)
title.Text = "STAGE CLEAR"
title.Font = Enum.Font.GothamBlack
title.TextScaled = true
title.TextColor3 = GREEN
title.Parent = banner
local pad = Instance.new("UIPadding")
pad.PaddingLeft = UDim.new(0.06, 0)
pad.PaddingRight = UDim.new(0.06, 0)
pad.Parent = title

local sub = Instance.new("TextLabel")
sub.BackgroundTransparency = 1
sub.Size = UDim2.fromScale(1, 0.24)
sub.Position = UDim2.fromScale(0, 0.66)
sub.Text = "The exit is open - follow the green lights"
sub.Font = Enum.Font.GothamBold
sub.TextScaled = true
sub.TextColor3 = Color3.fromRGB(235, 245, 255)
sub.Parent = banner

stage2Event.OnClientEvent:Connect(function(action)
	if action ~= "StageCleared" then
		return
	end

	local ping = Instance.new("Sound")
	ping.SoundId = "rbxassetid://12221990"
	ping.Volume = 0.9
	ping.Parent = SoundService
	ping:Play()
	task.delay(0.18, function()
		ping.PlaybackSpeed = 1.5
		ping:Play()
	end)
	game:GetService("Debris"):AddItem(ping, 3)

	flash.BackgroundTransparency = 0.55
	TweenService
		:Create(
			flash,
			TweenInfo.new(1.0, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 1 }
		)
		:Play()

	TweenService:Create(
		banner,
		TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Position = UDim2.fromScale(0.5, 0.08) }
	):Play()
	task.delay(4.5, function()
		TweenService:Create(
			banner,
			TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ Position = UDim2.fromScale(0.5, -0.25) }
		):Play()
	end)
end)
