-- The local character never climbs. A Humanoid climbs any run of ledges spaced like a ladder's rungs: a barrel's staves
-- and the jutting blocks of a terrace's wall took a phone's thumbstick onto the forge's roof and up every tier, over
-- the barriers. Climbing ignores MaxSlopeAngle (src/server/Characters), and a state is enabled or not on the
-- machine that simulates the character, which for a player's own character is that player's client.
local Players = game:GetService("Players")

local Footing = {}

-- How long a new character's Humanoid is waited for.
local HUMANOID_WAIT_SECONDS = 10

local function plant(character: Model)
	local humanoid = character:WaitForChild("Humanoid", HUMANOID_WAIT_SECONDS) :: Humanoid?
	if humanoid then
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
	end
end

function Footing.start()
	local player = Players.LocalPlayer
	player.CharacterAdded:Connect(plant)
	if player.Character then
		task.spawn(plant, player.Character)
	end
end

return Footing
