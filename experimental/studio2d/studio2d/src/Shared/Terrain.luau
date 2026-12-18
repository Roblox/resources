-- Terrain painting: picks the tile variant for a cell from which of its eight neighbours hold the
-- same terrain.
local T = require(script.Parent.Transform)
local Terrain = {}
local offsets = {
	{ 0, -1, 1 },
	{ 1, 0, 2 },
	{ 0, 1, 4 },
	{ -1, 0, 8 },
	{ 1, -1, 16 },
	{ 1, 1, 32 },
	{ -1, 1, 64 },
	{
		-1,
		-1,
		128,
	},
}
function Terrain.normalize(mask)
	for _, rule in ipairs({ { 16, 1, 2 }, { 32, 2, 4 }, { 64, 4, 8 }, { 128, 8, 1 } }) do
		if bit32.band(mask, rule[2]) == 0 or bit32.band(mask, rule[3]) == 0 then
			mask = bit32.band(mask, 255 - rule[1])
		end
	end
	return mask
end
function Terrain.masks(mode)
	local result = {}
	for mask = 0, if mode == "edge" then 15 else 255 do
		if mode == "edge" or Terrain.normalize(mask) == mask then
			table.insert(result, mask)
		end
	end
	return result
end
function Terrain.localMask(mask, ref)
	local inverse = T.inverse(T.matrix(ref))
	local result = 0
	for _, o in ipairs(offsets) do
		if bit32.band(mask, o[3]) ~= 0 then
			local x, y = T.vector(inverse, o[1], o[2])
			x = math.floor(x + 0.5)
			y = math.floor(y + 0.5)
			for _, target in ipairs(offsets) do
				if target[1] == x and target[2] == y then
					result += target[3]
					break
				end
			end
		end
	end
	return result
end
function Terrain.resolve(project, _doc, layer, changed)
	local candidates = {}
	for key in pairs(changed) do
		local a, b = key:match("^(-?%d+):(-?%d+)$")
		local u, v = tonumber(a), tonumber(b)
		for dv = -1, 1 do
			for du = -1, 1 do
				candidates[(u + du) .. ":" .. (v + dv)] = true
			end
		end
	end
	for key in pairs(candidates) do
		local ref = layer.tiles[key]
		if ref and ref.terrainId then
			local rules = assert(project.library.terrainSets[ref.terrainId], "Missing terrain set")
			local a, b = key:match("^(-?%d+):(-?%d+)$")
			local u, v = tonumber(a), tonumber(b)
			local mask = 0
			for i, o in ipairs(offsets) do
				if i <= 4 or rules.mode == "blob" then
					local neighbor = layer.tiles[(u + o[1]) .. ":" .. (v + o[2])]
					if neighbor and neighbor.terrainId == ref.terrainId then
						mask += o[3]
					end
				end
			end
			if rules.mode == "blob" then
				mask = Terrain.normalize(mask)
			end
			mask = Terrain.localMask(mask, ref)
			ref.definitionId = assert(rules.variants[tostring(mask)], "Missing terrain variant " .. mask)
		end
	end
end
return Terrain
