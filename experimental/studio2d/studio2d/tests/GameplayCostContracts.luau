-- Cost contracts use operation counts/identity, not machine-dependent wall times.
local Tests = {}
function Tests.run(package, helpers)
	local S = package.Shared
	local U = require(S.Util)
	local M = require(S.Model)
	local Commands = require(S.Commands)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function refuses(fn, message)
		check(not pcall(fn), message)
	end
	local p = M.project()
	p.maps.room = M.newMap("room", "Room", "top", 16, 16, 16)
	p.maps.other = M.newMap("other", "Other", "top", 16, 16, 16)
	p.maps.other.map.spawns.start = { u = 1, v = 1 }
	p.library.slices.prop = {
		name = "Prop",
		kind = "decor",
		pixels = { kind = "empty", size = { w = 16, h = 16 } },
	}
	p = Commands.apply(p, {
		{
			kind = "createInstance",
			mapId = "room",
			id = "prop",
			record = {
				name = "Prop",
				u = 2,
				v = 2,
				state = "idle",
				states = {
					idle = { art = { kind = "slice", slice = "prop" } },
					active = { art = { kind = "slice", slice = "prop" } },
				},
			},
		},
	})
	U.freeze(p) -- The server fully validates its baseline before freezing it.
	local validations = 0
	local model = setmetatable({
		validate = function(...)
			validations += 1
			return M.validate(...)
		end,
	}, { __index = M })
	local scoped = helpers.loadIsolated(S.Commands, {
		require = function(module)
			return if module == S.Model then model else require(module)
		end,
	})
	local options = { gameplay = true, validated = true }
	local operations = { { kind = "setObjectTransform", mapId = "room", id = "prop", x = 60, y = 64 } }
	local nextProject = scoped.apply(p, operations, options)
	check(validations == 0, "A gameplay move must not revalidate the unchanged Library and other maps")
	check(
		nextProject.library == p.library and nextProject.maps.other == p.maps.other,
		"Gameplay shares immutable untouched owners instead of copying the whole project"
	)
	check(
		nextProject.maps.room ~= p.maps.room and p.maps.room.tileObjects.prop.u == 2,
		"Gameplay edits a detached map without changing its frozen baseline"
	)
	check(
		U.equal(nextProject, Commands.apply(p, operations, { gameplay = true })),
		"Scoped gameplay is value-equivalent to full validation"
	)
	M.validate(nextProject)
	refuses(function()
		scoped.apply(p, { { kind = "setState", mapId = "room", id = "prop", state = "missing" } }, options)
	end, "Invalid instance states still fail")
	refuses(function()
		scoped.apply(p, {
			{
				kind = "setInstance",
				mapId = "room",
				id = "prop",
				patch = {
					states = { idle = { art = { kind = "slice", slice = "missing" } } },
				},
			},
		}, options)
	end, "Changed references still validate against the Library")
	refuses(function()
		scoped.apply(p, {
			{
				kind = "setExit",
				mapId = "room",
				id = "exit",
				record = {
					u = 1,
					v = 1,
					w = 1,
					h = 1,
					mode = "walk",
					targetMap = "other",
					targetSpawn = "missing",
				},
			},
		}, options)
	end, "Scoped validation still checks destination spawns, unlike a remote projection")
	refuses(function()
		scoped.apply(p, { { kind = "setProject", patch = { startMapId = "other" } } }, options)
	end, "The scoped path refuses operations outside the gameplay command set")
	refuses(function()
		scoped.apply(U.copy(p), operations, options)
	end, "Scoped validation requires a frozen server-owned baseline")
	refuses(function()
		scoped.apply(p, operations, { validated = true })
	end, "Authoring cannot opt out of full validation")
	local encodedItems = 0
	local util = setmetatable({
		encode = function(value, ...)
			if type(value) == "table" then
				encodedItems += #value
			end
			return U.encode(value, ...)
		end,
	}, { __index = U })
	local network = helpers.loadIsolated(S.Network, {
		require = function(module)
			return if module == S.Util then util else require(module)
		end,
	})
	local clocks = {}
	for i = 1, 243 do
		clocks["animated-" .. i] = i
	end
	local pages = network.clockPages(clocks, {})
	check(
		encodedItems <= 243 * 2,
		"Clock paging encodes each entry a bounded number of times, not every growing prefix"
	)
	check(U.equal(network.readClocks(pages, helpers.decode).activations, clocks), "Clock bytes still round-trip")
	return n
end
return Tests
