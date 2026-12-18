-- Fetches every image a style draws, by id, in batches (Styles.json: its mapped images, its preload list and its
-- vignette). By id, because preloading a MaterialVariant outside MaterialService fetches none of its maps.
-- StyleClient starts the storybook preload at client start, after the effect books, and holds the
-- reveal's page until StylePreload.ready says the images have come.
local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.GameShared
local SharedConstants = require(Shared.Constants)
local Types = require(Shared.Types)
local StyleMap = require(Shared.StyleMap)
local Styles = require(Shared.Styles) :: Types.Styles
local Constants = require(script.Constants)

local StylePreload = {}

local started: { [string]: boolean } = {}

-- Every image id the style draws, as "rbxassetid://" strings, each once.
function StylePreload.ids(style: string): { string }
	local entry = Styles.styles[style]
	local ids: { string } = {}
	local seen: { [string]: boolean } = {}
	local function add(id: number)
		local text = tostring(id)
		if text ~= SharedConstants.NO_ASSET_ID and text ~= "" and not seen[text] then
			seen[text] = true
			table.insert(ids, SharedConstants.ASSET_URI_PREFIX .. text)
		end
	end
	if entry then
		for _, image in entry.images or {} do
			add(image.id)
		end
		for _, id in entry.preload or {} do
			add(id)
		end
		add(entry.vignette or 0)
	end
	return ids
end

function StylePreload.start(style: string)
	if started[style] then
		return
	end
	started[style] = true
	task.spawn(function()
		for _, batch in StyleMap.chunks(StylePreload.ids(style), Constants.BATCH_SIZE) do
			ContentProvider:PreloadAsync(batch)
		end
	end)
end

-- Whether every image of the style has finished fetching (a failed one counts, so a bad id cannot hold the page).
function StylePreload.ready(style: string): boolean
	for _, id in StylePreload.ids(style) do
		local status = ContentProvider:GetAssetFetchStatus(id)
		if status ~= Enum.AssetFetchStatus.Success and status ~= Enum.AssetFetchStatus.Failure then
			return false
		end
	end
	return true
end

return StylePreload
