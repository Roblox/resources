-- Characters drawn as one AnimatedImage (Early Access): the whole cast is one asset, imported from
-- art/sprites/animated/cast.aseprite (tools/sprites/make_animated.py --cast), Sprites.json `animated`. Its tracks are
-- "<character>.<clip>_<facing>" for field characters and "<character>.cell_<row>_<column>" (one frame each) for battle
-- characters. An AnimationPlayer under the sprite's ImageLabel plays a track and the engine steps its frames, so no
-- script moves an ImageRect, and the asset loads every frame when it loads; TextureResidency holds it under a cover
-- until it has (unheld, the published game draws it white and then blurred at first in the desktop app). The player is
-- driven by its Clip parameter (SetParameter("Clip", track) starts the track; setting AnimationPlayer.Track does
-- nothing in some builds), Loop, Speed and TimePosition. Battle poses replay cells in their own order and timing
-- (BattlePoses.json), so each is a track that AnimatedImageService builds once from the cells' frames at run time.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.GameShared
local SharedConstants = require(Shared.Constants)
local SharedTypes = require(Shared.Types)
local SpritePose = require(Shared.SpritePose)
local Sprites = require(Shared.Sprites) :: SharedTypes.Sprites
local Constants = require(script.Constants)

-- One frame of a clip built at run time: a frame of the cast by its name, held for Duration seconds.
type ClipFrame = { FrameName: string, Duration: number }

local AnimatedSprites = {}
-- AnimationPlayer's parameters are Early Access: a build that refuses them ("SetParameter is not available yet!", as
-- Studio 0.748 did once its channel moved on) draws every character the way it drew before, so the cast counts as
-- animated only where the engine takes a Clip. A build that won't let scripts create an AnimationPlayer at all
-- ("lacking capability RobloxScript") counts the same.
local function engineTakesClips(): boolean
	local ok, err = pcall(function()
		local probe = Instance.new("AnimationPlayer")
		probe:SetParameter(Constants.CLIP_PARAMETER, "")
		probe:Destroy()
	end)
	if not ok then
		warn(
			"AnimatedSprites: AnimationPlayer is not available in this build ("
				.. tostring(err)
				.. "); sprites draw without it"
		)
		return false
	end
	return true
end
local record: SharedTypes.AnimatedCast? = if engineTakesClips() then Sprites.animated else nil
local members: { [string]: boolean } = {}
for _, name in if record then record.characters else {} do
	members[name] = true
end
local poseClips: { [string]: { [string]: string } } = {}

-- The service that builds clips: AnimatedImageService until Studio 0.749, whose GetService gives nil for it and which
-- moved its clip calls (AddAnimatedImageClipAsync, GetAnimatedImageClipFramesAsync) onto AnimationClipProvider.
-- The result is `any`: the two services are unrelated classes, and the engine's types give the older one no clip calls.
local function clipService(): any
	local ok, service = pcall(game.GetService, game, "AnimatedImageService")
	if ok and service then
		return service
	end
	return game:GetService("AnimationClipProvider")
end

-- The Content that holds the cast's tracks. Nil without an animated record.
function AnimatedSprites.content(): Content?
	if not record then
		return nil
	end
	return Content.fromUri(SharedConstants.ASSET_URI_PREFIX .. tostring(record.id))
end

-- Whether a Sprites.json character draws from the cast's AnimatedImage.
function AnimatedSprites.has(name: string): boolean
	return members[name] == true
end

-- The track that plays a field clip in a facing.
function AnimatedSprites.track(name: string, clip: string, facing: string): string
	return string.format(Constants.FIELD_TRACK_FORMAT, name, clip, facing)
end

-- A track the character certainly has: its front idle, or a battle character's first cell.
function AnimatedSprites.firstTrack(name: string): string
	local character = Sprites.characters[name]
	local battle = character and character.battleQuad
	if battle and battle.cells[1] then
		return string.format(Constants.CELL_TRACK_FORMAT, name, battle.cells[1].row, battle.cells[1].column)
	end
	return AnimatedSprites.track(name, Constants.CLIPS.IDLE, SpritePose.FACINGS.FRONT)
end

-- An AnimationPlayer on `label`, looping `track`.
function AnimatedSprites.player(label: ImageLabel, track: string): AnimationPlayer
	local player = Instance.new("AnimationPlayer")
	player.AnimationContent = AnimatedSprites.content() :: Content
	player.Loop = true
	player.Parent = label
	player:SetParameter(Constants.CLIP_PARAMETER, track)
	player:Play()
	return player
end

-- Starts `track` on `player` from its first frame (or `at` seconds in), looping or not, from `content` or else the
-- cast (AnimatedSprites.content). A player of another asset passes its own: BakedLight's tracks live in the baked
-- files, and a play that put the cast back under them would leave none of its paintings drawn.
function AnimatedSprites.play(player: AnimationPlayer, track: string, loop: boolean, at: number?, content: Content?)
	content = content or AnimatedSprites.content() :: Content
	if player.AnimationContent.Uri ~= content.Uri then
		player.AnimationContent = content
	end
	player.Loop = loop
	player:SetParameter(Constants.CLIP_PARAMETER, track)
	player:Play()
	if at and at > 0 then
		player.TimePosition = at
	end
end

-- Keeps `label`'s own AnimationPlayer on `source`'s track, time and speed: a screen copy of an animated sprite (a
-- lifted unit, a target's cutout) shows the frame its original shows.
function AnimatedSprites.follow(label: ImageLabel, source: AnimationPlayer)
	local copy = label:FindFirstChildOfClass("AnimationPlayer")
	local track = source:GetParameter(Constants.CLIP_PARAMETER)
	if not copy then
		copy = AnimatedSprites.player(label, track)
	elseif copy:GetParameter(Constants.CLIP_PARAMETER) ~= track then
		AnimatedSprites.play(copy, track, source.Loop)
	end
	local player = copy :: AnimationPlayer
	player.Loop = source.Loop
	player.TimePosition = source.TimePosition
	player.Speed = source.Speed
end

-- The tracks of a battle character's poses ({pose: track}), built once a session from its cell frames: each pose's
-- columns of its row, each held 1 / fps. Yields while AnimatedImageService answers.
function AnimatedSprites.poses(name: string, poses: { [string]: SharedTypes.BattlePose }): { [string]: string }
	if poseClips[name] then
		return poseClips[name]
	end
	local service = clipService()
	local content = AnimatedSprites.content() :: Content
	local frameOf: { [string]: string } = {}
	local clips: { [string]: string } = {}
	for poseName, pose in poses do
		local frames: { ClipFrame } = {}
		for _, column in pose.frames do
			local cell = string.format(Constants.CELL_TRACK_FORMAT, name, pose.row, column)
			if not frameOf[cell] then
				local found = service:GetAnimatedImageClipFramesAsync(content, cell)
				frameOf[cell] = found and found[1] and found[1].FrameName
			end
			assert(frameOf[cell], "AnimatedSprites: the cast has no track " .. cell)
			table.insert(frames, { FrameName = frameOf[cell], Duration = 1 / pose.fps })
		end
		local track = string.format(Constants.POSE_TRACK_FORMAT, name, poseName)
		service:AddAnimatedImageClipAsync(content, track, frames)
		clips[poseName] = track
	end
	poseClips[name] = clips
	return clips
end

return AnimatedSprites
