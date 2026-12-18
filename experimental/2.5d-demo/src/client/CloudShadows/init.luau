-- Cloud shadows: every part tagged CloudShadow drifts along +X and wraps
-- from past its XMax attribute back to its XMin, so soft shade passes over the field's levels as clouds move
-- overhead.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local SharedConstants = require(ReplicatedStorage.GameShared.Constants)
local Constants = require(script.Constants)

local CloudShadows = {}

-- Studs a second. Set it to speed the clouds up.
CloudShadows.speed = Constants.SPEED_STUDS_PER_SECOND

function CloudShadows.start()
	RunService.Heartbeat:Connect(function(dt: number)
		local parts: { BasePart } = {}
		local frames: { CFrame } = {}
		for _, part in CollectionService:GetTagged(SharedConstants.CLOUD_SHADOW_TAG) do
			if part:IsA("BasePart") and part.CastShadow then
				local x0 = part:GetAttribute(SharedConstants.X_MIN_ATTRIBUTE)
				local x1 = part:GetAttribute(SharedConstants.X_MAX_ATTRIBUTE)
				local frame = part.CFrame + Vector3.new(CloudShadows.speed * dt, 0, 0)
				if typeof(x0) == "number" and typeof(x1) == "number" and frame.X - part.Size.X / 2 > x1 then
					frame -= Vector3.new(x1 - x0 + part.Size.X, 0, 0)
				end
				table.insert(parts, part)
				table.insert(frames, frame)
			end
		end
		if #parts > 0 then
			workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
		end
	end)
end

return CloudShadows
