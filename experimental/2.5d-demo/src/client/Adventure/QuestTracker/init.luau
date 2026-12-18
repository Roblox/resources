-- The quest tracker at the top left: a gold header and what the players do next at the story's step (Quest.goal of
-- the workspace's Quest), or the class to choose first for a player who holds none, wrapped at TRACKER_W on a soft dark
-- band that runs from the screen's left edge, fades to the right and softens over BAND_FADE units at its top and foot
-- (hard top and left edges cut the roofs), so it reads over the brightest field. It follows the story as
-- it moves, but holds a new goal while a dialogue is open (the speaker's lines come first) and brings it in when the
-- box closes. It hides during a battle.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.GameShared
local Objectives = require(Shared.Adventure.QuestObjectives)
local SharedConstants = require(Shared.Constants)
local UiKit = require(script.Parent.Parent.Battle.UiKit)
local Interactions = require(script.Parent.Parent.Interactions)
local Constants = require(script.Constants)

local QuestTracker = {}

local SIZE = UiKit.SIZE
-- The words' left (the panels' margin), the header's height and the goal's top.
local LEFT = SIZE.MARGIN
local HEADER_H = SIZE.TEXT_NAME + 4
local GOAL_Y = Constants.BAND_INSET + HEADER_H + 2
-- What the forge's goal counts of the player: the goal is read again when one of these changes.
local COUNTED_ATTRIBUTES = {
	SharedConstants.MATERIALS_ATTRIBUTE,
	SharedConstants.GOLD_ATTRIBUTE,
	SharedConstants.GEAR_ATTRIBUTE,
}

function QuestTracker.start()
	local player = Players.LocalPlayer
	local gui = UiKit.screen("QuestTracker", Constants.DISPLAY_ORDER)
	gui.IgnoreGuiInset = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	local root = UiKit.scaled(gui)
	local width = LEFT + SIZE.TRACKER_W + Constants.BAND_INSET
	local band = UiKit.make("Frame", {
		Name = "Tracker",
		Parent = root,
		Position = UDim2.fromOffset(0, Constants.BAND_Y),
		Size = UDim2.fromOffset(width + 80, GOAL_Y + SIZE.TEXT_BODY + Constants.BAND_INSET),
		BackgroundTransparency = 1,
	})
	-- The band's ground: black at 0.35, fading out to the right (the group's gradient) and over BAND_FADE at its top
	-- and foot.
	local ground = UiKit.make("CanvasGroup", {
		Name = "Ground",
		Parent = band,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		GroupTransparency = 0.35,
	}, {
		UiKit.make("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(0.7, 0.25),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}),
	})
	for _, edge in { { 0, 1, 0 }, { 1, 0, 1 } } do
		UiKit.make("Frame", {
			Parent = ground,
			AnchorPoint = Vector2.new(0, edge[1]),
			Position = UDim2.fromScale(0, edge[1]),
			Size = UDim2.new(1, 0, 0, Constants.BAND_FADE),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BorderSizePixel = 0,
		}, {
			UiKit.make("UIGradient", {
				Rotation = 90,
				Transparency = NumberSequence.new(edge[2], edge[3]),
			}),
		})
	end
	UiKit.make("Frame", {
		Parent = ground,
		Position = UDim2.fromOffset(0, Constants.BAND_FADE),
		Size = UDim2.new(1, 0, 1, -2 * Constants.BAND_FADE),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
	})
	local header = UiKit.text(band, Constants.HEADER_TEXT, SIZE.TEXT_NAME, UiKit.STRONG, UiKit.GOLD, {
		Name = "Header",
		Position = UDim2.fromOffset(LEFT, Constants.BAND_INSET),
		Size = UDim2.fromOffset(SIZE.TRACKER_W, HEADER_H),
	})
	UiKit.outline(header)
	local line = UiKit.text(band, "", SIZE.TEXT_BODY, UiKit.BODY, UiKit.CREAM, {
		Name = "Goal",
		Position = UDim2.fromOffset(LEFT, GOAL_Y),
		Size = UDim2.fromOffset(SIZE.TRACKER_W, SIZE.TEXT_BODY + 6),
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
	})
	local stroke = UiKit.outline(line)

	-- Sizes the goal and the band to the goal's lines, as TextService measures them at TRACKER_W, and wraps a goal of
	-- two lines or more at the narrowest width that keeps its line count, so no word stands alone on its last line.
	local function fit(goal: string)
		task.spawn(function()
			local bounds = UiKit.measure(goal, SIZE.TEXT_BODY, UiKit.BODY, SIZE.TRACKER_W)
			if not (bounds and line.Text == goal) then
				return
			end
			local wrap = UiKit.balanced(goal, SIZE.TEXT_BODY, UiKit.BODY, SIZE.TRACKER_W)
			if line.Text == goal then
				local height = math.ceil(bounds.Y) + 4
				line.Size = UDim2.fromOffset(wrap, height)
				band.Size = UDim2.fromOffset(width + 80, GOAL_Y + height + Constants.BAND_INSET)
			end
		end)
	end

	local function goal(): string
		local ok, state =
			pcall(HttpService.JSONDecode, HttpService, workspace:GetAttribute(SharedConstants.QUEST_ATTRIBUTE) or "")
		local function read(name: string)
			local fine, value = pcall(HttpService.JSONDecode, HttpService, player:GetAttribute(name) or "")
			return if fine then value else nil
		end
		-- The text stays current even while ground arrows are switched off or hidden by another panel.
		return Objectives.plan(if ok then state else nil, {
			class = player:GetAttribute(SharedConstants.CLASS_ATTRIBUTE),
			materials = read(SharedConstants.MATERIALS_ATTRIBUTE),
			gold = player:GetAttribute(SharedConstants.GOLD_ATTRIBUTE),
			gear = read(SharedConstants.GEAR_ATTRIBUTE),
		}).goal
	end

	-- Brings in `value`: it slides in and fades up, except the first goal of the session.
	local function arrive(value: string)
		local first = line.Text == ""
		line.Text = value
		fit(value)
		if first then
			return
		end
		line.TextTransparency = 1
		stroke.Transparency = 1
		line.Position = UDim2.fromOffset(LEFT + 16, GOAL_Y)
		local motion = TweenInfo.new(Constants.ARRIVE_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		TweenService:Create(line, motion, { TextTransparency = 0, Position = UDim2.fromOffset(LEFT, GOAL_Y) }):Play()
		TweenService:Create(stroke, motion, { Transparency = 0 }):Play()
	end

	local function show()
		local value = goal()
		-- A dialogue's lines come first: a new goal waits for the box to close.
		if value ~= line.Text and not (Interactions.reading() and line.Text ~= "") then
			arrive(value)
		end
		band.Visible = player:GetAttribute(SharedConstants.IN_BATTLE_ATTRIBUTE) ~= true and line.Text ~= ""
	end
	workspace:GetAttributeChangedSignal(SharedConstants.QUEST_ATTRIBUTE):Connect(function()
		task.delay(Constants.STEP_WAIT_SECONDS, show)
	end)
	player:GetAttributeChangedSignal(SharedConstants.CLASS_ATTRIBUTE):Connect(show)
	player:GetAttributeChangedSignal(SharedConstants.IN_BATTLE_ATTRIBUTE):Connect(show)
	for _, name in COUNTED_ATTRIBUTES do
		player:GetAttributeChangedSignal(name):Connect(show)
	end
	Interactions.onClosed(show)
	show()
end

return QuestTracker
