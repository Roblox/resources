-- The forge's menu: each recipe of Adventure/Crafting in the forge's order, with the
-- piece it makes, the member it goes on, what it costs against what this player has (its Materials and Gold), and a
-- Make button that the server may refuse (ReplicatedStorage.AdventureNet.Craft, src/server/Adventure/CraftServer).
-- A craft station's dialogue opens it (src/client/Interactions); walking away, a battle or Close shuts it.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.GameShared
local BattleData = require(Shared.Battle.BattleData)
local AdventureConstants = require(Shared.Adventure.Constants)
local AdventureTypes = require(Shared.Adventure.Types)
local Bag = require(Shared.Adventure.Bag)
local Classes = require(Shared.Adventure.Classes)
local Crafting = require(Shared.Adventure.Crafting)
local SharedConstants = require(Shared.Constants)
local UiKit = require(script.Parent.Parent.Battle.UiKit)
local Constants = require(script.Constants)

local REASONS = AdventureConstants.REASONS

local ForgeMenu = {}

-- The menu's widest, in UiKit's units (the field panels').
local SIZE = UiKit.SIZE
local PAD = SIZE.PAD
local PANEL_W = SIZE.PANEL_FIELD_W
-- What the menu shows of the player: it is drawn again when one of these changes.
local SHOWN_ATTRIBUTES = {
	SharedConstants.MATERIALS_ATTRIBUTE,
	SharedConstants.GOLD_ATTRIBUTE,
	SharedConstants.GEAR_ATTRIBUTE,
}

local player = Players.LocalPlayer
local gui: ScreenGui? = nil
local station: BasePart? = nil
local note = ""
local watching: { RBXScriptConnection } = {}

local function decode(value: unknown): unknown
	if type(value) ~= "string" then
		return nil
	end
	local ok, decoded = pcall(HttpService.JSONDecode, HttpService, value)
	return if ok then decoded else nil
end

-- What a refusal means to the player: "not enough <material>" by the material's name.
local function explain(reason: unknown): string
	local short = type(reason) == "string" and reason:match(AdventureConstants.NOT_ENOUGH_PATTERN)
	if short then
		local loot = BattleData.loot[short]
		return string.format(Constants.NOT_ENOUGH_TEXT_FORMAT, if loot then loot.name else short)
	elseif reason == REASONS.ALREADY_MADE then
		return Constants.ALREADY_MADE_TEXT
	end
	return tostring(reason)
end

function ForgeMenu.close()
	for _, connection in watching do
		connection:Disconnect()
	end
	watching = {}
	if gui then
		gui:Destroy()
		gui = nil
	end
	station = nil
end

local function draw()
	if gui then
		gui:Destroy()
	end
	local screen = UiKit.screen("ForgeMenu", Constants.DISPLAY_ORDER)
	screen.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui = screen
	local recipes = Crafting.recipes()
	local height = Constants.ROWS_Y + #recipes * Constants.ROW_HEIGHT + Constants.FOOT_HEIGHT
	local root = UiKit.scaled(screen)
	local panel = UiKit.panel(root, UDim2.new(0.94, 0, 0, height), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	UiKit.make("UISizeConstraint", { Parent = panel, MaxSize = Vector2.new(PANEL_W, height) })
	UiKit.text(panel, Constants.TITLE_TEXT, SIZE.TEXT_TITLE, UiKit.STRONG, UiKit.GOLD, {
		Position = UDim2.fromOffset(0, 18),
		Size = UDim2.new(1, 0, 0, SIZE.TEXT_TITLE + 4),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	local materials = Bag.clean(decode(player:GetAttribute(SharedConstants.MATERIALS_ATTRIBUTE)))
	local gold = player:GetAttribute(SharedConstants.GOLD_ATTRIBUTE)
	gold = if type(gold) == "number" then gold else 0
	local gear = decode(player:GetAttribute(SharedConstants.GEAR_ATTRIBUTE))
	for index, id in recipes do
		local recipe = BattleData.recipes[id]
		local piece = BattleData.gear[recipe.gear]
		local class = Classes.ofKey(Crafting.memberOf(id))
		local top = Constants.ROWS_Y + (index - 1) * Constants.ROW_HEIGHT
		UiKit.text(panel, piece.name, SIZE.TEXT_NAME, UiKit.STRONG, UiKit.TEXT, {
			Position = UDim2.fromOffset(PAD + 10, top),
			Size = UDim2.new(0.34, 0, 0, SIZE.TEXT_NAME + 4),
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		local wearer = if class then string.format(Constants.FOR_CLASS_FORMAT, class.name) else ""
		UiKit.text(panel, wearer, SIZE.TEXT_LABEL, UiKit.STRONG, UiKit.DIM, {
			Position = UDim2.fromOffset(PAD + 10, top + SIZE.TEXT_NAME + 6),
			Size = UDim2.new(0.34, 0, 0, SIZE.TEXT_LABEL + 4),
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		local costs = {}
		for _, item in Bag.list(recipe.materials) do
			local loot = BattleData.loot[item.item]
			local have = Bag.count(materials, item.item)
			local name = if loot then loot.name else item.item
			table.insert(costs, string.format(Constants.MATERIAL_COST_FORMAT, name, have, item.count))
		end
		table.insert(costs, string.format(Constants.GOLD_COST_FORMAT, gold, recipe.gold))
		local ok, reason = Crafting.canCraft(id, materials, gold, gear)
		UiKit.text(
			panel,
			table.concat(costs, Constants.COST_SEPARATOR),
			SIZE.TEXT_LABEL,
			UiKit.STRONG,
			if ok then UiKit.CREAM else UiKit.DIM,
			{
				Position = UDim2.new(0.36, 0, 0, top + 2),
				Size = UDim2.new(0.64, -PAD - Constants.MAKE_BUTTON_WIDTH - 20, 0, 2 * SIZE.TEXT_LABEL + 10),
				TextWrapped = true,
				TextYAlignment = Enum.TextYAlignment.Top,
			}
		)
		local made = reason == REASONS.ALREADY_MADE
		local make = UiKit.button(
			panel,
			if made then Constants.MADE_TEXT else Constants.MAKE_TEXT,
			UDim2.fromOffset(Constants.MAKE_BUTTON_WIDTH, SIZE.BUTTON_H),
			UDim2.new(1, -PAD - 8, 0, top + 2),
			Vector2.new(1, 0)
		)
		UiKit.setButtonText(make, if made then Constants.MADE_TEXT else Constants.MAKE_TEXT, ok)
		make.Activated:Connect(function()
			local net = ReplicatedStorage:FindFirstChild(SharedConstants.ADVENTURE_NET_FOLDER_NAME)
			local craft = net and net:FindFirstChild(SharedConstants.CRAFT_REMOTE_NAME) :: RemoteFunction?
			if not (craft and station) then
				return
			end
			local reply: AdventureTypes.CraftReply? = craft:InvokeServer(station, id)
			-- The new Materials, Gold and Gear may have redrawn the menu already; only a closed menu takes no note.
			if not gui then
				return
			end
			if type(reply) == "table" and reply.ok then
				note = string.format(Constants.MADE_NOTE_FORMAT, piece.name)
			else
				note = explain(if type(reply) == "table" then reply.reason else nil)
			end
			draw()
		end)
	end
	UiKit.text(panel, note, SIZE.TEXT_BODY, UiKit.BODY, UiKit.CREAM, {
		Position = UDim2.new(0, PAD + 10, 1, -66),
		Size = UDim2.new(1, -2 * PAD - 170, 0, 2 * SIZE.TEXT_BODY + 8),
		TextWrapped = true,
	})
	local done = UiKit.button(
		panel,
		Constants.CLOSE_TEXT,
		UDim2.fromOffset(120, SIZE.BUTTON_H),
		UDim2.new(1, -20, 1, -14),
		Vector2.new(1, 1)
	)
	done.Activated:Connect(ForgeMenu.close)
end

-- Opens the menu at the craft station `at`.
function ForgeMenu.open(at: BasePart?)
	ForgeMenu.close()
	if not at then
		return
	end
	station = at
	note = ""
	draw()
	local function redraw()
		if gui then
			draw()
		end
	end
	for _, name in SHOWN_ATTRIBUTES do
		table.insert(watching, player:GetAttributeChangedSignal(name):Connect(redraw))
	end
	table.insert(
		watching,
		player:GetAttributeChangedSignal(SharedConstants.IN_BATTLE_ATTRIBUTE):Connect(function()
			if player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE) then
				ForgeMenu.close()
			end
		end)
	)
	table.insert(
		watching,
		RunService.Heartbeat:Connect(function()
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if
				not at:IsDescendantOf(workspace)
				or not (root and root:IsA("BasePart"))
				or (root.Position - at.Position).Magnitude > Constants.REACH_STUDS
			then
				ForgeMenu.close()
			end
		end)
	)
end

return ForgeMenu
