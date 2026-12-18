--!strict
-- The field camera's frame, shared by CameraRig, Game View and the look checks. The camera looks along
-- one fixed direction (ViewConfig's yaw and pitch) at a focus that follows the character, through a
-- perspective lens. Pure: the view comes in as an argument, so a check can pass a fresh clone of ViewConfig.
local Constants = require(script.Constants)
local SharedConstants = require(script.Parent.Constants)
local Types = require(script.Parent.Types)

local CameraFrame = {}

export type Bounds = Types.CameraBounds

-- The unit vector from the focus back to the camera.
function CameraFrame.back(view: Types.CameraView): Vector3
	local yaw = math.rad(view.yaw)
	local pitch = math.rad(view.pitch)
	return Vector3.new(math.sin(yaw) * math.cos(pitch), math.sin(pitch), math.cos(yaw) * math.cos(pitch))
end

-- The screen's right and the level direction away from the camera.
function CameraFrame.axes(view: Types.CameraView): (Vector3, Vector3)
	local back = CameraFrame.back(view)
	local ahead = Vector3.new(-back.X, 0, -back.Z).Unit
	return ahead:Cross(Vector3.yAxis), ahead
end

-- Where the camera stands to look at a focus.
function CameraFrame.eye(view: Types.CameraView, focus: Vector3): Vector3
	return focus + CameraFrame.back(view) * view.distance
end

-- The camera's CFrame while it looks at a focus.
function CameraFrame.frame(view: Types.CameraView, focus: Vector3): CFrame
	return CFrame.lookAt(CameraFrame.eye(view, focus), focus)
end

-- Half the view's height in studs at a depth along the view.
function CameraFrame.halfHeight(view: Types.CameraView, depth: number): number
	return depth * math.tan(math.rad(view.fieldOfView / 2))
end

-- Gives a camera the view's lens. The orthographic camera draws only on a Studio test channel, so the
-- field camera is perspective everywhere.
function CameraFrame.lens(view: Types.CameraView, camera: Camera)
	if view.orthographic then
		local size = 2 * CameraFrame.halfHeight(view, view.distance)
		local ok = pcall(function()
			if camera.ProjectionType ~= Enum.ProjectionType.Orthographic then
				camera.ProjectionType = Enum.ProjectionType.Orthographic
			end
			if math.abs(camera.OrthographicSize - size) > 1e-3 then
				camera.OrthographicSize = size
			end
		end)
		if ok then
			return
		end
	end
	if camera.ProjectionType ~= Enum.ProjectionType.Perspective then
		camera.ProjectionType = Enum.ProjectionType.Perspective
	end
	if camera.FieldOfView ~= view.fieldOfView then
		camera.FieldOfView = view.fieldOfView
	end
end

-- The bounds and camera distance of the area a point lies in. An area is a child of workspace.Areas with
-- a Rect attribute CameraBounds, whose X runs along world X and whose Y runs along world Z, and may carry
-- a CameraDistance that replaces ViewConfig's (some maps are framed from farther back). Also gives the
-- area itself. Reads the areas' attributes and changes nothing.
function CameraFrame.area(areas: Instance?, point: Vector3): (Bounds?, number?, Instance?)
	for _, area in if areas then areas:GetChildren() else {} do
		local rect = area:GetAttribute(SharedConstants.CAMERA_BOUNDS_ATTRIBUTE)
		if typeof(rect) == "Rect" then
			local inside = point.X >= rect.Min.X
				and point.X <= rect.Max.X
				and point.Z >= rect.Min.Y
				and point.Z <= rect.Max.Y
			if inside then
				local distance = area:GetAttribute(SharedConstants.CAMERA_DISTANCE_ATTRIBUTE)
				return { minX = rect.Min.X, maxX = rect.Max.X, minZ = rect.Min.Y, maxZ = rect.Max.Y },
					if typeof(distance) == "number" then distance else nil,
					area
			end
		end
	end
	return nil, nil, nil
end

-- The focus kept inside an area's bounds, so the view stops at the area's edge.
-- A bounds axis narrower than zero leaves that axis free.
function CameraFrame.clamp(focus: Vector3, bounds: Bounds?): Vector3
	if not bounds then
		return focus
	end
	local x = if bounds.maxX >= bounds.minX then math.clamp(focus.X, bounds.minX, bounds.maxX) else focus.X
	local z = if bounds.maxZ >= bounds.minZ then math.clamp(focus.Z, bounds.minZ, bounds.maxZ) else focus.Z
	return Vector3.new(x, focus.Y, z)
end

-- Half the view's width in studs at a depth along the view, for a viewport `aspect` (its width over its
-- height): at the focus (depth view.distance) about 28.7 studs on a 16:9 screen at the field camera's lens.
function CameraFrame.halfWidth(view: Types.CameraView, depth: number, aspect: number): number
	return CameraFrame.halfHeight(view, depth) * aspect
end

-- Which of an area's ends along X are closed to the view: (its min X end, its max X end). An end is closed
-- where a gate stands (one of `gates`, the positions of the parts tagged Portal under the area: a gate closes
-- the end it stands nearer) or where no other area's bounds begin (nothing beyond it). An end where another
-- area's bounds begin and no gate stands is open: the walk goes on into that area on foot (BlacksmithTown to
-- the Arena), so the view runs on over the seam. Reads the areas' CameraBounds; changes nothing.
function CameraFrame.ends(areas: Instance?, area: Instance, gates: { Vector3 }): (boolean, boolean)
	local rect = area:GetAttribute(SharedConstants.CAMERA_BOUNDS_ATTRIBUTE)
	if typeof(rect) ~= "Rect" then
		return false, false
	end
	local minX = rect.Min.X
	local maxX = rect.Max.X
	local middle = (minX + maxX) / 2
	local gateMin = false
	local gateMax = false
	for _, at in gates do
		if at.X < middle then
			gateMin = true
		else
			gateMax = true
		end
	end
	local nextMin = false
	local nextMax = false
	for _, other in if areas then areas:GetChildren() else {} do
		local r = other ~= area and other:GetAttribute(SharedConstants.CAMERA_BOUNDS_ATTRIBUTE)
		if typeof(r) == "Rect" and r.Min.Y < rect.Max.Y and r.Max.Y > rect.Min.Y then
			nextMin = nextMin or math.abs(r.Max.X - minX) <= Constants.SEAM_STUDS
			nextMax = nextMax or math.abs(r.Min.X - maxX) <= Constants.SEAM_STUDS
		end
	end
	return gateMin or not nextMin, gateMax or not nextMax
end

-- An area's bounds with each closed end (CameraFrame.ends) pulled in by `half` (the view's half width at
-- the focus), so a focus kept inside them (CameraFrame.clamp) never shows the view past that end: what lies
-- past a gate or the area's last edge stays out of the frame.
-- Where the pulled-in ends cross (an area narrower than the view), the focus stands between them.
function CameraFrame.inset(bounds: Bounds, closedMin: boolean, closedMax: boolean, half: number): Bounds
	local minX = if closedMin then bounds.minX + half else bounds.minX
	local maxX = if closedMax then bounds.maxX - half else bounds.maxX
	if bounds.maxX >= bounds.minX and minX > maxX then
		local middle = (minX + maxX) / 2
		minX = middle
		maxX = middle
	end
	return { minX = minX, maxX = maxX, minZ = bounds.minZ, maxZ = bounds.maxZ }
end

-- The focus moved along X, as little as it takes, so the character's `feet` stand at least `margin` studs
-- inside the view's edge (`half` is the view's half width at the focus): a walk that runs on nearer a closed
-- end than `half` (a builder's to fix: the end shows a little past it then) never leaves the character off
-- the screen.
function CameraFrame.keep(focus: Vector3, feet: Vector3, half: number, margin: number): Vector3
	local reach = math.max(half - margin, 0)
	return Vector3.new(math.clamp(focus.X, feet.X - reach, feet.X + reach), focus.Y, focus.Z)
end

return CameraFrame
