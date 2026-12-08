--!strict
-- Skates the local player by themselves: to a relic station, or along an ice emote's strokes so their foot carving
-- draws it. While a path is set, the AutoPath player attribute holds the way to go. To a station that's toward its
-- nearest placement, across the world's seam if that's shorter, easing off over the last stretch; along an emote it's
-- toward a point a little way ahead on the stroke, slower through tight turns. Between strokes the skater follows the
-- emote's hop, leaping and leaping again each time they land, while the CarvePaused player attribute keeps their feet
-- from marking the ice (SkateCarve), so no line joins the strokes. SkateGlide follows the way while the player isn't
-- steering, so the skater builds speed and glides as usual; the moment the player steers, SkateGlide ends the path for
-- good. It also ends on arriving and on losing the character, and the HUD stops it for fast travel and the overhead
-- view. While an emote is traced, the IceEmote player attribute holds its name, for the glide's tighter steering and
-- the camera's view from above.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))
local Stations = require(ReplicatedStorage:WaitForChild("Stations"))
local IceEmotes = require(ReplicatedStorage:WaitForChild("IceEmotes"))

local ATTRIBUTE = "AutoPath"
local EMOTE_ATTRIBUTE = "IceEmote"
local CARVE_ATTRIBUTE = "CarvePaused"
-- Bound just after the default controls, which set Humanoid.Jump from input every frame, so a hop's leap isn't
-- cleared before physics
local BINDING = "AutoPath"
local PRIORITY = Enum.RenderPriority.Input.Value + 1
-- The path ends this far inside the station's edge, and the skater glides to a stop from there
local ARRIVE_INSET = 2
-- Over this many studs before arriving the pace eases down to MIN_PACE, so the glide doesn't carry into the relic
local EASE_DISTANCE = 40
local MIN_PACE = 0.35
-- Tracing aims at the first point on the way at least LOOKAHEAD studs away, and finds its place on the way among the
-- next SEARCH_AHEAD points (IceEmotes spaces them two studs apart)
local LOOKAHEAD = 6
local SEARCH_AHEAD = 8
-- Pace along the way, as a fraction of WalkSpeed: TRACE_PACE on straights, down to TIGHT_PACE where it turns right
-- round within the next TURN_SPAN points
local TRACE_PACE = 1
local TIGHT_PACE = 0.6
local TURN_SPAN = 4
-- The emote is done within this many studs of its end
local TRACE_END = 3
-- On a hop the skater leaps again on landing until within HOP_LANDING studs of the next stroke, about a leap's reach
-- at emote pace, so the last leap comes down by its start
local HOP_LANDING = 10

-- Why a path ended: the player steered, it arrived, or something else stopped it
export type StopReason = "steered" | "arrived" | "stopped"

-- An emote laid out on the ice as one way through its strokes and hops: for each point, how many studs are left to the
-- end of its hop (0 on a stroke), and whether the skater has left the ice yet on the hop they're on
type Route = { emote: IceEmotes.Emote, points: { Vector3 }, hopLeft: { number }, point: number, leapt: boolean }

local player = Players.LocalPlayer
local changed = Instance.new("BindableEvent")

local AutoPath = {}
-- Fires with the station index or emote name a path was set to, or with nil and the StopReason when it ends
AutoPath.changed = changed.Event

local target: number? = nil
local route: Route? = nil
local bound = false

-- The station index the player is being skated to, if any
function AutoPath.target(): number?
	return target
end

-- The emote the player is tracing, if any
function AutoPath.emote(): IceEmotes.Emote?
	return if route then route.emote else nil
end

function AutoPath.active(): boolean
	return target ~= nil or route ~= nil
end

function AutoPath.stop(reason: StopReason?)
	if not target and not route then
		return
	end
	target = nil
	route = nil
	if bound then
		RunService:UnbindFromRenderStep(BINDING)
		bound = false
	end
	player:SetAttribute(ATTRIBUTE, nil)
	player:SetAttribute(EMOTE_ATTRIBUTE, nil)
	player:SetAttribute(CARVE_ATTRIBUTE, nil)
	changed:Fire(nil, reason or "stopped")
end

-- Flat offset from `from` to `to`, across the world's seam if that's shorter
local function flat(from: Vector3, to: Vector3): Vector3
	local delta = to - from
	delta += World.seamShift(delta)
	return Vector3.new(delta.X, 0, delta.Z)
end

local function towardStation(station: Stations.Station, here: Vector3)
	local offset = Stations.offset(here, station)
	local remaining = offset.Magnitude - (Stations.RADIUS - ARRIVE_INSET)
	if remaining <= 0 then
		AutoPath.stop("arrived")
		return
	end
	player:SetAttribute(ATTRIBUTE, offset.Unit * math.clamp(remaining / EASE_DISTANCE, MIN_PACE, 1))
end

local function alongRoute(current: Route, here: Vector3, humanoid: Humanoid)
	local points = current.points
	local best, bestDistance = current.point, math.huge
	for i = current.point, math.min(#points, current.point + SEARCH_AHEAD) do
		local distance = flat(here, points[i]).Magnitude
		if distance < bestDistance then
			best, bestDistance = i, distance
		end
	end
	if best >= #points - 1 and flat(here, points[#points]).Magnitude <= TRACE_END then
		AutoPath.stop("arrived")
		return
	end
	local hopLeft = current.hopLeft[best]
	if (hopLeft > 0) ~= (current.hopLeft[current.point] > 0) then
		current.leapt = false
		player:SetAttribute(CARVE_ATTRIBUTE, if hopLeft > 0 then true else nil)
	end
	current.point = best
	if hopLeft > 0 then
		current.leapt = current.leapt or humanoid.FloorMaterial == Enum.Material.Air
		if not current.leapt or hopLeft > HOP_LANDING then
			humanoid.Jump = true
		end
	end
	local aim = points[#points]
	for i = best, #points do
		if flat(here, points[i]).Magnitude >= LOOKAHEAD then
			aim = points[i]
			break
		end
	end
	-- How sharply the way turns just ahead sets the pace
	local a = points[best]
	local b = points[math.min(best + TURN_SPAN, #points)]
	local c = points[math.min(best + 2 * TURN_SPAN, #points)]
	local alignment = 1
	if (b - a).Magnitude > 1e-3 and (c - b).Magnitude > 1e-3 then
		alignment = ((b - a).Unit:Dot((c - b).Unit) + 1) / 2
	end
	local way = flat(here, aim)
	if way.Magnitude > 1e-3 then
		player:SetAttribute(ATTRIBUTE, way.Unit * (TIGHT_PACE + (TRACE_PACE - TIGHT_PACE) * alignment))
	end
end

local function step()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or humanoid.Health <= 0 then
		AutoPath.stop()
		return
	end
	if route then
		alongRoute(route, root.Position, humanoid)
	elseif target then
		towardStation(Stations.LIST[target], root.Position)
	end
end

local function run()
	if not bound then
		RunService:BindToRenderStep(BINDING, PRIORITY, step)
		bound = true
	end
	step()
end

-- Sets the player skating to station `index`, replacing any path already set
function AutoPath.start(index: number)
	if not Stations.LIST[index] or index == target then
		return
	end
	AutoPath.stop()
	target = index
	changed:Fire(index)
	run()
end

-- Sets the player tracing `emote` from `origin`, laid out with its y axis along the flat `heading` so it reads upright
-- from that direction, replacing any path already set
function AutoPath.trace(emote: IceEmotes.Emote, origin: Vector3, heading: Vector3)
	AutoPath.stop()
	local right = heading:Cross(Vector3.yAxis)
	local points, hopLeft = {}, {}
	local function add(point: Vector2, left: number)
		table.insert(points, origin + right * point.X + heading * point.Y)
		table.insert(hopLeft, left)
	end
	for i, stroke in emote.strokes do
		local hop = emote.hops[i - 1]
		if hop then
			-- A hop's ends are the strokes' own
			for j = 2, #hop - 1 do
				add(hop[j], (#hop - j) * IceEmotes.SPACING)
			end
		end
		for _, point in stroke do
			add(point, 0)
		end
	end
	route = { emote = emote, points = points, hopLeft = hopLeft, point = 1, leapt = false }
	player:SetAttribute(EMOTE_ATTRIBUTE, emote.name)
	changed:Fire(emote.name)
	run()
end

return AutoPath
