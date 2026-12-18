-- Screen copies of the battle's current atlas frames, placed over their projected mesh or legacy billboard.
-- Target focus lifts them over a dimmed world; impact frames use them as silhouettes.
local BattleActors = require(script.Parent.BattleActors)
local AnimatedSprites = require(script.Parent.Parent.AnimatedSprites)

local SpriteCutout = {}

function SpriteCutout.new(parent: Instance, zIndex: number): ImageLabel
	local label = Instance.new("ImageLabel")
	label.Name = "Cutout"
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.BackgroundTransparency = 1
	label.ResampleMode = Enum.ResamplerMode.Pixelated
	label.ZIndex = zIndex
	label.Visible = false
	label.Parent = parent
	return label
end

-- Puts `label` over unit `key`'s rendered frame; false (and hidden) when the unit is gone or
-- behind the camera.
function SpriteCutout.place(label: ImageLabel, key: string, camera: Camera): boolean
	local actor = BattleActors.get(key)
	if not actor or (actor.koAt and os.clock() > actor.koAt) then
		label.Visible = false
		return false
	end
	local position, size = BattleActors.screenRect(key, camera)
	if not (position and size) then
		label.Visible = false
		return false
	end
	label.Size = UDim2.fromOffset(size.X, size.Y)
	label.Position = UDim2.fromOffset(position.X, position.Y)
	if actor.player then
		AnimatedSprites.follow(label, actor.player)
	else
		label.Image = actor.label.Image
		label.ImageRectOffset = actor.label.ImageRectOffset
		label.ImageRectSize = actor.label.ImageRectSize
	end
	label.Visible = true
	return true
end

return SpriteCutout
