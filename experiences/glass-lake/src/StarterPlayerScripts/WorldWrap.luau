--!strict
-- Moves the local character to the opposite edge when it leaves the world's period, and tells the server, which
-- counts wraps for the logical location; the destination's content matches what was just left, so the jump is
-- invisible

local WorldWrap = {}
local started = false

function WorldWrap.start()
	if started then
		return
	end
	started = true

	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")

	local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))
	local worldWrapped = ReplicatedStorage:WaitForChild("WorldWrapped") :: RemoteEvent

	local player = Players.LocalPlayer

	-- Distance from an edge at which the far side is streamed in ahead of the wrap
	local PREFETCH_MARGIN = 900
	local PREFETCH_COOLDOWN = 2
	local lastPrefetch = 0

	-- Nothing below the ice can be stood on, so dropping under it is always a glitch to undo
	local RESCUE_DEPTH = 6
	local MIN_GROUNDED_HEIGHT, MAX_GROUNDED_HEIGHT = 2, 8
	local groundedHeight = 3.4

	-- Prints each wrap to the output: where the character crossed the seam and where it landed
	local LOG_WRAPS = false

	local function describe(position: Vector3): string
		return string.format("(%.1f, %.1f, %.1f)", position.X, position.Y, position.Z)
	end

	local function prefetchAxis(value: number): number
		if value > World.HALF_PERIOD - PREFETCH_MARGIN then
			return -World.PERIOD
		elseif value < -World.HALF_PERIOD + PREFETCH_MARGIN then
			return World.PERIOD
		end
		return 0
	end

	local function wrapAxis(value: number): number
		if value > World.HALF_PERIOD then
			return -World.PERIOD
		elseif value < -World.HALF_PERIOD then
			return World.PERIOD
		end
		return 0
	end

	RunService.PostSimulation:Connect(function()
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not character or not root then
			return
		end
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.FloorMaterial ~= Enum.Material.Air then
			groundedHeight = math.clamp(root.Position.Y - World.ICE_Y, MIN_GROUNDED_HEIGHT, MAX_GROUNDED_HEIGHT)
		elseif root.Position.Y < World.ICE_Y - RESCUE_DEPTH then
			local velocity = root.AssemblyLinearVelocity
			character:PivotTo(character:GetPivot() + Vector3.new(0, World.ICE_Y + groundedHeight - root.Position.Y, 0))
			root.AssemblyLinearVelocity = Vector3.new(velocity.X, 0, velocity.Z)
		end

		local prefetch = Vector3.new(prefetchAxis(root.Position.X), 0, prefetchAxis(root.Position.Z))
		local now = os.clock()
		if prefetch ~= Vector3.zero and now - lastPrefetch > PREFETCH_COOLDOWN then
			lastPrefetch = now
			local destination = root.Position + prefetch
			task.spawn(function()
				pcall(player.RequestStreamAroundAsync, player, destination)
			end)
		end

		local shift = Vector3.new(wrapAxis(root.Position.X), 0, wrapAxis(root.Position.Z))
		if shift ~= Vector3.zero then
			local before = root.Position
			character:PivotTo(character:GetPivot() + shift)
			worldWrapped:FireServer(shift.X / World.PERIOD, shift.Z / World.PERIOD)
			if LOG_WRAPS then
				print(
					string.format(
						"WorldWrap: crossed the seam at %s and landed at %s",
						describe(before),
						describe(root.Position)
					)
				)
			end
		end
	end)
end

return WorldWrap
