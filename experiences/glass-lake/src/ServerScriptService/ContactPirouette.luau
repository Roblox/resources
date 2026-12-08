--!strict
-- Spots skaters bumping into each other and tells both to pirouette through
-- ReplicatedStorage.Pirouette. A bump needs them close together and moving relative to each other,
-- and each skater then rests for a few seconds so gliding side by side doesn't retrigger it.

local ContactPirouette = {}
local started = false

function ContactPirouette.start()
	if started then
		return
	end
	started = true

	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")

	local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))

	local pirouetteEvent = ReplicatedStorage:WaitForChild("Pirouette") :: RemoteEvent

	local CONTACT_DISTANCE = 4 -- studs between root parts, measured across the ice
	local CONTACT_HEIGHT = 3 -- studs of height difference still counted as touching
	local MIN_RELATIVE_SPEED = 4 -- studs/sec; standing next to someone isn't a bump
	local COOLDOWN = 5 -- seconds before a skater can be spun again
	local CHECK_INTERVAL = 0.1

	local readyAt: { [Player]: number } = {}
	local sinceCheck = 0

	type Skater = { player: Player, root: BasePart }

	local function readySkaters(now: number): { Skater }
		local skaters = {}
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if humanoid and humanoid.Health > 0 and root and root:IsA("BasePart") and now >= (readyAt[player] or 0) then
				table.insert(skaters, { player = player, root = root })
			end
		end
		return skaters
	end

	local function flat(v: Vector3): number
		return Vector3.new(v.X, 0, v.Z).Magnitude
	end

	RunService.Heartbeat:Connect(function(dt)
		sinceCheck += dt
		if sinceCheck < CHECK_INTERVAL then
			return
		end
		sinceCheck = 0

		local now = os.clock()
		local skaters = readySkaters(now)
		for i = 1, #skaters - 1 do
			local a = skaters[i]
			for j = i + 1, #skaters do
				local b = skaters[j]
				if now < (readyAt[a.player] or 0) then
					break
				end
				if now < (readyAt[b.player] or 0) then
					continue
				end
				-- Measured the short way round, so skaters either side of the seam can bump
				local offset = b.root.Position - a.root.Position
				offset += World.seamShift(offset)
				if
					math.abs(offset.Y) <= CONTACT_HEIGHT
					and flat(offset) <= CONTACT_DISTANCE
					and flat(b.root.AssemblyLinearVelocity - a.root.AssemblyLinearVelocity) >= MIN_RELATIVE_SPEED
				then
					readyAt[a.player] = now + COOLDOWN
					readyAt[b.player] = now + COOLDOWN
					pirouetteEvent:FireClient(a.player)
					pirouetteEvent:FireClient(b.player)
				end
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		readyAt[player] = nil
	end)
end

return ContactPirouette
