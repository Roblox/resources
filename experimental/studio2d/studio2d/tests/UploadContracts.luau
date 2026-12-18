local Tests = {}
function Tests.run(package)
	local U = require(package.Shared.Util)
	local Hash = require(package.Shared.SHA256)
	local Upload = require(package.Plugin.ImportUpload)
	local n = 0
	local function check(ok, message)
		n += 1
		assert(ok, message)
	end
	local function refuses(fn, message)
		check(not pcall(fn), message)
	end
	local source = { width = 1030, height = 2, pixels = buffer.create(1030 * 2 * 4) }
	for i = 0, buffer.len(source.pixels) - 1 do
		buffer.writeu8(source.pixels, i, i % 251)
	end
	local r = { x = 1018, y = 1, w = 12, h = 1 }
	local crop = Upload.pixels(source, r)
	check(
		buffer.tostring(crop) == buffer.readstring(source.pixels, (1030 + 1018) * 4, 48),
		"Parts preserve exact edge RGBA, with no resampling"
	)
	refuses(function()
		Upload.pixels(source, { x = 0, y = 0, w = 1025, h = 1 })
	end, "EditableImage part baseline remains 1024")
	local manifest = {
		digest = "reviewed-parts",
		pages = {
			{
				member = "folder/tree.png",
				pageId = "sheet-one",
				source = Hash.hex("source"),
				needed = true,
				parts = {
					{ id = "a", rect = { x = 0, y = 0, w = 4, h = 2 }, pixels = Hash.hex("a") },
					{ id = "b", rect = { x = 4, y = 0, w = 4, h = 2 }, pixels = Hash.hex("b") },
				},
			},
		},
	}
	local saved, calls, inFlight = nil, 0, 0
	local creator = { type = "User", id = 123 }
	local now = 0
	local function make()
		return Upload.new({
			clock = function()
				return now
			end,
			wait = function(seconds)
				now += seconds
			end,
			read = function()
				return U.copy(saved)
			end,
			write = function(value)
				saved = U.copy(value)
			end,
		})
	end
	local upload = make()
	local function publish()
		calls += 1
		inFlight += 1
		check(
			inFlight == 1 and saved.entries[#saved.entries].outcome == "pending",
			"Persist an in-flight receipt before publishing sequentially"
		)
		inFlight -= 1
		return { outcome = "succeeded", image = "rbxassetid://" .. (100 + calls) }
	end
	local first = upload:step(manifest, creator, nil, publish)
	check(
		first.status == "pending" and calls == 1 and first.bindings["folder/tree.png"] == nil,
		"Partial page is not bound"
	)
	local second = upload:step(manifest, creator, nil, publish)
	check(
		second.status == "complete"
			and calls == 2
			and second.bindings["folder/tree.png"].parts.b.image == "rbxassetid://102",
		"Complete page binds returned IDs automatically"
	)
	local again = make():step(manifest, creator, nil, publish)
	check(again.status == "complete" and calls == 2, "Reselection recovers successful IDs without publishing again")
	local other = make():step(manifest, { type = "Group", id = 123 }, nil, publish)
	check(other.status == "pending" and calls == 3, "Creator participates in upload identity")
	local altered = U.copy(manifest)
	altered.pages[1].parts[1].pixels = Hash.hex("changed")
	make():step(altered, creator, nil, publish)
	check(calls == 4, "Changed part pixels never reuse a prior binding")
	saved = nil
	upload = make()
	local uncertain = upload:step(manifest, creator, nil, function()
		error("response lost")
	end)
	check(
		uncertain.status == "reconcile" and uncertain.receipts[1].outcome == "uncertain",
		"Unknown engine outcome requires reconciliation"
	)
	local blocked = make():step(manifest, creator, nil, publish)
	check(blocked.status == "reconcile" and calls == 4, "Restart does not blindly retry an uncertain upload")
	local receipt = uncertain.receipts[1]
	refuses(function()
		upload:reconcile(receipt.key, "rbxassetid://901", { loaded = true, pixelsMatch = false })
	end, "A mismatching asset cannot reconcile an upload")
	upload:reconcile(receipt.key, "rbxassetid://901", { loaded = true, pixelsMatch = true, width = 4, height = 2 })
	local resumed = upload:step(manifest, creator, nil, publish)
	check(
		resumed.status == "complete" and resumed.bindings["folder/tree.png"].parts.a.image == "rbxassetid://901",
		"Verified existing asset reconciles the uncertain result"
	)
	saved = nil
	upload = make()
	local cancelled = upload:step(manifest, creator, nil, publish, {
		cancelled = function()
			return true
		end,
	})
	check(cancelled.status == "cancelled" and saved == nil, "Cancellation before publishing creates no asset")
	local stop = false
	local after = upload:step(manifest, creator, nil, function()
		stop = true
		return publish()
	end, {
		cancelled = function()
			return stop
		end,
	})
	check(
		after.status == "cancelled" and after.receipts[1].image ~= nil,
		"Cancellation during publishing retains the successful ID"
	)
	local broken = Upload.new({
		read = function()
			return nil
		end,
		write = function()
			error("settings unavailable")
		end,
	})
	local before = calls
	refuses(function()
		broken:step(manifest, creator, nil, publish)
	end, "Receipt storage failure stops publishing")
	check(calls == before, "No asset published without a durable in-flight marker")
	refuses(function()
		Upload.new({
			read = function()
				return { format = 99 }
			end,
			write = function() end,
		})
	end, "Unknown receipt storage is never discarded silently")
	return n
end
return Tests
