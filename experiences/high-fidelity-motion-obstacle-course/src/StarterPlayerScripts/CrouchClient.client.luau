-- Press Ctrl to crouch / stand. Roblox has no built-in crouch, so this bends the R15 legs and lowers the hips.
-- It also drives the "Low Clearance" bridge: you can only stand up again when there is headroom.
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")

local player = Players.LocalPlayer

local KEY = Enum.KeyCode.LeftControl
local DROP = 2.0 -- how far the hips lower (studs)
local SPEED_MULT = 0.5
local THIGH, SHIN, FOOT = math.rad(70), math.rad(-135.6), math.rad(65.6)
local LEAN = math.rad(-45)
local FADE = 0.25

-- build the crouch pose as an animation (registered locally, no upload needed)
local function buildAnimation()
	local ks = Instance.new("KeyframeSequence")
	ks.Name = "Crouch"
	ks.Loop = true
	ks.Priority = Enum.AnimationPriority.Action4
	for _, t in ipairs({ 0, 0.2 }) do
		local kf = Instance.new("Keyframe")
		kf.Time = t
		local function pose(name, cf, parent)
			local p = Instance.new("Pose")
			p.Name = name
			p.CFrame = cf
			p.Weight = 1
			p.Parent = parent
			return p
		end
		local root = pose("HumanoidRootPart", CFrame.new(), kf)
		local lower = pose("LowerTorso", CFrame.new(), root)
		local upper = pose("UpperTorso", CFrame.Angles(LEAN, 0, 0), lower)
		pose("Head", CFrame.Angles(-LEAN * 0.9, 0, 0), upper)
		for _, side in ipairs({ "Left", "Right" }) do
			local up = pose(side .. "UpperLeg", CFrame.Angles(THIGH, 0, 0), lower)
			local low = pose(side .. "LowerLeg", CFrame.Angles(SHIN, 0, 0), up)
			pose(side .. "Foot", CFrame.Angles(FOOT, 0, 0), low)
		end
		kf.Parent = ks
	end
	return ks
end

local animationContent
local okReg, regResult = pcall(function()
	return KeyframeSequenceProvider:RegisterKeyframeSequence(buildAnimation())
end)
if okReg then
	animationContent = regResult
else
	warn("CrouchClient: could not register crouch animation: " .. tostring(regResult))
end

-- High Fidelity Movement (AbilityManagerActor) provides its own Crouching ability on the same key; defer to it.
local function hasBuiltInCrouch(char)
	local actor = char and char:FindFirstChild("AbilityManagerActor")
	local abilities = actor and actor:FindFirstChild("Abilities")
	return abilities ~= nil and abilities:FindFirstChild("Crouching") ~= nil
end

local state = {} -- per character

local function canStandUp(char)
	local root = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not (root and hum) then
		return true
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { char }
	params.RespectCanCollide = true
	local reach = DROP + 3.2
	local hit =
		workspace:Blockcast(CFrame.new(root.Position), Vector3.new(1.6, 0.5, 1.6), Vector3.new(0, reach, 0), params)
	return hit == nil
end

local function apply(char, crouch)
	if hasBuiltInCrouch(char) then
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.RigType ~= Enum.HumanoidRigType.R15 then
		return
	end
	local s = state[char]
	if not s then
		s = { crouched = false }
		state[char] = s
	end
	if crouch == s.crouched then
		return
	end
	s.crouched = crouch
	if crouch then
		s.hip, s.speed, s.jumpHeight, s.jumpPower = hum.HipHeight, hum.WalkSpeed, hum.JumpHeight, hum.JumpPower
		TweenService:Create(hum, TweenInfo.new(FADE), { HipHeight = s.hip - DROP }):Play()
		hum.WalkSpeed = s.speed * SPEED_MULT
		hum.JumpHeight = 0
		hum.JumpPower = 0
		if animationContent then
			-- selene: allow(deprecated)
			local animator = hum:FindFirstChildOfClass("Animator") or Instance.new("Animator", hum)
			local anim = Instance.new("Animation")
			anim.AnimationId = animationContent
			s.track = animator:LoadAnimation(anim)
			s.track.Priority = Enum.AnimationPriority.Action4
			s.track:Play(FADE)
		end
	else
		if s.track then
			s.track:Stop(FADE)
			s.track = nil
		end
		TweenService:Create(hum, TweenInfo.new(FADE), { HipHeight = s.hip }):Play()
		hum.WalkSpeed = s.speed
		hum.JumpHeight = s.jumpHeight
		hum.JumpPower = s.jumpPower
	end
end

local function request(wantCrouch)
	local char = player.Character
	if not char then
		return
	end
	if hasBuiltInCrouch(char) then
		return
	end
	if not wantCrouch and not canStandUp(char) then
		return
	end -- low ceiling above: stay crouched
	player:SetAttribute("Crouching", wantCrouch)
end

player:GetAttributeChangedSignal("Crouching"):Connect(function()
	local char = player.Character
	if char then
		apply(char, player:GetAttribute("Crouching") == true)
	end
end)

UserInputService.InputBegan:Connect(function(input, processed)
	if processed or (input.KeyCode ~= KEY and input.KeyCode ~= Enum.KeyCode.RightControl) then
		return
	end
	request(not (player:GetAttribute("Crouching") == true))
end)

player.CharacterAdded:Connect(function(char)
	player:SetAttribute("Crouching", false)
end)
player:SetAttribute("Crouching", false)
