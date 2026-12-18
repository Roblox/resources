--# selene: allow(shadowing)
-- Import review's dialogs for exact values and for recovery. The import workspace has its own tests.
local Tests = {}
function Tests.run(package, helpers)
	local U = require(package.Shared.Util)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function make()
		local node = {}
		function node:Destroy()
			self.destroyed = true
		end
		return node
	end
	local function depend(module)
		if module == package.Plugin.PixelPNG then
			return {
				header = function(bytes)
					assert(bytes ~= "damaged", "Invalid PNG")
					return { width = 192, height = 160 }
				end,
			}
		elseif
			module == package.Plugin.ImportWorkflows or module == package.Plugin:FindFirstChild("ImportControls")
		then
			return helpers.loadIsolated(module, { require = depend, Instance = { new = make } })
		end
		return require(module)
	end
	local V = helpers.loadIsolated(package.Plugin.ImportView, { require = depend, Instance = { new = make } })
	V.show = V.details -- Exercise the advanced subview, not a fake native pixel workspace.
	check(type(V.configure) == "function", "Manual review exposes Tiles / Objects / Animation settings")
	local draft = {
		id = "draft",
		newImportId = "import",
		settings = { pages = {} },
		bindings = {},
		choices = {},
		members = { ["art/sheet.png"] = { bytes = "png" }, ["bad.png"] = { bytes = "damaged" } },
		plan = {
			ready = false,
			digest = "reviewed",
			library = { imports = { import = { pages = {}, names = {}, base = {} } } },
			report = {
				definitions = 0,
				conflicts = 0,
				removed = {},
				issues = {},
				facts = {},
				geometryGroups = {},
				structuredPages = {},
				gridProposals = {},
				frameProposals = {},
				animations = {},
				pageKinds = {},
				skipped = {},
			},
		},
	}
	local e = { c = { importDrafts = { draft = draft } }, actions = {}, modal = {} }
	function e:own(owner)
		self.owner = owner
	end
	function e:heading(_, title, y)
		table.insert(self.headings, title)
		return y + 28
	end
	function e:sectionButton(_, title, y, action)
		self.actions[title] = action
		return y + 32
	end
	function e:dialog(_, build)
		self.modal, self.actions, self.headings = {}, {}, {}
		build({}, function() end)
	end
	function e:draftForm(title, build)
		self.form = { fields = {}, choices = {}, actions = {}, labels = {} }
		local f = self.form
		function f:field(name, value, setter)
			self.fields[name] = { value = value, set = setter }
		end
		function f:choice(name, value, items, setter)
			self.choices[name] = {
				value = value,
				items = items,
				set = function(v)
					setter(v)
					e:draftForm(title, build)
				end,
			}
		end
		function f:toggle(name, value, setter)
			self:choice(name, value, {}, setter)
		end
		function f:label(value)
			table.insert(self.labels, value)
		end
		function f:heading(value)
			self:label(value)
		end
		function f:action(name, action)
			self.actions[name] = function()
				action(function()
					e:draftForm(title, build)
				end)
			end
		end
		function f:save(name, action)
			self.actions[name] = action
		end
		build(f)
	end
	function e.c:reviewImport(_, patch)
		self.patch = U.copy(patch)
		for key, value in pairs(patch or {}) do
			draft[key] = U.copy(value)
		end
	end
	V.configure(e, draft, "art/sheet.png")
	e.form.choices["Artwork contains"].set("animation")
	e.form.fields["Cell / frame width"].set(64)
	e.form.fields["Cell / frame height"].set(80)
	e.form.choices["Collision"].set("none")
	e.form.actions["Review these settings"]()
	local config = draft.settings.pages["art/sheet.png"]
	check(config.content == "animation" and config.mode == "grid", "Animation creates frame cuts, not tiles")
	check(
		config.grid.w == 64 and config.grid.h == 80 and config.collision == "none",
		"Reviewed dimensions and None reach the shared reader"
	)
	config.animation = {
		group = "rows",
		clips = { ["1"] = { name = "Oak", order = { 2, 1 }, durations = { 80, 120 }, loop = "pingpong" } },
	}
	V.grid(e, draft, "art/sheet.png")
	e.form.fields["Cell / frame width"].set(32)
	e.form.actions["Review these settings"]()
	check(
		draft.settings.pages["art/sheet.png"].animation.clips["1"].name == "Oak",
		"Changing grid dimensions does not silently erase clip choices"
	)
	check(draft.settings.pages["art/sheet.png"].content == "animation", "Grid edits retain the selected content kind")
	V.animation(e, draft, "art/sheet.png")
	e.form.fields["Frame order (1-based, comma-separated)"].set("2, 1, 2")
	e.form.fields["Durations in ms (comma-separated)"].set("90, 110, 90")
	e.form.actions["Review animation"]()
	config = draft.settings.pages["art/sheet.png"]
	check(U.equal(config.animation.clips["1"].order, { 2, 1, 2 }), "Manual order can repeat frames")
	check(
		U.equal(config.animation.clips["1"].durations, { 90, 110, 90 }),
		"Manual timing reaches the existing clip recipe"
	)
	V.animation(e, draft, "art/sheet.png")
	e.form.fields["Frame order (1-based, comma-separated)"].set("1,wrong")
	check(not pcall(e.form.actions["Review animation"]), "Invalid frame numbers fail before changing the draft")
	check(
		U.equal(draft.settings.pages["art/sheet.png"].animation, config.animation),
		"Invalid input leaves the reviewed draft intact"
	)
	V.animation(e, draft, "art/sheet.png")
	e.form.choices["Group frames"].set("columns")
	e.form.actions["Review animation"]()
	local grouped = draft.settings.pages["art/sheet.png"].animation
	check(
		grouped.group == "columns" and grouped.clips["1"].order == nil and grouped.clips["1"].name == nil,
		"Regrouping explicitly drops prior group-specific overrides"
	)
	V.animation(e, draft, "art/sheet.png")
	e.form.fields["Frame order (1-based, comma-separated)"].set("1,")
	check(not pcall(e.form.actions["Review animation"]), "Trailing empty CSV entries are rejected")
	V.animation(e, draft, "art/sheet.png")
	e.form.fields["Durations in ms (comma-separated)"].set("1.5")
	check(not pcall(e.form.actions["Review animation"]), "Fractional timing is rejected")
	V.binding(e, draft, "art/sheet.png")
	e.form.fields["Image asset ID"].set("  rbxassetid://12345  ")
	e.form.actions["Associate these images and check"]()
	check(
		draft.bindings["art/sheet.png"].image == "rbxassetid://12345",
		"Binding accepts pasted asset URIs and trims whitespace"
	)
	V.binding(e, draft, "art/sheet.png")
	e.form.fields["Image asset ID"].set("-1")
	check(not pcall(e.form.actions["Associate these images and check"]), "Invalid image IDs fail before draft changes")
	V.binding(e, draft, "art/sheet.png")
	e.form.choices["Binding"].set("parts")
	e.form.actions["Suggest cuts that preserve artwork"]()
	e.form.fields["Image asset ID"].set(" 12345 ")
	e.form.actions["Associate these images and check"]()
	local bound = draft.bindings["art/sheet.png"].parts
	check(bound[next(bound)].image == "rbxassetid://12345", "Part IDs use the same manual binding normalization")
	V.show(e, draft)
	local headings = table.concat(e.headings, "\n")
	check(headings:find("bad.png", 1, true) ~= nil, "A damaged PNG remains visible instead of crashing the review")
	check(e.actions["Exclude · bad.png"] ~= nil, "A damaged optional page has a corrective exclusion action")
	e.actions["Exclude · bad.png"]()
	check(draft.settings.exclude["bad.png"] == true, "Exclude is a reviewed reader setting")
	check(e.actions["Include · bad.png"] ~= nil, "Excluded pages stay visible and can be restored")
	check(e.actions["Apply import · one Undo step"] == nil, "An unready draft cannot be applied")
	check(e.actions["Back to workspace"] ~= nil, "Details return to the single Import workspace")
	e.actions["Refresh review after scene edits"]()
	check(e.c.patch.refresh == true, "Scene refresh uses the ordinary review boundary")
	draft.plan.ready = true
	V.show(e, draft)
	check(e.actions["Apply import · one Undo step"] == nil, "Details do not introduce a second Apply step")
	return n
end
return Tests
