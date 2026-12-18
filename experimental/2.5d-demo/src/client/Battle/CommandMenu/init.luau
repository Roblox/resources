-- The commands of the member who acts: Attack, Skills, Items, Defend and Flee, and a nested list for skills and items.
-- The player picks whom first and what second (a target step after the command, with its own Back and Next, reads as
-- two menus). The turn opens with no list: the stage in the wide view and the party's rows in full, one unit aimed at
-- in the target's brackets (TargetFocus; the foe aimed at last, else the first). A tap or a click on a unit or on a
-- party row aims at it and opens the list (with keys: left and right aim, confirm opens it), and a command acts on that
-- unit at once. While the list is open a tap on another unit aims there; a tap anywhere else, Back, or the back key at
-- the top list closes it, so the party's rows show again and another unit can be picked. The camera holds the wide view
-- throughout (BattleClient), so the units stay where they can be tapped. A command that cannot take the unit aimed at
-- is dim, and choosing it says whom to pick first; moving through the entries with keys moves the aim to a unit the
-- entry can take.
--
-- The list: the chosen row on a cream band with the white glove pointing at it from outside the frame (a classic JRPG
-- hand, bobbing), each skill's icon and its cooldown at the right ("Ready" or "2 turns"), a gold rule, and the chosen
-- entry's description, its lines balanced so no word stands alone on the last. It stands at the top right, in the party
-- panel's place, and the panel's rows step aside while it is open: beside the party it covered the nearest foes on a
-- small screen, which have to stay in reach of a tap while the commands are open. Keys come in through
-- CommandMenu.input.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage.GameShared
local BattleConstants = require(Shared.Battle.Constants)
local BattleData = require(Shared.Battle.BattleData)
local BattleTypes = require(Shared.Battle.Types)
local ClientConstants = require(script.Parent.Constants)
local UiKit = require(script.Parent.UiKit)
local UiKitConstants = require(script.Parent.UiKit.Constants)
local BattleActors = require(script.Parent.BattleActors)
local BattleInput = require(script.Parent.BattleInput)
local BattleInputTypes = require(script.Parent.BattleInput.Types)
local Messages = require(script.Parent.Messages)
local PartyPanel = require(script.Parent.PartyPanel)
local TargetFocus = require(script.Parent.TargetFocus)
local Constants = require(script.Constants)
local Types = require(script.Types)

export type Pick = Types.Pick

-- A row of a list: a command (`option`) or a nested list (`list`), with its words and its icon.
type Entry = {
	label: string,
	icon: string?,
	option: BattleTypes.Option?,
	list: { Entry }?,
}

-- A list that is open, and the row chosen in it.
type Level = { entries: { Entry }, index: number }

-- The menu of one turn: the lists open (the top list first), the unit aimed at, and what TextService measured of
-- each description (`tall` and `widths` by entry) and of each list's tallest (`heights`).
type MenuState = {
	stack: { Level },
	pick: Types.Pick,
	aim: string?,
	-- Whether the list is open; until a unit is picked, only the aim shows.
	listed: boolean,
	heights: { [{ Entry }]: number },
	widths: { [Entry]: number },
	tall: { [Entry]: number },
	drawn: boolean,
}

-- An art piece of the menu: its label, the transparency it rests at, and its image's name.
type Art = { label: ImageLabel, rest: number, name: string }

-- A row's click, as its button's Activated signal calls it, and what runs when the pointer comes over the row.
type RowClick = (input: InputObject, clickCount: number) -> ()
type RowHover = () -> ()

local HINT_CONTEXTS = ClientConstants.HINT_CONTEXTS
local MENU_ACTIONS = ClientConstants.MENU_ACTIONS
local INPUT_MODES = BattleConstants.INPUT_MODES
local SIDES = BattleConstants.SIDES
local SKILL_IDS = BattleConstants.SKILL_IDS
local SKILL_KINDS = BattleConstants.SKILL_KINDS
local TARGETS = BattleConstants.TARGETS
local IMAGES = UiKitConstants.IMAGES
local LABELS = Constants.LABELS

local SIZE = UiKit.SIZE
local PAD = SIZE.PAD
local WIDTH = SIZE.MENU_W
local ROW_HEIGHT = SIZE.ROW_COMMAND
-- Two lines with an ascender and a descender: the least a description's box holds.
local TWO_LINES = "Ag\nAg"
-- The acting member's key until the first menu opens.
local NO_ACTOR_KEY = "hero"

local CommandMenu = {}

local make = UiKit.make
local text = UiKit.text
local root: GuiObject? = nil
local panel: GuiObject? = nil
local glove: ImageLabel? = nil
local gloveY = 0
local menuState: MenuState? = nil
-- The unit each side was aimed at last ({ party = key, enemy = key }), for the turns to come.
local lastAim: { [BattleTypes.Side]: string } = {}
local pointerTap: RBXScriptConnection? = nil
local actorKey = NO_ACTOR_KEY
-- The party's keys, whose sprites the menu keeps clear of.
local partyKeys: { string } = {}

local function describe(entry: Entry): string
	local option = entry.option
	if entry.list then
		return if entry.label == LABELS.SKILLS then Constants.SKILLS_DESCRIPTION else Constants.ITEMS_DESCRIPTION
	elseif not option then
		return ""
	elseif option.item then
		local item = BattleData.items[option.item]
		local heal = item and item.effect and item.effect.heal
		local what = if heal
			then string.format(Constants.ITEM_HEAL_FORMAT, heal)
			else string.format(Constants.ITEM_NAME_FORMAT, option.name)
		return string.format(Constants.ITEM_LEFT_FORMAT, what, option.count or 0)
	end
	local skill = option.skill and BattleData.skills[option.skill]
	local line = skill and skill.text or option.name
	local why = option.reason and Constants.UNAVAILABLE[option.reason]
	if option.available == false and why then
		return string.format(Constants.UNAVAILABLE_FORMAT, line, why)
	end
	return line
end

-- What a row shows at its right, and whether it reads as ready (gold): a skill's cooldown ("Ready" or "2 turns") or an
-- item's count, a plain number ("x1" in Merriweather's old-style 1 read as "xl").
local function costOf(option: BattleTypes.Option?): (string, boolean)
	if option and option.kind == SKILL_KINDS.SKILL then
		local left = option.cooldown or 0
		if left > 0 then
			local plural = if left == 1 then "" else Constants.COOLDOWN_PLURAL
			return string.format(Constants.COOLDOWN_FORMAT, left, plural), false
		end
		return if option.available ~= false then Constants.READY else "", true
	elseif option and option.item then
		return tostring(option.count or 0), true
	end
	return "", false
end

local function iconOf(entry: Entry): string?
	if entry.icon then
		return entry.icon
	end
	local option = entry.option
	if option and option.item then
		return IMAGES.ICON_POTION
	elseif option and option.skill then
		local skill = BattleData.skills[option.skill]
		return Constants.SKILL_ICONS[skill and skill.type or ""] or IMAGES.ICON_SKILL
	end
	return nil
end

local function needsTarget(option: BattleTypes.Option): boolean
	return Constants.CHOOSES[option.target] == true and #option.targets > 0
end

-- Where `key` stands in `keys`, or nil for no key and for one that is not among them.
local function indexOf(keys: { string }, key: string?): number?
	return if key then table.find(keys, key) else nil
end

function CommandMenu.build(parent: GuiObject, state: BattleTypes.State?)
	root = parent
	partyKeys = {}
	lastAim = {}
	if not state then
		return
	end
	for _, key in state.order do
		if state.units[key].side == SIDES.PARTY then
			table.insert(partyKeys, key)
		end
	end
end

-- Measures each list's descriptions (the top list, Skills and Items) for its box's height, and each description's
-- balanced width: the narrowest at which it keeps its line count, so its last line is not a lone word. Then draws
-- again if the menu was drawn before the measure came in.
local function measure(state: MenuState)
	task.spawn(function()
		local width = Constants.DESCRIPTION_W - 4
		local two = UiKit.measure(TWO_LINES, SIZE.TEXT_BODY, UiKit.BODY, width)
		if not two then
			return
		end
		local lists = { state.stack[1].entries }
		for _, entry in state.stack[1].entries do
			if entry.list then
				table.insert(lists, entry.list)
			end
		end
		local waiting = 0
		for _, list in lists do
			for _, entry in list do
				waiting += 1
				task.spawn(function()
					local value = describe(entry)
					local full = UiKit.measure(value, SIZE.TEXT_BODY, UiKit.BODY, width)
					if full then
						state.tall[entry] = full.Y
						-- More than one line: the narrowest width that keeps the height.
						state.widths[entry] = UiKit.balanced(value, SIZE.TEXT_BODY, UiKit.BODY, width)
					end
					waiting -= 1
				end)
			end
		end
		while waiting > 0 do
			task.wait()
		end
		for _, list in lists do
			local tallest = two.Y
			for _, entry in list do
				tallest = math.max(tallest, state.tall[entry] or 0)
			end
			state.heights[list] = math.ceil(tallest) + Constants.DESCRIPTION_PAD
		end
		if menuState == state and state.drawn then
			CommandMenu.draw()
		end
	end)
end

-- Whether `key` is a party member's or a foe's.
local function side(key: string): BattleTypes.Side
	return if table.find(partyKeys, key) then SIDES.PARTY else SIDES.ENEMY
end

-- Aims at `key`: the unit the next command acts on stands in the target's brackets (TargetFocus, with no veil), and
-- its side remembers it for the turns to come.
local function setAim(key: string?)
	local state = menuState
	if not state then
		return
	end
	state.aim = key
	if key then
		lastAim[side(key)] = key
	end
	TargetFocus.show(key, actorKey, true)
end

-- Whether `entry` can be chosen now: a list with something in it, or a command that is available and, if it asks for
-- one unit, may take the unit aimed at.
local function usable(entry: Entry): boolean
	if entry.list then
		return #entry.list > 0
	end
	local option = entry.option
	if not option or option.available == false then
		return false
	end
	return not needsTarget(option) or (menuState ~= nil and indexOf(option.targets, menuState.aim) ~= nil)
end

-- The unit a command starts on when the aim is not one it may take: an ally skill on its user (BattleRules' own
-- choice when none is named), else the unit its side aimed at last, else its first.
local function aimFor(option: BattleTypes.Option): string
	local targets = option.targets
	if option.target == TARGETS.ALLY and table.find(targets, actorKey) then
		return actorKey
	end
	local kept = lastAim[side(targets[1])]
	return if kept and table.find(targets, kept) then kept else targets[1]
end

-- Every unit some available command may take, foes first (Attack's), in the commands' order.
local function aimables(state: MenuState): { string }
	local keys: { string } = {}
	local seen: { [string]: boolean } = {}
	local function take(entries: { Entry })
		for _, entry in entries do
			local option = entry.option
			if entry.list then
				take(entry.list)
			elseif option and option.available ~= false and needsTarget(option) then
				for _, key in option.targets do
					if not seen[key] then
						seen[key] = true
						table.insert(keys, key)
					end
				end
			end
		end
	end
	take(state.stack[1].entries)
	return keys
end

-- A key moved the choice: a command that cannot take the unit aimed at moves the aim to one it can (aimFor), so the
-- keys never rest on a dim row for want of a target. A pointer aims by itself (CommandMenu.tap) and is left alone.
local function settle()
	local state = menuState
	if not state then
		return
	end
	local level = state.stack[#state.stack]
	local entry = level.entries[level.index]
	local option = entry and entry.option
	if option and option.available ~= false and needsTarget(option) and not indexOf(option.targets, state.aim) then
		setAim(aimFor(option))
	end
end

-- `options` are BattleRules.options entries, each with its target kind and the keys it may take. `pick(intent)`
-- is called once with the chosen intent. `actor` is the member who acts.
function CommandMenu.open(options: { BattleTypes.Option }, pick: Types.Pick, actor: string)
	if not root then
		return
	end
	CommandMenu.close()
	actorKey = actor
	local skills: { Entry } = {}
	local items: { Entry } = {}
	local entries: { Entry } = {}
	for _, option in options do
		if option.kind == SKILL_KINDS.ATTACK then
			table.insert(entries, { label = LABELS.ATTACK, icon = IMAGES.ICON_SWORD, option = option })
		elseif option.kind == SKILL_KINDS.SKILL then
			table.insert(skills, { label = option.name, option = option })
		elseif option.kind == SKILL_KINDS.ITEM then
			table.insert(items, { label = option.name, option = option })
		end
	end
	table.insert(entries, { label = LABELS.SKILLS, icon = IMAGES.ICON_SKILL, list = skills })
	table.insert(entries, { label = LABELS.ITEMS, icon = IMAGES.ICON_POTION, list = items })
	for _, option in options do
		if option.kind == SKILL_KINDS.DEFEND then
			table.insert(entries, { label = LABELS.DEFEND, icon = IMAGES.ICON_DEFEND, option = option })
		elseif option.kind == SKILL_KINDS.FLEE then
			table.insert(entries, { label = LABELS.FLEE, icon = IMAGES.ICON_FLEE, option = option })
		end
	end
	local state: MenuState = {
		stack = { { entries = entries, index = 1 } },
		pick = pick,
		aim = nil,
		listed = false,
		heights = {},
		widths = {},
		tall = {},
		drawn = false,
	}
	menuState = state
	-- The turn opens aimed: at the foe aimed at last while it stands, else the first.
	local attack = entries[1] and entries[1].option
	if attack and attack.available ~= false and needsTarget(attack) then
		setAim(aimFor(attack))
	else
		setAim(aimables(state)[1])
	end
	-- With no unit to pick, the list is all there is.
	state.listed = #aimables(state) == 0
	measure(state)
	CommandMenu.draw()
	-- A press on the world or on a party row (not on the battle's buttons) aims there.
	pointerTap = UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		local kind = input.UserInputType
		if
			not processed
			and (kind == Enum.UserInputType.Touch or kind == Enum.UserInputType.MouseButton1)
			and BattleInput.mode == INPUT_MODES.MENU
		then
			CommandMenu.tap(Vector2.new(input.Position.X, input.Position.Y))
		end
	end)
end

-- The art pieces of the menu drawn last ({ label, rest, name }), for the fade-in once their images are in hand.
local drawnArt: { Art } = {}

-- One row of the menu at `y` in `menu`: its band and glove when chosen, its icon, its label and its cost; dim while it
-- cannot be chosen (usable).
local function drawRow(menu: GuiObject, entry: Entry, y: number, chosen: boolean, onClick: RowClick, onHover: RowHover)
	local option = entry.option
	local available = usable(entry)
	local row: TextButton = make("TextButton", {
		Parent = menu,
		Size = UDim2.new(1, -2 * PAD, 0, ROW_HEIGHT - 4),
		Position = UDim2.fromOffset(PAD, y),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
		ZIndex = UiKit.Z.ui,
	})
	if chosen then
		-- The band's right end fades only past the cost's column, so the cost's last letter stands on cream.
		local fade = (Constants.COST_INSET - 4) / (WIDTH - 2 * PAD)
		local band = UiKit.band(row, UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), fade)
		band.ZIndex = UiKit.Z.ui
		-- The glove points at the row from wholly outside the frame.
		local hand = UiKit.piece(menu, IMAGES.CURSOR_HAND, Constants.GLOVE_W, Constants.GLOVE_H)
		hand.Name = "Glove"
		hand.AnchorPoint = Vector2.new(1, 0.5)
		gloveY = y + (ROW_HEIGHT - 4) / 2
		hand.Position = UDim2.fromOffset(-Constants.GLOVE_GAP, gloveY)
		glove = hand
		table.insert(drawnArt, { label = hand, rest = 0, name = IMAGES.CURSOR_HAND })
	end
	-- The icon, a light glyph in an ink outline drawn at a whole step (UiKit.piece: 28 units at scale 1).
	local icon = iconOf(entry)
	local glyph = Constants.ICON_ART * UiKit.artUnits()
	if icon then
		local mark = UiKit.piece(row, icon, Constants.ICON_ART, Constants.ICON_ART)
		mark.Position = UDim2.new(0, Constants.ICON_X, 0.5, 0)
		mark.AnchorPoint = Vector2.new(0, 0.5)
		mark.ImageTransparency = if available then 0 else 0.45
		table.insert(drawnArt, { label = mark, rest = mark.ImageTransparency, name = icon })
	end
	local colour = if not available then UiKit.DIM elseif chosen then UiKit.INK else UiKit.TEXT
	local indent = if icon then Constants.ICON_X + math.max(SIZE.ICON_MENU, glyph) + Constants.ICON_GAP else 14
	local cost, ready = costOf(option)
	local costWidth = math.ceil(#cost * SIZE.TEXT_LABEL * Constants.COST_EM)
	local costRoom = if cost ~= "" then costWidth + Constants.COST_INSET + Constants.COST_GAP else 6
	text(row, entry.label, SIZE.TEXT_MENU, UiKit.BODY, colour, {
		Position = UDim2.fromOffset(indent, 0),
		Size = UDim2.new(1, -indent - costRoom, 1, 0),
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = UiKit.Z.ui,
	})
	if cost ~= "" then
		text(
			row,
			cost,
			SIZE.TEXT_LABEL,
			UiKit.STRONG,
			if chosen then UiKit.INK elseif ready then UiKit.GOLD else UiKit.DIM,
			{
				Position = UDim2.new(1, -Constants.COST_W - Constants.COST_INSET, 0, 0),
				Size = UDim2.new(0, Constants.COST_W, 1, 0),
				TextXAlignment = Enum.TextXAlignment.Right,
				ZIndex = UiKit.Z.ui,
			}
		)
	end
	row.Activated:Connect(onClick)
	-- A touch also enters the row: drawing the menu again under the finger would take the row away before its tap.
	row.MouseEnter:Connect(function()
		if not BattleInput.touch() then
			onHover()
		end
	end)
end

-- By touch, Back under the list's right end (there is no key to go back with): out of a nested list, or from the top
-- list back to the stage.
local function drawBack(menu: GuiObject)
	if not (BattleInput.touch() and menuState) then
		return
	end
	local button = UiKit.button(
		menu,
		LABELS.BACK,
		UDim2.fromOffset(Constants.BACK_W, Constants.BACK_H),
		UDim2.new(1, 0, 1, SIZE.GAP_ROW),
		Vector2.new(1, 0)
	)
	button.Name = "Back"
	button.Activated:Connect(function()
		CommandMenu.input(MENU_ACTIONS.BACK)
	end)
end

-- Shows the art just drawn in `menu` (drawnArt) at once when its images are in hand; else holds it unseen until they
-- are, or ART_WAIT_SECONDS pass, and fades it all in together.
local function revealArt(menu: GuiObject)
	local pieces = drawnArt
	local names = {}
	for _, piece in pieces do
		table.insert(names, piece.name)
	end
	if UiKit.arrived(names) then
		return
	end
	for _, piece in pieces do
		piece.label.ImageTransparency = Constants.ART_HIDDEN
	end
	task.spawn(function()
		local began = os.clock()
		while os.clock() - began < Constants.ART_WAIT_SECONDS and not UiKit.arrived(names) do
			RunService.RenderStepped:Wait()
		end
		if panel ~= menu then
			return
		end
		local fade = TweenInfo.new(Constants.ART_FADE_SECONDS)
		for _, piece in pieces do
			if piece.label.Parent then
				TweenService:Create(piece.label, fade, { ImageTransparency = piece.rest }):Play()
			end
		end
	end)
end

-- The chosen entry is confirmed, by a key (`byKey`) or by a tap or a click on it: a list opens; a command goes to
-- `pick` with the unit aimed at, if it asks for one. A command that cannot take that unit says whom to pick first.
local function confirm(byKey: boolean)
	local state = menuState
	if not state then
		return
	end
	local level = state.stack[#state.stack]
	local entry = level.entries[level.index]
	local option = entry.option
	if entry.list then
		if #entry.list > 0 then
			table.insert(state.stack, { entries = entry.list, index = 1 })
			if byKey then
				settle()
			end
		end
	elseif option and option.available ~= false then
		local intent: BattleTypes.Intent = if option.item
			then { skill = SKILL_IDS.ITEM, item = option.item }
			else { skill = option.skill }
		if needsTarget(option) then
			local aim = state.aim
			if not (aim and table.find(option.targets, aim)) then
				Messages.banner(Constants.ASK[option.target] or Constants.ASK_ANY, Constants.ASK_SECONDS)
				CommandMenu.draw()
				return
			end
			intent.targets = { aim }
			TargetFocus.confirm(aim)
		end
		local pick = state.pick
		CommandMenu.close()
		pick(intent)
		return
	end
	CommandMenu.draw()
end

-- The list beside the party: every row, the gold rule and the chosen entry's description.
local function drawList(frame: GuiObject, state: MenuState)
	local level = state.stack[#state.stack]
	local entries = level.entries
	local description = state.heights[entries] or Constants.DESCRIPTION_H
	local ruleY = PAD + #entries * ROW_HEIGHT + Constants.RULE_GAP / 2
	local descriptionY = ruleY + 1 + Constants.RULE_GAP
	local height = descriptionY + description + PAD
	local menu = UiKit.panel(frame, UDim2.fromOffset(WIDTH, height), UDim2.fromOffset(0, 0), Vector2.new(1, 0.5))
	-- A press on the list's own ground is the list's, and never aims at a unit behind it.
	menu.Active = true
	panel = menu
	for i, entry in entries do
		drawRow(menu, entry, PAD + (i - 1) * ROW_HEIGHT, i == level.index, function()
			level.index = i
			confirm(false)
		end, function()
			if level.index ~= i then
				level.index = i
				CommandMenu.draw()
			end
		end)
	end
	make("Frame", {
		Name = "Rule",
		Parent = menu,
		Position = UDim2.fromOffset(PAD + 4, ruleY),
		Size = UDim2.new(1, -2 * PAD - 8, 0, 1),
		BackgroundColor3 = UiKit.GOLD,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		ZIndex = UiKit.Z.ui,
	})
	local chosen: Entry? = entries[level.index]
	local chosenWidth = chosen and state.widths[chosen] or Constants.DESCRIPTION_W
	text(menu, if chosen then describe(chosen) else "", SIZE.TEXT_BODY, UiKit.BODY, UiKit.CREAM, {
		Position = UDim2.fromOffset(PAD + 4, descriptionY),
		Size = UDim2.fromOffset(chosenWidth, description - 6),
		TextWrapped = true,
		-- Never past the frame, should a measure come in short.
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextYAlignment = Enum.TextYAlignment.Top,
		ZIndex = UiKit.Z.ui,
	})
	drawBack(menu)
	revealArt(menu)
end

function CommandMenu.draw()
	if panel then
		panel:Destroy()
		panel = nil
	end
	glove = nil
	drawnArt = {}
	local frame = root
	local state = menuState
	if not (frame and state) then
		return
	end
	state.drawn = true
	PartyPanel.cover(state.listed)
	if not state.listed then
		Messages.hint(BattleInput.hint(HINT_CONTEXTS.PICK))
		return
	end
	drawList(frame, state)
	CommandMenu.place(workspace.CurrentCamera)
	Messages.hint(BattleInput.hint(HINT_CONTEXTS.MENU))
end

-- Closes the list back to the stage: its top list again when it next opens.
local function unlist(state: MenuState)
	state.listed = false
	state.stack = { state.stack[1] }
end

-- A menu key: up and down move through the entries, left and right through the units the chosen command may take (every
-- unit any command may take, on an entry that takes none), confirm chooses and back leaves a nested list.
function CommandMenu.input(action: BattleInputTypes.MenuAction)
	local state = menuState
	if not state then
		return
	end
	local level = state.stack[#state.stack]
	if not state.listed then
		-- No list yet: left and right aim, and confirm (or up or down) opens the list for the unit aimed at.
		if action == MENU_ACTIONS.LEFT or action == MENU_ACTIONS.RIGHT then
			local keys = aimables(state)
			if #keys > 0 then
				local step = if action == MENU_ACTIONS.RIGHT then 1 else -1
				local at = indexOf(keys, state.aim) or (if step > 0 then 0 else 1)
				setAim(keys[(at + step - 1) % #keys + 1])
			end
		elseif action ~= MENU_ACTIONS.BACK then
			state.listed = true
			settle()
		end
		CommandMenu.draw()
		return
	end
	if action == MENU_ACTIONS.CONFIRM then
		confirm(true)
		return
	elseif action == MENU_ACTIONS.UP then
		level.index = (level.index - 2) % #level.entries + 1
		settle()
	elseif action == MENU_ACTIONS.DOWN then
		level.index = level.index % #level.entries + 1
		settle()
	elseif action == MENU_ACTIONS.LEFT or action == MENU_ACTIONS.RIGHT then
		local option = level.entries[level.index].option
		local keys = if option
				and option.available ~= false
				and needsTarget(option)
			then option.targets
			else aimables(state)
		if #keys > 0 then
			local step = if action == MENU_ACTIONS.RIGHT then 1 else -1
			local at = indexOf(keys, state.aim) or (if step > 0 then 0 else 1)
			setAim(keys[(at + step - 1) % #keys + 1])
		end
	elseif action == MENU_ACTIONS.BACK then
		if #state.stack > 1 then
			table.remove(state.stack)
		else
			unlist(state)
		end
	end
	CommandMenu.draw()
end

-- A tap or a click at `position` (screen pixels, as an InputObject gives them) on the stage: on a unit some command
-- may take (the member whose party row holds it, else the nearest unit in reach), it aims there and opens the list;
-- anywhere else it closes the list, back to the stage and the party's rows.
function CommandMenu.tap(position: Vector2)
	local state = menuState
	local camera = workspace.CurrentCamera
	if not (state and camera) then
		return
	end
	local keys = aimables(state)
	local best = PartyPanel.keyAt(position)
	if best and not table.find(keys, best) then
		best = nil
	elseif not best then
		local least = UiKit.px(Constants.TAP_MIN)
		local nearest = math.huge
		for _, key in keys do
			local feet = BattleActors.feet(key)
			local anchor = BattleActors.anchor(key)
			if feet and anchor then
				local foot = camera:WorldToScreenPoint(feet)
				local head = camera:WorldToScreenPoint(anchor.Position + Vector3.new(0, Constants.HEAD_STUDS, 0))
				local away = (position - Vector2.new(foot.X, (foot.Y + head.Y) / 2)).Magnitude
				local reach = math.max((foot.Y - head.Y) * Constants.TAP_REACH, least)
				if foot.Z > 0 and away <= reach and away < nearest then
					best = key
					nearest = away
				end
			end
		end
	end
	if best then
		setAim(best)
		state.listed = true
	elseif #keys > 0 then
		unlist(state)
	end
	CommandMenu.draw()
end

-- `value` held between `low` and `high`; the middle when a screen is too small for both edges.
local function within(value: number, low: number, high: number): number
	return if low > high then (low + high) / 2 else math.clamp(value, low, high)
end

-- Stands the list at the frame's top right, where the party's rows stand (its top UiKit.top under the frame's, inside
-- the frame on a screen shorter than the list). The sums are in viewport pixels (the menu's AbsoluteSize is scaled
-- already; x is its right edge, y its middle), and the result goes in through UiKit.at. The glove bobs here, every
-- frame.
function CommandMenu.place(_camera: Camera)
	local menu = panel
	local frame = root
	if not (menu and frame) then
		return
	end
	if glove then
		local step = math.floor(os.clock() / (Constants.BOB_PERIOD_SECONDS / 2)) % 2
		glove.Position = UDim2.fromOffset(-Constants.GLOVE_GAP - step * Constants.BOB * UiKit.artUnits(), gloveY)
	end
	local size = menu.AbsoluteSize
	local origin, area = UiKit.area(frame)
	local px = UiKit.px
	-- At the middle of the frame's height, where the party's rows stand; by touch, with room for Back under it.
	local under = if BattleInput.touch() then Constants.BACK_H + SIZE.GAP_ROW else 0
	local y = within(
		origin.Y + area.Y / 2 - px(under) / 2,
		origin.Y + size.Y / 2 + px(Constants.DOCK_EDGE),
		origin.Y + area.Y - size.Y / 2 - px(Constants.DOCK_EDGE + under)
	)
	menu.Position = UiKit.at(frame, Vector2.new(origin.X + area.X - px(SIZE.MARGIN), y))
end

function CommandMenu.close()
	menuState = nil
	glove = nil
	PartyPanel.cover(false)
	if pointerTap then
		pointerTap:Disconnect()
		pointerTap = nil
	end
	if panel then
		panel:Destroy()
		panel = nil
	end
	TargetFocus.show(nil)
end

function CommandMenu.destroy()
	if pointerTap then
		pointerTap:Disconnect()
		pointerTap = nil
	end
	menuState = nil
	panel = nil
	root = nil
	glove = nil
	partyKeys = {}
end

return CommandMenu
