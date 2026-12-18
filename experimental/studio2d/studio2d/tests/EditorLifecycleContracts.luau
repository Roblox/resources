--# selene: allow(shadowing)
-- Makes the editor's steps fail on purpose and checks what each failure leaves behind. The GUI is
-- a stand-in, so these checks do not prove input or drawing in Studio itself.
local Tests = {}
function Tests.run(package, helpers)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function refuses(callback, message)
		check(not pcall(callback), message)
	end
	local connected = 0
	local function signal()
		local listeners = {}
		local s = {}
		function s:Connect(callback)
			local connection = { Connected = true }
			connected += 1
			function connection:Disconnect()
				if self.Connected then
					self.Connected = false
					connected -= 1
					listeners[self] = nil
				end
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
		function s:Close()
			for connection in pairs(table.clone(listeners)) do
				connection:Disconnect()
			end
		end
		return s
	end
	local allocated, badProperty = {}, nil
	local pointer = Vector2.new(1, 1)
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
			if self.destroyed then
				return
			end
			for _, child in ipairs(self:GetChildren()) do
				child:Destroy()
			end
			self.InputBegan:Close()
			self.InputChanged:Close()
			self.DescendantAdded:Close()
			self.WindowFocusReleased:Close()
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
		function fields:GetPropertyChangedSignal()
			return signal()
		end
		function fields:GetRelativeMousePosition()
			return pointer
		end
		value = setmetatable({}, {
			__index = fields,
			__newindex = function(_, key, item)
				assert(key ~= badProperty, "Injected property failure")
				fields[key] = item
				if key == "Parent" and item then
					table.insert(item.children, value)
				end
			end,
		})
		table.insert(allocated, value)
		return value
	end
	local rendererReleases = 0
	local editor = helpers.loadIsolated(package.Plugin.Editor, {
		Instance = { new = make },
		DockWidgetPluginGuiInfo = {
			new = function()
				return {}
			end,
		},
		require = function(module)
			if module == package.Runtime.Renderer then
				return {
					new = function()
						return {
							destroy = function()
								rendererReleases += 1
							end,
						}
					end,
				}
			end
			return require(module)
		end,
	})
	local realInput = editor.input
	local controller = { package = {
		GetAttribute = function()
			return "source"
		end,
	} }
	local listenerReleases = 0
	function controller:onChange()
		return function()
			listenerReleases += 1
		end
	end
	local plugin = {
		CreateDockWidgetPluginGui = function()
			return make("DockWidgetPluginGui")
		end,
		GetSetting = function() end,
	}
	badProperty = "BackgroundColor3"
	refuses(function()
		editor.new(plugin, controller)
	end, "Failed GUI properties abort editor construction")
	check(
		#allocated == 2 and allocated[1].destroyed and allocated[2].destroyed,
		"An unparented failed node and its widget are released"
	)
	badProperty = nil
	allocated = {}
	editor.input = function(self)
		table.insert(self.connections, signal():Connect(function() end))
		error("Injected input setup failure")
	end
	refuses(function()
		editor.new(plugin, controller)
	end, "Failed input setup aborts editor construction")
	for _, item in ipairs(allocated) do
		check(item.destroyed, "Partial editor children release after construction failure")
	end
	check(connected == 0 and rendererReleases == 1 and listenerReleases == 1, "Partial editor resources release once")
	check(controller.onReview == nil and controller.onPlay == nil, "Failed editor callbacks do not retain the editor")
	editor.button = function(_, parent, title, _, _, callback)
		local button = make("TextButton")
		button.Parent, button.Text, button.OnClick = parent, title, callback
		return button
	end
	editor.sectionButton = function() end
	local e = setmetatable({ root = make("Frame"), widget = make("DockWidgetPluginGui"), c = {} }, editor)
	local cleaned = 0
	refuses(function()
		e:dialog(
			"Failed",
			function()
				error("Injected dialog failure")
			end,
			nil,
			nil,
			function()
				cleaned += 1
			end
		)
	end, "A failed dialog builder propagates its error")
	check(cleaned == 1 and e.modal == nil and e.modalCleanup == nil, "A failed dialog releases its registered cleanup")
	e:closeDialog()
	check(cleaned == 1, "Closing an already failed dialog cannot clean it twice")
	refuses(function()
		e:dialog(
			"Old",
			function()
				e:dialog("New", function() end, nil, nil, function()
					cleaned += 1
				end)
				error("Old builder resumed")
			end,
			nil,
			nil,
			function()
				cleaned += 1
			end
		)
	end, "An obsolete builder can fail after another dialog opens")
	check(
		cleaned == 2 and e.modal ~= nil and not e.modal.destroyed,
		"An old builder failure leaves the new dialog and cleanup intact"
	)
	e:closeDialog()
	check(cleaned == 3 and connected == 0, "The newer dialog releases its own resources once")
	-- Recovery lists each backup's effect and restores only the reviewed backup.
	local recorded, restored = {}, nil
	editor.sectionButton = function(_, _, title, y, callback)
		table.insert(recorded, { title = title, callback = callback })
		return y + 34
	end
	e.c = {
		mode = "Edit",
		problem = "Missing storage header: map Maps/room has 2 entries but no Maps/room/Metadata",
		storage = {
			pending = function()
				return nil
			end,
		},
		recoveryReview = function()
			return {
				manifest = "reviewed-manifest",
				outsideUndo = "DeleteSelectedAction",
				backups = {
					{
						id = "tx-new",
						createdAt = 2,
						restorable = true,
						removes = { count = 1, paths = { "Maps/room/Layers/upper/Metadata" } },
						restores = { count = 1, paths = { "Maps/room/Metadata" } },
						changes = { count = 0, paths = {} },
					},
					{ id = "tx-old", createdAt = 1, restorable = false, problem = "Recovery preimage is damaged" },
				},
			}
		end,
		restoreBackup = function(_, id, expected)
			restored = { id = id, expected = expected }
		end,
	}
	local function shown(text)
		for _, item in ipairs(e.modal:GetDescendants()) do
			if type(item.Text) == "string" and item.Text:find(text, 1, true) then
				return true
			end
		end
		return false
	end
	e:recoveryDialog()
	check(
		shown("DeleteSelectedAction")
			and shown("Removes 1, puts back 1, changes 0 entries")
			and shown("Cannot restore: Recovery preimage is damaged"),
		"Recovery lists each backup's effect and names an outside undo step"
	)
	local reviewButton = recorded[#recorded]
	check(
		#recorded == 1 and reviewButton.title == "Review restore…",
		"Only a restorable backup offers a reviewed restore"
	)
	reviewButton.callback()
	check(
		shown("Maps/room/Metadata") and shown("Maps/room/Layers/upper/Metadata"),
		"The restore review names the entries it puts back and removes"
	)
	local confirm = recorded[#recorded]
	check(confirm.title == "Restore this backup" and restored == nil, "Reviewing a restore writes nothing")
	confirm.callback()
	check(
		restored and restored.id == "tx-new" and restored.expected == "reviewed-manifest" and e.modal == nil,
		"Restore uses the reviewed backup and manifest, then closes"
	)
	check(connected == 0, "Recovery dialogs release their listeners")
	-- Pointer input anywhere in the editor clears Studio's selection; keys do not.
	local guarded = 0
	local guardEditor = setmetatable({
		root = make("Frame"),
		widget = make("DockWidgetPluginGui"),
		canvas = make("Frame"),
		connections = {},
		keys = {},
		seenInputs = {},
		c = {
			mode = "Edit",
			guardStudioSelection = function()
				guarded += 1
			end,
			status = function() end,
		},
	}, editor)
	guardEditor.canvas.Parent = guardEditor.root
	realInput(guardEditor)
	local panel = make("Frame")
	panel.Parent = guardEditor.root
	guardEditor.root.DescendantAdded:Fire(panel)
	local function press(target, kind, key)
		target.InputBegan:Fire({
			UserInputType = kind,
			UserInputState = Enum.UserInputState.Begin,
			KeyCode = key,
			Changed = signal(),
		})
	end
	press(guardEditor.canvas, Enum.UserInputType.MouseButton1)
	check(guarded == 1, "A canvas click clears Studio's selection before any shortcut")
	press(panel, Enum.UserInputType.MouseButton2)
	check(guarded == 2, "A click on an editor panel clears Studio's selection")
	press(guardEditor.canvas, Enum.UserInputType.Keyboard, Enum.KeyCode.Q)
	check(guarded == 2, "A key press does not touch Studio's selection")
	for _, connection in pairs(guardEditor.keyConnections or {}) do
		connection:Disconnect()
	end
	for _, connection in ipairs(guardEditor.connections) do
		connection:Disconnect()
	end
	guardEditor.root:Destroy()
	guardEditor.widget:Destroy()
	-- The outside-change notice offers Continue only when the store still reads.
	local acknowledged = 0
	recorded = {}
	e.c = {
		mode = "Edit",
		acknowledgeOutside = function()
			acknowledged += 1
		end,
		storage = {
			pending = function()
				return nil
			end,
		},
	}
	local notice = "The saved project changed outside Studio2D: Removed Maps/room/Metadata. Press Cmd+Z once now"
	e:outsideDialog({ message = notice, readable = true })
	check(
		shown("Removed Maps/room/Metadata") and e.outsideModal == e.modal,
		"The outside-change notice names the change"
	)
	check(recorded[#recorded].title == "Continue editing", "A readable store offers Continue editing")
	recorded[#recorded].callback()
	check(acknowledged == 1 and e.modal == nil, "Continue editing acknowledges once and closes")
	e:outsideDialog({ message = notice, readable = false })
	check(
		recorded[#recorded].title == "Recovery…" and acknowledged == 1,
		"An unreadable store offers Recovery, not Continue"
	)
	e:closeDialog()
	check(connected == 0, "Outside-change notices release their listeners")
	editor.sectionButton = function() end
	e.c = {}
	e.destroyed = true
	local count = #allocated
	e:dialog(
		"Closed",
		function()
			error("Must not build")
		end,
		nil,
		nil,
		function()
			cleaned += 1
		end
	)
	check(
		cleaned == 4 and #allocated == count,
		"Closed editors release supplied preview resources without allocating GUI"
	)
	e.destroyed = false
	local imageReleases, previewAction, failContent = 0, nil, false
	local heartbeat = signal()
	local workflow = helpers.loadIsolated(package.Plugin.ImportWorkflows, {
		Instance = { new = make },
		Content = {
			fromObject = function()
				assert(not failContent, "Injected image binding failure")
				return {}
			end,
		},
		game = helpers.game({ RunService = { Heartbeat = heartbeat } }),
		require = function(module)
			if module == package.Plugin.IntakeAdapter then
				return {
					preview = function()
						if previewAction then
							previewAction()
						end
						return {
							Destroy = function()
								imageReleases += 1
							end,
						}, 16, 16
					end,
				}
			end
			return require(module)
		end,
	})
	local view = {}
	workflow.extend(view)
	local draft, cuts = { members = { page = {} } }, { rectangles = {}, selected = {} }
	previewAction = function()
		e.destroyed = true
	end
	view.page(e, draft, "page", cuts)
	check(imageReleases == 1 and e.modal == nil, "A preview resumed after unload releases its image")
	previewAction, e.destroyed, failContent = nil, false, true
	refuses(function()
		view.page(e, draft, "page", cuts)
	end, "Failed image binding aborts the preview")
	check(
		imageReleases == 2 and e.modal == nil and #e.root:GetChildren() == 0,
		"Failed image binding releases its image and partial GUI"
	)
	failContent = false
	view.page(e, draft, "page", cuts)
	local mode, hit
	for _, child in ipairs(e.modal:GetDescendants()) do
		if child.Text == "Mode: select a cut" then
			mode = child
		end
		if child.ClassName == "TextButton" and child.Text == "" then
			hit = child
		end
	end
	assert(mode and hit, "mode and hit")
	mode.OnClick()
	local steady = connected
	for _ = 1, 50 do
		pointer = Vector2.new(10, 10)
		local input = {
			UserInputType = Enum.UserInputType.MouseButton1,
			UserInputState = Enum.UserInputState.Begin,
			Changed = signal(),
		}
		hit.InputBegan:Fire(input)
		check(connected == steady + 2, "Only the current cut gesture holds movement/release listeners")
		pointer = Vector2.new(90, 90)
		input.UserInputState = Enum.UserInputState.End
		input.Changed:Fire()
		check(connected == steady, "Finished cut gestures retain no input listeners")
	end
	local input = {
		UserInputType = Enum.UserInputType.MouseButton1,
		UserInputState = Enum.UserInputState.Begin,
		Changed = signal(),
	}
	hit.InputBegan:Fire(input)
	e.widget.WindowFocusReleased:Fire()
	input.UserInputState = Enum.UserInputState.End
	input.Changed:Fire()
	check(#cuts.rectangles == 50 and connected == steady, "Focus loss cancels the cut without changing its geometry")
	e:closeDialog()
	e:closeDialog()
	check(imageReleases == 3 and connected == 0, "Preview close releases the image and all remaining listeners once")
	e.root:Destroy()
	e.widget:Destroy()
	return n
end
return Tests
