-- The portals between the areas. Each area is its own stage, with
-- its own light and composition, and a gate at each of its ends takes a player to the next area's gate: a BasePart
-- tagged Portal under an area, with the attributes Target (an area under workspace.Areas) and Arrive (the Name of a
-- BasePart tagged PortalArrival under that area).
--
-- Ten times a second the server looks for a player who is alive, out of battle and not travelling, and whose root part
-- stands inside a portal's box. That player travels: the server marks it Travelling, anchors its root and sends
-- PortalNet "leave" { id, target, arrive, fade }; the client fades to black (src/client/PortalFade) and answers
-- "dark" (id); the server, after the dark or FADE_SECONDS + 1 s at most, sets the character's feet on the floor at
-- the arrival point, facing along the point's front, and sends "arrive" { id, area, at }. The client prepares the
-- scene and answers "ready"; the server sends "release", then frees the root only after "visible" confirms the fade
-- finished.
-- A battle that starts meanwhile cancels the move ("cancel" { id }),
-- and the battle keeps the root anchored. After an arrival (or a cancel) no portal takes the player for GRACE_SECONDS,
-- and a portal the player stood in then takes it only after it has walked out of it, so the reverse portal at the
-- arrival never sends it straight back.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.GameShared
local SceneTransit = require(Shared.SceneTransit)
local CameraFrame = require(Shared.CameraFrame)
local SharedConstants = require(Shared.Constants)
local Types = require(Shared.Types)
local Constants = require(script.Constants)

local PHASES = SceneTransit.PHASES
local KINDS = SceneTransit.KINDS
local REPORTS = SceneTransit.REPORTS
local CANCEL_REASONS = Constants.CANCEL_REASONS
local PROBLEMS = Constants.PROBLEMS

local Portals = {}

-- An entry as the server keeps it: SceneTransit's record and, on the same table, the character it moves, whether its
-- root was anchored before, the last message sent for it (which a "sync" repeats) and, for an entry at a spawn, the
-- spawn point the character was found at.
type Transit = Types.SceneTransit & {
	character: Model,
	root: BasePart,
	humanoid: Humanoid,
	wasAnchored: boolean,
	kind: string?,
	data: Types.SceneTransitMessage?,
	spawnLocation: string?,
}
type Grace = { untilAt: number, inside: { [BasePart]: boolean } }

local started = false
local remote: RemoteEvent
local nextId = 0
local transits: { [Player]: Transit } = {}
local graces: { [Player]: Grace } = {}
local warned: { [Instance]: string } = {}

-- Whether `point` lies inside the portal's box, give or take REACH_STUDS.
local function holds(portal: BasePart, point: Vector3): boolean
	local p = portal.CFrame:PointToObjectSpace(point)
	local half = portal.Size / 2
	local reach = Constants.REACH_STUDS
	return math.abs(p.X) <= half.X + reach and math.abs(p.Y) <= half.Y + reach and math.abs(p.Z) <= half.Z + reach
end

-- The portals the place holds: BaseParts tagged Portal under workspace.Areas.
local function portals(): { BasePart }
	local areas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
	local list = {}
	if not areas then
		return list
	end
	for _, item in CollectionService:GetTagged(SharedConstants.PORTAL_TAG) do
		if item:IsA("BasePart") and item:IsDescendantOf(areas) then
			table.insert(list, item)
		end
	end
	return list
end

-- What a portal leads to: its Target area and the arrival point there that its Arrive names, or nil and the reason.
function Portals.resolve(portal: BasePart): (Instance?, BasePart?, string?)
	local areas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
	local target = portal:GetAttribute(SharedConstants.TARGET_ATTRIBUTE)
	local arrive = portal:GetAttribute(SharedConstants.ARRIVE_ATTRIBUTE)
	if typeof(target) ~= "string" or target == "" then
		return nil, nil, PROBLEMS.NO_TARGET
	end
	if typeof(arrive) ~= "string" or arrive == "" then
		return nil, nil, PROBLEMS.NO_ARRIVE
	end
	local area = areas and areas:FindFirstChild(target)
	if not area then
		return nil, nil, string.format(Constants.TARGET_NOT_AREA_PROBLEM_FORMAT, target)
	end
	local found: BasePart? = nil
	for _, item in CollectionService:GetTagged(SharedConstants.PORTAL_ARRIVAL_TAG) do
		if item.Name == arrive and item:IsA("BasePart") and item:IsDescendantOf(area) then
			if found then
				return nil, nil, string.format(Constants.TWO_ARRIVALS_PROBLEM_FORMAT, arrive, target)
			end
			found = item
		end
	end
	if not found then
		return nil, nil, string.format(Constants.NO_ARRIVAL_PROBLEM_FORMAT, arrive, target)
	end
	return area, found, nil
end

-- Where the feet stand at an arrival point: on the floor under its centre (a ray through colliders only, past every
-- character), facing level along its front. Without a floor, at the bottom of the point's part.
local function landing(arrival: BasePart): CFrame
	local at = arrival.Position
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local skip: { Instance } = { arrival }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(skip, player.Character)
		end
	end
	params.FilterDescendantsInstances = skip
	params.RespectCanCollide = true
	local hit = workspace:Raycast(
		at + Vector3.new(0, Constants.FLOOR_RAY_UP_STUDS, 0),
		Vector3.new(0, -Constants.FLOOR_RAY_DOWN_STUDS, 0),
		params
	)
	local feet = if hit then hit.Position else at - Vector3.new(0, arrival.Size.Y / 2, 0)
	local look = arrival.CFrame.LookVector * Vector3.new(1, 0, 1)
	if look.Magnitude < 1e-3 then
		look = Vector3.zAxis
	end
	feet += Vector3.new(0, Constants.FEET_LIFT_STUDS, 0)
	return CFrame.lookAt(feet, feet + look.Unit)
end

-- How far the root part stands over the feet (an R6 rig's HipHeight is 0 and its legs 2 studs long).
local function rootLift(root: BasePart, humanoid: Humanoid): number
	local hip = if humanoid.RigType == Enum.HumanoidRigType.R15 then humanoid.HipHeight else 2
	return root.Size.Y / 2 + hip
end

-- The portals whose boxes hold `point`.
local function holding(point: Vector3): { [BasePart]: boolean }
	local inside = {}
	for _, portal in portals() do
		if holds(portal, point) then
			inside[portal] = true
		end
	end
	return inside
end

-- Only the matching transit may release this root; death/respawn invalidates every pending wait.
local function alive(player: Player, transit: Transit): boolean
	return transits[player] == transit
		and player.Parent == Players
		and player.Character == transit.character
		and transit.root.Parent ~= nil
		and transit.humanoid.Health > 0
		and not player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE)
end

local function finish(player: Player, transit: Transit, reason: string?)
	if transits[player] ~= transit then
		return
	end
	if reason and player.Parent == Players then
		transit.phase = PHASES.CANCELLED
		remote:FireClient(player, KINDS.CANCEL, { id = transit.id, reason = reason })
	end
	if transit.root.Parent and not player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE) then
		transit.root.Anchored = transit.wasAnchored
	end
	if player.Parent == Players then
		graces[player] = { untilAt = os.clock() + Constants.GRACE_SECONDS, inside = holding(transit.root.Position) }
		player:SetAttribute(SharedConstants.TRAVELLING_ATTRIBUTE, nil)
	end
	transits[player] = nil
end

local function awaitVisible(player: Player, transit: Transit)
	local deadline = os.clock() + Constants.READY_WAIT_SECONDS
	while alive(player, transit) and transit.phase == PHASES.PREPARE and os.clock() < deadline do
		task.wait()
	end
	if not alive(player, transit) then
		finish(player, transit, CANCEL_REASONS.CHARACTER_CHANGED)
		return
	end
	if transit.phase ~= PHASES.REVEAL then
		finish(player, transit, CANCEL_REASONS.ENTRY_TIMEOUT)
		return
	end
	remote:FireClient(player, KINDS.RELEASE, { id = transit.id })
	deadline = os.clock() + Constants.FADE_SECONDS + Constants.VISIBLE_SLACK_SECONDS
	while alive(player, transit) and transit.phase == PHASES.REVEAL and os.clock() < deadline do
		task.wait()
	end
	finish(player, transit, if transit.phase == PHASES.DONE then nil else CANCEL_REASONS.REVEAL_TIMEOUT)
end

local function begin(player: Player, character: Model, root: BasePart, humanoid: Humanoid, spawn: boolean): Transit
	nextId += 1
	local transit = SceneTransit.new(nextId, spawn) :: Transit
	transit.character = character
	transit.root = root
	transit.humanoid = humanoid
	transit.wasAnchored = root.Anchored
	transits[player] = transit
	player:SetAttribute(SharedConstants.TRAVELLING_ATTRIBUTE, true)
	-- CharacterAdded precedes the engine's spawn placement. Freezing that root here can freeze its origin.
	-- Spawn entry claims the transit immediately, then anchors only after observing the chosen spawn location.
	if not spawn then
		root.Anchored = true
	end
	return transit
end

local function travel(
	player: Player,
	character: Model,
	root: BasePart,
	humanoid: Humanoid,
	area: Instance,
	arrival: BasePart
)
	if transits[player] then
		return false
	end
	local transit = begin(player, character, root, humanoid, false)
	transit.kind = KINDS.LEAVE
	transit.data = { id = transit.id, target = area.Name, arrive = arrival.Name, fade = Constants.FADE_SECONDS }
	remote:FireClient(player, transit.kind, transit.data)
	local deadline = os.clock() + Constants.FADE_SECONDS + Constants.DARK_SLACK_SECONDS
	while alive(player, transit) and not transit.dark and os.clock() < deadline do
		task.wait()
	end
	if workspace.StreamingEnabled and alive(player, transit) then
		pcall(player.RequestStreamAroundAsync, player, arrival.Position, Constants.STREAM_WAIT_SECONDS)
	end
	if not alive(player, transit) or not arrival:IsDescendantOf(workspace) then
		finish(player, transit, CANCEL_REASONS.DESTINATION_CHANGED)
		return false
	end
	local feet = landing(arrival)
	local goal = feet + Vector3.new(0, rootLift(root, humanoid), 0)
	character:PivotTo(goal * root.CFrame:ToObjectSpace(character:GetPivot()))
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	humanoid:MoveTo(goal.Position)
	SceneTransit.arrive(transit)
	transit.kind = KINDS.ARRIVE
	transit.data = { id = transit.id, area = area.Name, at = feet.Position }
	remote:FireClient(player, transit.kind, transit.data)
	awaitVisible(player, transit)
	return true
end

local function spawnEntry(player: Player, character: Model)
	local root = character:WaitForChild("HumanoidRootPart", Constants.CHARACTER_PARTS_WAIT_SECONDS)
	local humanoid = character:WaitForChild("Humanoid", Constants.CHARACTER_PARTS_WAIT_SECONDS)
	if
		player.Character ~= character or not (root and root:IsA("BasePart") and humanoid and humanoid:IsA("Humanoid"))
	then
		return
	end
	local existing = transits[player]
	if existing then
		if existing.character == character then
			return
		end
		finish(player, existing, CANCEL_REASONS.RESPAWN)
	end
	local transit = begin(player, character, root, humanoid, true)
	transit.kind = KINDS.SPAWN_HOLD
	transit.data = { id = transit.id }
	remote:FireClient(player, transit.kind, transit.data)
	local deadline = os.clock() + Constants.SPAWN_PLACEMENT_WAIT_SECONDS
	local area: Instance? = nil
	local candidates: { SpawnLocation } = {}
	local respawn = player.RespawnLocation
	if respawn and respawn.Enabled and respawn:IsDescendantOf(workspace) then
		table.insert(candidates, respawn)
	else
		for _, item in workspace:GetDescendants() do
			if item:IsA("SpawnLocation") and item.Enabled and (item.Neutral or item.TeamColor == player.TeamColor) then
				table.insert(candidates, item)
			end
		end
	end
	while alive(player, transit) and not area and os.clock() < deadline do
		local areas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
		if character:GetAttribute(SharedConstants.SCENE_SPAWN_PLACED_ATTRIBUTE) then
			-- A late client's sync can restart entry after the original handshake timed out.
			local _, _, found = CameraFrame.area(areas, root.Position)
			area = found
		elseif character:IsDescendantOf(workspace) then
			for _, point in candidates do
				-- Roblox may choose any point across a spawn pad's top, with the root above the feet.
				local reach = point.Size.Magnitude / 2 + rootLift(root, humanoid) + Constants.SPAWN_REACH_SLACK_STUDS
				if (root.Position - point.Position).Magnitude <= reach then
					local _, _, found = CameraFrame.area(areas, point.Position)
					area = found
					if area then
						transit.spawnLocation = point:GetFullName()
						break
					end
				end
			end
		end
		if not area then
			task.wait()
		end
	end
	if not alive(player, transit) or not area then
		finish(player, transit, CANCEL_REASONS.SPAWN_PLACEMENT_MISSING)
		return
	end
	root.Anchored = true
	character:SetAttribute(SharedConstants.SCENE_SPAWN_PLACED_ATTRIBUTE, true)
	SceneTransit.arrive(transit)
	transit.kind = KINDS.ARRIVE
	transit.data = { id = transit.id, area = area.Name, at = root.Position }
	remote:FireClient(player, transit.kind, transit.data)
	awaitVisible(player, transit)
end

local function warnOnce(portal: BasePart, problem: string)
	if warned[portal] ~= problem then
		warned[portal] = problem
		warn(string.format("Portals: %s %s", portal:GetFullName(), problem))
	end
end

local function step()
	local list = portals()
	if #list == 0 then
		return
	end
	local now = os.clock()
	for _, player in Players:GetPlayers() do
		if transits[player] or player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE) then
			continue
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not (character and root and root:IsA("BasePart") and humanoid and humanoid.Health > 0) or root.Anchored then
			continue
		end
		local at = root.Position
		local grace = graces[player]
		if grace then
			for portal in grace.inside do
				if portal.Parent == nil or not holds(portal, at) then
					grace.inside[portal] = nil
				end
			end
			if now >= grace.untilAt and next(grace.inside) == nil then
				graces[player] = nil
				grace = nil
			end
		end
		for _, portal in list do
			if holds(portal, at) and not (grace and (now < grace.untilAt or grace.inside[portal])) then
				local area, arrival, problem = Portals.resolve(portal)
				if area and arrival then
					task.spawn(travel, player, character, root, humanoid, area, arrival)
					break
				end
				warnOnce(portal, problem or PROBLEMS.LEADS_NOWHERE)
			end
		end
	end
end

-- Sends `player` to `arrival` (a PortalArrival under `area`) as a portal does: the fade, the move, the arrival.
-- Yields until it lands; false when the player cannot travel now (no character, in battle, already travelling).
function Portals.send(player: Player, area: Instance, arrival: BasePart): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not (character and root and humanoid) or player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE) then
		return false
	end
	return travel(player, character, root, humanoid, area, arrival)
end

function Portals.start()
	if started then
		return
	end
	started = true
	remote = Instance.new("RemoteEvent")
	remote.Name = SharedConstants.PORTAL_REMOTE_NAME
	remote.OnServerEvent:Connect(function(player: Player, kind: unknown, id: unknown)
		local transit = transits[player]
		if kind == REPORTS.SYNC then
			if transit and transit.data then
				local data = table.clone(transit.data)
				data.phase = transit.phase
				remote:FireClient(player, KINDS.SYNC, data)
			elseif
				not transit
				and player.Character
				and not player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE)
			then
				task.spawn(spawnEntry, player, player.Character)
			end
		elseif transit then
			SceneTransit.accept(transit, kind, id)
		end
	end)
	remote.Parent = ReplicatedStorage
	local function track(player: Player)
		player.CharacterAdded:Connect(function(character)
			task.spawn(spawnEntry, player, character)
		end)
		player.CharacterRemoving:Connect(function()
			local transit = transits[player]
			if transit then
				finish(player, transit, CANCEL_REASONS.RESPAWN)
			end
		end)
		if player.Character then
			task.spawn(spawnEntry, player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(track)
	for _, player in Players:GetPlayers() do
		track(player)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		transits[player] = nil
		graces[player] = nil
	end)
	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt
		if elapsed >= Constants.CHECK_SECONDS then
			elapsed = 0
			step()
		end
	end)
end

return Portals
