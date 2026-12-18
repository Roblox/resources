-- Draws every character as a pixel-art flipbook (Sprites.json). A character with lit quads (a prefab in
-- ReplicatedStorage.SpriteQuads) shows one camera-facing quad at a
-- time, a SurfaceAppearance with a normal map, so lamps light it from their side and it casts a shadow
-- shaped like the figure; any other character falls back to a BillboardGui at the feet that
-- shows the frame for its clip and facing, with ResampleMode Pixelated. A lit quad also glows by the light
-- around it (SpritePose.glow) through its emissive tint (its mask is white). Players' characters and any
-- Model with a SpriteCharacter attribute (the character's name in Sprites.json) get one; the physics
-- rig stays invisible. Each player's character draws as its Class (Adventure/Classes: the class's own
-- character, Sprites.player without a class), and draws again when the Class changes. Facings: FR (toward the camera),
-- BK, LS (screen left), and RS, drawn as LS mirrored (a negative ImageRectSize.X flips an image). A soft blob lies
-- under the feet until sprite shadows are measured.
--
-- A BillboardGui takes the depth of field only beyond the focus, so a sprite
-- nearer than the focus shows sharp; Sprites.json may give a clip a blurred twin for that case later.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.GameShared
local Classes = require(Shared.Adventure.Classes)
local SharedConstants = require(Shared.Constants)
local SharedTypes = require(Shared.Types)
local SpritePose = require(Shared.SpritePose)
local AnimatedSprites = require(script.Parent.AnimatedSprites)
local AnimatedSpritesConstants = require(script.Parent.AnimatedSprites.Constants)
local Sprites = require(Shared.Sprites) :: SharedTypes.Sprites
local BakedLight = require(script.Parent.BakedLight)
local TextureResidency = require(script.Parent.TextureResidency)
local Constants = require(script.Constants)

local CLIPS = AnimatedSpritesConstants.CLIPS
local FACINGS = SpritePose.FACINGS

-- Each class's separation from the party's other canvases (Constants.PARTY_DEPTH_STEP), by its sprite character.
local partyDepth: { [string]: number } = {}
for index, class in Classes.list do
	partyDepth[class.actor] = index * Constants.PARTY_DEPTH_STEP
end

-- A client-only display's state (SpriteView.present): whether it shows, where its feet stand, the way it looks and
-- its speed.
type Presentation = {
	visible: boolean,
	position: Vector3?,
	look: Vector3?,
	speed: number,
}

type Record = {
	model: Model,
	-- The character's name in Sprites.json, and what keeps the rig hidden.
	name: string,
	hiding: RBXScriptConnection,
	root: BasePart,
	humanoid: Humanoid?,
	sprite: SharedTypes.SpriteCharacter,
	gui: BillboardGui?,
	label: ImageLabel?,
	-- The cast's AnimationPlayer (AnimatedSprites) and the track it plays, for a character drawn from it.
	player: AnimationPlayer?,
	track: string?,
	-- The clip clipFor chose last, for its margin.
	clip: string?,
	quads: { [string]: BasePart }?,
	looks: { [BasePart]: SurfaceAppearance }?,
	quadFolder: Instance?,
	shown: BasePart?,
	lift: number,
	feet: number,
	foot: Attachment,
	smooth: boolean,
	drawn: Vector3,
	shadow: Part,
	blob: Decal,
	facing: string,
	last: Vector3,
	speed: number,
	presentation: Presentation?,
}

local records: { [Model]: Record } = {}
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

local SpriteView = {}
-- True while every sprite draws as a lit quad (SpriteView.setLit), not as an AnimatedImage billboard.
SpriteView.lit = false
-- True while every billboard sprite draws as a plain billboard lit by the world (LightInfluence 1, Brightness 1, no
-- tint of SpriteView's own) and no sprite lays its blob shadow: a billboard beside the lit quad, whose light shows as a
-- flat sheen over the whole figure. Set it before the sprites are drawn again (SpriteView.redraw).
SpriteView.plain = false

local lights: { [Light]: boolean } = {}

local function hide(item: Instance)
	if item:IsA("BasePart") or item:IsA("Decal") then
		(item :: BasePart | Decal).Transparency = 1
	end
end

-- The blob under a sprite's feet: its part, and the decal that draws it.
local function makeShadow(width: number): (Part, Decal)
	local part = Instance.new("Part")
	part.Name = "SpriteShadow"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(width, 0.05, width * 0.55)
	local decal = Instance.new("Decal")
	decal.Name = "Blob"
	decal.Face = Enum.NormalId.Top
	decal.Texture = SpritePose.image(SpritePose.BLOB_IMAGE)
	decal.Color3 = Color3.new(0, 0, 0)
	decal.Transparency = Constants.SHADOW_TRANSPARENCY
	decal.Parent = part
	part.Parent = workspace.CurrentCamera
	return part, decal
end

local function attach(model: Model, name: string, presentation: Presentation?)
	if records[model] then
		return
	end
	local sprite = Sprites.characters[name]
	local root = model:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	-- Another attach may have finished while this one waited for the root.
	if not (sprite and root) or records[model] then
		return
	end
	for _, item in model:GetDescendants() do
		hide(item)
	end
	local hiding = model.DescendantAdded:Connect(hide)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local footY = if presentation then 0 else SpritePose.feetBelow(root, humanoid)
	local foot = Instance.new("Attachment")
	foot.Name = "SpriteFoot"
	foot.Position = Vector3.new(0, -footY, 0)
	foot.Parent = root
	local lift = SpritePose.lift(sprite)
	local shadow, blob = makeShadow(sprite.shadowStuds or 2.2)
	local record: Record = {
		model = model,
		name = name,
		hiding = hiding,
		root = root,
		humanoid = humanoid,
		sprite = sprite,
		lift = lift,
		feet = footY,
		foot = foot,
		smooth = not presentation and model ~= Players.LocalPlayer.Character,
		drawn = root.Position,
		shadow = shadow,
		blob = blob,
		facing = FACINGS.FRONT,
		last = root.Position,
		speed = 0,
		presentation = presentation,
	}
	local prefabs = ReplicatedStorage:FindFirstChild(SharedConstants.SPRITE_QUADS_FOLDER_NAME)
	local prefab = prefabs and prefabs:FindFirstChild(name)
	local animated = AnimatedSprites.has(name) and not SpriteView.lit
	-- Where the engine plays no AnimatedImage (the mobile app), a character with quads draws as quads, save in the
	-- billboard step (SpriteView.plain), which steps its sheet's frames on a billboard so the comparison still shows.
	if prefab and not animated and (SpriteView.lit or not SpriteView.plain) then
		local folder = prefab:Clone()
		local quads = {}
		local looks = {}
		for _, part in folder:GetChildren() do
			if part:IsA("BasePart") then
				quads[part.Name] = part
				looks[part] = part:FindFirstChildOfClass("SurfaceAppearance")
				part.Transparency = 1
				part.CastShadow = false
			end
		end
		folder.Parent = workspace.CurrentCamera
		record.quads = quads
		record.quadFolder = folder
		record.looks = looks
		-- The quads' meshes; their textures load when drawn, and stay while held (TextureResidency).
		task.spawn(function()
			game:GetService("ContentProvider"):PreloadAsync({ folder })
		end)
	else
		local gui = Instance.new("BillboardGui")
		gui.Name = "Sprite"
		gui.Adornee = foot
		gui.Size, gui.StudsOffsetWorldSpace, gui.StudsOffset = SpritePose.billboard(sprite)
		gui.LightInfluence = if SpriteView.plain then 1 else sprite.lightInfluence or 1
		gui.Brightness = if SpriteView.plain then 1 else sprite.brightness or 1
		gui.AlwaysOnTop = false
		gui.ResetOnSpawn = false
		local label = Instance.new("ImageLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.ResampleMode = Enum.ResamplerMode.Pixelated
		label.Parent = gui
		gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
		record.gui = gui
		record.label = label
		if animated then
			record.track = AnimatedSprites.track(name, CLIPS.IDLE, FACINGS.FRONT)
			record.player = AnimatedSprites.player(label, record.track :: string)
		end
	end
	records[model] = record
	if presentation then
		record.blob.Transparency = 1
		if record.gui then
			record.gui.Enabled = false
		end
	end
	local list = {}
	for other in records do
		table.insert(list, other)
	end
	rayParams.FilterDescendantsInstances = list
end

local function forget(model: Model)
	local record = records[model]
	if record then
		if record.label then
			BakedLight.release(record.label)
		end
		if record.gui then
			record.gui:Destroy()
		end
		if record.quadFolder then
			record.quadFolder:Destroy()
		end
		record.shadow:Destroy()
		record.hiding:Disconnect()
		record.foot:Destroy()
		records[model] = nil
	end
end

-- The sprite characters drawn now, each once (the showcase warms them before it shows them as lit quads).
function SpriteView.names(): { string }
	local names: { string } = {}
	local seen: { [string]: boolean } = {}
	for _, record in records do
		if not seen[record.name] then
			seen[record.name] = true
			table.insert(names, record.name)
		end
	end
	return names
end

-- Every sprite as a lit quad (normal-mapped, SurfaceAppearance) instead of an AnimatedImage billboard, or back: the
-- showcase's side-by-side (src/client/Showcase, key 0). Each sprite is drawn again the other way; a quad shown for
-- the first time can draw white or blurred for a moment unless its texture is held (TextureResidency), as no cover
-- hides this switch.
function SpriteView.setLit(on: boolean)
	if SpriteView.lit == on then
		return
	end
	SpriteView.lit = on
	local again = {}
	for model, record in records do
		table.insert(again, { model, record.name, record.presentation })
	end
	for _, item in again do
		forget(item[1])
		task.spawn(attach, item[1], item[2], item[3])
	end
end

-- Every sprite drawn again as SpriteView.plain now says.
function SpriteView.redraw()
	local again = {}
	for model, record in records do
		table.insert(again, { model, record.name, record.presentation })
	end
	for _, item in again do
		forget(item[1])
		task.spawn(attach, item[1], item[2], item[3])
	end
end

-- A client-only display anchor. No Humanoid, tags, collision, or gameplay world root.
-- The anchor stays at the origin; only its rendered quad/attachment moves.
function SpriteView.createPresentation(name: string): Model?
	if not Sprites.characters[name] then
		return nil
	end
	local model = Instance.new("Model")
	model.Name = "FieldFollower_" .. name
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(0.1, 0.1, 0.1)
	root.Anchored = true
	root.CanCollide = false
	root.CanTouch = false
	root.CanQuery = false
	root.Transparency = 1
	root.CastShadow = false
	root.Parent = model
	model.Parent = workspace.CurrentCamera
	attach(model, name, { visible = false, speed = 0 })
	if not records[model] then
		model:Destroy()
		return nil
	end
	return model
end

-- Position is at the feet. Explicit speed lets a follower stop on an idle frame.
function SpriteView.present(model: Model, position: Vector3?, look: Vector3?, speed: number?)
	local record = records[model]
	if record and record.presentation then
		record.presentation = { visible = position ~= nil, position = position, look = look, speed = speed or 0 }
	end
end

function SpriteView.destroyPresentation(model: Model)
	local record = records[model]
	if record and record.presentation then
		forget(model)
		model:Destroy()
	end
end

-- The sprite character a player draws as: its Class's own character, or Sprites.player for a player with no class.
local function spriteOf(player: Player): string
	local class = Classes.get(player:GetAttribute(SharedConstants.CLASS_ATTRIBUTE))
	return if class then class.actor else Sprites.player
end

-- Draws a player's character as its class, again if the class changed, also while the character was loading.
local function dress(player: Player, character: Model)
	for _ = 1, 2 do
		local record = records[character]
		if record and record.name == spriteOf(player) then
			return
		elseif record then
			forget(character)
		end
		attach(character, spriteOf(player))
	end
end

-- The clip a character's speed asks for, and its record. A clip holds below its threshold until the speed falls past
-- a margin (Constants.RUN_KEEP_SHARE, WALK_KEEP_SHARE of it).
local function clipFor(record: Record): (string, SharedTypes.SpriteClip)
	local clips = record.sprite.clips
	local held = record.clip
	local speed = record.speed
	local clip: string
	if
		clips[CLIPS.RUN]
		and (
			speed >= Constants.RUN_SPEED
			or (held == CLIPS.RUN and speed >= Constants.RUN_SPEED * Constants.RUN_KEEP_SHARE)
		)
	then
		clip = CLIPS.RUN
	elseif
		clips[CLIPS.WALK]
		and (
			speed >= Constants.WALK_SPEED
			or (held ~= CLIPS.IDLE and held ~= nil and speed >= Constants.WALK_SPEED * Constants.WALK_KEEP_SHARE)
		)
	then
		clip = CLIPS.WALK
	else
		clip = CLIPS.IDLE
	end
	record.clip = clip
	return clip, clips[clip]
end

local function step(record: Record, now: number, dt: number)
	local presentation = record.presentation
	if presentation and not presentation.visible then
		if record.shown then
			record.shown.Transparency = 1
			record.shown.CastShadow = false
			record.shown = nil
		end
		if record.gui then
			record.gui.Enabled = false
		end
		record.blob.Transparency = 1
		return
	elseif record.gui then
		record.gui.Enabled = true
	end
	local root = record.root
	record.drawn = (presentation and presentation.position)
		or (
			if record.smooth
				then record.drawn:Lerp(root.Position, 1 - math.exp(-Constants.SMOOTH_RATE * dt))
				else root.Position
		)
	local position = record.drawn
	local moved = position - record.last
	record.last = position
	local level = Vector3.new(moved.X, 0, moved.Z)
	local speed = if dt > 0 then level.Magnitude / dt else 0
	if presentation then
		-- A follower's speed comes from a trail sample's step each frame; smooth it as a remote player's is.
		record.speed += (presentation.speed - record.speed) * math.min(1, dt * 12)
	else
		record.speed += (speed - record.speed) * math.min(1, dt * 12)
	end
	local look = (presentation and presentation.look)
		or (if level.Magnitude > 1e-3 then level.Unit else root.CFrame.LookVector)
	record.facing = SpritePose.facing(look, record.facing)
	local clipName, clip = clipFor(record)
	local frame = math.floor(now * clip.fps) % clip.frames
	local quads = record.quads
	if quads then
		local part = quads[SpritePose.key(clipName, record.facing, frame)]
		if part ~= record.shown then
			if record.shown then
				record.shown.Transparency = 1
				record.shown.CastShadow = false
			end
			if part then
				part.Transparency = 0
				part.CastShadow = true
			end
			record.shown = part
		end
		local place = SpritePose.quadCFrame(position, record.lift, record.feet)
		place += place.ZVector * (partyDepth[record.name] or 0)
		if part then
			part.CFrame = place
			-- A quad's texture stays loaded only while something draws it; TextureResidency holds each character's.
			TextureResidency.seen(record.name, position)
			local appearance = record.looks and record.looks[part]
			if appearance then
				appearance.Color = SpritePose.tint(position + Vector3.new(0, SpritePose.CHEST - record.feet, 0))
				local glow = SpritePose.glow(lights, position, record.feet)
				pcall(function()
					appearance.EmissiveTint = glow
				end)
			end
		end
	else
		if record.smooth or presentation then
			record.foot.WorldPosition = position - Vector3.new(0, record.feet, 0)
		end
		local label = record.label :: ImageLabel
		if record.player then
			-- The engine steps the frames; only a new clip or facing starts another track.
			local track = AnimatedSprites.track(record.name, clipName, record.facing)
			if track ~= record.track then
				-- A turn within a clip keeps the stride's time, so the step does not restart.
				local sameClip = record.track ~= nil
					and string.match(record.track :: string, AnimatedSpritesConstants.TRACK_CLIP_PATTERN)
						== clipName
				local at = if sameClip then (record.player :: AnimationPlayer).TimePosition else 0
				record.track = track
				AnimatedSprites.play(record.player :: AnimationPlayer, track, true, at)
			end
		else
			local sheet, offset, size = SpritePose.rect(record.sprite, clip, record.facing, frame)
			label.Image = SpritePose.image(sheet)
			label.ImageRectOffset = offset
			label.ImageRectSize = size
		end
		label.ImageColor3 = if SpriteView.plain
			then Color3.new(1, 1, 1)
			else SpritePose.tint(position + Vector3.new(0, SpritePose.CHEST - record.feet, 0))
		if record.player then
			BakedLight.update(
				record.name,
				label,
				record.player,
				record.track,
				position,
				position - Vector3.new(0, record.feet, 0)
			)
		end
	end
	local ground = workspace:Raycast(position, Vector3.new(0, -12, 0), rayParams)
	if ground and not SpriteView.plain then
		record.shadow.CFrame = CFrame.new(ground.Position + Vector3.new(0, 0.03, 0))
		record.blob.Transparency = if record.quads
			then Constants.LIT_SHADOW_TRANSPARENCY
			else Constants.SHADOW_TRANSPARENCY
	else
		record.blob.Transparency = 1
	end
end

local function watchLight(item: Instance)
	if item:IsA("PointLight") or item:IsA("SpotLight") then
		lights[item] = true
	end
end

function SpriteView.start()
	for _, item in workspace:GetDescendants() do
		watchLight(item)
	end
	workspace.DescendantAdded:Connect(watchLight)
	workspace.DescendantRemoving:Connect(function(item: Instance)
		if item:IsA("Light") then
			lights[item] = nil
		end
	end)
	local function track(player: Player)
		player.CharacterAdded:Connect(function(character)
			dress(player, character)
		end)
		player.CharacterRemoving:Connect(forget)
		if player.Character then
			task.spawn(dress, player, player.Character)
		end
		-- A new class draws the character again as that class.
		player:GetAttributeChangedSignal(SharedConstants.CLASS_ATTRIBUTE):Connect(function()
			local character = player.Character
			if character and records[character] then
				task.spawn(dress, player, character)
			end
		end)
	end
	Players.PlayerAdded:Connect(track)
	for _, player in Players:GetPlayers() do
		track(player)
	end
	local function tagged(model: Instance)
		if model:IsA("Model") then
			task.spawn(attach, model, model:GetAttribute(SharedConstants.SPRITE_CHARACTER_ATTRIBUTE))
		end
	end
	CollectionService:GetInstanceAddedSignal(SharedConstants.SPRITE_CHARACTER_TAG):Connect(tagged)
	CollectionService:GetInstanceRemovedSignal(SharedConstants.SPRITE_CHARACTER_TAG):Connect(forget)
	for _, model in CollectionService:GetTagged(SharedConstants.SPRITE_CHARACTER_TAG) do
		tagged(model)
	end
	RunService.RenderStepped:Connect(function(dt: number)
		local now = os.clock()
		for model, record in records do
			if not model.Parent then
				forget(model)
			else
				step(record, now, dt)
			end
		end
	end)
end

return SpriteView
