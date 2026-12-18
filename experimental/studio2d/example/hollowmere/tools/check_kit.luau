-- Offline intake check: lune run example/hollowmere/tools/check_kit.luau <dir> [settings-json]
-- Run from the repository root. Bindings are placeholders, so upload notices drop out.
local fs = require("@lune/fs")
local process = require("@lune/process")
local H = require("../../../studio2d/tools/Harness")
H.compile()
local package, load = H.loadPackage(nil)
local S, P = package.Shared, package.Plugin
local M = load(S.Model)
local Intake = load(P.Intake)

local dir = assert(process.args[1], "usage: check_kit.luau <dir> [settings-json]")
local settings = if process.args[2] then H.decode(process.args[2]) else nil
local files, bindings = {}, {}
local names = fs.readDir(dir)
table.sort(names)
for i, name in ipairs(names) do
	if name:match("%.png$") or name:match("%.kit%.json$") then
		table.insert(files, { name = name, bytes = fs.readFile(dir .. "/" .. name) })
		if name:match("%.png$") then
			bindings[name] = { image = "rbxassetid://" .. (900000 + i), confirmed = true }
		end
	end
end
local serial = 0
local plan = Intake.prepare(M.project(), files, {
	allocate = function(prefix)
		serial += 1
		return prefix .. serial
	end,
	decode = H.decode,
	settings = settings,
	bindings = bindings,
	probe = function(_, _, r)
		return { loaded = true, width = r.w, height = r.h }
	end,
})
local counts = {}
for _, issue in ipairs(plan.report.issues) do
	local key = issue.code .. (if issue.blocking then " BLOCKING " else " ") .. tostring(issue.member)
	if not counts[key] then
		counts[key] = { n = 0, message = issue.message }
	end
	counts[key].n += 1
end
for key, entry in pairs(counts) do
	print(entry.n, key, entry.message)
end
local library = plan.library or {}
local function size(t)
	local n = 0
	for _ in pairs(t or {}) do
		n += 1
	end
	return n
end
print(
	"ready",
	plan.ready,
	"pages",
	size(library.pages),
	"tiles",
	size(library.tiles),
	"slices",
	size(library.slices),
	"characters",
	size(library.characters)
)
if plan.library then
	fs.writeFile(dir .. "/../check-library.json", H.encode(plan.library))
end
