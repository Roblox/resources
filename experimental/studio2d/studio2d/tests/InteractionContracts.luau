local Tests = {}
function Tests.run(package)
	local S = package.Shared

	local M = require(S.Model)
	local Commands = require(S.Commands)
	local I = require(S.Interactions)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local p = M.project()
	p.maps.room = M.newMap("room", "Room", "top", 16, 16, 16)
	p.startMapId = "room"
	p.library.slices.prop = { name = "Prop", kind = "decor", pixels = { kind = "empty", size = { w = 16, h = 16 } } }
	p = Commands.apply(p, {
		{ kind = "createInstance", mapId = "room", id = "a", art = { kind = "slice", slice = "prop" }, x = 64, y = 64 },
		{ kind = "createInstance", mapId = "room", id = "b", art = { kind = "slice", slice = "prop" }, x = 96, y = 64 },
	})
	local doc = p.maps.room
	local function binding(id, objectId, patch)
		local value = {
			objectId = objectId,
			trigger = "interact",
			actions = {
				{ kind = "show", objectId = objectId, visible = false },
			},
		}
		for k, v in pairs(patch or {}) do
			value[k] = v
		end
		doc.map.bindings[id] = value
	end
	binding("z", "a")
	binding("a", "a")
	binding("b", "b")
	local selected = I.choose(doc, { x = 5, y = 4 }, {}, {})
	check(
		selected.id == "a" and selected.bindingId == "a",
		"Equal distance chooses stable object ID then one stable binding ID"
	)
	selected = I.choose(doc, { x = 5.5, y = 4 }, {}, {})
	check(selected.id == "b", "Distance wins before stable IDs")
	doc.map.bindings.a.once = true
	selected = I.choose(doc, { x = 4, y = 4 }, {}, { a = true })
	check(selected.bindingId == "z", "Completed once binding is ineligible")
	doc.map.bindings.z.requiresState = "open"
	check(
		I.choose(doc, { x = 4, y = 4 }, {}, { a = true }) == nil,
		"State and once filters cannot produce an ineligible target"
	)
	selected = I.choose(doc, { x = 4, y = 4 }, { a = { callback = true } }, { a = true })
	check(selected.id == "a" and not selected.bindingId, "A callback remains independently eligible")
	doc.tileObjects.a.hidden = true
	check(
		I.choose(doc, { x = 4, y = 4 }, { a = { callback = true } }, { a = true }) == nil,
		"Gameplay-hidden targets have no interaction"
	)
	doc.tileObjects.a.hidden = nil
	doc.map.tree["object/a"].visible = false
	check(
		I.choose(doc, { x = 4, y = 4 }, { a = { callback = true } }, { a = true }).id == "a",
		"Editor eye does not change gameplay eligibility"
	)
	doc.map.exits.free = { u = 5, v = 4, w = 1, h = 1, mode = "interact", targetMap = "room", targetSpawn = "entry" }
	doc.map.exits.attached =
		{ u = 5, v = 4, w = 1, h = 1, mode = "interact", objectId = "b", targetMap = "room", targetSpawn = "entry" }
	selected = I.choose(doc, { x = 5, y = 4 }, {}, {}, "a")
	check(selected.id == "a" and not selected.exitId, "Requested object excludes nearby callbacks and exits")
	selected = I.choose(doc, { x = 5, y = 4 }, {}, {}, "b")
	check(selected.id == "b" and selected.exitId == "attached", "Requested object may activate its own attached exit")
	selected = I.choose(doc, { x = 5, y = 4 }, {}, {})
	check(selected.kind == "exit" and selected.id == "free", "Unattached exits participate by trigger distance")
	doc.tileObjects.b.u = 4
	doc.tileObjects.b.dx = -8 -- same feet as the unattached exit edge
	selected = I.choose(doc, { x = 4, y = 4 }, { a = { callback = true } }, {})
	check(selected.id == "a", "Stable target ID breaks equal object ties")
	doc.map.exits.free.enabled = false
	doc.map.exits.attached.enabled = false
	check(I.choose(doc, { x = 10, y = 10 }, {}, {}) == nil, "Disabled exits and distant objects are ineligible")
	local ops = I.operations(doc, doc.map.bindings.b)
	check(
		#ops == 1 and ops[1].id == "b" and ops[1].patch.hidden == true,
		"Binding actions produce one atomic command list"
	)
	return n
end
return Tests
