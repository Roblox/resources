-- Darkens the screen's edges, framing every view. The strength is the mood's vignette
-- (Look.json), which LookApply writes to Lighting's Vignette attribute. A style may bring its own image
-- (Styles.json `vignette`); Lighting's Style attribute says which style LookApply drew last.
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage").GameShared
local SharedConstants = require(Shared.Constants)
local SharedTypes = require(Shared.Types)
local Look = require(Shared.Look) :: SharedTypes.Look
local Styles = require(Shared.Styles) :: SharedTypes.Styles

local Vignette = {}

local function imageFor(style: unknown): string
	local entry = if type(style) == "string" then Styles.styles[style] else nil
	local id = entry and entry.vignette or 0
	return SharedConstants.ASSET_URI_PREFIX .. tostring(if id ~= 0 then id else Look.images.vignette)
end

function Vignette.start()
	local gui = Instance.new("ScreenGui")
	gui.Name = "Vignette"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = -1
	local image = Instance.new("ImageLabel")
	image.Name = "Image"
	image.BackgroundTransparency = 1
	image.Size = UDim2.fromScale(1, 1)
	image.Image = imageFor(Lighting:GetAttribute(SharedConstants.STYLE_ATTRIBUTE))
	image.Parent = gui
	Lighting:GetAttributeChangedSignal(SharedConstants.STYLE_ATTRIBUTE):Connect(function()
		image.Image = imageFor(Lighting:GetAttribute(SharedConstants.STYLE_ATTRIBUTE))
	end)
	local function apply()
		local strength = Lighting:GetAttribute(SharedConstants.VIGNETTE_ATTRIBUTE)
		image.ImageTransparency = 1 - math.clamp(if typeof(strength) == "number" then strength else 0, 0, 1)
	end
	Lighting:GetAttributeChangedSignal(SharedConstants.VIGNETTE_ATTRIBUTE):Connect(apply)
	apply()
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

return Vignette
