-- Draws the world in the style this client should see: StyleMap.effective of the server's workspace attribute Style
-- (src/server/StyleServer) and, in Studio, the dev key: RightAlt+K flips the look at once, even in battle;
-- Shift+RightAlt+K hands it back.
--
-- A change the reveal brings waits for the end of a battle and for StyleAt, then plays under a page: the screen fills
-- with cream, the world (WorldSkin), its light (LookApply in the style, so AreaMood and the weather follow it) and the
-- vignette change under it, and the page lifts once the style's images have loaded (at most HOLD_SECONDS). A player
-- who joins after the reveal draws the style at once.
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage.GameShared
local Types = require(Shared.Types)
local SharedConstants = require(Shared.Constants)
local Look = require(Shared.Look) :: Types.Look
local LookApply = require(Shared.LookApply)
local StyleMap = require(Shared.StyleMap)
local StylePreload = require(script.Parent.StylePreload)
local WorldSkin = require(script.Parent.WorldSkin)
local Constants = require(script.Constants)

-- What runs while the page covers the screen.
type UnderPage = () -> ()

local StyleClient = {}

local player = Players.LocalPlayer
local dev: string? = nil
local drawn = StyleMap.PIXEL
local busy = false

local function wanted(): string
	return StyleMap.effective(workspace:GetAttribute(SharedConstants.STYLE_ATTRIBUTE), dev)
end

local function draw(style: string)
	WorldSkin.apply(style)
	local mood = Lighting:GetAttribute(SharedConstants.MOOD_ATTRIBUTE)
	LookApply.apply(Lighting, Look, if type(mood) == "string" and Look.moods[mood] then mood else nil, style)
	drawn = style
end

local function throughPage(during: UnderPage)
	local gui = Instance.new("ScreenGui")
	gui.Name = "StylePage"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = Constants.DISPLAY_ORDER
	local page = Instance.new("Frame")
	page.Size = UDim2.fromScale(1, 1)
	page.BackgroundColor3 = Constants.PAGE_COLOUR
	page.BackgroundTransparency = 1
	page.BorderSizePixel = 0
	page.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")
	TweenService:Create(page, TweenInfo.new(Constants.COVER_SECONDS), { BackgroundTransparency = 0 }):Play()
	task.wait(Constants.COVER_SECONDS)
	during()
	local lift = TweenService:Create(page, TweenInfo.new(Constants.LIFT_SECONDS), { BackgroundTransparency = 1 })
	lift.Completed:Connect(function()
		gui:Destroy()
	end)
	lift:Play()
end

local function settle()
	if busy or wanted() == drawn then
		return
	end
	busy = true
	task.spawn(function()
		while player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE) and not dev do
			player:GetAttributeChangedSignal(SharedConstants.IN_BATTLE_ATTRIBUTE):Wait()
		end
		local at = workspace:GetAttribute(SharedConstants.STYLE_AT_ATTRIBUTE)
		local early = if typeof(at) == "number" then at - Constants.COVER_SECONDS - workspace:GetServerTimeNow() else 0
		if early > 0 and not dev then
			task.wait(early)
		end
		local target = wanted()
		if target ~= drawn then
			StylePreload.start(target)
			throughPage(function()
				local started = os.clock()
				while not StylePreload.ready(target) and os.clock() - started < Constants.HOLD_SECONDS do
					task.wait(0.1)
				end
				draw(target)
			end)
		end
		busy = false
		settle()
	end)
end

function StyleClient.start()
	task.spawn(function()
		while not player:GetAttribute(SharedConstants.SCENE_READY_ATTRIBUTE) do
			player:GetAttributeChangedSignal(SharedConstants.SCENE_READY_ATTRIBUTE):Wait()
		end
		StylePreload.start(StyleMap.STORYBOOK)
	end)
	local first = wanted()
	if first ~= drawn then
		StylePreload.start(first)
		draw(first)
	end
	workspace:GetAttributeChangedSignal(SharedConstants.STYLE_ATTRIBUTE):Connect(settle)
	if RunService:IsStudio() then
		UserInputService.InputBegan:Connect(function(input: InputObject)
			if input.KeyCode ~= Enum.KeyCode.K or not UserInputService:IsKeyDown(Enum.KeyCode.RightAlt) then
				return
			end
			if
				UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
				or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
			then
				dev = nil
				settle()
			else
				dev = if wanted() == StyleMap.STORYBOOK then StyleMap.PIXEL else StyleMap.STORYBOOK
				draw(dev :: string)
			end
		end)
	end
end

return StyleClient
