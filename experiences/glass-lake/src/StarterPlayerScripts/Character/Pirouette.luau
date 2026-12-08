--!strict
-- Plays the joyful pirouette when the server reports this skater bumped into another (see
-- ContactPirouette). While it plays the character has the Pirouetting attribute: SkateSprint, which
-- owns WalkSpeed, gives the short speed boost that goes with it, and SkateSounds plays its sound
-- when it sees the animation start.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkatingStyles = require(ReplicatedStorage:WaitForChild("SkatingStyles"))
local pirouetteEvent = ReplicatedStorage:WaitForChild("Pirouette") :: RemoteEvent

local Pirouette = {}

-- Starts listening for bumps for `character`; the returned function stops it
function Pirouette.start(character: Model): () -> ()
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	local animator = humanoid:WaitForChild("Animator") :: Animator

	local animation = Instance.new("Animation")
	animation.AnimationId = SkatingStyles.pirouette.animation
	local track = animator:LoadAnimation(animation)

	track.Stopped:Connect(function()
		character:SetAttribute("Pirouetting", nil)
	end)

	local connection = pirouetteEvent.OnClientEvent:Connect(function()
		if humanoid.Health <= 0 then
			return
		end
		character:SetAttribute("Pirouetting", true)
		track:Play(0.1)
	end)

	return function()
		connection:Disconnect()
	end
end

return Pirouette
