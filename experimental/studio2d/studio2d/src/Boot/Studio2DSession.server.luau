-- Starts the Studio2D runtime on the server. Game setup, in the Studio2D plugin, installs
-- this script in ServerScriptService.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ROOT_NAME = "Studio2D"
-- The client's start script reads this attribute, so that a player sees why the game did not start.
local STARTUP_ERROR_ATTRIBUTE = "Studio2DStartupError"

-- Game setup saves the runtime in the place, so it is here when this script starts. Its
-- absence means that setup did not run or that someone removed the runtime.
local root = ReplicatedStorage:FindFirstChild(ROOT_NAME)
if not root then
	warn("Studio2D startup failed: runtime is missing; run Game setup")
	return
end
local ok, problem = xpcall(function()
	require(root.Runtime.World).start()
end, debug.traceback)
if not ok then
	root:SetAttribute(STARTUP_ERROR_ATTRIBUTE, tostring(problem))
	warn("Studio2D startup failed: " .. tostring(problem))
end
