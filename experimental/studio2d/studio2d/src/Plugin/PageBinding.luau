-- An imported page's binding, its image or parts, changes only through Import review.
local Shared = script.Parent.Parent.Shared
local U = require(Shared.Util)
local Facts = require(Shared.Facts)
local PageCuts = require(script.Parent.PageCuts)
local PageBinding = {}
function PageBinding.of(page)
	return { image = page.image, parts = page.parts }
end
-- The binding that Import review last accepted for this page, from the import's Base.
function PageBinding.reviewed(record, pageId)
	local result = {}
	for _, field in ipairs({ "image", "parts" }) do
		local base = record.base[Facts.key("page", pageId, { field })]
		if base and base.present then
			result[field] = base.value
		end
	end
	return result
end
function PageBinding.describe(binding)
	if binding.image then
		return binding.image
	elseif binding.parts then
		return U.count(binding.parts) .. " page parts"
	end
	return "no image"
end
function PageBinding.guard(candidate, previous, activation)
	if activation then
		return
	end
	for _, id in ipairs(U.keys(candidate.library.pages)) do
		local page, before = candidate.library.pages[id], previous.library.pages[id]
		local importId = before
			and not U.equal(PageBinding.of(before), PageBinding.of(page))
			and PageCuts.owner(previous.library, id)
		if
			importId
			and not U.equal(PageBinding.of(page), PageBinding.reviewed(previous.library.imports[importId], id))
		then
			error(
				page.name
					.. " is an imported page, so its image is bound in Import review. Use Binding and grid… › Adjust binding… to pick its file again and bind the new image there.",
				0
			)
		end
	end
end
return PageBinding
