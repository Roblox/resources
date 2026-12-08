--!strict
-- Ice momentum: speed builds up gradually, turns carve smooth arcs, and the skater keeps gliding
-- after the movement keys are released. With no input of their own, the skater follows the AutoPath
-- player attribute, the way AutoPath sets toward a station or along an ice emote, turning tighter for
-- an emote; any input of their own ends the path. Skaters never climb, so gliding into a relic or
-- another skater doesn't haul them up it

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local ACCELERATION = 2.5 -- how quickly the glide catches up to held input, per second
local EMOTE_ACCELERATION = 7 -- the same while tracing an ice emote, so its loops come out tight
local GLIDE_DECAY = 0.9 -- how quickly a released glide slows down, per second
local STOP_BELOW = 0.05 -- fraction of WalkSpeed treated as standing still

local player = Players.LocalPlayer

local SkateGlide = {}

-- Starts gliding for `character`; the returned function stops it
function SkateGlide.start(character: Model): () -> ()
	local AutoPath = require(player:WaitForChild("PlayerScripts"):WaitForChild("AutoPath"))
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
	local bindingName = "SkateGlide" .. HttpService:GenerateGUID(false)

	local glide = Vector3.zero

	-- Runs right after the default controls: MoveDirection still holds this frame's input, and this
	-- Move call replaces it with the smoothed glide before physics
	RunService:BindToRenderStep(bindingName, Enum.RenderPriority.Input.Value + 1, function(dt: number)
		if humanoid.Health <= 0 then
			return
		end
		local target = humanoid.MoveDirection
		local acceleration = ACCELERATION
		if target.Magnitude > 0 then
			if AutoPath.active() then
				AutoPath.stop("steered")
			end
		else
			local path = player:GetAttribute("AutoPath")
			if typeof(path) == "Vector3" then
				target = path
				if player:GetAttribute("IceEmote") then
					acceleration = EMOTE_ACCELERATION
				end
			end
		end
		local rate = if target.Magnitude > 0 then acceleration else GLIDE_DECAY
		glide = glide:Lerp(target, 1 - math.exp(-rate * dt))
		if target.Magnitude == 0 and glide.Magnitude < STOP_BELOW then
			glide = Vector3.zero
		end
		humanoid:Move(glide, false)
	end)

	return function()
		RunService:UnbindFromRenderStep(bindingName)
	end
end

return SkateGlide
