-- The dialogue box that townsfolk, signs and the story's things share. src/server/Interactions sends each
-- dialogue: the speaker, its pages, and maybe a question or a panel to open. It shows one
-- page at a time: E, Enter, the gamepad's A or a click on the box turns it (a page longer than the box scrolls first),
-- Q or the gamepad's B closes the box. A question is the last page, answered with Yes or No by the buttons only, since
-- the lectern's yes changes the world for everyone; the yes goes back to the server. After its last page a part may
-- open the forge's menu (Adventure/ForgeMenu) or the class picker (Adventure/ClassPicker). Walking away or entering
-- battle closes it; reading never anchors the character or changes battle input.
--
-- The look: the gilded panel; the speaker's portrait in its own gilded frame on the box's
-- bottom-left corner, rising over its top, with the speaker's name on a plate on the frame's top edge; two or three
-- lines of TEXT_MENU right of it (the box is as tall as the page, so a short page leaves no empty band), the page
-- counter in gold under them and a bobbing gold mark at the reading's bottom right that says a key turns the page. On
-- a touch screen, which has no key, Next and Close buttons stand on the frame's bottom edge instead. When a person
-- speaks, the player's own portrait stands on the bottom-right corner under the player's name, facing the speaker, as
-- the conversation's other side: dimmed under a veil while the speaker talks, lit on a question, when the speaker's
-- dims instead and Yes and No stand between them (the box is wider by the player's frame, so the reading keeps its
-- width). A thing that speaks (a sign, a chest, the lectern) shows its emblem alone, and the player only on its
-- question. While the box is open the field's prompts are off, so the key that turns a page never talks to the speaker
-- again; they come back a moment after it closes.
--
-- Who the portrait shows: a story speaker's own bust (UiKit.speakerBust: the part's Npc, or the speaker whose
-- QuestText.json name the dialogue bears, so the forge speaks as Garrick), whatever field sprite stands in for it; else
-- the SpriteCharacter of the Model that holds the part (a townsperson's root), else that of a townsperson who speaks
-- under the dialogue's title, as UiKit.setBust draws it; but never the player's character or a class's, which no
-- townsperson wears in the dialogue. A part that no person speaks for (a sign, a chest, the goblins' cache, a sparkle,
-- the lectern) shows its Kind's emblem (UiKit.setEmblem); a talk part that reads (its verb Read) shows the sign's. The
-- player shows as the class played: the class's own bust (its actor id), else its battle portrait (the face of the
-- party rows and the class picker), else Sprites.player.
local CollectionService = game:GetService("CollectionService")
local ContentProvider = game:GetService("ContentProvider")
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage.GameShared
local AdventureConstants = require(Shared.Adventure.Constants)
local AdventureTypes = require(Shared.Adventure.Types)
local BattleData = require(Shared.Battle.BattleData)
local Classes = require(Shared.Adventure.Classes)
local Interactable = require(Shared.Adventure.Interactable)
local Quest = require(Shared.Adventure.Quest)
local SharedConstants = require(Shared.Constants)
local SharedTypes = require(Shared.Types)
local Sprites = require(Shared.Sprites) :: SharedTypes.Sprites
local UiKit = require(script.Parent.Battle.UiKit)
local ClassPicker = require(script.Parent.Adventure.ClassPicker)
local ForgeMenu = require(script.Parent.Adventure.ForgeMenu)
local Constants = require(script.Constants)

local ACTIONS = AdventureConstants.ACTIONS
local DIALOGUE_PANELS = AdventureConstants.DIALOGUE_PANELS
local INTERACTABLE_KINDS = AdventureConstants.INTERACTABLE_KINDS

-- Called each time a dialogue closes (Interactions.onClosed).
type ClosedListener = () -> ()

-- Opens a panel at the part whose dialogue named it.
type OpenPanel = (from: BasePart?) -> ()

-- The dialogue on screen: what the server sent, the part that speaks it and the page shown.
type Reading = {
	title: string,
	pages: { string },
	confirm: string?,
	open: string?,
	source: BasePart,
	index: number,
}

local Interactions = {}
local started = false

-- The panels a dialogue may open after its last page.
local PANELS: { [string]: OpenPanel } = {
	[DIALOGUE_PANELS.FORGE] = ForgeMenu.open,
	[DIALOGUE_PANELS.CLASSES] = ClassPicker.open,
}

-- The box in UiKit's units: BOX_H tall at its most lines and at most BOX_W across.
local SIZE = UiKit.SIZE
local BOX_W = SIZE.BOX_DIALOGUE_W
local BOX_H = SIZE.BOX_DIALOGUE_H
-- The page's words (UiKit.BODY at TEXT); its lines stand PITCH apart.
local TEXT = SIZE.TEXT_MENU
local PITCH = TEXT * Constants.LINE_HEIGHT
-- The name plate's height.
local TAB_H = SIZE.TEXT_TITLE + Constants.NAME_PLATE_PADDING
-- The portraits (UiKit.framedPortrait): the art's window and the frame round it; the reading starts READ_LEFT in from
-- the box's left edge (and ends READ_LEFT in from its right beside the player's portrait).
local PORTRAIT = SIZE.PORTRAIT_DIALOGUE
local FRAME = PORTRAIT + 2 * SIZE.PAD
local READ_LEFT = FRAME + Constants.PORTRAIT_GAP

-- The action that the keys of an open box are bound under.
local KEYS_ACTION_NAME = "CloseDialogue"
-- What TextService measures to find a space's width: the first less the second.
local SPACED_SAMPLE = "a a"
local JOINED_SAMPLE = "aa"
local WORD_SEPARATOR = " "
local LINE_BREAK = "\n"

-- The dialogue on screen, or nil; and who to tell when it closes.
local reading: Reading? = nil
local closedListeners: { ClosedListener } = {}

-- True while a dialogue is open.
function Interactions.reading(): boolean
	return reading ~= nil
end

-- Calls `listener` each time a dialogue closes (the quest tracker holds a new goal until then).
function Interactions.onClosed(listener: ClosedListener)
	table.insert(closedListeners, listener)
end

-- The widths in units of the first and the last line of `page` wrapped at `width` units, laid out as a label wraps
-- (each line takes words while they fit), from TextService's measure of each word and of a space; nil when it cannot
-- measure or the page holds a break of its own. It yields while TextService measures.
local function lineWidths(page: string, width: number): (number?, number?)
	if string.find(page, LINE_BREAK) then
		return nil, nil
	end
	local wide = 100000
	local spaced = UiKit.measure(SPACED_SAMPLE, TEXT, UiKit.BODY, wide)
	local joined = UiKit.measure(JOINED_SAMPLE, TEXT, UiKit.BODY, wide)
	if not (spaced and joined) then
		return nil, nil
	end
	local space = spaced.X - joined.X
	local words = string.split(page, WORD_SEPARATOR)
	local widths: { number } = {}
	local waiting = #words
	local failed = false
	for i, word in words do
		task.spawn(function()
			local bounds = if word == "" then Vector2.zero else UiKit.measure(word, TEXT, UiKit.BODY, wide)
			if bounds then
				widths[i] = bounds.X
			else
				failed = true
			end
			waiting -= 1
		end)
	end
	while waiting > 0 do
		task.wait()
	end
	if failed then
		return nil, nil
	end
	local first: number? = nil
	local line: number? = nil
	for i = 1, #words do
		local w = widths[i]
		if line == nil then
			line = w
		elseif line + space + w <= width then
			line += space + w
		else
			first = first or line
			line = w
		end
	end
	return first or line, line
end

-- A dialogue from the server as { title, pages, confirm?, open? }, or nil when it is not one.
local function read(dialogue: unknown): AdventureTypes.Dialogue?
	if typeof(dialogue) ~= "table" then
		return nil
	end
	local fields = dialogue :: AdventureTypes.Fields
	local title = fields.title
	local sent = fields.pages
	if typeof(title) ~= "string" or typeof(sent) ~= "table" then
		return nil
	end
	local pages: { string } = {}
	for _, page in sent :: { unknown } do
		if typeof(page) == "string" and page ~= "" then
			table.insert(pages, page)
		end
	end
	local question = fields.confirm
	local confirm = if typeof(question) == "string" and question ~= "" then question else nil
	if confirm then
		table.insert(pages, confirm)
	end
	local panel = fields.open
	return {
		title = title,
		pages = pages,
		confirm = confirm,
		open = if typeof(panel) == "string" and PANELS[panel] then panel else nil,
	}
end

-- A touch screen with no keyboard: the page turns by its buttons.
local function touchOnly(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

-- The sprite character of the Model that holds `part` (a townsperson's root), or nil.
local function characterOf(part: Instance): string?
	local model = part:FindFirstAncestorWhichIsA("Model")
	while model do
		local character = model:GetAttribute(SharedConstants.SPRITE_CHARACTER_ATTRIBUTE)
		if typeof(character) == "string" and character ~= "" then
			return character
		end
		model = model:FindFirstAncestorWhichIsA("Model")
	end
	return nil
end

-- The name a part speaks under, as the server titles its dialogue: its Npc's speaker (QuestText.json), else its Title.
local function nameOf(part: Instance): string?
	local spec = Interactable.read(part:GetAttributes())
	return (spec.npc and Quest.speaker(spec.npc)) or spec.title
end

-- True for the player's own character and the classes' (their actors and battle sheets), which no townsperson shows
-- in the dialogue.
local function playersOwn(character: string): boolean
	if character == Sprites.player or string.find(character, Constants.BATTLE_CHARACTER_PATTERN) then
		return true
	end
	for _, class in Classes.list do
		if character == class.actor then
			return true
		end
	end
	return false
end

-- The bust of the person who speaks `title` from `source`, or nil when no person speaks (module comment). A story
-- speaker speaks only under its own QuestText.json name: the anvil (Npc forge) titled "Anvil" is the thing itself and
-- shows its emblem; titled "Garrick the Smith", Garrick speaks for it.
local function speakerOf(source: BasePart, title: string): string?
	local npc = Interactable.read(source:GetAttributes()).npc
	local own = if npc and Quest.speaker(npc) == title then UiKit.speakerBust(npc) else nil
	if own then
		return own
	end
	for _, other in UiKit.speakersWithBusts() do
		if Quest.speaker(other) == title then
			return UiKit.speakerBust(other)
		end
	end
	local character = characterOf(source)
	if not character then
		for _, part in CollectionService:GetTagged(SharedConstants.INTERACTABLE_TAG) do
			if part ~= source and part:IsDescendantOf(workspace) and nameOf(part) == title then
				character = characterOf(part)
				if character then
					break
				end
			end
		end
	end
	return if character and not playersOwn(character) then character else nil
end

-- Shows who speaks `title` from `source` in a portrait's `face` (module comment): a person's bust, else the emblem of
-- the part's Kind. Gives true when a person shows.
local function showSpeaker(face: ImageLabel, source: BasePart, title: string): boolean
	local character = speakerOf(source, title)
	if character and UiKit.setBust(face, character, PORTRAIT) then
		return true
	end
	local spec = Interactable.read(source:GetAttributes())
	local kind = if spec.kind == INTERACTABLE_KINDS.TALK and spec.action == ACTIONS.READ
		then INTERACTABLE_KINDS.SIGN
		else spec.kind
	if not UiKit.setEmblem(face, UiKit.emblemOf(kind) or Constants.FALLBACK_EMBLEM, PORTRAIT) then
		UiKit.setEmblem(face, Constants.FALLBACK_EMBLEM, PORTRAIT)
	end
	return false
end

-- Shows the local player as the class it plays in a portrait's `face` (module comment).
local function showPlayer(face: ImageLabel, player: Player)
	local class = Classes.get(player:GetAttribute(SharedConstants.CLASS_ATTRIBUTE))
	local candidates: { string } = {}
	if class then
		table.insert(candidates, class.actor)
		local unit = BattleData.units[class.unit]
		local sprite = unit and unit.sprite
		if type(sprite) == "string" then
			local battle = sprite .. SharedConstants.BATTLE_CHARACTER_SUFFIX
			table.insert(candidates, if Sprites.characters[battle] then battle else sprite)
		end
	end
	if type(Sprites.player) == "string" then
		table.insert(candidates, Sprites.player)
	end
	for _, character in candidates do
		if UiKit.setBust(face, character, PORTRAIT, true) then
			return
		end
	end
	UiKit.setEmblem(face, Constants.FALLBACK_EMBLEM, PORTRAIT)
end

function Interactions.start()
	if started then
		return
	end
	started = true
	local player = Players.LocalPlayer
	local gui = UiKit.screen("Dialogue", Constants.DISPLAY_ORDER)
	gui.IgnoreGuiInset = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.Enabled = false
	local layer = UiKit.scaled(gui)
	local panel = UiKit.panel(
		layer,
		UDim2.fromOffset(BOX_W, BOX_H),
		UDim2.new(0.5, 0, 1, -Constants.BOX_BOTTOM),
		Vector2.new(0.5, 1)
	)
	panel.Name = "Conversation"
	panel.BackgroundColor3 = UiKit.PANEL
	panel.BackgroundTransparency = 0.08
	-- A click anywhere on the box turns the page; the reading lets clicks through to it.
	local turn = UiKit.make("TextButton", {
		Name = "Turn",
		Parent = panel,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		ZIndex = UiKit.Z.ui - 1,
	})
	-- The speaker's portrait on the box's bottom-left corner, and the player's on its bottom-right corner (when a
	-- person speaks, or on a question), each with its name plate on its frame's top edge; a veil dims the side that
	-- listens.
	local speaker, speakerFace = UiKit.framedPortrait(panel, PORTRAIT)
	speaker.Name = "Speaker"
	speaker.AnchorPoint = Vector2.new(0, 1)
	speaker.Position = UDim2.fromScale(0, 1)
	local veil = UiKit.make("Frame", {
		Name = "Veil",
		Parent = speaker,
		Position = UDim2.fromOffset(SIZE.PAD, SIZE.PAD),
		Size = UDim2.fromOffset(PORTRAIT, PORTRAIT),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = UiKit.Z.ui,
	})
	local mine, mineFace = UiKit.framedPortrait(panel, PORTRAIT)
	mine.Name = "Player"
	mine.AnchorPoint = Vector2.new(1, 1)
	mine.Position = UDim2.fromScale(1, 1)
	mine.Visible = false
	local mineVeil = veil:Clone()
	mineVeil.Parent = mine
	local function namePlate(frame: GuiObject, name: string): (ImageLabel, TextLabel)
		local plate = UiKit.plate(frame, UDim2.fromOffset(200, TAB_H), UDim2.fromOffset(0, 0), Vector2.new(0, 0.5))
		plate.Name = name
		local label = UiKit.text(plate, "", SIZE.TEXT_TITLE, UiKit.STRONG, UiKit.GOLD, {
			Name = "Name",
			Size = UDim2.fromScale(1, 1),
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = UiKit.Z.ui,
		})
		return plate, label
	end
	local tab, title = namePlate(speaker, "SpeakerTab")
	local mineTab, mineName = namePlate(mine, "PlayerTab")
	-- The reading's window in units: two or three lines of TEXT_MENU between the box's top and the foot's row
	-- (`shown`), right of the speaker's portrait (and left of the player's while it shows: `facing`). A clipping frame,
	-- and the page moves up inside it a line at a time: a ScrollingFrame under the UIScale wraps its text at its width
	-- in units read as pixels, so each line runs past the window's right edge. `twoSided`: a person speaks, so the
	-- player's portrait shows on every page and the box is wider by its frame.
	local shown = Constants.MOST_LINES
	local asking = false
	local facing = false
	local twoSided = false
	local window = BOX_H - Constants.READING_TOP - Constants.FOOT_HEIGHT
	local function rightRoom(): number
		return if facing then READ_LEFT else Constants.BOX_MARGIN
	end
	local view = UiKit.make("Frame", {
		Name = "Reading",
		Parent = panel,
		Position = UDim2.fromOffset(READ_LEFT, Constants.READING_TOP),
		Size = UDim2.new(1, -READ_LEFT - Constants.BOX_MARGIN, 0, window),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = UiKit.Z.ui,
	})
	-- How far the page has moved up in the window, in units.
	local scrolled = 0
	local body = UiKit.text(view, "", TEXT, UiKit.BODY, UiKit.TEXT, {
		Name = "Message",
		Size = UDim2.new(1, -Constants.PAGE_RIGHT_ROOM, 0, window),
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		LineHeight = Constants.LINE_HEIGHT,
		ZIndex = UiKit.Z.ui,
	})
	local counter = UiKit.text(panel, "", SIZE.TEXT_LABEL, UiKit.STRONG, UiKit.GOLD, {
		Name = "Page",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, READ_LEFT, 1, -10),
		Size = UDim2.fromOffset(120, SIZE.TEXT_LABEL + 4),
		ZIndex = UiKit.Z.ui,
	})
	-- The advance mark: a gold diamond in an ink rim that bobs while the page waits for its key.
	local mark = UiKit.make("Frame", {
		Name = "Advance",
		Parent = panel,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(1, -Constants.BOX_MARGIN - Constants.MARK_SIZE / 2, 1, -Constants.FOOT_HEIGHT / 2),
		Size = UDim2.fromOffset(Constants.MARK_SIZE, Constants.MARK_SIZE),
		Rotation = 45,
		BackgroundColor3 = UiKit.GOLD,
		BorderSizePixel = 0,
		ZIndex = UiKit.Z.ui,
	}, {
		UiKit.make("UIStroke", { Color = UiKit.INK, Thickness = 2 }),
		UiKit.make("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new(Color3.fromRGB(255, 240, 200), Color3.fromRGB(196, 150, 70)),
		}),
	})
	-- The buttons stand on the frame's bottom edge at its right: Yes and No for a question (left of the player's
	-- portrait), and Next or Close on a touch screen.
	local buttonSize = UDim2.fromOffset(Constants.BUTTON_WIDTH, SIZE.BUTTON_H)
	local button = UiKit.button(
		panel,
		Constants.CLOSE_TEXT,
		buttonSize,
		UDim2.new(1, -Constants.BOX_MARGIN, 1, 0),
		Vector2.new(1, 0.5)
	)
	button.Name = "Close"
	local yes = UiKit.button(
		panel,
		Constants.YES_TEXT,
		buttonSize,
		UDim2.new(1, -Constants.BOX_MARGIN - Constants.BUTTON_WIDTH - 16, 1, 0),
		Vector2.new(1, 0.5)
	)
	yes.Name = "Yes"
	yes.Visible = false
	local function placeButtons()
		local right = rightRoom()
		button.Position = UDim2.new(1, -right, 1, 0)
		yes.Position = UDim2.new(1, -right - Constants.BUTTON_WIDTH - 16, 1, 0)
	end

	-- The box's width in units: BOX_SCREEN_SHARE of the screen, at most BOX_W, and the player's frame more when a
	-- person speaks (the window's width while the box is not laid out).
	local function boxWidth(): number
		local camera = workspace.CurrentCamera
		local across = if layer.AbsoluteSize.X > 0
			then layer.AbsoluteSize.X
			elseif camera then camera.ViewportSize.X
			else 0
		local most = if twoSided then BOX_W + READ_LEFT - Constants.BOX_MARGIN else BOX_W
		return math.min(most, Constants.BOX_SCREEN_SHARE * across / UiKit.scale)
	end
	-- The reading's width in units: the box's, less the speaker's portrait and the room at the right.
	local function readingWidth(): number
		return boxWidth() - READ_LEFT - rightRoom()
	end
	-- The box's height and its window's for `lines` lines (LEAST_LINES to MOST_LINES): the box keeps its foot, its top
	-- comes down.
	local function boxHeight(): number
		return BOX_H - (Constants.MOST_LINES - shown) * PITCH
	end
	local function setLines(lines: number)
		shown = math.clamp(lines, Constants.LEAST_LINES, Constants.MOST_LINES)
		window = boxHeight() - Constants.READING_TOP - Constants.FOOT_HEIGHT
		panel.Size = UDim2.fromOffset(panel.Size.X.Offset, boxHeight())
		view.Size = UDim2.new(1, -READ_LEFT - rightRoom(), 0, window)
	end
	-- Sizes the page to its text, as TextService measures it at the page's width in units, so the page reaches its last
	-- line at any scale, and the window to the page's lines; the page wraps at the narrowest width that keeps its line
	-- count, so no word stands alone on its last line (UiKit.balanced), and WRAP_LEAST_SHARE of the window at least.
	-- Until the measure is in, a guess from the page's length, at the window's whole width.
	local function fit()
		local page = body.Text
		local width = readingWidth() - Constants.PAGE_RIGHT_ROOM
		task.spawn(function()
			local bounds = UiKit.measure(page, TEXT, UiKit.BODY, width - 2)
			if not bounds or body.Text ~= page then
				return
			end
			-- TextService measures lines a TextSize apart; LineHeight spaces every line after the first.
			local lines = math.max(1, math.floor(bounds.Y / TEXT + 0.5))
			if math.clamp(lines, Constants.LEAST_LINES, Constants.MOST_LINES) ~= shown then
				setLines(lines)
			end
			local tall = bounds.Y * Constants.LINE_HEIGHT - (Constants.LINE_HEIGHT - 1) * TEXT
			-- Never narrower than WRAP_LEAST_SHARE of the window, so a short page's lines still run long, unless that
			-- leaves its last line short: then down to WRAP_FLOOR_SHARE.
			local balanced = UiKit.balanced(page, TEXT, UiKit.BODY, width - 2) + 2
			local least = math.floor(Constants.WRAP_LEAST_SHARE * width)
			local wrap = math.max(balanced, least)
			if balanced < least then
				local first, final = lineWidths(page, least - 2)
				if first and final and final < Constants.SHORT_LAST_SHARE * first then
					wrap = math.max(balanced, math.floor(Constants.WRAP_FLOOR_SHARE * width))
				end
			end
			if body.Text == page then
				body.Size = UDim2.fromOffset(math.min(wrap, width), math.max(window, math.ceil(tall) + 4))
			end
		end)
	end
	-- A page's lines before TextService's measure is in: its characters at about half an em each, and its own breaks.
	local function guessLines(page: string): number
		local width = math.max(1, readingWidth() - Constants.PAGE_RIGHT_ROOM)
		local lines = 0
		for _, part in string.split(page, LINE_BREAK) do
			lines += math.max(1, math.ceil((utf8.len(part) or #part) * TEXT * 0.5 / width))
		end
		return lines
	end
	-- A name plate round its name, as TextService measures it, on its frame's top edge: centred over the frame when it
	-- fits, else from NAME_PLATE_OVERHANG past the frame's outer side (the left for the speaker, the right for the
	-- player) inward.
	local function fitTab(plate: GuiObject, label: TextLabel, name: string, right: boolean)
		label.Text = name
		local function size(textWidth: number)
			local width = math.ceil(textWidth) + 2 * Constants.NAME_PLATE_END_ROOM
			plate.Size = UDim2.fromOffset(width, TAB_H)
			local x = if width <= FRAME + 2 * Constants.NAME_PLATE_OVERHANG
				then (FRAME - width) / 2
				elseif right then FRAME + Constants.NAME_PLATE_OVERHANG - width
				else -Constants.NAME_PLATE_OVERHANG
			plate.Position = UDim2.fromOffset(x, 0)
		end
		size(#name * SIZE.TEXT_TITLE * 0.6)
		task.spawn(function()
			local bounds = UiKit.measure(name, SIZE.TEXT_TITLE, UiKit.STRONG, 2000)
			if bounds and label.Text == name then
				size(bounds.X + 2)
			end
		end)
	end
	local function resize()
		panel.Size = UDim2.fromOffset(boxWidth(), boxHeight())
		fit()
	end
	layer:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
	-- The page's first layout comes when the box is drawn: measure again once the reading has its size.
	view:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	panel.Size = UDim2.fromOffset(boxWidth(), boxHeight())

	local remote = ReplicatedStorage:WaitForChild(SharedConstants.INTERACTIONS_REMOTE_NAME) :: RemoteEvent
	local nearby: RBXScriptConnection? = nil
	local bobbing: RBXScriptConnection? = nil
	-- Each opening of the box, so prompts come back only after the last close.
	local openings = 0

	local function artsOf(labels: { ImageLabel }): { ImageLabel }
		local arts = {}
		for _, label in labels do
			local art = UiKit.faceArt(label)
			if art then
				table.insert(arts, art)
			end
		end
		return arts
	end

	-- Holds the opening `opening` until the faces it opens on are in hand, FACE_WAIT_SECONDS at most; a face still on
	-- its way then stays unseen and fades in once it arrives (FACE_FADE_SECONDS, FACE_GIVE_UP_SECONDS).
	local function awaitFaces(opening: number)
		local labels = if twoSided then { speakerFace, mineFace } else { speakerFace }
		local arts = artsOf(labels)
		for _, art in arts do
			art.ImageTransparency = 0
		end
		if UiKit.facesArrived(labels) then
			return
		end
		task.spawn(pcall, ContentProvider.PreloadAsync, ContentProvider, arts)
		local began = os.clock()
		while os.clock() - began < Constants.FACE_WAIT_SECONDS and not UiKit.facesArrived(labels) do
			RunService.RenderStepped:Wait()
		end
		if openings ~= opening or UiKit.facesArrived(labels) then
			return
		end
		for _, art in arts do
			art.ImageTransparency = 1
		end
		task.spawn(function()
			while os.clock() - began < Constants.FACE_GIVE_UP_SECONDS and not UiKit.facesArrived(labels) do
				RunService.RenderStepped:Wait()
			end
			for _, art in arts do
				if art.Parent then
					TweenService:Create(art, TweenInfo.new(Constants.FACE_FADE_SECONDS), { ImageTransparency = 0 })
						:Play()
				end
			end
		end)
	end

	-- A prompt that shows may open a conversation: its speaker's face and the player's are drawn off screen and asked
	-- for now, so the box opens on them in hand.
	local warmSpeaker = UiKit.make("ImageLabel", { Name = "WarmFace", BackgroundTransparency = 1 })
	local warmPlayer = UiKit.make("ImageLabel", { Name = "WarmFace", BackgroundTransparency = 1 })
	ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt)
		local source = prompt.Parent
		if not (source and source:IsA("BasePart") and source:HasTag(SharedConstants.INTERACTABLE_TAG)) then
			return
		end
		showSpeaker(warmSpeaker, source, nameOf(source) or "")
		showPlayer(warmPlayer, player)
		local arts = artsOf({ warmSpeaker, warmPlayer })
		if not UiKit.facesArrived({ warmSpeaker, warmPlayer }) then
			task.spawn(pcall, ContentProvider.PreloadAsync, ContentProvider, arts)
		end
	end)

	local function close()
		local was = reading
		gui.Enabled = false
		reading = nil
		ContextActionService:UnbindAction(KEYS_ACTION_NAME)
		if nearby then
			nearby:Disconnect()
			nearby = nil
		end
		if bobbing then
			bobbing:Disconnect()
			bobbing = nil
		end
		if was then
			local opening = openings
			task.delay(Constants.PROMPTS_BACK_SECONDS, function()
				if openings == opening and not reading then
					ProximityPromptService.Enabled = true
				end
			end)
			for _, listener in closedListeners do
				task.spawn(listener)
			end
		end
	end

	-- Sets a veil to `transparency`, eased.
	local function dim(cover: Frame, transparency: number)
		if cover.BackgroundTransparency ~= transparency then
			TweenService:Create(cover, TweenInfo.new(Constants.VEIL_SECONDS), { BackgroundTransparency = transparency })
				:Play()
		end
	end
	-- The player's portrait shows while a person speaks (dimmed: the player listens) and on a question (lit, and the
	-- speaker's dims); it comes in from the right when it first shows.
	local function answer(on: boolean)
		local was = mine.Visible
		facing = on or twoSided
		mine.Visible = facing
		dim(veil, if on then Constants.VEIL_TRANSPARENCY else 1)
		placeButtons()
		if not (facing and not was) then
			dim(mineVeil, if on then 1 else Constants.VEIL_TRANSPARENCY)
		else
			mineVeil.BackgroundTransparency = if on then 1 else Constants.VEIL_TRANSPARENCY
			showPlayer(mineFace, player)
			fitTab(mineTab, mineName, player.DisplayName, true)
			mine.Position = UDim2.new(1, Constants.SLIDE_DISTANCE, 1, 0)
			TweenService:Create(
				mine,
				TweenInfo.new(Constants.SLIDE_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Position = UDim2.fromScale(1, 1) }
			):Play()
		end
	end

	local function show()
		local now = assert(reading, "no dialogue is open")
		local last = now.index == #now.pages
		asking = now.confirm ~= nil and last
		answer(asking)
		local touch = touchOnly()
		body.Text = now.pages[now.index]
		setLines(guessLines(body.Text))
		body.Size = UDim2.new(1, -Constants.PAGE_RIGHT_ROOM, 0, window)
		scrolled = 0
		body.Position = UDim2.fromOffset(0, 0)
		fit()
		counter.Text = if #now.pages > 1
			then string.format(Constants.PAGE_COUNTER_FORMAT, now.index, #now.pages)
			else ""
		UiKit.setButtonText(
			button,
			if asking
				then Constants.NO_TEXT
				elseif not last then Constants.NEXT_TEXT
				elseif now.open then Constants.CONTINUE_TEXT
				else Constants.CLOSE_TEXT
		)
		button.Visible = asking or touch
		yes.Visible = asking
		mark.Visible = not (asking or touch)
	end

	-- The next page; after the last, the box closes and opens the dialogue's panel. A question waits for its answer. A
	-- page longer than the box scrolls a window first.
	local function advance()
		local now = reading
		if not now then
			return
		end
		-- The lines below the window move up, as many as the window holds; less than half a line below is the last
		-- line's own room, not a line unread.
		local below = body.Size.Y.Offset - window - scrolled
		if below > TEXT / 2 then
			local lines = math.min(math.ceil(below / PITCH), math.max(1, math.floor(window / PITCH)))
			scrolled += lines * PITCH
			body.Position = UDim2.fromOffset(0, -scrolled)
			return
		end
		if now.index < #now.pages then
			now.index += 1
			show()
		elseif not now.confirm then
			close()
			if now.open then
				PANELS[now.open](now.source)
			end
		end
	end

	turn.Activated:Connect(function()
		local now = reading
		if now and not (now.confirm and now.index == #now.pages) then
			advance()
		end
	end)
	button.Activated:Connect(function()
		local now = reading
		if now and now.confirm and now.index == #now.pages then
			close()
		else
			advance()
		end
	end)
	yes.Activated:Connect(function()
		local now = reading
		close()
		if now and now.confirm then
			remote:FireServer(now.source, AdventureConstants.DIALOGUE_ANSWERS.CONFIRM)
		end
	end)
	player.CharacterAdded:Connect(close)
	player:GetAttributeChangedSignal(SharedConstants.IN_BATTLE_ATTRIBUTE):Connect(function()
		if player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE) then
			close()
		end
	end)
	remote.OnClientEvent:Connect(function(source: BasePart, dialogue: unknown)
		local said = read(dialogue)
		if
			not said
			or player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE)
			or typeof(source) ~= "Instance"
			or not source:IsA("BasePart")
			or not source:IsDescendantOf(workspace)
		then
			return
		end
		-- A new dialogue takes the screen from the panels (the forge's lines after the first piece made).
		close()
		ForgeMenu.close()
		ClassPicker.close()
		if #said.pages == 0 then
			if said.open then
				PANELS[said.open](source)
			end
			return
		end
		openings += 1
		local opened: Reading = {
			title = said.title,
			pages = said.pages,
			confirm = said.confirm,
			open = said.open,
			source = source,
			index = 1,
		}
		reading = opened
		-- The field's prompts go off while the box is open: the key that turns a page is the prompt's key too.
		ProximityPromptService.Enabled = false
		fitTab(tab, title, opened.title, false)
		twoSided = showSpeaker(speakerFace, source, opened.title)
		if twoSided then
			showPlayer(mineFace, player)
		end
		local opening = openings
		awaitFaces(opening)
		if openings ~= opening or reading ~= opened then
			return
		end
		asking = false
		facing = false
		mine.Visible = false
		veil.BackgroundTransparency = 1
		panel.Size = UDim2.fromOffset(boxWidth(), boxHeight())
		-- Drawn before the first page is laid out, so the page wraps at the box's own width.
		gui.Enabled = true
		show()
		local shownAt = os.clock()
		bobbing = RunService.RenderStepped:Connect(function()
			local step = math.floor((os.clock() - shownAt) / (Constants.BOB_PERIOD_SECONDS / 2)) % 2
			mark.Position = UDim2.new(
				1,
				-rightRoom() - Constants.MARK_SIZE / 2,
				1,
				-Constants.FOOT_HEIGHT / 2 + step * Constants.BOB_DISTANCE
			)
		end)
		ContextActionService:BindAction(
			KEYS_ACTION_NAME,
			function(_, state: Enum.UserInputState, input: InputObject)
				if state == Enum.UserInputState.Begin then
					if input.KeyCode == Constants.CLOSE_KEY or input.KeyCode == Constants.CLOSE_GAMEPAD_BUTTON then
						close()
					else
						local now = reading
						-- A question is answered by its buttons only.
						if now and not (now.confirm and now.index == #now.pages) then
							advance()
						end
					end
				end
				return Enum.ContextActionResult.Sink
			end,
			false,
			Constants.TURN_KEY,
			Constants.CLOSE_KEY,
			Constants.TURN_KEY_ALTERNATE,
			Constants.TURN_GAMEPAD_BUTTON,
			Constants.CLOSE_GAMEPAD_BUTTON
		)
		nearby = RunService.Heartbeat:Connect(function()
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if
				not source:IsDescendantOf(workspace)
				or not root
				or not root:IsA("BasePart")
				or (root.Position - source.Position).Magnitude > Constants.REACH_STUDS
			then
				close()
			end
		end)
	end)
end

return Interactions
