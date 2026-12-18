-- Runtime preload IDs come from public manifests. SurfaceAppearance map properties require Plugin capability.
local SceneAssetIds = {}

-- What this module reads of KitArt.json and Sprites.json. The shapes are written here, not taken from Types: a
-- check also loads this file outside Roblox with a plain `require`, where there is no `script` to reach Types by.
type Image = { id: number }
type Kit = { images: { [string]: Image } }
type Clip = { sheet: string }
type Character = { battleQuad: unknown, clips: { [string]: Clip } }
type Sprites = { characters: { [string]: Character }, images: { [string]: Image } }

-- A kit material's variant is named Kit_<name>, and its maps are the kit's images <name>_<map>.
local KIT_VARIANT_PREFIX = "^Kit_"
local MATERIAL_MAPS = { "color", "normal", "rough", "metal" }
local MAP_IMAGE_FORMAT = "%s_%s"
-- The shadow blob under every sprite, in Sprites.json `images`.
local BLOB_IMAGE = "blob"

function SceneAssetIds.material(kit: Kit, variant: string): { number }
	local ids = {}
	local name = variant:gsub(KIT_VARIANT_PREFIX, "")
	for _, map in MATERIAL_MAPS do
		local image = kit.images[string.format(MAP_IMAGE_FORMAT, name, map)]
		if image then
			table.insert(ids, image.id)
		end
	end
	return ids
end

function SceneAssetIds.sprite(sprites: Sprites, name: string): { number }
	local ids = {}
	local character = sprites.characters[name]
	if not character then
		return ids
	end
	local function sheet(key: string)
		local image = sprites.images[key]
		if image then
			table.insert(ids, image.id)
		end
	end
	-- The quads' meshes come from the SpriteQuads prefab. Their one colour and one normal map
	-- (tools/sprites/atlas_sheets.py) are not asked for: a SurfaceAppearance draws from a processed texture pack,
	-- which no preload loads and which the images' fetch says nothing about (src/client/TextureResidency
	-- holds it instead).
	for _, clip in if character.battleQuad then character.clips else {} do
		sheet(clip.sheet)
	end
	sheet(BLOB_IMAGE)
	return ids
end

return SceneAssetIds
