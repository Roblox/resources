-- Publishing/storage doubles exercise external outcomes without creating Roblox assets.
local Tests = {}
function Tests.run(package)
	local U = require(package.Shared.Util)
	local Hash = require(package.Shared.SHA256)
	local Upload = require(package.Plugin.ImportUpload)
	local n, failures = 0, {}
	local function check(value, message)
		n += 1
		if not value then
			table.insert(failures, message)
		end
	end
	local creator = { type = "User", id = 123 }
	local manifest = {
		pages = {
			{
				member = "art.png",
				source = Hash.hex("source"),
				needed = true,
				parts = { { id = "whole", rect = { x = 0, y = 0, w = 2, h = 2 }, pixels = Hash.hex("pixels") } },
			},
		},
	}
	local saved, unavailable, writes, published = nil, false, 0, 0
	local function make()
		return Upload.new({
			read = function()
				return U.copy(saved)
			end,
			write = function(value)
				writes += 1
				if unavailable then
					error("Settings unavailable")
				end
				saved = U.copy(value)
			end,
		})
	end
	local function publish()
		published += 1
		return { outcome = "succeeded", image = "rbxassetid://99" }
	end
	local service = make()
	local result = service:step(manifest, creator, nil, function()
		unavailable = true
		return publish()
	end)
	check(
		result.status == "storage-error" and result.receipts[1].image == "rbxassetid://99",
		"A post-publish storage failure still returns the successful asset ID"
	)
	check(saved.entries[1].outcome == "pending", "The durable marker remains uncertain after an unsaved outcome")
	check(not pcall(function()
		service:step(manifest, creator, nil, publish)
	end) and published == 1, "No later upload runs while a successful receipt cannot be saved")
	unavailable = false
	local restarted = make():step(manifest, creator, nil, publish)
	check(restarted.status == "reconcile" and published == 1, "Restart reconciles an unfinished durable marker")
	result = service:step(manifest, creator, nil, publish)
	check(
		result.status == "complete" and published == 1 and saved.entries[1].outcome == "succeeded",
		"Recovering settings saves the returned ID without publishing again"
	)
	local known = U.copy(saved.entries[1])
	local function fill(outcome)
		saved = { format = 1, entries = {} }
		for i = 1, Upload.limit do
			local receipt = U.copy(known)
			receipt.key = Hash.hex("old " .. i)
			receipt.outcome = outcome
			table.insert(saved.entries, receipt)
		end
	end
	fill("pending")
	local before = published
	check(
		not pcall(function()
				make():step(manifest, creator, nil, publish)
			end)
			and published == before
			and #saved.entries == Upload.limit,
		"Capacity never evicts uncertain outcomes or publishes without retention"
	)
	fill("failed")
	local allowed, recovered = pcall(function()
		return make():step(manifest, creator, nil, publish)
	end)
	check(
		allowed and recovered.status == "complete" and published == before + 1 and #saved.entries == Upload.limit,
		"Old definite failures cannot permanently prevent a permitted upload"
	)
	fill("succeeded")
	local batch = U.copy(manifest)
	batch.pages[1].parts[2] = { id = "two", rect = { x = 2, y = 0, w = 2, h = 2 }, pixels = Hash.hex("two") }
	known.key = Upload.key(batch.pages[1], batch.pages[1].parts[1], creator)
	saved.entries[1] = U.copy(known)
	local finished = make():step(batch, creator, nil, publish)
	check(
		finished.status == "complete" and finished.completed == 2,
		"Eviction preserves old successful receipts needed by the active batch"
	)
	local oversized = U.copy(manifest)
	for i = 2, 129 do
		oversized.pages[i] = U.copy(manifest.pages[1])
		oversized.pages[i].member = "art" .. i .. ".png"
	end
	before = published
	check(not pcall(function()
		make():step(oversized, creator, nil, publish)
	end) and published == before, "A batch larger than receipt capacity is refused before publishing")
	fill("uncertain")
	local reconcile = make()
	check(not pcall(function()
		reconcile:reconcile(
			saved.entries[1].key,
			"rbxassetid://99",
			{ loaded = true, width = 2, height = 2, pixelsMatch = true, fetchStatus = "Failure" }
		)
	end), "Reconciliation cannot claim readiness while the rendering fetch fails")
	assert(#failures == 0, table.concat(failures, "\n"))
	return n
end
return Tests
