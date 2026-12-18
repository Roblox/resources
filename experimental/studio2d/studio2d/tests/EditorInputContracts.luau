--# selene: allow(shadowing)
-- The editor's key handling, with stand-ins for Roblox's input objects. These checks do not prove
-- how Studio itself delivers a key, repeats it or moves focus.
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
	return s
end
local function gui(class)
	local value = {
		ClassName = class,
		AbsoluteSize = Vector2.new(400, 300),
		InputBegan = signal(),
		InputChanged = signal(),
		DescendantAdded = signal(),
		WindowFocusReleased = signal(),
		descendants = {},
	}
	function value:IsA(kind)
		return kind == class or kind == "GuiObject"
	end
	function value:GetDescendants()
		return self.descendants
	end
	function value:SetAttribute() end
	return value
end
-- Roblox can reuse one keyboard InputObject for later presses of the same key.
local function key(name)
	return {
		KeyCode = Enum.KeyCode[name],
		UserInputType = Enum.UserInputType.Keyboard,
		UserInputState = Enum.UserInputState.Begin,
		Changed = signal(),
	}
end
local function release(input)
	input.UserInputState = Enum.UserInputState.End
	input.Changed:Fire("UserInputState")
end
local function begin(input)
	input.UserInputState = Enum.UserInputState.Begin
	input.Changed:Fire("UserInputState")
end
local function open(package, helpers, mode)
	local uis = { InputBegan = signal() }
	local Editor = helpers.loadIsolated(package.Plugin.Editor, {
		workspace = {
			GetServerTimeNow = function()
				return 0
			end,
		},
		game = helpers.game({ UserInputService = uis }),
	})
	function Editor:_mount()
		self.widget = gui("DockWidgetPluginGui")
		self.root = gui("Frame")
		self.canvas = gui("Frame")
		self.panel = gui("TextButton")
		self.root.descendants = { self.canvas, self.panel }
		self:input()
	end
	local controller = { mode = mode or "Edit" }
	function controller:status() end
	return Editor.new({}, controller), uis
end
local function walking(package, e)
	local Movement = require(package.Shared.Movement)
	local doc = { map = { view = "top", cellSize = 16 } }
	e.walk = true
	e.walkDoc = doc
	e.walkField = {
		move = function(_, x, y, dx, dy)
			return x + dx, y + dy, nil, { { x = x + dx, y = y + dy } }
		end,
	}
	e.walkBody = Movement.new(5, 5)
	e.c.project = { library = {} }
	function e.c:doc()
		return doc
	end
end
Tests.cases = {
	{
		"A reused key object begins a new press after it ends",
		function(package, helpers, check)
			local e = open(package, helpers)
			e.walk = true
			local w = key("W")
			e.canvas.InputBegan:Fire(w)
			check(e.keys.W, "the first press holds W")
			release(w)
			check(not e.keys.W, "its end clears W")
			begin(w)
			e.canvas.InputBegan:Fire(w)
			check(e.keys.W, "the same object holds W again")
			release(w)
			check(not e.keys.W and w.Changed:size() == 0, "the second end clears W and stops watching the object")
		end,
	},
	{
		"Two held keys walk diagonally after one is pressed again",
		function(package, helpers, check)
			local e = open(package, helpers)
			walking(package, e)
			local w, d = key("W"), key("D")
			e.root.InputBegan:Fire(w)
			e.canvas.InputBegan:Fire(d)
			release(d)
			begin(d)
			e.canvas.InputBegan:Fire(d)
			local x, y = e.walkBody.x, e.walkBody.y
			e:stepWalk(0.05)
			local dx, dy = e.walkBody.x - x, y - e.walkBody.y
			check(dx > 0 and dy > 0, "W and D walk up and right")
			check(math.abs(dx - dy) < 1e-9, "the diagonal is even")
		end,
	},
	{
		"One press delivered to several panels runs its shortcut once",
		function(package, helpers, check)
			local e = open(package, helpers)
			local toggles = 0
			function e:walkPreview()
				toggles += 1
				self.walk = not self.walk
			end
			local p = key("P")
			e.root.InputBegan:Fire(p)
			e.canvas.InputBegan:Fire(p)
			e.panel.InputBegan:Fire(p)
			check(toggles == 1 and e.walk, "P starts the Walk preview once")
		end,
	},
	{
		"A second P stops the Walk preview",
		function(package, helpers, check)
			local e = open(package, helpers)
			local toggles = 0
			function e:walkPreview()
				toggles += 1
				self.walk = not self.walk
			end
			local p = key("P")
			e.canvas.InputBegan:Fire(p)
			release(p)
			begin(p)
			e.canvas.InputBegan:Fire(p)
			check(toggles == 2 and not e.walk, "the second press of the same key object stops it")
		end,
	},
	{
		"A late end of an earlier press leaves the newer press held",
		function(package, helpers, check)
			local e = open(package, helpers)
			e.walk = true
			local first, second = key("W"), key("W")
			e.canvas.InputBegan:Fire(first)
			e.canvas.InputBegan:Fire(second)
			release(first)
			check(e.keys.W, "W stays held by the newer press")
			release(second)
			check(not e.keys.W, "the newer press's end clears W")
			check(first.Changed:size() == 0 and second.Changed:size() == 0, "no watch outlives its press")
		end,
	},
	{
		"A second Cmd press still makes command shortcuts",
		function(package, helpers, check)
			local e = open(package, helpers)
			local copies = 0
			function e:copyCells()
				copies += 1
			end
			function e:refresh() end
			local command, c = key("LeftSuper"), key("C")
			e.canvas.InputBegan:Fire(command)
			release(command)
			begin(command)
			e.canvas.InputBegan:Fire(command)
			check(e:modifier("command"), "Cmd is held on its second press")
			e.canvas.InputBegan:Fire(c)
			check(copies == 1 and e.c.tool == nil, "Cmd+C copies cells and does not choose the Collision tool")
		end,
	},
	{
		"Focus loss clears held keys and their watches",
		function(package, helpers, check)
			local e = open(package, helpers)
			e.walk = true
			local w, d = key("W"), key("D")
			e.canvas.InputBegan:Fire(w)
			e.canvas.InputBegan:Fire(d)
			e.widget.WindowFocusReleased:Fire()
			check(not next(e.keys), "no key stays held")
			check(w.Changed:size() == 0 and d.Changed:size() == 0, "no release watch remains")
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
