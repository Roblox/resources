local fs = require("@lune/fs")
local luau = require("@lune/luau")
local serde = require("@lune/serde")
local roblox = require("@lune/roblox")
local process = require("@lune/process")
local task = require("@lune/task")
local H = {}
H.platform = {
	Instance = roblox.Instance,
	Enum = roblox.Enum,
	Vector2 = roblox.Vector2,
	Color3 = roblox.Color3,
	UDim2 = roblox.UDim2,
	UDim = roblox.UDim,
	task = task,
}
H.root = process.cwd:gsub("/+$", "")
assert(fs.isFile(H.root .. "/rokit.toml"), "Run from repository root")
assert(tostring(_VERSION):match("^Lune 0%.10%.5"), "Lune 0.10.5 required")
H.decode = function(bytes)
	return serde.decode("json", bytes)
end
H.encode = function(value)
	return serde.encode("json", value)
end
-- Builds the `game` that a test gives to a module. GetService returns the test's own
-- service when `services` has one for the name. For any other name it returns a stand-in
-- that fails, with the service's name, when code reads from it. A module gets its services
-- in its first lines, so a test must be able to load the module without all of them, and
-- must still fail when code uses one that the test did not supply.
function H.game(services)
	local missing = {}
	return {
		GetService = function(_, name)
			local service = services[name]
			if service ~= nil then
				return service
			end
			if not missing[name] then
				missing[name] = setmetatable({}, {
					__index = function(_, key)
						error(string.format("Unavailable source-test service %s (read .%s)", name, tostring(key)), 2)
					end,
				})
			end
			return missing[name]
		end,
	}
end
function H.loadPackage(artifact)
	local root
	local function folder(name, parent)
		local n = { Name = name, Parent = parent }
		if parent then
			parent[name] = n
		end
		function n:FindFirstChild(k)
			return self[k]
		end
		function n:WaitForChild(k)
			return assert(self[k], k .. " missing")
		end
		return n
	end
	if artifact then
		root = roblox.deserializeModel(fs.readFile(artifact))[1]
	else
		root = folder("Studio2D")
		local function scan(dir, parent)
			for _, name in ipairs(fs.readDir(dir)) do
				local path = dir .. "/" .. name
				if fs.isDir(path) then
					scan(path, folder(name, parent))
				elseif name:match("%.luau$") then
					local n = folder(name:gsub("%.luau$", ""):gsub("%.server$", ""):gsub("%.client$", ""), parent)
					n.Source = fs.readFile(path)
				end
			end
		end
		scan(H.root .. "/studio2d/src", root)
	end
	local cache = {}
	local isolated
	local function load(node)
		assert(node, "Missing required module")
		local key = if typeof(node) == "Instance" then node:GetFullName() else node
		if cache[key] then
			return cache[key]
		end
		local value = isolated(node)
		cache[key] = value
		return value
	end
	isolated = function(node, overrides)
		local env = table.clone(H.platform)
		env.script = node
		env.require = load
		env.game = H.game({
			HttpService = {
				JSONDecode = function(_, s)
					return H.decode(s)
				end,
				JSONEncode = function(_, v)
					return H.encode(v)
				end,
			},
		})
		for k, v in pairs(overrides or {}) do
			env[k] = v
		end
		return luau.load(node.Source, { debugName = node.Name, environment = env })()
	end
	return root, load, isolated
end
function H.compile(directory)
	local count = 0
	local function scan(dir)
		for _, name in ipairs(fs.readDir(dir)) do
			local path = dir .. "/" .. name
			if fs.isDir(path) then
				scan(path)
			elseif name:match("%.luau$") then
				luau.compile(fs.readFile(path))
				count += 1
			end
		end
	end
	scan(directory or H.root .. "/studio2d/src")
	return count
end
return H
