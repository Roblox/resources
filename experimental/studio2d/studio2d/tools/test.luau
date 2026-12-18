local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local H = require("./Harness")
local artifact
local selected = {}
local focused = false
local i = 1
while i <= #process.args do
	local v = process.args[i]
	if v == "--package" then
		i += 1
		artifact = assert(process.args[i], "--package requires a path")
	elseif v == "--suite" then
		i += 1
		local name = assert(process.args[i], "--suite requires a contract name")
		assert(name:match("^[%w_]+Contracts$"), "Use a contract name without a path or .luau suffix")
		assert(fs.isFile(H.root .. "/studio2d/tests/" .. name .. ".luau"), "Unknown suite: " .. name)
		selected[name .. ".luau"] = true
		focused = true
	else
		error("Unknown argument: " .. v)
	end
	i += 1
end
print("Compiled " .. H.compile() .. " modules")
local package, load, isolated = H.loadPackage(artifact)
local total = 0
local names = fs.readDir(H.root .. "/studio2d/tests")
table.sort(names)
for _, name in ipairs(names) do
	if name:match("Contracts%.luau$") and (not focused or selected[name]) then
		local source = fs.readFile(H.root .. "/studio2d/tests/" .. name)
		local environment = table.clone(H.platform)
		environment.require = load
		local suite = luau.load(source, { debugName = name, environment = environment })()
		local n = suite.run(package, { decode = H.decode, loadIsolated = isolated, game = H.game })
		total += n or 0
		print(name .. ": " .. tostring(n) .. " checks")
	end
end
print(
	"PASS "
		.. total
		.. (
			if focused
				then " focused checks; the full suite did not run"
				else " source and package checks; these do not test the plugin in Studio"
		)
)
