-- Map handles, batched live operations, effect and pickup pools, and shared world flags.
-- Positions here are in cells; the runtime's object transforms are in art pixels.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.RpgShared
local Config = require(Shared.Config)
local Constants = require(Shared.Constants)
local Types = require(Shared.Types)

-- The kinds of live change that this game asks the Studio2D runtime to make to a map.
local OPERATIONS = table.freeze({
	MOVE = "setObjectTransform",
	STATE = "setState",
	INSTANCE = "setInstance",
})
-- The key of a pooled effect instance is "fx-", the effect's kind, "-" and a number: "fx-poof-2".
local EFFECT_KEY_PATTERN = "^fx%-(%a+)%-%d+$"

local World = {
	TileMap = nil :: any,
	maps = {} :: { [string]: any },
	cell = {} :: { [string]: number },
	size = {} :: { [string]: { number } },
	last = {} :: { [string]: { Types.Occupant } },
	handlers = {} :: { [string]: { [string]: (Player, any) -> () } },
	prompts = {} :: { [string]: { [string]: string | (Player) -> string? } },
	flags = {
		gateOpen = false,
		lanterns = {},
		sealOpen = false,
		crystals = {},
		bossDoorOpen = false,
		bossDefeated = false,
		sunTaken = false,
		finale = false,
		catHome = false,
		chestOpen = false,
	},
}

local pending: { [string]: { any } } = {}
local pools: { [string]: { [string]: { any } } } = {}
local objects: { [string]: { [string]: any } } = {}
local lastError: { [string]: string } = {}

function World.init(TileMap)
	World.TileMap = TileMap
	for _, mapId in pairs(Config.maps) do
		local map = TileMap.Load(mapId)
		local width, length, cell = map:GetSize()
		World.maps[mapId] = map
		World.cell[mapId] = cell
		World.size[mapId] = { width, length }
		pending[mapId] = {}
		pools[mapId] = {}
		objects[mapId] = {}
		for _, object in ipairs(map:GetObjects(Constants.TAGS.EFFECT)) do
			local key = object:Get().key
			local kind = key and string.match(key, EFFECT_KEY_PATTERN)
			if kind then
				pools[mapId][kind] = pools[mapId][kind] or {}
				table.insert(pools[mapId][kind], { handle = object, busyUntil = 0 })
			end
		end
	end
end

function World.object(mapId: string, key: string)
	local cached = objects[mapId][key]
	if cached == nil then
		cached = World.maps[mapId]:GetObject(key) or false
		objects[mapId][key] = cached
		if not cached then
			warn(string.format("[Hollowmere] %s has no object %s", mapId, key))
		end
	end
	return cached or nil
end

function World.cells(mapId: string, object): (number, number)
	local x, y = object:GetPosition()
	local cell = World.cell[mapId]
	return x / cell, y / cell
end

-- prompt names what the press does, for the HUD; a function returning nil shows no prompt.
function World.onInteract(
	mapId: string,
	key: string,
	callback: (Player, any) -> (),
	prompt: (string | (Player) -> string?)?
)
	if not World.object(mapId, key) then
		return
	end
	World.prompts[mapId] = World.prompts[mapId] or {}
	World.prompts[mapId][key] = prompt
	local function run(player, object)
		local ok, problem = pcall(callback, player, object)
		if not ok then
			warn(string.format("[Hollowmere] interaction %s/%s: %s", mapId, key, tostring(problem)))
		end
	end
	World.handlers[mapId] = World.handlers[mapId] or {}
	World.handlers[mapId][key] = run
	World.maps[mapId]:OnInteract(key, run)
end

function World.push(mapId: string, op)
	table.insert(pending[mapId], op)
end

function World.move(mapId: string, id: string, x: number, y: number)
	local cell = World.cell[mapId]
	World.push(mapId, { kind = OPERATIONS.MOVE, id = id, x = x * cell, y = y * cell })
end

function World.setState(mapId: string, id: string, state: string)
	World.push(mapId, { kind = OPERATIONS.STATE, id = id, state = state })
end

function World.show(mapId: string, id: string, visible: boolean)
	World.push(mapId, { kind = OPERATIONS.INSTANCE, id = id, patch = { hidden = not visible } })
end

function World.face(mapId: string, id: string, facing: string)
	World.push(mapId, { kind = OPERATIONS.INSTANCE, id = id, patch = { facing = facing } })
end

function World.flush()
	for mapId, ops in pairs(pending) do
		if #ops > 0 then
			pending[mapId] = {}
			local map = World.maps[mapId]
			local ok, problem = pcall(map.Apply, map, ops)
			if not ok then
				local text = tostring(problem)
				if lastError[mapId] ~= text then
					lastError[mapId] = text
					warn(string.format("[Hollowmere] %s refused %d operations: %s", mapId, #ops, text))
				end
			end
		end
	end
end

-- Where the player stands, in cells, or nil when the player is on no map. A Studio2D runtime
-- too old to have GetPlayerPosition always gives nil.
function World.position(player: Player): Types.Position?
	local get = World.TileMap.GetPlayerPosition
	if not get then
		return nil
	end
	local ok, position = pcall(get, player)
	return if ok then position else nil
end

-- What one interact press from this player would select now, or nil. A Studio2D runtime too
-- old to have GetInteractionTarget always gives nil.
function World.interactionTarget(player: Player)
	local get = World.TileMap.GetInteractionTarget
	if not get then
		return nil
	end
	local ok, target = pcall(get, player)
	return if ok then target else nil
end

-- Lists the players on each map with their positions, for this tick.
function World.snapshot(): { [string]: { Types.Occupant } }
	local byMap = {}
	for _, player in ipairs(Players:GetPlayers()) do
		local position = World.position(player)
		if position and position.mapId then
			byMap[position.mapId] = byMap[position.mapId] or {}
			table.insert(byMap[position.mapId], {
				player = player,
				x = position.x,
				y = position.y,
				facing = position.facing,
			})
		end
	end
	World.last = byMap
	return byMap
end

function World.playersOn(mapId: string): { Player }
	local list = {}
	for _, entry in ipairs(World.last[mapId] or {}) do
		table.insert(list, entry.player)
	end
	return list
end

local function release(mapId: string, entry)
	entry.busyUntil = 0
	entry.hideAt = nil
	entry.pickup = nil
	World.show(mapId, entry.handle.Id, false)
end

-- Shows a pooled effect at a cell position. Pools are hidden instances authored in each map,
-- because the runtime cannot create instances.
function World.fx(mapId: string, kind: string, x: number, y: number, state: string?, life: number?)
	local pool = pools[mapId] and pools[mapId][kind]
	if not pool or #pool == 0 then
		return nil
	end
	local now = os.clock()
	local pick = nil
	for _, entry in ipairs(pool) do
		if entry.busyUntil <= now then
			pick = entry
			break
		end
	end
	if not pick then
		pick = pool[1]
		for _, entry in ipairs(pool) do
			if entry.busyUntil < pick.busyUntil then
				pick = entry
			end
		end
	end
	local duration = life or Config.effectLife[kind] or Config.effectLifeDefault
	pick.busyUntil = now + duration
	pick.hideAt = now + duration
	pick.pickup = nil
	local id = pick.handle.Id
	World.move(mapId, id, x, y)
	if state then
		World.setState(mapId, id, state)
	end
	World.show(mapId, id, true)
	return pick
end

function World.drop(mapId: string, kind: string, x: number, y: number, value: number)
	local entry = World.fx(mapId, kind, x, y, nil, Config.pickups.life)
	if entry then
		entry.pickup = { kind = kind, value = value, x = x, y = y }
	end
end

-- Hides expired effects and hands touched pickups to onPickup(player, kind, value).
function World.step(now: number, byMap, onPickup: (Player, string, number) -> ())
	local radius = Config.pickups.radius
	for mapId, kinds in pairs(pools) do
		for _, pool in pairs(kinds) do
			for _, entry in ipairs(pool) do
				if entry.hideAt and entry.hideAt <= now then
					release(mapId, entry)
				elseif entry.pickup then
					for _, p in ipairs(byMap[mapId] or {}) do
						local dx, dy = p.x - entry.pickup.x, p.y - entry.pickup.y
						if dx * dx + dy * dy <= radius * radius then
							local pickup = entry.pickup
							release(mapId, entry)
							onPickup(p.player, pickup.kind, pickup.value)
							break
						end
					end
				end
			end
		end
	end
end

return World
