-- The baked mask's projected capsules also shade moving sprites. Spatial bins keep per-frame work local.
local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local Constants = require(script.Parent.Constants)

local CanopyShade = {}

-- One capsule of the mask on the ground, as the bake wrote it: [x1, z1, x2, z2, radius].
type Capsule = { number }

type State = {
	-- The mask's box on the ground: [minX, maxX, minZ, maxZ].
	region: { number },
	-- The direction toward the sun: [x, y, z].
	sun: { number },
	bins: { [string]: { Capsule } },
	alpha: number,
	softness: number,
	-- The rain the mask's parts were last faded for.
	rain: number?,
}

local CELL = 16
local BIN_SEPARATOR = ":"
local cached: Instance? = nil
local state: State? = nil

local function binKey(x: number, z: number): string
	return x .. BIN_SEPARATOR .. z
end

function CanopyShade.factor(position: Vector3): number
	local areas = workspace:FindFirstChild(Constants.AREAS_FOLDER_NAME)
	local area = areas and areas:FindFirstChild((Lighting:GetAttribute(Constants.SCENE_AREA_ATTRIBUTE) or "") :: string)
	local bake = area
		and area:GetAttribute(Constants.BAKED_CANOPY_ATTRIBUTE)
		and area:FindFirstChild(Constants.BAKED_CANOPY_NAME)
	if not bake then
		return 1
	end
	if cached ~= bake then
		local coverage = bake:FindFirstChild(Constants.CANOPY_COVERAGE_NAME)
		if not coverage or not bake:GetAttribute(Constants.SUN_ATTRIBUTE) then
			return 1
		end
		local sun = HttpService:JSONDecode(bake:GetAttribute(Constants.SUN_ATTRIBUTE) :: string)
		local built: State = {
			region = HttpService:JSONDecode(bake:GetAttribute(Constants.REGION_ATTRIBUTE) :: string),
			sun = sun,
			bins = {},
			alpha = (bake:GetAttribute(Constants.SHADOW_ALPHA_ATTRIBUTE) or 0.38) :: number,
			softness = (bake:GetAttribute(Constants.SOFTNESS_ATTRIBUTE) or 0.18) :: number,
		}
		state = built
		for _, chunk in coverage:GetChildren() do
			if chunk:IsA("StringValue") then
				for _, d in HttpService:JSONDecode(chunk.Value) do
					local reach = d[5] + built.softness
					local x0 = math.floor((math.min(d[1], d[3]) - reach) / CELL)
					local x1 = math.floor((math.max(d[1], d[3]) + reach) / CELL)
					local z0 = math.floor((math.min(d[2], d[4]) - reach) / CELL)
					local z1 = math.floor((math.max(d[2], d[4]) + reach) / CELL)
					for x = x0, x1 do
						for z = z0, z1 do
							local key = binKey(x, z)
							built.bins[key] = built.bins[key] or {}
							table.insert(built.bins[key], d)
						end
					end
				end
			end
		end
		cached = bake
	end
	assert(state, "the canopy's mask is read before it shades")
	local rain = math.clamp((Lighting:GetAttribute(Constants.RAIN_ATTRIBUTE) or 0) :: number, 0, 1)
	if state.rain ~= rain then
		state.rain = rain
		for _, part in bake:GetChildren() do
			if part:IsA("MeshPart") then
				part.Transparency = 0.02 + rain * 0.78
			end
		end
	end
	local r = state.region
	local sun = state.sun
	if position.X < r[1] or position.X > r[2] or position.Z < r[3] or position.Z > r[4] then
		return 1
	end
	local x = position.X - position.Y * sun[1] / sun[2]
	local z = position.Z - position.Y * sun[3] / sun[2]
	local list = state.bins[binKey(math.floor(x / CELL), math.floor(z / CELL))]
	local shade = 0
	for _, d in list or {} do
		local dx = d[3] - d[1]
		local dz = d[4] - d[2]
		local squared = dx * dx + dz * dz
		local t = if squared > 1e-8 then math.clamp(((x - d[1]) * dx + (z - d[2]) * dz) / squared, 0, 1) else 0
		local distance = math.sqrt((x - d[1] - t * dx) ^ 2 + (z - d[2] - t * dz) ^ 2)
		local cover = math.clamp((d[5] + state.softness - distance) / math.max(2 * state.softness, 0.001), 0, 1)
		shade = math.max(shade, cover * cover * (3 - 2 * cover))
		if shade >= 1 then
			break
		end
	end
	return 1 - state.alpha * shade * (1 - rain * 0.8)
end

return CanopyShade
