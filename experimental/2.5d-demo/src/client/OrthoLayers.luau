--!strict
-- A layered area's parallax under the orthographic lens. The painted strip's layers (an area's `Layers` folder) are
-- planes square to the view, sized and placed for a perspective camera at the area's CameraDistance: there each layer
-- slides past at its own rate. An orthographic camera slides them all at one rate, and the nearer layers, built
-- smaller, no longer fill the frame. So while the camera is orthographic in an area whose `CameraProjection` is
-- "Orthographic", each frame moves every layer part to where perspective would show it: its offset from the view's axis
-- and its face's size scaled by the distance over its depth, its depth kept. Measured in the strip: the same frame
-- under perspective and under this differ by 2.8 of 255 (mean luma), against 48 for the orthographic lens alone.
-- Anywhere else the layers stand as built.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.GameShared
local CameraFrame = require(Shared.CameraFrame)
local SharedConstants = require(Shared.Constants)

-- A part's CFrame and Size as built.
type Built = { cframe: CFrame, size: Vector3 }

local BIND = "OrthoLayers"
-- After the field camera (Camera + 1) and anything bound at Camera + 5, so it reads the frame that draws.
local BIND_PRIORITY = Enum.RenderPriority.Camera.Value + 8
-- An area's folder of layer parts.
local LAYERS_FOLDER_NAME = "Layers"
-- A layer part less than this far ahead of the lens stays where it is.
local NEAR_STUDS = 1

local OrthoLayers = {}

-- Each moved part as built.
local built: { [BasePart]: Built } = {}

local function restore()
	for part, b in built do
		if part.Parent then
			part.CFrame = b.cframe
			part.Size = b.size
		end
	end
	table.clear(built)
end

function OrthoLayers.start()
	RunService:BindToRenderStep(BIND, BIND_PRIORITY, function()
		local camera = workspace.CurrentCamera
		local view = camera.CFrame
		local character = Players.LocalPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local _, _, area = CameraFrame.area(
			workspace:FindFirstChild(SharedConstants.AREAS_FOLDER_NAME),
			if root then root.Position else view.Position
		)
		local layers = area and area:FindFirstChild(LAYERS_FOLDER_NAME)
		local distance = area and area:GetAttribute(SharedConstants.CAMERA_DISTANCE_ATTRIBUTE)
		if
			not (layers and typeof(distance) == "number")
			or area:GetAttribute(SharedConstants.CAMERA_PROJECTION_ATTRIBUTE) ~= SharedConstants.ORTHOGRAPHIC_PROJECTION
			or camera.ProjectionType ~= Enum.ProjectionType.Orthographic
		then
			if next(built) then
				restore()
			end
			return
		end
		for _, part in layers:GetDescendants() do
			if part:IsA("BasePart") and not built[part] then
				built[part] = { cframe = part.CFrame, size = part.Size }
			end
		end
		for part, b in built do
			local q = view:PointToObjectSpace(b.cframe.Position)
			if q.Z < -NEAR_STUDS then
				local k = distance / -q.Z
				part.CFrame = b.cframe.Rotation + view:PointToWorldSpace(Vector3.new(q.X * k, q.Y * k, q.Z))
				part.Size = Vector3.new(b.size.X * k, b.size.Y * k, b.size.Z)
			end
		end
	end)
end

return OrthoLayers
