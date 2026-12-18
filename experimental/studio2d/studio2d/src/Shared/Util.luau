-- Helpers that use no Roblox service: copy, freeze and compare values, check numbers and names,
-- encode JSON in one fixed form, and work out and apply the difference between two values.
local U = {}
local immutable = setmetatable({}, { __mode = "k" })

-- Cache only proven deep immutability. table.freeze alone is shallow; mutable
-- descendants, metatables and cycles must never admit an identity-based cache hit.
function U.immutable(value, visiting)
	if type(value) ~= "table" then
		return true
	end
	if immutable[value] then
		return true
	end
	if not table.isfrozen(value) or getmetatable(value) ~= nil then
		return false
	end
	visiting = visiting or {}
	if visiting[value] then
		return false
	end
	visiting[value] = true
	for key, child in pairs(value) do
		if not U.immutable(key, visiting) or not U.immutable(child, visiting) then
			visiting[value] = nil
			return false
		end
	end
	visiting[value] = nil
	immutable[value] = true
	return true
end

function U.copy(value)
	if type(value) ~= "table" then
		return value
	end
	local result = {}
	for k, v in pairs(value) do
		result[k] = U.copy(v)
	end
	return result
end

function U.freeze(value)
	if type(value) == "table" and not table.isfrozen(value) then
		for _, v in pairs(value) do
			U.freeze(v)
		end
		table.freeze(value)
	end
	return value
end

function U.equal(a, b)
	if rawequal(a, b) then
		return true
	end
	if type(a) ~= type(b) then
		return false
	end
	if type(a) ~= "table" then
		return a == b
	end
	for k, v in pairs(a) do
		if not U.equal(v, b[k]) then
			return false
		end
	end
	for k in pairs(b) do
		if a[k] == nil then
			return false
		end
	end
	return true
end

function U.keys(t)
	local keys = {}
	for k in pairs(t) do
		table.insert(keys, k)
	end
	table.sort(keys)
	return keys
end

function U.count(t)
	local n = 0
	for _ in pairs(t) do
		n += 1
	end
	return n
end

function U.finite(n)
	return type(n) == "number" and n == n and math.abs(n) < math.huge
end
function U.integer(n, lo, hi)
	return U.finite(n) and n % 1 == 0 and n >= lo and n <= hi
end
function U.id(s)
	return type(s) == "string" and #s >= 1 and #s <= 128 and not s:find("[^A-Za-z0-9_.-]")
end
function U.label(s)
	return type(s) == "string" and #s >= 1 and #s <= 128 and not s:find("[%c]") and utf8.len(s) ~= nil
end
function U.key(u, v)
	return tostring(u) .. ":" .. tostring(v)
end
function U.cell(key)
	if type(key) ~= "string" then
		return nil
	end
	local a, b = key:match("^(-?%d+):(-?%d+)$")
	if not a then
		return nil
	end
	local u, v = tonumber(a), tonumber(b)
	if U.key(u, v) ~= key then
		return nil
	end
	return u, v
end

function U.fields(value, allowed, where)
	assert(type(value) == "table", where .. " must be a record")
	for k in pairs(value) do
		assert(allowed[k], where .. ": unknown field " .. tostring(k))
	end
end

function U.set(words)
	local out = {}
	for word in words:gmatch("%S+") do
		out[word] = true
	end
	return out
end

function U.list(t, min, max, where)
	assert(type(t) == "table", where .. " must be a list")
	local n = #t
	assert(n >= min and n <= max and U.count(t) == n, where .. " has an invalid length")
	for i = 1, n do
		assert(t[i] ~= nil, where .. " must be dense")
	end
	return n
end

local escapes =
	{ ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
function U.quote(s)
	assert(utf8.len(s), "JSON contains invalid UTF-8")
	return '"'
		.. s:gsub('[%z\1-\31\\"]', function(c)
			return escapes[c] or string.format("\\u%04x", string.byte(c))
		end)
		.. '"'
end

function U.encode(value)
	local visiting = {}
	local function emit(v, depth)
		assert(depth <= 64, "JSON nesting exceeds 64")
		local kind = type(v)
		if kind == "string" then
			return U.quote(v)
		end
		if kind == "boolean" then
			return if v then "true" else "false"
		end
		if kind == "number" then
			assert(U.finite(v), "JSON requires finite numbers")
			return if v == 0 then "0" else string.format("%.17g", v)
		end
		assert(kind == "table" and not visiting[v], "JSON must be acyclic data")
		visiting[v] = true
		local parts = {}
		if #v > 0 then
			U.list(v, 1, 1000000, "JSON array")
			for _, entry in ipairs(v) do
				table.insert(parts, emit(entry, depth + 1))
			end
			visiting[v] = nil
			return "[" .. table.concat(parts, ",") .. "]"
		end
		for _, k in ipairs(U.keys(v)) do
			assert(type(k) == "string", "JSON object keys must be strings")
			table.insert(parts, U.quote(k) .. ":" .. emit(v[k], depth + 1))
		end
		visiting[v] = nil
		return "{" .. table.concat(parts, ",") .. "}"
	end
	return emit(value, 0)
end

function U.presence(value)
	return if value == nil then { present = false } else { present = true, value = U.copy(value) }
end

function U.get(root, path)
	local value = root
	for _, k in ipairs(path) do
		if type(value) ~= "table" then
			return nil
		end
		value = value[k]
	end
	return value
end

function U.put(root, path, presence)
	assert(#path > 0, "Cannot replace the project root")
	local owner = root
	for i = 1, #path - 1 do
		assert(type(owner[path[i]]) == "table", "Delta parent disappeared")
		owner = owner[path[i]]
	end
	owner[path[#path]] = if presence.present then U.copy(presence.value) else nil
end

function U.diff(before, after, prefix, output)
	prefix, output = prefix or {}, output or {}
	if U.equal(before, after) then
		return output
	end
	local dictionaries = type(before) == "table" and type(after) == "table" and #before == 0 and #after == 0
	if dictionaries and before.kind == after.kind and before.shape == after.shape and before.mode == after.mode then
		local keys = {}
		for k in pairs(before) do
			keys[k] = true
		end
		for k in pairs(after) do
			keys[k] = true
		end
		for _, k in ipairs(U.keys(keys)) do
			local path = table.clone(prefix)
			table.insert(path, k)
			U.diff(before[k], after[k], path, output)
		end
	else
		table.insert(output, { path = table.clone(prefix), before = U.presence(before), after = U.presence(after) })
	end
	return output
end

function U.applyDelta(root, delta, inverse)
	for _, change in ipairs(delta) do
		local expected = if inverse then change.after else change.before
		assert(
			U.equal(U.presence(U.get(root, change.path)), expected),
			"Conflict at " .. table.concat(change.path, "/")
		)
	end
	local result = U.copy(root)
	for _, change in ipairs(delta) do
		U.put(result, change.path, if inverse then change.before else change.after)
	end
	return result
end

function U.round(n)
	return math.floor(n * 1024 + 0.5) / 1024
end
function U.rotation(n)
	return ((n or 0) + 180) % 360 - 180
end
function U.slug(name)
	return (name:lower():gsub("[^a-z0-9_-]+", "-"):sub(1, 80):gsub("^-+", ""):gsub("-+$", ""))
end
function U.unique(prefix, name, records)
	local slug = U.slug(name)
	if slug == "" then
		slug = "slice"
	end
	local base, id, n = prefix .. slug, prefix .. slug, 1
	while records[id] do
		n += 1
		id = base .. "-" .. n
	end
	return id
end

return U
