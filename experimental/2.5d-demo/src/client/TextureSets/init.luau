-- What each lifetime may show, for TextureResidency.hold: the sprite characters and the images (effect sheets, the UI's
-- art, portraits) a scope keeps loaded. A set is read from what the place and the tables say, never listed by hand, so
-- a new class, townsperson, encounter, effect or portrait is held without a change here.
local CollectionService = game:GetService("CollectionService")
local Shared = game:GetService("ReplicatedStorage").GameShared
local BattleData = require(Shared.Battle.BattleData)
local BattleTypes = require(Shared.Battle.Types)
local Classes = require(Shared.Adventure.Classes)
local SharedConstants = require(Shared.Constants)
local SharedTypes = require(Shared.Types)
local Sprites = require(Shared.Sprites) :: SharedTypes.Sprites
local FieldEnemies = require(script.Parent.FieldEnemies)
local FxLibrary = require(script.Parent.FxLibrary)
local TextureResidencyTypes = require(script.Parent.TextureResidency.Types)
local UiKit = require(script.Parent.Battle.UiKit)
local Constants = require(script.Constants)

local TextureSets = {}

export type Set = TextureResidencyTypes.Set

-- Adds a name to a set's sprites, once, if it names a character of Sprites.json. The name is unchecked: an
-- attribute's value may be anything.
type Add = (name: unknown) -> ()

-- The character a sprite fights as: its battle sheets where it has them.
function TextureSets.battleSprite(sprite: string): string
	local battle = sprite .. SharedConstants.BATTLE_CHARACTER_SUFFIX
	return if Sprites.characters[battle] then battle else sprite
end

local function collector(): ({ string }, Add)
	local names: { string } = {}
	local seen: { [string]: boolean } = {}
	return names,
		function(name: unknown)
			if type(name) == "string" and Sprites.characters[name] and not seen[name] then
				seen[name] = true
				table.insert(names, name)
			end
		end
end

-- For the session: every class's character in the field and in battle (a player may pick any, and the rest follow, so
-- a follower appears with no cover the moment a class is picked), the character a player with no class draws as, and
-- the UI's art, busts and portraits (UiKit.images), which any panel or conversation may open on at any time.
function TextureSets.session(): Set
	local names, add = collector()
	add(Sprites.player)
	for _, class in Classes.list do
		add(class.actor)
		local unit = BattleData.units[class.unit]
		add(TextureSets.battleSprite(if unit and type(unit.sprite) == "string" then unit.sprite else class.actor))
	end
	return { sprites = names, images = UiKit.images() }
end

-- While the player is in a field area: its Models' SpriteCharacter names and the foes of every encounter in it as they
-- fight (a battle opens on the area's own stage); the books its FxLoop parts loop; and, where foes stand, the books a
-- foe shows in the field (FieldEnemies.BOOKS) and the battle's opening, which plays before any cover.
function TextureSets.area(area: Instance): Set
	local names, add = collector()
	local books: { string } = {}
	local foes = false
	for _, item in area:GetDescendants() do
		if item:IsA("Model") then
			add(item:GetAttribute(SharedConstants.SPRITE_CHARACTER_ATTRIBUTE))
			local encounter = BattleData.encounters[item:GetAttribute(SharedConstants.ENCOUNTER_ATTRIBUTE)]
			for _, unitName in if type(encounter) == "table" then encounter else {} do
				foes = true
				local unit = BattleData.units[unitName]
				if unit and type(unit.sprite) == "string" then
					add(TextureSets.battleSprite(unit.sprite))
				end
			end
		end
		local book = item:GetAttribute(SharedConstants.BOOK_ATTRIBUTE)
		if typeof(book) == "string" and CollectionService:HasTag(item, SharedConstants.FX_LOOP_TAG) then
			table.insert(books, book)
		end
	end
	if foes then
		for _, book in FieldEnemies.BOOKS do
			table.insert(books, book)
		end
		table.insert(books, Constants.BATTLE_INTRO_BOOK)
	end
	return { sprites = names, images = FxLibrary.images(books) }
end

-- During a battle: its fighters as they fight; the books their skills and counters cue (without them, the first Holy
-- Light of a run shows neither its ring nor its burst); the books any battle shows (FxLibrary.firstBooks); and the
-- results'. Each book's glow comes with it (FxLibrary.images).
function TextureSets.battle(state: BattleTypes.State): Set
	local names, add = collector()
	local books: { string } = {}
	local seen: { [string]: boolean } = {}
	local function book(name: string)
		if not seen[name] then
			seen[name] = true
			table.insert(books, name)
		end
	end
	for _, key in state.order do
		local unit = state.units[key]
		add(TextureSets.battleSprite(unit.sprite))
		local data = BattleData.units[unit.id]
		local skills = if data then table.clone(data.skills or {}) else {}
		if data and data.counter then
			table.insert(skills, data.counter)
		end
		for _, id in skills do
			local skill = BattleData.skills[id]
			for _, cue in (skill and skill.cues and skill.cues.fx) or {} do
				book(cue.book)
			end
		end
	end
	for _, name in FxLibrary.firstBooks() do
		book(name)
	end
	for _, name in Constants.RESULT_BOOKS do
		book(name)
	end
	return { sprites = names, images = FxLibrary.images(books) }
end

return TextureSets
