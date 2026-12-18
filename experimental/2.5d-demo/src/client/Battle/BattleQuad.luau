-- Frame selection and prefab switching for lit battle actors. Texture maps stay in the Edit-built prefabs;
-- runtime code never reads or rewrites their protected ColorMap/NormalMap properties.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedTypes = require(ReplicatedStorage.GameShared.Types)
local ActorTypes = require(script.Parent.BattleActors.Types)

local BattleQuad = {}

-- A prefab names the quad of each cell by the cell's row and column on the battle sheet.
local CELL_NAME_FORMAT = "battle_%d_%d"

function BattleQuad.key(row: number, column: number): string
	return string.format(CELL_NAME_FORMAT, row, column)
end

-- Which entry of a pose's `frames` shows `elapsed` seconds into it, from 1. Repeated columns are authored holds. The
-- caller supplies its hitstop-adjusted elapsed time.
function BattleQuad.index(pose: SharedTypes.BattlePose, elapsed: number): number
	local index = math.max(0, math.floor(elapsed * pose.fps))
	index = if pose.loop then index % #pose.frames else math.min(index, #pose.frames - 1)
	return index + 1
end

-- The cell that shows `elapsed` seconds into a pose: its row and column on the battle sheet.
function BattleQuad.frame(pose: SharedTypes.BattlePose, elapsed: number): (number, number)
	return pose.row, pose.frames[BattleQuad.index(pose, elapsed)]
end

-- Validate every pose before cloning: one missing cell keeps the whole actor on its legacy renderer.
function BattleQuad.attach(actor: ActorTypes.Actor, prefab: Instance?, parent: Instance): boolean
	if not prefab then
		return false
	end
	for _, pose in actor.poses do
		for _, column in pose.frames do
			local part = prefab:FindFirstChild(BattleQuad.key(pose.row, column))
			if not (part and part:IsA("MeshPart") and part:FindFirstChildOfClass("SurfaceAppearance")) then
				return false
			end
		end
	end
	local made = prefab:Clone()
	made.Name = "Quads_" .. actor.key
	local quads: { [string]: BasePart } = {}
	local looks: { [BasePart]: SurfaceAppearance } = {}
	for _, part in made:GetChildren() do
		if part:IsA("BasePart") then
			part.Transparency = 1
			part.CastShadow = false
			quads[part.Name] = part
			looks[part] = part:FindFirstChildOfClass("SurfaceAppearance")
		end
	end
	actor.quads = quads
	actor.looks = looks
	actor.quadFolder = made
	actor.gui.Enabled = false
	made.Parent = parent
	return true
end

function BattleQuad.show(actor: ActorTypes.Actor, row: number, column: number, place: CFrame, transparency: number)
	local quads = actor.quads
	assert(quads, "battle actor has no prefab")
	local part = quads[BattleQuad.key(row, column)]
	assert(part, "battle prefab lost a validated pose cell")
	if actor.shown ~= part then
		if actor.shown then
			actor.shown.Transparency = 1
			actor.shown.CastShadow = false
		end
		actor.shown = part
	end
	part.CFrame = place
	part.Transparency = transparency
	part.CastShadow = transparency < 1
end

return BattleQuad
