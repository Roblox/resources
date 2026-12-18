-- The field's interaction prompts in UiKit's look: src/server/Interactions gives each
-- Interactable a ProximityPrompt in the Custom style, and this draws it in place of Roblox's default (a small sans
-- face that the UI's scale never reached): a gilded plate over its part with a key cap (the keyboard's key or the
-- gamepad's button), the prompt's verb at TEXT_MENU and the speaker or thing at TEXT_LABEL. Each plate is a screen
-- frame placed from its part's point every frame, as the battle's foe plates are (an AlwaysOnTop billboard drew
-- nothing in the battle view), laid out in units inside a scaled frame. The prompt's keys still trigger
-- it through ProximityPromptService; a click or a tap on the plate presses it. Hidden during a battle.
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local SharedConstants = require(ReplicatedStorage.GameShared.Constants)
local UiKit = require(script.Parent.Battle.UiKit)
local Constants = require(script.Constants)

local FieldPrompts = {}

local SIZE = UiKit.SIZE
-- Stands between a prompt's verb and its name in the words a plate was laid out for.
local WORDS_SEPARATOR = "\0"

local started = false

type Shown = {
	prompt: ProximityPrompt,
	plate: TextButton,
	key: TextLabel?,
	verb: TextLabel,
	name: TextLabel,
	words: string,
}

-- The key the player presses, as the plate shows it; nil on a touch screen, where the plate is the button.
local function keyName(prompt: ProximityPrompt, input: Enum.ProximityPromptInputType): string?
	if input == Enum.ProximityPromptInputType.Gamepad then
		return (prompt.GamepadKeyCode.Name:gsub("^Button", ""))
	elseif input == Enum.ProximityPromptInputType.Keyboard then
		local named = UserInputService:GetStringForKeyCode(prompt.KeyboardKeyCode)
		return if named ~= "" then string.upper(named) else prompt.KeyboardKeyCode.Name
	end
	return nil
end

-- The point over the prompt's part (or attachment) where the plate stands.
local function anchorPoint(prompt: ProximityPrompt): Vector3?
	local parent = prompt.Parent
	if parent and parent:IsA("Attachment") then
		return parent.WorldPosition + Vector3.new(0, Constants.RISE_STUDS, 0)
	elseif parent and parent:IsA("BasePart") then
		return parent.Position + Vector3.new(0, parent.Size.Y / 2 + Constants.RISE_STUDS, 0)
	end
	return nil
end

function FieldPrompts.start()
	if started then
		return
	end
	started = true
	local player = Players.LocalPlayer
	local gui = UiKit.screen("FieldPrompts", Constants.DISPLAY_ORDER)
	local root = UiKit.scaled(gui)
	local shown: { [ProximityPrompt]: Shown } = {}

	-- Lays the plate out round its words, as TextService measures them (the verb, then the name in gold).
	local function layout(entry: Shown)
		local verb = entry.prompt.ActionText
		local name = entry.prompt.ObjectText
		entry.words = verb .. WORDS_SEPARATOR .. name
		entry.verb.Text = verb
		entry.name.Text = name
		local left = SIZE.PAD + (if entry.key then SIZE.PROMPT_KEY + Constants.KEY_GAP else 0)
		local function place(verbW: number, nameW: number)
			entry.verb.Position = UDim2.fromOffset(left, 0)
			entry.verb.Size = UDim2.new(0, verbW, 1, 0)
			entry.name.Position = UDim2.fromOffset(left + verbW + Constants.NAME_GAP, 0)
			entry.name.Size = UDim2.new(0, nameW, 1, 0)
			entry.name.Visible = name ~= ""
			entry.plate.Size = UDim2.fromOffset(
				left + verbW + (if name ~= "" then Constants.NAME_GAP + nameW else 0) + SIZE.PAD,
				SIZE.PROMPT_H
			)
		end
		local guess = (Constants.GUESS_WIDTH - left - SIZE.PAD - Constants.NAME_GAP) / 2
		place(guess, guess)
		local words = entry.words
		task.spawn(function()
			local wide = 2000
			local verbBounds = UiKit.measure(verb, SIZE.TEXT_MENU, UiKit.BODY, wide)
			local nameBounds = UiKit.measure(name, SIZE.TEXT_LABEL, UiKit.STRONG, wide)
			if verbBounds and nameBounds and shown[entry.prompt] == entry and entry.words == words then
				place(math.ceil(verbBounds.X) + 2, math.ceil(nameBounds.X) + 2)
			end
		end)
	end

	local function hide(prompt: ProximityPrompt)
		local entry = shown[prompt]
		if entry then
			shown[prompt] = nil
			entry.plate:Destroy()
		end
	end

	local function show(prompt: ProximityPrompt, input: Enum.ProximityPromptInputType)
		if prompt.Style ~= Enum.ProximityPromptStyle.Custom then
			return
		end
		hide(prompt)
		local plate = UiKit.make("TextButton", {
			Name = "Prompt",
			Parent = root,
			AnchorPoint = Vector2.new(0.5, 1),
			Size = UDim2.fromOffset(Constants.GUESS_WIDTH, SIZE.PROMPT_H),
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			Text = "",
			Visible = false,
		})
		-- The words stand on the panel, which draws them over itself; a click on them reaches the plate's button.
		local back = UiKit.panel(plate, UDim2.fromScale(1, 1), UDim2.fromScale(0, 0))
		local cap = keyName(prompt, input)
		local key: TextLabel? = nil
		if cap then
			key = UiKit.make("TextLabel", {
				Parent = back,
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, SIZE.PAD, 0.5, 0),
				Size = UDim2.fromOffset(SIZE.PROMPT_KEY, SIZE.PROMPT_KEY),
				BackgroundColor3 = UiKit.CREAM,
				BorderSizePixel = 0,
				FontFace = UiKit.STRONG,
				Text = cap,
				TextSize = SIZE.TEXT_MENU,
				TextColor3 = UiKit.INK,
				ZIndex = UiKit.Z.ui,
			}, {
				UiKit.make(
					"UIStroke",
					{ Color = UiKit.GOLD, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }
				),
			})
		end
		local verb = UiKit.text(back, "", SIZE.TEXT_MENU, UiKit.BODY, UiKit.CREAM, {
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = UiKit.Z.ui,
		})
		local name = UiKit.text(back, "", SIZE.TEXT_LABEL, UiKit.STRONG, UiKit.GOLD, {
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = UiKit.Z.ui,
		})
		local entry: Shown = { prompt = prompt, plate = plate, key = key, verb = verb, name = name, words = "" }
		shown[prompt] = entry
		layout(entry)
		plate.Activated:Connect(function()
			if prompt.Enabled then
				prompt:InputHoldBegin()
				prompt:InputHoldEnd()
			end
		end)
	end

	ProximityPromptService.PromptShown:Connect(show)
	ProximityPromptService.PromptHidden:Connect(hide)
	RunService.RenderStepped:Connect(function()
		local camera = workspace.CurrentCamera
		local fighting = player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE) == true
		for prompt, entry in shown do
			if not prompt.Parent then
				hide(prompt)
				continue
			end
			if prompt.ActionText .. WORDS_SEPARATOR .. prompt.ObjectText ~= entry.words then
				layout(entry)
			end
			local at = anchorPoint(prompt)
			local point = if camera and at then camera:WorldToViewportPoint(at) else nil
			entry.plate.Visible = point ~= nil and point.Z > 0 and not fighting
			if point and point.Z > 0 then
				entry.plate.Position = UiKit.at(root, Vector2.new(point.X, point.Y - UiKit.px(Constants.LIFT)))
			end
		end
	end)
end

return FieldPrompts
