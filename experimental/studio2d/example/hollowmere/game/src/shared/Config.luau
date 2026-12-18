-- The numbers that tune Hollowmere. Distances are in cells, times in seconds, and hearts in
-- half hearts unless a name says otherwise.
local Constants = require(script.Parent.Constants)

local EFFECTS = Constants.EFFECTS
local MONSTERS = Constants.MONSTERS
local SWORDS = Constants.SWORDS

local VILLAGE = "map-rpg-village"
local HOUSE = "map-rpg-house"
local WOODS = "map-rpg-woods"
local CAVE = "map-rpg-cave"

return {
	build = "0.2.0",

	maps = {
		village = VILLAGE,
		house = HOUSE,
		woods = WOODS,
		cave = CAVE,
	},
	mapNames = {
		[VILLAGE] = "Hollowmere",
		[HOUSE] = "Elder Maren's House",
		[WOODS] = "Whisperwood",
		[CAVE] = "The Hollow",
	},
	-- Spawn used when a player faints on that map.
	checkpoints = {
		[VILLAGE] = "start",
		[HOUSE] = "from-village",
		[WOODS] = "from-village",
		[CAVE] = "from-woods",
	},

	-- The server runs its game tick each time this much time has passed, and never steps
	-- the game by more than maxStep at once. It reports the tick's cost every reportEvery ticks.
	tick = { maxStep = 0.25, reportEvery = 50 },

	player = {
		hearts = 6,
		invulnerable = 1,
		respawnDelay = 2.5,
		respawnInvulnerable = 2,
		potionHeal = 4,
		startPotions = 1,
		halvesPerHeart = 2,
		-- An effect on a player shows this far above their feet.
		effectHeight = 0.6,
	},
	-- Total XP needed for level 2, 3, 4, ...
	levels = { 10, 25, 45, 70, 100, 140 },
	heartLevels = { [3] = true, [5] = true },
	swords = {
		[SWORDS.WOOD] = { damage = 1, name = "Wooden Sword" },
		[SWORDS.STEEL] = { damage = 2, name = "Steel Sword" },
	},
	attack = {
		cooldown = 0.35,
		-- The wait after a swing with no sword, so the reminder does not repeat on every press.
		unarmedCooldown = 2,
		reach = 0.8,
		radius = 0.95,
		-- The boss is larger, so a swing reaches it from farther away.
		bossRadiusBonus = 1,
		-- The slash effect shows this far above the point that the swing reaches.
		effectHeight = 0.3,
	},

	monsters = {
		[MONSTERS.SLIME] = { hp = 2, damage = 1, speed = 1.6, sight = 5, xp = 2, gold = { 1, 2 } },
		[MONSTERS.SHROOMLING] = { hp = 3, damage = 1, speed = 1.3, sight = 5, xp = 3, gold = { 1, 3 } },
		[MONSTERS.BAT] = { hp = 1, damage = 1, speed = 2.6, sight = 6, xp = 2, gold = { 1, 2 }, flies = true },
		[MONSTERS.SKELETON] = { hp = 4, damage = 2, speed = 1.8, sight = 6, xp = 5, gold = { 2, 4 } },
		[MONSTERS.SLIME_KING] = { hp = 24, damage = 2, speed = 0, sight = 14, xp = 40, gold = { 0, 0 } },
	},
	monster = {
		tick = 0.1,
		respawn = 20,
		contact = 0.75,
		-- A monster that chases stops this fraction of the contact distance from its target.
		chaseStop = 0.8,
		attackCooldown = 0.9,
		hurtTime = 0.3,
		leash = 7,
		wander = 3,
		-- A monster walks home when it is this much farther from home than its wander distance.
		homeSlack = 0.5,
		-- Speed as a fraction of the monster's own speed.
		homeSpeed = 0.7,
		wanderSpeed = 0.45,
		-- Each wander leg is a rest with this chance. It lasts wanderMinTime and up to
		-- wanderExtraTime more.
		wanderRestChance = 0.4,
		wanderMinTime = 0.8,
		wanderExtraTime = 1.6,
		knockback = 0.8,
		recoil = 0.6,
		recoilRest = 0.5,
		radius = 0.35,
		-- The middle of a monster's body is this far above its pivot, which is at its feet.
		bodyHeight = 0.35,
		-- How far inside the map's edges a monster stays.
		margin = { side = 0.5, top = 0.6, bottom = 0.2 },
		-- Effects and drops show this far above the monster's feet.
		poofHeight = 0.3,
		hitHeight = 0.4,
		dropHeight = 0.2,
		-- A dropped heart lands this far to the right of the coins.
		heartDropOffset = 0.5,
	},
	boss = {
		hopEvery = 2.6,
		telegraph = 0.8,
		-- The landing shadow outlasts the telegraph by this much, so it is still there at the slam.
		shadowLinger = 0.1,
		slamRadius = 1.6,
		-- The boss hurts a player who stands this close, at most once in each touchCooldown.
		touchRadius = 1.1,
		touchCooldown = 0.8,
		-- Extra health for each player after the first, as a fraction of the boss's health.
		perPlayer = 0.5,
		-- The boss calls minionsPerSummon minions each time its health falls to one of these fractions.
		summonAt = { 2 / 3, 1 / 3 },
		minionsPerSummon = 2,
		-- The fight starts this long after a player enters, and resets when the arena stays empty.
		firstHopDelay = 1.5,
		emptyReset = 8,
		-- The arena, and the part of it where the boss may land.
		arena = { minX = 13, maxX = 27.5, maxY = 9.2 },
		landing = { minX = 14.5, maxX = 25.5, minY = 2, maxY = 8 },
		landingClearance = 0.6,
		-- Effects show this far above the boss's feet.
		poofHeight = 0.2,
	},
	shop = { potion = 10, steel = 40 },
	pickups = { radius = 0.8, life = 15, coin = { 1, 3 }, heart = 2, heartChance = 0.2 },
	-- How long each effect shows. An effect that is not listed shows for effectLifeDefault.
	effectLife = {
		[EFFECTS.HIT] = 0.35,
		[EFFECTS.POOF] = 0.5,
		[EFFECTS.SLASH] = 0.25,
		[EFFECTS.LEVEL] = 1.4,
		[EFFECTS.FIREWORK] = 1.6,
		[EFFECTS.SHADOW] = 1,
	},
	effectLifeDefault = 0.5,

	-- The villagers also say some of these counts in words (see server/DialogueLines.luau).
	quest = {
		slimesNeeded = 5,
		lanterns = 3,
		herbs = 3,
		crystals = 2,
		-- Rewards. The herb reward is in whole hearts, added to the player's maximum.
		chestGold = 25,
		chestPotions = 1,
		catPotions = 1,
		catGold = 15,
		herbHearts = 1,
		-- A player who carries the Sunstone this close to the plaza well ends the game.
		wellRadius = 2.4,
	},
	-- The fireworks over the plaza at the end: bursts of perBurst fireworks, every interval
	-- seconds, each at a random cell in the area.
	fireworks = {
		bursts = 5,
		perBurst = 3,
		interval = 0.8,
		life = 1.5,
		area = { x = 17, y = 6, width = 14, height = 7 },
	},

	-- How often the server tells each HUD what the interact key would do.
	promptEvery = 0.2,
	-- A player whose Studio2D runtime is too old is told so this long after they join, when
	-- the HUD can show it, and the notice stays for oldRuntimeNoticeTime.
	oldRuntimeNoticeDelay = 3,
	oldRuntimeNoticeTime = 10,
}
