-- Keeps the textures a scene may show loaded for as long as it may show them, and tells a cover when they are ready:
-- the lit sprites' atlases, and screen images (the effects' sheets, the UI's art, portraits).
--
-- The engine keeps a SurfaceAppearance's texture in memory only while something draws it. There is no call to pin one,
-- no event when one has loaded, and ContentProvider:PreloadAsync does not load one (the ContentProvider reference: a
-- SurfaceAppearance uses a processed texture pack, not its maps' images). So a lit sprite shown for the first time, or
-- shown again some seconds after its last draw, is white and then blurred for a second or two. Drawing it once under a
-- cover does not help by itself: as measured, the textures of 25 sprites drawn under the spawn's cover and then
-- destroyed left memory within seconds, and each took 1.4 to 2.8 s to come back.
--
-- An image drawn by an ImageLabel behaves the same: as measured, a label kept on screen held its sheet for the three
-- minutes watched, while one drawn and destroyed was dropped seconds after Luau collected it; PreloadAsync of an image
-- fetches the file and loads no texture (all 242 effect sheets: 0 MB). Drawing a batch of sheets once to warm them only
-- raised memory for a moment (242 at once: about 290 MB) and left nothing loaded for the scene.
--
-- The rule this module serves: nothing appears uncovered unless its texture is held and ready.
--   hold(scope, set)    the scope now holds exactly this set (TextureSets: sprites, images); a scope is a lifetime
--                       ("session", "area" while the player is in one, "battle" during one). A texture stays loaded
--                       while any scope holds it.
--   release(scope)      the scope holds nothing.
--   await(timeout)      yields until every held texture is ready. Covers call it before they lift.
--   seen(name, at)      in Studio, warns once when an uncovered sprite draws a texture that is not held and ready.
--
-- A held texture is kept by a keeper: one quad of the character's prefab (one draws the whole atlas), nearly clear,
-- stacked with the others beside the screen's right edge with a few pixels inside the view. Measured one form at a time
-- against an unheld control (1.2 to 1.8 MB loaded over 1.7 to 2.9 s when shown):
--   holds the texture: Transparency 0.995 and 0.999; half size; three stacked in one place; all but a sliver off
-- screen.
--   does not: Transparency 1; wholly off screen; a quad 3 percent of its size (the engine loads the mips its size on
--   screen asks for).
-- The sliver does not show: the screen's right edge looked the same with the keepers at 0.999, hidden and opaque. An
-- image's keeper is an ImageLabel of IMAGE_SIZE_PIXELS at IMAGE_TRANSPARENCY in a screen layer under everything; it is
-- ready once the label reads IsLoaded for IMAGE_LOADED_FRAMES frames (the texture's upload follows the load by a
-- frame). A character drawn from an AnimatedImage (AnimatedSprites) is held as that image, by a keeper label playing
-- one of its tracks: unheld, the published game draws the cast as white blocks and then blurred in the desktop app.
-- Should the engine gain a way to pin a texture, only `keeper`, `imageKeeper` and `place` below change.
--
-- Ready is judged, as there is no event. A keeper of an atlas watches its texture pack's fetch status
-- (ContentProvider:GetAssetFetchStatus): ready once drawn for MIN_DRAWN_SECONDS with the status reading Success,
-- unbroken, for SETTLED_SECONDS. Measured with a warm cache and three sprites shown for the first time, the status
-- settled on Success at 2.53, 2.77 and 3.25 s and texture memory stopped growing at 2.53, 2.77 and 3.27 s; but the
-- status can read Success before the sprite draws, and once went Success, Loading, Success mid-load. Scripts cannot
-- read a SurfaceAppearance's pack, so Sprites.json records it (`atlas.pack`). PreloadAsync of a pack returns Failure in
-- 0.1 s and loads nothing; the drawn keeper is what loads it. At the session's first spawn the status read None (no
-- fetch on record) for 60 s and more while the keepers drew; after a portal it read Loading within 0.15 s. A keeper
-- with no recorded pack, or whose pack has read only None, is ready once drawn for MIN_DRAWN_SECONDS with the client's
-- texture memory not grown for QUIET_SECONDS (it grows while textures load). A client that does not track memory (the
-- iOS app, which says "Memory tracking is disabled" at each read) has no such signal: there such a keeper is ready once
-- drawn for UNTRACKED_SECONDS. TIMEOUT_SECONDS bounds the wait.
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")
local Shared = ReplicatedStorage.GameShared
local SharedConstants = require(Shared.Constants)
local SharedTypes = require(Shared.Types)
local Sprites = require(Shared.Sprites) :: SharedTypes.Sprites
local View = require(Shared.ViewConfig) :: SharedTypes.ViewConfig
local AnimatedSprites = require(script.Parent.AnimatedSprites)
local Constants = require(script.Constants)
local Types = require(script.Types)

local SIGNALS = Constants.SIGNALS

local TextureResidency = {}
-- The tuning, as the module hands it on (the values are Constants').
TextureResidency.TRANSPARENCY = Constants.KEEPER_TRANSPARENCY
TextureResidency.SLIVER = Constants.SLIVER_PIXELS
TextureResidency.MIN_DRAWN = Constants.MIN_DRAWN_SECONDS
TextureResidency.SETTLED = Constants.SETTLED_SECONDS
TextureResidency.QUIET = Constants.QUIET_SECONDS
TextureResidency.UNTRACKED = Constants.UNTRACKED_SECONDS
TextureResidency.TIMEOUT = Constants.TIMEOUT_SECONDS
TextureResidency.IMAGE_SIZE = Constants.IMAGE_SIZE_PIXELS
TextureResidency.IMAGE_CLEAR = Constants.IMAGE_TRANSPARENCY
TextureResidency.IMAGE_FRAMES = Constants.IMAGE_LOADED_FRAMES
-- The keepers stand where the nearest camera of the game does (the battle's), so each is as large as it is ever shown.
local DISTANCE = math.min(View.distance, View.battle.distance)
local STUDIO = RunService:IsStudio()
local RENDER_STEP_NAME = "TextureResidency"
local ASSET_URI_FORMAT = SharedConstants.ASSET_URI_PREFIX .. "%d"
-- Ends the key under which a character's lit quads are kept while it draws from the cast (`templates`).
local ANIMATED_KEY_SUFFIX = "+"

-- `pack`: the texture pack's content id, if recorded. `fetched`: its status has read something other than None.
-- `success`: since when its status has read Success unbroken.
-- `signal` and `toReady`: what made the keeper ready (SIGNALS) and after how many seconds.
-- `quietAfter`: seconds until the memory rule held, kept to compare the two.
type Keeper = {
	name: string,
	part: MeshPart,
	since: number,
	frames: number,
	ready: boolean,
	scopes: { [string]: boolean },
	pack: string?,
	fetched: boolean?,
	success: number?,
	signal: string?,
	toReady: number?,
	quietAfter: number?,
}

type ImageKeeper = {
	label: ImageLabel,
	since: number,
	loadedFrames: number,
	ready: boolean,
	scopes: { [string]: boolean },
	toReady: number?,
}

export type Set = Types.Set
export type Report = Types.Report

local keepers: { [MeshPart]: Keeper } = {}
local scopes: { [string]: { [MeshPart]: boolean } } = {}
local images: { [string]: ImageKeeper } = {}
local imageScopes: { [string]: { [string]: boolean } } = {}
local layer: ScreenGui? = nil
local folder: Folder? = nil
local bound = false
local mark = 0
local quietSince = os.clock()
local warned: { [string]: boolean } = {}
local timedOut = 0

-- Whether this client tracks memory: nil until the first read.
local tracked: boolean? = nil

-- The client's texture memory in MB, or nil where it is not tracked (read once to find out).
local function textureMb(): number?
	if tracked == nil then
		local ok, enabled = pcall(function()
			return Stats.MemoryTrackingEnabled
		end)
		tracked = not (ok and enabled == false)
			and Stats:GetMemoryUsageMbForTag(Enum.DeveloperMemoryTag.GraphicsTexture) > 0
	end
	return if tracked then Stats:GetMemoryUsageMbForTag(Enum.DeveloperMemoryTag.GraphicsTexture) else nil
end

-- The part of a character's prefab that draws every texture it has: its quads all draw from one atlas. `animated`
-- asks for the lit quads of a character that draws from the cast's AnimatedImage now (the showcase's switch to lit
-- quads).
local found: { [string]: { MeshPart } } = {}
-- The texture pack each atlas template draws, from Sprites.json.
local packs: { [MeshPart]: string } = {}
local function find(name: string, animated: boolean?): { MeshPart }
	local sprite = Sprites.characters[name]
	local prefabs = ReplicatedStorage:FindFirstChild(SharedConstants.SPRITE_QUADS_FOLDER_NAME)
	local prefab = prefabs and prefabs:FindFirstChild(name)
	if not (sprite and prefab) or (AnimatedSprites.has(name) and not animated) then
		return {}
	end
	local first: MeshPart?
	for _, part in prefab:GetChildren() do
		if
			part:IsA("MeshPart")
			and part:FindFirstChildOfClass("SurfaceAppearance")
			and (first == nil or part.Name < first.Name)
		then
			first = part
		end
	end
	if not first then
		return {}
	end
	packs[first] = string.format(ASSET_URI_FORMAT, sprite.atlas.pack)
	return { first }
end

-- Prefabs do not change in play, so each answer is kept.
local function templates(name: string, animated: boolean?): { MeshPart }
	local key = if animated then name .. ANIMATED_KEY_SUFFIX else name
	local parts = found[key]
	if not parts then
		parts = find(name, animated)
		if ReplicatedStorage:FindFirstChild(SharedConstants.SPRITE_QUADS_FOLDER_NAME) then
			found[key] = parts
		end
	end
	return parts
end

-- The keepers beside the screen's right edge, the camera's way round, SLIVER_PIXELS of the stack inside the view.
local function place()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local size = camera.ViewportSize
	local perPixel = 2 * DISTANCE * math.tan(math.rad(camera.FieldOfView) / 2) / math.max(1, size.Y)
	local view = camera.CFrame
	local parts: { BasePart } = {}
	local cframes: { CFrame } = {}
	for _, keeper in keepers do
		local index = #parts + 1
		local x = (size.X / 2 - Constants.SLIVER_PIXELS) * perPixel + keeper.part.Size.X / 2
		parts[index] = keeper.part
		cframes[index] = CFrame.new(view * Vector3.new(x, 0, -DISTANCE - index * 0.02)) * view.Rotation
	end
	if #parts > 0 then
		workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

local function step()
	place()
	local now = os.clock()
	local memory = textureMb()
	if memory and memory > mark + Constants.MEMORY_GROWTH_MB then
		mark = memory
		quietSince = now
	elseif memory and memory < mark then
		mark = memory
	end
	for _, keeper in keepers do
		keeper.frames += 1
		local drawn = now - keeper.since >= Constants.MIN_DRAWN_SECONDS
		local quiet = if memory
			then now - math.max(quietSince, keeper.since) >= Constants.QUIET_SECONDS
			else now - keeper.since >= Constants.UNTRACKED_SECONDS
		if not keeper.quietAfter and drawn and quiet then
			keeper.quietAfter = now - keeper.since
		end
		if keeper.ready then
			continue
		end
		local signal = nil
		if keeper.pack then
			local status = ContentProvider:GetAssetFetchStatus(keeper.pack)
			keeper.fetched = keeper.fetched or status ~= Enum.AssetFetchStatus.None
			if status == Enum.AssetFetchStatus.Success then
				keeper.success = keeper.success or now
			else
				keeper.success = nil
			end
		end
		if keeper.fetched then
			if drawn and keeper.success and now - keeper.success >= Constants.SETTLED_SECONDS then
				signal = SIGNALS.PACK
			end
		elseif keeper.quietAfter then
			signal = SIGNALS.MEMORY
		end
		if signal then
			keeper.ready = true
			keeper.signal = signal
			keeper.toReady = now - keeper.since
		end
	end
	for _, kept in images do
		if not kept.ready then
			kept.loadedFrames = if kept.label.IsLoaded then kept.loadedFrames + 1 else 0
			if kept.loadedFrames >= Constants.IMAGE_LOADED_FRAMES then
				kept.ready = true
				kept.toReady = now - kept.since
			end
		end
	end
end

local function bind()
	if not bound then
		bound = true
		-- After the camera's own steps, so the sliver is measured against the camera this frame draws with.
		RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Last.Value, step)
	end
end

local function keeper(name: string, template: MeshPart): Keeper
	if not folder or not folder.Parent then
		local made = Instance.new("Folder")
		made.Name = "TextureResidency"
		made.Parent = workspace.CurrentCamera
		folder = made
	end
	local part = template:Clone()
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = Constants.KEEPER_TRANSPARENCY
	part.Parent = folder
	bind()
	return {
		name = name,
		part = part,
		since = os.clock(),
		frames = 0,
		ready = false,
		scopes = {},
		pack = packs[template],
	}
end

-- `track`: the image is an AnimatedImage (the cast), kept by a label playing that track of it.
local function imageKeeper(image: string, track: string?): ImageKeeper
	if not layer or not layer.Parent then
		local made = Instance.new("ScreenGui")
		made.Name = "TextureResidency"
		made.IgnoreGuiInset = true
		made.ResetOnSpawn = false
		made.DisplayOrder = -1000
		made.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
		layer = made
	end
	local label = Instance.new("ImageLabel")
	label.Name = image
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromOffset(Constants.IMAGE_SIZE_PIXELS, Constants.IMAGE_SIZE_PIXELS)
	label.ImageTransparency = Constants.IMAGE_TRANSPARENCY
	label.Parent = layer
	if track then
		AnimatedSprites.player(label, track)
	else
		label.Image = image
	end
	bind()
	return { label = label, since = os.clock(), loadedFrames = 0, ready = false, scopes = {} }
end

-- The sprites' part of a scope: exactly the characters `names`. `animated`: see `templates`.
local function holdSprites(scope: string, names: { string }, animated: boolean?)
	local wanted: { [MeshPart]: string } = {}
	for _, name in names do
		for _, template in templates(name, animated) do
			wanted[template] = name
		end
	end
	local held = scopes[scope] or {}
	scopes[scope] = held
	for template in held do
		if not wanted[template] then
			held[template] = nil
			local kept = keepers[template]
			if kept then
				kept.scopes[scope] = nil
				if next(kept.scopes) == nil then
					kept.part:Destroy()
					keepers[template] = nil
				end
			end
		end
	end
	for template, name in wanted do
		if not held[template] then
			held[template] = true
			local kept = keepers[template] or keeper(name, template)
			keepers[template] = kept
			kept.scopes[scope] = true
		end
	end
	place()
end

-- The images' part of a scope: exactly the content ids `list`; `tracks` names a track of each AnimatedImage among them.
local function holdImages(scope: string, list: { string }, tracks: { [string]: string })
	local wanted: { [string]: boolean } = {}
	for _, image in list do
		if image ~= "" then
			wanted[image] = true
		end
	end
	local held = imageScopes[scope] or {}
	imageScopes[scope] = held
	for image in held do
		if not wanted[image] then
			held[image] = nil
			local kept = images[image]
			if kept then
				kept.scopes[scope] = nil
				if next(kept.scopes) == nil then
					kept.label:Destroy()
					images[image] = nil
				end
			end
		end
	end
	for image in wanted do
		if not held[image] then
			held[image] = true
			local kept = images[image] or imageKeeper(image, tracks[image])
			images[image] = kept
			kept.scopes[scope] = true
		end
	end
end

-- The AnimatedImage a character draws from, if it draws from one now, and a track of it.
local function castOf(name: string, animated: boolean?): (string?, string?)
	if animated or not AnimatedSprites.has(name) then
		return nil, nil
	end
	local track = AnimatedSprites.firstTrack(name)
	local content = AnimatedSprites.content()
	return content and content.Uri, track
end

-- The scope now holds exactly the set `set`: its sprite characters (their lit quads' atlases, or the AnimatedImage
-- they draw from) and its images.
function TextureResidency.hold(scope: string, set: Set)
	local sprites = set.sprites or {}
	holdSprites(scope, sprites, set.animated)
	local list = table.clone(set.images or {})
	local tracks: { [string]: string } = {}
	for _, name in sprites do
		local uri, track = castOf(name, set.animated)
		if uri and not tracks[uri] then
			tracks[uri] = track
			table.insert(list, uri)
		end
	end
	holdImages(scope, list, tracks)
end

function TextureResidency.release(scope: string)
	TextureResidency.hold(scope, {})
end

-- Yields until every held texture is ready, or `timeout` seconds (TIMEOUT_SECONDS) pass. Returns whether all were
-- ready.
function TextureResidency.await(timeout: number?): boolean
	local deadline = os.clock() + (timeout or Constants.TIMEOUT_SECONDS)
	while true do
		local waiting = false
		for _, kept in keepers do
			if not kept.ready then
				waiting = true
				break
			end
		end
		for _, kept in images do
			if not kept.ready then
				waiting = true
				break
			end
		end
		if not waiting then
			return true
		end
		if os.clock() >= deadline then
			-- Shown as they are: a cover must not hold the player for ever. The report counts it.
			timedOut += 1
			local now = os.clock()
			for _, kept in keepers do
				if not kept.ready then
					kept.ready = true
					kept.signal = SIGNALS.TIMEOUT
					kept.toReady = now - kept.since
				end
			end
			for _, kept in images do
				if not kept.ready then
					kept.ready = true
					kept.toReady = now - kept.since
				end
			end
			return false
		end
		RunService.RenderStepped:Wait()
	end
end

-- Whether every texture of sprite character `name` is held and ready.
function TextureResidency.ready(name: string): boolean
	local uri = castOf(name)
	if uri then
		local kept = images[uri]
		return kept ~= nil and kept.ready
	end
	local parts = templates(name)
	for _, template in parts do
		local kept = keepers[template]
		if not (kept and kept.ready) then
			return false
		end
	end
	return true
end

-- In Studio: warns, once a character, when a sprite on screen with no cover over it draws a texture that is not held
-- and ready. SpriteView calls it for each lit sprite it draws; `at` is where the sprite stands.
function TextureResidency.seen(name: string, at: Vector3)
	if not STUDIO or warned[name] then
		return
	end
	local player = Players.LocalPlayer
	if
		not player:GetAttribute(SharedConstants.SCENE_READY_ATTRIBUTE)
		or player:GetAttribute(SharedConstants.TRAVELLING_ATTRIBUTE)
		or player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE)
	then
		return
	end
	local camera = workspace.CurrentCamera
	local _, onScreen = camera:WorldToViewportPoint(at)
	if onScreen and not TextureResidency.ready(name) then
		warned[name] = true
		warn(
			string.format(
				"TextureResidency: %s is on screen but no scope holds its texture; it may draw white or blurred. "
					.. "Hold it before its cover lifts (TextureResidency.hold).",
				name
			)
		)
	end
end

-- What is held, for checks and the showcase's warm caption: each keeper's character, scopes, seconds drawn,
-- whether it is ready, what made it ready (signal: one of SIGNALS) after how many seconds (toReady),
-- and after how many the memory rule held (quietAfter); the images held, how many are ready, the slowest's seconds to
-- ready and those still loading; the client's texture memory; and how many waits ran out of time.
function TextureResidency.report(): Types.Report
	local function seconds(value: number?): number?
		return value and math.floor(value * 100) / 100
	end
	local list: { Types.KeeperReport } = {}
	local now = os.clock()
	for _, kept in keepers do
		local names: { string } = {}
		for scope in kept.scopes do
			table.insert(names, scope)
		end
		table.sort(names)
		table.insert(list, {
			name = kept.name,
			scopes = names,
			seconds = seconds(now - kept.since),
			ready = kept.ready,
			signal = kept.signal,
			toReady = seconds(kept.toReady),
			quietAfter = seconds(kept.quietAfter),
		})
	end
	table.sort(list, function(a: Types.KeeperReport, b: Types.KeeperReport)
		return a.name < b.name
	end)
	local held = 0
	local loaded = 0
	local slowest = 0
	local loading: { string } = {}
	for image, kept in images do
		held += 1
		if kept.ready then
			loaded += 1
			slowest = math.max(slowest, kept.toReady or 0)
		elseif #loading < 10 then
			table.insert(loading, image)
		end
	end
	return {
		keepers = list,
		images = { held = held, ready = loaded, slowest = seconds(slowest), loading = loading },
		textureMb = (function()
			local memory = textureMb()
			return memory and math.floor(memory * 10) / 10
		end)(),
		timedOut = timedOut,
	}
end

return TextureResidency
