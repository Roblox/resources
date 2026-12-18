local Tests = {}
function Tests.run(package)
	local U = require(package.Shared.Util)
	local Catalog = require(package.Shared.Catalog)
	local Groups = require(package.Plugin.LibraryGroups)
	local n = 0
	local function check(ok, message)
		n += 1
		assert(ok, message)
	end
	local library = {
		tiles = {},
		slices = { house = { name = "House", tags = { "Village", "Buildings" } }, tree = { name = "Oak" } },
		characters = {},
	}
	local doc = {
		map = {
			tree = { ["object/a"] = { kind = "object", id = "a" }, ["object/b"] = { kind = "object", id = "b" } },
			layers = {},
		},
		tileObjects = {
			a = { state = "idle", states = { idle = { art = { kind = "slice", slice = "house" } } } },
			b = { state = "idle", states = { idle = { art = { kind = "slice", slice = "tree" } } } },
		},
	}
	local targets = Groups.targets(library, doc, { nodes = { "object/a", "object/b", "object/a" } })
	check(#targets == 2, "Organize a canvas multiselection by unique source artwork, not placed-copy tags")
	local before = U.copy(library)
	local operations = Groups.operations(library, targets, "Village", false)
	check(
		#operations == 1 and operations[1].id == "tree",
		"Adding to a group preserves existing membership without redundant edits"
	)
	check(
		operations[1].kind == "setLibraryFacts" and operations[1].edits[1].path[1] == "tags",
		"Groups use canonical Library tag operations"
	)
	check(U.equal(before, library), "Preparing group edits never mutates source definitions")
	operations = Groups.operations(library, targets, "Village", true)
	check(
		#operations == 1 and operations[1].edits[1].value.value[1] == "Buildings",
		"Removing one group retains other tags"
	)
	local tags = Groups.tags(library)
	check(tags.Village == 1 and tags.Buildings == 1, "Group membership is derived from Library tags")
	local current = Groups.tags(library, { { kind = "slice", id = "house" } })
	check(
		current.Village == 1
			and current.Buildings == 1
			and next(Groups.tags(library, { { kind = "slice", id = "tree" } })) == nil,
		"Organize offers removal from exactly the groups its targets belong to"
	)
	local row = { id = "slc-123", name = "Blue house", group = "Cozy pack", tags = { "Village", "Buildings" } }
	check(Catalog.matches(row, "village blue"), "Search matches words across tags and names")
	check(Catalog.matches(row, "cozy"), "Search matches import collection names")
	check(not Catalog.matches(row, "cave"), "Unrelated artwork does not match")
	check(
		Catalog.matches(row, "", "Village") and not Catalog.matches(row, "", "Cave"),
		"Group filtering uses exact tag membership"
	)
	local M = require(package.Shared.Model)
	local Commands = require(package.Shared.Commands)
	local p = M.project()
	p.library.pages.atlas = { name = "Atlas", width = 16, height = 16, image = "rbxassetid://1" }
	p.library.slices.house = {
		name = "House",
		pixels = {
			kind = "crop",
			page = "atlas",
			rect = { x = 0, y = 0, w = 16, h = 16 },
			size = { w = 16, h = 16 },
			trim = { x = 0, y = 0 },
		},
	}
	local grouped =
		Commands.apply(p, Groups.operations(p.library, { { kind = "slice", id = "house" } }, "Buildings", false))
	check(
		grouped.library.slices.house.tags[1] == "Buildings",
		"Group edits pass ordinary command and model validation without a map"
	)
	check(p.library.slices.house.tags == nil, "Committed grouping leaves the prior project snapshot untouched")
	return n
end
return Tests
