local BattleTypes = require(game:GetService("ReplicatedStorage").GameShared.Battle.Types)

-- What BattleClient tells the board of this player: whether the choice is this player's (false: the leader decides,
-- named `leader`), the members this player plays ({ [member key] = true }), and this player's Party before the battle.
export type View = {
	chooses: boolean?,
	leader: string?,
	owned: { [string]: boolean }?,
	before: BattleTypes.PartyProgress?,
}

-- Gets the player's choice, once.
export type Done = (choice: BattleTypes.CloseChoice) -> ()

return nil
