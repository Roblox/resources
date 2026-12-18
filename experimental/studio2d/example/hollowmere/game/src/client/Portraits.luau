-- Finds a speaker's face in the art of the map that the player is on. The Studio2D runtime
-- gives each client a read-only copy of that map, which it calls a replica.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Where the Studio2D plugin's Game setup puts the runtime.
local RUNTIME_FOLDER = "Studio2D"
local RUNTIME_MODULE = "TileMap"
-- The attribute on this module that says why the last face was not found.
local PROBLEM_ATTRIBUTE = "PortraitProblem"
-- The two kinds of art that an object's state can have: one still image (a slice), or an
-- animated character.
local ART_KINDS = table.freeze({ SLICE = "slice", CHARACTER = "character" })
-- A face comes from the first frame of the character's idle clip, facing down.
local FACE_CLIP = "idle"
local FACE_FACING = "down"
-- The head starts this far down a character's frame, as a fraction of the frame's height.
local HEAD_TOP = 1 / 4

local Portraits = {}

local cache: { [string]: any } = {}

local function frameSlice(map, art): string?
	if art.kind == ART_KINDS.SLICE then
		return art.slice
	elseif art.kind == ART_KINDS.CHARACTER then
		local character = map:GetCharacter(art.sprite)
		local clips = character and character.clips
		local clip = clips and (clips[art.clip] or clips[FACE_CLIP])
		local facings = clip and clip.facings
		local frames = facings and (facings[FACE_FACING] or select(2, next(facings)))
		return frames and frames[1] and frames[1].slice
	end
	return nil
end

-- Why the last face was not found, readable in Studio as an attribute on this module.
local function problem(text: string?)
	script:SetAttribute(PROBLEM_ATTRIBUTE, text)
end

local function resolve(key: string)
	-- A place can hold the game's scripts and not the runtime, so this does not expect it.
	local root = ReplicatedStorage:FindFirstChild(RUNTIME_FOLDER)
	local module = root and root:FindFirstChild(RUNTIME_MODULE)
	if not module then
		problem("ReplicatedStorage.Studio2D.TileMap is missing")
		return nil
	end
	local TileMap = require(module) :: any
	local ok, map = pcall(TileMap.OpenReplica)
	if not ok or not map then
		problem("OpenReplica: " .. tostring(map))
		return nil
	end
	local found = nil
	local resolved, failure = pcall(function()
		local object = map:GetObject(key)
		local record = object and object:Get()
		local state = record and record.states and record.states[record.state]
		local sliceId = state and state.art and frameSlice(map, state.art)
		if not sliceId then
			problem(key .. " has no frame on this map")
		elseif not map.GetSliceImage then
			problem(
				string.format("runtime %s has no GetSliceImage; %s uses %s", tostring(TileMap.version), key, sliceId)
			)
		else
			found = map:GetSliceImage(sliceId)
			problem(if found then nil else sliceId .. " has no image")
		end
	end)
	if not resolved then
		problem(tostring(failure))
	end
	pcall(map.Destroy, map)
	return found
end

-- Hollowmere's actors are 16 by 32 with the head in the second quarter, so the face is a
-- square as wide as the frame, starting a quarter of the way down.
function Portraits.face(key: string?)
	if type(key) ~= "string" then
		return nil
	end
	if cache[key] == nil then
		local art = resolve(key)
		local numbers = art and type(art.x) == "number" and type(art.y) == "number"
		numbers = numbers and type(art.w) == "number" and type(art.h) == "number"
		if art and not (numbers and type(art.image) == "string") then
			problem("GetSliceImage returned an unexpected shape")
			art = nil
		end
		if art then
			local side = math.min(art.w, art.h)
			local top = math.min(math.floor(art.h * HEAD_TOP), art.h - side)
			cache[key] = {
				image = art.image,
				offset = Vector2.new(art.x, art.y + top),
				size = Vector2.new(side, side),
			}
		end
	end
	return cache[key]
end

return Portraits
