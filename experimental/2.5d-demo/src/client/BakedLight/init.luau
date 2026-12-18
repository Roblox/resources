--!strict
-- Baked light: in an area with the attribute `BakedFire` (a Vector3, the fire's
-- place), a character the baked asset holds (Sprites.json `baked`, tools/sprites/bake_light.py) draws from that asset
-- instead of the cast. Its own label plays the clip's "dark" painting; four labels over it play the clip lit by the
-- fire from the front, the right, the back and the left (as the camera sees the character), all frame-locked to it.
-- Each painting shows by how far the fire stands on its side (a cosine lobe squared, so the four always sum to one and
-- the light turns smoothly as the party walks round the fire), eased over time so no step or turn cuts, and all of
-- them by the fire's strength at that distance. Lighting without lit quads: the light is painted into the frames, and
-- AnimationPlayer plays and fades the paintings. The fire also casts each character's silhouette along the ground
-- away from it, longer the further off, fading toward its tip: a SurfaceGui on the floor playing the dark painting.
-- SpriteView calls BakedLight.update for each animated sprite every frame, after it has chosen the sprite's track;
-- leaving the area puts the cast's track back where the stride was.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.GameShared
local CameraFrame = require(Shared.CameraFrame)
local SharedConstants = require(Shared.Constants)
local SharedTypes = require(Shared.Types)
local Sprites = require(Shared.Sprites) :: SharedTypes.Sprites
local AnimatedSprites = require(script.Parent.AnimatedSprites)
local AnimatedSpritesConstants = require(script.Parent.AnimatedSprites.Constants)
local Constants = require(script.Constants)

local CLIP_PARAMETER = AnimatedSpritesConstants.CLIP_PARAMETER

local BakedLight = {}

-- The tuning, as the module hands it on (the values are Constants').
BakedLight.NEAR = Constants.FIRE_NEAR_STUDS
BakedLight.FAR = Constants.FIRE_FAR_STUDS
BakedLight.FLICKER = Constants.FLICKER_SHARE
BakedLight.TURN = Constants.TURN_SECONDS
BakedLight.EASE = Constants.EASE_SECONDS
BakedLight.SHADOW_BASE = Constants.SHADOW_BASE_STUDS
BakedLight.SHADOW_GROWTH = Constants.SHADOW_GROWTH
BakedLight.SHADOW_MAX = Constants.SHADOW_MAX_STUDS
BakedLight.SHADOW_ALPHA = Constants.SHADOW_ALPHA
-- False draws the cast's own track even by a fire: the cave's "unlit" view (src/client/Showcase, key 0).
BakedLight.enabled = true
-- The players drift apart by at most this many seconds before a light's is put back on the base's time.
local DRIFT = 0.02

-- One painting: its label (a copy of the sprite's), its player, the track it plays and its eased share.
type Layer = { label: ImageLabel, player: AnimationPlayer, track: string, share: number }
type Shadow = { part: Part, label: ImageLabel, player: AnimationPlayer, track: string }
type State = {
	layers: { Layer },
	shadow: Shadow,
	base: string,
	strength: number,
	at: number,
	gui: BillboardGui?,
	influence: number,
	brightness: number,
}
local states: { [ImageLabel]: State } = {}

-- Each character's baked asset (Sprites.json `baked.files`, two characters a file), once imported. The assets must
-- carry the four lights (Constants.BAKED_VERSION).
local baked = Sprites.baked
local contents: { [string]: Content } = {}
if baked and baked.version == Constants.BAKED_VERSION then
	for _, file in baked.files or {} do
		if file.id and file.id ~= 0 then
			for _, name in file.characters do
				contents[name] = Content.fromUri(SharedConstants.ASSET_URI_PREFIX .. tostring(file.id))
			end
		end
	end
end

-- A billboard by a fire with the baked light off (the cave's "unlit" view) draws as a standard billboard, lit wholly by
-- the world at its own brightness, not at the field's LightInfluence and Brightness (Sprites.json, 0.3 and 0.6), which
-- would keep it bright in the dark. Each holds the values it gives back.
local standard: { [BillboardGui]: { number } } = {}
local function setStandard(label: ImageLabel, on: boolean)
	local gui = label:FindFirstAncestorWhichIsA("BillboardGui")
	if not gui then
		return
	end
	local saved = standard[gui]
	if on and not saved then
		standard[gui] = { gui.LightInfluence, gui.Brightness }
		gui.LightInfluence = 1
		gui.Brightness = 1
	elseif not on and saved then
		standard[gui] = nil
		gui.LightInfluence = saved[1]
		gui.Brightness = saved[2]
	end
end

local function fireOf(position: Vector3): Vector3?
	local _, _, area = CameraFrame.area(workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME), position)
	local fire = area and area:GetAttribute(SharedConstants.BAKED_FIRE_ATTRIBUTE)
	return if typeof(fire) == "Vector3" then fire else nil
end

local function stop(label: ImageLabel, player: AnimationPlayer, track: string?)
	local state = states[label]
	if not state then
		return
	end
	states[label] = nil
	for _, layer in state.layers do
		layer.label:Destroy()
	end
	state.shadow.part:Destroy()
	if state.gui then
		state.gui.LightInfluence = state.influence
		state.gui.Brightness = state.brightness
	end
	local at = player.TimePosition
	player.AnimationContent = AnimatedSprites.content() :: Content
	if track then
		AnimatedSprites.play(player, track, true, at)
	end
end

-- Keeps `light` on `track` of `content` at the base player's time and speed; gives the track it now plays.
local function follow(
	light: AnimationPlayer,
	current: string,
	track: string,
	base: AnimationPlayer,
	content: Content
): string
	-- A clip asked for before the asset has loaded is ignored, so ask again until the player holds it.
	if track ~= current or light:GetParameter(CLIP_PARAMETER) ~= track then
		AnimatedSprites.play(light, track, true, base.TimePosition, content)
	end
	light.Speed = base.Speed
	if math.abs(light.TimePosition - base.TimePosition) > DRIFT then
		light.TimePosition = base.TimePosition
	end
	return track
end

local function newShadow(content: Content): Shadow
	local part = Instance.new("Part")
	part.Name = "BakedShadow"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(1, 0.05, 1)
	local surface = Instance.new("SurfaceGui")
	surface.Face = Enum.NormalId.Top
	surface.LightInfluence = 0
	surface.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	surface.PixelsPerStud = 40
	surface.Parent = part
	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.ImageColor3 = Color3.new(0, 0, 0)
	label.ImageTransparency = 1
	label.ResampleMode = Enum.ResamplerMode.Pixelated
	label.Parent = surface
	-- The silhouette fades from the feet (the label's bottom) to nothing at the head's end (its top).
	local fade = Instance.new("UIGradient")
	fade.Rotation = 90
	fade.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.4, 0.75),
		NumberSequenceKeypoint.new(0.8, 0.1),
		NumberSequenceKeypoint.new(1, 0),
	})
	fade.Parent = label
	local player = Instance.new("AnimationPlayer")
	player.AnimationContent = content
	player.Loop = true
	player.Parent = label
	part.Parent = workspace.CurrentCamera
	return { part = part, label = label, player = player, track = "" }
end

-- Lays the silhouette on the floor under `feet`, from the feet away from the fire.
local function cast(shadow: Shadow, name: string, feet: Vector3, fire: Vector3, strength: number)
	local away = Vector3.new(feet.X - fire.X, 0, feet.Z - fire.Z)
	local d = away.Magnitude
	if d < 0.05 or strength < 0.01 then
		shadow.label.ImageTransparency = 1
		return
	end
	away /= d
	local sprite = Sprites.characters[name]
	local width = sprite.cell[1] * sprite.studsPerPixel
	local figure = math.min(Constants.SHADOW_BASE_STUDS + Constants.SHADOW_GROWTH * d, Constants.SHADOW_MAX_STUDS)
	-- The frame stretched so that the figure, not the whole frame, spans the shadow's length; the frame's rows below
	-- the foot pixel lie behind the feet, so the silhouette's feet meet the character's.
	local length = figure * sprite.cell[2] / Constants.FIGURE_PIXELS
	local below = (sprite.cell[2] - sprite.foot[2]) / sprite.cell[2] * length
	local start = feet - away * below + Vector3.new(0, 0.04, 0)
	-- A Top-face SurfaceGui's up runs along the part's -X (found by a probe in Play), so the part's -X points away from
	-- the fire and its X spans the length: the head lies away from the fire and the feet row at the feet. Turned as if
	-- the gui's up ran along its LookVector, every silhouette would lie on its side across the strip, its feet along
	-- one long edge, off the character's, and the shadows would float apart from the billboards.
	shadow.part.Size = Vector3.new(length, 0.05, width)
	shadow.part.CFrame = CFrame.fromMatrix(start + away * (length / 2), -away, Vector3.yAxis)
	shadow.label.ImageTransparency = 1 - Constants.SHADOW_ALPHA * strength
end

-- Lets go of a sprite whose label is going away (SpriteView.forget): its lit layers and its floor silhouette with it.
-- Without this, a sprite drawn again as a lit quad would leave its silhouettes lying on the floor where it had stood,
-- dark shapes off its feet that read as the quads' own shadows.
function BakedLight.release(label: ImageLabel)
	local state = states[label]
	if state then
		states[label] = nil
		for _, layer in state.layers do
			layer.label:Destroy()
		end
		state.shadow.part:Destroy()
	end
	local gui = label:FindFirstAncestorWhichIsA("BillboardGui")
	if gui then
		standard[gui] = nil
	end
end

-- `name` the sprite character, `label` its ImageLabel, `player` the label's AnimationPlayer, `track` the cast track
-- SpriteView chose ("<name>.<clip>_<facing>"), `position` the character's root, `feet` the ground under it.
function BakedLight.update(
	name: string,
	label: ImageLabel,
	player: AnimationPlayer,
	track: string?,
	position: Vector3,
	feet: Vector3
)
	local content = contents[name]
	local here = fireOf(position)
	local fire = if BakedLight.enabled and content and track then here else nil
	if not fire then
		stop(label, player, track)
		setStandard(label, here ~= nil)
		return
	end
	setStandard(label, false)
	local state = states[label]
	if not state then
		local layers = {}
		for i in Constants.LIT_PAINTINGS do
			local copy = label:Clone()
			copy.Name = "BakedLight" .. i
			for _, child in copy:GetChildren() do
				child:Destroy()
			end
			copy.ZIndex = label.ZIndex + i
			copy.ImageTransparency = 1
			copy.Parent = label.Parent
			local light = Instance.new("AnimationPlayer")
			light.AnimationContent = content :: Content
			light.Loop = true
			light.Parent = copy
			table.insert(layers, { label = copy, player = light, track = "", share = 0 })
		end
		player.AnimationContent = content :: Content
		-- The paintings carry the light: the billboard draws them as painted, not through the cast's sun settings.
		local gui = label:FindFirstAncestorWhichIsA("BillboardGui")
		state = {
			layers = layers,
			shadow = newShadow(content :: Content),
			base = "",
			strength = 0,
			at = os.clock(),
			gui = gui,
			influence = if gui then gui.LightInfluence else 0,
			brightness = if gui then gui.Brightness else 1,
		}
		if gui then
			gui.LightInfluence = 0
			gui.Brightness = 1
		end
		states[label] = state
	end
	local s = state :: State
	local now = os.clock()
	local dt = math.min(now - s.at, 0.1)
	s.at = now
	local base = (track :: string) .. Constants.DARK_TRACK_SUFFIX
	if base ~= s.base or player:GetParameter(CLIP_PARAMETER) ~= base then
		s.base = base
		AnimatedSprites.play(player, base, true, player.TimePosition, content :: Content)
	end

	-- Where the fire stands round the character, as the camera sees it: 0 toward the camera, pi/2 the screen's right.
	local toFire = Vector3.new(fire.X - feet.X, 0, fire.Z - feet.Z)
	local side = math.atan2(toFire.X, toFire.Z)
	local d = toFire.Magnitude
	local x =
		math.clamp(1 - (d - Constants.FIRE_NEAR_STUDS) / (Constants.FIRE_FAR_STUDS - Constants.FIRE_NEAR_STUDS), 0, 1)
	local k = x * x * (3 - 2 * x)
	k *= 1 - Constants.FLICKER_SHARE * (0.5 + 0.5 * math.noise(now * 2.3, name:len()))
	s.strength += (k - s.strength) * (1 - math.exp(-dt / (Constants.EASE_SECONDS / 3)))
	local turn = 1 - math.exp(-dt / (Constants.TURN_SECONDS / 3))

	-- Each painting's weight is strength x share. Drawn in order over the dark one, the topmost shows at its weight and
	-- each below it at its weight over what those above leave, so the stack is exactly the weighted blend.
	local total = 0
	for i, light in Constants.LIT_PAINTINGS do
		local layer = s.layers[i]
		local c = math.max(math.cos(side - light.angle), 0)
		layer.share += (c * c - layer.share) * turn
		total += layer.share
		layer.track = follow(layer.player, layer.track, (track :: string) .. light.track, player, content :: Content)
	end
	local left = 1
	for i = #s.layers, 1, -1 do
		local layer = s.layers[i]
		local weight = s.strength * layer.share / math.max(total, 1e-3)
		local alpha = if left > 1e-3 then math.clamp(weight / left, 0, 1) else 0
		left -= weight
		layer.label.ImageTransparency = 1 - alpha
		layer.label.ImageColor3 = Color3.new(1, 1, 1)
		layer.label.Visible = label.Visible
	end
	-- The paintings carry the light, so none takes the world's tint.
	label.ImageColor3 = Color3.new(1, 1, 1)

	s.shadow.track = follow(s.shadow.player, s.shadow.track, base, player, content :: Content)
	cast(s.shadow, name, feet, fire, s.strength)
	s.shadow.part.Parent = if label.Visible then workspace.CurrentCamera else nil
end

return BakedLight
