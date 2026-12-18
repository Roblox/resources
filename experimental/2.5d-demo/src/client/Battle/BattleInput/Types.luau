local BattleTypes = require(game:GetService("ReplicatedStorage").GameShared.Battle.Types)

-- What the presses do now: one of the INPUT_MODES of GameShared.Battle.Constants.
export type Mode = string

-- One of the MENU_ACTIONS of the battle client's Constants.
export type MenuAction = string

-- Which hint line is asked for: one of the HINT_CONTEXTS of the battle client's Constants, or the Mode of a timed
-- action (beat or defend).
export type HintContext = string

-- A key or a button that the battle binds.
export type Binding = Enum.KeyCode | Enum.UserInputType

-- What BattleInput.start is given: `MenuHandler` gets each menu action, `PressHandler` each timed press.
export type MenuHandler = (action: MenuAction) -> ()
export type PressHandler = (press: BattleTypes.PressKind) -> ()

-- Whether a screen point lies on the defence pad (BattleInput.overPad, which DefendPads sets).
export type OverPad = (position: Vector2) -> boolean

return nil
