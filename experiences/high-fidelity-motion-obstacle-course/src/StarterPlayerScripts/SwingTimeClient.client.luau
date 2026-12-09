-- Swing Time: platforms hang from the overhead truss and swing like pendulums.
-- The swing is a pure function of server time, so every player sees the same motion.
-- Anchored parts do not carry a humanoid, so an avatar standing on a platform is moved with it.
--
-- The avatar is carried by the patch of deck directly beneath it (the point where a straight-down line from
-- the avatar meets the deck surface). That keeps the avatar over the deck however far the deck tilts, so an
-- avatar standing still near an edge rides along instead of sliding off.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local TAG = "SwingPlatform"
local FOOT = 6.6 -- half deck width is 6; allow a little past the rim for the avatar's body
local MIN_H, MAX_H = 2.0, 7.5 -- avatar height above the deck surface (straight up) that counts as riding
local units = {}
local player = Players.LocalPlayer

local function register(m)
	if units[m] then
		return
	end
	task.spawn(function()
		local deck = m:WaitForChild("Deck", 15)
		local pivot = m:WaitForChild("Pivot", 15)
		if not (deck and pivot) or units[m] then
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
		units[m] = {
			m = m,
			deck = deck,
			rest = rest,
			deckOffset = m:GetPivot():Inverse() * deck.CFrame, -- deck relative to the swing pivot (constant)
			prevDeck = deck.CFrame,
			riding = false,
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

-- where a straight-down line from pos meets the deck's top surface, and how far above it pos is
local function surfaceUnder(deckCF, pos)
	local n = deckCF.UpVector
	local c = deckCF.Position + n * 0.5
	if n.Y < 0.3 then
		return nil
	end
	local t = n:Dot(pos - c) / n.Y
	return pos - Vector3.new(0, t, 0), t
end

RunService.PreSimulation:Connect(function()
	local now = workspace:GetServerTimeNow()
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	for m, u in pairs(units) do
		if not m.Parent then
			units[m] = nil
			continue
		end
		local period = m:GetAttribute("Period") or 3.4
		local amp = math.rad(m:GetAttribute("AmpDeg") or 10)
		local phase = m:GetAttribute("Phase") or 0
		local angle = amp * math.sin(now / period * math.pi * 2 + phase)
		local pivotCF = u.rest * CFrame.Angles(0, 0, angle)
		m:PivotTo(pivotCF)
		local deckCF = pivotCF * u.deckOffset
		if hrp then
			if u.riding then
				local contact0 = surfaceUnder(u.prevDeck, hrp.Position)
				if contact0 then
					local contact1 = deckCF * (u.prevDeck:PointToObjectSpace(contact0))
					hrp.CFrame = hrp.CFrame + (contact1 - contact0)
				end
			end
			-- decide whether the avatar rides this deck on the next step
			local contact, h = surfaceUnder(deckCF, hrp.Position)
			u.riding = false
			if contact then
				local local_ = deckCF:PointToObjectSpace(contact)
				u.riding = math.abs(local_.X) < FOOT
					and math.abs(local_.Z) < FOOT
					and h > MIN_H
					and h < MAX_H
					and hrp.AssemblyLinearVelocity.Y < 14
			end
		end
		u.prevDeck = deckCF
	end
end)
