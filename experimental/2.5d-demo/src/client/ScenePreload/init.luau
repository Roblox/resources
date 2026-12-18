-- Fetch the destination view's art before background storybook and battle sheets. Asset completion does not prove
-- shadow-cache completion.
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.GameShared
local SharedConstants = require(Shared.Constants)
local SharedTypes = require(Shared.Types)
local FxArt = require(Shared.FxArt) :: SharedTypes.FxArt
local KitArt = require(Shared.KitArt) :: SharedTypes.KitArt
local Sprites = require(Shared.Sprites) :: SharedTypes.Sprites
local Styles = require(Shared.Styles) :: SharedTypes.Styles
local SceneAssetIds = require(Shared.SceneAssetIds)
local StyleMap = require(Shared.StyleMap)
local Classes = require(Shared.Adventure.Classes)
local Constants = require(script.Constants)
local Types = require(script.Types)

local ScenePreload = {}
export type Job = Types.Job

local ASSET_URI_PREFIX = SharedConstants.ASSET_URI_PREFIX
-- Where a provider's content names its asset id: in an asset URI, or in a URL's query.
local ASSET_URI_ID_PATTERN = ASSET_URI_PREFIX .. "(%d+)"
local ASSET_QUERY_ID_PATTERN = "[?&]id=(%d+)"
-- A job's key: the area, the style and the arrival's cell along X, JOB_CELL_STUDS wide.
local JOB_KEY_FORMAT = "%s:%s:%s"
local JOB_CELL_STUDS = 32

local jobs: { [string]: Job } = {}

local function collect(area: Instance, at: Vector3): ({ string }, { [string]: MeshPart })
	local ids: { string } = {}
	local seen: { [string]: boolean } = {}
	local variants: { [string]: boolean } = {}
	local characters: { [string]: boolean } = {}
	local critical: { [string]: boolean } = {}
	local meshes: { [string]: MeshPart } = {}
	local battle = area:FindFirstChild(SharedConstants.BATTLE_STAGE_NAME)
	local descendants = area:GetDescendants()
	local function add(value: unknown, caster: boolean?, mesh: MeshPart?)
		local id = if type(value) == "number" then tostring(value) else value
		if type(id) ~= "string" or id == "" or id == SharedConstants.NO_ASSET_ID then
			return
		end
		if id:match("^%d+$") then
			id = ASSET_URI_PREFIX .. id
		end
		if not seen[id] then
			seen[id] = true
			table.insert(ids, id)
		end
		if caster then
			critical[id] = true
		end
		if mesh then
			meshes[id] = mesh
		end
	end
	for _, item in descendants do
		if battle and item:IsDescendantOf(battle) then
			continue
		end
		if
			area:GetAttribute(SharedConstants.BAKED_CANOPY_ATTRIBUTE)
			and item:HasTag(SharedConstants.SUN_CASTER_TAG)
			and not item:HasTag(SharedConstants.CLOUD_SHADOW_TAG)
		then
			continue
		end
		-- The canopy is displaced along the sun ray. Its offscreen meshes still cast into this view.
		-- Load every field caster in the destination area, ahead of its nearby visible art.
		if
			item:IsA("MeshPart")
			and item:HasTag(SharedConstants.SUN_CASTER_TAG)
			and not item:HasTag(SharedConstants.CLOUD_SHADOW_TAG)
		then
			add(item.MeshId, true, item)
		end
		if item:IsA("Model") then
			local character = item:GetAttribute(SharedConstants.SPRITE_CHARACTER_ATTRIBUTE)
			if type(character) == "string" and math.abs(item:GetPivot().Position.X - at.X) <= Constants.RANGE_STUDS then
				characters[character] = true
			end
		end
		if
			item:IsA("BasePart")
			and math.abs(item.Position.X - at.X) <= Constants.RANGE_STUDS + item.Size.Magnitude / 2
		then
			if item.MaterialVariant ~= "" then
				variants[item.MaterialVariant] = true
			end
			if item:IsA("MeshPart") then
				add(item.MeshId, false, item)
				add(item.TextureID)
			end
			for _, child in item:GetDescendants() do
				if child:IsA("Decal") then
					add(child.Texture)
				elseif child:IsA("ImageLabel") then
					add(child.Image)
				end
			end
			local book = item:GetAttribute(SharedConstants.BOOK_ATTRIBUTE)
			local entry = type(book) == "string" and FxArt.books[book]
			if entry then
				add(entry.id)
				local glow = entry.glow and FxArt.books[entry.glow]
				if glow then
					add(glow.id)
				end
			end
		end
	end
	for variant in variants do
		for _, id in SceneAssetIds.material(KitArt, variant) do
			add(id)
		end
	end
	for _, player in Players:GetPlayers() do
		local class = Classes.get(player:GetAttribute(SharedConstants.CLASS_ATTRIBUTE))
		characters[if class then class.actor else Sprites.player] = true
	end
	-- Unclaimed classes become field followers after entry. Warm the complete party before
	-- lifting the entry cover, including its normal maps and typed prefab mesh consumers.
	for _, class in Classes.list do
		characters[class.actor] = true
	end
	local prefabs = ReplicatedStorage:FindFirstChild(SharedConstants.SPRITE_QUADS_FOLDER_NAME)
	for name in characters do
		-- Image sheets use image consumers; the prefab supplies correctly typed mesh consumers.
		for _, id in SceneAssetIds.sprite(Sprites, name) do
			add(id)
		end
		local prefab = prefabs and prefabs:FindFirstChild(name)
		for _, part in if prefab then prefab:GetDescendants() else {} do
			if part:IsA("MeshPart") then
				add(part.MeshId, false, part)
				add(part.TextureID)
			end
		end
	end
	local drawn = game:GetService("Lighting"):GetAttribute(SharedConstants.STYLE_ATTRIBUTE)
	local style = Styles.styles[(drawn or StyleMap.DEFAULT) :: string]
	if style then
		for _, id in style.preload or {} do
			add(id)
		end
		for _, image in style.images or {} do
			add(image.id)
		end
		add(style.vignette)
	end
	-- Optional asset-specific manifests can be stamped in Edit for scenery with SurfaceAppearance maps.
	for _, item in descendants do
		if battle and item:IsDescendantOf(battle) then
			continue
		end
		if
			item:IsA("MeshPart")
			and math.abs(item.Position.X - at.X) <= Constants.RANGE_STUDS + item.Size.Magnitude / 2
		then
			for _, name in Constants.PRELOAD_ATTRIBUTES do
				add(item:GetAttribute(name))
			end
		end
	end
	table.sort(ids, function(a, b)
		if (critical[a] == true) ~= (critical[b] == true) then
			return critical[a] == true
		end
		return a < b
	end)
	return ids, meshes
end

function ScenePreload.start(area: Instance, at: Vector3, retry: boolean?): Job
	local key = string.format(
		JOB_KEY_FORMAT,
		area:GetFullName(),
		tostring(game:GetService("Lighting"):GetAttribute(SharedConstants.STYLE_ATTRIBUTE)),
		tostring(math.floor(at.X / JOB_CELL_STUDS))
	)
	local known = jobs[key]
	if known and not retry then
		return known
	end
	local collected, result, meshes = pcall(collect, area, at)
	local ids = if collected then result else {}
	local job: Job = {
		done = false,
		failed = 0,
		failedAssets = {},
		finished = 0,
		started = os.clock(),
		ids = ids,
	}
	jobs[key] = job
	if not collected then
		job.done = true
		job.failed = 1
		job.problem = tostring(result)
		warn("ScenePreload: " .. job.problem)
		return job
	end
	task.spawn(function()
		local requested: { [string]: boolean } = {}
		local results: { [string]: Enum.AssetFetchStatus } = {}
		local requestErrors: { [string]: boolean } = {}
		for _, id in ids do
			requested[id] = true
		end
		for first = 1, #ids, Constants.BATCH_SIZE do
			local batch: { Instance } = {}
			local temporary: { ImageLabel } = {}
			local last = math.min(first + Constants.BATCH_SIZE - 1, #ids)
			for index = first, last do
				local id = ids[index]
				if meshes[id] then
					table.insert(batch, meshes[id])
				else
					local image = Instance.new("ImageLabel")
					image.Image = id
					table.insert(batch, image)
					table.insert(temporary, image)
				end
			end
			local ok, problem = pcall(function()
				ContentProvider:PreloadAsync(batch, function(content, status)
					local text = tostring(content)
					local number = text:match(ASSET_URI_ID_PATTERN) or text:match(ASSET_QUERY_ID_PATTERN)
					local id = if number then ASSET_URI_PREFIX .. number else text
					-- A mesh can produce more than one provider callback. Count each requested asset once;
					-- successful completion wins over a failed request from another consumer/provider.
					if requested[id] and results[id] ~= Enum.AssetFetchStatus.Success then
						results[id] = status
					end
				end)
			end)
			for _, image in temporary do
				image:Destroy()
			end
			job.finished += last - first + 1
			if not ok then
				job.problem = tostring(problem)
				for index = first, last do
					requestErrors[ids[index]] = true
				end
			end
		end
		for _, id in ids do
			local status = results[id]
			if status ~= Enum.AssetFetchStatus.Success and (status ~= nil or requestErrors[id]) then
				table.insert(job.failedAssets, {
					id = id,
					status = if status then status.Name else Constants.REQUEST_ERROR_STATUS,
				})
			end
		end
		job.failed = #job.failedAssets
		if job.failed > 0 then
			warn("ScenePreload " .. key .. ": " .. game:GetService("HttpService"):JSONEncode(job.failedAssets))
		end
		job.done = true
	end)
	return job
end

return ScenePreload
