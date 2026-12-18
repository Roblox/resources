-- Starts the Studio2D runtime for one player, and tells the player when it cannot start.
-- Game setup, in the Studio2D plugin, installs this script in StarterPlayerScripts.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ROOT_NAME = "Studio2D"
-- The server's start script sets one of these attributes on the runtime's folder: READY when
-- the runtime started, or STARTUP_ERROR with the reason that it did not.
local READY_ATTRIBUTE = "Studio2DReady"
local STARTUP_ERROR_ATTRIBUTE = "Studio2DStartupError"
-- Marks an instance that Studio2D made, as opposed to one that the developer made.
local OWNED_ATTRIBUTE = "Studio2DOwned"
-- Times are in seconds. This script waits SERVER_TIMEOUT for the server to start the runtime
-- and looks for the answer every SERVER_POLL.
local SERVER_TIMEOUT = 20
local SERVER_POLL = 0.1
local PLAYER_GUI_TIMEOUT = 10

-- The notice that a player sees when the game cannot start.
local NOTICE = table.freeze({
	GUI_NAME = "Studio2DStartup",
	-- Above the game's own screens.
	DISPLAY_ORDER = 100,
	-- Scale across the screen, and height in pixels.
	WIDTH = 0.8,
	HEIGHT = 170,
	PADDING_SIDE = 18,
	PADDING_END = 12,
	BACKGROUND = Color3.fromRGB(32, 36, 43),
	TEXT_COLOR = Color3.fromRGB(228, 231, 237),
	TEXT_SIZE = 20,
	-- The notice shows the first line of the reason, cut to this many characters.
	REASON_LENGTH = 400,
	TITLE = "The game could not start.",
	STUDIO_ADVICE = "Stop Play and open Studio2D. Resolve its setup message or use Maps → Recovery. Details are in Output.",
})

local function showFailure(problem)
	warn("Studio2D could not start: " .. tostring(problem))
	local player = Players.LocalPlayer
	-- Roblox makes PlayerGui for each player at run time, so this wait is necessary.
	local parent = player and player:WaitForChild("PlayerGui", PLAYER_GUI_TIMEOUT)
	if not parent then
		return
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = NOTICE.GUI_NAME
	gui.ResetOnSpawn = false
	gui.DisplayOrder = NOTICE.DISPLAY_ORDER
	gui:SetAttribute(OWNED_ATTRIBUTE, true)
	local message = Instance.new("TextLabel")
	message.AnchorPoint = Vector2.new(0.5, 0.5)
	message.Position = UDim2.fromScale(0.5, 0.5)
	message.Size = UDim2.new(NOTICE.WIDTH, 0, 0, NOTICE.HEIGHT)
	message.BackgroundColor3 = NOTICE.BACKGROUND
	message.TextColor3 = NOTICE.TEXT_COLOR
	message.BorderSizePixel = 0
	message.Font = Enum.Font.SourceSans
	message.TextSize = NOTICE.TEXT_SIZE
	message.TextWrapped = true
	local reason = (tostring(problem):match("^[^\n]+") or tostring(problem)):sub(1, NOTICE.REASON_LENGTH)
	message.Text = NOTICE.TITLE .. "\n\n" .. reason
	if RunService:IsStudio() then
		message.Text ..= "\n\n" .. NOTICE.STUDIO_ADVICE
	end
	message.Parent = gui
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, NOTICE.PADDING_SIDE)
	padding.PaddingRight = UDim.new(0, NOTICE.PADDING_SIDE)
	padding.PaddingTop = UDim.new(0, NOTICE.PADDING_END)
	padding.PaddingBottom = UDim.new(0, NOTICE.PADDING_END)
	padding.Parent = message
	gui.Parent = parent
end

local ok, problem = xpcall(function()
	-- Game setup saves the runtime in the place, and Roblox starts this script only after
	-- the place has loaded, so the runtime is here now unless the place does not have it.
	local root = ReplicatedStorage:FindFirstChild(ROOT_NAME)
	assert(root, "Studio2D runtime is missing")
	local started = os.clock()
	while
		not root:GetAttribute(READY_ATTRIBUTE)
		and not root:GetAttribute(STARTUP_ERROR_ATTRIBUTE)
		and os.clock() - started < SERVER_TIMEOUT
	do
		task.wait(SERVER_POLL)
	end
	assert(not root:GetAttribute(STARTUP_ERROR_ATTRIBUTE), root:GetAttribute(STARTUP_ERROR_ATTRIBUTE))
	assert(root:GetAttribute(READY_ATTRIBUTE), "Server readiness timed out")
	require(root.Runtime.World).join()
end, debug.traceback)
if not ok then
	showFailure(problem)
end
