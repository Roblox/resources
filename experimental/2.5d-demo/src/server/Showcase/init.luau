--!strict
-- The showcase scenes and the tour: a client asks over ReplicatedStorage.ShowcaseNet (a RemoteEvent) ("go", area
-- name) for any area under workspace.Areas that has a PortalArrival, or ("back") to return to StarterTown's spawn, and
-- the server sends it there through Portals.send, with a portal's fade. An area with the attribute `Showcase` (the
-- painted strip and the baked-light cave) lands on its arrival named "Arrive", StarterTown on the arrival by its
-- spawn, and any other on its first arrival by name. src/client/Showcase binds the keys and src/client/Tour
-- lists the areas.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedConstants = require(ReplicatedStorage.GameShared.Constants)
local Portals = require(script.Parent.Portals)
local Constants = require(script.Constants)

local REQUESTS = SharedConstants.SHOWCASE_REQUESTS

local Showcase = {}
local started = false

local function arrivalIn(area: Instance, name: string): BasePart?
	for _, part in CollectionService:GetTagged(SharedConstants.PORTAL_ARRIVAL_TAG) do
		if part:IsA("BasePart") and part.Name == name and part:IsDescendantOf(area) then
			return part
		end
	end
	return nil
end

-- An area's first arrival by name, or nil.
local function firstArrival(area: Instance): BasePart?
	local best: BasePart? = nil
	for _, part in CollectionService:GetTagged(SharedConstants.PORTAL_ARRIVAL_TAG) do
		if part:IsA("BasePart") and part:IsDescendantOf(area) and (best == nil or part.Name < best.Name) then
			best = part
		end
	end
	return best
end

-- The way back: StarterTown's arrival nearest its spawn.
local function home(): (Instance?, BasePart?)
	local areas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
	local town = areas and areas:FindFirstChild(Constants.HOME_AREA_NAME)
	local spawn = workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	if not town then
		return nil, nil
	end
	local best: BasePart? = nil
	local bestDistance = math.huge
	for _, part in CollectionService:GetTagged(SharedConstants.PORTAL_ARRIVAL_TAG) do
		if part:IsA("BasePart") and part:IsDescendantOf(town) then
			local d = if spawn then (part.Position - spawn.Position).Magnitude else 0
			if d < bestDistance then
				best = part
				bestDistance = d
			end
		end
	end
	return town, best
end

function Showcase.start()
	if started then
		return
	end
	started = true
	local remote = Instance.new("RemoteEvent")
	remote.Name = SharedConstants.SHOWCASE_REMOTE_NAME
	remote.Parent = ReplicatedStorage
	local busy: { [Player]: boolean } = {}
	remote.OnServerEvent:Connect(function(player: Player, kind: unknown, name: unknown)
		if busy[player] then
			return
		end
		local area, arrival
		if kind == REQUESTS.GO and type(name) == "string" then
			local areas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
			area = areas and areas:FindFirstChild(name)
			if not area then
				return
			elseif name == Constants.HOME_AREA_NAME then
				area, arrival = home()
			elseif typeof(area:GetAttribute(SharedConstants.SHOWCASE_ATTRIBUTE)) == "number" then
				arrival = arrivalIn(area, Constants.SHOWCASE_ARRIVAL_NAME)
			else
				arrival = firstArrival(area)
			end
		elseif kind == REQUESTS.BACK then
			area, arrival = home()
		end
		if area and arrival then
			busy[player] = true
			pcall(Portals.send, player, area, arrival)
			busy[player] = nil
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		busy[player] = nil
	end)
end

return Showcase
