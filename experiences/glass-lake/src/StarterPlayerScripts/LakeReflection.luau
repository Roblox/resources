--!strict
-- Mirrors every character beneath the ice, shows nearby characters across the world's seam, hides other
-- characters while they slide across the world after a wrap, and draws the ice surface, faking Fresnel on it

local LakeReflection = {}
local started = false

function LakeReflection.start()
	if started then
		return
	end
	started = true

	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")

	local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))

	local lake = workspace:WaitForChild("AuroraLake")
	local surface = lake:WaitForChild("Surface")
	local ICE_Y = World.ICE_Y

	-- Transparency when looking along the ice vs straight down at it
	local GRAZING_TRANSPARENCY = 0.72
	local STEEP_TRANSPARENCY = 0.42

	-- Roblox draws transparent things in order of how deep their middles are along the camera's view. The server's ice
	-- tiles are 2048 studs across, so whether the ice drew over the horizon and the sky's reflections depended on where
	-- on a tile the camera was, and flipped as the camera turned. So the tiles are hidden here (they still carry the
	-- skaters) and the ice is drawn by a grid of slabs SHEET_SIZE across that turns with the camera, its middle one
	-- SHEET_AHEAD in front of it: always that deep, so the ice draws over the landscape ring's reflection (whose
	-- strips' middles stay at least about 170 deep) and under the carvings, breath and skaters near the camera
	local SHEET_SIZE = 2048 -- the largest a part can be
	local SHEET_AHEAD = 120

	-- How close a character across the seam must be before a stand-in appears on this side
	local GHOST_RANGE = 1500

	-- When another player wraps, Roblox slides their character across the whole world over about half a second instead
	-- of jumping it, so it would streak across the lake. A character that moves more than SLIDE_STEP studs in one frame,
	-- and faster than SLIDE_SPEED studs a second, is hidden with its reflection and name until SLIDE_HOLD seconds after
	-- it slows down; skaters top out under 40 studs a second
	local SLIDE_STEP = 8
	local SLIDE_SPEED = 400
	local SLIDE_HOLD = 0.25

	-- Kinds of instance stripped from a character's copies: they would run, sound, or push the copy around, or draw
	-- effects that wouldn't be mirrored and would show through the ice, such as an accessory's particles or the
	-- SpeedLines trails
	local STRIP_CLASSES = {
		"LuaSourceContainer",
		"Sound",
		"Animator",
		"ForceField",
		"BillboardGui",
		"ParticleEmitter",
		"Trail",
		"Beam",
		"Fire",
		"Smoke",
		"Sparkles",
		"Light",
		"BodyMover",
		"VectorForce",
		"LineForce",
		"Torque",
		"LinearVelocity",
		"AngularVelocity",
		"AlignPosition",
		"AlignOrientation",
	}

	local localPlayer = Players.LocalPlayer
	local camera = workspace.CurrentCamera

	local reflectionFolder = Instance.new("Folder")
	reflectionFolder.Name = "CharacterReflections"
	reflectionFolder.Parent = workspace

	local FLIP = Vector3.new(1, -1, 1)

	-- Reflects across the ice plane. A CFrame can't hold a reflection, so the result is also mirrored across the
	-- part's own YZ plane
	local function mirrorCFrame(cf: CFrame): CFrame
		local across = cf.XVector
		return CFrame.fromMatrix(
			Vector3.new(cf.X, 2 * ICE_Y - cf.Y, cf.Z),
			(cf.XVector - 2 * across) * FLIP,
			cf.YVector * FLIP,
			cf.ZVector * FLIP
		)
	end

	-- A joint's pose mirrored left to right, across its own YZ plane
	local function mirrorPose(cf: CFrame): CFrame
		local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = cf:GetComponents()
		return CFrame.new(-x, y, z, r00, -r01, -r02, -r10, r11, r12, -r20, r21, r22)
	end

	-- The joint on the other side of the body: LeftHip pairs with RightHip, and the Root, Waist, and Neck with themselves
	local function otherSide(name: string): string
		if string.find(name, "Left") then
			return (string.gsub(name, "Left", "Right"))
		elseif string.find(name, "Right") then
			return (string.gsub(name, "Right", "Left"))
		end
		return name
	end

	-- Rigs pose their joints through Motor6Ds or, with Roblox's newer avatar joints, kinematic AnimationConstraints;
	-- both hold the animated pose in Transform
	type Joint = Motor6D | AnimationConstraint

	local function isJoint(instance: Instance): boolean
		return instance:IsA("Motor6D") or instance:IsA("AnimationConstraint")
	end

	-- A joint's key: its name and the part it sits in, which is unique within a rig
	local function jointKey(joint: Instance): string
		return joint.Name .. "/" .. (if joint.Parent then joint.Parent.Name else "")
	end

	type JointPair = {
		-- The joint whose pose this copy's joint takes
		source: Joint,
		copy: Joint,
	}

	type PartPair = {
		source: BasePart,
		copy: BasePart,
	}

	-- Each character is reflected by a whole copy of itself, upside down under the ice. Copying its parts one by one
	-- would lose its clothing: Roblox draws classic shirts and pants only onto a rig with a Humanoid, and layered
	-- clothing only fits a rig it can wrap. The copy's root is mirrored across the ice and across the body's middle,
	-- and each joint takes the mirrored pose of its partner on the other side, so the whole copy is the character's
	-- mirror image wherever the body is symmetric. A one-sided accessory would end up on the wrong side, so rigid
	-- accessories are cut loose from the copy and each mirrored on its own; layered clothing stays on, to keep its fit.
	-- A stand-in across the seam is a second copy, posed as the original
	type Reflection = {
		model: Model?,
		root: BasePart?,
		joints: { JointPair },
		loose: { PartPair },
		ghostModel: Model?,
		ghostRoot: BasePart?,
		ghostJoints: { JointPair },
		ghostShown: boolean,
		sourceRoot: BasePart?,
		-- The character's visible parts, hidden while it slides across the world
		sources: { BasePart },
		dirty: boolean,
		connections: { RBXScriptConnection },
		-- On the current sources, which change with each refresh
		watches: { RBXScriptConnection },
		lastPosition: Vector3?,
		hiddenUntil: number,
		hidden: boolean,
		-- The name display to restore once the character stops sliding
		shownDistance: Enum.HumanoidDisplayDistanceType?,
	}

	local reflections: { [Model]: Reflection } = {}

	-- A posable copy of a character: no scripts, sounds, or Animator, nothing physical, and its root anchored
	local function copyCharacter(character: Model): (Model?, BasePart?)
		local wasArchivable = character.Archivable
		character.Archivable = true
		local copy = character:Clone()
		character.Archivable = wasArchivable
		if not copy then
			return nil, nil
		end
		for _, descendant in copy:GetDescendants() do
			for _, class in STRIP_CLASSES do
				if descendant:IsA(class) then
					descendant:Destroy()
					break
				end
			end
		end
		for _, descendant in copy:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.CanCollide = false
				descendant.CanQuery = false
				descendant.CanTouch = false
				descendant.CastShadow = false
				descendant.LocalTransparencyModifier = 0
			end
		end
		local humanoid = copy:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
			humanoid.BreakJointsOnDeath = false
			humanoid.RequiresNeck = false
			humanoid.EvaluateStateMachine = false
		end
		local root = copy:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			root.Anchored = true
		end
		return copy, root
	end

	-- Pairs each of a copy's joints with the character's joint it takes its pose from
	local function pairJoints(character: Model, copy: Model, mirrored: boolean): { JointPair }
		local byKey: { [string]: Joint } = {}
		for _, descendant in character:GetDescendants() do
			if isJoint(descendant) then
				byKey[jointKey(descendant)] = descendant :: Joint
			end
		end
		local jointPairs: { JointPair } = {}
		for _, descendant in copy:GetDescendants() do
			if isJoint(descendant) then
				local key = jointKey(descendant)
				local source = byKey[if mirrored then otherSide(key) else key] or byKey[key]
				if source then
					table.insert(jointPairs, { source = source, copy = descendant :: Joint })
				end
			end
		end
		return jointPairs
	end

	-- An accessory's key: its name and how many before it share the name
	local function accessoryKeys(model: Model): { [string]: Accessory }
		local keys: { [string]: Accessory } = {}
		local seen: { [string]: number } = {}
		for _, child in model:GetChildren() do
			if child:IsA("Accessory") then
				local n = (seen[child.Name] or 0) + 1
				seen[child.Name] = n
				keys[child.Name .. "#" .. n] = child
			end
		end
		return keys
	end

	-- Cuts a copy's rigid accessories loose and anchors them, paired with the character's handles they follow
	local function looseAccessories(character: Model, copy: Model): { PartPair }
		local sources = accessoryKeys(character)
		local loose: { PartPair } = {}
		for key, accessory in accessoryKeys(copy) do
			local handle = accessory:FindFirstChild("Handle")
			local source = sources[key]
			local sourceHandle = source and source:FindFirstChild("Handle")
			if
				handle
				and handle:IsA("BasePart")
				and sourceHandle
				and sourceHandle:IsA("BasePart")
				and not handle:FindFirstChildOfClass("WrapLayer")
			then
				for _, descendant in accessory:GetDescendants() do
					if
						descendant:IsA("JointInstance")
						or descendant:IsA("Constraint")
						or descendant:IsA("WeldConstraint")
					then
						descendant:Destroy()
					end
				end
				handle.Anchored = true
				table.insert(loose, { source = sourceHandle, copy = handle })
			end
		end
		return loose
	end

	local function buildFor(character: Model)
		local reflection: Reflection = {
			joints = {},
			loose = {},
			ghostJoints = {},
			ghostShown = false,
			sources = {},
			dirty = true,
			connections = {},
			watches = {},
			hiddenUntil = 0,
			hidden = false,
		}

		local function markDirty(descendant: Instance)
			-- The copies' own joints and parts aren't the character's, and a character's poses change every frame
			if
				descendant:IsA("BasePart")
				or descendant:IsA("Accessory")
				or descendant:IsA("Clothing")
				or descendant:IsA("ShirtGraphic")
				or descendant:IsA("BodyColors")
				or isJoint(descendant)
				or descendant:IsA("WrapLayer")
				or descendant:IsA("SurfaceAppearance")
			then
				reflection.dirty = true
			end
		end
		table.insert(reflection.connections, character.DescendantAdded:Connect(markDirty))
		table.insert(reflection.connections, character.DescendantRemoving:Connect(markDirty))

		reflections[character] = reflection
	end

	local function clearCopies(reflection: Reflection)
		if reflection.model then
			reflection.model:Destroy()
		end
		if reflection.ghostModel then
			reflection.ghostModel:Destroy()
		end
		reflection.model, reflection.root, reflection.ghostModel, reflection.ghostRoot = nil, nil, nil, nil
		table.clear(reflection.joints)
		table.clear(reflection.loose)
		table.clear(reflection.ghostJoints)
		reflection.ghostShown = false
	end

	local function refresh(character: Model, reflection: Reflection)
		reflection.dirty = false
		for _, connection in reflection.watches do
			connection:Disconnect()
		end
		table.clear(reflection.watches)
		table.clear(reflection.sources)
		clearCopies(reflection)
		reflection.sourceRoot = character:FindFirstChild("HumanoidRootPart") :: BasePart?

		local model, root = copyCharacter(character)
		if model and root then
			model.Name = character.Name .. "_Reflection"
			reflection.model, reflection.root = model, root
			reflection.joints = pairJoints(character, model, true)
			reflection.loose = looseAccessories(character, model)
			model.Parent = reflectionFolder
		end
		local ghostModel, ghostRoot = copyCharacter(character)
		if ghostModel and ghostRoot then
			ghostModel.Name = character.Name .. "_SeamGhost"
			reflection.ghostModel, reflection.ghostRoot = ghostModel, ghostRoot
			reflection.ghostJoints = pairJoints(character, ghostModel, false)
		end

		for _, descendant in character:GetDescendants() do
			if descendant:IsA("BasePart") and descendant.Name ~= "HumanoidRootPart" and descendant.Transparency < 1 then
				table.insert(reflection.sources, descendant)
				-- Rescaling a character resizes its parts in place rather than replacing them
				table.insert(
					reflection.watches,
					descendant:GetPropertyChangedSignal("Size"):Connect(function()
						reflection.dirty = true
					end)
				)
			end
		end
	end

	local function remove(character: Model)
		local reflection = reflections[character]
		if not reflection then
			return
		end
		reflections[character] = nil
		for _, connection in reflection.connections do
			connection:Disconnect()
		end
		for _, connection in reflection.watches do
			connection:Disconnect()
		end
		clearCopies(reflection)
	end

	-- Hides or shows a character sliding across the world, along with its reflection and its name
	local function setHidden(character: Model, reflection: Reflection, hidden: boolean)
		reflection.hidden = hidden
		for _, source in reflection.sources do
			source.LocalTransparencyModifier = if hidden then 1 else 0
		end
		if reflection.model then
			reflection.model.Parent = if hidden then nil else reflectionFolder
		end
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not humanoid then
			return
		end
		if hidden then
			if not reflection.shownDistance then
				reflection.shownDistance = humanoid.DisplayDistanceType
			end
			humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		elseif reflection.shownDistance then
			humanoid.DisplayDistanceType = reflection.shownDistance
			reflection.shownDistance = nil
		end
	end

	local function watchPlayer(player: Player)
		if player.Character then
			buildFor(player.Character)
		end
		player.CharacterAdded:Connect(buildFor)
		player.CharacterRemoving:Connect(remove)
	end

	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
	Players.PlayerAdded:Connect(watchPlayer)

	local sheetFolder = Instance.new("Folder")
	sheetFolder.Name = "IceSheet"
	sheetFolder.Parent = workspace

	local sheet: { BasePart } = {}
	local sheetOffsets: { Vector3 } = {}
	local sheetHeading = Vector3.new(0, 0, -1)
	for dx = -1, 1 do
		for dz = -1, 1 do
			local slab = Instance.new("Part")
			slab.Name = "Ice"
			slab.Anchored = true
			slab.CanCollide = false
			slab.CanQuery = false
			slab.CanTouch = false
			slab.CastShadow = false
			slab.TopSurface = Enum.SurfaceType.Smooth
			slab.BottomSurface = Enum.SurfaceType.Smooth
			slab.Size = Vector3.new(SHEET_SIZE, 1, SHEET_SIZE)
			slab.Transparency = 1
			slab.Parent = sheetFolder
			table.insert(sheet, slab)
			table.insert(sheetOffsets, Vector3.new(dx * SHEET_SIZE, ICE_Y - 0.5, dz * SHEET_SIZE - SHEET_AHEAD))
		end
	end

	-- Hides a server tile here and gives the slabs its look, but matte: smooth ice catches the engine's sun as a long
	-- glint, and that sun isn't where the painted one is, so the glint ran down the ice from the town lights instead
	local SLAB_MATERIAL = Enum.Material.Fabric

	local function adoptTile(tile: Instance)
		if not tile:IsA("BasePart") then
			return
		end
		tile.LocalTransparencyModifier = 1
		for _, slab in sheet do
			slab.Color = tile.Color
			slab.Material = SLAB_MATERIAL
			slab.Reflectance = tile.Reflectance
		end
	end
	surface.ChildAdded:Connect(adoptTile)
	for _, tile in surface:GetChildren() do
		adoptTile(tile)
	end

	-- Joint poses are copied after the characters' animations have set theirs and before physics places the parts, so a
	-- copy's limbs move in the same frame as the character's
	RunService.PreSimulation:Connect(function()
		for _, reflection in reflections do
			if reflection.model and not reflection.hidden then
				for _, pair in reflection.joints do
					pair.copy.Transform = mirrorPose(pair.source.Transform)
				end
			end
			if reflection.ghostShown then
				for _, pair in reflection.ghostJoints do
					pair.copy.Transform = pair.source.Transform
				end
			end
		end
	end)

	local appliedTransparency = -1

	local lastRefresh = 0
	local lastFrame = os.clock()
	local parts: { BasePart } = {}
	local targets: { CFrame } = {}

	RunService:BindToRenderStep("LakeReflection", Enum.RenderPriority.Last.Value, function()
		local now = os.clock()
		local dt = now - lastFrame
		lastFrame = now
		local canRefresh = now - lastRefresh > 0.25
		local myCharacter = localPlayer.Character
		local myPosition = if myCharacter then myCharacter:GetPivot().Position else camera.CFrame.Position

		table.clear(parts)
		table.clear(targets)
		debug.profilebegin("Reflection poses")
		for character, reflection in reflections do
			if not character.Parent then
				remove(character)
				continue
			end
			if reflection.dirty and canRefresh then
				debug.profilebegin("Reflection rebuild")
				refresh(character, reflection)
				if reflection.hidden then
					setHidden(character, reflection, true)
				end
				debug.profileend()
				lastRefresh = now
			end

			-- Other characters are drawn at their nearest equivalent position across the seam
			local shift = Vector3.zero
			local showGhost = false
			if character ~= myCharacter then
				local position = character:GetPivot().Position
				local last = reflection.lastPosition
				reflection.lastPosition = position
				local step = if last then Vector3.new(position.X - last.X, 0, position.Z - last.Z).Magnitude else 0
				if step > math.max(SLIDE_STEP, SLIDE_SPEED * dt) then
					reflection.hiddenUntil = now + SLIDE_HOLD
				end
				local hidden = now < reflection.hiddenUntil
				if hidden ~= reflection.hidden then
					setHidden(character, reflection, hidden)
				end
				shift = World.seamShift(position - myPosition)
				showGhost = not hidden
					and shift ~= Vector3.zero
					and (position + shift - myPosition).Magnitude < GHOST_RANGE
			end
			local ghostModel = reflection.ghostModel
			showGhost = showGhost and ghostModel ~= nil
			if ghostModel and showGhost ~= reflection.ghostShown then
				reflection.ghostShown = showGhost
				ghostModel.Parent = if showGhost then reflectionFolder else nil
			end

			local sourceRoot = reflection.sourceRoot
			if sourceRoot and sourceRoot.Parent and not reflection.hidden then
				local cf = sourceRoot.CFrame + shift
				if reflection.root then
					table.insert(parts, reflection.root)
					table.insert(targets, mirrorCFrame(cf))
					for _, pair in reflection.loose do
						table.insert(parts, pair.copy)
						table.insert(targets, mirrorCFrame(pair.source.CFrame + shift))
					end
				end
				if showGhost and reflection.ghostRoot then
					table.insert(parts, reflection.ghostRoot)
					table.insert(targets, cf)
				end
			end
		end
		debug.profileend()
		-- The grid turns with the camera's heading, kept from the last frame it had one (the overhead view looks straight
		-- down), so its middle slab is always SHEET_AHEAD in front
		local look = camera.CFrame.LookVector
		if Vector3.new(look.X, 0, look.Z).Magnitude > 0.05 then
			sheetHeading = Vector3.new(look.X, 0, look.Z).Unit
		end
		local eye = camera.CFrame.Position
		local frame = CFrame.lookAt(Vector3.new(eye.X, 0, eye.Z), Vector3.new(eye.X, 0, eye.Z) + sheetHeading)
		for i, slab in sheet do
			table.insert(parts, slab)
			table.insert(targets, frame * CFrame.new(sheetOffsets[i]))
		end
		debug.profilebegin("Reflection move")
		workspace:BulkMoveTo(parts, targets, Enum.BulkMoveMode.FireCFrameChanged)
		debug.profileend()

		local steepness = math.clamp(-camera.CFrame.LookVector.Y, 0, 1)
		local transparency = GRAZING_TRANSPARENCY + (STEEP_TRANSPARENCY - GRAZING_TRANSPARENCY) * steepness ^ 0.7
		if math.abs(transparency - appliedTransparency) > 0.002 then
			appliedTransparency = transparency
			for _, slab in sheet do
				slab.Transparency = transparency
			end
		end
	end)
end

return LakeReflection
