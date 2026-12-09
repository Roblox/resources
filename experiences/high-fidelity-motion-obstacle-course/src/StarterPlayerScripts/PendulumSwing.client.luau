local CS = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local player = Players.LocalPlayer
local TAG = "PendulumSwing"
local swings = {}
local lastHit = 0

-- Same hit effect as the PistonGauntlet punch: knocked down (PlatformStand) for 1.3s, launched away
-- with a fixed horizontal speed plus a 42 stud/s upward kick, 0.6s cooldown between hits.
local KNOCK_UP = 42
local DOWN_TIME = 1.3
local COOLDOWN = 0.6
local SOFT_TIME = 0.6

-- Cascade <-> sync cycle (all hammers on every PendulumSwing structure, driven by server time):
--   cascade (each hammer delayed by its PhaseSec)  ->  blend into sync  ->  all hammers swing together  ->  blend back to cascade
-- Change these to retime it. The blends are smooth, the hammers speed up / slow down a little to catch up.
local CASCADE_SECONDS = 12.6 -- about 3 swings of cascading wave
local TO_SYNC_SECONDS = 7 -- cascade -> sync blend
local SYNC_SECONDS = 8.4 -- about 2 swings all together
local TO_CASCADE_SECONDS = 7 -- sync -> cascade blend
local CYCLE = CASCADE_SECONDS + TO_SYNC_SECONDS + SYNC_SECONDS + TO_CASCADE_SECONDS
local function ease(x)
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end
-- 1 = full cascade (PhaseSec offsets), 0 = fully in sync
local function cascadeAmount(now)
	local c = now % CYCLE
	if c < CASCADE_SECONDS then
		return 1
	end
	c -= CASCADE_SECONDS
	if c < TO_SYNC_SECONDS then
		return 1 - ease(c / TO_SYNC_SECONDS)
	end
	c -= TO_SYNC_SECONDS
	if c < SYNC_SECONDS then
		return 0
	end
	c -= SYNC_SECONDS
	return ease(c / TO_CASCADE_SECONDS)
end

local function register(m)
	if swings[m] then
		return
	end
	task.spawn(function()
		local hub = m:WaitForChild("Hub", 10)
		local head = m:WaitForChild("Head", 10)
		if not hub or not head or swings[m] then
			return
		end
		if not m.PrimaryPart then
			m.PrimaryPart = hub
		end
		local strike = { head }
		for _, p in ipairs(m:GetChildren()) do
			if p:IsA("BasePart") and (p.Name == "StrikeGlow" or p.Name == "StrikeFace") then
				strike[#strike + 1] = p
			end
		end
		swings[m] = { base = m:GetPivot(), head = head, last = head.Position, strike = strike }
	end)
end
local function unregister(m)
	swings[m] = nil
end
CS:GetInstanceAddedSignal(TAG):Connect(register)
CS:GetInstanceRemovedSignal(TAG):Connect(unregister)
for _, m in ipairs(CS:GetTagged(TAG)) do
	register(m)
end

RunService.PreSimulation:Connect(function(dt)
	local now = workspace:GetServerTimeNow()
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local cascade = cascadeAmount(now)
	for m, s in pairs(swings) do
		if not m.Parent then
			swings[m] = nil
			continue
		end
		local amp = math.rad(m:GetAttribute("AmplitudeDeg") or 55)
		local period = m:GetAttribute("PeriodSec") or 4.2
		local phase = m:GetAttribute("PhaseSec") or 0
		local t = (now + phase * cascade) % period
		local angle = amp * math.sin(2 * math.pi * t / period)
		m:PivotTo(s.base * CFrame.Angles(angle, 0, 0))
		local pos = s.head.Position
		local vel = (pos - s.last) / math.max(dt, 1e-3)
		s.last = pos
		if hrp and os.clock() - lastHit > COOLDOWN then
			local flat = Vector3.new(vel.X, 0, vel.Z)
			if flat.Magnitude > 6 then
				local params = OverlapParams.new()
				params.FilterType = Enum.RaycastFilterType.Include
				params.FilterDescendantsInstances = { char }
				local hit = false
				for _, part in ipairs(s.strike) do
					if #workspace:GetPartsInPart(part, params) > 0 then
						hit = true
						break
					end
				end
				if hit then
					lastHit = os.clock()
					local hum = char:FindFirstChildOfClass("Humanoid")
					if hum then
						hum.PlatformStand = true -- knocked down: stops the humanoid cancelling the launch
						task.delay(DOWN_TIME, function()
							if hum and hum.Parent then
								hum.PlatformStand = false
								hum:ChangeState(Enum.HumanoidStateType.GettingUp)
							end
						end)
					end
					-- let the player fly through the hammer instead of snagging on it
					for _, p in ipairs(m:GetChildren()) do
						if p:IsA("BasePart") and p.CanCollide then
							p.CanCollide = false
							s.softened = s.softened or {}
							s.softened[#s.softened + 1] = p
						end
					end
					s.restoreAt = os.clock() + SOFT_TIME
					hrp.AssemblyLinearVelocity = flat.Unit * (m:GetAttribute("HitStrength") or 70)
						+ Vector3.new(0, KNOCK_UP, 0)
				end
			end
		end
		if s.restoreAt and os.clock() > s.restoreAt then
			for _, p in ipairs(s.softened or {}) do
				p.CanCollide = true
			end
			s.softened = nil
			s.restoreAt = nil
		end
	end
end)
