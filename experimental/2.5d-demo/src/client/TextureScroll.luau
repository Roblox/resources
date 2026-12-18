-- Moves every Texture tagged ScrollTexture along V at its Speed attribute and along U at its Drift attribute
-- (studs a second): the fall's streaks pour, the brook's ripples flow and its caustics drift across them.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local SharedConstants = require(ReplicatedStorage.GameShared.Constants)

local TextureScroll = {}

function TextureScroll.start()
	RunService.RenderStepped:Connect(function(dt: number)
		for _, texture in CollectionService:GetTagged(SharedConstants.SCROLL_TEXTURE_TAG) do
			if texture:IsA("Texture") then
				local speed = texture:GetAttribute(SharedConstants.SPEED_ATTRIBUTE)
				local drift = texture:GetAttribute(SharedConstants.DRIFT_ATTRIBUTE)
				local tileV = texture.StudsPerTileV
				local tileU = texture.StudsPerTileU
				if typeof(speed) == "number" and tileV > 0 then
					texture.OffsetStudsV = (texture.OffsetStudsV + speed * dt) % tileV
				end
				if typeof(drift) == "number" and tileU > 0 then
					texture.OffsetStudsU = (texture.OffsetStudsU + drift * dt) % tileU
				end
			end
		end
	end)
end

return TextureScroll
