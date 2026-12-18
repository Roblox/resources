// The books' ramps, sRGB 0 to 255. The packer gives each solid pixel of a pixel book the nearest colour of
// its ramp, so a ramp holds 8 colours or fewer. In the arc ramps index 0 is the rim and 1 to 5 run from
// the deepest colour to the hottest; other ramps say what each index is.

// Steel: the hero's sword. Rim blue, deep blue, blue, sky, ice, white.
export const STEEL = [
	[30, 44, 116],
	[46, 86, 184],
	[80, 142, 236],
	[148, 204, 255],
	[214, 238, 255],
	[255, 255, 255],
];

// Gold: the counter, the Perfect glint, buffs and the level-up.
export const GOLD = [
	[104, 46, 18],
	[178, 92, 22],
	[230, 148, 36],
	[255, 204, 74],
	[255, 238, 160],
	[255, 255, 236],
];

// Rust: the goblin's crude blade. No white: its hottest colour is a dull bone.
export const RUST = [
	[46, 18, 14],
	[98, 38, 24],
	[146, 64, 36],
	[190, 102, 56],
	[226, 152, 96],
	[250, 214, 168],
];

// Fire, then two smoke greys (6 dark, 7 light).
export const FIRE = [
	[82, 16, 22],
	[164, 32, 26],
	[222, 78, 30],
	[252, 144, 42],
	[255, 208, 86],
	[255, 248, 204],
	[92, 78, 84],
	[156, 140, 136],
];

// A hit's spark: warm white over yellow and orange, no dark rim (it reads as light).
export const SPARK = [
	[176, 70, 24],
	[232, 118, 34],
	[255, 178, 58],
	[255, 226, 112],
	[255, 248, 206],
	[255, 255, 255],
];

// A heavy hit: the spark's colours, then dust (6 shadow, 7 light).
export const HEAVY = [...SPARK, [120, 104, 90], [196, 182, 156]];

// The Perfect hit and the big parry: white-gold light. Rim, orange, deep gold, gold, light gold, pale, white.
export const PERFECT = [
	[128, 46, 14],
	[204, 100, 24],
	[244, 160, 40],
	[255, 208, 80],
	[255, 236, 156],
	[255, 250, 222],
	[255, 255, 255],
];

// The Perfect hit's ring on the ground: dust (shadow, body, light), then the ring's gold up to white.
export const PERFECT_FLOOR = [
	[136, 110, 80],
	[184, 160, 120],
	[224, 206, 166],
	[236, 150, 40],
	[255, 204, 84],
	[255, 238, 164],
	[255, 255, 236],
];

// The critical starburst: a red rim around the spark's colours.
export const CRIT = [
	[120, 20, 34],
	[214, 52, 40],
	[255, 132, 40],
	[255, 206, 84],
	[255, 246, 196],
	[255, 255, 255],
];

// The parry: cold white light. Rim, deep cyan, cyan, pale cyan, ice, white.
export const PARRY = [
	[20, 52, 112],
	[30, 112, 196],
	[72, 186, 250],
	[160, 230, 255],
	[226, 250, 255],
	[255, 255, 255],
];

// The wind-up glint: a red rim warns, the core is white.
export const WARN = [
	[132, 26, 30],
	[226, 72, 44],
	[255, 160, 70],
	[255, 222, 140],
	[255, 250, 226],
	[255, 255, 255],
];

// Dust: rim, shadow, body, light, highlight, then the afterimage's two blues (5 pale, 6 sky).
export const DUST = [
	[78, 60, 52],
	[126, 104, 86],
	[170, 150, 122],
	[208, 194, 164],
	[236, 228, 206],
	[226, 244, 255],
	[150, 206, 240],
];

// Break: the shield's glass (rim, deep, blue, pale, white) and its gold rim (5 gold, 6 deep gold).
export const BREAK = [
	[28, 34, 84],
	[66, 92, 182],
	[122, 164, 242],
	[196, 224, 255],
	[255, 255, 255],
	[255, 212, 92],
	[196, 128, 40],
];

// The big Break: the shield's glass and gold (BREAK), then the shockwave's cyan (7).
export const SHATTER = [...BREAK, [140, 226, 255]];

// Speed lines and the dust they kick up: white, pale blue, blue, then dust (3 shadow, 4 body, 5 light).
export const SPEED = [
	[255, 255, 255],
	[206, 228, 255],
	[140, 182, 232],
	[120, 100, 82],
	[166, 146, 118],
	[206, 192, 162],
];

// The goblin mage's arcane light (its circles, sigil, runes and charge): rim, deep violet, violet,
// magenta, pink, pale, white.
export const VIOLET = [
	[40, 14, 64],
	[88, 30, 132],
	[146, 52, 204],
	[206, 78, 230],
	[244, 136, 246],
	[255, 206, 255],
	[255, 250, 255],
];

// Screen books that the game tints (focus lines, the impact star): pure white.
export const WHITE = [[255, 255, 255]];

// The party's skills (effects/party.js). An arrow: rim, wood, light wood, steel, light steel, white and pale
// blue (its trail), green (its fletching).
export const ARROW = [
	[36, 28, 24],
	[118, 80, 46],
	[178, 132, 78],
	[138, 150, 168],
	[222, 228, 238],
	[255, 255, 255],
	[186, 220, 255],
	[96, 150, 70],
];

// The archer's focus: rim, green, light green, gold, light gold, white.
export const HAWK = [
	[28, 64, 34],
	[62, 150, 70],
	[150, 220, 110],
	[236, 190, 64],
	[255, 230, 150],
	[255, 255, 236],
];

// The party mage's arcane light, in the roles of VIOLET: rim, indigo, violet, blue, pale blue, pale, white.
export const ARCANE = [
	[24, 18, 70],
	[58, 44, 150],
	[110, 84, 226],
	[96, 150, 255],
	[160, 200, 255],
	[214, 230, 255],
	[250, 252, 255],
];

// Frost: rim, deep blue, ice, pale ice, white, mist.
export const FROST = [
	[20, 52, 96],
	[52, 112, 186],
	[112, 184, 242],
	[192, 232, 255],
	[255, 255, 255],
	[214, 238, 250],
];

// Lightning and the mana ward: rim, deep blue, blue, pale blue, white, pale yellow.
export const SKY = [
	[26, 30, 86],
	[56, 86, 206],
	[104, 166, 255],
	[200, 226, 255],
	[255, 255, 255],
	[255, 244, 170],
];

// The cleric's holy light, in the roles of VIOLET: rim, deep gold, gold, light gold, pale gold, pale, white.
export const HALO = [
	[116, 66, 20],
	[206, 144, 44],
	[250, 200, 90],
	[255, 222, 130],
	[255, 236, 170],
	[255, 248, 222],
	[255, 255, 255],
];

// Healing light: HALO's golds, then green (7).
export const MEND = [...HALO, [150, 226, 130]];

// The timing ring: rim, deep gold, gold, light gold, deep blue, blue, pale blue, white.
export const TIMING = [
	[110, 64, 18],
	[206, 140, 36],
	[250, 200, 76],
	[255, 238, 160],
	[34, 62, 150],
	[84, 140, 236],
	[186, 216, 255],
	[255, 255, 255],
];

// Healing: rim, leaf, green, light green, pale, white.
export const HEAL = [
	[20, 70, 52],
	[38, 128, 70],
	[88, 190, 90],
	[160, 230, 120],
	[222, 255, 192],
	[255, 255, 240],
];

// The potion's bubbles: rim, deep teal, teal, aqua, pale, white.
export const POTION = [
	[22, 52, 86],
	[36, 106, 160],
	[70, 172, 210],
	[150, 226, 240],
	[218, 252, 255],
	[255, 255, 255],
];

// A defeated enemy's puff: rim, violet shadow, lilac, pale lilac, white, and gold sparkles (5, 6).
export const POOF = [
	[64, 50, 96],
	[112, 96, 156],
	[168, 156, 206],
	[222, 216, 242],
	[255, 255, 255],
	[255, 214, 110],
	[255, 246, 200],
];

// War cry: rim, crimson, red, orange, gold, pale gold.
export const RALLY = [
	[92, 18, 22],
	[176, 36, 30],
	[230, 88, 38],
	[255, 160, 56],
	[255, 216, 104],
	[255, 248, 206],
];

// The goblin mage's casting circle: rim, crimson, magenta-red, orange, gold, pale.
export const HEX = [
	[70, 14, 40],
	[146, 26, 54],
	[214, 58, 66],
	[250, 128, 64],
	[255, 200, 104],
	[255, 244, 208],
];

// The knife: rim, dark steel, steel, light, then the grip's leather and gold.
export const KNIFE = [
	[24, 28, 44],
	[86, 96, 122],
	[160, 172, 194],
	[232, 238, 248],
	[112, 66, 36],
	[214, 164, 64],
];

// Pollen: a warm drift of gold and cream, no rim.
export const POLLEN = [
	[214, 168, 72],
	[244, 212, 112],
	[255, 240, 176],
	[255, 252, 230],
];

// Petals: rim, rose, pink, blush, cream.
export const PETAL = [
	[150, 58, 92],
	[214, 104, 140],
	[244, 158, 184],
	[255, 210, 222],
	[255, 244, 240],
];

// The field's ramps (effects/world.js), lit by Green Hills' warm afternoon sun.

// Butterflies: body, a yellow wing's edge, its shade and its pale yellow, then white and its shade.
export const BUTTERFLY = [
	[70, 56, 40],
	[214, 170, 72],
	[236, 216, 120],
	[252, 240, 156],
	[252, 250, 240],
	[206, 208, 206],
];

// Falling leaves: rim, olive, yellow-green, light green, then orange, light orange and the orange's rim.
export const LEAF = [
	[48, 52, 18],
	[128, 140, 46],
	[172, 186, 68],
	[214, 214, 106],
	[204, 116, 40],
	[236, 164, 70],
	[120, 62, 28],
];

// Foam where the brook falls: dark teal, teal-grey, light grey-teal, pale, near white, white.
export const FOAM = [
	[42, 70, 72],
	[84, 118, 118],
	[138, 172, 168],
	[198, 222, 214],
	[236, 244, 238],
	[255, 255, 252],
];

// The sun's glints on water: a warm fade up to white.
export const SUN = [
	[196, 172, 110],
	[236, 216, 156],
	[255, 240, 196],
	[255, 252, 236],
	[255, 255, 255],
];

// Chimney smoke (a soft book): its shadow, body and lit grey, warm.
export const SMOKE = [
	[150, 146, 144],
	[196, 192, 186],
	[234, 230, 222],
];

// Sunbeams (a soft book): pale warm yellows, the deepest first.
export const BEAM = [
	[255, 222, 150],
	[255, 238, 190],
	[255, 250, 226],
];

// Dust motes in the sun: warm, dim to bright.
export const MOTE = [
	[190, 150, 80],
	[232, 198, 120],
	[255, 232, 170],
	[255, 250, 224],
];

// Gusts over the grass (a soft book): pale.
export const WIND = [
	[226, 232, 206],
	[246, 248, 236],
];

// God rays (a soft book) and their haze: warm late-afternoon gold, deep to pale.
export const GODRAY = [
	[255, 164, 54],
	[255, 192, 90],
	[255, 218, 138],
	[255, 240, 198],
];

// Ripples on the creek: cyan, pale cyan, near white, white.
export const RIPPLE = [
	[132, 196, 210],
	[190, 232, 240],
	[232, 250, 252],
	[255, 255, 255],
];

// Glints on the flowing creek: a cool reflection, gold, pale gold, white.
export const SPARKLE = [
	[168, 222, 232],
	[255, 226, 150],
	[255, 246, 210],
	[255, 255, 255],
];

// A gust of leaves and petals: rim, green, light green, gold, light gold, pink, light pink.
export const GUST = [
	[50, 56, 20],
	[116, 146, 44],
	[178, 198, 74],
	[214, 164, 48],
	[252, 214, 100],
	[230, 128, 160],
	[255, 204, 218],
];

// A wave of wind over tall grass (a soft book): pale yellow-greens.
export const GRASS = [
	[196, 222, 120],
	[226, 240, 170],
	[246, 250, 214],
];

// Far birds against the sky: two dark greys.
export const BIRD = [
	[44, 40, 50],
	[78, 74, 86],
];

// The ring under whoever acts in a battle: deep gold, gold, light gold, pale, white.
export const TURN = [
	[150, 96, 24],
	[226, 166, 50],
	[255, 212, 102],
	[255, 240, 180],
	[255, 252, 236],
];

// A field enemy's "!": outline, the balloon's shade, the balloon, red, dark red, yellow.
export const ALERT = [
	[30, 24, 32],
	[204, 208, 222],
	[255, 255, 255],
	[224, 50, 42],
	[150, 26, 30],
	[255, 222, 88],
];

// The battle's opening shatter: dark glass, glass, its sheen, a pale rim and white, then a cold light.
export const GLASS = [
	[10, 12, 30],
	[28, 34, 74],
	[56, 72, 140],
	[104, 136, 214],
	[190, 214, 255],
	[255, 255, 255],
	[150, 180, 240],
];
