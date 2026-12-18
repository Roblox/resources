-- A member's level after a victory, and the maximum HP of that level alone (BattleData.levels), without gear.
export type MemberLevel = { level: number, maxHp: number? }

-- [member key] = the member's level after a victory (PartyPanel.levels).
export type Levels = { [string]: MemberLevel }

return nil
