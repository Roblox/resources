-- Groups the art in the painting column under collection headings, and remembers which headings a
-- person closed. This is display state for one place. It is not saved in the project, and it does
-- not change which import owns the art or which folders of a map are closed.
local U = require(script.Parent.Parent.Shared.Util)
local View = {}
function View.settingsKey(placeId)
	return if type(placeId) == "number" and placeId > 0 then "Studio2D.Collections.v1." .. tostring(placeId) else nil
end
function View.key(item)
	return if item.used then "@used" else item.collectionId or "@unowned"
end
function View.visible(items, collapsed, query)
	local counts, seen, result = {}, {}, {}
	for _, item in ipairs(items) do
		local key = View.key(item)
		counts[key] = (counts[key] or 0) + 1
	end
	for _, item in ipairs(items) do
		local key = View.key(item)
		if query ~= "" or not collapsed[key] then
			table.insert(result, item)
		elseif not seen[key] then
			local heading = U.copy(item)
			heading.collapsed = true
			table.insert(result, heading)
		end
		seen[key] = true
	end
	return result, counts
end
return View
