-- Splits a large message into parts of at most 8,000 bytes, with a hash, and puts the parts
-- together again. The plugin's bridge between Edit and a play test uses it.
local Hash = require(script.Parent.SHA256)
local U = require(script.Parent.Util)
local Framing = { chunkBytes = 8000, maxBytes = 4 * 1024 * 1024 }
function Framing.split(bytes, id)
	assert(#bytes <= Framing.maxBytes, "Bridge payload exceeds 4 MiB")
	local chunks = {}
	local start = 1
	while start <= #bytes do
		local last = math.min(start + Framing.chunkBytes - 1, #bytes)
		while last < #bytes and bytes:byte(last + 1) >= 128 and bytes:byte(last + 1) < 192 do
			last -= 1
		end
		table.insert(chunks, bytes:sub(start, last))
		start = last + 1
	end
	if #chunks == 0 then
		chunks = { "" }
	end
	local hash = Hash.hex(bytes)
	local parts = {}
	for index, chunk in ipairs(chunks) do
		parts[index] = { id = id, index = index, count = #chunks, bytes = #bytes, hash = hash, chunk = chunk }
	end
	return parts
end
function Framing.accept(state, part)
	assert(
		type(part.id) == "string"
			and #part.id <= 128
			and U.integer(part.count, 1, 525)
			and U.integer(part.index, 1, part.count)
			and U.integer(part.bytes, 0, Framing.maxBytes),
		"Invalid bridge frame"
	)
	assert(
		type(part.chunk) == "string"
			and #part.chunk <= Framing.chunkBytes
			and type(part.hash) == "string"
			and #part.hash == 64,
		"Invalid bridge chunk"
	)
	if not state.id then
		state.id = part.id
		state.count = part.count
		state.bytes = part.bytes
		state.hash = part.hash
		state.chunks = {}
		state.received = 0
	end
	assert(
		state.id == part.id and state.count == part.count and state.bytes == part.bytes and state.hash == part.hash,
		"Mixed bridge frames"
	)
	if state.chunks[part.index] then
		assert(state.chunks[part.index] == part.chunk, "Conflicting duplicate bridge frame")
	else
		state.chunks[part.index] = part.chunk
		state.received += 1
	end
	if state.received == state.count then
		local bytes = table.concat(state.chunks)
		assert(#bytes == state.bytes and Hash.hex(bytes) == state.hash, "Incomplete or damaged bridge payload")
		return bytes
	end
	return nil
end
return Framing
