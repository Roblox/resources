--!strict

local RunService = game:GetService("RunService")

local AudioEvents = require(script.AudioEvents)
local DebugOutput = require(script.DebugOutput).new("[AnimEventsModule]")
local Types = require(script.Types)

type RayMode = Types.RayMode
type AnimEvent = Types.AnimEvent
type AnimDefinition = Types.AnimDefinition
type Tracked = Types.Tracked

local TrackedAnimations: { [string]: AnimDefinition } = {
	-- Keys are Animation instance names OR known animation IDs; a character's name-matched animation overrides the default ID
	RunAnim = {
		defaultID = "10921261968",
		events = {
			-- "trackTime" is an exact time in seconds from the start of the track's loop
			-- "eventName" is checked as an identity for the event when it's processed
			-- "eventParam" allows for finer identity of the event such as a body part name
			-- "once" set to true fires the event only on the first pass after the track starts
			-- "raycast" is "Down" for raycast toward ground (default), "Forward" for raycast in front of character, "None" for no raycast
			{ trackTime = 0.18, eventName = "FootStep", eventParam = "LeftFoot" },
			{ trackTime = 0.4925, eventName = "FootStep", eventParam = "RightFoot" },
		},
	},
	ClimbAnim = {
		defaultID = "10921257536",
		events = {
			{ trackTime = 0.43, eventName = "LadderGrip", raycast = "Forward" },
			{ trackTime = 1.2, eventName = "LadderGrip", raycast = "Forward" },
		},
	},
	Swim = {
		defaultID = "10921264784",
		events = {
			{ trackTime = 0.13, eventName = "SwimStrokeDeep", raycast = "None" },
			{ trackTime = 0.3, eventName = "SwimStrokeDeep", raycast = "None" },
			{ trackTime = 1.23, eventName = "SwimStrokeDeep", raycast = "None" },
			{ trackTime = 1.4, eventName = "SwimStrokeDeep", raycast = "None" },
		},
	},
	SwimIdle = {
		defaultID = "10921265698",
		events = {
			{ trackTime = 0.08, eventName = "SwimStrokeIdle", eventParam = "UpperTorso", raycast = "None" },
			{ trackTime = 1.38, eventName = "SwimStrokeIdle", eventParam = "LeftFoot", raycast = "None" },
			{ trackTime = 2.83, eventName = "SwimStrokeIdle", eventParam = "RightFoot", raycast = "None" },
		},
	},
	-- Add more animations and track times/events as needed
	--[[
	AnimationName = { -- Animation instance name and default ID used by character's Animate script
		defaultID = "",
		events = {
			{ trackTime = 0.2, eventName = "", eventParam = "" },
			{ trackTime = 0.4, eventName = "", eventParam = "" },
		}
	},
	["AnimationID"] = { -- Specific animation ID running through character's Animator
		events = {
			{ trackTime = 0.2, eventName = "", eventParam = "" },
			{ trackTime = 0.4, eventName = "", eventParam = "" },
		}
	},
	--]]
}

local connection: RBXScriptConnection? = nil
local trackedCharacters: { [Model]: Tracked } = {}
local catchupWindow: { [string]: number } = {}
for name, definition in TrackedAnimations do
	local times = {}
	for _, animEvent in definition.events do
		table.insert(times, animEvent.trackTime)
	end
	table.sort(times)
	local window = 0.25
	for i = 2, #times do
		local gap = times[i] - times[i - 1]
		if gap > 0 then
			window = math.min(window, gap)
		end
	end
	catchupWindow[name] = window
end

local AnimEventsModule = {}

local function resolveAnimationFormats(character: Model): { [string]: { string } }
	local IDs: { [string]: string } = {}
	for _, animation in character:QueryDescendants("Animation") do
		local matchedID = string.match((animation :: Animation).AnimationId, "%d+")
		if matchedID then
			IDs[animation.Name] = matchedID
		end
	end
	local formats: { [string]: { string } } = {}
	for key, definition in TrackedAnimations do
		local animID = if string.match(key, "^%d+$") then key else IDs[key] or definition.defaultID
		if animID then
			formats[key] = {
				"rbxassetid://" .. animID,
				"https://www.roblox.com/asset/?id=" .. animID,
				"http://www.roblox.com/asset/?id=" .. animID
			}
		end
	end
	return formats
end

local function findTrack(data: Tracked, name: string): AnimationTrack?
	local known = data.cached[name]
	if known then
		return data.animator:GetTrackByAnimationId(known)
	end

	local formats = data.animationFormats[name]
	if not formats then return nil end

	for _, format in formats do
		local track = data.animator:GetTrackByAnimationId(format)
		if track then
			data.cached[name] = format
			return track
		end
	end
	return nil
end

-- Function to process animation events by name with parameter handling
local function processEvent(character: Model, eventName: string?, eventParam: string?, raycast: RayMode?)
	if RunService:IsResimulating() then return end -- Prevent events from refiring because of resimulation
	local data = trackedCharacters[character]
	if not data then return end

	local root = character.PrimaryPart
	if not (root and root:IsA("BasePart")) then
		DebugOutput("No valid root/primary part for", character.Name)
		return
	end

	-- If event param matches a character body part, use it for positional accuracy of effects
	local namedPart = eventParam and character:FindFirstChild(eventParam)
	local eventPart: BasePart = if namedPart and namedPart:IsA("BasePart") then namedPart else root

	-- Raycast from root part or event part to get material name; "None" skips it and leaves no material
	local materialName: string? = nil
	if raycast ~= "None" then
		local rayOrigin: Vector3, rayVector: Vector3
		if raycast == "Forward" then
			local forward = root.CFrame.LookVector
			rayOrigin = eventPart.Position - forward * 1
			rayVector = forward * 4
		else
			rayOrigin = eventPart.Position + Vector3.yAxis
			rayVector = Vector3.yAxis * -10
		end
		local raycastResult = workspace:Raycast(rayOrigin, rayVector, data.raycastParams)
		if not raycastResult then
			DebugOutput(character.Name, "registered no hit for", eventPart, "on", eventName)
			return
		end
		-- A hit part can name an attribute override material; otherwise the part's Enum.Material is used
		local hitPart = raycastResult.Instance :: BasePart
		local override = hitPart:GetAttribute("OverrideMaterial")
		materialName = if type(override) == "string" then override
			elseif hitPart.MaterialVariant ~= "" then hitPart.MaterialVariant
			else raycastResult.Material.Name
	end

	-- Play audio for the event
	AudioEvents.playAudio(character, eventName, eventPart, materialName)
end

-- Function that fires every animation event whose time falls in the stretch of playback since the previous step
local function fireEventsBetween(character: Model, trackLength: number, events: { AnimEvent }, fromTime: number, toTime: number, pastFirstPass: boolean, mirror: boolean)
	local wrapped = toTime > trackLength
	for _, animEvent in events do
		local t = if mirror then trackLength - animEvent.trackTime else animEvent.trackTime
		local repeats = not animEvent.once
		-- One-time events are skipped once that pass is no longer the first
		local inThisPass = t > fromTime and t <= toTime and (repeats or not pastFirstPass)
		-- The pass a wrapped step runs into is never the first; only repeating events fire there
		local inNextPass = wrapped and repeats and t + trackLength > fromTime and t + trackLength <= toTime
		if inThisPass or inNextPass then
			processEvent(character, animEvent.eventName, animEvent.eventParam, animEvent.raycast)
		end
	end
end

-- Function to run every step as connected by PostSimulation routine
local function step()
	for character, data in trackedCharacters do
		for name, definition in TrackedAnimations do
			local events = definition.events
			local track = findTrack(data, name)
			local trackLength = track and track.Length or 0
			if track and track.IsPlaying and trackLength > 0 then
				local currentTime = if track.Looped
					then track.TimePosition % trackLength
					else math.min(track.TimePosition, trackLength)
				local state = data.state[name]
				if not state then
					-- A new track replays its last moments which are behind it in the direction it's playing
					local direction = if track.Speed < 0 then -1 else 1
					state = {
						lastTime = currentTime - catchupWindow[name] * direction,
						pastFirstPass = false,
					}
					data.state[name] = state
				end
				local lastTime = state.lastTime
				-- Signed distance moved since the last step; around a loop, the shorter way is the real one
				local delta = currentTime - lastTime
				if track.Looped then
					local half = trackLength / 2
					if delta > half then
						delta -= trackLength
					elseif delta < -half then
						delta += trackLength
					end
				end
				if delta ~= 0 then
					local reachedTime = lastTime + delta -- May run past either end of the loop
					if delta > 0 then
						fireEventsBetween(character, trackLength, events, lastTime, reachedTime, state.pastFirstPass, false)
					else
						-- Reverse playback is forward playback on a mirrored timeline
						fireEventsBetween(character, trackLength, events, trackLength - lastTime, trackLength - reachedTime, state.pastFirstPass, true)
					end
					if reachedTime > trackLength or reachedTime < 0 then
						state.pastFirstPass = true
					end
				end
				state.lastTime = currentTime
			else
				data.state[name] = nil
			end
		end
	end
end

-- Function that connects incoming characters for animation watch
function AnimEventsModule.watchCharacter(character: Model)
	if trackedCharacters[character] then return end

	local humanoid = character:WaitForChild("Humanoid", 5)
	if not (humanoid and humanoid:IsA("Humanoid")) then
		DebugOutput("No valid Humanoid for", character.Name)
		return
	end

	local animator = humanoid:WaitForChild("Animator", 5)
	if not (animator and animator:IsA("Animator")) then
		DebugOutput("No valid Animator for", character.Name)
		return
	end

	character:WaitForChild("Animate", 5)
	if not character:IsDescendantOf(workspace) then return end
	if trackedCharacters[character] then return end

	if not connection then
		connection = RunService.PostSimulation:Connect(step)
		DebugOutput("Starting PostSimulation routine")
	end

	local stateConnection = humanoid.StateChanged:Connect(function(prevState, newState)
		if newState == Enum.HumanoidStateType.Landed then
			processEvent(character, "Landed")
		end
		if prevState == Enum.HumanoidStateType.Swimming then
			character:SetAttribute("WaterSurface", nil) -- After swimming, clear any stored surface measurement
		end
	end)

	local raycastParams = RaycastParams.new()
	raycastParams.IgnoreWater = true
	raycastParams.ExcludeInstances = { character }

	trackedCharacters[character] = {
		animator = animator,
		animationFormats = resolveAnimationFormats(character),
		state = {},
		cached = {},
		stateConnection = stateConnection,
		raycastParams = raycastParams,
	}

	DebugOutput("Watching", character.Name)
end

-- Function that removes characters which die, exit, or stream out
function AnimEventsModule.removeCharacter(character: Model)
	if not trackedCharacters[character] then return end
	trackedCharacters[character].stateConnection:Disconnect()
	trackedCharacters[character] = nil
	DebugOutput("Stop watching", character.Name)

	if next(trackedCharacters) == nil then
		if connection then
			connection:Disconnect()
			connection = nil
		end
		DebugOutput("Stopping PostSimulation routine (no characters)")
	end
end

return AnimEventsModule