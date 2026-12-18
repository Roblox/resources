-- Cosmetic field roster only. Battle/Coop still decides encounter participants and ownership.
local Classes = require(script.Parent.Adventure.Classes)
local Types = require(script.Parent.Types)

local FieldParty = {}

-- Keep the current leader through movement, travel, battle and respawn. A class change
-- to another known class also keeps leadership; losing the class or leaving elects again.
function FieldParty.roster(current: number?, classOf: { [number]: string }): Types.FieldRoster
	local retained = current ~= nil and Classes.known(classOf[current])
	local leader = if retained then current else nil
	local occupied: { [string]: boolean } = {}
	for id, class in classOf do
		if Classes.known(class) then
			occupied[class] = true
			if not leader or (not retained and id < leader) then
				leader = id
			end
		end
	end
	local followers: { string } = {}
	if leader then
		for _, class in Classes.list do
			if not occupied[class.id] then
				table.insert(followers, class.id)
			end
		end
	end
	return { leader = leader or 0, followers = followers }
end

function FieldParty.visible(context: Types.FieldPartyContext): boolean
	return context.hasLeader == true
		and context.spawnPlaced == true
		and context.alive == true
		and not context.leaderBattle
		and not context.leaderTravelling
		and not context.viewerBattle
		and not context.viewerTravelling
end

return FieldParty
