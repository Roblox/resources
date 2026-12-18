local RunService = game:GetService("RunService")

local UI = require(script.Parent.UI)

local CHARS_PER_SECOND = 40
local LEFT = Enum.TextXAlignment.Left
-- Six screen pixels per art pixel keeps a 16-pixel face crisp.
local FACE = 96
-- The space between the face and the text beside it, and above the face.
local FACE_GAP = 16
-- The dialogue box, and its distance from the bottom of the screen.
local BOX_WIDTH, BOX_HEIGHT = 640, 156
local BOX_MARGIN = 16
local BOX_PADDING = 14
-- The speaker's name is one line of text. The speaker's words start this far down the box.
local NAME_HEIGHT = UI.textSize.normal
local BODY_TOP = 30
local BODY_LINE_HEIGHT = 1.5
-- The menu of answers sits above the box's right end.
local MENU_GAP = 12
local MENU_PADDING = 10
local MENU_SPACING = 8
-- An answer in the menu: its number, then its text.
local CHOICE_FORMAT = "%d. %s"
-- MaxVisibleGraphemes shows the whole text at this value.
local ALL_GRAPHEMES = -1

local Dialogue = {}

function Dialogue.mount(gui, onEnd, faceFor: (string?) -> any)
	local box = UI.panel("TextButton", gui, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -BOX_MARGIN),
		Size = UDim2.fromOffset(BOX_WIDTH, BOX_HEIGHT),
		Visible = false,
		ZIndex = 2,
	}, BOX_PADDING)
	local face = UI.solid(box, UI.color.track, {
		Position = UDim2.fromOffset(0, FACE_GAP),
		Size = UDim2.fromOffset(FACE, FACE),
		Visible = false,
	})
	UI.make("UIStroke", face, {
		Color = UI.color.border,
		Thickness = UI.borderThickness,
		LineJoinMode = Enum.LineJoinMode.Miter,
	})
	local faceImage = UI.make("ImageLabel", face, {
		Size = UDim2.fromScale(1, 1),
		ResampleMode = Enum.ResamplerMode.Pixelated,
	})
	local speaker = UI.label(box, {
		TextColor3 = UI.color.gold,
		TextXAlignment = LEFT,
		Size = UDim2.new(1, 0, 0, NAME_HEIGHT),
	})
	local body = UI.label(box, {
		TextWrapped = true,
		TextXAlignment = LEFT,
		TextYAlignment = Enum.TextYAlignment.Top,
		LineHeight = BODY_LINE_HEIGHT,
		Position = UDim2.fromOffset(0, BODY_TOP),
		Size = UDim2.new(1, 0, 1, -BODY_TOP),
	})
	local menu = UI.panel("Frame", gui, {
		AnchorPoint = Vector2.one,
		Position = UDim2.new(0.5, BOX_WIDTH / 2, 1, -(BOX_HEIGHT + BOX_MARGIN + MENU_GAP)),
		AutomaticSize = Enum.AutomaticSize.XY,
		Visible = false,
		ZIndex = 3,
	}, MENU_PADDING)
	UI.list(menu, Enum.FillDirection.Vertical, MENU_SPACING)

	local open

	local function close()
		open.ticker:Disconnect()
		for _, button in open.buttons do
			button:Destroy()
		end
		open = nil
		box.Visible = false
		menu.Visible = false
	end

	local function finish(choice)
		local id = open.id
		close()
		onEnd(id, choice)
	end

	local function choose(number)
		local choice = open and open.choosing and open.choices[number]
		if choice then
			finish(choice.id)
		end
	end

	local function showChoices()
		open.choosing = true
		for number, choice in ipairs(open.choices) do
			local text = string.format(CHOICE_FORMAT, number, tostring(choice.text))
			local button = UI.line(menu, UI.textSize.normal, { Text = text, LayoutOrder = number }, "TextButton")
			button.Activated:Connect(function()
				choose(number)
			end)
			table.insert(open.buttons, button)
		end
		menu.Visible = true
	end

	local function completeLine()
		open.typing = false
		body.MaxVisibleGraphemes = ALL_GRAPHEMES
		if open.index >= #open.lines and #open.choices > 0 then
			showChoices()
		end
	end

	local function showLine(index)
		local line = tostring(open.lines[index])
		open.index, open.typing, open.started = index, true, os.clock()
		open.length = utf8.len(line) or #line
		body.MaxVisibleGraphemes = 0
		body.Text = line
	end

	local function reveal()
		if open and open.typing then
			local shown = math.floor((os.clock() - open.started) * CHARS_PER_SECOND)
			if shown >= open.length then
				completeLine()
			else
				body.MaxVisibleGraphemes = shown
			end
		end
	end

	local function advance()
		if not open or open.choosing then
			return
		elseif open.typing then
			completeLine()
		elseif open.index < #open.lines then
			showLine(open.index + 1)
		else
			finish(nil)
		end
	end

	local function show(payload)
		-- Replacing a dialogue sends no choose for it; the server sent the new one, so it already knows.
		if open then
			close()
		end
		open = {
			id = payload.id,
			lines = if type(payload.lines) == "table" then payload.lines else {},
			choices = if type(payload.choices) == "table" then payload.choices else {},
			index = 0,
			buttons = {},
			ticker = RunService.Heartbeat:Connect(reveal),
		}
		local art = faceFor(payload.portrait)
		local indent = if art then FACE + FACE_GAP else 0
		face.Visible = art ~= nil
		if art then
			faceImage.Image = art.image
			faceImage.ImageRectOffset = art.offset
			faceImage.ImageRectSize = art.size
		end
		speaker.Position = UDim2.fromOffset(indent, 0)
		speaker.Size = UDim2.new(1, -indent, 0, NAME_HEIGHT)
		body.Position = UDim2.fromOffset(indent, BODY_TOP)
		body.Size = UDim2.new(1, -indent, 1, -BODY_TOP)
		speaker.Text = tostring(payload.speaker or "")
		body.Text = ""
		box.Visible = true
		if #open.lines > 0 then
			showLine(1)
		else
			completeLine()
		end
	end

	local function isOpen()
		return open ~= nil
	end

	box.Activated:Connect(advance)

	return { open = show, advance = advance, choose = choose, isOpen = isOpen }
end

return Dialogue
