--!strict
-- Replaces the default walk and run animations with the player's skating style. Styles are picked
-- while stopped, and Animate loads walk and run afresh each time the skater starts moving, so a
-- change takes effect on their next push

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkatingStyles = require(ReplicatedStorage:WaitForChild("SkatingStyles"))

local player = Players.LocalPlayer

local SkatingAnimations = {}

-- Applies the skating style to `character`'s animations; the returned function stops following changes
function SkatingAnimations.start(character: Model): () -> ()
	local animate = character:WaitForChild("Animate")
	local walkAnimation = animate:WaitForChild("walk"):WaitForChild("WalkAnim") :: Animation
	local runAnimation = animate:WaitForChild("run"):WaitForChild("RunAnim") :: Animation

	local function applyStyle()
		local style = SkatingStyles.get(player:GetAttribute("SkatingStyle"))
		walkAnimation.AnimationId = style.walk
		runAnimation.AnimationId = style.run
	end

	applyStyle()
	local connection = player:GetAttributeChangedSignal("SkatingStyle"):Connect(applyStyle)

	return function()
		connection:Disconnect()
	end
end

return SkatingAnimations
