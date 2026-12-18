-- Types that more than one Hollowmere script uses. They live here, not in the script that
-- makes the value, so that two scripts never need to require each other for a type.

-- Who speaks in a dialogue. portrait is the key of the speaker's object on the player's map.
export type Speaker = { name: string, portrait: string? }

-- One answer that a dialogue offers.
export type Choice = { id: string, text: string }

-- Where the Studio2D runtime says a player is, in cells.
export type Position = { mapId: string, x: number, y: number, facing: string }

-- One player on a map, as the server's tick sees them.
export type Occupant = { player: Player, x: number, y: number, facing: string }

return {}
