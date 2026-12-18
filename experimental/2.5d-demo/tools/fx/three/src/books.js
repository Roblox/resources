// The flipbooks the game plays. shoot.mjs --bake NAME draws one book's frames, then tools/fx/flipbooks.py
// packs them into art/fx/<name>.png and src/shared/FxArt.json.
//
// A book draws some layers (userData.layer) of one effect alone, over a span of the effect's time in
// seconds, as the field camera of ViewConfig.json sees them. The frame is `size` studs wide and tall, on an
// orthographic camera. `offset` is the frame's middle from the effect's origin, in studs to the screen's
// right and up, as BillboardGui.StudsOffset takes it. The bake seats the frame on the pixel lines (bake.js
// `seat`): it moves the middle by half a pixel or less, so that the frame's edges lie whole art pixels from the
// origin and the book's pixels draw on the pixels of the sprite it plays on; the packer fails a book that is
// not seated. The frame must hold all of the layers' light: the packer fails a book that touches its frame's
// edge. `brightness` is the BillboardGui's Brightness; over 1, the book can bloom.
//
// A "pixel" book is pixel art. Its size in studs becomes whole art pixels (tools/fx/pixel.json), and the
// packer quantizes each frame to the effect's ramp. With `outline` k, the packer gives ramp colour k to each
// solid pixel next to a clear pixel, so the silhouette keeps a 1-pixel outline when a thin tip drops out.
// A "soft" book keeps smooth alpha (a glow, for bloom).
// The effect of a "loop" book must repeat over the span, because the packer fails a loop that does not
// close. `glow` names the soft book that the game plays behind this one, on the same clock.
//
// The battle's books (effects/slash.js and the others) draw their own rims, so they set no `outline`.
// Directional books are drawn for the hero striking toward the screen's left; the game mirrors them for
// enemies. Each book's origin is the ground under whoever it plays on, unless its comment names a point:
// "at the contact" (where a blow lands), "at the tip" (a weapon's point) or "at the middle" (an object
// that the game moves). A book whose cue names a point of the sprite (`point` in BattleData, from
// BattlePoses.json `points`) has that point as its origin, and needs no offset to reach it.
//
// A `screen` book is drawn over the view, not in the world: its frame is the screen (16:9) or a square that
// the game centres on a point and scales. A `floor` book lies on the ground or on water: it is drawn straight
// down onto a frame whose top points away from the camera, and the game shows it on a SurfaceGui flat there,
// so the camera's own view foreshortens it; its size and offset are studs on the ground. `camera` names the
// camera it plays under, for its previews: the field camera, or "battle".
const LAMP = { period: 1.2, seed: 7 };
// A campfire and its embers (effects/lamp.js createCampfire).
const CAMPFIRE = { fire: true, period: 1, embersPeriod: 2 };

// A pixel book and its soft glow partner, `<name>_glow`, on the same clock. The glow's frame is `grow`
// studs larger each way; `brightness` is the glow's (1: a glow over 1 blooms into a white blot). A BillboardGui blends
// a soft book by its alpha, so a glow is light only while it stays clear: `cap` is the alpha it bends toward and never
// reaches (effects/cap.js; alpha up to 0.28 stays as drawn), and `deepen` (0 to 1) takes its colour a step deeper than
// its core where it is strong, so it tints and does not whiten. `cap` 0 leaves the glow as drawn (the field's loops).
const GLOW_CAP = 0.45;
const GLOW_DEEPEN = 0.5;
function withGlow(name, book, { grow = 1.2, brightness = 1, cap = GLOW_CAP, deepen = GLOW_DEEPEN } = {}) {
	const { glow: _, ...rest } = book;
	const options = cap > 0 ? { ...rest.options, glowCap: { alpha: cap, deepen } } : rest.options;
	return {
		[name]: { ...rest, glow: `${name}_glow` },
		[`${name}_glow`]: { ...rest, options, layers: ["glow"], look: "soft", size: book.size.map((s) => Number((s + grow).toFixed(2))), brightness },
	};
}

// The field's sunbeams, their pools and the motes that drift in them share one cluster of shafts
// (effects/world.js), at one origin: the ground under the shafts' feet. At brightness 1.5 the bloom turns the beams
// into a glaring sun spot over the tree line, so each shaft is warm light at alpha 0.16 at most and brightness 1: it
// warms what it covers and never blooms or greys it.
const SUNBEAMS = { period: 6, size: [24, 18], offset: [-3.2, 8.8] };
const MOTES = { period: 5, size: [10, 8], offset: [-1.2, 4.0] };
// The field's god rays: a 1024 sheet holds 6 of their frames at this size.
const GOD_RAYS = { period: 4.8, size: [36, 28], offset: [-4.6, 13.8] };
// The sparkly spot (effects/world.js createSparkleSpot), through the creek sparkle's effect.
const SPOT = { spot: true, period: 2.4, height: 0.5 };

const fx = (effect) => ({ effect, options: {}, look: "pixel", mode: "oneshot", brightness: 1 });
// The elements whose blows have their own colours besides the fighter's steel (effects/impact.js HIT_RAMPS), and a
// book with its glow for each: `<name>_<element>`.
const HIT_ELEMENTS = ["arrow", "arcane", "holy", "fire"];
const elementBooks = (name, book, glow) => Object.assign({}, ...HIT_ELEMENTS.map((element) => withGlow(`${name}_${element}`, book(element), glow)));
const slash = (style) => ({ ...fx("slash"), options: { style } });

export const BOOKS = {
	// The flame in an iron street lamp's glass head, 0.6 studs tall.
	lamp_flame: { effect: "lamp", options: LAMP, layers: ["flame"], look: "pixel", outline: 0, size: [0.9, 1.0], offset: [0, 0.3], span: [0, LAMP.period], frames: 12, mode: "loop", brightness: 1, glow: "lamp_glow" },
	// Its warm halo, about 2.5 studs across, around the flame's middle.
	lamp_glow: { effect: "lamp", options: LAMP, layers: ["glow"], look: "soft", size: [3.4, 3.4], offset: [0, 0.26], span: [0, LAMP.period], frames: 12, mode: "loop", brightness: 1 },
	// The street lamp's light on the cobbles under it, a floor book at the ground under the lamp, 3 studs out.
	lamp_pool: { effect: "lamp", options: LAMP, layers: ["pool"], look: "soft", size: [6.4, 6.4], offset: [0, 0], span: [0, LAMP.period], frames: 12, mode: "loop", brightness: 1, floor: true },
	// A campfire (effects/lamp.js, through the lamp's effect), at the ground at the fire's middle: three licking tongues
	// and two flicks on charred logs, up to 1.5 studs tall (their torn tips rise to 2), and its warm halo on the same clock.
	campfire: { effect: "lamp", options: CAMPFIRE, layers: ["fire"], look: "pixel", size: [1.8, 2.5], offset: [0, 1.1], span: [0, CAMPFIRE.period], frames: 12, mode: "loop", brightness: 1, glow: "campfire_glow" },
	campfire_glow: { effect: "lamp", options: CAMPFIRE, layers: ["glow"], look: "soft", size: [3.4, 2.8], offset: [0.03, 1.15], span: [0, CAMPFIRE.period], frames: 12, mode: "loop", brightness: 1 },
	// Its embers, sparks that rise 1.5 to 2.5 studs and drift right, a few at a time, at the same point (a forge's
	// hearth plays them alone).
	embers: { effect: "lamp", options: CAMPFIRE, layers: ["embers"], look: "pixel", size: [2.0, 3.6], offset: [0.25, 1.9], span: [0, CAMPFIRE.embersPeriod], frames: 24, mode: "loop", brightness: 1, glow: "embers_glow" },
	embers_glow: { effect: "lamp", options: CAMPFIRE, layers: ["embersGlow"], look: "soft", size: [2.6, 4.2], offset: [0.25, 1.9], span: [0, CAMPFIRE.embersPeriod], frames: 24, mode: "loop", brightness: 1 },
	// The firelight on the ground round it, a floor book at the same point, 2.5 studs out.
	fire_pool: { effect: "lamp", options: CAMPFIRE, layers: ["pool"], look: "soft", size: [5.4, 5.4], offset: [0, 0], span: [0, CAMPFIRE.period], frames: 12, mode: "loop", brightness: 1, floor: true },

	// The melee cuts (effects/slash.js), each at the target's middle (BattleActors.anchor, 1.8 studs over its feet,
	// where the battle plays a cue without `feet`): do not give their cues `feet`. A `_floor` book lies on the
	// ground at the target's feet from the hit (its cue is the hit's time, with the hit's `hit`). The hero's combo: a
	// cut down to the left, the larger rising cut back, the wide finisher and its shockwave. Each hits 0.05 s after
	// its cue.
	...withGlow("slash_1", { ...slash("slash_1"), layers: ["arc", "sparks"], size: [10.0, 9.6], offset: [-0.6, -0.2], span: [0.012, 0.237], frames: 11 }, { grow: 2, brightness: 1 }),
	...withGlow("slash_2", { ...slash("slash_2"), layers: ["arc", "sparks"], size: [11.0, 9.6], offset: [-0.6, 0], span: [0.012, 0.246], frames: 11 }, { grow: 2, brightness: 1 }),
	...withGlow("slash_3", { ...slash("slash_3"), layers: ["arc", "sparks"], size: [13.4, 9.0], offset: [-0.3, -0.3], span: [0.012, 0.25], frames: 12 }, { grow: 2, brightness: 1 }),
	slash_3_floor: { ...slash("slash_3_floor"), layers: ["ring"], size: [7.6, 7.6], offset: [0, 0], span: [0.008, 0.3], frames: 10, floor: true, camera: "battle" },
	// Heavy Cleave: the crescent speeds down into the ground just short of the target, slamming 0.095 s after its
	// cue (the hit: its cue belongs at 0.855); the ground cracks, dust rolls out, and cleave_floor's shockwave runs.
	...withGlow("cleave", { ...slash("cleave"), layers: ["arc", "sparks", "ground", "dust"], size: [9.0, 10.0], offset: [0.1, 1.2], span: [0.015, 0.48], frames: 14 }, { brightness: 1 }),
	cleave_floor: { ...slash("cleave_floor"), layers: ["ring"], size: [8.4, 8.4], offset: [-0.25, 0], span: [0.008, 0.36], frames: 11, floor: true, camera: "battle" },
	// Dash Strike: the X through the target, whose crossing bursts 0.115 s after its cue (the hit: its cue belongs at
	// 0.305), and the speed left behind the runner, one shot on the runner (not "between").
	...withGlow("dash_x", { ...slash("dash_x"), layers: ["arc", "sparks", "flash"], size: [9.4, 9.0], offset: [0, 0], span: [0.012, 0.33], frames: 13 }, { grow: 2, brightness: 1 }),
	...withGlow("dash_streak", { effect: "dashStreak", options: {}, layers: ["streak"], look: "pixel", mode: "oneshot", brightness: 1, size: [6.6, 2.6], offset: [3.0, 0], span: [0.01, 0.27], frames: 9 }, { brightness: 1 }),
	// The parry's counter: one quick rising gold cut (counter_big's back-cut; the knives play it too).
	...withGlow("counter_slash", { ...slash("counter_slash"), layers: ["arc", "sparks"], size: [10.0, 9.6], offset: [-0.4, 0], span: [0.01, 0.25], frames: 11 }, { grow: 2, brightness: 1 }),
	// Ember Slash, the hero's Magic cut.
	...withGlow("ember_slash", { ...slash("ember_slash"), layers: ["arc", "sparks"], size: [9.0, 9.0], offset: [-0.4, 0.2], span: [0.012, 0.44], frames: 12 }, { brightness: 1 }),
	// The goblin's crude heavy cut, on the hero (drawn toward the left like the rest; the game mirrors it).
	...withGlow("goblin_slash", { ...slash("goblin_slash"), layers: ["arc", "sparks"], size: [9.0, 9.0], offset: [-0.6, -0.4], span: [0.012, 0.34], frames: 11 }, { brightness: 1 }),

	// Hits, at the contact: the hero's blow landing on a foe (frame 0, the impact, is what its hitstop holds; drawn
	// for a blow toward the screen's left), a foe's blow on a hero (orange-red; the game mirrors it, as a foe's), the
	// Perfect hit's spray and a knife's metal spark.
	// Each in the colours of what struck (effects/impact.js HIT_RAMPS): hit_spark is the fighter's blade (steel: white,
	// ice and sky over a steel-blue edge), and hit_spark_<element> the others' (HIT_ELEMENTS: arrow pale gold, arcane
	// violet, holy cream-gold, fire ember), so that no element's own colour is lost under one orange spray.
	...withGlow("hit_spark", { ...fx("hitSpark"), options: { element: "steel" }, layers: ["burst"], size: [11.6, 9.0], offset: [-1.6, 0.4], span: [0.008, 0.25], frames: 11 }, { grow: 3, brightness: 1 }),
	...elementBooks("hit_spark", (element) => ({ ...fx("hitSpark"), options: { element }, layers: ["burst"], size: [11.6, 9.0], offset: [-1.6, 0.4], span: [0.008, 0.25], frames: 11 }), { grow: 3, brightness: 1 }),
	...withGlow("hit_foe", { ...fx("hitSpark"), options: { foe: true }, layers: ["burst"], size: [11.0, 9.0], offset: [-1.4, 0.4], span: [0.008, 0.27], frames: 11 }, { grow: 3, brightness: 1 }),
	// The Perfect's sharp spark layer at the contact, along the blow (effects/impact.js; played with hit_spark and
	// perfect_burst): thin spikes on frames 0 and 1, sparks out to 3 studs, embers to 0.4 s.
	...withGlow("hit_crit", { ...fx("hitCrit"), layers: ["burst"], size: [14.0, 11.0], offset: [-2.0, 0.4], span: [0.008, 0.26], frames: 11 }, { grow: 3, brightness: 1 }),
	knife_hit: { ...fx("knifeHit"), layers: ["spark"], size: [1.9, 1.9], offset: [0, 0], span: [0.014, 0.2], frames: 8 },
	// The parry's clang, at the parrier's middle (the blades meet 0.45 studs toward the attacker, drawn on the
	// screen's left): a white-cyan X of crossed blades 3 studs across, held by the parry's hitstop, and electric
	// crackle forking out of it (effects/perfect.js; parry_burst is its core, ring and splinters).
	...withGlow("parry_flash", { ...fx("perfectBurst"), options: { kind: "clang" }, layers: ["flash"], size: [5.2, 4.8], offset: [-0.55, 0.1], span: [0.006, 0.22], frames: 8 }, { brightness: 1 }),
	// Glints: a Perfect timing, at the point the game names; and an enemy's wind-up tell, at its middle (its anchor,
	// where the battle plays the cue), drawn at the club it holds raised behind its head in the wind-up pose, 0.8 studs
	// back and 1.95 up (effects/impact.js createGlint; the game mirrors it for a foe, so the star lands over its back).
	...withGlow("perfect_glint", { ...fx("perfectGlint"), layers: ["glint"], size: [1.5, 1.5], offset: [0, 0], span: [0.008, 0.27], frames: 8 }, { grow: 0.8, brightness: 1 }),
	...withGlow("glint", { ...fx("glint"), layers: ["glint"], size: [3.2, 3.0], offset: [0.8, 1.85], span: [0.008, 0.325], frames: 12 }, { grow: 1.2, brightness: 1 }),
	// The Break's glass, at the target's middle: cracks of light, then ten glass shards that burst apart, tumble,
	// bounce and blink out (effects/perfect.js); shards only, no whole shield.
	...withGlow("break_shatter", { ...fx("perfectBurst"), options: { kind: "breakShield" }, layers: ["shards"], size: [5.3, 5.3], offset: [0, -0.3], span: [0.005, 0.5], frames: 13 }, { brightness: 1 }),
	// A shield hit short of Break, at the point the game names (the foe's shield mark, at about scale 0.6): cracks of
	// light, then glass chips that spring off along the blow and fall (effects/perfect.js); no shield of its own.
	...withGlow("shield_chip", { ...fx("perfectBurst"), options: { kind: "chip" }, layers: ["chip"], size: [2.8, 2.4], offset: [-0.35, 0.0], span: [0.016, 0.2189], frames: 6 }, { grow: 0.8, brightness: 1 }),
	// A dodge (effects/perfect.js), at the dodger's middle, 1.8 studs over its feet, where the dodge reaction and the
	// Flee cue play it, for a dodger that leaps back to the right: three tall crescents of blue wind swept round the
	// body with the leap (4.5 studs tall), speed streaks pulled after it and ice glints where it stood. Its glow is the
	// wind's (brightness 1). Its dust is its own book, dodge_dust_feet, on the same clock at the dodger's feet
	// (BattleActors.feet): puffs kicked toward the attacker along the ground, pebbles and skid marks.
	...withGlow("dodge_dust", { ...fx("perfectBurst"), options: { kind: "dodge", part: "wind" }, layers: ["dust"], size: [7.6, 5.4], offset: [0.0, 0.7], span: [0.008, 0.3068], frames: 10 }, { brightness: 1 }),
	dodge_dust_feet: { ...fx("perfectBurst"), options: { kind: "dodge", part: "dust", ground: 0 }, layers: ["dust"], size: [5.0, 2.4], offset: [-0.8, 0.8], span: [0.008, 0.34], frames: 11 },
	// The goblin's push-off, one shot on the goblin (never "between"): its origin is the goblin's middle, where the
	// battle's cues play, 1.8 studs over its feet.
	goblin_dust: { ...fx("goblinDust"), layers: ["dust"], size: [5.0, 2.4], offset: [0.9, -1.0], span: [0.008, 0.24], frames: 9 },
	// An enemy defeated, at its feet.
	ko_poof: { ...fx("koPoof"), layers: ["poof"], size: [3.8, 4.4], offset: [0, 1.6], span: [0.006, 0.56], frames: 14 },
	// The throwing knife, spinning, at its middle (the game moves it).
	knife: { ...fx("knife"), options: { period: 0.24 }, layers: ["knife"], size: [2.1, 2.1], offset: [0, 0], span: [0, 0.24], frames: 8, mode: "loop" },

	// The goblin mage's fire. The Fireball in flight, at its middle (the game moves it; drawn flying toward
	// the left, its tail to the right), and its explosion at the point it strikes (the target's middle: the small
	// one of effects/mage.js's fireBlast, reached through mageCharge's `spell`; see fire_burst_big).
	...withGlow("fireball", { ...fx("fireball"), options: { period: 0.4 }, layers: ["ball"], size: [2.5, 1.5], offset: [0.5, 0], span: [0, 0.4], frames: 10, mode: "loop" }),
	...withGlow("fire_burst", { ...fx("mageCharge"), options: { spell: "fireBlast", ground: -1.8, chest: 0, scale: 0.72 }, layers: ["fire"], size: [6.2, 4.8], offset: [0, 0.1], span: [0.006, 0.7], frames: 20 }, { brightness: 1 }),
	// Rain Fire's meteor, one shot at the target's feet (effects/fire.js): a ball of fire with a streak behind it
	// falls from about 6 studs up and strikes at 0.2 s, and bursts as fire_burst_big does, smaller: flame that
	// burns off by 0.5 s, smoke in three warm greys that rises and wears away by 0.8 s, embers and a soot scorch.
	...withGlow("rainfire_drop", { ...fx("rainfireDrop"), layers: ["fire"], size: [5.8, 8.6], offset: [0.1, 3.55], span: [0.006, 0.82], frames: 22 }),
	// The goblin mage's casting circle, on the ground under it while it charges a spell.
	...withGlow("mage_charge", { ...fx("mageCharge"), options: { period: 0.8 }, layers: ["circle"], size: [3.5, 2.5], offset: [0, 0.6], span: [0, 0.8], frames: 12, mode: "loop" }, { brightness: 1 }),

	// Healing, items and buffs (effects/magic.js), at the middle of whoever takes them: BattleActors.anchor, 1.8 studs
	// over its feet, where BattleFeedback plays heal and buff_up and the cues on the actor play potion_pop and war_cry
	// (do not give those cues `feet`); each lays its rings on the ground 1.8 studs below. buff_up is gold (attack
	// up); buff_up_res, the same in sky blue, is for a resistance buff (Mana Ward).
	...withGlow("heal", { ...fx("heal"), layers: ["heal"], size: [3.4, 4.6], offset: [0, -0.1], span: [0.008, 0.86], frames: 18 }, { brightness: 1 }),
	...withGlow("potion_pop", { ...fx("potionPop"), layers: ["bubbles"], size: [2.4, 3.4], offset: [0, 0.1], span: [0.008, 0.76], frames: 14 }, { grow: 0.8, brightness: 1 }),
	...withGlow("buff_up", { ...fx("buffUp"), layers: ["buff"], size: [2.6, 4.2], offset: [0, 0.1], span: [0.008, 0.58], frames: 14 }, { brightness: 1 }),
	...withGlow("buff_up_res", { ...fx("buffUp"), options: { stat: "res" }, layers: ["buff"], size: [2.6, 4.2], offset: [0, 0.1], span: [0.008, 0.58], frames: 14 }, { brightness: 1 }),
	...withGlow("war_cry", { ...fx("warCry"), layers: ["cry"], size: [5.0, 5.2], offset: [0, 0.1], span: [0.008, 0.56], frames: 14 }, { brightness: 1 }),
	// The level-up and the victory sparkles, at the hero's middle, where BattleClient plays them (in front of the
	// hero): the level-up's pillar is hollow, so the hero shows inside it.
	...withGlow("level_up", { ...fx("levelUp"), layers: ["level"], size: [3.8, 7.9], offset: [0, 1.6], span: [0.008, 0.78], frames: 14 }, { brightness: 1 }),
	...withGlow("victory_stars", { ...fx("victoryStars"), layers: ["stars"], size: [5.0, 5.0], offset: [0, 0.2], span: [0.008, 0.66], frames: 14 }, { brightness: 1 }),

	// Ambient loops for the field, at the ground in the middle of the patch they fill (10 by 6 studs).
	pollen: { ...fx("pollen"), options: { period: 4 }, layers: ["pollen"], size: [10, 6], offset: [0, 3.0], span: [0, 4], frames: 24, mode: "loop" },
	petals: { ...fx("petals"), options: { period: 3.2 }, layers: ["petals"], size: [10, 6], offset: [0, 3.0], span: [0, 3.2], frames: 24, mode: "loop" },

	// The battle's opening shatter, a screen book: 336 x 189 art pixels (16:9, the most that 14 frames fit on one
	// 1024 sheet: 5.7 screen pixels an art pixel at 1080p) over the whole view, at its middle. Cracks race over
	// the clear view; faceted dark glass covers all of it in frames 5 and 6 (shown 0.16 to 0.23 s in), where the game
	// can swap the field for the battle; then the shards break away and fall out of the view by 0.46 s, its end.
	battle_intro: { ...fx("battleIntro"), options: { size: [33.6, 18.9], cover: 0.18 }, layers: ["glass"], size: [33.6, 18.9], offset: [0, 0], span: [0.006, 0.46], frames: 14, screen: true },

	// Green Hills, the field (effects/world.js): loops, each with its origin named.
	// Butterflies round the flowers they visit, at the ground under them.
	butterflies: { ...fx("butterflies"), options: { period: 3 }, layers: ["butterflies"], size: [4.2, 2.8], offset: [0, 1.3], span: [0, 3], frames: 36, mode: "loop" },
	// Leaves falling about 6 studs from a tree, at the ground under it, where they land.
	leaves_fall: { ...fx("leaves"), options: { period: 4, top: 6.0 }, layers: ["leaves"], size: [4.4, 6.5], offset: [0, 3.05], span: [0, 4], frames: 32, mode: "loop" },
	// Foam at the foot of the brook's 8-stud fall, at the middle of the foot on the water; the glow is mist.
	...withGlow("waterfall_foam", { ...fx("waterfallFoam"), options: { period: 1, width: 8 }, layers: ["foam"], size: [9.0, 3.0], offset: [0, 0.9], span: [0, 1], frames: 12, mode: "loop" }, { brightness: 1, cap: 0 }),
	// The sun's glitter on still water, a floor book at the middle of the water: brief flashes along the sun's path.
	...withGlow("water_glints", { ...fx("waterGlints"), options: { period: 2 }, layers: ["glints"], size: [8.1, 4.1], offset: [0, 0], span: [0, 2], frames: 24, mode: "loop", floor: true }, { grow: 0.8, brightness: 0.9, cap: 0 }),
	// Smoke from a chimney (a soft book), at the chimney's top: its foot is the origin, and it shears away to the
	// right on the wind (the frame stands mostly right of the origin).
	chimney_smoke: { ...fx("chimneySmoke"), options: { period: 3 }, layers: ["smoke"], look: "soft", size: [5.0, 7.2], offset: [1.4, 3.4], span: [0, 3], frames: 24, mode: "loop" },
	// A campfire's thin smoke, lit orange from below, at the ground at the fire's middle (it leaves the flame's tips).
	campfire_smoke: { ...fx("chimneySmoke"), options: { period: 2, campfire: true }, layers: ["smoke"], look: "soft", size: [3.2, 5.0], offset: [0.7, 3.4], span: [0, 2], frames: 24, mode: "loop" },
	// Sunbeams through the tree line onto the ground (a soft book), at the ground under the shafts' feet: place it
	// behind the action, at the tree line, never in front of a building or the walk. Its pool on the ground there is
	// sun_pool, a floor book at the same point.
	sunbeams: { ...fx("sunbeams"), options: SUNBEAMS, layers: ["beams"], look: "soft", size: SUNBEAMS.size, offset: SUNBEAMS.offset, span: [0, SUNBEAMS.period], frames: 16, mode: "loop", brightness: 1 },
	sun_pool: { ...fx("sunbeams"), options: SUNBEAMS, layers: ["pool"], look: "soft", size: [11.6, 5.6], offset: [0.1, 0], span: [0, SUNBEAMS.period], frames: 8, mode: "loop", floor: true },
	// Motes drifting in the sunbeams' shafts, at the sunbeams' origin (they show only inside a shaft).
	...withGlow("dust_motes", { ...fx("dustMotes"), options: MOTES, layers: ["motes"], size: MOTES.size, offset: MOTES.offset, span: [0, MOTES.period], frames: 30, mode: "loop" }, { brightness: 1, cap: 0 }),
	// Gusts over the grass (a soft book), at the ground under the frame's middle.
	wind_streaks: { ...fx("windStreaks"), options: { period: 3 }, layers: ["wind"], look: "soft", size: [12, 3], offset: [0, 1.2], span: [0, 3], frames: 24, mode: "loop" },
	// A far flock crossing the sky, at the middle of its flight.
	birds: { ...fx("birds"), options: { period: 6 }, layers: ["birds"], size: [30, 5], offset: [0, 0], span: [0, 6], frames: 48, mode: "loop" },
	// The battle's ring under whoever acts, a floor book at its feet for the battle camera (effects/perfect.js): a
	// thin gold ring with four ticks that turn, its glow a soft line (brightness 0.8).
	...withGlow("turn_ring", { ...fx("perfectRingFloor"), options: { kind: "turn", period: 1.2 }, layers: ["ring"], size: [4.1, 5.7], offset: [0, 0], span: [0, 1.2], frames: 24, mode: "loop", floor: true, camera: "battle" }, { grow: 1.2, brightness: 0.8 }),
	// A field enemy's "!" as the hero comes near, one shot at the top of its head.
	goblin_alert: { ...fx("goblinAlert"), layers: ["alert"], size: [1.9, 2.3], offset: [0, 1.1], span: [0.008, 0.6], frames: 12 },
	// Green Hills' ambience (effects/world.js). God rays: the sunbeams' shafts half as large again for a tall tree
	// line (a soft book, alpha 0.2 at most, brightness 1), with a faint wide haze as its glow, at the ground under the
	// shafts' feet; sun_pool played at scale 1.5 lies under them.
	...withGlow("god_rays", { ...fx("godRays"), options: GOD_RAYS, layers: ["rays"], look: "soft", size: GOD_RAYS.size, offset: GOD_RAYS.offset, span: [0, GOD_RAYS.period], frames: 6, mode: "loop", brightness: 1 }, { brightness: 1, cap: 0 }),
	// Ripples where rocks break the creek, a floor book at its middle on the water.
	ripple_rings_floor: { ...fx("rippleRings"), options: { period: 2.5 }, layers: ["ripples"], size: [6.1, 6.1], offset: [0, 0], span: [0, 2.5], frames: 30, mode: "loop", floor: true },
	// Glints on the flowing creek, a floor book at its middle on the water; the flow runs toward +X.
	creek_sparkle: { ...fx("creekSparkle"), options: { period: 2.0 }, layers: ["sparkle"], size: [8.1, 4.1], offset: [0, 0], span: [0, 2.0], frames: 20, mode: "loop", floor: true },
	// The sparkly spot where something lies to pick up (effects/world.js; not the battle's `glint`, whose red rim
	// warns of a blow), at the ground under it: three cream and gold twinkles, a rising mote, then a rest. Its pool,
	// sparkle_pool, is a floor book at the same point.
	...withGlow("sparkle_spot", { ...fx("creekSparkle"), options: SPOT, layers: ["twinkle"], size: [1.6, 1.6], offset: [0, 0.6], span: [0, SPOT.period], frames: 48, mode: "loop" }, { grow: 0.6, brightness: 0.9, cap: 0 }),
	sparkle_pool: { ...fx("creekSparkle"), options: SPOT, layers: ["pool"], look: "soft", size: [1.3, 1.3], offset: [0, 0], span: [0, SPOT.period], frames: 12, mode: "loop", floor: true },
	// The sparkly spot blurred as the depth of field blurs the near bank (a soft book), for a spot in front of the focus.
	sparkle_spot_near: { ...fx("creekSparkle"), options: SPOT, layers: ["near"], look: "soft", size: [2.0, 2.0], offset: [0, 0.6], span: [0, SPOT.period], frames: 48, mode: "loop", brightness: 0.9 },
	// A gust of leaves and petals on the wind toward +X, one shot at the ground under its middle.
	leaf_gust: { ...fx("leafGust"), layers: ["gust"], size: [24.1, 8.1], offset: [0, 3.95], span: [0.008, 1.55], frames: 32 },
	// A wave of wind over tall grass, a soft book (brightness 1.3, so its pale blades lift off sunlit grass),
	// a loop at the ground under its middle.
	grass_ripple: { ...fx("grassRipple"), options: { period: 2.5 }, layers: ["wave"], look: "soft", size: [30, 6], offset: [0, 3], span: [0, 2.5], frames: 30, mode: "loop", brightness: 1.3 },

	// The battle, dialled up: bigger, brighter books, each still over in under a second.
	// A Perfect beat's hit (effects/perfect.js), at the target's middle, drawn for a blow toward the screen's
	// left: a gold four-point star on frames 0 (held by the hitstop) and 1, then two gold crescents that sweep out
	// round the target to 7 studs across (cut by the floor), hot streaks along the blow and gold embers. Its light is
	// saturated, not white: only its first frame's middle reaches the bloom (book 1, glow 1).
	...withGlow("perfect_burst", { ...fx("perfectBurst"), layers: ["burst"], size: [11.6, 9.4], offset: [-0.6, 0.9], span: [0.006, 0.56], frames: 16 }, { brightness: 1 }),
	// Its ring on the ground, a floor book at its middle under the target; its glow is the pool of light the hit
	// casts on the floor (brightness 0.8).
	...withGlow("perfect_ring_floor", { ...fx("perfectRingFloor"), layers: ["ring"], size: [10.1, 10.1], offset: [0, 0], span: [0.006, 0.42], frames: 12, floor: true, camera: "battle" }, { brightness: 0.8 }),
	// The parry's ring on the ground, a floor book at the parrier's feet (BattleActors.feet), with parry_burst: a cyan
	// ring that runs out from under the blades (0.55 studs toward the attacker) to 3.6 studs, where the burst's dome
	// meets the floor, and its glow a cool pool of light (brightness 0.8).
	...withGlow("parry_ring_floor", { ...fx("perfectRingFloor"), options: { kind: "parry" }, layers: ["ring"], size: [8.6, 8.6], offset: [-0.55, 0], span: [0.006, 0.36], frames: 11, floor: true, camera: "battle" }, { brightness: 0.8 }),
	// A heavy hit (a weakness), at the contact (effects/impact.js, as the rest of this group): hit_heavy in the fighter's
	// steel, hit_heavy_<element> in the others' colours, as hit_spark.
	...withGlow("hit_heavy", { ...fx("hitHeavy"), options: { element: "steel" }, layers: ["burst"], size: [14.0, 11.0], offset: [-2.2, 0.3], span: [0.008, 0.32], frames: 12 }, { grow: 3, brightness: 1 }),
	...elementBooks("hit_heavy", (element) => ({ ...fx("hitHeavy"), options: { element }, layers: ["burst"], size: [14.0, 11.0], offset: [-2.2, 0.3], span: [0.008, 0.32], frames: 12 }), { grow: 3, brightness: 1 }),
	// The parry's force, at the parrier's middle, for a blow from the screen's left (effects/perfect.js; played with
	// parry_flash): a white core under a stud across where the blades meet on frames 0 (held by the hitstop) and 1,
	// and round it from frame 0 a white-cyan shock ring outlined in deep blue (so it reads on a white robe), 2 studs
	// across on frame 0 and 7 by 0.1 s, thickest toward the attacker and cut by the floor into a dome, with electric
	// arcs on it, splinters of light and a needle spray thrown out with it, and ice glints where it breaks up. White
	// only in the core and the ring's first frames; glow 1.
	...withGlow("parry_burst", { ...fx("perfectBurst"), options: { kind: "parry" }, layers: ["flash"], size: [10.8, 9.0], offset: [-0.5, 1.25], span: [0.006, 0.43], frames: 13 }, { brightness: 1 }),
	// The Break's light, at the target's middle (effects/perfect.js): gold crescents and embers round the shield
	// that break_shatter breaks. BattleFeedback plays the two together (this at scale 1.1, that at 1.3); both burst
	// on their third frame.
	...withGlow("break_burst", { ...fx("perfectBurst"), options: { kind: "breakLight" }, layers: ["flash"], size: [9.1, 9.1], offset: [0, -0.3], span: [0.005, 0.62], frames: 16 }, { brightness: 1 }),
	// Speed lines and dust behind a runner going toward the screen's left, a loop at its feet.
	speed_lines: { ...fx("speedLines"), options: { period: 0.4 }, layers: ["lines"], size: [5.9, 3.3], offset: [2.3, 1.45], span: [0, 0.4], frames: 10, mode: "loop" },
	// The goblin mage's casting (effects/mage.js), in its spell's element: ember, for its fire. Its circle, a floor
	// book, at its middle on the ground under the mage, 5.2 studs across, its little flames standing upright on the
	// screen (so its frame reaches 4.9 studs into the ground's depth, where the far ring's flames stand); its glow
	// pools orange light on the ground round it.
	...withGlow("summon_circle_floor", { ...fx("summonCircleFloor"), options: { period: 2.0 }, layers: ["circle"], size: [7.7, 9.8], offset: [0, 0], span: [0, 2.0], frames: 20, mode: "loop", floor: true, camera: "battle" }, { grow: 0.8, brightness: 1 }),
	// It draws on (summon_circle_floor_in, 0.24 s: the rings trace round, the runes light in turn) before the loop,
	// and summon_circle_floor_out (0.16 s) flashes it and shrinks it into its core when the cast ends.
	...withGlow("summon_circle_floor_in", { ...fx("summonCircleFloor"), options: { stage: "in", life: 0.24 }, layers: ["circle"], size: [7.7, 9.8], offset: [0, 0], span: [0, 0.24], frames: 6, floor: true, camera: "battle" }, { grow: 0.8, brightness: 1 }),
	...withGlow("summon_circle_floor_out", { ...fx("summonCircleFloor"), options: { stage: "out", life: 0.16 }, layers: ["circle"], size: [7.7, 9.8], offset: [0, 0], span: [0, 0.16], frames: 5, floor: true, camera: "battle" }, { grow: 0.8, brightness: 1 }),
	// Its sigil, a disc turned toward the target, a stud beyond the staff's tip (the mage's middle is the
	// origin; the sigil stands 2.35 studs toward the target and 0.9 up): a loop while it charges, opened by
	// summon_sigil_in (0.16 s) and closed by summon_sigil_out (0.2 s, as the Fireball leaves).
	...withGlow("summon_sigil", { ...fx("summonSigil"), options: { period: 2.4 }, layers: ["sigil"], size: [2.9, 4.0], offset: [-2.35, 0.9], span: [0, 2.4], frames: 24, mode: "loop" }, { grow: 0.8, brightness: 1 }),
	...withGlow("summon_sigil_in", { ...fx("summonSigil"), options: { stage: "in", life: 0.16 }, layers: ["sigil"], size: [2.9, 4.0], offset: [-2.35, 0.9], span: [0, 0.16], frames: 5 }, { grow: 0.8, brightness: 1 }),
	...withGlow("summon_sigil_out", { ...fx("summonSigil"), options: { stage: "out" }, layers: ["sigil"], size: [3.4, 4.0], offset: [-2.75, 0.9], span: [0, 0.2], frames: 6 }, { grow: 0.8, brightness: 1 }),
	// Runes and sparks rising round it, clear of its body, at its feet.
	...withGlow("rune_motes", { ...fx("runeMotes"), options: { period: 2.0 }, layers: ["runes"], size: [4.1, 5.1], offset: [0, 2.45], span: [0, 2.0], frames: 40, mode: "loop" }, { brightness: 1 }),
	// The charge gathering at its staff's tip: its origin is the point `staff` of the goblin mage's sprite (its cue
	// names the point), and it gathers on the middle of the art pixel beside the point, half a pixel across and up,
	// as its frame of an odd count of pixels is seated. One shot of 0.85 s that ends in a flare and a ring as the
	// Fireball leaves.
	...withGlow("mage_charge_big", { ...fx("mageChargeBig"), options: { length: 0.85, tip: [0.05, 0.05] }, layers: ["vortex"], size: [2.7, 2.7], offset: [0, 0], span: [0, 0.85], frames: 21 }, { grow: 1.0, brightness: 1 }),
	// Its Fireball, dialled up (effects/fire.js): in flight, a loop at its middle (the game moves it; drawn
	// flying toward the left, its trail to the right). Its explosion (effects/mage.js fireBlast, through mageCharge's
	// `spell`), at the target's feet (not at the target's middle, as fire_burst: its scorch lies on the ground): a pale
	// gold star for two frames, a ball of shaded, outlined flame with a ring of fire and red-orange streak sparks that
	// burns off the target by 0.3 s, smoke that rises over its head and wears away by 0.6 s, embers that land and
	// smoulder, and a soot scorch clear of the target's feet.
	...withGlow("fireball_big", { ...fx("fireballBig"), options: { period: 0.4 }, layers: ["ball"], size: [5.8, 2.7], offset: [1.85, 0.05], span: [0, 0.4], frames: 10, mode: "loop" }),
	...withGlow("fire_burst_big", { ...fx("mageCharge"), options: { spell: "fireBlast", ground: 0, chest: 1.45 }, layers: ["fire"], size: [8.2, 6.2], offset: [0, 2.25], span: [0.006, 0.76], frames: 22 }, { brightness: 1 }),
	// The counter, dialled up (effects/slash.js): a huge gold cut with its afterimages, at the target's middle.
	// Frame 0 (held by the counter's hitstop, under its impact frame) is the whole cut and its end flash: a gold body
	// with a cream hairline on its outer edge, hollow where it is thick, so it never outshines the parry before it.
	...withGlow("counter_big", { ...slash("counter_big"), layers: ["arc", "sparks"], size: [13.6, 10.4], offset: [-0.3, 0.4], span: [0.01, 0.37], frames: 13 }, { brightness: 1 }),
	// Square screen books (effects/screen.js), pure white for the game to tint, at the point the game centres them
	// on. Focus lines that close in, thin and fade, one shot, a soft book 360 art pixels across (the largest frame the
	// bake draws; each line has a soft edge, so it draws smooth when scaled); an impact frame's star, 320 across, its
	// three frames 0.03 s apart inside the impact frame.
	focus_lines: { ...fx("focusLines"), options: { size: 36, life: 0.18 }, layers: ["lines"], look: "soft", size: [36, 36], offset: [0, 0], span: [0, 0.18], frames: 4, screen: true },
	impact_star: { ...fx("impactStar"), options: { size: 32, step: 0.045 }, layers: ["star"], size: [32, 32], offset: [0, 0], span: [0, 0.09], frames: 3, screen: true },
	// A judgement's flash at the screen's edges, a 16:9 soft screen book over the whole view, pure white for the game
	// to tint and stretch over the view (a parry's cyan): light floods in from the edges with streaks reaching toward
	// the middle, then pulls back to the edges and fades over 0.2 s; the middle stays clear. A glow, alpha 0.5 at most
	// (at the very edge, frame 0), so the game draws it at full strength (ImageTransparency 0) and tints it. Played on the wall clock
	// (a hitstop does not hold it), 30 frames a second.
	judge_edge: { ...fx("focusLines"), options: { kind: "edge", size: [19.2, 10.8], life: 0.24 }, layers: ["edge"], look: "soft", size: [19.2, 10.8], offset: [0, 0], span: [0, 0.2], frames: 6, screen: true },

	// The party's skills (effects/party.js), drawn toward the screen's left. A book on a unit has its origin
	// at the unit's middle, 1.8 studs over its feet (the battle's cues play there); a book that flies between
	// two units is a loop at its own middle (the game moves it); a floor book lies under the unit's feet.
	// The archer: an arrow, a fan of five, the Piercing Arrow, a hit, a pierce, the rain, the bow's charge
	// (at the bow, 1 stud toward the foes) and Hawk Eye.
	...withGlow("arrow_shot", { ...fx("arrows"), options: { period: 0.2, frames: 6, tips: [[-0.7, 0, 0]], trails: [2.7] }, layers: ["arrows"], size: [5.1, 0.9], offset: [1.55, 0], span: [0, 0.2], frames: 6, mode: "loop" }, { brightness: 1 }),
	...withGlow("volley_arrows", { ...fx("arrows"), options: { period: 0.2, frames: 6, tips: [[-0.85, 0.05, 0], [-0.3, 0.6, 0.05], [0.2, -0.55, -0.05], [0.6, 1.15, 0.07], [0.0, -1.1, -0.07]], trails: [2.6, 2.2, 2.9, 2.4, 2.0], seed: 2 }, layers: ["arrows"], size: [6.7, 3.7], offset: [2.15, 0], span: [0, 0.2], frames: 6, mode: "loop" }, { brightness: 1 }),
	// Two more volleys of five, their arrows spread another way, so that a Volley's five hits need not repeat one image.
	...withGlow("volley_arrows_b", { ...fx("arrows"), options: { period: 0.2, frames: 6, tips: [[-0.95, -0.1, 0.02], [-0.2, 0.75, 0.06], [0.35, -0.7, -0.05], [0.65, 0.3, 0.02], [0.75, -1.2, -0.08]], trails: [2.4, 2.8, 2.1, 2.5, 2.3], seed: 5 }, layers: ["arrows"], size: [6.7, 3.7], offset: [2.15, 0], span: [0, 0.2], frames: 6, mode: "loop" }, { brightness: 1 }),
	...withGlow("volley_arrows_c", { ...fx("arrows"), options: { period: 0.2, frames: 6, tips: [[-0.75, 0.15, 0.01], [-0.35, -0.45, -0.03], [0.3, 0.75, 0.06], [0.6, -1.05, -0.07], [0.95, 1.2, 0.08]], trails: [2.2, 2.7, 2.4, 2.0, 2.6], seed: 8 }, layers: ["arrows"], size: [6.7, 3.7], offset: [2.15, 0], span: [0, 0.2], frames: 6, mode: "loop" }, { brightness: 1 }),
	...withGlow("piercing_arrow", { ...fx("piercingArrow"), options: { period: 0.2, frames: 6 }, layers: ["arrow"], size: [6.5, 1.5], offset: [1.65, 0], span: [0, 0.2], frames: 6, mode: "loop" }, { brightness: 1 }),
	...withGlow("arrow_hit", { ...fx("arrowHit"), layers: ["hit"], size: [7.8, 4.2], offset: [-1.6, -0.1], span: [0.008, 0.2409], frames: 9 }, { brightness: 1 }),
	...withGlow("pierce_burst", { ...fx("pierceBurst"), layers: ["pierce"], size: [7.3, 4.1], offset: [-0.55, 0], span: [0.006, 0.27], frames: 10 }, { brightness: 1 }),
	// Arrow Rain: its arrows land 0.1 to 0.27 s in, round the hit at 0.2 s.
	...withGlow("arrow_rain", { ...fx("arrowRain"), layers: ["rain"], size: [6.6, 6.8], offset: [0.5, 0.95], span: [0.008, 0.56], frames: 18 }, { brightness: 1 }),
	...withGlow("bow_charge", { ...fx("bowCharge"), options: { period: 0.5, bow: [-1.0, -0.2] }, layers: ["charge"], size: [3.3, 3.3], offset: [-1.0, -0.2], span: [0, 0.5], frames: 12, mode: "loop" }, { brightness: 1 }),
	// Hawk Eye; hawk_eye_aura_back is its far side (the wisps behind the archer), for a cue drawn behind it.
	...withGlow("hawk_eye_aura", { ...fx("hawkEyeAura"), layers: ["aura"], size: [3.7, 6.1], offset: [0, 0.7], span: [0.065, 0.74], frames: 24 }, { brightness: 1 }),
	hawk_eye_aura_back: { ...fx("hawkEyeAura"), layers: ["back"], size: [3.7, 6.1], offset: [0, 0.7], span: [0.065, 0.5706], frames: 18 },
	// The mage (effects/mage.js's spells, reached through magic.js's mageCharge `spell`): the Arcane Bolt and
	// its hit, Arcane Burst's orb and nova (arcane_burst_orb, arcane_burst_hit, for its cue in place of the
	// bolt's), the Frost Lance and its burst, Thunder (its frame reaches 18.6 studs over the target's middle, so
	// the bolt comes from above the view; it strikes the ground 0.065 s in, and the cue starts it 0.15 s before the
	// hit, so the strike shows 0.085 s early), its casting circle, the light at its staff's tip in the cast
	// pose (0.3 studs toward the foes and 2.1 up; mage_cast_glow_big at the cast_big pose's tip, 1.45 toward
	// the foes and 2.0 up, with motes rising round the mage) and Mana Ward.
	...withGlow("arcane_bolt", { ...fx("mageCharge"), options: { spell: "arcaneBolt", period: 0.3 }, layers: ["bolt"], size: [5.2, 1.8], offset: [1.2, 0], span: [0, 0.3], frames: 6, mode: "loop" }, { brightness: 1 }),
	...withGlow("arcane_hit", { ...fx("mageCharge"), options: { spell: "arcaneHit" }, layers: ["hit"], size: [6.4, 5.8], offset: [-0.4, 0], span: [0.008, 0.5], frames: 15 }, { brightness: 1 }),
	...withGlow("arcane_burst_orb", { ...fx("mageCharge"), options: { spell: "arcaneBolt", period: 0.3, big: true }, layers: ["bolt"], size: [6.6, 2.2], offset: [1.1, 0], span: [0, 0.3], frames: 6, mode: "loop" }, { brightness: 1 }),
	...withGlow("arcane_burst_hit", { ...fx("mageCharge"), options: { spell: "arcaneHit", big: true }, layers: ["hit"], size: [8.6, 7.2], offset: [-0.2, -0.1], span: [0.008, 0.6], frames: 17 }, { brightness: 1 }),
	...withGlow("frost_lance", { ...fx("mageCharge"), options: { spell: "frostLance", period: 0.3 }, layers: ["lance"], size: [5.6, 1.5], offset: [1.2, 0], span: [0, 0.3], frames: 6, mode: "loop" }, { brightness: 1 }),
	...withGlow("frost_burst", { ...fx("mageCharge"), options: { spell: "frostBurst" }, layers: ["frost"], size: [5.6, 5.6], offset: [0, 0], span: [0.006, 0.6], frames: 16 }, { brightness: 1 }),
	...withGlow("thunder_strike", { ...fx("mageCharge"), options: { spell: "thunderStrike" }, layers: ["thunder"], size: [4.6, 21.2], offset: [0, 8.0], span: [0.006, 0.5], frames: 15 }, { brightness: 1 }),
	// The mage's casting circle (effects/party.js's castCircleFloor, reached through prayerRingFloor's `circle`).
	...withGlow("arcane_circle_floor", { ...fx("prayerRingFloor"), options: { circle: "arcane", period: 1.2, glyphs: 8 }, layers: ["circle"], size: [6.3, 6.3], offset: [0, 0], span: [0, 1.2], frames: 24, mode: "loop", floor: true, camera: "battle" }, { brightness: 1 }),
	...withGlow("arcane_circle_floor_in", { ...fx("prayerRingFloor"), options: { circle: "arcane", period: 1.2, glyphs: 8, stage: "in" }, layers: ["circle"], size: [6.3, 6.3], offset: [0, 0], span: [0.008, 0.16], frames: 5, floor: true, camera: "battle" }, { brightness: 1 }),
	...withGlow("arcane_circle_floor_out", { ...fx("prayerRingFloor"), options: { circle: "arcane", period: 1.2, glyphs: 8, stage: "out" }, layers: ["circle"], size: [6.5, 6.5], offset: [0, 0], span: [0.006, 0.17], frames: 6, floor: true, camera: "battle" }, { brightness: 1 }),
	// mage_cast_glow_in gathers the light (0.3 s, then the loop holds it) and mage_cast_glow_out releases it as the
	// spell leaves (0.15 s, its flare in its first two frames); the _big books do the same at the cast_big pose's tip.
	...withGlow("mage_cast_glow", { ...fx("mageCharge"), options: { spell: "castGlow", period: 0.6, tip: [-0.3, 2.1] }, layers: ["cast"], size: [2.2, 2.2], offset: [-0.3, 2.1], span: [0, 0.6], frames: 12, mode: "loop" }, { brightness: 1 }),
	...withGlow("mage_cast_glow_in", { ...fx("mageCharge"), options: { spell: "castGlow", stage: "in", life: 0.3, tip: [-0.3, 2.1] }, layers: ["cast"], size: [2.8, 2.8], offset: [-0.3, 2.1], span: [0, 0.3], frames: 7 }, { brightness: 1 }),
	...withGlow("mage_cast_glow_out", { ...fx("mageCharge"), options: { spell: "castGlow", stage: "out", life: 0.15, tip: [-0.3, 2.1] }, layers: ["cast"], size: [3.2, 2.2], offset: [-0.8, 2.1], span: [0, 0.15], frames: 4 }, { brightness: 1 }),
	...withGlow("mage_cast_glow_big", { ...fx("mageCharge"), options: { spell: "castGlow", period: 0.6, tip: [-1.45, 1.97], big: true }, layers: ["cast"], size: [4.2, 5.6], offset: [-0.8, 0.55], span: [0, 0.6], frames: 12, mode: "loop" }, { brightness: 1 }),
	...withGlow("mage_cast_glow_big_in", { ...fx("mageCharge"), options: { spell: "castGlow", stage: "in", life: 0.3, tip: [-1.45, 1.97], big: true }, layers: ["cast"], size: [3.6, 3.6], offset: [-1.45, 1.97], span: [0, 0.3], frames: 7 }, { brightness: 1 }),
	...withGlow("mage_cast_glow_big_out", { ...fx("mageCharge"), options: { spell: "castGlow", stage: "out", life: 0.15, tip: [-1.45, 1.97], big: true }, layers: ["cast"], size: [4.0, 2.8], offset: [-2.05, 1.97], span: [0, 0.15], frames: 4 }, { brightness: 1 }),
	...withGlow("mana_ward_aura", { ...fx("mageCharge"), options: { spell: "manaWard" }, layers: ["ward"], size: [3.6, 5.2], offset: [0, 0.15], span: [0.008, 1.0], frames: 16 }, { brightness: 1 }),
	// The cleric: its mace, healing, Prayer (a floor book under the party), the holy pillar and its hit,
	// Blessing (its shield 0.9 studs toward the foes), revival, and its sanctuary circle (the casting circle in
	// gold with a twelve-point star, a floor book under the cleric).
	...withGlow("mace_hit", { ...fx("maceHit"), layers: ["hit"], size: [6.0, 5.8], offset: [-0.3, -0.1], span: [0.008, 0.3], frames: 11 }, { brightness: 1 }),
	// Heal's light peaks 0.15 s after its cue (0.18 s of its effect), the heal; heal_light_back is its far side, for a
	// cue drawn behind the ally.
	...withGlow("heal_light", { ...fx("healLight"), layers: ["heal"], size: [4.1, 6.5], offset: [0, 0.85], span: [0.03, 0.74], frames: 24 }, { brightness: 1 }),
	heal_light_back: { ...fx("healLight"), layers: ["back"], size: [4.1, 6.5], offset: [0, 0.85], span: [0.03, 0.5625], frames: 18 },
	// Prayer's ring under each ally, 1.55 studs across (the party stands about 2.6 studs apart); it flares at 0.2 s, the heal.
	...withGlow("prayer_ring_floor", { ...fx("prayerRingFloor"), layers: ["prayer"], size: [4.5, 4.5], offset: [0, 0], span: [0.006, 0.58], frames: 18, floor: true, camera: "battle" }, { brightness: 1 }),
	// Prayer's upright light on each ally, on prayer_ring_floor's clock (the heal at 0.2 s).
	...withGlow("prayer_light", { ...fx("prayerRingFloor"), options: { light: true }, layers: ["light"], size: [2.9, 5.1], offset: [0, 0.55], span: [0.006, 0.58], frames: 18 }, { brightness: 1 }),
	// Holy Light, after the reference's (effects/party.js): holy_pillar is its ring, a thin gold ring 5 studs across
	// that sweeps in round the foe with drifting embers, flashes at 0.3 s, the hit (its cue starts it 0.3 s before
	// the hit), and opens out and breaks by 0.62 s; holy_burst, cued at the hit, is a white-gold burst with a shaft
	// from above for its first two frames, then streak sparks flung out up to 4.3 studs, away from the caster.
	...withGlow("holy_pillar", { ...fx("holyPillar"), layers: ["pillar"], size: [8.2, 8.4], offset: [0, 0.4], span: [0.006, 0.58], frames: 18 }, { brightness: 1 }),
	...withGlow("holy_burst", { ...fx("holyBurst"), layers: ["burst"], size: [10.4, 9.6], offset: [-0.3, 0.3], span: [0.006, 0.42], frames: 14 }, { brightness: 1 }),
	// Blessing lands at 0.16 s; blessing_aura_back is the far half of its ground ring, for a cue drawn behind the ally.
	...withGlow("blessing_aura", { ...fx("blessingAura"), layers: ["bless"], size: [4.1, 5.5], offset: [-0.3, 0.3], span: [0.008, 0.88], frames: 26 }, { brightness: 1 }),
	blessing_aura_back: { ...fx("blessingAura"), layers: ["back"], size: [4.1, 5.5], offset: [-0.3, 0.3], span: [0.008, 0.5312], frames: 16 },
	// Revival's column bursts at 0.3 s, the revival (its cue at 1.0, the hit at 1.3).
	...withGlow("revive_feathers", { ...fx("reviveFeathers"), layers: ["revive"], size: [4.3, 6.7], offset: [0, 1.0], span: [0.008, 1.15], frames: 30 }, { brightness: 1 }),
	// The timing ring (effects/timing.js), square screen books on one 64-pixel canvas with the ring's radius R
	// at 20 art pixels, at the middle of the unit the game draws them round: the fixed ring (gold band 0.86 to
	// 1.14 R, blue band 0.66 to 1.34 R), the closing sigil at 1.0 R, the success's sunburst and the press's
	// white flash.
	timing_ring: { ...fx("timingRing"), options: { period: 2.4 }, layers: ["ring"], size: [6.4, 6.4], offset: [0, 0], span: [0, 2.4], frames: 12, mode: "loop", screen: true },
	timing_sigil: { ...fx("timingSigil"), options: { period: 3.0 }, layers: ["sigil"], size: [6.4, 6.4], offset: [0, 0], span: [0, 3.0], frames: 15, mode: "loop", screen: true },
	timing_burst: { ...fx("timingBurst"), layers: ["burst"], size: [6.4, 6.4], offset: [0, 0], span: [0.006, 0.31], frames: 9, screen: true },
	timing_flash: { ...fx("timingFlash"), layers: ["flash"], size: [6.4, 6.4], offset: [0, 0], span: [0, 0.15], frames: 4, screen: true },
	// The cleric's casting circle (effects/party.js's castCircleFloor, reached through prayerRingFloor's `circle`).
	...withGlow("sanctuary_floor", { ...fx("prayerRingFloor"), options: { circle: "holy", period: 1.2, glyphs: 12 }, layers: ["circle"], size: [6.3, 6.3], offset: [0, 0], span: [0, 1.2], frames: 24, mode: "loop", floor: true, camera: "battle" }, { brightness: 1 }),
	// Its draw-on and break-up, for cues as the hold starts and ends, and the gold light that rises round the cleric
	// in it (an upright loop on the cleric).
	...withGlow("sanctuary_floor_in", { ...fx("prayerRingFloor"), options: { circle: "holy", period: 1.2, glyphs: 12, stage: "in" }, layers: ["circle"], size: [6.3, 6.3], offset: [0, 0], span: [0.008, 0.16], frames: 5, floor: true, camera: "battle" }, { brightness: 1 }),
	...withGlow("sanctuary_floor_out", { ...fx("prayerRingFloor"), options: { circle: "holy", period: 1.2, glyphs: 12, stage: "out" }, layers: ["circle"], size: [6.5, 6.5], offset: [0, 0], span: [0.006, 0.17], frames: 6, floor: true, camera: "battle" }, { brightness: 1 }),
	...withGlow("sanctuary_motes", { ...fx("prayerRingFloor"), options: { motes: true, period: 1.2 }, layers: ["motes"], size: [3.1, 4.5], offset: [0, 0.1], span: [0, 1.2], frames: 24, mode: "loop" }, { brightness: 1 }),
};

// The light some battle books cast on the stage and the units round them (src/client/FxLibrary): a PointLight
// without shadows, at most two at once, driven by the book's own clock (a hitstop holds it). `colour` is sRGB 0 to
// 255, `brightness` the PointLight's, `range` studs (the game scales it with the book). A one-shot book's light rises
// smoothly over `rise` seconds (from the book's start when it names none) to its peak at `peak` seconds of the book's
// clock, then falls to dark in `fall` seconds as (1 - k)^2, by the book's end (one that outlasts its book fades out
// with it); a loop's light rises over `rise`, holds while the loop plays and fades in `fall` seconds when it stops.
// It stands `up` studs over the book's origin and `right` studs toward the screen's right (mirrored with the book).
// `flicker` (0 to 1) shakes it by that share, `rate` times a second (fire, lightning). A new light within 3 studs of
// one that shines takes its place, so a skill's hits on one foe never stack two lights. Colours follow the families:
// fire red-orange, holy pale gold, thunder and the Break white-blue, frost cyan, arcane violet, the parry white-cyan,
// the Perfect gold, a physical blow cool white. The reference lights a spell's moment, not its whole span: every flash
// here is gone in 0.3 to 0.6 s. A blow's light peaks on frame 0 (`peak` 0), the frame its hitstop holds, so the light
// holds at its brightest while the battle freezes. tools/fx/flipbooks.py copies each light into FxArt.json from the
// book's bake.
const FIRE_LIGHT = [255, 128, 44];
const HOLY_LIGHT = [255, 222, 150];
const LIGHTS = {
	// The goblin mage's Fireball: the charge at its staff's tip grows for 0.85 s (the cue holds the one-shot book),
	// the ball lights its path as it flies, and its explosion flashes at the target's chest and burns down.
	mage_charge_big: { colour: FIRE_LIGHT, brightness: 0.9, range: 7, peak: 0.8, rise: 0.8, fall: 0.05, flicker: 0.2, rate: 12 },
	fireball_big: { colour: FIRE_LIGHT, brightness: 1.1, range: 9, rise: 0.06, fall: 0.08, flicker: 0.25, rate: 14 },
	fire_burst_big: { colour: FIRE_LIGHT, brightness: 1.8, range: 12, up: 1.6, peak: 0, fall: 0.5, flicker: 0.25, rate: 12 },
	// Rain Fire's meteors strike 0.19 s in, 0.75 studs over the ground (each takes the last one's light), and the hero's
	// Ember Slash bites 0.04 s in.
	rainfire_drop: { colour: FIRE_LIGHT, brightness: 1.3, range: 10, up: 0.75, peak: 0.19, rise: 0.12, fall: 0.42, flicker: 0.25, rate: 14 },
	ember_slash: { colour: [255, 150, 64], brightness: 1.0, range: 8, peak: 0.04, rise: 0.04, fall: 0.3, flicker: 0.2, rate: 12 },
	// Holy Light: the ring's glow gathers to the hit at 0.29 s, where holy_burst's flash takes the light over.
	holy_pillar: { colour: HOLY_LIGHT, brightness: 0.7, range: 9, peak: 0.29, rise: 0.29, fall: 0.28 },
	holy_burst: { colour: [255, 232, 176], brightness: 1.6, range: 11, peak: 0, fall: 0.38 },
	// Revival's column bursts 0.29 s in and lingers.
	revive_feathers: { colour: HOLY_LIGHT, brightness: 1.0, range: 9, peak: 0.29, rise: 0.24, fall: 0.6 },
	// Thunder strikes the ground 0.06 s in and flickers out by 0.35 s; the light stands at the target's middle, so
	// the ground under it takes a pool of blue light.
	thunder_strike: { colour: [150, 190, 255], brightness: 2.0, range: 12, peak: 0.06, rise: 0.02, fall: 0.36, flicker: 0.45, rate: 25 },
	frost_burst: { colour: [140, 212, 255], brightness: 1.2, range: 9, peak: 0, fall: 0.4 },
	arcane_hit: { colour: [190, 120, 255], brightness: 0.9, range: 8, peak: 0, fall: 0.3 },
	arcane_burst_hit: { colour: [190, 120, 255], brightness: 1.4, range: 11, peak: 0, fall: 0.42 },
	// The heavy blows: the cleric's mace, a weakness hit, the counter's hot cut (frame 0, held by its hitstop), Heavy
	// Cleave's slam 0.08 s in and the combo's finisher 0.04 s in.
	mace_hit: { colour: [255, 222, 150], brightness: 1.1, range: 9, peak: 0, fall: 0.26 },
	hit_heavy: { colour: [228, 236, 255], brightness: 1.2, range: 9, peak: 0, fall: 0.28 },
	// A weakness hit in each element's colours (hit_heavy is the fighter's steel).
	hit_heavy_arrow: { colour: [250, 236, 170], brightness: 1.2, range: 9, peak: 0, fall: 0.28 },
	hit_heavy_arcane: { colour: [190, 120, 255], brightness: 1.2, range: 9, peak: 0, fall: 0.28 },
	hit_heavy_holy: { colour: HOLY_LIGHT, brightness: 1.2, range: 9, peak: 0, fall: 0.28 },
	hit_heavy_fire: { colour: FIRE_LIGHT, brightness: 1.2, range: 9, peak: 0, fall: 0.28, flicker: 0.2, rate: 12 },
	counter_big: { colour: [255, 228, 172], brightness: 0.9, range: 10, peak: 0, fall: 0.34 },
	cleave: { colour: [255, 214, 150], brightness: 1.3, range: 10, peak: 0.08, rise: 0.05, fall: 0.36 },
	slash_3: { colour: [228, 236, 255], brightness: 1.0, range: 9, peak: 0.04, rise: 0.03, fall: 0.3 },
	// The timing judgements: the parry's white core where the blades meet (0.45 studs toward the attacker; parry_burst
	// outlasts parry_flash, the clang played with it), the Perfect's gold burst, and the Break's white-blue light on its
	// third frame.
	parry_burst: { colour: [196, 236, 255], brightness: 1.6, range: 11, right: -0.45, peak: 0, fall: 0.4 },
	perfect_burst: { colour: [255, 202, 104], brightness: 1.3, range: 10, peak: 0, fall: 0.4 },
	break_burst: { colour: [176, 212, 255], brightness: 1.5, range: 11, peak: 0.08, rise: 0.06, fall: 0.45 },
};
for (const [name, light] of Object.entries(LIGHTS)) {
	if (!BOOKS[name]) throw new Error(`books.js: LIGHTS names ${name}, which is not a book`);
	BOOKS[name].light = light;
}
