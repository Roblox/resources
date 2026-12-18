-- Lists the format versions and the features that a project needs, and checks them against what a
-- runtime supports.
local Requirements = {}
function Requirements.from(project)
	local needed =
		{ formats = { schema = 4, project = 9, resource = 2, map = 11, wire = 10, import = 2 }, features = {} }
	if next(project.maps) then
		needed.features.worldTree = 1
	end
	local function art(a)
		if a.kind == "slice" then
			needed.features.sliceArt = 1
		else
			needed.features.characterArt = 1
			needed.features.sliceArt = 1
		end
	end
	for _, doc in pairs(project.maps) do
		if doc.map.view == "top" then
			needed.features.continuousCollision = 1
		end
		for _, object in pairs(doc.tileObjects) do
			for _, state in pairs(object.states) do
				art(state.art)
			end
		end
	end
	if project.library.player then
		needed.features.characterArt = 1
		needed.features.sliceArt = 1
	end
	return needed
end
function Requirements.check(supported, needed)
	for name, version in pairs(needed.formats) do
		assert(supported[name] == version, "Runtime needs " .. name .. " format " .. version .. "; update Game setup")
	end
	for name, version in pairs(needed.features) do
		assert(
			(supported.capabilities[name] or 0) >= version,
			"Runtime needs capability " .. name .. " " .. version .. "; update Game setup"
		)
	end
	return true
end
return Requirements
