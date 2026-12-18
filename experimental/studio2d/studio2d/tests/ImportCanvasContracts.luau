--# selene: allow(shadowing)
-- The import canvas, with stand-ins for Studio's InputObjects. These checks do not prove how a
-- real Studio widget delivers input.
local Tests = {}
function Tests.run(package, helpers)
	local n, live = 0, 0
	local function check(value, why)
		n += 1
		assert(value, why)
	end
	local function signal()
		local listeners, s = {}, {}
		function s:Connect(fn)
			local c = { Connected = true }
			live += 1
			function c:Disconnect()
				if self.Connected then
					self.Connected = false
					live -= 1
					listeners[self] = nil
				end
			end
			listeners[c] = fn
			return c
		end
		function s:Fire(...)
			for c, fn in pairs(table.clone(listeners)) do
				if c.Connected then
					fn(...)
				end
			end
		end
		return s
	end
	local nodes = {}
	local function make(class)
		local attrs, changes = {}, {}
		local item = {
			ClassName = class,
			InputBegan = signal(),
			AbsoluteSize = Vector2.new(200, 200),
			AbsolutePosition = Vector2.zero,
			CanvasPosition = Vector2.zero,
		}
		function item:GetChildren()
			local result = {}
			for _, child in ipairs(nodes) do
				if child.Parent == self then
					table.insert(result, child)
				end
			end
			return result
		end
		function item:GetPropertyChangedSignal(key)
			changes[key] = changes[key] or signal()
			return changes[key]
		end
		function item:SetAttribute(key, value)
			attrs[key] = value
		end
		function item:GetAttribute(key)
			return attrs[key]
		end
		function item:IsA(key)
			return key == "GuiObject" and class ~= "UIStroke" or key == class
		end
		function item:Destroy()
			self.Parent = nil
		end
		table.insert(nodes, item)
		return item
	end
	local inputService, runService = { InputEnded = signal() }, { Heartbeat = signal() }
	local Canvas = helpers.loadIsolated(package.Plugin.ImportCanvas, {
		Instance = { new = make },
		game = {
			GetService = function(_, name)
				return if name == "RunService" then runService else inputService
			end,
		},
	})
	local calls, pointer, failAction = {}, Vector2.new(2, 2), false
	local e = { widget = { WindowFocusReleased = signal() }, root = make("Frame") }
	function e:run(fn)
		fn()
	end
	function e:attempt(fn, cleanup)
		local ok = pcall(fn)
		if not ok and cleanup then
			cleanup()
		end
		return ok
	end
	function e:modifier()
		return false
	end
	local c = Canvas.new(e, make("Frame"), function(action, value)
		assert(not failAction, "Cut crosses a bound part")
		table.insert(calls, { action, value })
	end)
	c.width, c.height, c.zoom = 32, 32, 2
	c.draft = {}
	c.cuts = { { id = "house", x = 2, y = 2, w = 24, h = 24, role = "objects" } }
	c.selected = { [1] = true }
	function c:pointer()
		return pointer.X, pointer.Y
	end
	local function press(x, y)
		pointer = Vector2.new(x, y)
		local input = {
			UserInputType = Enum.UserInputType.MouseButton1,
			UserInputState = Enum.UserInputState.Begin,
			Changed = signal(),
		}
		c.hit.InputBegan:Fire(input)
		return input
	end
	local function release(input, state)
		input.UserInputState = state or Enum.UserInputState.End
		input.Changed:Fire()
	end
	local input = press(26, 26)
	pointer = Vector2.new(20, 18)
	release(input)
	check(
		#calls == 1 and calls[1][1] == "resize" and calls[1][2].w == 18 and calls[1][2].h == 16,
		"Yellow handles finish via the initiating Studio InputObject without a game-wide release"
	)
	inputService.InputEnded:Fire(input)
	check(#calls == 1, "A duplicate global release cannot apply a cut twice")
	check(c.drag == nil, "Release clears the gesture")
	input = press(26, 26)
	pointer = Vector2.new(10, 15)
	local r = c:previewRect()
	check(
		r.x == 2 and r.y == 2 and r.w == 8 and r.h == 13 and c.cuts[1].w == 24,
		"The live boundary follows handles without changing the accepted cut"
	)
	release(input, Enum.UserInputState.Cancel)
	check(#calls == 1 and c.drag == nil, "Cancelled input writes no cut")
	c:setMode("draw")
	input = press(3, 4)
	pointer = Vector2.new(12, 16)
	release(input)
	check(
		#calls == 2 and calls[2][1] == "draw" and calls[2][2].w == 9 and c.mode == "select",
		"New cut draws once then returns to handle editing"
	)
	input = press(26, 26)
	e.widget.WindowFocusReleased:Fire()
	release(input)
	check(#calls == 2 and c.drag == nil, "Losing widget focus cancels and detaches the pending release")
	c:setMode("draw")
	input = press(3, 4)
	c:setMode("select")
	release(input)
	check(#calls == 2, "Switching tools cannot reinterpret an in-flight drag")
	c.draft.job = { state = "queued" }
	input = press(26, 26)
	check(c.drag == nil, "Queued imports cannot start geometry gestures")
	c.draft.job = nil
	failAction = true
	input = press(26, 26)
	pointer = Vector2.new(12, 14)
	c:draw()
	release(input)
	local stale, accepted = false, false
	for _, node in ipairs(c.outlines:GetChildren()) do
		stale = stale or node.Name == "CutPreview"
		accepted = accepted or node.Size.X.Offset == 48 and node.Size.Y.Offset == 48
	end
	check(
		#calls == 2 and not stale and accepted and c.drag == nil,
		"Rejected geometry drops the preview and restores the accepted boundary"
	)
	failAction = false
	input = press(26, 26)
	c:destroy()
	release(input)
	check(#calls == 2 and live == 0, "Closing releases every listener and cannot commit a pending drag")
	return n
end
return Tests
