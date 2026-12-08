--!strict
-- Relic stations: fixed spots on the lake where a stopped skater can open the overhead view, and which fast travel
-- reaches from anywhere. Every station sits well inside the world's period, so any two are less than half a period
-- apart on each axis and traveling between them never reads as a wrap to the logical-location tracker. They also
-- keep clear of the edges between ice tiles (odd multiples of 1024 studs), which show as faint lines

local World = require(script.Parent:WaitForChild("InfiniteWorld"))

export type Station = { name: string, position: Vector3 }

local Stations = {}

-- Studs from a station's center that count as inside it
Stations.RADIUS = 22

-- A diamond running away from the sunset the default view faces, from Rondel behind the spawn. Neighbors are 720
-- studs apart, about 46 seconds on auto path at walking pace, and the two pairs across it about 64: four stations on
-- flat ice can't all be within a minute of each other once neighbors are 45 seconds apart
Stations.LIST = table.freeze({
	table.freeze({ name = "Rondel", position = Vector3.new(260, World.ICE_Y, -62) }),
	table.freeze({ name = "Misericorde", position = Vector3.new(769, World.ICE_Y, 447) }),
	table.freeze({ name = "Kris", position = Vector3.new(1278, World.ICE_Y, -62) }),
	table.freeze({ name = "Cinquedea", position = Vector3.new(769, World.ICE_Y, -571) }),
}) :: { Station }

-- Flat offset from `from` to the station's nearest placement across the world's seam
function Stations.offset(from: Vector3, station: Station): Vector3
	local delta = station.position - from
	delta += World.seamShift(delta)
	return Vector3.new(delta.X, 0, delta.Z)
end

-- The station whose area contains `position`, and its index
function Stations.at(position: Vector3): (Station?, number?)
	for i, station in Stations.LIST do
		if Stations.offset(position, station).Magnitude <= Stations.RADIUS then
			return station, i
		end
	end
	return nil, nil
end

return table.freeze(Stations)
