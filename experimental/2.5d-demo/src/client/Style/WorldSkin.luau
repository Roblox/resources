-- Re-skins the world on this client for a style (Styles.json). Three swaps, each undone
-- exactly by WorldSkin.apply("pixel"):
-- - materials: the style's MaterialVariants, named as those in MaterialService.KitMaterials, move in and the pixel
--   ones wait in a client-only folder. Parts keep their MaterialVariant names, so nothing else needs to know
--   (1 to 3 ms, and the next frame redraws).
-- - images: every Decal, Texture and ImageLabel under workspace.Areas whose image the style maps takes the mapped
--   image; its pixel image and colour are kept to put back. A colour scale lets a brightened card keep its light.
-- - surfaces: a MeshPart with an Asset attribute wears a clone of the style's SurfaceAppearance prefab of that name;
--   its own waits beside the pixel variants.
local MaterialService = game:GetService("MaterialService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.GameShared
local Types = require(Shared.Types)
local SharedConstants = require(Shared.Constants)
local StyleMap = require(Shared.StyleMap)
local Styles = require(Shared.Styles) :: Types.Styles

-- MaterialService's folder of the kit's MaterialVariants.
local KIT_MATERIALS_NAME = "KitMaterials"

local WorldSkin = {}

-- How many variants, images and surfaces a call changed.
export type Changes = { materials: number, images: number, surfaces: number }

type Kept = { image: string, color: Color3? }
type Worn = { own: SurfaceAppearance?, worn: SurfaceAppearance }

local current = StyleMap.PIXEL
local held: Folder? = nil
local images: { [Instance]: Kept } = setmetatable({}, { __mode = "k" })
local surfaces: { [MeshPart]: Worn } = setmetatable({}, { __mode = "k" })

-- The instance at a "/" path under ReplicatedStorage, if the path is given and leads somewhere.
local function find(path: string?): Instance?
	if not path or path == "" then
		return nil
	end
	local at: Instance? = ReplicatedStorage
	for name in string.gmatch(path, "[^/]+") do
		at = at and at:FindFirstChild(name)
	end
	return at
end

-- The client-only folder where the pixel variants and SurfaceAppearances wait while another style shows.
local function holding(): Folder
	if not held then
		local folder = Instance.new("Folder")
		folder.Name = "StyleHeld"
		folder.Parent = ReplicatedStorage
		held = folder
	end
	return held :: Folder
end

local function entryOf(style: string): Types.Style?
	return if style ~= StyleMap.PIXEL then Styles.styles[style] else nil
end

-- An instance's image, if it has one a style may swap.
local function imageOf(item: Instance): string?
	if item:IsA("Decal") then
		return item.Texture
	elseif item:IsA("ImageLabel") or item:IsA("ImageButton") then
		return item.Image
	end
	return nil
end

local function setImage(item: Instance, image: string)
	if item:IsA("Decal") then
		item.Texture = image
	elseif item:IsA("ImageLabel") or item:IsA("ImageButton") then
		item.Image = image
	end
end

local function swapMaterials(from: string, to: string): number
	local kit = MaterialService:FindFirstChild(KIT_MATERIALS_NAME)
	if not kit then
		return 0
	end
	local moved = 0
	local leaving = entryOf(from)
	if leaving then
		local folder = find(leaving.materials)
		for _, variant in kit:GetChildren() do
			if variant:GetAttribute(SharedConstants.STYLE_ATTRIBUTE) == from and folder then
				variant.Parent = folder
				moved += 1
			end
		end
		for _, variant in holding():GetChildren() do
			if variant:IsA("MaterialVariant") then
				variant.Parent = kit
			end
		end
	end
	local coming = entryOf(to)
	local folder = coming and find(coming.materials)
	if folder then
		for _, variant in folder:GetChildren() do
			if variant:IsA("MaterialVariant") then
				local own = kit:FindFirstChild(variant.Name)
				if own then
					own.Parent = holding()
				end
				variant:SetAttribute(SharedConstants.STYLE_ATTRIBUTE, to)
				variant.Parent = kit
				moved += 1
			end
		end
	end
	return moved
end

local function swapImages(to: string): number
	local changed = 0
	for item, kept in images do
		if item.Parent then
			setImage(item, kept.image)
			if kept.color and item:IsA("Decal") then
				item.Color3 = kept.color
			end
			changed += 1
		end
	end
	table.clear(images)
	local entry = entryOf(to)
	local areas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
	if not (entry and areas and next(entry.images or {})) then
		return changed
	end
	for _, item in areas:GetDescendants() do
		local image = imageOf(item)
		if image then
			local mapped = entry.images[string.match(image, "%d+$") or ""]
			if mapped then
				local decal = if item:IsA("Decal") then item else nil
				images[item] = { image = image, color = if decal then decal.Color3 else nil }
				setImage(item, SharedConstants.ASSET_URI_PREFIX .. tostring(mapped.id))
				if decal and mapped.color3Scale then
					local colour = decal.Color3
					local scale = mapped.color3Scale
					decal.Color3 = Color3.new(colour.R * scale, colour.G * scale, colour.B * scale)
				end
				changed += 1
			end
		end
	end
	return changed
end

local function swapSurfaces(to: string): number
	local changed = 0
	for part, worn in surfaces do
		worn.worn:Destroy()
		if worn.own then
			worn.own.Parent = part
		end
		changed += 1
	end
	table.clear(surfaces)
	local entry = entryOf(to)
	local folder = entry and find(entry.surfaces)
	local areas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
	if not (folder and areas) then
		return changed
	end
	for _, item in areas:GetDescendants() do
		if item:IsA("MeshPart") then
			local asset = item:GetAttribute(SharedConstants.ASSET_ATTRIBUTE)
			local prefab = if typeof(asset) == "string" then folder:FindFirstChild(asset) else nil
			if prefab and prefab:IsA("SurfaceAppearance") then
				local own = item:FindFirstChildOfClass("SurfaceAppearance")
				if own then
					own.Parent = holding()
				end
				local worn = prefab:Clone()
				worn.Parent = item
				surfaces[item] = { own = own, worn = worn }
				changed += 1
			end
		end
	end
	return changed
end

-- Draws the world in `style` ("pixel" puts every swap back). Returns how many variants, images and surfaces changed.
function WorldSkin.apply(style: string): Changes
	if style == current then
		return { materials = 0, images = 0, surfaces = 0 }
	end
	local result = {
		materials = swapMaterials(current, style),
		images = swapImages(style),
		surfaces = swapSurfaces(style),
	}
	current = style
	return result
end

return WorldSkin
