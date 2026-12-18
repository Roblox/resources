-- The selection of cells on tile layers. It is not saved. The canvas, the Properties panel and the
-- agent endpoint all read and change it through this module.
local S = script.Parent.Parent.Shared
local U = require(S.Util)
local Tree = require(S.Tree)
local Cells = require(S.CellEdits)
local Selection = {}
function Selection.count(selection)
	local total = 0
	for _, keys in pairs(selection) do
		total += U.count(keys)
	end
	return total
end
function Selection.validate(doc, selection)
	assert(
		doc and type(selection) == "table" and U.count(selection) >= 1 and U.count(selection) <= 32,
		"Choose 1–32 tile layers"
	)
	local total = 0
	for id, keys in pairs(selection) do
		assert(
			doc.map.layers[id] and type(keys) == "table" and next(keys),
			"Selected layer disappeared or has no selected cells"
		)
		for key, value in pairs(keys) do
			local u, v = U.cell(key)
			total += 1
			assert(
				value == true and u and u >= 0 and v >= 0 and u < doc.map.width and v < doc.map.length,
				"Invalid selected cell"
			)
		end
	end
	assert(total <= 65536, "Select at most 65,536 layer/cell pairs")
	return selection
end
function Selection.bounds(selection)
	local l, t, r, b = math.huge, math.huge, -math.huge, -math.huge
	for _, keys in pairs(selection) do
		for key in pairs(keys) do
			local u, v = U.cell(key)
			l = math.min(l, u)
			t = math.min(t, v)
			r = math.max(r, u + 1)
			b = math.max(b, v + 1)
		end
	end
	assert(l < math.huge, "Select cells first")
	return { u = l, v = t, width = r - l, length = b - t }
end
function Selection.has(selection, key)
	for _, keys in pairs(selection or {}) do
		if keys[key] then
			return true
		end
	end
	return false
end
-- Nil means that no selection limits this layer's cell tools; {} means that the layer is outside the selection.
function Selection.mask(selection, layerId)
	if not selection then
		return nil
	end
	return selection[layerId] or {}
end
function Selection.clip(selection, layerId, cells)
	local mask = Selection.mask(selection, layerId)
	if not mask then
		return cells
	end
	local kept = {}
	for _, cell in ipairs(cells) do
		if mask[U.key(cell.u, cell.v)] then
			table.insert(kept, cell)
		end
	end
	return kept
end
function Selection.prune(doc, selection)
	if not doc then
		return nil
	end
	for id, keys in pairs(selection) do
		if not doc.map.layers[id] then
			selection[id] = nil
		else
			for key in pairs(keys) do
				local u, v = U.cell(key)
				if not u or u < 0 or v < 0 or u >= doc.map.width or v >= doc.map.length then
					keys[key] = nil
				end
			end
			if not next(keys) then
				selection[id] = nil
			end
		end
	end
	return if next(selection) then selection else nil
end
function Selection.region(doc, layerId, all, bounds)
	local index = Tree.index(doc)
	local selected = {}
	local count = 0
	for _, key in ipairs(index.order) do
		local n = doc.map.tree[key]
		if n.kind == "layer" and (if all then index.visible[key] else n.id == layerId) then
			count += 1
		end
	end
	assert(bounds.width * bounds.length * count <= 65536, "Select at most 65,536 layer/cell pairs")
	for _, key in ipairs(index.order) do
		local n = doc.map.tree[key]
		if n.kind == "layer" and (if all then index.visible[key] else n.id == layerId) then
			local keys = {}
			for v = bounds.v, bounds.v + bounds.length - 1 do
				for u = bounds.u, bounds.u + bounds.width - 1 do
					keys[U.key(u, v)] = true
				end
			end
			if next(keys) then
				selected[n.id] = keys
			end
		end
	end
	if not next(selected) then
		return nil
	end
	return Selection.validate(doc, selected)
end
function Selection.layers(doc, selection)
	local ids = {}
	for _, key in ipairs(Tree.index(doc).order) do
		local n = doc.map.tree[key]
		if n.kind == "layer" and selection[n.id] then
			table.insert(ids, n.id)
		end
	end
	return ids
end
function Selection.capture(doc, selection)
	Selection.validate(doc, selection)
	local bounds = Selection.bounds(selection)
	local clipboard = {
		mapId = doc.id,
		origin = { u = bounds.u, v = bounds.v },
		width = bounds.width,
		length = bounds.length,
		layers = {},
	}
	for _, id in ipairs(Selection.layers(doc, selection)) do
		local layer = doc.map.layers[id]
		local pattern = Cells.capture(layer, U.keys(selection[id]), bounds)
		table.insert(clipboard.layers, { id = id, name = layer.name, pattern = pattern })
	end
	return clipboard
end
function Selection.operations(doc, selection, values)
	Selection.validate(doc, selection)
	local bounds = Selection.bounds(selection)
	local operations = {}
	assert(
		U.count(selection) == 1 or not (values.toLayerId or values.newLayerId),
		"Choose separate destinations for a multi-layer selection"
	)
	for _, id in ipairs(Selection.layers(doc, selection)) do
		local op = U.copy(values)
		op.kind = "transformCells"
		op.mapId = doc.id
		op.layerId = id
		op.keys = U.keys(selection[id])
		op.bounds = bounds
		if op.newLayerName and U.count(selection) > 1 then
			op.newLayerName = doc.map.layers[id].name .. " selection"
		end
		table.insert(operations, op)
	end
	return operations
end
return Selection
