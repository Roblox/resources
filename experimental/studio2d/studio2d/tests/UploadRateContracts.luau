local Tests = {}
function Tests.run(package)
	local U = require(package.Shared.Util)
	local Hash = require(package.Shared.SHA256)
	local Upload = require(package.Plugin.ImportUpload)
	local now, calls, waits, count = 0, {}, 0, 0
	local function check(ok, message)
		count += 1
		assert(ok, message)
	end
	local upload = Upload.new({
		read = function() end,
		write = function() end,
		clock = function()
			return now
		end,
		wait = function(seconds)
			now += seconds
			waits += 1
		end,
	})
	local page = { member = "art.png", source = Hash.hex("source"), needed = true, parts = {} }
	for i = 1, 31 do
		table.insert(
			page.parts,
			{ id = tostring(i), rect = { x = i, y = 0, w = 1, h = 1 }, pixels = Hash.hex(tostring(i)) }
		)
	end
	local manifest = { pages = { page } }
	local creator = { type = "User", id = 1 }
	local function publish()
		table.insert(calls, now)
		return { outcome = "succeeded", image = "rbxassetid://" .. #calls }
	end
	for _ = 1, 31 do
		upload:step(manifest, creator, nil, publish)
	end
	check(calls[31] - calls[1] > 60, "The 31st native upload cannot start within a 60-second window")
	check(waits > 0 and #calls == 31, "Rate limiting yields without losing work")
	upload:step(manifest, creator, nil, publish)
	check(#calls == 31, "Complete receipts never trigger extra publishing")
	local nextManifest = U.copy(manifest)
	nextManifest.pages[1].source = Hash.hex("next source")
	local cancelled = false
	upload.io.wait = function(seconds)
		now += seconds
		cancelled = true
	end
	local result = upload:step(nextManifest, creator, nil, publish, {
		cancelled = function()
			return cancelled
		end,
	})
	check(result.status == "cancelled" and #calls == 31, "Cancel during throttling prevents the next native request")
	return count
end
return Tests
