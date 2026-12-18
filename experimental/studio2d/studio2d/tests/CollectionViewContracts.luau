local Tests = {}
function Tests.run(package)
	local View = require(package.Plugin.CollectionView)
	local U = require(package.Shared.Util)
	local n = 0
	local function check(value, why)
		n += 1
		assert(value, why)
	end
	local items =
		{ { id = "a", collectionId = "one" }, { id = "b", collectionId = "one" }, { id = "c", collectionId = "two" } }
	local collapsed = { one = true }
	local visible, counts = View.visible(items, collapsed, "")
	check(
		#visible == 2 and visible[1].collapsed and visible[2].id == "c",
		"Collapse keeps a heading and hides only that collection's children"
	)
	check(counts.one == 2 and counts.two == 1, "Counts describe the collection, not the filtered rows")
	check(
		#View.visible(items, collapsed, "search") == 3 and collapsed.one,
		"Search temporarily reveals children without changing expansion"
	)
	check(U.equal(items[1], { id = "a", collectionId = "one" }), "Collapse does not mutate catalog or selection")
	check(View.key({ used = true, collectionId = "one" }) == "@used", "Used-art grouping has its own disclosure state")
	check(View.settingsKey(123) ~= View.settingsKey(456), "Collection preferences are isolated by place")
	check(
		View.settingsKey(0) == nil and View.settingsKey(nil) == nil,
		"Unsaved projects do not share persistent collapse state"
	)
	return n
end
return Tests
