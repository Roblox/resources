-- The battle's screen. It holds one ScreenGui and gives each part of the screen to its own module:
-- the turn order (TurnOrder), the move's name and the keys of the moment (Messages), the party's status
-- (PartyPanel), a plate under each foe (FoePlates), the target of the moment (TargetFocus), floating numbers
-- (Callouts), the command list (CommandMenu), the defence pads by touch (DefendPads) and the end of the battle
-- (ResultsBoard). The look they share is
-- UiKit's. The ScreenGui keeps to the safe area (CoreUISafeInsets: clear of Roblox's top bar and a phone's
-- cutouts), and every part lays itself out in UiKit's units inside its scaled frame.
-- BattleClient talks only to this module.
--
-- The HUD comes in as the opening's fade lifts (BattleScreen.FADE_OUT): the party panel from the right, the turn
-- column from the left and the plates fading up, a step apart; the command menu opens only once they are in. When the
-- results board opens, the battle's other words step aside.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Battle = ReplicatedStorage.GameShared.Battle
local BattleConstants = require(Battle.Constants)
local BattleTypes = require(Battle.Types)

local BattleScreen = require(script.Parent.BattleScreen)
local Callouts = require(script.Parent.Callouts)
local ClientConstants = require(script.Parent.Constants)
local CommandMenu = require(script.Parent.CommandMenu)
local CommandMenuTypes = require(script.Parent.CommandMenu.Types)
local DefendPads = require(script.Parent.DefendPads)
local FoePlates = require(script.Parent.FoePlates)
local Judgements = require(script.Parent.Judgements)
local PartyPanel = require(script.Parent.PartyPanel)
local Messages = require(script.Parent.Messages)
local ResultsBoard = require(script.Parent.ResultsBoard)
local ResultsBoardTypes = require(script.Parent.ResultsBoard.Types)
local TargetFocus = require(script.Parent.TargetFocus)
local TimingBar = require(script.Parent.TimingBar)
local TurnOrder = require(script.Parent.TurnOrder)
local UiKit = require(script.Parent.UiKit)
local Constants = require(script.Constants)

local BattleUI = {}

local gui: ScreenGui? = nil
local follow: RBXScriptConnection? = nil
-- The turn the HUD shows: the unit at the head of the turn column, which is also the party panel's acting row when a
-- party member acts. Both read it alone (showTurn), so they cannot disagree (otherwise the column moves on when the
-- action's result comes, while the action still plays and its row stands stepped). It moves on only when a turn opens
-- (BattleUI.turn, on the server's prompt or action message); when it changes, the last action's big word and numbers
-- go.
local turnHead: string? = nil
-- True once the results board shows: no turn shows after it.
local ended = false
-- When the HUD has come in (os.clock), and the menu that waits for it.
local readyAt = 0
local pendingMenu = 0

-- Slides `item` in from `offset` units off its place over ENTER_SECONDS, after `delay`.
local function slideIn(item: GuiObject?, offset: Vector2, delay: number)
	if not item then
		return
	end
	local home = item.Position
	item.Position = home + UDim2.fromOffset(offset.X, offset.Y)
	task.delay(delay, function()
		if item.Parent then
			TweenService:Create(
				item,
				TweenInfo.new(Constants.ENTER_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Position = home }
			):Play()
		end
	end)
end

function BattleUI.open(state: BattleTypes.State)
	BattleUI.close()
	turnHead = nil
	ended = false
	local screen = UiKit.screen(ClientConstants.UI_SCREEN_NAME, Constants.DISPLAY_ORDER)
	screen.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui = screen
	local root = UiKit.scaled(screen)
	TurnOrder.build(root)
	Messages.build(root)
	PartyPanel.build(root, state)
	FoePlates.build(root, state)
	TargetFocus.build(root, state)
	Callouts.build(root)
	CommandMenu.build(root, state)
	DefendPads.build(root)
	ResultsBoard.build(root)
	-- The plates, the target and the command list follow their units on screen; the party panel fades while the party
	-- stands under it.
	follow = RunService.RenderStepped:Connect(function(dt: number)
		local camera = workspace.CurrentCamera
		FoePlates.place(camera)
		TargetFocus.place(camera)
		CommandMenu.place(camera)
		DefendPads.place()
		PartyPanel.place(camera, dt)
	end)
	BattleUI.refresh(state)
	-- The entrance, as the opening's fade lifts.
	local start = BattleScreen.FADE_OUT * Constants.ENTER_START_SHARE
	local slide = Constants.SLIDE_DISTANCE
	local stagger = Constants.STAGGER_SECONDS
	slideIn(PartyPanel.holder(), Vector2.new(slide + UiKit.SIZE.PANEL_PARTY_W / 2, 0), start)
	slideIn(TurnOrder.holder(), Vector2.new(-slide - UiKit.SIZE.PORTRAIT_TURN_NOW, 0), start + stagger)
	FoePlates.enter(start + 2 * stagger, Constants.ENTER_SECONDS)
	readyAt = os.clock() + start + 2 * stagger + Constants.ENTER_SECONDS
end

-- Shows the turn order `timeline` and steps out its head's row in the party panel (none while a foe acts); a new head
-- lets the last action's word and numbers go.
local function showTurn(state: BattleTypes.State, timeline: { string })
	if ended then
		return
	end
	local head = timeline[1]
	if head ~= turnHead then
		if turnHead ~= nil then
			Judgements.release()
			Callouts.release()
		end
		turnHead = head
	end
	TurnOrder.show(state, timeline)
	local unit = head and state.units[head]
	PartyPanel.setActive(if unit and unit.side == BattleConstants.SIDES.PARTY then head else nil)
end

-- Shows the state: HP, shields, weaknesses, Breaks and the party's buffs, and, when given, the turn order while its
-- head stays the turn shown (a delay that moves the turns to come); a new head waits for its turn to open
-- (BattleUI.turn). The first turn order shows at once.
function BattleUI.refresh(state: BattleTypes.State, timeline: { string }?)
	if not gui then
		return
	end
	FoePlates.refresh(state)
	PartyPanel.refresh(state)
	if timeline and (turnHead == nil or timeline[1] == turnHead) then
		showTurn(state, timeline)
	end
end

-- A turn opens (the server's prompt or action message): the state, and the turn order `timeline` (the mirror's, its
-- head the unit that acts now), whose head the turn column shows as NOW and the party panel steps out together.
function BattleUI.turn(state: BattleTypes.State, timeline: { string })
	if not gui then
		return
	end
	FoePlates.refresh(state)
	PartyPanel.refresh(state)
	showTurn(state, timeline)
end

-- The screen line that the party's sprites keep left of (BattleCamera): PartyPanel.clearLine.
BattleUI.clearLine = PartyPanel.clearLine

BattleUI.reveal = FoePlates.reveal
BattleUI.owners = PartyPanel.owners
BattleUI.banner = Messages.banner
BattleUI.hint = Messages.hint
BattleUI.pop = Callouts.pop
BattleUI.lift = Callouts.lift
BattleUI.input = CommandMenu.input

-- Opens the command list (CommandMenu.open), once the HUD has come in. The last action's big word goes as it opens, so
-- no COUNTER or FLAWLESS stands over the menu.
function BattleUI.menu(options: { BattleTypes.Option }, pick: CommandMenuTypes.Pick, actor: string)
	pendingMenu += 1
	local function open()
		Judgements.dismiss()
		CommandMenu.open(options, pick, actor)
	end
	local wait = readyAt - os.clock()
	if wait <= 0 then
		open()
		return
	end
	local ticket = pendingMenu
	task.delay(wait, function()
		if ticket == pendingMenu and gui then
			open()
		end
	end)
end

function BattleUI.closeMenu()
	pendingMenu += 1
	CommandMenu.close()
end

-- The results board. The battle's other words step aside (the turn column, the plates, the timing bar, the banner
-- and the hints), and the party panel shows the levels and HP after the battle.
function BattleUI.results(
	outcome: BattleTypes.Outcome,
	rewards: BattleTypes.Rewards?,
	progress: BattleTypes.Progress,
	done: ResultsBoardTypes.Done,
	view: ResultsBoardTypes.View?
)
	ended = true
	BattleUI.closeMenu()
	Judgements.dismiss()
	PartyPanel.setActive(nil)
	TurnOrder.hide()
	FoePlates.hide()
	TimingBar.hide()
	Messages.hide()
	ResultsBoard.show(outcome, rewards, progress, done, view)
	PartyPanel.levels(ResultsBoard.levels(rewards, progress, view))
end

BattleUI.confirmResults = ResultsBoard.confirm

function BattleUI.close()
	pendingMenu += 1
	if follow then
		follow:Disconnect()
		follow = nil
	end
	if gui then
		gui:Destroy()
		gui = nil
	end
	for _, part in
		{ TurnOrder, Messages, PartyPanel, FoePlates, TargetFocus, Callouts, CommandMenu, DefendPads, ResultsBoard }
	do
		part.destroy()
	end
end

return BattleUI
