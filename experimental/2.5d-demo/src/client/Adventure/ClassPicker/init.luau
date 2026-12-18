-- The class picker: the four classes of Adventure/Classes as cards in the picker's
-- order, each with its member's portrait, its name and its role in a line. A class another player holds is greyed out
-- with that player's name in the foes' red, and the one this player holds is marked. The arrow keys or the gamepad's
-- pad move a gold focus (a 3-unit gold frame, a lifted fill, the other cards dimmed, and the glove pointing down at the
-- card from over it), Enter or the gamepad's A picks, Q or B closes; the pointer moves the focus too. It opens at first
-- spawn for a player with no class, and at the guild board (an Interactable of Kind guild) while the story lets classes
-- change (Quest.classOpen, until the players hold Rowan's tome). A pick goes through
-- ReplicatedStorage.AdventureNet.PickClass (src/server/Adventure/ClassServer.luau), which may refuse it; the cards
-- follow every player's Class as it changes.
local ContextActionService = game:GetService("ContextActionService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage.GameShared
local BattleData = require(Shared.Battle.BattleData)
local Classes = require(Shared.Adventure.Classes)
local Quest = require(Shared.Adventure.Quest)
local SharedConstants = require(Shared.Constants)
local UiKit = require(script.Parent.Parent.Battle.UiKit)
local Constants = require(script.Constants)

local ClassPicker = {}

type SetFocus = (index: number) -> ()
type Pick = () -> ()

-- A card as the focus draws it: its rim's thickness and transparency and its fill at rest, the veil that dims it,
-- whether this player may take its class, and what picks it.
type Card = {
	card: GuiObject,
	rim: UIStroke,
	rest: number,
	restClear: number,
	fill: Color3,
	veil: Frame,
	free: boolean,
	pick: Pick,
}

-- The picker in UiKit's units: its widest (the field panels'), the cards' row (under room for the glove, and a card's
-- height: the portrait, the name, two lines of the role and, when any card has one, the status), and the footer's band
-- under the row (the note or the keys, centred). The panel is as tall as what it holds.
local SIZE = UiKit.SIZE
local PAD = SIZE.PAD
local PORTRAIT = SIZE.PORTRAIT_CARD
local PANEL_W = SIZE.PANEL_FIELD_W
local NAME_Y = Constants.PORTRAIT_Y + PORTRAIT + 8
local ROLE_Y = NAME_Y + SIZE.TEXT_NAME + Constants.ROLE_GAP
local STATUS_Y = ROLE_Y + 2 * (SIZE.TEXT_BODY + 6) + 2
local FOOT = SIZE.PROMPT_KEY + 36
-- The binding that takes the picker's keys while it is open.
local KEYS = "ClassPickerKeys"

local player = Players.LocalPlayer
local gui: ScreenGui? = nil
local board: BasePart? = nil
local note = ""
local watching: { RBXScriptConnection } = {}
-- The focused card's index in Classes.list, and how the focus is drawn and moved (set by draw).
local focus = 0
local setFocus: SetFocus? = nil
local pickFocused: Pick? = nil

local function holder(id: string): Player?
	for _, other in Players:GetPlayers() do
		if other:GetAttribute(SharedConstants.CLASS_ATTRIBUTE) == id then
			return other
		end
	end
	return nil
end

local function classOpen(): boolean
	local ok, state =
		pcall(HttpService.JSONDecode, HttpService, workspace:GetAttribute(SharedConstants.QUEST_ATTRIBUTE) or "")
	return Quest.classOpen(if ok then state else nil)
end

function ClassPicker.close()
	ContextActionService:UnbindAction(KEYS)
	setFocus = nil
	pickFocused = nil
	for _, connection in watching do
		connection:Disconnect()
	end
	watching = {}
	if gui then
		gui:Destroy()
		gui = nil
	end
	board = nil
end

local function draw()
	if gui then
		gui:Destroy()
	end
	local screen = UiKit.screen("ClassPicker", Constants.DISPLAY_ORDER)
	screen.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui = screen
	local root = UiKit.scaled(screen)
	local mine = player:GetAttribute(SharedConstants.CLASS_ATTRIBUTE)
	local open = classOpen() or not Classes.known(mine)
	-- Whose each card is: yours, another player's name, or closed; a card's status line only when some card has one.
	local statuses: { string } = {}
	local anyStatus = false
	for index, class in Classes.list do
		local taker = holder(class.id)
		statuses[index] = if taker == player
			then Constants.YOURS_TEXT
			elseif taker then taker.DisplayName
			elseif open then ""
			else Constants.CLOSED_TEXT
		anyStatus = anyStatus or statuses[index] ~= ""
	end
	local cardH = if anyStatus then STATUS_Y + SIZE.TEXT_LABEL + 12 else STATUS_Y + 4
	-- The row stands under the title and the glove's room (GLOVE_ART_HEIGHT art pixels tall).
	local gloveTall = Constants.GLOVE_ART_HEIGHT * UiKit.artUnits()
	local rowY = Constants.TITLE_Y + SIZE.TEXT_TITLE + 8 + math.ceil(gloveTall) + Constants.GLOVE_CLEARANCE
	local panelH = rowY + cardH + FOOT
	local panel = UiKit.panel(root, UDim2.new(0.94, 0, 0, panelH), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	UiKit.make("UISizeConstraint", { Parent = panel, MaxSize = Vector2.new(PANEL_W, panelH) })
	UiKit.text(panel, Constants.TITLE_TEXT, SIZE.TEXT_TITLE, UiKit.STRONG, UiKit.GOLD, {
		Position = UDim2.fromOffset(0, Constants.TITLE_Y),
		Size = UDim2.new(1, 0, 0, SIZE.TEXT_TITLE + 4),
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = UiKit.Z.ui,
	})
	local row = UiKit.make("Frame", {
		Parent = panel,
		Position = UDim2.fromOffset(PAD + 8, rowY),
		Size = UDim2.new(1, -2 * (PAD + 8), 0, cardH),
		BackgroundTransparency = 1,
	}, {
		UiKit.make("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			Padding = UDim.new(0.02, 0),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	local cards: { Card } = {}
	for index, class in Classes.list do
		local taker = holder(class.id)
		local yours = taker == player
		local free = taker == nil and open
		local card = UiKit.make("TextButton", {
			Parent = row,
			LayoutOrder = index,
			Size = UDim2.fromScale(0.23, 1),
			BackgroundColor3 = if yours then UiKit.CREAM else UiKit.PANEL,
			BackgroundTransparency = if yours then 0.1 else 0.3,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
		})
		local rest = if yours then 2 else 1
		local rim = UiKit.make("UIStroke", {
			Parent = card,
			Color = UiKit.GOLD,
			Thickness = rest,
			Transparency = if free or yours then 0.2 else 0.7,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		})
		local portrait = UiKit.portrait(card, BattleData.units[class.unit].sprite, PORTRAIT)
		portrait.AnchorPoint = Vector2.new(0.5, 0)
		portrait.Position = UDim2.new(0.5, 0, 0, Constants.PORTRAIT_Y)
		UiKit.portraitTransparency(portrait, if taker and not yours then 0.6 else 0)
		UiKit.text(card, class.name, SIZE.TEXT_NAME, UiKit.STRONG, if yours then UiKit.INK else UiKit.TEXT, {
			Position = UDim2.fromOffset(4, NAME_Y),
			Size = UDim2.new(1, -8, 0, SIZE.TEXT_NAME + 4),
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextTransparency = if taker and not yours then 0.4 else 0,
		})
		local roleText = Constants.ROLE_TEXT_OF_CLASS[class.id] or ""
		local roleColour = if yours then Constants.ROLE_YOURS_COLOUR else Constants.ROLE_COLOUR
		local role = UiKit.text(card, roleText, SIZE.TEXT_BODY, UiKit.BODY, roleColour, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, ROLE_Y),
			Size = UDim2.new(1, -12, 0, 2 * (SIZE.TEXT_BODY + 6)),
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextTransparency = if taker and not yours then 0.4 else 0,
		})
		-- Two lines of a role wrap balanced ("Holds the / front line", not "Holds the front / line"), at the card's
		-- width, measured again whenever the layout changes it (a first pass can lay the card out narrow).
		local measured = 0
		local function balance()
			local across = card.AbsoluteSize.X / UiKit.scale - 12
			if across > 0 and card.Parent then
				measured += 1
				local this = measured
				local wrap = UiKit.balanced(roleText, SIZE.TEXT_BODY, UiKit.BODY, across)
				if this == measured then
					role.Size = UDim2.fromOffset(wrap, 2 * (SIZE.TEXT_BODY + 6))
				end
			end
		end
		card:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			task.spawn(balance)
		end)
		task.spawn(balance)
		-- Whose it is: yours in ink on the cream card, another player's name in the foes' red, or closed.
		local status = statuses[index]
		if anyStatus then
			UiKit.text(
				card,
				status,
				SIZE.TEXT_LABEL,
				UiKit.STRONG,
				if yours then UiKit.INK elseif taker then UiKit.FOE else UiKit.DIM,
				{
					Position = UDim2.fromOffset(4, STATUS_Y),
					Size = UDim2.new(1, -8, 0, SIZE.TEXT_LABEL + 4),
					TextXAlignment = Enum.TextXAlignment.Center,
					TextTruncate = Enum.TextTruncate.AtEnd,
				}
			)
		end
		-- The veil that dims the card while another has the focus.
		local veil = UiKit.make("Frame", {
			Name = "Veil",
			Parent = card,
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = Constants.UNFOCUSED_VEIL_TRANSPARENCY,
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 3,
		})
		local function pick()
			if yours or taker then
				return
			end
			local net = ReplicatedStorage:FindFirstChild(SharedConstants.ADVENTURE_NET_FOLDER_NAME)
			local remote = net and net:FindFirstChild(SharedConstants.PICK_CLASS_REMOTE_NAME) :: RemoteFunction?
			if not remote then
				return
			end
			local ok, reason = remote:InvokeServer(class.id, board)
			-- The new Class may have redrawn the picker already; only a closed picker takes no answer.
			if not gui then
				return
			elseif ok then
				ClassPicker.close()
			else
				note = Constants.REFUSAL_TEXT_OF_REASON[reason] or tostring(reason)
				draw()
			end
		end
		card.Activated:Connect(pick)
		card.MouseEnter:Connect(function()
			if setFocus then
				setFocus(index)
			end
		end)
		cards[index] = {
			card = card,
			rim = rim,
			rest = rest,
			restClear = rim.Transparency,
			fill = card.BackgroundColor3,
			veil = veil,
			free = free,
			pick = pick,
		}
	end
	-- The focus: a gold frame round the card, its fill lifted, the others dimmed, and the glove over it pointing down,
	-- its fingertip over the card's middle and GLOVE_CLEARANCE over the card's top rule.
	local glove = UiKit.piece(panel, Constants.GLOVE_IMAGE, Constants.GLOVE_ART_WIDTH, Constants.GLOVE_ART_HEIGHT)
	glove.AnchorPoint = Vector2.new(Constants.GLOVE_TIP_X / Constants.GLOVE_ART_WIDTH, 1)
	glove.ZIndex = UiKit.Z.ui + 1
	local function place(index: number)
		local entry = cards[index]
		if not entry then
			glove.Visible = false
			return
		end
		-- The card's middle in the panel's units: from the layout's own place for it (the row's width is a share).
		local card = entry.card
		local inPanel = (card.AbsolutePosition.X + card.AbsoluteSize.X / 2 - panel.AbsolutePosition.X) / UiKit.scale
		glove.Visible = card.AbsoluteSize.X > 0
		glove.Position = UDim2.fromOffset(inPanel, rowY - Constants.GLOVE_CLEARANCE)
	end
	setFocus = function(index: number)
		focus = index
		for i, entry in cards do
			local focused = i == index
			entry.rim.Thickness = if focused then Constants.FOCUS_RIM_THICKNESS else entry.rest
			entry.rim.Transparency = if focused then 0 else entry.restClear
			entry.card.BackgroundColor3 = if focused and entry.fill == UiKit.PANEL
				then Constants.FOCUS_FILL_COLOUR
				else entry.fill
			entry.veil.Visible = not focused
		end
		place(index)
	end
	pickFocused = function()
		local entry = cards[focus]
		if entry then
			entry.pick()
		end
	end
	row:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		place(focus)
	end)
	-- The focus starts on this player's class, else on the first free one.
	if not cards[focus] then
		focus = 1
		for i, class in Classes.list do
			if holder(class.id) == player then
				focus = i
			end
		end
		if holder(Classes.list[focus].id) ~= player then
			for i = #cards, 1, -1 do
				if cards[i].free then
					focus = i
				end
			end
		end
	end
	task.defer(function()
		if setFocus and gui == screen then
			setFocus(focus)
		end
	end)
	-- The footer, centred: the note when there is one, else the keys. Close stands at the title's right, clear of both.
	if note ~= "" then
		UiKit.text(panel, note, SIZE.TEXT_BODY, UiKit.BODY, UiKit.CREAM, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 1, -FOOT / 2),
			Size = UDim2.new(1, -2 * (PAD + 14), 0, 2 * SIZE.TEXT_BODY + 8),
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = UiKit.Z.ui,
		})
	elseif UserInputService.KeyboardEnabled then
		local keys = UiKit.keyRow(
			panel,
			UiKit.parseKeys(Constants.KEYS_TEXT),
			UDim2.new(0.5, 0, 1, -FOOT / 2),
			Vector2.new(0.5, 0.5)
		)
		keys.BackgroundTransparency = 1
	end
	local done = UiKit.button(
		panel,
		Constants.CLOSE_TEXT,
		UDim2.fromOffset(Constants.CLOSE_BUTTON_WIDTH, SIZE.BUTTON_H),
		UDim2.new(1, -PAD - 12, 0, Constants.TITLE_Y + (SIZE.TEXT_TITLE + 4) / 2),
		Vector2.new(1, 0.5)
	)
	done.Activated:Connect(ClassPicker.close)
end

-- Opens the picker; `from` is the guild board it was opened at (nil at first spawn), and walking away from it
-- closes the picker.
function ClassPicker.open(from: BasePart?)
	ClassPicker.close()
	board = from
	note = ""
	focus = 0
	draw()
	-- The keys move the focus and pick, while the picker is open.
	ContextActionService:BindActionAtPriority(
		KEYS,
		function(_, state: Enum.UserInputState, input: InputObject)
			if state ~= Enum.UserInputState.Begin then
				return Enum.ContextActionResult.Sink
			end
			local code = input.KeyCode
			if code == Enum.KeyCode.Left or code == Enum.KeyCode.DPadLeft then
				if setFocus then
					setFocus((focus - 2) % #Classes.list + 1)
				end
			elseif code == Enum.KeyCode.Right or code == Enum.KeyCode.DPadRight then
				if setFocus then
					setFocus(focus % #Classes.list + 1)
				end
			elseif code == Enum.KeyCode.Q or code == Enum.KeyCode.ButtonB then
				ClassPicker.close()
			elseif pickFocused then
				pickFocused()
			end
			return Enum.ContextActionResult.Sink
		end,
		false,
		Enum.ContextActionPriority.High.Value,
		Enum.KeyCode.Left,
		Enum.KeyCode.Right,
		Enum.KeyCode.DPadLeft,
		Enum.KeyCode.DPadRight,
		Enum.KeyCode.Return,
		Enum.KeyCode.KeypadEnter,
		Enum.KeyCode.ButtonA,
		Enum.KeyCode.Q,
		Enum.KeyCode.ButtonB
	)
	-- Opened for a player with no class: it closes once the player has one, however it was picked.
	local first = not Classes.known(player:GetAttribute(SharedConstants.CLASS_ATTRIBUTE))
	local function redraw()
		if first and Classes.known(player:GetAttribute(SharedConstants.CLASS_ATTRIBUTE)) then
			ClassPicker.close()
		elseif gui then
			draw()
		end
	end
	local function follow(other: Player)
		table.insert(watching, other:GetAttributeChangedSignal(SharedConstants.CLASS_ATTRIBUTE):Connect(redraw))
	end
	for _, other in Players:GetPlayers() do
		follow(other)
	end
	table.insert(
		watching,
		Players.PlayerAdded:Connect(function(other)
			follow(other)
			redraw()
		end)
	)
	table.insert(watching, Players.PlayerRemoving:Connect(redraw))
	table.insert(watching, workspace:GetAttributeChangedSignal(SharedConstants.QUEST_ATTRIBUTE):Connect(redraw))
	table.insert(
		watching,
		player:GetAttributeChangedSignal(SharedConstants.IN_BATTLE_ATTRIBUTE):Connect(function()
			if player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE) then
				ClassPicker.close()
			end
		end)
	)
	if from then
		table.insert(
			watching,
			RunService.Heartbeat:Connect(function()
				local character = player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart")
				if
					not from:IsDescendantOf(workspace)
					or not (root and root:IsA("BasePart"))
					or (root.Position - from.Position).Magnitude > Constants.REACH_STUDS
				then
					ClassPicker.close()
				end
			end)
		)
	end
end

-- At first spawn a player with no class picks one.
function ClassPicker.start()
	task.spawn(function()
		if not player.Character then
			player.CharacterAdded:Wait()
		end
		task.wait(Constants.FIRST_SPAWN_WAIT_SECONDS)
		if not Classes.known(player:GetAttribute(SharedConstants.CLASS_ATTRIBUTE)) and not gui then
			ClassPicker.open(nil)
		end
	end)
end

return ClassPicker
