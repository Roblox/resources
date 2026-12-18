local BattleTypes = require(game:GetService("ReplicatedStorage").GameShared.Battle.Types)

-- What CommandMenu.open is given: called once with the intent the player chose.
export type Pick = (intent: BattleTypes.Intent) -> ()

return nil
