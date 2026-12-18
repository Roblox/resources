-- The players' characters in the field. They do not jump: a jump clears a terrace's wall and a fence, so the field's
-- levels connect by their stairs only. JumpPower 0 also hides the touch jump button. Nor do they walk up what is
-- steeper than a stair (the stairs rise 36 degrees and the ramps 22), or climb at all (src/client/Footing.luau).
-- A Humanoid steps onto any ledge up to about its HipHeight plus 0.4 (its legs do not collide), and the avatar sets
-- that height: 2.6 for a default avatar stepped onto a bench, then a lectern, then Rowan's porch roof. Every player
-- stands at one HipHeight, so a ledge of 1.5 or more stops all of them. The sprite draws the character and the avatar
-- never shows; the feet are found from the HipHeight (SpritePose.feetBelow).
-- Players share spawn and arrival points, so their bodies must not collide with
-- each other. A dedicated group preserves floor, wall, NPC and encounter behavior.
local Players = game:GetService("Players")
local StarterPlayer = game:GetService("StarterPlayer")
local PhysicsService = game:GetService("PhysicsService")

local Constants = require(script.Constants)

local Characters = {}
local GROUP = Constants.PLAYER_COLLISION_GROUP
-- The engine's own group, which holds every part that is given no other.
local DEFAULT_GROUP = "Default"
local started = false

local function playerPart(item: Instance)
	if item:IsA("BasePart") then
		item.CollisionGroup = GROUP
	end
end

local function ground(character: Model)
	-- Connect before reading or waiting: accessory handles and delayed body parts must
	-- receive the group as soon as they enter the rig.
	character.DescendantAdded:Connect(playerPart)
	for _, item in character:GetDescendants() do
		playerPart(item)
	end
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if humanoid then
		humanoid.UseJumpPower = true
		humanoid.JumpPower = 0
		humanoid.JumpHeight = 0
		humanoid.MaxSlopeAngle = Constants.MAX_SLOPE_DEGREES
		-- The avatar's scaling sets the HipHeight again once its appearance loads.
		local body: Humanoid = humanoid
		local function stand()
			if math.abs(body.HipHeight - Constants.HIP_HEIGHT_STUDS) > 0.01 then
				body.HipHeight = Constants.HIP_HEIGHT_STUDS
			end
		end
		body:GetPropertyChangedSignal("HipHeight"):Connect(stand)
		stand()
	end
end

function Characters.start()
	if started then
		return
	end
	started = true
	if not PhysicsService:IsCollisionGroupRegistered(GROUP) then
		PhysicsService:RegisterCollisionGroup(GROUP)
	end
	PhysicsService:CollisionGroupSetCollidable(GROUP, GROUP, false)
	PhysicsService:CollisionGroupSetCollidable(GROUP, DEFAULT_GROUP, true)
	StarterPlayer.CharacterUseJumpPower = true
	StarterPlayer.CharacterJumpPower = 0
	StarterPlayer.CharacterJumpHeight = 0
	StarterPlayer.CharacterMaxSlopeAngle = Constants.MAX_SLOPE_DEGREES
	local function track(player: Player)
		player.CharacterAdded:Connect(ground)
		if player.Character then
			task.spawn(ground, player.Character)
		end
	end
	Players.PlayerAdded:Connect(track)
	for _, player in Players:GetPlayers() do
		track(player)
	end
end

return Characters
