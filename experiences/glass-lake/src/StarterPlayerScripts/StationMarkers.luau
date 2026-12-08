--!strict
-- Marks each relic station for this client: a faint glowing disc on the ice, the station's relic (see
-- StationRelic) with its lantern lit, and the station's name as you come near. Each marker sits
-- at the station's placement nearest the local player, so stations show across the world's seam too

local StationMarkers = {}
local started = false

function StationMarkers.start()
	if started then
		return
	end
	started = true

	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")

	local World = require(ReplicatedStorage:WaitForChild("InfiniteWorld"))
	local Stations = require(ReplicatedStorage:WaitForChild("Stations"))
	local StationRelic = require(script.Parent:WaitForChild("StationRelic"))

	local ICE = Color3.fromRGB(160, 225, 255)
	local DISC_TRANSPARENCY = 0.94
	-- A second, wider disc fades the edge out; both share a color, so their draw order doesn't matter
	local HALO_WIDTH = 3
	local HALO_TRANSPARENCY = 0.97
	-- Just above carve marks, so marks inside a station show through the glow rather than over it
	local DISC_LIFT = 0.03
	-- Relics farther than this are put away: past the mountain ring (700 studs) they would draw in front of the
	-- mountains. They fade out over the last RELIC_FADE studs, so one doesn't pop in or out on the horizon
	local RELIC_RANGE = 650
	local RELIC_FADE = 150
	local LABEL_HEIGHT = 28 -- above the relic's lantern
	-- The name fades in between these distances, and back out over LABEL_EXIT studs on the way into the station,
	-- whose name SkateHUD shows in the corner of the screen
	local LABEL_FAR, LABEL_NEAR = 140, 70
	local LABEL_EXIT = 20
	-- From the map view a marker is only a faint trace, with no name; the map names its station itself
	local MAP_DISC_TRANSPARENCY = 0.975
	local MAP_HALO_TRANSPARENCY = 0.99

	local player = Players.LocalPlayer

	local folder = Instance.new("Folder")
	folder.Name = "StationMarkers"
	folder.Parent = workspace

	local function disc(parent: Instance, radius: number, lift: number, transparency: number): Part
		local part = Instance.new("Part")
		part.Shape = Enum.PartType.Cylinder
		part.Size = Vector3.new(0.01, radius * 2, radius * 2)
		part.CFrame = CFrame.new(0, lift, 0) * CFrame.Angles(0, 0, math.pi / 2)
		part.Material = Enum.Material.Neon
		part.Color = ICE
		part.Transparency = transparency
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Parent = parent
		return part
	end

	type Marker = {
		station: Stations.Station,
		model: Model,
		disc: BasePart,
		halo: BasePart,
		relic: StationRelic.Relic,
		relicParts: { BasePart },
		relicLights: { { light: Light, brightness: number } },
		-- How far the relic has faded, from 0 (solid) to 1 (put away)
		fade: number,
		label: TextLabel,
		shift: Vector3,
		phase: number,
	}

	local markers: { Marker } = {}

	for i, station in Stations.LIST do
		local model = Instance.new("Model")
		model.Name = station.name
		local base = disc(model, Stations.RADIUS, DISC_LIFT, DISC_TRANSPARENCY)
		local halo = disc(model, Stations.RADIUS + HALO_WIDTH, DISC_LIFT - 0.002, HALO_TRANSPARENCY)
		model.PrimaryPart = base

		local tag = Instance.new("Attachment")
		-- The disc is rotated onto its side, so its local X axis is world up
		tag.Position = Vector3.new(LABEL_HEIGHT, 0, 0)
		tag.Parent = base
		local billboard = Instance.new("BillboardGui")
		billboard.Size = UDim2.fromOffset(220, 24)
		billboard.LightInfluence = 0
		billboard.Adornee = tag
		billboard.Parent = tag
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.Font = Enum.Font.GothamMedium
		label.TextSize = 14
		label.TextColor3 = Color3.fromRGB(225, 240, 255)
		label.Text = string.upper(station.name)
		label.TextTransparency = 1
		label.Parent = billboard

		model:PivotTo(CFrame.new(station.position + Vector3.new(0, DISC_LIFT, 0)) * CFrame.Angles(0, 0, math.pi / 2))
		model.Parent = folder

		local relic = StationRelic.build(i)
		relic.model.Name = station.name .. "Relic"
		relic.model:PivotTo(CFrame.new(station.position))
		local relicParts, relicLights = {}, {}
		for _, descendant in relic.model:GetDescendants() do
			if descendant:IsA("BasePart") then
				table.insert(relicParts, descendant)
			elseif descendant:IsA("Light") then
				table.insert(relicLights, { light = descendant, brightness = descendant.Brightness })
			end
		end

		table.insert(markers, {
			station = station,
			model = model,
			disc = base,
			halo = halo,
			relic = relic,
			relicParts = relicParts,
			relicLights = relicLights,
			fade = -1,
			label = label,
			shift = Vector3.zero,
			phase = i * 1.7,
		})
	end

	RunService.RenderStepped:Connect(function()
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local here = if root then root.Position else Vector3.zero
		local mapView = player:GetAttribute("MapView") == true
		local t = os.clock()
		for _, marker in markers do
			local offset = Stations.offset(here, marker.station)
			local placed = Vector3.new(here.X + offset.X, World.ICE_Y, here.Z + offset.Z)
			local shift = placed - marker.station.position
			if shift ~= marker.shift then
				marker.shift = shift
				marker.model:PivotTo(
					CFrame.new(placed + Vector3.new(0, DISC_LIFT, 0)) * CFrame.Angles(0, 0, math.pi / 2)
				)
				marker.relic.model:PivotTo(CFrame.new(placed))
			end

			-- A slow breath, out of step between stations
			local breath = 0.5 + 0.5 * math.sin(t * 0.8 + marker.phase)
			marker.disc.Transparency = if mapView then MAP_DISC_TRANSPARENCY else DISC_TRANSPARENCY - 0.02 * breath
			marker.halo.Transparency = if mapView then MAP_HALO_TRANSPARENCY else HALO_TRANSPARENCY

			local distance = offset.Magnitude
			local relicModel = marker.relic.model
			local fade = math.clamp((distance - (RELIC_RANGE - RELIC_FADE)) / RELIC_FADE, 0, 1)
			local shown = fade < 1
			if shown ~= (relicModel.Parent ~= nil) then
				relicModel.Parent = if shown then folder else nil
			end
			if shown and fade ~= marker.fade then
				marker.fade = fade
				for _, part in marker.relicParts do
					part.LocalTransparencyModifier = fade
				end
				for _, entry in marker.relicLights do
					entry.light.Brightness = entry.brightness * (1 - fade)
				end
			end

			local far = math.clamp((distance - LABEL_NEAR) / (LABEL_FAR - LABEL_NEAR), 0, 1)
			local inside = 1 - math.clamp((distance - Stations.RADIUS) / LABEL_EXIT, 0, 1)
			marker.label.TextTransparency = math.max(far, inside) * 0.9 + 0.1
			marker.label.Visible = not mapView and distance > Stations.RADIUS and distance < LABEL_FAR
		end
	end)
end

return StationMarkers
