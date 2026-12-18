-- The field camera: one angle that never turns, a narrow perspective lens,
-- and a focus that glides after the character's feet (ViewConfig.json through CameraFrame). The focus
-- stops at the edge of the area the character is in (CameraFrame.area). The depth of field focuses on
-- the focus, so the character stays in the sharp band. An area may override the angle and the look height
-- (CameraPitch, CameraYaw, CameraLookHeight) and the distance (CameraDistance); other areas use ViewConfig's.
-- At an area's closed end (a gate, a part tagged Portal, or nothing beyond it: CameraFrame.ends) the focus stops
-- the view's half width at the focus short of the bounds, computed each frame from the viewport, so the frame's
-- edge stops at the bounds and the next area never shows past the gate (CameraFrame.inset); where another area's
-- bounds begin with no gate (BlacksmithTown to the Arena) the focus stops at the bounds and the view runs on over
-- the seam. The character's feet stay MARGIN_STUDS inside the view's edge however near an end it walks.
-- CameraRig.snap makes the next frame take its focus at once, with no glide (a portal's arrival, under the black).
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.GameShared
local CameraFrame = require(Shared.CameraFrame)
local SharedConstants = require(Shared.Constants)
local SharedTypes = require(Shared.Types)
local View = require(Shared.ViewConfig) :: SharedTypes.ViewConfig
local Constants = require(script.Constants)

-- An area's closed ends as last read, and when (os.clock).
type Ends = { at: number, min: boolean, max: boolean }

local BIND = "FieldCamera"
local BIND_PRIORITY = Enum.RenderPriority.Camera.Value + 1

local CameraRig = {}

-- True until the next frame with a character takes its focus at once.
local snapping = false

-- The next frame frames the character where it stands, with no glide from the last focus.
function CameraRig.snap()
	snapping = true
end

-- Which of an area's ends are closed (CameraFrame.ends), read once every ENDS_AGE_SECONDS an area.
local endsCache = setmetatable({} :: { [Instance]: Ends }, { __mode = "k" })
local function endsOf(areas: Instance?, area: Instance): (boolean, boolean)
	local now = os.clock()
	local known = endsCache[area]
	if known and now - known.at < Constants.ENDS_AGE_SECONDS then
		return known.min, known.max
	end
	local gates = {}
	for _, item in CollectionService:GetTagged(SharedConstants.PORTAL_TAG) do
		if item:IsA("BasePart") and item:IsDescendantOf(area) then
			table.insert(gates, item.Position)
		end
	end
	local min, max = CameraFrame.ends(areas, area, gates)
	endsCache[area] = { at = now, min = min, max = max }
	return min, max
end

-- The point under the character's feet the camera looks at, lookHeight above them.
local function feetOf(character: Model): Vector3?
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not (root and humanoid) then
		return nil
	end
	return root.Position - Vector3.new(0, root.Size.Y / 2 + humanoid.HipHeight, 0)
end

function CameraRig.start()
	local player = Players.LocalPlayer
	local focus: Vector3? = nil
	local view: SharedTypes.CameraView = table.clone(View)
	local effect =
		Lighting:WaitForChild(SharedConstants.LOOK_DEPTH_OF_FIELD_NAME, Constants.DEPTH_OF_FIELD_WAIT_SECONDS)
	local dof = effect :: DepthOfFieldEffect?
	RunService:BindToRenderStep(BIND, BIND_PRIORITY, function(dt: number)
		-- The battle's camera (Battle/BattleCamera) frames the stage while a battle runs.
		if player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE) then
			focus = nil
			return
		end
		local camera = workspace.CurrentCamera
		local character = player.Character
		local feet = character and feetOf(character)
		view.pitch = View.pitch
		view.yaw = View.yaw
		view.orthographic = false
		if feet then
			local areas = workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME)
			local bounds, distance, area = CameraFrame.area(areas, feet)
			view.distance = distance or View.distance
			local pitch = area and area:GetAttribute(SharedConstants.CAMERA_PITCH_ATTRIBUTE)
			local yaw = area and area:GetAttribute(SharedConstants.CAMERA_YAW_ATTRIBUTE)
			local lookHeight = area and area:GetAttribute(SharedConstants.CAMERA_LOOK_HEIGHT_ATTRIBUTE)
			view.orthographic = area ~= nil
				and area:GetAttribute(SharedConstants.CAMERA_PROJECTION_ATTRIBUTE)
					== SharedConstants.ORTHOGRAPHIC_PROJECTION
			if typeof(pitch) == "number" and pitch > 0 and pitch < Constants.AREA_PITCH_LIMIT then
				view.pitch = pitch
			end
			if typeof(yaw) == "number" and yaw > -math.huge and yaw < math.huge then
				view.yaw = (yaw + 180) % 360 - 180
			end
			local height = if typeof(lookHeight) == "number" then lookHeight else View.lookHeight
			local target = feet + Vector3.new(0, height, 0)
			-- The ends run across the screen only while the camera looks along -Z (yaw 0, the walk's view).
			if bounds and area and math.abs(view.yaw) < 1 then
				local size = camera.ViewportSize
				local aspect = if size.Y > 0 then size.X / size.Y else 16 / 9
				local half = CameraFrame.halfWidth(view, view.distance, aspect)
				local closedMin, closedMax = endsOf(areas, area)
				target = CameraFrame.clamp(target, CameraFrame.inset(bounds, closedMin, closedMax, half))
				target = CameraFrame.keep(target, feet, half, Constants.MARGIN_STUDS)
			else
				target = CameraFrame.clamp(target, bounds)
			end
			if snapping then
				snapping = false
				focus = nil
			end
			focus = if focus and (focus - target).Magnitude < Constants.JUMP_STUDS
				then focus:Lerp(target, 1 - math.exp(-View.focusRate * dt))
				else target
		end
		if not focus then
			return
		end
		camera.CameraType = Enum.CameraType.Scriptable
		CameraFrame.lens(view, camera)
		camera.CFrame = CameraFrame.frame(view, focus)
		camera.Focus = CFrame.new(focus)
		if dof then
			dof.FocusDistance = view.distance
		end
	end)
end

return CameraRig
