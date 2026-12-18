-- Keeps what an import review has worked out from its picked files: the decoded images and the
-- results made from them. Each one is computed once for a review.
local U = require(script.Parent.Parent.Shared.Util)
local PNG = require(script.Parent.PixelPNG)
local DecodedImages = require(script.Parent.DecodedImages)
local Analysis = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Analysis.__index = Analysis
function Analysis.new(members)
	return setmetatable(
		{ members = members, images = DecodedImages.new(), results = {}, order = {}, bytes = 0 },
		Analysis
	)
end
function Analysis:image(member, step)
	return self.images:get(member, function()
		return PNG.decode(assert(self.members[member], "Missing source image").bytes, step)
	end)
end
function Analysis:get(key, make)
	local entry = self.results[key]
	if entry then
		return U.copy(entry.value)
	end
	local value = make()
	-- Analysis may yield through image decoding; a completed result wins.
	entry = self.results[key]
	if entry then
		return U.copy(entry.value)
	end
	local bytes = #U.encode(value)
	if bytes <= 8 * 1024 * 1024 then
		while #self.order >= 1024 or self.bytes + bytes > 8 * 1024 * 1024 do
			local old = table.remove(self.order, 1)
			self.bytes -= self.results[old].bytes
			self.results[old] = nil
		end
		self.results[key] = { value = U.copy(value), bytes = bytes }
		table.insert(self.order, key)
		self.bytes += bytes
	end
	return value
end
return Analysis
