-- Sweeper Showdown: two arms spin around the central tower.
--   LowerBlade - a walkway with a round paddle at each tip (one on each side of the hub). Hop on from a stepping stone and ride it round.
--   UpperBar   - head height. Sweeps at head height; it flings you into the water.
--   LowBar     - thin bar just above the LowerBlade deck. Jump over it as it sweeps past.
-- The spin is a pure function of server time so every player sees the same arm positions.
-- Anchored parts do not carry a humanoid, so a rider on the blade is moved with it by this script.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local TAG = "SweeperRotor"
local KNOCK_SPEED = 70
local KNOCK_UP = 28
local STUN = 1.3
local COOLDOWN = 1.2

local units = {}
local player = Players.LocalPlayer
local lastHit = 0

local function register(m)
	if units[m] then
		return
	end
	task.spawn(function()
		local pivot = m:WaitForChild("Pivot")
		local carry = m:GetAttribute("Carry") == true
		local hit = (not carry) and m:WaitForChild("Hit") or nil
		if units[m] then
			return
		end
		if not m.PrimaryPart then
			m.PrimaryPart = pivot
		end
		while not m:GetAttribute("Rest") and m.Parent do
			task.wait(0.1)
		end
		local rest = m:GetAttribute("Rest")
		if not rest then
			return
		end
		units[m] = { m = m, hit = hit, rest = rest, carry = carry, prev = rest, riding = false }
	end)
end
for _, m in ipairs(CollectionService:GetTagged(TAG)) do
	register(m)
end
CollectionService:GetInstanceAddedSignal(TAG):Connect(register)
CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(m)
	units[m] = nil
end)

local function knock(u, char, hrp, speed)
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum then
		return
	end
	local center = u.rest.Position
	local r = Vector3.new(hrp.Position.X - center.X, 0, hrp.Position.Z - center.Z)
	local radial = r.Magnitude > 0.5 and r.Unit or Vector3.zero
	local tangent = Vector3.new(r.Z, 0, -r.X) * math.sign(speed) -- direction the arm is moving
	tangent = tangent.Magnitude > 0.01 and tangent.Unit or Vector3.zero
	local dir = tangent * 0.75 + radial * 0.65
	if dir.Magnitude < 0.01 then
		dir = hrp.CFrame.LookVector * -1
	end
	hum.PlatformStand = true
	hrp.AssemblyLinearVelocity = dir.Unit * KNOCK_SPEED + Vector3.new(0, KNOCK_UP, 0)
	task.delay(STUN, function()
		if hum.Parent then
			hum.PlatformStand = false
		end
	end)
end

RunService.PreSimulation:Connect(function()
	local now = workspace:GetServerTimeNow()
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local params
	if char then
		params = OverlapParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = { char }
	end
	for m, u in pairs(units) do
		if not m.Parent then
			units[m] = nil
			continue
		end
		local speed = m:GetAttribute("Speed") or 1
		local phase = m:GetAttribute("Phase") or 0
		-- server time is ~1.8e9 s: reduce the angle in double precision before it becomes a float
		local angle = (phase + speed * now) % (math.pi * 2)
		local pivotCF = u.rest * CFrame.Angles(0, angle, 0)
		m:PivotTo(pivotCF)
		if u.carry then
			if hrp then
				if u.riding then
					-- move the rider rigidly with the arm (same rotation about the tower axis)
					hrp.CFrame = (pivotCF * u.prev:Inverse()) * hrp.CFrame
				end
				local discX = m:GetAttribute("DiscX") or 13.6
				local discR = (m:GetAttribute("DiscR") or 3.5) + 0.7
				local l = pivotCF:PointToObjectSpace(hrp.Position)
				local onDisc = (l.X - discX) ^ 2 + l.Z ^ 2 < discR ^ 2 or (l.X + discX) ^ 2 + l.Z ^ 2 < discR ^ 2 -- paddle on each side
				local onBar = math.abs(l.X) > 3.75 and math.abs(l.X) < discX and math.abs(l.Z) < 3.0
				u.riding = (onDisc or onBar) and l.Y > 1.5 and l.Y < 8 and hrp.AssemblyLinearVelocity.Y < 14
			end
			u.prev = pivotCF
		elseif hrp and params and os.clock() - lastHit > COOLDOWN then
			if #workspace:GetPartsInPart(u.hit, params) > 0 then
				lastHit = os.clock()
				knock(u, char, hrp, speed)
			end
		end
	end
end)
