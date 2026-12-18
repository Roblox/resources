-- Exercise the actual Editor.refresh decision without constructing native GUI.
local Tests = {}
function Tests.run(package, helpers)
	local Editor = helpers.loadIsolated(package.Plugin.Editor, {})
	local n, builds = 0, 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local doc = { tileObjects = {}, map = { layers = { floor = { tiles = {} } } } }
	local c = { project = { libraryRevision = 1 }, mapId = "map", tab = "Objects", tool = "move", mode = "Edit" }
	function c:doc()
		return doc
	end
	local e = setmetatable({ c = c, status = {} }, Editor)
	for _, name in ipairs({ "toolPanel", "options", "treePanel", "properties", "updateStatus", "contextBar", "draw" }) do
		e[name] = function() end
	end
	function e:libraryPanel()
		builds += 1
	end
	local function refresh(expected, message, kind)
		e:refresh(kind or "map", true)
		check(builds == expected, message)
	end
	refresh(1, "Initial Library view is built")
	doc.tileObjects.first = { u = 0, states = { idle = { art = { kind = "slice", slice = "a" } } } }
	refresh(2, "Map placement refreshes Used on this map without changing Library revision")
	doc.tileObjects.first.u = 3
	refresh(2, "Unrelated transform still skips Library rebuild")
	doc.tileObjects.second = { states = { idle = { art = { kind = "slice", slice = "a" } } } }
	refresh(2, "A second use of the same art does not rebuild the panel")
	doc.tileObjects.first = nil
	refresh(2, "Removing one copy with another remaining keeps the same usage set")
	doc.tileObjects.second.states.inactive = { art = { kind = "slice", slice = "frame" } }
	refresh(3, "An inactive direct frame reference refreshes frame-only visibility")
	doc.tileObjects.second.states.inactive = nil
	refresh(4, "Removing the last direct frame use refreshes visibility")
	doc.map.layers.floor.tiles["0:0"] = { definitionId = "tile", terrainId = "road" }
	refresh(5, "Painted tile and terrain-set usage refresh the Library")
	doc.map.layers.floor.tiles["0:0"].terrainId = "water"
	refresh(6, "Terrain identity matters even when its chosen tile is unchanged")
	doc.map.layers.floor.tiles = {}
	refresh(7, "Erasing the last tile use refreshes grouping")
	doc.tileObjects.second = nil
	refresh(8, "Deleting the last object use refreshes grouping")
	c.project.libraryRevision += 1
	refresh(9, "Library changes still invalidate the view")
	refresh(10, "Image readiness still invalidates the view", "images")
	e:refresh()
	check(builds == 11, "Explicit UI refresh is never suppressed")
	c.mapId, doc = nil, nil
	refresh(12, "Library-only mode has an empty usage set and no dummy map")
	refresh(12, "Unchanged Library-only view is reusable")
	return n
end
return Tests
