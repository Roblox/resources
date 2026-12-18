-- Checks of the catalog and the forms on made-up data. They do not prove widget input in Studio itself.
local Tests = {}
function Tests.run(package)
	local U = require(package.Shared.Util)
	local M = require(package.Shared.Model)
	local Facts = require(package.Shared.Facts)
	local Catalog = require(package.Shared.Catalog)
	local Browser = require(package.Plugin.LibraryView)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function contains(choices, id)
		for _, choice in ipairs(choices) do
			if choice.value == id then
				return true
			end
		end
		return false
	end
	local p = M.project()
	p.maps.room = M.newMap("room", "Room", "top", 16, 16, 16)
	p.startMapId = "room"
	for _, id in ipairs({ "object", "frame", "inactive", "removed" }) do
		p.library.slices[id] = {
			name = "Artwork",
			pixels = { kind = "empty", size = { w = 16, h = 16 } },
		}
	end
	p.library.slices.removed.removed = true
	p.library.slices.object.clip = { frames = { { slice = "frame", ms = 100 } }, loop = "loop" }
	p.library.characters.actor = {
		name = "Actor",
		size = { w = 16, h = 16 },
		pivot = { x = 8, y = 16 },
		clips = { idle = { loop = "loop", facings = { down = { { slice = "frame", ms = 100 } } } } },
	}
	p = require(package.Shared.Commands).apply(p, {
		{
			kind = "createInstance",
			mapId = "room",
			id = "one",
			name = "One",
			art = { kind = "slice", slice = "object" },
			x = 32,
			y = 32,
		},
		{
			kind = "setInstance",
			mapId = "room",
			id = "one",
			patch = {
				states = {
					default = { art = { kind = "slice", slice = "object" } },
					alternate = { art = { kind = "slice", slice = "inactive" } },
				},
			},
		},
	})
	-- Only the source-name index is exercised here, not import activation.
	p.library.imports.source = { fileName = "Synthetic", names = {} }
	for _, id in ipairs({ "frame", "inactive", "removed" }) do
		p.library.imports.source.names[U.encode({ "source", "page.png", "frame", "actor", id })] =
			Facts.key("slice", id, {})
	end
	local c = { mode = "Edit", project = p, mapId = "room", selection = { nodes = {} } }
	function c:doc()
		return self.project.maps[self.mapId]
	end
	function c:execute()
		error("Picker presentation must not author data")
	end
	function c:browseLibrary(request)
		return Catalog.page(self.project, self.mapId, request)
	end
	local loaded
	function c:loadLibraryItem(kind, id)
		loaded = kind .. ":" .. id
	end
	local e = { c = c }
	local before = U.encode(p)
	local ordinary = Browser.choices(e, "slice")
	check(#ordinary == 2 and contains(ordinary, "object"), "Ordinary choices include whole artwork")
	check(contains(ordinary, "inactive"), "Inactive direct state frames remain selectable")
	check(not contains(ordinary, "frame"), "Clip dependencies alone do not clutter ordinary choices")
	check(not contains(ordinary, "removed"), "Ordinary choices exclude removed art")
	check(ordinary[1].label ~= ordinary[2].label, "Equal display names retain disambiguating IDs")
	check(#Browser.choices(e, "slice", false, true) == 3, "Animation choices include active frames")
	check(#Browser.choices(e, "slice", true, true) == 4, "Replace From can include removed frames")
	check(not contains(Browser.choices(e, "slice", true), "removed"), "Removed flag alone does not enable frames")
	c.mapId = nil
	check(#Browser.choices(e, "slice") == 1, "Library-only editing needs no dummy map")
	check(#Browser.choices(e, "slice", false, true) == 3, "Library-only animation retains its frame choices")
	c.mapId = "room"
	check(#Browser.choices(e, "character") == 1, "Character owner choices are unaffected")
	check(Catalog.page(p, "room", { kind = "slice" }).total == 2, "Typed catalog respects default frame filter")
	check(
		Catalog.page(p, "room", { kind = "slice", includeFrames = false }).total == 2,
		"False frame flag is honored with kind"
	)
	check(
		Catalog.page(p, "room", { kind = "slice", includeFrames = true }).total == 3,
		"Typed catalog explicitly exposes frames"
	)
	check(
		Catalog.page(p, "room", { kind = "slice", includeFrames = true, includeRemoved = true }).total == 4,
		"Catalog removed-art opt-in stays separate"
	)
	c.mode = "Play"
	local choices, total, pages = Browser.choices(e, "slice")("", 1)
	check(#choices == 2 and total == 2 and pages == 1, "Play choice provider returns filtered catalog counts")
	check(
		contains(choices, "inactive") and not contains(choices, "frame"),
		"Edit and Play agree about direct frame uses"
	)
	choices[1].prepare()
	check(loaded == "slice:" .. choices[1].value, "Selecting a Play choice loads its definition through the controller")
	choices, total = Browser.choices(e, "slice")("frame", 1)
	check(#choices == 0 and total == 0, "Search does not bypass hidden-frame policy")
	choices, total = Browser.choices(e, "slice", false, true)("frame", 1)
	check(#choices == 1 and total == 1 and choices[1].value == "frame", "Explicit frame search stays available in Play")
	c.mode = "Edit"
	-- Exercise actual workflow callers using a small form double.
	local actions, fields = {}, {}
	function e:dialog(_, build)
		actions, fields = {}, {}
		build({}, function() end)
	end
	function e:heading(_, _, y)
		return y + 30
	end
	function e:field(_, _, value, y)
		return y + 30, { Text = tostring(value) }
	end
	function e:choice(_, label, _, items, y)
		fields[label] = items
		return y + 30
	end
	function e:sectionButton(_, label, y, callback)
		actions[label] = callback
		return y + 30
	end
	local chosen
	function e:choose(_, items)
		chosen = items
	end
	e.pickLibrary = require(package.Plugin.Editor).pickLibrary
	require(package.Plugin.Workflows).extend(e, {
		text = function()
			return {}
		end,
	})
	e:clipDialog({ kind = "slice", id = "object" })
	check(contains(fields.Artwork, "frame"), "Animation workflow explicitly requests frames")
	e:characterDialog()
	actions["Choose the first frame…"]()
	check(contains(chosen, "frame"), "Character creation explicitly requests first-frame choices")
	e:replaceDialog({ kind = "slice", id = "object" })
	check(
		contains(fields.From, "frame") and contains(fields.From, "removed"),
		"Replace From exposes frame and tombstone targets"
	)
	check(
		not contains(fields.To, "frame") and not contains(fields.To, "removed"),
		"Replace To remains an ordinary active-art picker"
	)
	check(U.encode(p) == before, "Browsing and opening forms write no authored facts")
	return n
end
return Tests
