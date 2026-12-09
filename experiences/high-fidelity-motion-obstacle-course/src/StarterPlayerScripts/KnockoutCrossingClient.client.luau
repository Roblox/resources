-- Knockout Crossing: each glove sits hidden inside its hole and punches out at random moments.
-- Same approach as GauntletPistons: time is cut into slots, and a seeded random per slot decides
-- whether the glove fires and when. Seeded from server time, so every player sees the same pattern.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local TAG = "SuckerPunch"
local TELE, PUNCH, HOLD, RET = 0.75, 0.14, 0.5, 0.5
local ACTIVE = TELE + PUNCH + HOLD + RET
local FIST_MARGIN = 0.2
local HIT_COOLDOWN = 0.8
local KNOCK_UP = 38

local units = {}
local lastHit = 0
local player = Players.LocalPlayer

local function smooth(x)
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

-- t = seconds since the sequence began. Returns extension (negative = hidden inside the wall), phase, age in phase.
local function extension(t, E, hide)
	if t < 0 or t >= ACTIVE then
		return -hide, "idle", 0
	end
	if t < TELE then
		return -hide, "tele", t
	end
	t -= TELE
	if t < PUNCH then
		local k = t / PUNCH
		return -hide + (E + hide) * (1 - (1 - k) ^ 3), "punch", t
	end
	t -= PUNCH
	if t < HOLD then
		return E, "hold", t
	end
	t -= HOLD
	return -hide + (E + hide) * (1 - smooth(t / RET)), "ret", t
end

local function schedule(m, u, now)
	local slotLen = (m:GetAttribute("SlotSec") or 4.4) * (0.85 + 0.06 * (((m:GetAttribute("Index") or 1) * 5) % 7))
	local slot = math.floor(now / slotLen)
	if u.slot ~= slot then
		u.slot = slot
		local rng = Random.new(
			(m:GetAttribute("Seed") or 1) * 7919 + (m:GetAttribute("Index") or 1) * 104729 + (slot % 1000003) * 15485863
		)
		for _ = 1, 5 do
			rng:NextNumber()
		end
		u.skip = rng:NextNumber() < (m:GetAttribute("SkipChance") or 0.22)
		u.offset = rng:NextNumber() * math.max(slotLen - ACTIVE, 0)
	end
	return now - slot * slotLen - u.offset, u.skip
end

local function register(m)
	if units[m] then
		return
	end
	task.spawn(function()
		local shaft = m:WaitForChild("Shaft", 15)
		local glove = m:WaitForChild("Glove", 15)
		local cuff = glove and glove:WaitForChild("Cuff", 15)
		local fist = glove and glove:WaitForChild("Fist", 15)
		if not (shaft and glove and cuff and fist) or units[m] then
			return
		end
		if not glove.PrimaryPart then
			glove.PrimaryPart = cuff
		end
		local i = m:GetAttribute("Index")
		while (not m:GetAttribute("Base") or not i) and m.Parent do
			task.wait(0.1)
			i = m:GetAttribute("Index")
		end
		local base, rest = m:GetAttribute("Base"), m:GetAttribute("Rest")
		local pistons = m.Parent
		if not (base and rest and pistons) then
			return
		end
		local ringFolder = pistons:WaitForChild("HoleRing_" .. tostring(i), 10)
		local hole = pistons:WaitForChild("Hole_" .. tostring(i), 10)
		units[m] = {
			m = m,
			shaft = shaft,
			glove = glove,
			fist = fist,
			base = base,
			toRest = base:Inverse() * rest,
			ring = ringFolder and ringFolder:GetChildren() or {},
			hole = hole,
			prev = nil,
			flash = nil,
			open = nil,
		}
	end)
end
for _, m in ipairs(CollectionService:GetTagged(TAG)) do
	register(m)
end
CollectionService:GetInstanceAddedSignal(TAG):Connect(register)
CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(m)
	units[m] = nil
end)

local function setRing(u, transparency)
	if u.flash == transparency then
		return
	end
	u.flash = transparency
	for _, b in ipairs(u.ring) do
		b.Transparency = transparency
	end
end

RunService.PreSimulation:Connect(function()
	local now = workspace:GetServerTimeNow()
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	for m, u in pairs(units) do
		if not m.Parent then
			units[m] = nil
			continue
		end
		local E = m:GetAttribute("MaxExt") or 6.5
		local hide = m:GetAttribute("HideStuds") or 8
		local t, skip = schedule(m, u, now)
		local ext, phase, age = -hide, "idle", 0
		if not skip then
			ext, phase, age = extension(t, E, hide)
		end

		local len = ext + 4.7
		u.shaft.Size = Vector3.new(math.max(len, 0.05), 1.0, 1.0)
		u.shaft.CFrame = u.base * CFrame.new(0, 0, (4.7 - ext) / 2) * CFrame.Angles(0, math.pi / 2, 0)
		u.glove:PivotTo(u.base * CFrame.new(0, 0, -ext) * u.toRest)

		-- hole cover opens while the glove is out; ring flashes as a warning before a punch
		local open = phase == "punch" or phase == "hold" or phase == "ret"
		if u.hole and u.open ~= open then
			u.open = open
			u.hole.Transparency = open and 1 or 0
		end
		if phase == "tele" then
			setRing(u, (math.floor(now * 14) % 2 == 0) and 0 or 0.8)
		elseif phase == "idle" then
			setRing(u, 0.35)
		else
			setRing(u, 0)
		end

		-- knockback: sweep a box the size of the fist along the path it travelled this frame and see
		-- whether it touches any part of the character (so jumping really dodges it)
		local pos = u.fist and u.fist.Position
		if
			pos
			and char
			and hum
			and hum.Health > 0
			and (phase == "punch" or (phase == "hold" and age < 0.12))
			and os.clock() - lastHit > HIT_COOLDOWN
		then
			local from = u.prev or pos
			local out = u.base.LookVector
			local mid = (pos + from) / 2
			local d = u.fist.Size.X + FIST_MARGIN
			local params = OverlapParams.new()
			params.FilterType = Enum.RaycastFilterType.Include
			params.FilterDescendantsInstances = { char }
			if
				#workspace:GetPartBoundsInBox(
					CFrame.lookAt(mid, mid + out),
					Vector3.new(d, d, (pos - from).Magnitude + d),
					params
				) > 0
			then
				lastHit = os.clock()
				hum.PlatformStand = true
				task.delay(1.3, function()
					if hum.Parent then
						hum.PlatformStand = false
						hum:ChangeState(Enum.HumanoidStateType.GettingUp)
					end
				end)
				local root = char:FindFirstChild("HumanoidRootPart")
				if root then
					root.AssemblyLinearVelocity = out * (m:GetAttribute("KnockSpeed") or 78)
						+ Vector3.new(0, KNOCK_UP, 0)
				end
			end
		end
		u.prev = pos
	end
end)
