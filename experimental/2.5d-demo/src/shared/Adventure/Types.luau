-- The shapes that the adventure modules take and give, for the modules themselves and for the server and client code
-- that calls them. Types only.

-- A table from outside (a decoded attribute, a part's attributes, a remote's argument): its fields are unchecked.
export type Fields = { [string]: unknown }

-- { [item id] = count }, with whole counts above 0 (Adventure/Bag).
export type Bag = { [string]: number }

-- One item of a bag as a list, as rewards.items lists drops; also what a find gives.
export type BagEntry = { item: string, count: number }

-- A class in the picker's order, before BattleData gives the rest.
export type ClassPick = { id: string, actor: string }

-- A class and what it plays: the party member's key and unit, its name on screen and its actor id.
export type Class = { id: string, key: string, unit: string, name: string, actor: string }

-- { [UserId] = class id }: each player's Class.
export type ClassOf = { [number]: string }

-- { [class id] = UserId }: the player who holds each class.
export type ClassHolders = { [string]: number }

-- { [member key] = gear id }: a player's Gear.
export type Gear = { [string]: string }

-- What a player has after making a recipe (Crafting.craft). key: the member that wears the new piece; made: the
-- piece's gear id.
export type Crafted = { materials: Bag, gold: number, gear: Gear, key: string, made: string }

-- An Interactable's attributes as plain data (Interactable.read).
export type InteractableSpec = {
	kind: string,
	title: string?,
	message: string?,
	action: string,
	npc: string?,
	item: string?,
	count: number,
	requires: string?,
	respawn: number?,
}

-- The story that every player shares (the Quest attribute).
export type QuestState = { step: string, flags: Fields }

-- One link of the story's chain (Constants.QUEST_CHAIN).
export type QuestLink = {
	who: string,
	needs: string?,
	take: string?,
	give: string?,
	confirm: boolean?,
	reveal: boolean?,
}

-- What the server must do after a player's turn with a speaker (Quest.interact). item: the key item of a take or a
-- give; text: the question of a confirm.
export type QuestEffect = { kind: string, item: string?, text: string? }

-- What a player has, as its attributes give it: unchecked (QuestObjectives.plan).
export type PlayerProgress = { class: unknown, materials: unknown, gold: unknown, gear: unknown }

-- What the main quest needs next of one player (QuestObjectives.plan). npc: the speaker of a story objective; recipe:
-- the forge's recipe to make or to gather for; needs and gold: what that recipe still lacks.
export type Objective = {
	step: string,
	kind: string,
	goal: string,
	npc: string?,
	recipe: string?,
	needs: Bag,
	gold: number,
}

-- What the server sends a player who uses an Interactable, on the interactions remote: (part, Dialogue). confirm: a
-- question asked after the last page; open: the panel to open after it (Constants.DIALOGUE_PANELS).
export type Dialogue = { title: string, pages: { string }, confirm: string?, open: string? }

-- The craft remote's reply to (station, recipe id). made: the gear id; key: the member that wears it.
export type CraftReply = { ok: boolean, reason: string?, made: string?, key: string? }

return nil
