-- Cosmetic companions follow the server's one field leader along a bounded visited trail.
-- They own no physics or interactions; battle membership remains in BattleServer/Coop.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Shared = game:GetService("ReplicatedStorage").GameShared
local Classes = require(Shared.Adventure.Classes)
local FieldParty = require(Shared.FieldParty)
local Trail = require(Shared.FollowerTrail)
local SharedConstants = require(Shared.Constants)
local SharedTypes = require(Shared.Types)
local SpritePose = require(Shared.SpritePose)
local SpriteView = require(script.Parent.SpriteView)
local Constants = require(script.Constants)

-- One follower on this client: its class, its model, and where it stood and how fast it moved on the last frame.
type Display = { class: string, model: Model, speed: number, last: Vector3?, position: Vector3? }

local BIND = "FieldPartyFollowers"
local BIND_PRIORITY = Enum.RenderPriority.Character.Value + 1
-- Joins a roster's followers into one string, to tell whether a new roster names the same ones.
local FOLLOWERS_SEPARATOR = ","

local PartyFollowers = {}
local started = false
local trail = Trail.new()
local roster: SharedTypes.FieldRoster = { leader = 0, followers = {} }
local displays: { Display } = {}
local activeCharacter: Model? = nil
local rawLast: Vector3? = nil
local smoothed: Vector3? = nil

local function clear()
	trail:clear()
	activeCharacter = nil
	rawLast = nil
	smoothed = nil
	for _, display in displays do
		display.last = nil
		display.position = nil
		display.speed = 0
		SpriteView.present(display.model, nil)
	end
end

-- How far a seeded trail runs beside `feet` along `side` before floor ends or something solid blocks it.
local function room(feet: Vector3, side: Vector3, want: number, rays: RaycastParams): number
	local reach = 0
	local step = Constants.SEED_STEP_STUDS
	while reach + step <= want + 1e-6 do
		local at = feet + side * (reach + step)
		local hit = workspace:Raycast(
			at + Vector3.new(0, Constants.SEED_PROBE_UP_STUDS, 0),
			Vector3.new(0, -Constants.SEED_PROBE_DOWN_STUDS, 0),
			rays
		)
		if
			not hit
			or math.abs(hit.Position.Y - feet.Y) > Constants.SEED_LEVEL_STUDS
			or hit.Normal.Y < Constants.SEED_FLOOR_NORMAL_Y
		then
			break
		end
		reach += step
	end
	local chest = Vector3.new(0, Constants.SEED_CHEST_STUDS, 0)
	local block = reach > 0 and workspace:Raycast(feet + chest, side * reach, rays)
	if block then
		reach = math.max(0, (block.Position - (feet + chest)).Magnitude - Constants.SEED_CLEARANCE_STUDS)
	end
	return reach
end

-- After spawn or a portal there is no walked history, so lay one along the screen behind the
-- leader where floor allows. Followers past the room left still walk in as the leader moves.
local function seed(character: Model, root: BasePart, feet: Vector3)
	local camera = workspace.CurrentCamera
	local right = camera and Vector3.new(camera.CFrame.RightVector.X, 0, camera.CFrame.RightVector.Z)
	if not right or right.Magnitude < 1e-3 or #displays == 0 then
		return
	end
	right = right.Unit
	local exclude: { Instance } = { character, camera }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(exclude, player.Character)
		end
	end
	for _, display in displays do
		table.insert(exclude, display.model)
	end
	local rays = RaycastParams.new()
	rays.FilterType = Enum.RaycastFilterType.Exclude
	rays.FilterDescendantsInstances = exclude
	rays.RespectCanCollide = true
	local facing = root.CFrame.LookVector:Dot(right)
	local first = if facing >= 0 then -right else right
	local want = #displays * Trail.SPACING
	local side = first
	local reach = room(feet, first, want, rays)
	if reach < want then
		local other = room(feet, -first, want, rays)
		if other > reach then
			side = -first
			reach = other
		end
	end
	if reach < Trail.SPACING then
		return
	end
	for back = reach, Constants.SEED_STEP_STUDS, -Constants.SEED_STEP_STUDS do
		trail:push({ x = feet.X + side.X * back, y = feet.Y, z = feet.Z + side.Z * back })
	end
end

local function readRoster()
	local encoded = workspace:GetAttribute(SharedConstants.FIELD_PARTY_STATE_ATTRIBUTE)
	local ok, nextRoster = pcall(HttpService.JSONDecode, HttpService, encoded or "")
	if not ok or type(nextRoster) ~= "table" or type(nextRoster.leader) ~= "number" then
		nextRoster = { leader = 0, followers = {} }
	end
	local seen = {}
	local valid = type(nextRoster.followers) == "table" and #nextRoster.followers <= Constants.MAX_FOLLOWERS
	if valid then
		for _, id in nextRoster.followers do
			if not Classes.known(id) or seen[id] then
				valid = false
				break
			end
			seen[id] = true
		end
	end
	if not valid then
		nextRoster = { leader = 0, followers = {} }
	end
	if
		roster.leader == nextRoster.leader
		and table.concat(roster.followers, FOLLOWERS_SEPARATOR)
			== table.concat(nextRoster.followers, FOLLOWERS_SEPARATOR)
	then
		return
	end
	clear()
	for _, display in displays do
		SpriteView.destroyPresentation(display.model)
	end
	table.clear(displays)
	roster = nextRoster
	for _, id in roster.followers do
		local class = Classes.get(id)
		assert(class, "a roster's follower is a known class")
		local model = SpriteView.createPresentation(class.actor)
		if model then
			table.insert(displays, { class = id, model = model, speed = 0 })
		end
	end
end

local function step(dt: number)
	local leader = Players:GetPlayerByUserId(roster.leader)
	local character = leader and leader.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local viewer = Players.LocalPlayer
	if
		not FieldParty.visible({
			hasLeader = root ~= nil and root:IsA("BasePart"),
			spawnPlaced = character ~= nil
				and character:GetAttribute(SharedConstants.SCENE_SPAWN_PLACED_ATTRIBUTE) == true,
			alive = humanoid ~= nil and humanoid.Health > 0,
			leaderBattle = leader and leader:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE),
			leaderTravelling = leader and leader:GetAttribute(SharedConstants.TRAVELLING_ATTRIBUTE),
			viewerBattle = viewer:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE),
			viewerTravelling = viewer:GetAttribute(SharedConstants.TRAVELLING_ATTRIBUTE),
		})
	then
		clear()
		return
	end
	local position = root.Position - Vector3.new(0, SpritePose.feetBelow(root, humanoid), 0)
	if
		character ~= activeCharacter
		or dt > Constants.LONG_FRAME_SECONDS
		or (rawLast and (position - rawLast).Magnitude > Constants.TELEPORT_DISTANCE_STUDS)
	then
		clear()
	end
	activeCharacter = character
	rawLast = position
	if trail.total == 0 and #trail.points == 0 then
		seed(character, root, position)
		smoothed = position
	end
	-- Match SpriteView's remote-player smoothing. The local leader uses their exact movement.
	if leader == viewer or not smoothed then
		smoothed = position
	else
		smoothed = smoothed:Lerp(position, 1 - math.exp(-Constants.SMOOTH_RATE * dt))
	end
	trail:push({ x = smoothed.X, y = smoothed.Y, z = smoothed.Z })
	for index, display in displays do
		local sample = trail:sample(index * Trail.SPACING)
		if sample then
			local at = Vector3.new(sample.x, sample.y, sample.z)
			local moved = if display.last then at - display.last else Vector3.zero
			local speed = if dt > 0 then Vector3.new(moved.X, 0, moved.Z).Magnitude / dt else 0
			local look = Vector3.new(sample.lookX, 0, sample.lookZ)
			display.position = at
			display.last = at
			display.speed = speed
			SpriteView.present(display.model, at, look, speed)
		else
			display.position = nil
			display.last = nil
			display.speed = 0
			SpriteView.present(display.model, nil)
		end
	end
end

function PartyFollowers.start()
	if started then
		return
	end
	started = true
	workspace:GetAttributeChangedSignal(SharedConstants.FIELD_PARTY_STATE_ATTRIBUTE):Connect(readRoster)
	readRoster()
	RunService:BindToRenderStep(BIND, BIND_PRIORITY, step)
end

return PartyFollowers
