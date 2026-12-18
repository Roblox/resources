-- Battle actors select lit, normal-mapped mesh frames from Edit-built battleQuad prefabs. BattlePoses supplies
-- the authored frame sequence; the same hitstop clock drives both the mesh and the atlas metadata used by UI.
-- A missing or incomplete prefab keeps the actor on its legacy billboard. With a complete prefab that GUI stays
-- disabled, and dash afterimages also use meshes. Texture maps are inherited from prefabs, never assigned here.
--
-- Movement, recoil, idle breath, KO fade and the turn light follow the actor's feet. Focus dims the albedo;
-- hit flashes and the stage dim's inverse use emissive fill. Physical lights still shade the normal maps, with
-- capped fill for effect lights behind the sprite. The legacy billboard retains its previous light treatment.
-- Screen-space cutouts use the current atlas cell and the projected mesh bounds for target focus and impacts.
local Lighting = game:GetService("Lighting")
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local FxLibrary = require(script.Parent.Parent.FxLibrary)
local BattleQuad = require(script.Parent.BattleQuad)
local AnimatedSprites = require(script.Parent.Parent.AnimatedSprites)
local ClientConstants = require(script.Parent.Constants)
local Constants = require(script.Constants)
local Types = require(script.Types)

local Shared = ReplicatedStorage.GameShared
local SharedConstants = require(Shared.Constants)
local SharedTypes = require(Shared.Types)
local View = require(Shared.ViewConfig) :: SharedTypes.ViewConfig
local Poses = require(Shared.BattlePoses) :: SharedTypes.BattlePoses
local Portraits = require(Shared.Portraits) :: SharedTypes.Portraits
local SpritePose = require(Shared.SpritePose)
local Sprites = require(Shared.Sprites) :: SharedTypes.Sprites
local SceneAssetIds = require(Shared.SceneAssetIds)
local BattleConstants = require(Shared.Battle.Constants)
local BattleTypes = require(Shared.Battle.Types)
local HitstopClock = require(Shared.Battle.HitstopClock)

export type Actor = Types.Actor

-- One light asked for this frame (BattleActors.lit).
type Lamp = { position: Vector3, colour: Color3, strength: number, range: number }

local CLIPS = BattleConstants.CLIPS
local SIDES = BattleConstants.SIDES

-- In Sprites.json a sprite's battle character, where it has one, is named by the sprite's name and
-- BATTLE_CHARACTER_SUFFIX, and its one clip is BATTLE_CLIP.
local BATTLE_CHARACTER_SUFFIX = SharedConstants.BATTLE_CHARACTER_SUFFIX
local BATTLE_CLIP = "battle"
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local EPSILON = 1e-3
-- The least that a channel of the stage dim's tint counts as, so that its inverse stays finite.
local LEAST_TINT = 0.05
-- A party member's KO pose stays: its fade would start this long after the KO.
local NEVER = 9e9

local BattleActors = {}

local actors: { [string]: Actor } = {}
local folder: Folder? = nil
local connection: RBXScriptConnection? = nil
-- The lights asked for this frame (BattleActors.lit), used and cleared by the next step.
local lamps: { Lamp } = {}
-- The light under whoever acts (Constants.SPOT_BRIGHTNESS), and the unit whose turn it is.
local spot: PointLight? = nil
local spotKey: string? = nil
-- And a gold ring pulsing on the ground under that unit (the turn_ring book).
local ring: FxLibrary.Handle? = nil
-- The lifted units' copies over the target choice's veil, by key.
local cutouts: { [string]: ImageLabel } = {}

local function battleCharacter(sprite: string): string
	local battle = sprite .. BATTLE_CHARACTER_SUFFIX
	return if Sprites.characters[battle] then battle else sprite
end

local function part(name: string, size: Vector3, at: Vector3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	p.Size = size
	p.Position = at
	p.Parent = folder
	return p
end

-- The horizontal direction that a unit's sprite runs along toward the screen's right: its lit quad's own, else the
-- camera's.
local function spriteRight(actor: Actor): Vector3
	local camera = workspace.CurrentCamera
	local across = if camera then camera.CFrame.RightVector else Vector3.xAxis
	local right = if actor.shown then actor.shown.CFrame.RightVector else across
	local flat = Vector3.new(right.X, 0, right.Z)
	if flat.Magnitude < EPSILON then
		return Vector3.xAxis
	end
	return if flat:Dot(across) < 0 then -flat.Unit else flat.Unit
end

-- Keeps the parts of a unit's named points (BattleActors.point) on the points of entry `index` of its pose's frames:
-- each point is art pixels from the cell's top left corner, as the sprite's foot is, so it lies that many pixels
-- across from the feet and up or down from the frame's middle, in the sprite's own plane: a lit quad stands upright,
-- and a sprite drawn as a billboard lies in the camera's plane. A part whose point this frame does not have stays
-- where it is.
local function seatPoints(actor: Actor, pose: SharedTypes.BattlePose, index: number)
	if not actor.points then
		return
	end
	local sprite = actor.sprite
	local camera = workspace.CurrentCamera
	local middle = actor.home + actor.offset + Vector3.new(0, SpritePose.lift(sprite), 0)
	local right = spriteRight(actor)
	local up = if actor.shown or not camera then Vector3.yAxis else camera.CFrame.UpVector
	for name, follower in actor.points do
		local list = pose.points and pose.points[name]
		local pixel = list and list[index]
		if pixel then
			local across = (pixel[1] - sprite.foot[1]) * sprite.studsPerPixel * (if actor.mirror then -1 else 1)
			local above = (sprite.cell[2] / 2 - pixel[2]) * sprite.studsPerPixel
			follower.Position = middle + right * across + up * above
		end
	end
end

local function showFrame(actor: Actor, now: number)
	local pose = actor.poses[actor.pose] or actor.poses[CLIPS.IDLE]
	-- A swing that waits for its hit holds the last frame of its wind-up.
	local elapsed = now - actor.poseStart
	local held = actor.poseHold ~= nil and elapsed >= actor.poseHold
	if actor.poseHold then
		elapsed = math.min(elapsed, actor.poseHold)
	end
	if actor.player and actor.tracks then
		-- A new pose starts its track where the pose's clock stands (a hit seeks to its impact); hitstop holds it.
		if actor.playing ~= actor.poseSerial then
			actor.playing = actor.poseSerial
			local track = actor.tracks[actor.pose] or actor.tracks[CLIPS.IDLE]
			AnimatedSprites.play(actor.player, track, pose.loop == true, elapsed)
		end
		if held then
			actor.player.TimePosition = elapsed
		end
		actor.player.Speed = if held or now < actor.frozenUntil then 0 else 1
		seatPoints(actor, pose, BattleQuad.index(pose, elapsed))
		return
	end
	local row, frame = BattleQuad.frame(pose, elapsed)
	local cell = Vector2.new(actor.sprite.cell[1], actor.sprite.cell[2]) * actor.sprite.scale
	local offset = Vector2.new(frame * cell.X, (row - 1) * cell.Y)
	if actor.mirror then
		actor.label.ImageRectOffset = offset + Vector2.new(cell.X, 0)
		actor.label.ImageRectSize = Vector2.new(-cell.X, cell.Y)
	else
		actor.label.ImageRectOffset = offset
		actor.label.ImageRectSize = cell
	end
	if actor.quads then
		local place = SpritePose.quadCFrame(actor.foot.WorldPosition, SpritePose.lift(actor.sprite), 0)
		-- Match the foot's authored horizontal anchor; the prefab has already baked its UV mirror.
		place *= CFrame.new((actor.sprite.cell[1] / 2 - actor.sprite.foot[1]) * actor.sprite.studsPerPixel, 0, 0)
		BattleQuad.show(actor, row, frame, place, actor.label.ImageTransparency)
	end
	seatPoints(actor, pose, BattleQuad.index(pose, elapsed))
end

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

-- Lights the sprites near `position` in `colour` this frame: `strength` (a PointLight's brightness) over `range` studs.
-- FxLibrary's effect lights call it each frame through the step; another light may too.
function BattleActors.lit(position: Vector3, colour: Color3, strength: number, range: number)
	if strength > 0 and range > 0 then
		table.insert(lamps, { position = position, colour = colour, strength = strength, range = range })
	end
end

-- The colour and the brightness share that this frame's lights give a sprite whose middle stands at `middle`.
local function litBy(middle: Vector3): (Color3, number)
	local total = 0
	local r = 0
	local g = 0
	local b = 0
	for _, lamp in lamps do
		local fall = 1 - (lamp.position - middle).Magnitude / lamp.range
		if fall > 0 then
			local share = Constants.LIT_GAIN * lamp.strength * fall * fall
			-- The light's hue at full value, so a dim colour does not shade the sprite.
			local c = lamp.colour
			local top = math.max(c.R, c.G, c.B, EPSILON)
			total += share
			r += share * c.R / top
			g += share * c.G / top
			b += share * c.B / top
		end
	end
	if total <= 0 then
		return Color3.new(1, 1, 1), 0
	end
	local amount = math.min(total, Constants.LIT_MOST)
	return Color3.new(1, 1, 1):Lerp(Color3.new(r / total, g / total, b / total), amount), amount
end

local function multiply(a: Color3, b: Color3): Color3
	return Color3.new(a.R * b.R, a.G * b.G, a.B * b.B)
end

local function scaleColour(colour: Color3, amount: number): Color3
	return Color3.new(colour.R * amount, colour.G * amount, colour.B * amount)
end

-- Back-side effect lights need the same capped fill as field quads; front-side lights also shade the normals.
local function quadFill(middle: Vector3): Color3
	local r = 0
	local g = 0
	local b = 0
	for _, lamp in lamps do
		local fall = math.max(0, 1 - (lamp.position - middle).Magnitude / lamp.range)
		local share = SpritePose.FILL * lamp.strength * fall * fall
		r += lamp.colour.R * share
		g += lamp.colour.G * share
		b += lamp.colour.B * share
	end
	local peak = math.max(r, g, b)
	local scale = if peak > SpritePose.GLOW_CAP then SpritePose.GLOW_CAP / peak else 1
	return Color3.new(r * scale, g * scale, b * scale)
end

-- What undoes the stage dim of the moment on a lifted sprite (BattleScreen's BattleStageDim): a colour that undoes its
-- tint channel by channel (scaled so the brightest stays 1: an ImageColor3 cannot lift a channel) and a gain on the
-- sprite's Brightness that gives back the tint's share and what the grade's brightness and contrast take from a middle
-- tone (LIFT_TONE). Its saturation stays. White and 1 while no dim holds.
local function undoDim(): (Color3, number)
	local grade = Lighting:FindFirstChild(ClientConstants.STAGE_DIM_NAME)
	if not (grade and grade:IsA("ColorCorrectionEffect") and grade.Enabled) then
		return WHITE, 1
	end
	local tint = grade.TintColor
	local r = math.max(tint.R, LEAST_TINT)
	local g = math.max(tint.G, LEAST_TINT)
	local b = math.max(tint.B, LEAST_TINT)
	local least = math.min(r, g, b)
	-- The tone that grades to LIFT_TONE: ((x + brightness) - 0.5) x (1 + contrast) + 0.5 = LIFT_TONE.
	local before = (Constants.LIFT_TONE - 0.5) / (1 + grade.Contrast) + 0.5 - grade.Brightness
	local gain = math.clamp(before / Constants.LIFT_TONE / least, 1, Constants.LIFT_MOST)
	return Color3.new(least / r, least / g, least / b), gain
end

-- The target choice's veil layer and how far the veil covers the stage (0 to 1), or nil and 0 while there is none.
local function veil(): (ScreenGui?, number)
	local gui = Players.LocalPlayer:FindFirstChild("PlayerGui")
	local layer = gui and gui:FindFirstChild(ClientConstants.FOCUS_LAYER_NAME)
	local frame = layer and layer:FindFirstChild(ClientConstants.TARGET_VEIL_NAME)
	if not (layer and layer:IsA("ScreenGui") and frame and frame:IsA("Frame")) then
		return nil, 0
	end
	return layer, math.clamp((1 - frame.BackgroundTransparency) / math.max(View.battle.veil, EPSILON), 0, 1)
end

-- Screen copies retain atlas sampling. Project the physical quad so their size follows its upright plane.
local function screenRect(actor: Actor, camera: Camera): (Vector2?, Vector2?)
	local shown = actor.shown
	if shown then
		local low = Vector2.new(math.huge, math.huge)
		local high = Vector2.new(-math.huge, -math.huge)
		for _, corner in { Vector2.new(-1, -1), Vector2.new(1, -1), Vector2.new(-1, 1), Vector2.new(1, 1) } do
			local world =
				shown.CFrame:PointToWorldSpace(Vector3.new(corner.X * shown.Size.X / 2, corner.Y * shown.Size.Y / 2, 0))
			local point = camera:WorldToViewportPoint(world)
			if point.Z <= 0 then
				return nil, nil
			end
			low = Vector2.new(math.min(low.X, point.X), math.min(low.Y, point.Y))
			high = Vector2.new(math.max(high.X, point.X), math.max(high.Y, point.Y))
		end
		return (low + high) / 2, high - low
	end
	local gui = actor.gui
	local centre = actor.foot.WorldPosition
		+ gui.StudsOffsetWorldSpace
		+ camera.CFrame:VectorToWorldSpace(gui.StudsOffset)
	local point = camera:WorldToViewportPoint(centre)
	if point.Z <= 0 then
		return nil, nil
	end
	local perStud = camera.ViewportSize.Y / (2 * point.Z * math.tan(math.rad(camera.FieldOfView) / 2))
	return Vector2.new(point.X, point.Y), Vector2.new(gui.Size.X.Scale * perStud, gui.Size.Y.Scale * perStud)
end

function BattleActors.screenRect(key: string, camera: Camera): (Vector2?, Vector2?)
	local actor = actors[key]
	if not actor then
		return nil, nil
	end
	return screenRect(actor, camera)
end

-- A lifted unit's copy over the veil: its frame of the moment where its billboard draws, at the same size (as
-- SpriteCutout places one), `cover` opaque; hidden when the unit is behind the camera.
local function cutout(actor: Actor, layer: ScreenGui, cover: number)
	local label = cutouts[actor.key]
	if not (label and label.Parent == layer) then
		if label then
			label:Destroy()
		end
		local made = Instance.new("ImageLabel")
		made.Name = "Lifted_" .. actor.key
		made.AnchorPoint = Vector2.new(0.5, 0.5)
		made.BackgroundTransparency = 1
		made.ResampleMode = Enum.ResamplerMode.Pixelated
		made.ZIndex = ClientConstants.CUTOUT_Z_INDEX
		made.Parent = layer
		cutouts[actor.key] = made
		label = made
	end
	local position, size = screenRect(actor, workspace.CurrentCamera)
	if not (position and size) then
		label.Visible = false
		return
	end
	label.Size = UDim2.fromOffset(size.X, size.Y)
	label.Position = UDim2.fromOffset(position.X, position.Y)
	if actor.player then
		AnimatedSprites.follow(label, actor.player)
	else
		label.Image = actor.label.Image
		label.ImageRectOffset = actor.label.ImageRectOffset
		label.ImageRectSize = actor.label.ImageRectSize
	end
	label.ImageTransparency = 1 - cover * (1 - actor.label.ImageTransparency)
	label.Visible = true
end

local function step(dt: number)
	local now = os.clock()
	for _, light in FxLibrary.shining() do
		BattleActors.lit(light.position, light.colour, light.brightness, light.range)
	end
	local undoColour, undoGain = undoDim()
	local veilLayer, cover = veil()
	if spot then
		local lit = spotKey and actors[spotKey]
		local target = if lit and not lit.koAt then Constants.SPOT_BRIGHTNESS else 0
		spot.Brightness += (target - spot.Brightness) * (1 - math.exp(-Constants.SPOT_RATE * dt))
		if lit then
			(spot.Parent :: Part).Position = lit.home + lit.offset + Vector3.new(0, Constants.SPOT_HEIGHT_STUDS, 0)
		end
	end
	for _, actor in actors do
		-- Hitstop: the pose and the move hold still while the unit is frozen.
		actor.dim += (actor.dimGoal - actor.dim) * (1 - math.exp(-Constants.DIM_RATE * dt))
		HitstopClock.step(actor, now)
		local frozen = now < actor.frozenUntil
		local t = if actor.moveLength > 0 then (now - actor.moveStart) / actor.moveLength else 1
		actor.offset = actor.moveFrom:Lerp(actor.moveTo, smooth(t))
		local breath = if actor.breathe and actor.pose == CLIPS.IDLE
			then Vector3.new(0, Constants.BREATH_STUDS * math.sin(now * 2 * math.pi * Constants.BREATH_HERTZ), 0)
			else Vector3.zero
		local feet = actor.home + actor.offset
		local jitter = if frozen and actor.jitter > 0
			then Vector3.new(2 * actor.jitter * math.noise(now * Constants.JITTER_RATE, actor.seed), 0, 0)
			else Vector3.zero
		actor.anchor.Position = feet + Vector3.new(0, Constants.MIDDLE_HEIGHT_STUDS, 0)
		actor.foot.WorldPosition = feet + breath + jitter
		actor.shadow.Position = Vector3.new(feet.X, actor.home.Y + Constants.SHADOW_LIFT_STUDS, feet.Z)
		if now < actor.whiteUntil then
			actor.gui.LightInfluence = 0
			actor.gui.Brightness = Constants.FLASH_BRIGHTNESS
			actor.label.ImageColor3 = Constants.FLASH_TINT
		elseif now < actor.blackUntil then
			actor.gui.LightInfluence = Constants.LIGHT_INFLUENCE
			actor.gui.Brightness = Constants.SPRITE_BRIGHTNESS
			actor.label.ImageColor3 = Constants.HURT_TINT
		else
			local colour = Color3.new(1, 1, 1)
			local amount = 0
			if #lamps > 0 then
				colour, amount = litBy(actor.anchor.Position)
			end
			-- The member of the moment takes the stage dim's inverse.
			local undo = if actor.lifted then undoColour else WHITE
			local gain = if actor.lifted then undoGain else 1
			actor.gui.LightInfluence = Constants.LIGHT_INFLUENCE
			actor.gui.Brightness = Constants.SPRITE_BRIGHTNESS * (1 + Constants.LIT_LIFT * amount) * gain
			local dim = actor.dim
			actor.label.ImageColor3 =
				Color3.new(colour.R * dim * undo.R, colour.G * dim * undo.G, colour.B * dim * undo.B)
		end
		-- Gone on KO (a foe's fade).
		local gone = if actor.koAt then math.clamp((now - actor.koAt) / Constants.KO_FADE_SECONDS, 0, 1) else 0
		actor.label.ImageTransparency = gone
		actor.blob.Transparency = Constants.SHADOW_TRANSPARENCY + (1 - Constants.SHADOW_TRANSPARENCY) * gone
		showFrame(actor, now)
		if actor.shown and actor.looks then
			local appearance = actor.looks[actor.shown]
			local tint = SpritePose.tint(actor.anchor.Position)
			local colour = WHITE
			local fill = BLACK
			if now < actor.whiteUntil then
				colour = Constants.FLASH_TINT
				fill = scaleColour(Constants.FLASH_TINT, Constants.QUAD_FLASH_FILL)
			elseif now < actor.blackUntil then
				colour = Constants.HURT_TINT
			else
				local undo = if actor.lifted then undoColour else WHITE
				local gain = if actor.lifted then undoGain else 1
				colour = scaleColour(undo, actor.dim)
				fill = multiply(quadFill(actor.anchor.Position), colour)
				if gain > 1 then
					local lift = scaleColour(multiply(tint, colour), (gain - 1) * Constants.LIFT_TONE)
					fill = Color3.new(fill.R + lift.R, fill.G + lift.G, fill.B + lift.B)
				end
			end
			appearance.Color = multiply(tint, colour)
			pcall(function()
				appearance.EmissiveTint = fill
			end)
		end
		-- Over the target choice's veil, the member of the moment as a copy on the veil's layer.
		local copy = cutouts[actor.key]
		if actor.lifted and veilLayer and cover > 0 then
			cutout(actor, veilLayer, cover)
		elseif copy then
			copy.Visible = false
		end
	end
	table.clear(lamps)
end

-- Builds the actors of a battle: units by key ({ side, sprite }) and their feet (slots by side and order).
function BattleActors.build(units: BattleTypes.Units, order: { string }, slots: BattleTypes.Stage<Vector3>)
	BattleActors.clear()
	local made = Instance.new("Folder")
	made.Name = Constants.FOLDER_NAME
	made.Parent = workspace
	folder = made
	local counts = { [SIDES.PARTY] = 0, [SIDES.ENEMY] = 0 }
	local preload: { string } = {}
	local seenAssets: { [number]: boolean } = {}
	local meshConsumers = {}
	local prefabs = ReplicatedStorage:FindFirstChild(SharedConstants.SPRITE_QUADS_FOLDER_NAME)
	for _, key in order do
		local unit = units[key]
		counts[unit.side] += 1
		local feet = (if unit.side == SIDES.PARTY then slots.party else slots.enemy)[counts[unit.side]]
		if not feet then
			warn(string.format("BattleActors: the stage has no %s slot %d for %s", unit.side, counts[unit.side], key))
		else
			local name = battleCharacter(unit.sprite)
			local sprite = Sprites.characters[name]
			local map = Poses.characters[name]
			if sprite and map then
				for _, id in SceneAssetIds.sprite(Sprites, name) do
					if id and id ~= 0 and not seenAssets[id] then
						seenAssets[id] = true
						table.insert(preload, SharedConstants.ASSET_URI_PREFIX .. tostring(id))
					end
				end
				local middle = feet + Vector3.new(0, Constants.MIDDLE_HEIGHT_STUDS, 0)
				local anchor = part("Actor_" .. key, Vector3.new(1, 1, 1), middle)
				local holder = part("Feet_" .. key, Vector3.one * 0.2, feet)
				local foot = Instance.new("Attachment")
				foot.Parent = holder
				local gui = Instance.new("BillboardGui")
				gui.Name = "Sprite"
				gui.Adornee = foot
				gui.Size, gui.StudsOffsetWorldSpace, gui.StudsOffset = SpritePose.billboard(sprite)
				gui.LightInfluence = Constants.LIGHT_INFLUENCE
				gui.Brightness = Constants.SPRITE_BRIGHTNESS
				gui.AlwaysOnTop = false
				local label = Instance.new("ImageLabel")
				label.BackgroundTransparency = 1
				label.Size = UDim2.fromScale(1, 1)
				label.ResampleMode = Enum.ResamplerMode.Pixelated
				label.Image = SpritePose.image(sprite.clips[BATTLE_CLIP].sheet)
				label.Parent = gui
				gui.Parent = holder
				local shadow = part("Shadow_" .. key, Constants.SHADOW_SIZE, feet)
				local blob = Instance.new("Decal")
				blob.Name = "Blob"
				blob.Face = Enum.NormalId.Top
				blob.Texture = SpritePose.image(SpritePose.BLOB_IMAGE)
				blob.Color3 = Color3.new(0, 0, 0)
				blob.Transparency = Constants.SHADOW_TRANSPARENCY
				blob.Parent = shadow
				local now = os.clock()
				actors[key] = {
					key = key,
					side = unit.side,
					sprite = sprite,
					poses = map.poses,
					mirror = map.mirror == true,
					anchor = anchor,
					foot = foot,
					gui = gui,
					label = label,
					shadow = shadow,
					blob = blob,
					home = feet,
					offset = Vector3.zero,
					moveFrom = Vector3.zero,
					moveTo = Vector3.zero,
					goal = Vector3.zero,
					moveStart = now,
					moveLength = 0,
					pose = CLIPS.IDLE,
					poseStart = now - math.random(),
					whiteUntil = 0,
					blackUntil = 0,
					clockAt = now,
					frozenAt = 0,
					frozenUntil = 0,
					jitter = 0,
					seed = math.random() * 100,
					koAt = nil,
					-- The enemies' scripted breath would lift their feet off the ground; their idle poses animate on
					-- their own.
					breathe = false,
					dim = 1,
					dimGoal = 1,
					lifted = false,
					poseSerial = 0,
					playing = -1,
				}
				local actor = actors[key]
				if AnimatedSprites.has(name) then
					-- The engine plays each pose; the frames come baked in the pose's facing, mirrors included.
					label.Image = ""
					local tracks = AnimatedSprites.poses(name, map.poses)
					actor.tracks = tracks
					actor.player = AnimatedSprites.player(label, tracks[CLIPS.IDLE])
				elseif sprite.battleQuad and (sprite.battleQuad.mirror == true) == actor.mirror then
					local prefab = prefabs and prefabs:FindFirstChild(name)
					if not BattleQuad.attach(actor, prefab, made) then
						warn("BattleActors: incomplete lit prefab for " .. name .. "; using atlas fallback")
					else
						table.insert(meshConsumers, actor.quadFolder)
					end
				end
				showFrame(actor, now)
			end
		end
	end
	local holder = part("TurnLight", Vector3.new(0.2, 0.2, 0.2), Vector3.zero)
	local light = Instance.new("PointLight")
	light.Range = Constants.SPOT_RANGE_STUDS
	light.Brightness = 0
	light.Color = Constants.SPOT_COLOUR
	light.Shadows = false
	light.Parent = holder
	spot = light
	spotKey = nil
	if #preload > 0 or #meshConsumers > 0 then
		task.spawn(function()
			local consumers = table.clone(meshConsumers)
			local temporary: { ImageLabel } = {}
			-- Bare asset URIs can choose the wrong provider. PNGs use image consumers; meshes use the
			-- actual cloned prefabs, including their SurfaceAppearances. No protected map reads are needed.
			for _, uri in preload do
				local image = Instance.new("ImageLabel")
				image.Image = uri
				table.insert(consumers, image)
				table.insert(temporary, image)
			end
			local ok, problem = pcall(function()
				ContentProvider:PreloadAsync(consumers)
			end)
			for _, image in temporary do
				image:Destroy()
			end
			if not ok and made.Parent then
				warn("BattleActors preload: " .. tostring(problem))
			end
		end)
	end
	connection = RunService.RenderStepped:Connect(step)
end

-- The ring under the lit unit, laid where it means to stand. The ring is a floor book, which stays where it is laid, so
-- it is laid again whenever that unit moves (BattleActors.move): laid once at its slot, it would stay there as the
-- member steps 3 studs out of the line, and show beside the member, not under it.
local function seatRing()
	if ring then
		ring:Stop()
		ring = nil
	end
	local actor = spotKey and actors[spotKey]
	if actor and not actor.koAt then
		-- Behind the unit, so its legs cover the ring's far half.
		ring = FxLibrary.loop(Constants.TURN_RING_BOOK, actor.home + actor.goal, { back = Constants.RING_BACK_STUDS })
	end
end

-- Lights the unit whose turn it is, with the ring under its feet; nil lets the light fade out.
function BattleActors.spotlight(key: string?)
	if key == spotKey then
		return
	end
	spotKey = key
	seatRing()
end

function BattleActors.get(key: string): Actor?
	return actors[key]
end

-- The moment's units: those in `keys` keep their full brightness, and the others dim a little (the party's to
-- ViewConfig.battle.dim, the foes' to dimFoe); nil brings every unit back to full.
function BattleActors.focus(keys: { string }?)
	for key, actor in actors do
		local lit = keys == nil or table.find(keys, key) ~= nil
		actor.dimGoal = if lit then 1 elseif actor.side == SIDES.PARTY then View.battle.dim else View.battle.dimFoe
	end
end

-- Lifts the units `keys` (the member of the moment) out of the stage's darkening: the stage dim's grade and the target
-- choice's veil; nil lifts none.
function BattleActors.lift(keys: { string }?)
	for key, actor in actors do
		actor.lifted = keys ~= nil and table.find(keys, key) ~= nil
	end
end

-- Switches a unit to a pose; a pose the sheet does not have falls back to idle. A counter reaction, or a swing that
-- waited for its hit (BattleActors.windUp), can start inside its declared contact frame, away from floating-point
-- boundaries. Poses without impactAt keep their original timing.
function BattleActors.pose(key: string, pose: string, atImpact: boolean?)
	local actor = actors[key]
	if actor and not actor.koAt then
		local now = os.clock()
		HitstopClock.step(actor, now)
		actor.pose = if actor.poses[pose] then pose else CLIPS.IDLE
		actor.poseSerial += 1
		actor.poseHold = nil
		local timing = actor.poses[actor.pose]
		local seek = if atImpact and timing.impactAt then timing.impactAt + 0.5 / timing.fps else 0
		actor.poseStart = now - seek
	end
end

-- Switches a unit to a swing that waits for its hit: the pose plays its wind-up and holds the last frame before its
-- contact frame (impactAt) until BattleActors.pose plays it from there, or any other pose takes its place. False,
-- with the unit as it was, for a pose that the sheet does not have or that declares no contact frame.
function BattleActors.windUp(key: string, pose: string): boolean
	local actor = actors[key]
	if not actor or actor.koAt then
		return false
	end
	local timing = actor.poses[pose]
	if not (timing and timing.impactAt and timing.impactAt > 0) then
		return false
	end
	BattleActors.pose(key, pose)
	actor.poseHold = math.max(0, timing.impactAt - 0.5 / timing.fps)
	return true
end

-- A part that follows the point `name` of a unit's sprite (BattlePoses `points`: the head of a staff), for an effect
-- that belongs there and not on the unit's middle. It stands on the point of the frame that shows, and stays there
-- through frames that do not have the point; before the first frame that has it, it stands on the unit's middle. Nil
-- for a unit whose poses never name the point.
function BattleActors.point(key: string, name: string): Part?
	local actor = actors[key]
	if not actor then
		return nil
	end
	local made = actor.points and actor.points[name]
	if made then
		return made
	end
	local named = false
	for _, pose in actor.poses do
		if pose.points and pose.points[name] then
			named = true
			break
		end
	end
	if not named then
		return nil
	end
	local follower = part("Point_" .. key .. "_" .. name, Vector3.one * 0.2, actor.anchor.Position)
	local points = actor.points or {}
	actor.points = points
	points[name] = follower
	local now = os.clock()
	HitstopClock.step(actor, now)
	showFrame(actor, now)
	return follower
end

-- Slides a unit's feet to `offset` from its slot over `length` seconds.
local function slide(actor: Actor, offset: Vector3, length: number)
	local now = os.clock()
	HitstopClock.step(actor, now)
	actor.moveFrom = actor.offset
	actor.moveTo = offset
	actor.moveStart = now
	actor.moveLength = length
end

-- Moves a unit's feet to `offset` from its slot over `length` seconds, and it means to stand there.
function BattleActors.move(key: string, offset: Vector3, length: number)
	local actor = actors[key]
	if actor then
		local moved = actor.goal ~= offset
		actor.goal = offset
		slide(actor, offset, length)
		if moved and key == spotKey then
			seatRing()
		end
	end
end

-- A step from a unit's slot toward another unit, where that one means to stand (a member stepped out of the line to
-- take a blow), stopping `gap` studs short. Toward its slot, a goblin that runs at a stepped-out member would stop
-- beside the member behind it.
function BattleActors.stepToward(key: string, toward: string, gap: number, length: number)
	local actor = actors[key]
	local other = actors[toward]
	if actor and other then
		local delta = other.home + other.goal - actor.home
		local flat = Vector3.new(delta.X, 0, delta.Z)
		local reach = math.max(0, flat.Magnitude - gap)
		BattleActors.move(key, if flat.Magnitude > 0 then flat.Unit * reach else Vector3.zero, length)
	end
end

function BattleActors.home(key: string, length: number)
	BattleActors.move(key, Vector3.zero, length)
end

-- A quick sway `by` studs from where the unit means to stand (a dodge), over `out` seconds, and back over `back`
-- seconds after `hold`; where it means to stand does not change.
function BattleActors.sway(key: string, by: Vector3, out: number, hold: number, back: number)
	local actor = actors[key]
	if not actor then
		return
	end
	slide(actor, actor.goal + by, out)
	task.delay(hold, function()
		if actors[key] == actor then
			slide(actor, actor.goal, back)
		end
	end)
end

-- Steps a unit out of its line by `stride` (studs, as the party steps: its X toward the foes), over `length` seconds; a
-- unit whose foes stand the other way along the stage (X) takes the step mirrored.
function BattleActors.forward(key: string, stride: Vector3, length: number)
	local actor = actors[key]
	if not actor then
		return
	end
	local sum = 0
	local count = 0
	for _, other in actors do
		if other.side ~= actor.side then
			sum += other.home.X
			count += 1
		end
	end
	local way = if count > 0
		then math.sign(sum / count - actor.home.X)
		else (if actor.side == SIDES.PARTY then -1 else 1)
	BattleActors.move(key, Vector3.new(way * math.abs(stride.X), stride.Y, stride.Z), length)
end

-- Flashes a unit lifted toward cream for `white` seconds, then in a hurt red for `black` seconds (0 for none: a
-- target's confirm).
function BattleActors.flash(key: string, white: number, black: number)
	local actor = actors[key]
	if actor then
		local now = os.clock()
		actor.whiteUntil = now + white
		actor.blackUntil = now + white + black
	end
end

-- Hitstop (Masahiro Sakurai's term): the units `keys` hold still for `seconds`; the one hit, `shaken`, trembles
-- `jitter` studs side to side while it holds.
function BattleActors.freeze(keys: { string }, seconds: number, shaken: string?, jitter: number?)
	local now = os.clock()
	for _, key in keys do
		local actor = actors[key]
		if actor then
			HitstopClock.freeze(actor, now, seconds)
			actor.jitter = if key == shaken then jitter or Constants.FREEZE_JITTER_STUDS else 0
		end
	end
end

-- A hit: a flash (cream, then hurt red) and a recoil away from the attacker; `heavy` for a Perfect or a Break.
function BattleActors.hit(key: string, from: string?, heavy: boolean?)
	local actor = actors[key]
	if not actor then
		return
	end
	local phase = if heavy then Constants.FLASH_HEAVY_SECONDS else Constants.FLASH_SHORT_SECONDS
	BattleActors.flash(key, phase, phase)
	local other = from and actors[from]
	local away = if other then Vector3.new(actor.home.X - other.home.X, 0, 0) else Vector3.new(1, 0, 0)
	local reach = if heavy then Constants.RECOIL_HEAVY_STUDS else Constants.RECOIL_STUDS
	local back = actor.offset + (if away.Magnitude > 0 then away.Unit * reach else Vector3.zero)
	-- The recoil comes back to where the unit means to stand when it ends, not where it stood: a counter lands after
	-- its foe has turned for home, and returning to the spot it was hit at would leave the foe inside the party line
	-- until its next action. Read when the recoil ends (otherwise a foe sent home during its own recoil goes back to
	-- the spot it had dashed to, and stands among the party through the next turns).
	slide(actor, back, Constants.RECOIL_OUT_SECONDS)
	task.delay(Constants.RECOIL_HOLD_SECONDS, function()
		if actors[key] == actor then
			slide(actor, actor.goal, Constants.RECOIL_BACK_SECONDS)
		end
	end)
end

-- One afterimage: the unit's frame of the moment left where it stands, tinted `colour`, fading out. It draws a
-- little behind the unit, so the unit covers it.
local function ghost(actor: Actor, colour: Color3)
	if actor.shown then
		local mesh = actor.shown:Clone()
		mesh.Name = "GhostQuad"
		mesh.CastShadow = false
		mesh.Transparency = Constants.GHOST_TRANSPARENCY
		local camera = workspace.CurrentCamera
		mesh.CFrame = actor.shown.CFrame + camera.CFrame.LookVector * Constants.GHOST_BEHIND_STUDS
		local appearance = mesh:FindFirstChildOfClass("SurfaceAppearance")
		if appearance then
			appearance.Color = colour
			pcall(function()
				appearance.EmissiveTint = BLACK
			end)
		end
		mesh.Parent = folder
		TweenService
			:Create(mesh, TweenInfo.new(Constants.GHOST_LIFE_SECONDS, Enum.EasingStyle.Quad), { Transparency = 1 })
			:Play()
		task.delay(Constants.GHOST_LIFE_SECONDS, function()
			mesh:Destroy()
		end)
		return
	end
	local holder = part("Ghost", Vector3.one * 0.2, actor.foot.WorldPosition)
	local gui = actor.gui:Clone()
	gui.Adornee = holder
	gui.LightInfluence = 0
	gui.Brightness = Constants.GHOST_BRIGHTNESS
	gui.StudsOffset = actor.gui.StudsOffset + Vector3.new(0, 0, -Constants.GHOST_BEHIND_STUDS)
	gui.Parent = holder
	local label = gui:FindFirstChildOfClass("ImageLabel") :: ImageLabel
	label.ImageColor3 = colour
	label.ImageTransparency = Constants.GHOST_TRANSPARENCY
	TweenService
		:Create(label, TweenInfo.new(Constants.GHOST_LIFE_SECONDS, Enum.EasingStyle.Quad), { ImageTransparency = 1 })
		:Play()
	task.delay(Constants.GHOST_LIFE_SECONDS, function()
		holder:Destroy()
	end)
end

-- Leaves afterimages of unit `key` for `seconds`, as it dashes.
function BattleActors.trail(key: string, seconds: number, colour: Color3)
	local actor = actors[key]
	if not actor then
		return
	end
	local untilTime = os.clock() + seconds
	task.spawn(function()
		while os.clock() < untilTime and actors[key] == actor and folder do
			ghost(actor, colour)
			task.wait(Constants.GHOST_GAP_SECONDS)
		end
	end)
end

-- A dash: a step toward `toward` that leaves afterimages and speed lines behind the runner.
function BattleActors.dash(key: string, toward: string, gap: number, length: number, colour: Color3)
	local actor = actors[key]
	local other = actors[toward]
	if not (actor and other) then
		return
	end
	BattleActors.stepToward(key, toward, gap, length)
	BattleActors.trail(key, length + Constants.DASH_TRAIL_EXTRA_SECONDS, colour)
	-- The speed lines are drawn for a run toward screen-left (-X); a run toward +X mirrors them.
	local lines = FxLibrary.loop(
		Constants.SPEED_LINES_BOOK,
		actor.foot,
		{ mirror = other.home.X > actor.home.X, back = Constants.SPEED_LINES_BACK_STUDS }
	)
	task.delay(length + Constants.SPEED_LINES_EXTRA_SECONDS, function()
		lines:Stop()
	end)
end

function BattleActors.ko(key: string)
	local actor = actors[key]
	if actor and not actor.koAt then
		local now = os.clock()
		HitstopClock.step(actor, now)
		actor.pose = if actor.poses[CLIPS.KO] then CLIPS.KO else CLIPS.IDLE
		actor.poseSerial += 1
		actor.poseHold = nil
		actor.poseStart = now
		actor.koAt = now + (if actor.side == SIDES.ENEMY then Constants.KO_FADE_DELAY_SECONDS else NEVER)
	end
end

-- Stands a KO'd party member up again (a Revive).
function BattleActors.revive(key: string)
	local actor = actors[key]
	if actor and actor.koAt then
		local now = os.clock()
		HitstopClock.step(actor, now)
		actor.koAt = nil
		actor.pose = CLIPS.IDLE
		actor.poseSerial += 1
		actor.poseHold = nil
		actor.poseStart = now
		actor.label.ImageTransparency = 0
		actor.blob.Transparency = Constants.SHADOW_TRANSPARENCY
	end
end

-- Where effects play on a unit: its anchor part (about its middle) and its feet.
function BattleActors.anchor(key: string): Part?
	local actor = actors[key]
	return actor and actor.anchor
end

function BattleActors.feet(key: string): Vector3?
	local actor = actors[key]
	return actor and (actor.home + actor.offset)
end

-- The part of a battle sheet that stands for a unit in the UI: its image, offset and size, whether it is mirrored,
-- and the sheet's pixels to an art pixel. It is the head and shoulders of the idle pose's first frame
-- (Portraits.json, tools/portrait_crops.py), or the whole frame when there is no crop or `whole` asks for it.
function BattleActors.portrait(sprite: string, whole: boolean?): (string, Vector2, Vector2, boolean, number)
	local name = battleCharacter(sprite)
	local record = Sprites.characters[name]
	local map = Poses.characters[name]
	if not (record and map) then
		return "", Vector2.zero, Vector2.zero, false, 1
	end
	local idle = map.poses[CLIPS.IDLE]
	local cell = Vector2.new(record.cell[1], record.cell[2]) * record.scale
	local corner = Vector2.new(idle.frames[1] * cell.X, (idle.row - 1) * cell.Y)
	local crop = Portraits.characters[name]
	if crop and not whole then
		return SpritePose.image(record.clips[BATTLE_CLIP].sheet),
			corner + Vector2.new(crop.x, crop.y),
			Vector2.new(crop.size, crop.size),
			map.mirror == true,
			record.scale
	end
	return SpritePose.image(record.clips[BATTLE_CLIP].sheet), corner, cell, map.mirror == true, record.scale
end

function BattleActors.clear()
	if connection then
		connection:Disconnect()
		connection = nil
	end
	if folder then
		folder:Destroy()
		folder = nil
	end
	actors = {}
	if ring then
		ring:Stop()
		ring = nil
	end
	for _, label in cutouts do
		label:Destroy()
	end
	cutouts = {}
	spot = nil
	spotKey = nil
end

return BattleActors
