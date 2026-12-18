-- Scene entry for join, respawn and portals. The server owns movement until this client's cover has lifted.
-- Assets and a correctly positioned camera are observable readiness conditions. Shadow-cache readiness is not.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local AreaMood = require(script.Parent.AreaMood)
local CameraRig = require(script.Parent.CameraRig)
local ScenePreload = require(script.Parent.ScenePreload)
local TextureSets = require(script.Parent.TextureSets)
local TextureResidency = require(script.Parent.TextureResidency)
local TextureResidencyConstants = require(script.Parent.TextureResidency.Constants)
local Shared = ReplicatedStorage.GameShared
local SceneTransit = require(Shared.SceneTransit)
local SharedConstants = require(Shared.Constants)
local SharedTypes = require(Shared.Types)
local Constants = require(script.Constants)

local KINDS = SceneTransit.KINDS
local REPORTS = SceneTransit.REPORTS
local SCOPES = TextureResidencyConstants.SCOPES

-- What this module calls of the player's controls (PlayerScripts.PlayerModule:GetControls()).
type ControlsMethod = (self: Controls) -> ()
type Controls = { Enable: ControlsMethod, Disable: ControlsMethod }
type GetControls = (self: PlayerModule) -> Controls
type PlayerModule = { GetControls: GetControls }

local PortalFade = {}
local uiAwaited = false
local current: number? = nil
local serial = 0

function PortalFade.start()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")
	local gui = playerGui:FindFirstChild(Constants.COVER_SCREEN_NAME) :: ScreenGui?
	if not gui then
		gui = Instance.new("ScreenGui")
		gui.Name = Constants.COVER_SCREEN_NAME
		gui.IgnoreGuiInset = true
		gui.ResetOnSpawn = false
		local frame = Instance.new("Frame")
		frame.Name = Constants.VEIL_NAME
		frame.Size = UDim2.fromScale(1, 1)
		frame.BackgroundColor3 = Color3.new(0, 0, 0)
		frame.BorderSizePixel = 0
		frame.Parent = gui
		gui.Parent = playerGui
	end
	gui.DisplayOrder = Constants.DISPLAY_ORDER
	local veil = gui:WaitForChild(Constants.VEIL_NAME) :: Frame
	local message = Instance.new("TextLabel")
	message.Name = "Status"
	message.Size = UDim2.new(0.8, 0, 0, 50)
	message.Position = UDim2.fromScale(0.1, 0.65)
	message.BackgroundTransparency = 1
	message.TextColor3 = Constants.TEXT_COLOUR
	message.Font = Enum.Font.Garamond
	message.TextSize = 24
	message.TextWrapped = true
	message.Text = ""
	message.Parent = veil
	local function button(text: string, x: number): TextButton
		local made = Instance.new("TextButton")
		made.Size = UDim2.fromOffset(140, 44)
		made.AnchorPoint = Vector2.new(0.5, 0)
		made.Position = UDim2.new(0.5, x, 0.75, 0)
		made.BackgroundColor3 = Constants.BUTTON_COLOUR
		made.TextColor3 = message.TextColor3
		made.Font = message.Font
		made.TextSize = 22
		made.Text = text
		made.Visible = false
		made.Parent = veil
		return made
	end
	local retry = button(Constants.RETRY_TEXT, -78)
	local continue = button(Constants.CONTINUE_TEXT, 78)
	local controls: Controls? = nil
	local function hold(on: boolean)
		player:SetAttribute(SharedConstants.SCENE_PREPARING_ATTRIBUTE, on)
		if controls == nil then
			local scripts = player:FindFirstChild("PlayerScripts")
			local module = scripts and scripts:FindFirstChild("PlayerModule")
			if module then
				local ok, result = pcall(function()
					return (require(module :: ModuleScript) :: PlayerModule):GetControls()
				end)
				if ok then
					controls = result
				end
			end
		end
		if controls then
			if on then
				controls:Disable()
			else
				controls:Enable()
			end
		end
	end
	local tween: Tween? = nil
	local function fade(to: number, seconds: number): Tween
		if tween then
			tween:Cancel()
		end
		veil.Visible = true
		local made = TweenService:Create(veil, TweenInfo.new(seconds), { BackgroundTransparency = to })
		tween = made
		made:Play()
		return made
	end
	local remote = ReplicatedStorage:WaitForChild(SharedConstants.PORTAL_REMOTE_NAME) :: RemoteEvent
	local preparing = false
	local destination: SharedTypes.SceneTransitMessage? = nil
	local function prepare(data: SharedTypes.SceneTransitMessage, again: boolean?)
		if preparing then
			return
		end
		preparing = true
		local token = serial
		local id = data.id
		local function valid(): boolean
			return serial == token and current == id
		end
		retry.Visible = false
		continue.Visible = false
		message.Text = ""
		local began = os.clock()
		local root: BasePart? = nil
		local area: Instance? = nil
		while valid() and os.clock() - began < Constants.PLACE_WAIT_SECONDS do
			local character = player.Character
			root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local areas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
			area = areas and areas:FindFirstChild(data.area or data.target or "")
			local at = data.at
			if
				root
				and area
				and (typeof(at) ~= "Vector3" or (root.Position - at).Magnitude <= Constants.ARRIVAL_REACH_STUDS)
			then
				break
			end
			root = nil
			RunService.RenderStepped:Wait()
		end
		if not valid() then
			return
		end
		if not (root and area) then
			preparing = false
			message.Text = Constants.STILL_LOADING_TEXT
			retry.Visible = true
			return
		end
		local runtimeDeadline = os.clock() + Constants.ASSET_WAIT_SECONDS
		while
			valid()
			and not player:GetAttribute(SharedConstants.SCENE_RUNTIME_READY_ATTRIBUTE)
			and os.clock() < runtimeDeadline
		do
			RunService.RenderStepped:Wait()
		end
		if not valid() then
			return
		end
		CameraRig.snap()
		AreaMood.enter(area, data.at)
		local job = ScenePreload.start(area, data.at or root.Position, again)
		local deadline = os.clock() + Constants.ASSET_WAIT_SECONDS
		while
			valid()
			and (not job.done or not player:GetAttribute(SharedConstants.SCENE_RUNTIME_READY_ATTRIBUTE))
			and os.clock() < deadline
		do
			if os.clock() - began > Constants.STATUS_DELAY_SECONDS then
				message.Text = Constants.PREPARING_TEXT
			end
			RunService.RenderStepped:Wait()
		end
		if not valid() then
			return
		end
		preparing = false
		if not job.done or job.failed > 0 or not player:GetAttribute(SharedConstants.SCENE_RUNTIME_READY_ATTRIBUTE) then
			message.Text = Constants.LOAD_FAILED_TEXT
			retry.Visible = true
			continue.Visible = true
			return
		end
		-- Nothing appears uncovered unless its texture is held and ready (TextureResidency): the party and the UI for
		-- the session, this area's characters, foes and effects while the player is in it. The veil lifts when they are
		-- ready.
		TextureResidency.hold(SCOPES.SESSION, TextureSets.session())
		TextureResidency.hold(SCOPES.AREA, TextureSets.area(area))
		TextureResidency.await()
		-- The first entry also waits for the UI's images (UiKit.preload: the dialogue's portraits among them).
		if not uiAwaited then
			uiAwaited = true
			local uiDeadline = os.clock() + Constants.ASSET_WAIT_SECONDS
			while
				valid()
				and not player:GetAttribute(SharedConstants.UI_PRELOADED_ATTRIBUTE)
				and os.clock() < uiDeadline
			do
				RunService.RenderStepped:Wait()
			end
		end
		if not valid() then
			return
		end
		-- Two frames establish the snapped camera. They make no claim about the engine's shadow cache.
		RunService.RenderStepped:Wait()
		RunService.RenderStepped:Wait()
		if valid() then
			message.Text = ""
			remote:FireServer(REPORTS.READY, id)
		end
	end
	retry.MouseButton1Click:Connect(function()
		if destination then
			task.spawn(prepare, destination, true)
		end
	end)
	continue.MouseButton1Click:Connect(function()
		if current then
			remote:FireServer(REPORTS.READY, current)
		end
	end)
	remote.OnClientEvent:Connect(function(sent: string, data: SharedTypes.SceneTransitMessage)
		if type(data) ~= "table" or type(data.id) ~= "number" then
			return
		end
		local id = data.id
		local kind: string? = sent
		if kind == KINDS.SYNC then
			kind = SceneTransit.syncKind(data.phase, type(data.area or data.target) == "string")
			if kind == KINDS.RELEASE then
				current = id
			end
		end
		if kind == KINDS.LEAVE or kind == KINDS.SPAWN or kind == KINDS.SPAWN_HOLD then
			if current == id then
				if kind == KINDS.SPAWN then
					destination = data
					task.spawn(prepare, data, nil)
				end
				return
			end
			serial += 1
			current = id
			destination = data
			preparing = false
			hold(true)
			retry.Visible = false
			continue.Visible = false
			message.Text = ""
			if kind == KINDS.SPAWN or kind == KINDS.SPAWN_HOLD then
				fade(0, 0)
				if kind == KINDS.SPAWN then
					task.spawn(prepare, data, nil)
				end
			else
				-- The destination's sprites start loading as the veil comes down; this area's are still drawn.
				local areas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
				local target = areas and areas:FindFirstChild(data.target or "")
				if target then
					TextureResidency.hold(SCOPES.AREA, TextureSets.area(target))
				end
				fade(0, data.fade or Constants.FADE_SECONDS).Completed:Once(function(state)
					if current == id and state == Enum.PlaybackState.Completed then
						remote:FireServer(REPORTS.DARK, id)
					end
				end)
			end
		elseif kind == KINDS.ARRIVE and current == id then
			destination = data
			fade(0, 0)
			task.spawn(prepare, data, nil)
		elseif (kind == KINDS.RELEASE or kind == KINDS.CANCEL) and current == id then
			serial += 1
			preparing = false
			retry.Visible = false
			continue.Visible = false
			message.Text = ""
			if kind == KINDS.CANCEL then
				-- The player stays: the area's own set again, where a leave had begun to hold its destination's.
				local areas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
				local here = areas and areas:FindFirstChild(AreaMood.state().area or "")
				if here then
					TextureResidency.hold(SCOPES.AREA, TextureSets.area(here))
				end
			end
			fade(1, Constants.FADE_SECONDS).Completed:Once(function(state)
				if current == id and state == Enum.PlaybackState.Completed then
					current = nil
					veil.Visible = false
					hold(false)
					player:SetAttribute(SharedConstants.SCENE_READY_ATTRIBUTE, true)
					if kind == KINDS.RELEASE then
						remote:FireServer(REPORTS.VISIBLE, id)
					end
				end
			end)
		end
	end)
	player.CharacterRemoving:Connect(function()
		serial += 1
		current = nil
		preparing = false
		hold(true)
		fade(0, 0)
	end)
	hold(true)
	local homeName = AreaMood.state().area
	local homeAreas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
	local home = homeAreas and homeName and homeAreas:FindFirstChild(homeName)
	local spawn = workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	if home and spawn then
		ScenePreload.start(home, spawn.Position)
		-- The first area's sprites load while its scenery does.
		TextureResidency.hold(SCOPES.SESSION, TextureSets.session())
		TextureResidency.hold(SCOPES.AREA, TextureSets.area(home))
	end
	remote:FireServer(REPORTS.SYNC)
	-- Fetch the next destination well before the player reaches a gate. This does not move Camera.Focus or the sun.
	task.spawn(function()
		while true do
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local areas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
			if root and areas and not player:GetAttribute(SharedConstants.SCENE_PREPARING_ATTRIBUTE) then
				for _, gate in CollectionService:GetTagged(SharedConstants.PORTAL_TAG) do
					if
						gate:IsA("BasePart")
						and gate:IsDescendantOf(areas)
						and (gate.Position - root.Position).Magnitude <= Constants.GATE_REACH_STUDS
					then
						local name = gate:GetAttribute(SharedConstants.TARGET_ATTRIBUTE)
						local area = type(name) == "string" and areas:FindFirstChild(name)
						if area then
							for _, arrival in CollectionService:GetTagged(SharedConstants.PORTAL_ARRIVAL_TAG) do
								if
									arrival:IsA("BasePart")
									and arrival.Name == gate:GetAttribute(SharedConstants.ARRIVE_ATTRIBUTE)
									and arrival:IsDescendantOf(area)
								then
									ScenePreload.start(area, arrival.Position)
								end
							end
						end
					end
				end
			end
			task.wait(Constants.GATE_CHECK_SECONDS)
		end
	end)
end

return PortalFade
