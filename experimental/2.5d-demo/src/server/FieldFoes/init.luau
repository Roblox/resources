-- The field's enemies move: visible enemies that the player can see coming, fight or avoid. Each one wanders a
-- little near its post. When a free player comes inside SIGHT_STUDS on its own level, it stops and shows its "!"
-- (its Alert attribute, the server time; the client draws it), then runs at the player at CHASE_SPEED studs a
-- second, faster than the player walks, for at most CHASE_SECONDS. It gives up when the player gets GIVE_UP_STUDS
-- away, climbs to another level or leads it past its LEASH_STUDS, and walks back to its post. It keeps to the ground
-- of its post's height, so stairs, the brook and a long run are ways out. Touching it still starts the battle
-- (BattleServer's watch reads the model's pivot), and a foe that comes back from a battle starts at its post.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local SharedConstants = require(ReplicatedStorage.GameShared.Constants)
local Constants = require(script.Constants)

local FieldFoes = {}

-- What a foe does now.
local STATES = {
	IDLE = "idle",
	ALERT = "alert",
	CHASE = "chase",
	RETURN = "return",
}

-- The ground under a step must lie this close to the post's height.
local LEVEL = 0.7

type State = string -- STATES

-- A player whom a foe may notice: one with a character, in no battle.
type FreePlayer = { player: Player, root: BasePart }

type Foe = {
	model: Model,
	-- The area's Ground folder: the only parts a foe's footing test may hit (not the cards on the walk).
	ground: Instance,
	-- The height of the ground at the post, and how far the model's pivot stands above it.
	floor: number,
	lift: number,
	post: Vector3,
	at: Vector3,
	yaw: number,
	state: State,
	untilTime: number,
	goal: Vector3,
	target: Player?,
	quietUntil: number,
}

local foes: { [Model]: Foe } = {}
local rays = RaycastParams.new()
rays.FilterType = Enum.RaycastFilterType.Include

-- The ground's height under a point, or nil where there is none.
local function groundAt(point: Vector3, ground: Instance): number?
	rays.FilterDescendantsInstances = { ground }
	local hit = workspace:Raycast(point + Vector3.new(0, 4, 0), Vector3.new(0, -10, 0), rays)
	return hit and hit.Position.Y
end

-- The Ground folder of the area that holds `model` (an area is a child of workspace.Areas).
local function groundOf(model: Instance): Instance?
	local areas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
	local item: Instance? = model
	while item and item.Parent ~= areas do
		item = item.Parent
	end
	return item and item:FindFirstChild(SharedConstants.GROUND_FOLDER_NAME)
end

local function adopt(model: Instance)
	local encounter = model:GetAttribute(SharedConstants.ENCOUNTER_ATTRIBUTE)
	if not (model:IsA("Model") and typeof(encounter) == "string") or foes[model] then
		return
	end
	local ground = groundOf(model)
	if not ground then
		return
	end
	local pivot = model:GetPivot()
	local _, yaw = pivot:ToEulerAnglesYXZ()
	local post = pivot.Position
	local floor = groundAt(post, ground) or post.Y
	foes[model] = {
		model = model,
		ground = ground,
		floor = floor,
		lift = post.Y - floor,
		post = post,
		at = post,
		yaw = yaw,
		state = STATES.IDLE,
		untilTime = os.clock() + math.random() * 2,
		goal = post,
		target = nil,
		quietUntil = 0,
	}
	-- Back from a battle (BattleServer parks it in ServerStorage): start again at its post.
	model.AncestryChanged:Connect(function()
		local foe = foes[model]
		if foe and model:IsDescendantOf(workspace) then
			foe.at = foe.post
			foe.state = STATES.IDLE
			foe.target = nil
			foe.quietUntil = os.clock() + Constants.COOLDOWN_SECONDS
			model:SetAttribute(SharedConstants.CHASING_ATTRIBUTE, false)
			model:PivotTo(CFrame.new(foe.post) * CFrame.Angles(0, foe.yaw, 0))
		end
	end)
end

local function freePlayers(): { FreePlayer }
	local list: { FreePlayer } = {}
	for _, player in Players:GetPlayers() do
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and not player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE) then
			table.insert(list, { player = player, root = root })
		end
	end
	return list
end

-- Moves a foe toward `goal` at `speed` for `dt` seconds, along ground at its post's height; true when it
-- arrives or cannot go on.
local function walk(foe: Foe, goal: Vector3, speed: number, dt: number): boolean
	local flat = Vector3.new(goal.X - foe.at.X, 0, goal.Z - foe.at.Z)
	local distance = flat.Magnitude
	if distance < 0.2 then
		return true
	end
	local stride = math.min(distance, speed * dt)
	local next = foe.at + flat.Unit * stride
	local height = groundAt(next, foe.ground)
	if not height or math.abs(height - foe.floor) > LEVEL then
		return true
	end
	foe.at = Vector3.new(next.X, foe.post.Y, next.Z)
	foe.yaw = math.atan2(-flat.X, -flat.Z)
	return distance <= stride
end

local function think(foe: Foe, now: number, dt: number, players: { FreePlayer })
	local nearest: FreePlayer? = nil
	local best = math.huge
	for _, entry in players do
		local offset = entry.root.Position - foe.at
		local distance = Vector2.new(offset.X, offset.Z).Magnitude
		-- Only a player on the foe's own level (the root stands about 3 studs over the feet).
		if math.abs(entry.root.Position.Y - 3 - foe.floor) < 1.5 and distance < best then
			nearest = entry
			best = distance
		end
	end
	if foe.state == STATES.IDLE or foe.state == STATES.RETURN then
		if nearest and best < Constants.SIGHT_STUDS and now >= foe.quietUntil then
			foe.state = STATES.ALERT
			foe.untilTime = now + Constants.ALERT_PAUSE_SECONDS
			foe.target = nearest.player
			local offset = nearest.root.Position - foe.at
			foe.yaw = math.atan2(-offset.X, -offset.Z)
			foe.model:SetAttribute(SharedConstants.ALERT_ATTRIBUTE, workspace:GetServerTimeNow())
		elseif foe.state == STATES.RETURN then
			if walk(foe, foe.post, Constants.RETURN_SPEED, dt) then
				foe.state = STATES.IDLE
				foe.untilTime = now + 1 + math.random() * 2
			end
		elseif now >= foe.untilTime then
			local angle = math.random() * 2 * math.pi
			foe.goal = foe.post
				+ Vector3.new(math.cos(angle), 0, math.sin(angle)) * (math.random() * Constants.WANDER_STUDS)
			if walk(foe, foe.goal, Constants.WANDER_SPEED, dt) then
				foe.untilTime = now + 1.5 + math.random() * 2.5
			end
		end
	elseif foe.state == STATES.ALERT then
		if now >= foe.untilTime then
			foe.state = STATES.CHASE
			foe.untilTime = now + Constants.CHASE_SECONDS
			foe.model:SetAttribute(SharedConstants.CHASING_ATTRIBUTE, true)
		end
	elseif foe.state == STATES.CHASE then
		local target = foe.target
		local entry: FreePlayer? = nil
		for _, candidate in players do
			if candidate.player == target then
				entry = candidate
			end
		end
		local away = entry and Vector2.new(entry.root.Position.X - foe.at.X, entry.root.Position.Z - foe.at.Z).Magnitude
			or math.huge
		local leash = Vector2.new(foe.at.X - foe.post.X, foe.at.Z - foe.post.Z).Magnitude
		local level = entry and math.abs(entry.root.Position.Y - 3 - foe.floor) < 1.5
		if
			not entry
			or not level
			or now >= foe.untilTime
			or away > Constants.GIVE_UP_STUDS
			or leash > Constants.LEASH_STUDS
		then
			foe.state = STATES.RETURN
			foe.quietUntil = now + Constants.COOLDOWN_SECONDS
			foe.model:SetAttribute(SharedConstants.CHASING_ATTRIBUTE, false)
		else
			walk(foe, entry.root.Position, Constants.CHASE_SPEED, dt)
		end
	end
	foe.model:PivotTo(CFrame.new(foe.at) * CFrame.Angles(0, foe.yaw, 0))
end

function FieldFoes.start()
	CollectionService:GetInstanceAddedSignal(SharedConstants.SPRITE_CHARACTER_TAG):Connect(adopt)
	for _, model in CollectionService:GetTagged(SharedConstants.SPRITE_CHARACTER_TAG) do
		adopt(model)
	end
	RunService.Heartbeat:Connect(function(dt: number)
		local now = os.clock()
		local players = freePlayers()
		for model, foe in foes do
			if not model.Parent then
				foes[model] = nil
			elseif model:IsDescendantOf(workspace) then
				think(foe, now, dt, players)
			end
		end
	end)
end

return FieldFoes
