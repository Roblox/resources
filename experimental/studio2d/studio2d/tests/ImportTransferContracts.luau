local Tests = {}
function Tests.run(package, helpers)
	local U = require(package.Shared.Util)
	local Hash = require(package.Shared.SHA256)
	local Endpoint = helpers.loadIsolated(
		package.Plugin.Endpoint,
		{ game = {
			GetService = function()
				return { EditModeActive = true }
			end,
		} }
	)
	local n, allocated, prepared, accepted = 0, 0, 0, nil
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local c = { mode = "Edit", tx = {
		id = function()
			allocated += 1
			return "input-" .. allocated
		end,
	} }
	c.startImport = function(_, files, _, _, _, _, _, options)
		prepared += 1
		accepted = files
		assert(options.requireIntent, "Transfer must ask intent before component analysis")
		return {
			id = "draft",
			plan = {
				digest = "digest",
				ready = false,
				report = {
					definitions = 0,
					conflicts = 0,
					removed = {},
					issues = {},
					pageKinds = {},
					structuredPages = {},
					upload = { pages = {}, ready = false },
				},
			},
		}
	end
	local endpoint = setmetatable({ controller = c, inputs = {} }, Endpoint)
	local first = {
		transferId = "source-test",
		batch = 1,
		rows = {
			{ command = "input_begin", file = 1, name = "art.png", bytes = 3, hash = Hash.hex("abc") },
			{ command = "input_chunk", file = 1, index = 1, hex = "616263" },
		},
	}
	local result = endpoint:transfer(first)
	check(not result.complete and allocated == 1, "A batch resolves input IDs inside the plugin")
	check(U.equal(endpoint:transfer(first), result) and allocated == 1, "Identical batch replay does not acquire twice")
	local altered = U.copy(first)
	altered.rows[2].hex = "646566"
	check(not pcall(endpoint.transfer, endpoint, altered), "Changed replay bytes are refused")
	result = endpoint:transfer({ transferId = "source-test", batch = 2, rows = { { command = "import_prepare" } } })
	check(
		result.complete and result.draft.draftId == "draft" and prepared == 1 and accepted[1].bytes == "abc",
		"Final transfer prepares exact bytes once and returns a bounded review"
	)
	check(next(endpoint.inputs) == nil, "Prepared source leaves the transport buffer")
	check(
		not pcall(
			endpoint.transfer,
			endpoint,
			{ transferId = "bad", batch = 1, rows = { { command = "import_start" } } }
		),
		"Source transport cannot publish or activate"
	)
	endpoint:transfer({ transferId = "bad", cancel = true })
	check(endpoint.transfers.bad == nil, "Explicit transfer cancellation releases failed transport state")
	return n
end
return Tests
