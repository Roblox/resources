--# selene: allow(shadowing)
-- The Set Dress toggle, with stand-ins for Roblox's services. These checks do not prove how Studio
-- itself delivers the shortcut or moves focus.
local Tests = {}
local function signal()
	local listeners = {}
	local s = {}
	function s:Connect(callback)
		local connection = { Connected = true }
		function connection:Disconnect()
			self.Connected = false
			listeners[self] = nil
		end
		listeners[connection] = callback
		return connection
	end
	function s:Fire(...)
		for connection, callback in pairs(table.clone(listeners)) do
			if connection.Connected then
				callback(...)
			end
		end
	end
	function s:size()
		local count = 0
		for _ in pairs(listeners) do
			count += 1
		end
		return count
	end
	function s:Close()
		for connection in pairs(table.clone(listeners)) do
			connection:Disconnect()
		end
	end
	return s
end
local function make(class)
	local fields = {
		ClassName = class,
		children = {},
		AbsoluteSize = Vector2.new(1240, 800),
		AbsolutePosition = Vector2.zero,
		InputBegan = signal(),
		InputChanged = signal(),
		DescendantAdded = signal(),
		WindowFocusReleased = signal(),
	}
	local value
	function fields:GetChildren()
		local children = {}
		for _, child in ipairs(self.children) do
			if child.Parent == value then
				table.insert(children, child)
			end
		end
		return children
	end
	function fields:GetDescendants()
		local result = self:GetChildren()
		for _, child in ipairs(self:GetChildren()) do
			for _, descendant in ipairs(child:GetDescendants()) do
				table.insert(result, descendant)
			end
		end
		return result
	end
	function fields:Destroy()
		for _, child in ipairs(self:GetChildren()) do
			child:Destroy()
		end
		self.destroyed = true
		self.Parent = nil
	end
	local attributes = {}
	function fields:SetAttribute(key, item)
		attributes[key] = item
	end
	function fields:GetAttribute(key)
		return attributes[key]
	end
	function fields:IsA(kind)
		return kind == class or kind == "GuiObject"
	end
	function fields:GetRelativeMousePosition()
		return Vector2.zero
	end
	function fields:GetPropertyChangedSignal()
		return signal()
	end
	value = setmetatable({}, {
		__index = fields,
		__newindex = function(_, key, item)
			fields[key] = item
			if key == "Parent" and item then
				table.insert(item.children, value)
			end
		end,
	})
	return value
end
-- A keyboard InputObject double. Roblox can reuse one object for later presses of a key.
local function key(name, modifiers)
	local input = {
		KeyCode = Enum.KeyCode[name],
		UserInputType = Enum.UserInputType.Keyboard,
		UserInputState = Enum.UserInputState.Begin,
		Changed = signal(),
		modifiers = modifiers or {},
	}
	function input:IsModifierKeyDown(modifier)
		return self.modifiers[modifier.Name] == true
	end
	return input
end
local function release(input)
	input.UserInputState = Enum.UserInputState.End
	input.Changed:Fire("UserInputState")
end
local function begin(input)
	input.UserInputState = Enum.UserInputState.Begin
	input.Changed:Fire("UserInputState")
end
local function chord(command)
	return key("Eight", { Shift = true, [command or "Meta"] = true })
end
-- Builds the editor through Editor.new and its real _mount, with GUI, plugin and service doubles.
local function open(package, helpers, mode, options)
	options = options or {}
	local world = {
		now = 100,
		actions = {},
		uis = { InputBegan = signal() },
		heartbeat = signal(),
		toggles = {},
	}
	local Editor = helpers.loadIsolated(package.Plugin.Editor, {
		Instance = { new = make },
		DockWidgetPluginGuiInfo = {
			new = function()
				return {}
			end,
		},
		os = setmetatable({
			clock = function()
				return world.now
			end,
		}, { __index = os }),
		game = helpers.game({
			UserInputService = world.uis,
			RunService = { Heartbeat = world.heartbeat },
		}),
		require = function(module)
			if module == package.Runtime.Renderer then
				return {
					new = function()
						return { root = make("Frame"), destroy = function() end }
					end,
				}
			end
			return require(module)
		end,
	})
	function Editor:refresh() end
	if options.failInput then
		function Editor:input()
			error("Injected input setup failure")
		end
	end
	local plugin = {
		CreateDockWidgetPluginGui = function()
			return make("DockWidgetPluginGui")
		end,
		CreatePluginAction = function(_, id, text, statusTip, icon, allowBinding)
			for _, other in ipairs(world.actions) do
				assert(
					other.destroyed or other.ActionId ~= id,
					"This plugin cannot create more than one pluginAction with id: " .. id
				)
			end
			local action = {
				ActionId = id,
				Text = text,
				StatusTip = statusTip,
				Icon = icon,
				AllowBinding = allowBinding,
				Triggered = signal(),
			}
			function action:Destroy()
				self.destroyed = true
				self.Triggered:Close()
			end
			table.insert(world.actions, action)
			return action
		end,
		GetSetting = function() end,
	}
	local controller = {
		mode = mode,
		package = {
			GetAttribute = function()
				return "source"
			end,
		},
	}
	function controller:onChange()
		return function() end
	end
	function controller:status(message)
		self.message = message
	end
	if options.failInput then
		return pcall(Editor.new, plugin, controller), world
	end
	local e = Editor.new(plugin, controller)
	function e:setDress(active)
		table.insert(world.toggles, active)
		self.c.activeDress = active
	end
	return e, world
end
Tests.cases = {
	{
		"Play creates one bindable Toggle Set Dress action that toggles Set Dress",
		function(package, helpers, check)
			local e, world = open(package, helpers, "Play")
			local action = world.actions[1]
			check(#world.actions == 1 and action ~= nil, "the Play editor creates one action")
			check(action.ActionId == "Studio2D.ToggleSetDress" and action.Text == "Toggle Set Dress", "it names itself")
			check(action.AllowBinding == true, "a person can bind it under Customize Shortcuts")
			action.Triggered:Fire()
			world.now += 1
			action.Triggered:Fire()
			check(
				#world.toggles == 2 and world.toggles[1] == true and world.toggles[2] == false,
				"it turns Set Dress on, then off"
			)
			e:destroy()
		end,
	},
	{
		"Closing the editor releases the action and its connection",
		function(package, helpers, check)
			local e, world = open(package, helpers, "Play")
			local action = world.actions[1]
			e:destroy()
			check(action and action.destroyed, "destroy releases the action")
			check(action.Triggered:size() == 0, "no listener stays on the action")
		end,
	},
	{
		"A failed Play editor construction releases its action",
		function(package, helpers, check)
			local result, world = open(package, helpers, "Play", { failInput = true })
			check(result == false, "the injected failure aborts construction")
			check(
				#world.actions == 1 and world.actions[1].destroyed,
				"the action created before the failure is released"
			)
		end,
	},
	{
		"Edit creates no action and ignores the Set Dress chord",
		function(package, helpers, check)
			local e, world = open(package, helpers, "Edit")
			check(#world.actions == 0, "Edit creates no action")
			e.canvas.InputBegan:Fire(chord())
			check(#world.toggles == 0, "the chord does nothing in Edit")
			e:destroy()
		end,
	},
	{
		"Toggling refuses outside Play",
		function(package, helpers, check)
			local e, world = open(package, helpers, "Edit")
			check(not pcall(e.toggleDress, e), "Edit refuses the toggle")
			check(#world.toggles == 0, "nothing changes")
			e:destroy()
		end,
	},
	{
		"Cmd+Shift+8 in the game view turns Set Dress on and off with one key object",
		function(package, helpers, check)
			local e, world = open(package, helpers, "Play")
			local eight = chord("Meta")
			world.uis.InputBegan:Fire(eight, false)
			release(eight)
			world.now += 1
			begin(eight)
			world.uis.InputBegan:Fire(eight, false)
			check(#world.toggles == 2 and e.c.activeDress == false, "the second press turns Set Dress off")
			world.now += 1
			world.uis.InputBegan:Fire(chord("Ctrl"), false)
			check(#world.toggles == 3, "Ctrl+Shift+8 works too")
			world.now += 1
			world.uis.InputBegan:Fire(chord("Meta"), true)
			check(#world.toggles == 3, "processed input does not toggle")
			e:destroy()
		end,
	},
	{
		"F8 and a bare 8 no longer toggle Set Dress",
		function(package, helpers, check)
			local e, world = open(package, helpers, "Play")
			world.uis.InputBegan:Fire(key("F8"), false)
			world.now += 1
			world.uis.InputBegan:Fire(key("Eight", { Shift = true }), false)
			world.now += 1
			world.uis.InputBegan:Fire(key("Eight", { Meta = true }), false)
			check(#world.toggles == 0, "only the full chord toggles")
			e:destroy()
		end,
	},
	{
		"Cmd+Shift+8 in the editor window turns Set Dress off",
		function(package, helpers, check)
			local e, world = open(package, helpers, "Play")
			e.c.activeDress = true
			e.canvas.InputBegan:Fire(chord("Meta"))
			check(#world.toggles == 1 and world.toggles[1] == false, "the chord turns Set Dress off")
			world.now += 1
			local shift, command, eight = key("LeftShift"), key("LeftSuper"), key("Eight")
			e.canvas.InputBegan:Fire(shift)
			e.canvas.InputBegan:Fire(command)
			e.canvas.InputBegan:Fire(eight)
			check(#world.toggles == 2, "modifiers that the window delivered as keys also count")
			e:destroy()
		end,
	},
	{
		"One press that arrives as the action and as the chord toggles once",
		function(package, helpers, check)
			local e, world = open(package, helpers, "Play")
			check(world.actions[1] ~= nil, "the Play editor has the action")
			world.actions[1].Triggered:Fire()
			world.uis.InputBegan:Fire(chord("Meta"), false)
			check(#world.toggles == 1, "the second route within 0.25 seconds is ignored")
			world.now += 0.3
			world.uis.InputBegan:Fire(chord("Meta"), false)
			check(#world.toggles == 2, "a later press toggles again")
			e:destroy()
		end,
	},
}
function Tests.run(package, helpers)
	local n = 0
	for _, case in ipairs(Tests.cases) do
		case[2](package, helpers, function(value, message)
			n += 1
			assert(value, case[1] .. ": " .. message)
		end)
	end
	return n
end
return Tests
