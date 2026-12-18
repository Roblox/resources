-- What an Interactable does: a BasePart tagged Interactable, read from its attributes as plain
-- data (part:GetAttributes()), so src/server/Interactions reads any part
-- alike. The kinds: talk (townsfolk, and any part without a Kind), sign, the field's finds
-- (pickup, chest and sparkle), craft (the forge), guild (the class board) and reveal (the lectern). A find gives a
-- material only, a BattleData.loot id; key items come from the story, through the part's Npc (Adventure/Quest). Each
-- player takes a pickup or a chest once unless it has a Respawn, and a sparkle again after its Respawn (SPARKLE by
-- default). Pure.
local BattleData = require(script.Parent.Parent.Battle.BattleData)
local Constants = require(script.Parent.Constants)
local Types = require(script.Parent.Types)

local INTERACTABLE_KINDS = Constants.INTERACTABLE_KINDS

local Interactable = {}

Interactable.KINDS = Constants.INTERACTABLE_KIND_LIST
Interactable.SPARKLE = Constants.SPARKLE_RESPAWN_SECONDS

local function text(value: unknown): string?
	return if type(value) == "string" and value ~= "" then value else nil
end

-- A number that is neither NaN nor infinite, or nil.
local function finite(value: unknown): number?
	return if type(value) == "number" and value == value and math.abs(value) ~= math.huge then value else nil
end

-- The part's attributes as { kind, title, message, action, npc, item, count, requires, respawn }. A missing or
-- unknown Kind reads as talk, an empty string as nil, Count as a whole number of at least 1 (1 by default) and
-- Respawn as seconds above 0 or nil. A reveal without an Npc is the lectern.
function Interactable.read(attributes: unknown): Types.InteractableSpec
	local fields: Types.Fields = if type(attributes) == "table" then attributes :: Types.Fields else {}
	local named = fields[Constants.KIND_ATTRIBUTE]
	local kind = if type(named) == "string" and Constants.ACTION_OF_KIND[named] then named else INTERACTABLE_KINDS.TALK
	local count = finite(fields[Constants.COUNT_ATTRIBUTE])
	local respawn = finite(fields[Constants.RESPAWN_ATTRIBUTE])
	return {
		kind = kind,
		title = text(fields[Constants.TITLE_ATTRIBUTE]),
		message = text(fields[Constants.MESSAGE_ATTRIBUTE]),
		action = text(fields[Constants.ACTION_ATTRIBUTE]) or Constants.ACTION_OF_KIND[kind],
		npc = text(fields[Constants.NPC_ATTRIBUTE])
			or (if kind == INTERACTABLE_KINDS.REVEAL then Constants.SPEAKERS.LECTERN else nil),
		item = text(fields[Constants.ITEM_ATTRIBUTE]),
		count = if count and count >= 1 then math.floor(count) else 1,
		requires = text(fields[Constants.REQUIRES_ATTRIBUTE]),
		respawn = if respawn and respawn > 0 then respawn else nil,
	}
end

-- A Message as pages, one for each paragraph (a blank line between two), each trimmed; none for no message.
function Interactable.pages(message: unknown): { string }
	local pages = {}
	if type(message) == "string" then
		for paragraph in (message .. "\n\n"):gmatch("(.-)\n%s*\n") do
			local page = paragraph:match("^%s*(.-)%s*$")
			if page and page ~= "" then
				table.insert(pages, page)
			end
		end
	end
	return pages
end

-- What a find gives, { item, count }: a pickup, chest or sparkle whose Item is a material. Else nil.
function Interactable.gives(spec: Types.InteractableSpec): Types.BagEntry?
	if Constants.EMPTY_PAGE_OF_KIND[spec.kind] and spec.item and BattleData.loot[spec.item] then
		return { item = spec.item, count = spec.count }
	end
	return nil
end

-- Whether a find gives to a player who took it at `takenAt` (nil: never), at `now` (seconds on the same clock): a
-- sparkle once its Respawn has passed (SPARKLE without one), a pickup or a chest only once unless it has a Respawn.
function Interactable.ready(spec: Types.InteractableSpec, takenAt: number?, now: number): boolean
	if takenAt == nil then
		return true
	end
	local respawn = spec.respawn or (if spec.kind == INTERACTABLE_KINDS.SPARKLE then Interactable.SPARKLE else nil)
	return respawn ~= nil and now - takenAt >= respawn
end

-- The page that says what the player takes from a find.
function Interactable.foundPage(found: Types.BagEntry): string
	local loot = BattleData.loot[found.item]
	return string.format(Constants.FOUND_PAGE_FORMAT, if loot then loot.name else found.item, found.count)
end

-- The page a find says when it has nothing left for this player, or "" for a kind that is not a find.
function Interactable.emptyPage(spec: Types.InteractableSpec): string
	return Constants.EMPTY_PAGE_OF_KIND[spec.kind] or ""
end

return Interactable
