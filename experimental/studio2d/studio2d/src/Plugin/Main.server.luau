-- The plugin's entry point. It runs in Edit and in each play-test client. It starts the
-- controller, the editor window, the toolbar button, the agent endpoint and the bridge between
-- Edit and a play test, and it stops them when the plugin unloads.
--
-- Before you build on this package: much of src/ writes its numbers and strings where it uses
-- them. Name them as constants first. studio2d/DEVELOPMENT.md, Constants, says which ones, which
-- to leave, and what to take care with. In new code, give each such value a name.
local HttpService = game:GetService("HttpService")
local PluginConnectionService = game:GetService("PluginConnectionService")
local RunService = game:GetService("RunService")

if not plugin then
	return
end
local edit = PluginConnectionService:CanHaveConnectionType(Enum.PluginConnectionTargetType.Test)
local test = not edit and PluginConnectionService:CanHaveConnectionType(Enum.PluginConnectionTargetType.Edit)
if not edit and not test then
	return
end
if test and not RunService:IsClient() then
	return
end
if not test and not RunService:IsEdit() then
	return
end
local package = script.Parent.Parent
local controller, editor, bridge, endpoint
local connections = {}
local function close()
	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	connections = {}
	if endpoint then
		endpoint:destroy()
		endpoint = nil
	end
	if bridge then
		bridge:destroy()
		bridge = nil
	end
	if editor then
		editor:destroy()
		editor = nil
	end
	if controller then
		controller:destroy()
		controller = nil
	end
end
plugin.Unloading:Connect(close)
local ok, problem = xpcall(function()
	controller = require(script.Parent.Controller).new(package, if test then "Play" else "Edit")
	controller.session = HttpService:GenerateGUID(false)
	controller:enableUpload(plugin)
	editor = require(script.Parent.Editor).new(plugin, controller)
	local toolbar = plugin:CreateToolbar("Studio2D")
	local button = if test
		then toolbar:CreateButton("Studio2D2", "Turn Set Dress on or off (Cmd/Ctrl+Shift+8)", "", "Set Dress")
		else toolbar:CreateButton("Studio2D2", "Open Studio2D", "")
	button.ClickableWhenViewportHidden = true
	table.insert(
		connections,
		button.Click:Connect(function()
			if test then
				editor:run(function()
					editor:toggleDress()
				end)
			else
				editor.widget.Enabled = not editor.widget.Enabled
			end
		end)
	)
	if test then
		editor.widget.Enabled = false
	end
	endpoint = require(script.Parent.Endpoint).new(controller)
	bridge = require(script.Parent.Bridge).new(plugin, controller)
	if not test then
		controller.onSetupRequired = function()
			editor:setupPrompt()
		end
		task.defer(function()
			if controller then
				controller:ensureSetup()
			end
		end)
	end
end, debug.traceback)
if not ok then
	close()
	warn("[Studio2D 2.0] " .. tostring(problem))
end
