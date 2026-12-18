import { burst, cracks, glint, ring } from "../bits.js";
import { RAD, assemble, f, particles, piece, v2 } from "../flat.js";

// Magic: the goblin mage's casting in its spell's element (its circle on the ground, the sigil it raises toward its
// target, the runes that rise round it and the charge at its staff's tip), its Fireball's blast, and the party
// mage's spells (the Arcane Bolt and its hit, the Frost Lance and its burst, Thunder, the light at its staff and
// Mana Ward).
//
// The fields mood's ExposureCompensation (Look.json) about doubles every billboard's light in the game, so the
// ramps here keep their bodies at middle values: a colour over about 0.6 luma clips, and only cores and
// impact frames are drawn that hot. A held book keeps under 3 percent of its paint in its hottest colours, and no
// ramp here goes over about 0.88 luma (Rec. 709 on sRGB; the reference's battle highlights cap there), but thunder's
// white, which only its two strike frames draw.
//
// Each loop closes because whatever turns, turns by a step that maps the drawing onto itself.

const battleSquash = (ctx) => Math.sin(ctx.view.battle.pitch * RAD);

// The goblin mage's casting takes the colours of its spell's element. Its spells are fire, so its circle, sigil,
// runes and charge are ember: 0 rim, 1 deep red, 2 red, 3 orange-red, 4 orange, 5 gold, 6 pale gold (0.86 luma,
// its hottest), 7 dark ember.
const EMBER = [
	[52, 16, 14],
	[132, 36, 22],
	[192, 62, 30],
	[234, 112, 40],
	[252, 164, 60],
	[255, 206, 104],
	[252, 220, 156],
	[96, 34, 24],
];
// A non-elemental cast, in the same roles: 0 rim, 1 deep violet, 2 violet, 3 magenta, 4 pink, 5 ember, 6 cream,
// 7 deep ember.
const HEXFIRE = [
	[30, 8, 44],
	[70, 22, 108],
	[120, 40, 166],
	[180, 58, 196],
	[232, 118, 226],
	[255, 146, 60],
	[255, 230, 172],
	[190, 66, 40],
];

// The party mage's arcane light, violet to magenta, so that it parts from frost (cyan) and thunder (blue
// with a yellow-white core). 0 rim, 1 indigo, 2 violet, 3 orchid, 4 lilac, 5 pale lilac, 6 cream, 7 cyan.
const ARCANA = [
	[28, 12, 66],
	[66, 30, 140],
	[116, 52, 206],
	[170, 88, 236],
	[222, 146, 250],
	[244, 212, 255],
	[236, 218, 244],
	[96, 210, 255],
];

// Frost, cyan to teal: 0 rim, 1 deep teal, 2 cyan, 3 pale cyan, 4 ice, 5 white ice, 6 dark mist, 7 mist.
const ICE = [
	[12, 40, 74],
	[24, 90, 146],
	[46, 150, 206],
	[122, 208, 240],
	[180, 228, 246],
	[196, 230, 246],
	[52, 104, 136],
	[150, 198, 218],
];

// Thunder, electric blue round a yellow-white core: 0 deep blue, 1 electric blue, 2 blue, 3 pale blue, 4 pale
// yellow, 5 yellow, 6 white (the strike's burst only), 7 scorch.
const STORM = [
	[22, 30, 100],
	[46, 84, 220],
	[88, 150, 255],
	[166, 208, 255],
	[255, 246, 200],
	[255, 222, 110],
	[255, 255, 250],
	[38, 34, 66],
];

// Mana Ward: 0 rim, 1 deep blue, 2 blue, 3 pale blue, 4 ice white, 5 gold (the shield's mark).
const WARD = [
	[18, 30, 88],
	[40, 78, 182],
	[78, 142, 236],
	[150, 202, 255],
	[200, 226, 252],
	[255, 214, 110],
];

// Eight runes of 5 x 5 art pixels, after the Elder Futhark: algiz, thurisaz, othala, dagaz, raido, tiwaz,
// ingwaz and gebo. Each is a 25-bit mask, bit (row * 5 + column), row 0 at the top. (effects/timing.js uses
// them too.)
const RUNES = [
	["#.#.#", ".###.", "..#..", "..#..", "..#.."],
	["#....", "##...", "#.#..", "##...", "#...."],
	["..#..", ".#.#.", "..#..", ".#.#.", "#...#"],
	["#...#", "##.##", "#.#.#", "##.##", "#...#"],
	["##...", "#.#..", "##...", "#.#..", "#..#."],
	["..#..", ".###.", "#.#.#", "..#..", "..#.."],
	["..#..", ".#.#.", "#...#", ".#.#.", "..#.."],
	["#...#", ".#.#.", "..#..", ".#.#.", "#...#"],
].map((rows) => [...rows.join("")].reduce((mask, c, i) => mask | (c === "#" ? 1 << i : 0), 0));

export const RUNE_GLSL = /* glsl */ `
	const int RUNE[8] = int[8](${RUNES.join(", ")});
	// Whether rune g holds the art pixel at column col and row row (row 0 at its top).
	bool runeBit(int g, int col, int row) {
		if (col < 0 || col > 4 || row < 0 || row > 4) return false;
		return ((RUNE[g] >> (row * 5 + col)) & 1) == 1;
	}
	// 1 on rune g's pixel at (col, row), 2 on a pixel next to it (its outline), 0 for neither.
	int runeAt(int g, int col, int row) {
		if (runeBit(g, col, row)) return 1;
		if (runeBit(g, col - 1, row) || runeBit(g, col + 1, row) || runeBit(g, col, row - 1) || runeBit(g, col, row + 1)) return 2;
		return 0;
	}
	// A ring of n runes round a circle of radius R, turned by turn radians anticlockwise: each rune stands
	// along the circle with its top outward, and rune i has pattern first + i mod patterns. As runeAt.
	int ringRune(vec2 p, float n, float R, float turn, int patterns, int first) {
		float step_ = TAU / n;
		float i = floor((atan(p.y, p.x) - turn) / step_ + 0.5);
		float a = i * step_ + turn;
		vec2 out_ = vec2(cos(a), sin(a));
		vec2 d = p - out_ * R;
		vec2 cell = floor(vec2(dot(d, vec2(out_.y, -out_.x)), dot(d, out_)) / uSPP + 2.5);
		int g = first + int(mod(i, float(patterns)));
		return runeAt(g, int(cell.x), 4 - int(cell.y));
	}
	float pulseAt(float ph, float times) { return 0.5 + 0.5 * cos(TAU * ph * times); }
	// A soft band of light d studs from its line, w studs wide.
	float band(float d, float w) { return exp(-(d * d) / (w * w)); }
`;

// Eight large runes of 7 x 7 art pixels for the casting circles: algiz, tiwaz, dagaz, othala, ingwaz, raido,
// thurisaz and gebo. Each row is a 7-bit mask, bit = column (0 at the left), row 0 at the top.
const RUNES7 = [
	["#..#..#", ".#.#.#.", "..###..", "...#...", "...#...", "...#...", "...#..."],
	["...#...", "..###..", ".#.#.#.", "#..#..#", "...#...", "...#...", "...#..."],
	["#.....#", "##...##", "#.#.#.#", "#..#..#", "#.#.#.#", "##...##", "#.....#"],
	["...#...", "..#.#..", ".#...#.", "..#.#..", "...#...", "..#.#..", ".#...#."],
	["...#...", "..#.#..", ".#...#.", "#.....#", ".#...#.", "..#.#..", "...#..."],
	[".###...", ".#..#..", ".#...#.", ".#..#..", ".###...", ".#..#..", ".#...#."],
	["..#....", "..##...", "..#.#..", "..#..#.", "..#.#..", "..##...", "..#...."],
	["#.....#", ".#...#.", "..#.#..", "...#...", "..#.#..", ".#...#.", "#.....#"],
].flatMap((rows) => rows.map((row) => [...row].reduce((mask, c, i) => mask | (c === "#" ? 1 << i : 0), 0)));

// Shared GLSL: distances measured on the screen for drawings that the screen squashes (a floor book under
// the battle camera, a disc turned to face its target), the large runes, and easing.
const MAGE_GLSL = /* glsl */ `
	const int RUNE7[56] = int[56](${RUNES7.join(", ")});
	bool rune7Bit(int g, int col, int row) {
		if (col < 0 || col > 6 || row < 0 || row > 6) return false;
		return ((RUNE7[g * 7 + row] >> col) & 1) == 1;
	}
	// 1 on large rune g's pixel at (col, row), 2 on its outline, 0 for neither.
	int rune7At(int g, int col, int row) {
		if (rune7Bit(g, col, row)) return 1;
		if (rune7Bit(g, col - 1, row) || rune7Bit(g, col + 1, row) || rune7Bit(g, col, row - 1) || rune7Bit(g, col, row + 1)) return 2;
		return 0;
	}
	// Signed distance on the screen (positive outside) from q to a circle of radius R in a drawing that the
	// screen scales by k along each axis.
	float ringS(vec2 q, float R, vec2 k) {
		float r = length(q);
		return (r - R) * r / max(length(q / k), 1e-4);
	}
	// Distance on the screen from q to the segment a b, in a drawing that the screen scales by k.
	float segS(vec2 q, vec2 a, vec2 b, vec2 k) { return sdSeg(q * k, a * k, b * k); }
	float softBand(float d, float w) { return exp(-(d * d) / (w * w)); }
	float outBack(float x) {
		x = clamp(x, 0.0, 1.0) - 1.0;
		return 1.0 + 2.70158 * x * x * x + 1.70158 * x * x;
	}
	// How far behind a light that runs anticlockwise round a circle, at angle head, the angle a lies (0 to 1).
	float behind(float a, float head) { return fract((head - a) / TAU); }
`;

const ROLE_KEYS = ["rim", "deep", "body", "line", "bright", "hot", "core"];
const roleDefines = (roles) => ROLE_KEYS.map((k) => `const int ${k.toUpperCase()} = ${roles[k]};`).join("\n");

// The casting circles, floor books under the caster (the origin is the circle's middle, on the ground). They are
// drawn for the battle camera, whose pitch squashes the ground to a fifth of its depth, so they keep their gaps
// wide and measure every line on the screen (a line is as thick at the circle's front as at its sides): an outer
// ring 2 art pixels thick (a light runs round it once a loop), an inner ring well inside it, a star figure in
// hairlines that joins each of its `figure[0]` points to the point `figure[1]` along, its points marked, an ember
// core, and sparks that leave the rim. (Runes that stood upright between the rings crossed them under the squash and
// read as stripes; the squashed band has no room for them.) The ember circle (fire, the goblin mage's element) also
// burns: 18 little flames 1 art pixel wide stand upright on the screen all round its outer ring and flicker, gold at
// their feet and red at their tips. Upright marks are drawn stretched along the ground's depth so that the camera's
// pitch squashes them back, so a floor book's frame must be judged squashed as the game shows it. Its glow pools
// the spell's colour on the ground round the caster. `ramp` names its colours. `stage` "loop" holds it (a loop of
// `period` seconds); "in" draws it on over `life` seconds (the rings trace round, the figure last); "out" flashes
// it for two frames, then shrinks it into its core (`life` seconds).
const ROLES = { rim: 0, deep: 1, body: 2, line: 3, bright: 4, hot: 5, core: 6 };
const CIRCLES = {
	ember: { ramp: EMBER, roles: ROLES, tips: 5, pool: 0.18, flames: true },
	violet: { ramp: HEXFIRE, roles: ROLES, tips: 4, pool: 0.16, flames: false },
};
export function createSummonCircleFloor(ctx, { period = 2.0, ramp: named = "ember", figure = [6, 2], first = 0, stage = "loop", life = 0.24 } = {}) {
	const { ramp, roles, tips, pool, flames } = CIRCLES[named];
	const [points, skip] = figure;
	const S = battleSquash(ctx);
	const R1 = 2.6;
	const R2 = 1.45;
	const RM = (R1 + R2) / 2;
	const stageId = { loop: 0, in: 1, out: 2 }[stage];
	const glsl = /* glsl */ `
		${RUNE_GLSL}
		${MAGE_GLSL}
		${roleDefines(roles)}
		const vec2 SQ = vec2(1.0, ${f(S)});
		const int STAGE = ${stageId};
		const float LIFE = ${f(life)};
		void draw() {
			float ph = STAGE == 0 ? uT / ${f(period)} : 0.0;
			float k = clamp(uT / LIFE, 0.0, 1.0);
			// out: two frames of flash, then it shrinks into its core.
			float flash = STAGE == 2 && uT < 0.05 ? 1.0 : 0.0;
			float sc = STAGE == 2 ? 1.0 - 0.75 * ease3((uT - 0.05) / max(LIFE - 0.05, 0.01)) : 1.0;
			vec2 q = P / sc;
			float r = length(q);
			float a = atan(q.y, q.x);
			float head = TAU * ph;
			float lit = STAGE == 0 ? 1.0 - smoothstep(0.0, 0.3, behind(a, head)) : flash;
			// in: how much of the turn each ring has traced, anticlockwise from the front.
			float traced = fract((a + PI * 0.5) / TAU);
			bool outerOn = STAGE != 1 || traced < 0.12 + k * 1.6;
			bool innerOn = STAGE != 1 || traced < k * 1.6 - 0.35;
			vec2 qs = q * SQ;
			float rs = length(qs);
#ifdef SOFT
			float on = STAGE == 1 ? max(k, 0.15) : STAGE == 2 ? max((1.0 - smoothstep(0.05, LIFE, uT)) * 0.8, 0.15) + 0.2 * flash : 1.0;
			float dO = ringS(q, ${f(R1)}, SQ);
			float dI = ringS(q, ${f(R2)}, SQ);
			float poolA = pow(max(1.0 - r / ${f(R1 + 1.3)}, 0.0), 1.3);
			add(uRamp[BODY], ${f(pool)} * poolA * on);
			add(uRamp[LINE], ((0.22 + 0.2 * lit) * softBand(dO, 0.14) + 0.14 * softBand(dI, 0.1)) * on * (outerOn ? 1.0 : 0.0));
			add(uRamp[HOT], (0.3 + 0.3 * flash) * exp(-rs * rs / 0.03) * on);
#else
			if (sc < 0.2) return;
			float px = uSPP / sc;
			int c = -1;
			float dO = ringS(q, ${f(R1)}, SQ) / px;
			float dI = ringS(q, ${f(R2)}, SQ) / px;
			if (abs(dO) < 1.0 && outerOn) {
				c = flash > 0.0 ? BRIGHT : dO > 0.0 ? (lit > 0.9 ? HOT : lit > 0.4 ? BRIGHT : LINE) : DEEP;
			} else if (abs(dI) < 0.5 && innerOn) {
				c = flash > 0.0 ? BRIGHT : lit > 0.6 ? LINE : BODY;
			} else if (r < ${f(R2 - 0.08)} && (STAGE != 1 || k > 0.65)) {
				// The figure: each of its points joined to the point skip along, turning one step a loop.
				float t0 = PI * 0.5 - ph * TAU / ${f(points)};
				float d = 1e3;
				float tip = 1e3;
				for (int j = 0; j < ${points}; j++) {
					float a0 = t0 + float(j) * TAU / ${f(points)};
					float a1 = a0 + ${f(skip)} * TAU / ${f(points)};
					vec2 p0 = ${f(R2 - 0.15)} * vec2(cos(a0), sin(a0));
					d = min(d, segS(q, p0, ${f(R2 - 0.15)} * vec2(cos(a1), sin(a1)), SQ));
					tip = min(tip, length((q - p0) * SQ));
				}
				if (tip < 1.2 * px) c = ${tips};
				else if (d < 0.36 * px) c = lit > 0.5 || flash > 0.0 ? LINE : BODY;
			}
			${
				flames
					? `// Little flames stand on the outer ring all round it, upright on the screen, flickering on the loop.
			vec2 sp = P * SQ;
			if (sc > 0.7 && (STAGE != 1 || k > 0.3)) {
				for (int i = 0; i < 18; i++) {
					float fi = float(i);
					vec4 h = hash41(fi * 3.3 + 7.0);
					float ai = (fi + 0.4 * h.x) / 18.0 * TAU;
					vec2 base = sc * ${f(R1)} * vec2(cos(ai), sin(ai)) * SQ;
					float col = floor((sp.x - base.x) / uSPP + 0.5);
					float rise = (sp.y - base.y) / uSPP;
					if (abs(col) > 1.0 || rise < 0.0 || rise > 6.0) continue;
					float m = 2.0 + floor(h.y * 3.0);
					float tall = (STAGE == 2 ? 1.0 - k : 1.0) * (1.5 + 3.0 * (0.5 + 0.5 * sin(TAU * (m * ph + h.z))));
					// A flame: one pixel wide, three at its foot; it leans with its sway.
					float lean = floor(rise / 3.0) * (h.w < 0.5 ? -1.0 : 1.0) * step(3.0, tall);
					if ((col - lean == 0.0 && rise < tall) || (abs(col) == 1.0 && rise < 0.8 && tall > 2.5)) {
						c = rise < 1.0 ? HOT : rise < tall * 0.6 ? BRIGHT : LINE;
					}
				}
			}`
					: ""
			}
			// The core: ember round a cream point.
			if (rs < 0.13 && (STAGE != 1 || k > 0.5)) c = rs < 0.06 ? CORE : HOT;
			if (c >= 0) put(c);
#endif
		}
	`;
	const pieces = [piece(ctx, { ramp, layer: "circle", glow: "glow", glsl, order: 1 })];
	if (stage === "loop") {
		pieces.push(
			particles(ctx, {
				ramp,
				layer: "circle",
				glowLayer: "glow",
				count: 8,
				seed: 21,
				period,
				spawn: /* glsl */ `
					float a = (fi + 0.6 * r.x) / 8.0 * TAU;
					vec2 out_ = vec2(cos(a), sin(a));
					o = out_ * ${f(R1)};
					v = out_ * mix(0.12, 0.25, r.y) + vec2(-out_.y, out_.x) * 0.25;
					birth = fi / 8.0 * ${f(period)};
					life = mix(0.45, 0.8, r.z);
					size = 1.0;
				`,
				shape: "plus",
				sizeEnd: 0.2,
				twinkle: 24,
				colours: [roles.line, roles.bright, roles.hot],
				heat: [1, 0],
				order: 2,
				glow: { colour: roles.bright, alpha: 0.3, reach: 2 },
			}),
		);
	}
	return assemble(ramp, pieces);
}

// The sigil that the goblin mage raises toward its target while it charges, a disc that faces its target
// (squashed to `turn` across). The origin is the mage's middle; the drawing stands at `at`, a stud beyond its
// staff's tip toward the target and above it, in its element's colours (`ramp`: ember for its fire). A ring that
// a gold light runs round once a loop, six
// rune marks inside it, an inner ring round a triangle that turns a third of a turn a loop, and an ember core;
// three runes ride round a thin line outside the ring with the light, between three sparks. `stage` "loop"
// holds it (a loop of `period` seconds); "in" opens it from a third of its size with an overshoot while its
// runes light one by one ("in" lasts `life` seconds), and "out" flashes it for two frames, then folds it into
// its core and throws a spark of it toward the target.
export function createSummonSigil(ctx, { period = 2.4, at = [-2.35, 0.9], radius = 1.12, turn = 0.62, stage = "loop", life = 0.16, ramp: named = "ember" } = {}) {
	const ramp = CIRCLES[named].ramp;
	const stageId = { loop: 0, in: 1, out: 2 }[stage];
	const glsl = /* glsl */ `
		${RUNE_GLSL}
		${MAGE_GLSL}
		const vec2 SC = ${v2(at)};
		const vec2 SQ = vec2(${f(turn)}, 1.0);
		const float R = ${f(radius)};
		// The stage's state now: the loop's phase, the scale, the runes lit (in: how many; else -1), the flash.
		void state(out float ph, out float sc, out float runesLit, out float flash) {
			ph = uT / ${f(period)};
			sc = 1.0;
			runesLit = -1.0;
			flash = 0.0;
			${
				stageId === 1
					? `float k = uT / ${f(life)};
			ph = 0.0;
			sc = mix(0.3, 1.0, outBack(k));
			runesLit = floor(k * 3.0 + 0.5);`
					: stageId === 2
						? `ph = 0.0;
			flash = uT < 0.06 ? 1.0 : 0.0;
			sc = uT < 0.06 ? 1.04 : 1.0 - ease3((uT - 0.06) / 0.1);`
						: ""
			}
		}
		void draw() {
			float ph;
			float sc;
			float runesLit;
			float flash;
			state(ph, sc, runesLit, flash);
			vec2 q = (P - SC) / max(sc, 0.02) / SQ;
			float r = length(q);
			float a = atan(q.y, q.x);
			float head = TAU * ph + PI * 0.5;
			float lit = runesLit >= 0.0 ? 0.0 : 1.0 - smoothstep(0.0, 0.3, behind(a, head));
#ifdef SOFT
${
	stageId === 2
		? `float eo = (uT - 0.06) / 0.15;
if (eo > 0.0 && eo < 1.0) add(uRamp[3], 0.32 * (1.0 - 0.75 * eo) * softBand(ringS(P - SC, mix(0.2, 1.1, ease3(eo)), SQ), 0.12));`
		: ""
}
if (sc <= 0.03) return;
float dO = ringS(q, R, SQ) * sc;
			add(uRamp[2], 0.2 * (1.0 - smoothstep(R - 0.25, R + 0.05, r)) * (1.0 + flash));
			add(uRamp[3], (0.18 + 0.22 * lit + 0.3 * flash) * softBand(dO, 0.14));
			add(uRamp[5], (0.3 + 0.3 * flash) * exp(-dot(P - SC, P - SC) / (0.03 * sc + 0.004)));
#else
			float px = uSPP;
			int k = -1;
			if (sc > 0.03) {
				float dO = ringS(q, R, SQ) * sc / px;
				float dL = ringS(q, R + 0.24, SQ) * sc / px;
				float dI = ringS(q, R * 0.52, SQ) * sc / px;
				// The ring: its line colour, brighter where the light runs, a deep inner edge.
				if (dO > -1.0 && dO < 1.0) k = flash > 0.0 ? (dO > 0.0 ? 4 : 3) : dO > 0.0 ? (lit > 0.9 ? 5 : lit > 0.4 ? 4 : 3) : (lit > 0.5 ? 3 : 1);
				else if (abs(dL) < 0.5 && sc > 0.5) k = 1;
				else if (abs(dI) < 0.5) k = flash > 0.0 ? 4 : 3;
				else if (r < R * 0.48) {
					// The triangle, a third of a turn a loop.
					float t0 = PI * 0.5 - ph * TAU / 3.0;
					float d = 1e3;
					for (int j = 0; j < 3; j++) {
						float a0 = t0 + float(j) * TAU / 3.0;
						d = min(d, segS(q, R * 0.44 * vec2(cos(a0), sin(a0)), R * 0.44 * vec2(cos(a0 + TAU / 3.0), sin(a0 + TAU / 3.0)), SQ * sc));
					}
					if (d < 0.5 * px) k = 3;
				} else if (r > R * 0.7 && r < R * 0.86) {
					// Six rune marks, short spokes inside the ring.
					float i = floor(a / (TAU / 6.0) + 0.5);
					vec2 dir = vec2(cos(i * TAU / 6.0), sin(i * TAU / 6.0));
					if (abs(dot(q, vec2(-dir.y, dir.x))) * length(SQ * vec2(-dir.y, dir.x)) * sc < 0.5 * px) k = lit > 0.5 ? 3 : 2;
				}
				// The core: cream inside a round ember rim.
				vec2 cc = cellsFrom(SC);
				float n = flash > 0.0 ? 2.0 : 1.0;
				if (dotStamp(cc, n)) k = 6;
				else if (dotStamp(cc, n + 2.0) && sc > 0.5 && !(abs(cc.x - 0.5) > n * 0.5 + 0.9 && abs(cc.y - 0.5) > n * 0.5 + 0.9)) k = 5;
				// Three runes ride round the line outside the ring with the light, between three sparks.
				if (sc > 0.6) {
					for (int i = 0; i < 3; i++) {
						float ai = head - 0.5 + float(i) * TAU / 3.0;
						vec2 c = cellsFrom(SC + sc * SQ * (R + 0.42) * vec2(cos(ai), sin(ai)));
						int on = runeAt(int(mod(float(i) * 3.0 + 1.0, 8.0)), int(c.x) + 2, 2 - int(c.y));
						bool runeOn = runesLit >= 0.0 ? float(i) < runesLit : i == 0;
						if (on == 1) k = flash > 0.0 ? 5 : runeOn ? 4 : 3;
						else if (on == 2) k = 0;
						vec2 sp = cellsFrom(SC + sc * SQ * (R + 0.24) * vec2(cos(ai + PI / 3.0), sin(ai + PI / 3.0)));
						if (sp == vec2(0.0)) k = 6;
						else if (plusStamp(sp, 1.0)) k = 4;
					}
				}
			}
			${
				stageId === 2
					? `// Out: a ring snaps out from the core, and a spark of the sigil flies toward the target.
			float e = (uT - 0.06) / 0.15;
			if (e > 0.0 && e < 1.0) {
				float d = ringS(P - SC, mix(0.2, 1.1, ease3(e)), SQ) / px;
				if (abs(d) < (e < 0.5 ? 1.0 : 0.5)) k = e < 0.5 ? 4 : 2;
				vec2 sp = SC + vec2(-mix(0.1, 1.2, ease3(e)), 0.0);
				vec2 cs = cellsFrom(sp);
				if (abs(cs.y) < 0.5 && cs.x >= 0.0 && cs.x <= 4.0 * (1.0 - e) + 1.0) k = cs.x < 0.5 ? 6 : cs.x < 2.5 ? 5 : 3;
			}`
					: ""
			}
			if (k >= 0) put(k);
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "sigil", glow: "glow", glsl, order: 1 })]);
}

// Runes and sparks that rise round the goblin mage while it casts, on a loop of `period` seconds, at its feet:
// seven runes that keep clear of its body, each growing in, drifting up about 3.5 studs with a sway and
// flickering out, and sparks that rise faster and twinkle.
export function createRuneMotes(ctx, { period = 2.0, ramp: named = "ember" } = {}) {
	const ramp = CIRCLES[named].ramp;
	const glsl = /* glsl */ `
		${RUNE_GLSL}
		void draw() {
			for (int i = 0; i < 7; i++) {
				float fi = float(i);
				vec4 h = hash41(fi * 5.7 + 1.3);
				float u = fract(uT / ${f(period)} + fi / 7.0 + 0.1 * h.x);
				if (u > 0.9) continue;
				float side = mod(fi, 2.0) < 0.5 ? -1.0 : 1.0;
				vec2 at = vec2(side * mix(0.85, 1.65, h.y) + 0.14 * sin(TAU * (u + h.z)), 0.35 + u * 3.5);
#ifdef SOFT
				add(uRamp[3], 0.26 * (1.0 - u) * band(length(P - at), 0.4));
#else
				vec2 c = cellsFrom(at);
				int col = int(c.x) + 2;
				int row = 2 - int(c.y);
				int on = runeAt(int(mod(fi * 3.0, 8.0)), col, row);
				if (on == 0) continue;
				// It grows in from its middle row, and flickers out over its last fifth.
				if (u < 0.08 && abs(float(row) - 2.0) > u / 0.08 * 2.0 + 0.5) continue;
				if (u > 0.72 && hash21(vec2(fi, floor(u * 40.0))) < (u - 0.72) / 0.18) continue;
				put(on == 2 ? 0 : u < 0.12 ? 5 : u < 0.55 ? 4 : 3);
				return;
#endif
			}
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "runes", glow: "glow", glsl, order: 2 }),
		particles(ctx, {
			ramp,
			layer: "runes",
			glowLayer: "glow",
			count: 14,
			seed: 23,
			period,
			spawn: /* glsl */ `
				float side = mod(fi, 2.0) < 0.5 ? -1.0 : 1.0;
				o = vec2(side * mix(0.7, 1.6, r.x), 0.2 + r.y * 0.6);
				v = vec2((s.w - 0.5) * 0.5, mix(1.2, 2.4, r.z));
				birth = fi / 14.0 * ${f(period)};
				life = mix(0.6, 1.0, s.x);
				size = floor(s.y * 1.99);
			`,
			shape: "plus",
			twinkle: 30,
			colours: [2, 3, 4, 5],
			heat: [1, 0],
			order: 1,
			glow: { colour: 3, alpha: 0.32, reach: 2 },
		}),
	]);
}

// The charge that gathers at the goblin mage's staff, one shot of `length` seconds at the staff's tip, `tip`
// studs from its middle (toward the target and up): two spiral arms wind in and tighten, seven motes fall
// inward on curling paths that speed up as they near the tip, each with a tail, and a gold core inside a red rim
// grows from 2 to 5 art pixels (`ramp`: its element, ember). It ends as the Fireball leaves: the core flares into a
// four-point star for two frames, then a ring snaps out and the core is gone.
export function createMageChargeBig(ctx, { length = 0.85, tip = [-1.35, 0.3], ramp: named = "ember" } = {}) {
	const ramp = CIRCLES[named].ramp;
	const L = length;
	const glsl = /* glsl */ `
		${MAGE_GLSL}
		const vec2 T = ${v2(tip)};
		const float L = ${f(L)};
		// Mote i at time t: its place, and its share of its way in (u, -1 before or after it).
		vec2 mote(int i, float t, out float u) {
			float fi = float(i);
			vec4 h = hash41(fi * 3.71 + 0.9);
			float birth = 0.02 + fi * 0.078 + 0.03 * h.x;
			float life = mix(0.26, 0.34, h.y);
			u = (t - birth) / life;
			if (u < 0.0 || u > 1.0) {
				u = -1.0;
				return vec2(1e3);
			}
			float rr = mix(0.95, 1.1, h.z) * (1.0 - u * u) + 0.08;
			float a = h.w * TAU + 2.2 * u * u;
			return T + rr * vec2(cos(a), sin(a));
		}
		void draw() {
			float t = uT;
			float k = t / L;
			vec2 q = P - T;
			float r = length(q);
			float flare = step(0.86, k) * (1.0 - step(0.93, k));
			float gone = step(0.93, k);
			float cr = mix(0.1, 0.25, smoothstep(0.0, 0.85, k));
#ifdef SOFT
			add(uRamp[2], 0.22 * smoothstep(0.0, 0.3, k) * (1.0 - gone) * softBand(r - 0.55, 0.35));
			add(uRamp[5], (0.22 + 0.3 * k + 0.2 * flare) * (1.0 - gone) * exp(-r * r / (0.05 + 0.05 * flare)));
			if (gone > 0.0) add(uRamp[3], 0.3 * softBand(r - mix(0.3, 0.9, (k - 0.93) / 0.07), 0.15));
#else
			float px = uSPP;
			int c = -1;
			if (gone > 0.0) {
				// The ring that snaps out as the ball leaves, and a few embers.
				float e = (k - 0.93) / 0.07;
				float d = abs(r - mix(0.3, 0.85, e)) / px;
				if (d < (e < 0.5 ? 1.0 : 0.5)) c = e < 0.5 ? 4 : 3;
			} else if (flare > 0.0) {
				if (star4(q, 0.7, 0.34) <= 0.0) c = r < 0.12 ? 6 : r < 0.26 ? 5 : r < 0.42 ? 4 : 3;
			} else {
				if (r < cr * 0.3 + 0.02) c = 6;
				else if (r < cr) c = 5;
				else if (r < cr + px) c = 3;
				else if (r < cr + 2.0 * px) c = 1;
				// Two spiral arms, 2 art pixels wide, that wind in and tighten as the charge grows.
				float rOut = mix(1.0, 0.75, k);
				float rIn = cr + 0.12;
				float reach = rOut - (rOut - rIn) * smoothstep(0.0, 0.3, k);
				if (c < 0 && r > rIn && r < rOut) {
					float spin = 3.5 * t + 6.0 * t * t;
					float pitch_ = 1.6;
					float a = atan(q.y, q.x);
					float v = a + spin - pitch_ * log(r / rOut);
					float off = abs(mod(v + PI * 0.5, PI) - PI * 0.5);
					float across = off * r / sqrt(1.0 + pitch_ * pitch_);
					float w = mix(0.5, 1.1, (rOut - r) / max(rOut - rIn, 1e-3)) * px;
					if (across < w && r > reach - 0.02 && r > rIn) {
						float s = (r - rIn) / (rOut - rIn);
						c = s < 0.3 ? 4 : s < 0.65 ? 3 : 2;
					}
				}
				// The motes, each with a curling tail.
				for (int i = 0; i < 7; i++) {
					float u;
					vec2 m = mote(i, t, u);
					if (u < 0.0) continue;
					if (dotStamp(cellsFrom(m), u > 0.55 ? 1.0 : 0.0)) {
						c = u < 0.45 ? 4 : 5;
						continue;
					}
					float u1;
					float u2;
					vec2 m1 = mote(i, t - 0.03, u1);
					vec2 m2 = mote(i, t - 0.06, u2);
					if (u1 >= 0.0 && sdSeg(P, m, m1) < 0.5 * px && c < 0) c = u < 0.5 ? 3 : 4;
					else if (u2 >= 0.0 && u1 >= 0.0 && sdSeg(P, m1, m2) < 0.5 * px && c < 0) c = 2;
				}
			}
			if (c >= 0) put(c);
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "vortex", glow: "glow", glsl, order: 1 })]);
}

// The party mage's spells. A book on a unit has its origin at the unit's middle, 1.8 studs over its feet (the
// battle's cues play there), so the ground is 1.8 studs below; a book that flies between two units is a loop
// at its own middle (the game moves it), drawn flying toward the screen's left.
const GROUND = -1.8;

// Sparks flung round `at`: `count` streaks within `spread` (a share of the full turn) of the direction `turn`.
function sparks(ctx, ramp, { layer, glowLayer = null, at = [0, 0], count = 12, seed = 1, start = 0, births = 0.02, speed = [5, 10], life = [0.1, 0.22], drag = 5, gravity = [0, -8], spread = 1, turn = 0, colours, shape = "streak", stretch = 0.4, size = 1, glow, order = 2 }) {
	return particles(ctx, {
		ramp,
		layer,
		glowLayer,
		count,
		seed,
		spawn: /* glsl */ `
			float a = ${f(turn)} + ((fi + 0.5 * r.x) / ${f(count)} - 0.5) * TAU * ${f(spread)};
			o = ${v2(at)} + vec2(cos(a), sin(a)) * 0.12;
			v = vec2(cos(a), sin(a)) * mix(${f(speed[0])}, ${f(speed[1])}, r.y);
			birth = ${f(start)} + ${f(births)} * r.z;
			life = mix(${f(life[0])}, ${f(life[1])}, r.w);
			size = ${f(size)};
		`,
		drag,
		gravity,
		shape,
		stretch,
		colours,
		heat: [1, 0],
		glow,
		order,
	});
}

// The Arcane Bolt in flight toward the screen's left, on a loop of `period` seconds (the origin is its middle):
// a lilac orb 0.7 studs across with a cream core, a tail 3.9 studs long that tapers smoothly and cools from lilac to indigo, its
// far end flickering away, a cyan ribbon that spirals round it twice a loop, and sparks shed behind. `big` is
// Arcane Burst's orb: larger, with a longer tail and a wider ribbon.
function createArcaneBolt(ctx, { period = 0.3, big = false } = {}) {
	const ramp = ARCANA;
	const W = big ? 0.46 : 0.36;
	const H = big ? -0.7 : -0.55;
	const TL = big ? 4.6 : 3.9;
	const amp = big ? 0.24 : 0.17;
	const glsl = /* glsl */ `
		const float W = ${f(W)};
		const float TL = ${f(TL)};
		// The tail's half-width x studs behind the head: as wide as the orb there, tapering to a point.
		float tailW(float x) { return W * 0.85 * pow(clamp(1.0 - x / TL, 0.0, 1.0), 1.3); }
		// The cyan ribbon that spirals round the tail at x: its height, its slope, and whether it passes in front.
		// It hugs the tail, a little wider than it, and turns twice a loop.
		float ribbon(float x, float ph, out float slope, out float front) {
		float env = smoothstep(0.0, 0.35, x) * (1.0 - smoothstep(TL * 0.55, TL * 0.9, x));
		float a = ${f(amp)} * env + tailW(x) * 0.6;
		float w = TAU * x / 1.5 - TAU * ph * 2.0;
		front = cos(w);
		slope = a * TAU / 1.5 * cos(w);
		return a * sin(w);
		}
		void draw() {
			float ph = uT / ${f(period)};
			vec2 q = P - vec2(${f(H)}, 0.0);
			float x = q.x;
			float r = length(q);
#ifdef SOFT
			float u = clamp(x / TL, 0.0, 1.0);
			if (x > 0.0) add(uRamp[2], 0.4 * exp(-q.y * q.y / (0.02 + 0.06 * u)) * (1.0 - u));
			add(uRamp[4], 0.55 * exp(-r * r / (W * W * 3.0)));
#else
			float px = uSPP;
			int k = -1;
			// The tail: a smooth taper, its middle paler than its edges, cooling from lilac to indigo; a few pixels of
			// its far end break up and flicker.
			if (x > 0.0 && x < TL) {
			float u = x / TL;
			float w = tailW(x) + 0.3 * px;
			bool flick = u > 0.7 && hash21(vec2(floor(x / px), floor(ph * 6.0))) < (u - 0.7) * 2.0;
			if (abs(q.y) < w && !flick) {
			float c = abs(q.y) / w;
			k = u < 0.2 ? (c < 0.4 ? 5 : 4) : u < 0.45 ? (c < 0.45 ? 4 : 3) : u < 0.75 ? (c < 0.5 ? 3 : 2) : (c < 0.5 ? 2 : 1);
			}
			}
			float slope;
			float front;
			float y = ribbon(x, ph, slope, front);
			if (x > 0.08 && x < TL * 0.9 && abs(q.y - y) < 0.55 * px * sqrt(1.0 + slope * slope)) {
			if (front > 0.0) k = front > 0.6 ? 7 : 3;
			else if (k < 0) k = 1;
			}
			if (r < W) k = r < W * 0.4 ? 6 : r < W * 0.72 ? 5 : 4;
			else if (r < W + px && x < 0.05) k = 3;
			if (k >= 0) put(k);
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "bolt", glow: "glow", glsl, order: 2 }),
		particles(ctx, {
			ramp,
			layer: "bolt",
			glowLayer: "glow",
			count: big ? 16 : 12,
			seed: 31,
			period,
			spawn: /* glsl */ `
				o = vec2(${f(H)} + r.x * 0.5, (r.y - 0.5) * ${f(W * 1.4)});
				v = vec2(mix(3.0, 7.0, r.z), (r.w - 0.5) * 3.0);
				birth = fi / ${f(big ? 16 : 12)} * ${f(period)};
				life = mix(0.12, 0.24, s.x);
				size = floor(s.y * 1.9);
			`,
			drag: 4,
			shape: "plus",
			colours: [7, 3, 4, 5],
			heat: [1, 0],
			order: 1,
			glow: { colour: 4, alpha: 0.3, reach: 1.5 },
		}),
	]);
}

// An arcane hit at the target's middle, one shot (Arcane Bolt's, and with `big` Arcane Burst's nova):
// - frames 0 and 1: a violet star as big as the foe (4.6 studs across its points; 6 for the nova) round a lilac-white
//   core, outlined in indigo, with a diagonal glint across it, gone by 0.12 s;
// - a ring of eight runes (twelve for the nova) round the foe, 4 studs across, that light in turn from 0.03 s and then
//   turn and collapse inward onto the foe, faster as they close, until they meet at its middle by 0.3 s (0.36), where a
//   small lilac flash pops and throws sparks round it;
// - three broken arcs that swirl out flat on the stage and cool from lilac to cyan, sparks thrown on along the bolt's
//   way (toward the screen's left) and a few round it, and motes that drift up after it. The nova also sends a
//   shockwave over the ground and a ring round the foe.
function createArcaneHit(ctx, { big = false } = {}) {
	const ramp = ARCANA;
	const S = battleSquash(ctx);
	const reach = big ? 3.4 : 1.9;
	const RR = big ? 2.75 : 2.0;
	const N = big ? 12 : 8;
	const T0 = 0.03;
	const T1 = big ? 0.36 : 0.3;
	const arcs = /* glsl */ `
		${MAGE_GLSL}
		// The arcs: the colour at p, or -1. On the stage plane (squashed to 0.35), each spans about a third of a
		// turn, swirls as it runs out and tapers from its head to its tail.
		int arcAt(vec2 p, out float glow) {
			glow = 0.0;
			int best = -1;
			for (int i = 0; i < 3; i++) {
				float fi = float(i);
				float k = (uT - 0.02 - 0.035 * fi) / ${f(big ? 0.42 : 0.32)};
				if (k < 0.0 || k >= 1.0) continue;
				float R = mix(0.35, ${f(reach)} * (1.0 - 0.12 * fi), ease3(k));
				vec2 q = vec2(p.x, (p.y + ${f(big ? 0.3 : 0.15)} * fi - 0.1) / 0.35);
				float r = length(q);
				float a = atan(q.y, q.x);
				float a0 = fi * 2.1 + 0.6 + 2.2 * ease3(k);
				float along = fract((a0 - a) / TAU);
				float span = 0.32 * (1.0 - 0.3 * k);
				if (along > span) continue;
				float s = along / span;
				float w = (2.4 * (1.0 - s) * (1.0 - 0.6 * k) + 0.4) * uSPP;
				float d = ringS(q, R, vec2(1.0, 0.35));
				glow = max(glow, (1.0 - k) * (1.0 - s) * exp(-d * d / 0.02));
				if (abs(d) < 0.5 * w) best = s < 0.18 ? (k < 0.5 ? 5 : 4) : s < 0.5 ? (k < 0.6 ? 4 : 3) : 7;
			}
			return best;
		}
		void draw() {
			float g;
			int c = arcAt(P, g);
#ifdef SOFT
			add(uRamp[3], 0.45 * g);
#else
			if (c >= 0) put(c);
#endif
		}
	`;
	// The rune ring: k runs 0 to 1 from T0 to T1; its radius closes as 1 - k^2, so it gathers speed, and it turns a
	// little more each frame. Each rune lights in turn over the first fifth; the runes go once they would crowd
	// (radius 0.6 studs), and the ring's line, a broken circle between them, closes on to the middle.
	const runes = /* glsl */ `
		${RUNE_GLSL}
		void draw() {
			float k = (uT - ${f(T0)}) / ${f(T1 - T0)};
			if (k < 0.0 || k >= 1.0) return;
			float R = ${f(RR)} * (1.0 - k * k);
			float turn = 0.4 + 2.2 * k * k;
			float r = length(P);
			float a = atan(P.y, P.x) - turn;
			float i = floor(a / ${f((2 * Math.PI) / N)} + 0.5);
			float lit = clamp((k - 0.2 * fract(i / ${f(N)} + 0.5)) / 0.05, 0.0, 1.0);
			int c = R > 0.6 ? ringRune(P, ${f(N)}, R, turn, 8, 0) : 0;
			float line = abs(r - R);
			// Between the runes only: the line breaks where each rune stands.
			float gap = abs(fract(a / ${f((2 * Math.PI) / N)} + 0.5) - 0.5) * ${f((2 * Math.PI) / N)} * R;
#ifdef SOFT
			add(uRamp[3], 0.4 * (0.4 + 0.6 * k) * exp(-line * line / 0.03));
			if (c > 0 && lit > 0.0) add(uRamp[4], 0.35 * lit);
#else
			if (c == 1 && lit > 0.5) {
				put(k < 0.55 ? 5 : 4);
				return;
			}
			if (c == 2 && lit > 0.5) {
				put(1);
				return;
			}
			if (gap > 0.32 && line < 0.5 * uSPP * (1.0 + step(0.6, k))) put(k < 0.5 ? 3 : 4);
#endif
		}
	`;
	const pieces = [
		piece(ctx, { ramp, layer: "hit", glow: "glow", glsl: arcs, order: 2 }),
		piece(ctx, { ramp, layer: "hit", glow: "glow", glsl: runes, order: 3 }),
		sparks(ctx, ramp, { layer: "hit", glowLayer: "glow", count: big ? 16 : 12, seed: 4, speed: big ? [8, 14] : [6, 11], life: [0.12, 0.26], drag: 5, gravity: [0, -6], spread: 0.28, turn: Math.PI, colours: [7, 3, 4, 5], glow: { colour: 4, alpha: 0.35, reach: 2 } }),
		sparks(ctx, ramp, { layer: "hit", glowLayer: "glow", count: big ? 10 : 8, seed: 9, speed: [4, 8], life: [0.1, 0.2], drag: 5, gravity: [0, -6], spread: 1, colours: [7, 3, 4], glow: { colour: 4, alpha: 0.3, reach: 2 } }),
		// The pop where the runes meet, and the sparks it throws.
		burst(ctx, ramp, { layer: "hit", glowLayer: "glow", start: T1 - 0.025, grow: 0.015, hold: 0.025, fade: 0.07, radius: big ? 1.1 : 0.8, inner: 0.4, spikes: 8, sharp: 3, alt: 0.4, phase: 22, rim: 1, rimOut: true, core: 0.3, bands: [5, 4, 3], order: 4, glow: { colour: 4, alpha: 0.45, reach: 0.6 } }),
		sparks(ctx, ramp, { layer: "hit", glowLayer: "glow", start: T1 - 0.02, births: 0.01, count: big ? 12 : 9, seed: 17, speed: [5, 9], life: [0.1, 0.18], drag: 6, gravity: [0, -4], spread: 1, shape: "plus", colours: [7, 4, 5], glow: { colour: 4, alpha: 0.3, reach: 2 } }),
		particles(ctx, {
			ramp,
			layer: "hit",
			glowLayer: "glow",
			count: big ? 14 : 9,
			seed: 5,
			spawn: /* glsl */ `
				o = vec2((r.x - 0.5) * ${f(big ? 2.4 : 1.4)}, (r.y - 0.5) * ${f(big ? 1.6 : 1.0)});
				v = vec2((r.z - 0.5) * 0.6, mix(0.8, 1.8, r.w));
				birth = ${f(big ? 0.1 : 0.08)} + ${f(big ? 0.2 : 0.16)} * s.z;
				life = mix(${f(big ? 0.32 : 0.24)}, ${f(big ? 0.46 : 0.38)}, s.w);
				size = floor(s.x * 1.99);
			`,
			drag: 1.5,
			shape: "plus",
			twinkle: 30,
			colours: [7, 4, 5],
			heat: [1, 0],
			order: 3,
			glow: { colour: 7, alpha: 0.3, reach: 2 },
		}),
		// The star, as big as the foe, and its glint.
		burst(ctx, ramp, { layer: "hit", glowLayer: "glow", start: -0.006, grow: 0.012, hold: 0.03, fade: 0.075, radius: big ? 3.0 : 2.3, inner: 0.2, spikes: 8, sharp: 4, alt: 0.45, phase: 22.5, rim: 1, rimOut: true, core: 0.22, bands: [6, 5, 4, 3, 2], order: 5, glow: { colour: 4, alpha: 0.6, reach: 1.0 } }),
		glint(ctx, ramp, { layer: "hit", start: -0.006, grow: 0.015, hold: 0.03, fade: 0.08, reach: big ? 2.6 : 1.7, pinch: 0.42, phase: 45, rim: -1, bands: [6, 5, 4], order: 6 }),
	];
	if (big) {
		pieces.push(
			ring(ctx, ramp, { layer: "hit", glowLayer: "glow", at: [0, GROUND], start: 0.02, life: 0.4, from: 0.5, to: 3.3, width: 0.3, widthEnd: 0.08, squash: S, rim: 1, rimOut: true, bands: [5, 4, 3, 7], breakup: 0.5, seed: 12, order: 1, glow: { colour: 3, alpha: 0.4, reach: 0.4 } }),
			ring(ctx, ramp, { layer: "hit", glowLayer: "glow", start: 0.01, life: 0.26, from: 0.6, to: 3.0, width: 0.26, widthEnd: 0.06, rim: 1, rimOut: true, bands: [6, 5, 4, 3], breakup: 0.6, seed: 13, order: 1, glow: { colour: 4, alpha: 0.4, reach: 0.4 } }),
		);
	}
	return assemble(ramp, pieces);
}

// The Frost Lance in flight toward the screen's left, on a loop of `period` seconds (the origin is its middle):
// a faceted ice spear 2.4 studs long and 8 art pixels at its widest, seen a little from above: a lit upper
// facet, a cyan side facet and a dark lower one under a pale ridge from its point, a glint that runs down the
// ridge once a loop, a navy rim and a back of broken ice (three jagged spikes). Behind it, a cyan vapour trail
// 3 studs long breaks into wisps, and chips of ice drop off and fall. Its glow is a cold aura and the trail.
function createFrostLance(ctx, { period = 0.3 } = {}) {
	const ramp = ICE;
	const glsl = /* glsl */ `
		const float TIP = -1.3;
		const float BACK = 0.62;
		// The spear's top and bottom edges at x: straight edges to a sharp point, then a straight body.
		float topAt(float x) { return x < -0.7 ? 0.34 * (x - TIP) / 0.6 : 0.34; }
		float botAt(float x) { return x < -0.7 ? -0.34 * (x - TIP) / 0.6 : -0.34; }
		// The ridge between the upper and the side facets, and the edge above the lower facet: straight lines
		// from the point.
		float ridgeAt(float x) { return x < -0.85 ? 0.1 * (x - TIP) / 0.45 : 0.1; }
		float lowAt(float x) { return x < -0.85 ? -0.13 * (x - TIP) / 0.45 : -0.13; }
		// The broken back: three spikes of ice, upper, middle and lower.
		bool backShard(vec2 p, out bool lit) {
			lit = false;
			for (int i = 0; i < 3; i++) {
				float fi = float(i);
				float y0 = 0.21 - fi * 0.22;
				float len = fi == 1.0 ? 0.5 : fi == 0.0 ? 0.36 : 0.26;
				float hw = fi == 1.0 ? 0.13 : 0.12;
				float u = (p.x - BACK + 0.04) / len;
				// Each spike leans a little off the line of flight.
				float yc = y0 + (fi - 1.0) * 0.06 * u;
				if (u >= 0.0 && u <= 1.0 && abs(p.y - yc) < hw * (1.0 - u) + 0.01) {
					lit = p.y > yc;
					return true;
				}
			}
			return false;
		}
		// 0 off it; 1 the body; 2 a back spike.
		int partAt(vec2 p, out bool lit) {
			lit = false;
			if (p.x >= TIP && p.x <= BACK && p.y <= topAt(p.x) && p.y >= botAt(p.x)) return 1;
			if (backShard(p, lit)) return 2;
			return 0;
		}
		void draw() {
			float ph = uT / ${f(period)};
#ifdef SOFT
			// The vapour trail, cyan, and a cold aura round the spear.
			float tr = exp(-P.y * P.y / 0.04) * smoothstep(4.0, 1.0, P.x) * smoothstep(0.4, 1.0, P.x);
			add(uRamp[2], 0.32 * tr * (0.75 + 0.25 * vnoiseX(vec2(P.x * 3.0 - ph * 9.0, 1.0), 9.0)));
			vec2 a = (P - vec2(-0.25, 0.0)) / vec2(1.25, 0.5);
			add(uRamp[3], 0.3 * exp(-dot(a, a) * 1.6));
#else
			float px = uSPP;
			bool lit;
			int part = partAt(P, lit);
			if (part == 0) {
				bool l2;
				if (partAt(P + vec2(px, 0.0), l2) > 0 || partAt(P - vec2(px, 0.0), l2) > 0 || partAt(P + vec2(0.0, px), l2) > 0 || partAt(P - vec2(0.0, px), l2) > 0) {
					put(0);
					return;
				}
				// Vapour: two broken wisps behind it, cyan, then mist.
				for (int i = 0; i < 2; i++) {
					float y = (float(i) - 0.5) * 0.24 + 0.05 * sin(P.x * 3.0 + float(i) * 2.0 - ph * TAU);
					if (P.x > 1.05 && P.x < 3.7 && abs(P.y - y) < 0.5 * px) {
						float n = vnoiseX(vec2(P.x * 3.0 + ph * 12.0, float(i) * 5.0), 12.0);
						if (n > mix(0.3, 0.75, (P.x - 1.05) / 2.65)) put(P.x < 2.0 ? 3 : P.x < 2.9 ? 2 : 7);
					}
				}
				return;
			}
			if (part == 2) {
				put(lit ? 3 : 2);
				return;
			}
			float r = ridgeAt(P.x);
			float lo = lowAt(P.x);
			// The glint runs from the back of the ridge to its point once a loop.
			float glint = abs(P.x - mix(0.7, TIP, fract(ph)));
			if (abs(P.y - r) < 0.5 * px) put(glint < 1.5 * px ? 5 : P.x < -0.2 ? 4 : 3);
			else if (P.y > r) put(3);
			else if (P.y > lo) put(2);
			else put(1);
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "lance", glow: "glow", glsl, order: 2 }),
		// Chips of ice that drop off its back and fall away.
		particles(ctx, {
			ramp,
			layer: "lance",
			count: 10,
			seed: 7,
			period,
			spawn: /* glsl */ `
				o = vec2(mix(0.2, 1.0, r.x), (r.y - 0.5) * 0.45);
				v = vec2(mix(1.5, 3.5, r.z), mix(-0.2, 0.6, r.w));
				birth = fi / 10.0 * ${f(period)};
				life = ${f(period * 0.9)};
				size = floor(s.x * 1.6);
			`,
			drag: 2,
			gravity: [0, -9],
			shape: "dot",
			colours: [2, 3],
			heat: [1, 0],
			order: 1,
		}),
	]);
}

// Frost bursting on the target, one shot at its middle (the hit is its first frame): a crisp six-point star for
// two frames, then seven faceted ice crystals grow from its feet and its middle in 0.06 s (cyan bodies, a lit
// and a dark face, a pale edge and a navy rim), stand until 0.2 s and shatter into thin slivers that fly and
// fall. Frost spreads 2 studs over the ground and melts away by 0.6 s; a low, dark mist (light only, no paint)
// rolls along the ground, and twinkles hang in the cold air.
function createFrostBurst(ctx) {
	const ramp = ICE;
	const S = battleSquash(ctx);
	// The crystals: base x, base y, angle from straight up (degrees, + leans left), length, half-width.
	const SPIKES = [
		[-0.6, GROUND, 30, 1.2, 0.2],
		[-0.2, GROUND, 9, 2.0, 0.27],
		[0.25, GROUND, -12, 1.65, 0.24],
		[0.7, GROUND, -34, 1.1, 0.19],
		[0.0, GROUND, -2, 1.1, 0.2],
		[-0.3, 0.05, 64, 0.95, 0.17],
		[0.35, -0.3, -68, 0.9, 0.16],
	];
	const SHATTER = 0.2;
	const spikes = /* glsl */ `
		const int N = ${SPIKES.length};
		const float SP[${SPIKES.length * 5}] = float[${SPIKES.length * 5}](${SPIKES.flat().map((v, i) => f(i % 5 === 2 ? v * RAD : v)).join(", ")});
		// Inside crystal i at p: across (-1 to 1, + its lit left face) and the share of its length; false off it.
		bool spikeAt(int i, vec2 p, float g, out float across, out float along) {
			vec2 b = vec2(SP[i * 5], SP[i * 5 + 1]);
			float a = SP[i * 5 + 2];
			vec2 d = vec2(-sin(a), cos(a));
			vec2 n = vec2(-d.y, d.x);
			// Each grows a little after the one before.
			float gi = clamp(g * 1.25 - float(i) * 0.04, 0.0, 1.0);
			float L = SP[i * 5 + 3] * gi;
			float w = SP[i * 5 + 4] * (0.6 + 0.4 * gi);
			float t = dot(p - b, d);
			across = dot(p - b, n);
			along = t / max(L, 1e-3);
			if (t < 0.0 || t > L || gi <= 0.0) return false;
			// A hexagonal prism seen side on: straight sides to 0.7, then a point.
			float hw = along < 0.7 ? w : w * (1.0 - (along - 0.7) / 0.3);
			across /= max(hw, 1e-3);
			return abs(across) <= 1.0;
		}
		float growth() { return uT < 0.0 ? 0.0 : ease3(uT / 0.06); }
		bool anySpike(vec2 p, out float across, out float along) {
			if (uT >= ${f(SHATTER)}) return false;
			float g = growth();
			for (int i = 0; i < N; i++) if (spikeAt(i, p, g, across, along)) return true;
			return false;
		}
		void draw() {
			float across;
			float along;
#ifdef SOFT
			if (anySpike(P, across, along)) add(uRamp[3], 0.22);
			// A cold wash over the target while the crystals stand.
			if (uT < 0.3) add(uRamp[2], 0.18 * (1.0 - smoothstep(0.12, 0.3, uT)) * exp(-dot(P + vec2(0.0, 0.5), P + vec2(0.0, 0.5)) / 1.4));
#else
			float a2;
			float b2;
			if (anySpike(P, across, along)) {
				// Just before it shatters, cracks run through it.
				bool crack = uT > ${f(SHATTER - 0.05)} && hash21(floor(P / uSPP)) > 0.86;
				if (crack) put(4);
				else if (along > 0.9) put(4);
				else if (across > 0.8 && along < 0.75) put(4);
				else if (across > 0.05) put(3);
				else if (across > -0.7) put(2);
				else put(1);
				return;
			}
			float px = uSPP;
			if (anySpike(P + vec2(px, 0.0), a2, b2) || anySpike(P - vec2(px, 0.0), a2, b2) || anySpike(P + vec2(0.0, px), a2, b2) || anySpike(P - vec2(0.0, px), a2, b2)) put(0);
#endif
		}
	`;
	// The frost on the ground under the target: a patch that spreads to 2 studs, ticks of crystal out from its
	// middle and glints, worn away by noise from 0.25 s. The mist: dark, low and soft (light only).
	const floor = /* glsl */ `
		void draw() {
			vec2 q = P - vec2(0.0, ${f(GROUND)});
			vec2 g = vec2(q.x, q.y / ${f(S)});
			float r = length(g);
			float a = atan(g.y, g.x);
			float R = 2.0 * ease3((uT - 0.02) / 0.22) * (0.8 + 0.3 * vnoise(vec2(a * 3.0, 1.0)));
			float wear = smoothstep(0.25, 0.6, uT);
#ifdef SOFT
			// The mist rolls out low along the ground.
			float m = (1.0 - smoothstep(0.3, 0.62, uT)) * smoothstep(0.02, 0.1, uT);
			float spread = mix(0.8, 1.8, ease3(uT / 0.4));
			float lump = 0.65 + 0.35 * vnoise(vec2(P.x * 2.5 - uT * 2.0, 2.0));
			add(uRamp[6], 0.42 * m * lump * exp(-P.x * P.x / (spread * spread)) * (1.0 - smoothstep(2.2, 3.1, abs(P.x))) * exp(-(q.y - 0.2) * (q.y - 0.2) / 0.12));
			if (uT >= 0.02 && r <= R) add(uRamp[2], 0.26 * (1.0 - wear) * (1.0 - r / max(R, 1e-3)));
#else
			if (uT < 0.02) return;
			// Rime: sparse dark frost inside the front, worn away by noise.
			float n = vnoise(g * 5.0);
			if (r < R && n > 0.7 && n > wear * 1.1 + 0.6) put(1);
			// Small upright crystals stand up over the ground as the front reaches them and melt from 0.3 s,
			// the nearer drawn over the farther.
			float best = -1e3;
			int k = -1;
			for (int i = 0; i < 14; i++) {
				vec4 h = hash41(float(i) * 4.37 + 2.1);
				float a = (float(i) + 0.7 * h.x) / 14.0 * TAU;
				float rr = mix(0.45, 1.85, h.y);
				float born = 0.02 + 0.22 * pow(rr / 2.0, 1.5);
				float grow = ease3((uT - born) / 0.06) * (1.0 - smoothstep(0.3 + 0.15 * h.z, 0.55 + 0.05 * h.z, uT));
				if (grow <= 0.0) continue;
				vec2 base = vec2(cos(a) * rr, ${f(GROUND)} + sin(a) * rr * ${f(S)});
				vec2 c = cellsFrom(base);
				float hgt = floor(mix(2.0, 5.0, h.w) * grow + 0.5);
				if (hgt < 1.0) continue;
				float wid = hgt >= 4.0 ? 1.0 : 0.0;
				// A sliver: wid art pixels either side of its middle at the foot, one at the point.
				float y = c.y;
				if (y < 0.0 || y > hgt) continue;
				float hw = y >= hgt - 1.0 ? 0.0 : wid;
				if (abs(c.x) > hw) continue;
				if (-base.y < best) continue;
				best = -base.y;
				k = y == hgt && hgt >= 3.0 ? 4 : c.x < 0.0 || hw == 0.0 ? 3 : 2;
			}
			if (k >= 0) put(k);
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "frost", glow: "glow", glsl: floor, order: 1 }),
		piece(ctx, { ramp, layer: "frost", glow: "glow", glsl: spikes, order: 3 }),
		// The slivers the crystals shatter into: thin streaks, mostly pale cyan, thrown out and falling.
		particles(ctx, {
			ramp,
			layer: "frost",
			glowLayer: "glow",
			count: 24,
			seed: 8,
			spawn: /* glsl */ `
				float a = (fi + r.x) / 24.0 * TAU;
				vec2 out_ = vec2(cos(a), sin(a) * 0.7 + 0.45);
				o = vec2((r.y - 0.5) * 1.2, mix(${f(GROUND + 0.2)}, 0.5, r.z));
				v = out_ * mix(2.5, 6.0, r.w);
				birth = ${f(SHATTER)} + 0.02 * s.x;
				life = mix(0.18, 0.36, s.y);
				size = 1.0;
			`,
			drag: 2.5,
			gravity: [0, -12],
			shape: "streak",
			stretch: 0.6,
			colours: [2, 3, 3, 3, 4],
			heat: [0.85, 0],
			order: 4,
			glow: { colour: 3, alpha: 0.22, reach: 1.5 },
		}),
		// Chips that break off as the crystals grow.
		particles(ctx, {
			ramp,
			layer: "frost",
			count: 8,
			seed: 3,
			spawn: /* glsl */ `
				float a = mix(0.35, 2.8, r.x);
				o = vec2((r.y - 0.5) * 1.0, ${f(GROUND + 0.4)} + r.z * 1.0);
				v = vec2(cos(a), sin(a)) * mix(2.0, 3.5, r.w);
				birth = 0.03 + 0.05 * s.x;
				life = mix(0.2, 0.3, s.y);
				size = 0.0;
			`,
			drag: 1.5,
			gravity: [0, -10],
			shape: "dot",
			colours: [2, 3],
			heat: [1, 0],
			order: 4,
		}),
		particles(ctx, {
			ramp,
			layer: "frost",
			glowLayer: "glow",
			count: 10,
			seed: 11,
			spawn: /* glsl */ `
				o = vec2((r.x - 0.5) * 2.2, mix(${f(GROUND + 0.1)}, 0.8, r.y));
				v = vec2(0.0, 0.5);
				birth = 0.12 + 0.34 * r.z;
				life = mix(0.15, 0.25, r.w);
				size = 1.0;
			`,
			shape: "plus",
			twinkle: 40,
			colours: [3, 4],
			heat: [1, 0],
			order: 5,
			glow: { colour: 3, alpha: 0.3, reach: 1.5 },
		}),
		burst(ctx, ramp, { layer: "frost", glowLayer: "glow", at: [0, 0.15], start: 0, grow: 0.015, hold: 0.025, fade: 0.04, radius: 1.05, inner: 0.16, spikes: 6, sharp: 5, alt: 0, phase: 90, rim: 1, rimOut: true, core: 0.2, bands: [5, 4, 3], order: 6, glow: { colour: 3, alpha: 0.55, reach: 0.8 } }),
	]);
}

// Thunder on each target, one shot at its middle (the ground is 1.8 studs below). A faint branching leader
// feels down from above the view for 0.065 s; then the bolt strikes the ground: a jagged line that kinks
// between its joints, 1 art pixel thin up high and 5 at the ground, with three forked branches, re-forming
// every 0.04 s. Its first two shapes (0.065 to 0.145 s) are the return stroke, a cream core in pale blue
// shoulders while the sky round it flashes; after them it flickers in blue, some shapes dim, and from 0.3 s a
// thin afterglow breaks up. Where it strikes: a white burst for three frames (the only white), a ring and
// cracks over the ground, sparks that splash 1.5 studs, arcs that crackle and a pool of blue light that fades
// by 0.35 s. Its top thins and breaks up 1.4 studs below the frame's top, so the frame never cuts it. The bolt
// lands 0.065 s in.
function createThunderStrike(ctx, { top = 17.4 } = {}) {
	const ramp = STORM;
	const S = battleSquash(ctx);
	const glsl = /* glsl */ `
		const int NS = 16;
		const float TOP = ${f(top)};
		const float GR = ${f(GROUND)};
		// Node j of the bolt of seed e: a random walk from the top that ends at the strike, clamped near the
		// middle. (Each node sums its own steps: a global array of nodes drew the whole frame in the bake's Chrome.)
		vec2 node(int j, float e, float jag) {
			float x = 0.0;
			float sum = 0.0;
			for (int m = 0; m < NS; m++) {
				float st = (hash21(vec2(float(m) + 1.0, e)) - 0.5) * jag;
				sum += st;
				if (m < j) x += st;
			}
			float t = float(j) / float(NS);
			return vec2(clamp(x - sum * t, -0.7, 0.7), mix(TOP, GR, t));
		}
		// The distance to the segment a b, which kinks at its middle (pushed sideways).
		float kinked(vec2 p, vec2 a, vec2 b, float e, float j) {
			vec2 m = mix(a, b, 0.5) + vec2((hash21(vec2(j * 3.7 + 1.0, e * 1.31 + 0.5)) - 0.5) * 0.44, 0.0);
			return min(sdSeg(p, a, m), sdSeg(p, m, b));
		}
		// The distance to the bolt above the height stop, the distance to its branches (br, when branches is
		// true), and the share of the way down there.
		float boltDist(vec2 p, float e, float jag, bool branches, float stop, out float down, out float br) {
			float d = 1e3;
			br = 1e3;
			down = clamp((TOP - p.y) / (TOP - GR), 0.0, 1.0);
			vec2 a = node(0, e, jag);
			for (int j = 0; j < NS; j++) {
				vec2 b = node(j + 1, e, jag);
				if (a.y < stop) break;
				if (b.y < stop) b = mix(a, b, (a.y - stop) / (a.y - b.y));
				d = min(d, kinked(p, a, b, e, float(j)));
				if (branches && (j == 3 || j == 7 || j == 11)) {
					// A branch forks off, kinks once and forks again at its end.
					vec4 h = hash41(float(j) * 1.7 + e * 5.3);
					float side = h.x < 0.5 ? -1.0 : 1.0;
					vec2 c = b + vec2(side * mix(0.35, 0.55, h.y), -mix(0.55, 0.9, h.z));
					vec2 c2 = c + vec2(side * mix(0.2, 0.45, h.w), -mix(0.5, 0.8, h.y));
					vec2 c3 = c2 + vec2(side * 0.25, -0.35);
					vec2 c4 = c2 + vec2(-side * 0.1, -0.45);
					br = min(br, min(min(sdSeg(p, b, c), sdSeg(p, c, c2)), min(sdSeg(p, c2, c3), sdSeg(p, c2, c4))));
				}
				a = b;
			}
			return d;
		}
		void draw() {
			float px = uSPP;
			float down = 0.0;
			float d = 1e3;
			int k = -1;
			float glowMain = 0.0;
			float glowLead = 0.0;
			bool stroke = false;
			// The top thins away and breaks up.
			float top = clamp((TOP - P.y) / 1.4, 0.0, 1.0);
			bool gap = hash21(floor(P / px) + vec2(7.0, floor(uT / 0.04))) > top * 1.6;
			if (uT < 0.065) {
				// The leader: a faint, stepped, branching line that feels down from the top.
				float reach = mix(TOP, GR, pow(clamp(uT / 0.065, 0.0, 1.0), 0.7));
				float br;
				d = boltDist(P, 91.0, 0.6, true, reach, down, br);
				d = min(d, br);
				if (d < 0.5 * px && !gap) k = 2;
				glowLead = exp(-d * d / 0.03);
			} else if (uT < 0.3) {
				float e = floor((uT - 0.065) / 0.04);
				stroke = e < 2.0;
				bool dim = !stroke && hash21(vec2(e, 3.0)) < 0.35;
				float br;
				d = boltDist(P, e + 1.0, 0.7, true, -1e3, down, br);
				// Half its width in art pixels: thin up high, widest at the ground, thinner after the stroke.
				float w = mix(0.8, 2.2, down) * top * (stroke ? 1.0 : 0.7);
				if (!gap || d < 0.5 * px && top > 0.6) {
					if (d < (down > 0.9 && stroke ? 1.0 : 0.5) * px) k = stroke ? 4 : dim ? 2 : 3;
					else if (d < w * px) k = stroke ? 3 : dim ? 1 : 2;
					else if (d < (w + 1.0) * px && down > 0.6 && stroke) k = 2;
					else if (br < 0.5 * px) k = stroke ? 3 : dim ? 1 : 2;
				}
				d = min(d, br + 0.04);
				glowMain = stroke ? 1.0 : dim ? 0.45 : 0.75;
			} else if (uT < 0.42) {
				// The afterglow: the last bolt, thin, dissolving.
				float br;
				d = boltDist(P, floor((0.3 - 0.065) / 0.04) + 1.0, 0.7, false, -1e3, down, br);
				float fade = (uT - 0.3) / 0.12;
				if (d < 0.5 * px && hash21(floor(P / px)) > fade && !gap) k = fade < 0.5 ? 2 : 1;
				glowMain = 0.3 * (1.0 - fade);
			}
#ifdef SOFT
			add(uRamp[1], 0.25 * glowLead * top);
			add(uRamp[2], 0.45 * glowMain * top * exp(-d * d / 0.07));
			add(uRamp[3], 0.35 * glowMain * top * exp(-d * d / 0.012));
			// The sky round the bolt lights for the return stroke.
			if (stroke) add(uRamp[2], 0.16 * exp(-P.x * P.x / 1.4) * (1.0 - smoothstep(TOP - 2.5, TOP + 0.6, P.y)) * smoothstep(GR - 0.6, GR + 0.8, P.y));
			// The pool of light where it strikes.
			float strike = uT < 0.065 ? 0.0 : 1.0 - smoothstep(0.09, 0.35, uT);
			vec2 c = vec2(P.x, (P.y - GR - 0.1) / 0.5);
			add(uRamp[1], 0.22 * strike * exp(-P.x * P.x / 2.2 - (P.y - GR) * (P.y - GR) / 0.3));
			add(uRamp[3], 0.5 * strike * exp(-dot(c, c) / 0.35));
			// The struck ground cools.
			add(uRamp[1], 0.12 * (uT < 0.065 ? 0.0 : 1.0 - smoothstep(0.32, 0.62, uT)) * exp(-P.x * P.x / 0.8 - (P.y - GR) * (P.y - GR) / 0.08));
#else
			if (k >= 0) put(k);
#endif
		}
	`;
	// Arcs that crackle over the ground round the strike, re-forming every 0.04 s.
	const crackle = /* glsl */ `
		void draw() {
			if (uT < 0.08 || uT > 0.32) return;
			float e = floor(uT / 0.04);
			vec2 g = vec2(P.x, (P.y - ${f(GROUND)}) / ${f(S)});
			for (int i = 0; i < 3; i++) {
				vec4 h = hash41(float(i) * 3.1 + e * 7.7);
				vec2 a = vec2(cos(h.x * TAU), sin(h.x * TAU)) * mix(0.2, 0.5, h.y);
				vec2 b = a + vec2(cos(h.z * TAU), sin(h.z * TAU)) * mix(0.6, 1.1, h.w);
				vec2 m1 = mix(a, b, 0.33) + (hash41(e + float(i)).xy - 0.5) * 0.4;
				vec2 m2 = mix(a, b, 0.66) + (hash41(e + float(i) + 9.0).xy - 0.5) * 0.4;
				vec2 sq = vec2(1.0, ${f(S)});
				float d = min(sdSeg(g * sq, a * sq, m1 * sq), min(sdSeg(g * sq, m1 * sq, m2 * sq), sdSeg(g * sq, m2 * sq, b * sq)));
#ifdef SOFT
				add(uRamp[2], 0.3 * exp(-d * d / 0.01));
#else
				if (d < 0.5 * uSPP) put(uT < 0.2 ? 3 : 2);
#endif
			}
		}
	`;
	return assemble(ramp, [
		cracks(ctx, ramp, { layer: "thunder", glowLayer: "glow", at: [0, GROUND], count: 7, length: 1.4, squash: S, seed: 4, start: 0.075, grow: 0.05, life: 0.46, width: 2, bands: [3, 3, 2, 1, 7, 7], order: 1, glow: { colour: 2, alpha: 0.3, reach: 0.25 } }),
		ring(ctx, ramp, { layer: "thunder", glowLayer: "glow", at: [0, GROUND], start: 0.075, life: 0.3, from: 0.3, to: 1.85, width: 0.3, widthEnd: 0.06, squash: S, bands: [3, 2, 1], breakup: 0.5, seed: 9, order: 1, glow: { colour: 2, alpha: 0.4, reach: 0.3 } }),
		piece(ctx, { ramp, layer: "thunder", glow: "glow", glsl: crackle, order: 2 }),
		piece(ctx, { ramp, layer: "thunder", glow: "glow", glsl, order: 3 }),
		sparks(ctx, ramp, { layer: "thunder", glowLayer: "glow", at: [0, GROUND + 0.1], count: 16, seed: 11, start: 0.07, births: 0.03, speed: [3, 7.5], life: [0.18, 0.34], drag: 2, gravity: [0, -14], spread: 0.3, turn: Math.PI / 2, colours: [1, 2, 3, 5], glow: { colour: 2, alpha: 0.35, reach: 2 }, order: 4 }),
		burst(ctx, ramp, { layer: "thunder", glowLayer: "glow", at: [0, GROUND + 0.2], start: 0.065, grow: 0.02, hold: 0.04, fade: 0.045, radius: 1.1, inner: 0.35, spikes: 8, sharp: 3, alt: 0.45, squash: 0.7, core: 0.4, rim: -1, bands: [6, 4, 3, 2], order: 5, glow: { colour: 3, alpha: 0.7, reach: 0.8 } }),
	]);
}

// The light at the mage's staff while it casts, at the staff's tip, `tip` studs from its middle (toward the foes
// and up). `stage` "loop" holds it, a loop of `period` seconds: a cream core (2 art pixels at most) in a lilac
// rim that pulses, a thin four-point flare, six motes that spiral in with short tails, and a ring that closes on
// the tip twice a loop. "in" gathers it over `life` seconds: the motes spiral in from farther out, the ring
// closes once, the core and the flare grow. "out" releases it as the spell leaves (`life` seconds): the flare
// opens wide for two frames, a ring snaps out and four sparks fly toward the foes. `big` (Thunder and Arcane
// Burst, the cast_big pose) is larger, and its loop adds a column of motes rising round the mage.
function createMageCastGlow(ctx, { period = 0.6, tip = [-0.3, 2.1], big = false, stage = "loop", life = 0.3 } = {}) {
	const ramp = ARCANA;
	const s = big ? 1.3 : 1.0;
	const stageId = { loop: 0, in: 1, out: 2 }[stage];
	const glsl = /* glsl */ `
		const vec2 T = ${v2(tip)};
		const int STAGE = ${stageId};
		const float LIFE = ${f(life)};
		// Mote i: where it is at its share u of its way in (0 far out, 1 at the tip), from radius R0.
		vec2 moteAt(int i, float u, float R0) {
			float fi = float(i);
			float rr = R0 * (1.0 - u * u) + 0.08;
			float a = fi * TAU / 6.0 + 2.4 * u * u;
			return T + rr * vec2(cos(a), sin(a));
		}
		// Mote i's share of its way in now (or -1), and a moment before (prev).
		float moteU(int i, float t, out float prev) {
			float fi = float(i);
			if (STAGE == 0) {
				float ph = t / ${f(period)};
				prev = fract((t - 0.03) / ${f(period)} * 2.0 + fi / 6.0);
				return fract(ph * 2.0 + fi / 6.0);
			}
			float k = clamp((t / LIFE) * 1.25 - fi * 0.04, 0.0, 1.0);
			prev = clamp(((t - 0.03) / LIFE) * 1.25 - fi * 0.04, 0.0, 1.0);
			return STAGE == 1 && k < 1.0 ? k : -1.0;
		}
		void draw() {
			float ph = uT / ${f(period)};
			float pulse = 0.5 + 0.5 * cos(TAU * ph * 2.0);
			float k = clamp(uT / LIFE, 0.0, 1.0);
			// How far it has gathered (in), and how strong it shines.
			float gather = STAGE == 1 ? ease3(k) : 1.0;
			vec2 q = P - T;
			float r = length(q);
			float R0 = ${f(0.82 * s)} * (STAGE == 1 ? 1.35 : 1.0);
#ifdef SOFT
			if (STAGE == 2) {
				add(uRamp[3], 0.4 * (1.0 - 0.8 * k) * exp(-r * r / ${f(0.3 * s * s)}));
				add(uRamp[4], 0.5 * (1.0 - smoothstep(0.0, 0.6, k)) * exp(-r * r / ${f(0.05 * s * s)}));
				return;
			}
			add(uRamp[2], 0.22 * max(gather, 0.2) * exp(-r * r / ${f(0.35 * s * s)}));
			add(uRamp[4], (0.3 + 0.12 * pulse) * gather * exp(-r * r / ${f(0.04 * s * s)}));
#else
			float px = uSPP;
			int c = -1;
			if (STAGE == 2) {
				// The release: a wide flare for two frames, a ring that snaps out, sparks toward the foes.
				if (k < 0.4 && star4(q, ${f(0.75 * s)} * (0.75 + 0.6 * k), 0.36) <= 0.0) c = r < ${f(0.1 * s)} ? 6 : r < ${f(0.28 * s)} ? 5 : r < ${f(0.5 * s)} ? 4 : 3;
				float R = mix(0.25, ${f(0.95 * s)}, ease3(k));
				if (abs(r - R) < 0.5 * px && k > 0.15 && hash21(floor(P / px)) > k * 0.6) c = k < 0.5 ? 4 : 2;
				for (int i = 0; i < 4; i++) {
					float fi = float(i);
					vec2 a = T + vec2(-(0.2 + ${f(1.1 * s)} * ease3(k)) * (0.8 + 0.1 * fi), (fi - 1.5) * 0.14 * (1.0 + k));
					vec2 cs = cellsFrom(a);
					if (abs(cs.y) < 0.5 && cs.x >= 0.0 && cs.x <= 2.0 * (1.0 - k) + 0.5) c = cs.x < 0.5 ? 4 : 3;
				}
				if (c >= 0) put(c);
				return;
			}
			// The ring that closes on the tip: twice a loop, or once as it gathers.
			float u2 = STAGE == 0 ? fract(ph * 2.0) : k;
			float R = mix(STAGE == 0 ? ${f(0.75 * s)} : ${f(1.15 * s)}, 0.18, u2 * u2);
			if (u2 < 0.85 && abs(r - R) < 0.5 * px) c = u2 < 0.5 ? 2 : 3;
			// The motes and their tails.
			for (int i = 0; i < 6; i++) {
				float prev;
				float u = moteU(i, uT, prev);
				if (u < 0.0) continue;
				vec2 m = moteAt(i, u, R0);
				if (dotStamp(cellsFrom(m), u > 0.6 ? 1.0 : 0.0)) {
					c = u < 0.4 ? 3 : 4;
					continue;
				}
				if (prev < u && sdSeg(P, m, moteAt(i, prev, R0)) < 0.5 * px && c < 0) c = 2;
			}
			if (gather > 0.35 && star4(q, (${f(0.32 * s)} + ${f(0.12 * s)} * pulse) * gather, 0.36) <= 0.0) c = r < ${f(0.16 * s)} ? 5 : r < ${f(0.28 * s)} ? 4 : 3;
			// The core: cream, 2 art pixels at most, in a pale rim.
			vec2 cc = cellsFrom(T);
			float n = STAGE == 1 ? floor(gather * 1.6) : (pulse > 0.5 ? 1.0 : 0.0);
			if (STAGE == 0 || gather > 0.2) {
				if (dotStamp(cc, n)) c = 6;
				else if (dotStamp(cc, n + 2.0) && !(abs(cc.x - 0.5) > n * 0.5 + 0.9 && abs(cc.y - 0.5) > n * 0.5 + 0.9)) c = 4;
			}
			if (c >= 0) put(c);
#endif
		}
	`;
	const pieces = [piece(ctx, { ramp, layer: "cast", glow: "glow", glsl, order: 2 })];
	if (big && stage === "loop") {
		pieces.push(
			particles(ctx, {
				ramp,
				layer: "cast",
				glowLayer: "glow",
				count: 14,
				seed: 17,
				period,
				spawn: /* glsl */ `
					float side = mod(fi, 2.0) < 0.5 ? -1.0 : 1.0;
					o = vec2(side * mix(0.55, 1.1, r.x), ${f(GROUND)} + r.y * 0.8);
					v = vec2(-side * 0.25, mix(4.0, 6.5, r.z));
					birth = fi / 14.0 * ${f(period)};
					life = mix(0.4, 0.55, r.w);
					size = floor(s.x * 1.6);
				`,
				drag: 0.8,
				shape: "streak",
				stretch: 0.5,
				colours: [1, 2, 3, 4],
				heat: [0.8, 0],
				order: 1,
				glow: { colour: 3, alpha: 0.3, reach: 2 },
			}),
		);
	}
	return assemble(ramp, pieces);
}

// Mana Ward on an ally, one shot at its middle: a bubble 3 by 4.4 studs grows out of the body with an
// overshoot, its rim brighter toward its edge with a highlight up at its left; a band of light sweeps across
// it and lights a few hexagonal cells as it passes; then it shrinks into the body and leaves a small blue
// shield mark that rises and fades, all gone by 1 s.
function createManaWardAura(ctx) {
	const ramp = WARD;
	const glsl = /* glsl */ `
		${MAGE_GLSL}
		const vec2 HS = vec2(1.0, 1.7320508);
		vec4 hexCell(vec2 p) {
			vec2 a = mod(p, HS) - HS * 0.5;
			vec2 b = mod(p - HS * 0.5, HS) - HS * 0.5;
			vec2 g = dot(a, a) < dot(b, b) ? a : b;
			return vec4(g, p - g);
		}
		float hexDist(vec2 g) {
			g = abs(g);
			return max(dot(g, normalize(HS)), g.x);
		}
		// The bubble's scale now: grows with an overshoot, holds, shrinks into the body.
		float scaleNow() {
			if (uT < 0.0) return 0.0;
			if (uT < 0.6) return mix(0.25, 1.0, outBack(uT / 0.16));
			return 1.0 - 0.8 * ease3((uT - 0.6) / 0.22);
		}
		// The shield mark: <= 0 inside; it shows from 0.72 s and rises.
		float shield(vec2 p, out float k) {
			k = (uT - 0.7) / 0.32;
			if (k < 0.0 || k >= 1.0) return 1.0;
			vec2 q = (p - vec2(0.0, 0.3 + 0.6 * ease3(k))) / (1.1 + 0.35 * outBack(k / 0.3)) / (1.0 - 0.3 * smoothstep(0.7, 1.0, k));
			float top = q.y - 0.26;
			float body = max(abs(q.x) - 0.22, -q.y - 0.32 + abs(q.x) * 0.9);
			return max(body, top);
		}
		void draw() {
			float sc = scaleNow();
			vec2 c = vec2(0.0, 0.15);
			vec2 q = (P - c) / max(sc, 0.05);
			vec2 e = q / vec2(1.5, 2.2);
			float re = length(e);
			// The distance on the screen to the bubble's rim, an ellipse 3 by 4.4 studs.
			float d = ringS(e, 1.0, vec2(1.5, 2.2)) * sc;
			float sweep = (uT - 0.15) / 0.4;
			float band_ = abs(q.x * 0.8 - q.y * 0.6 - mix(-2.6, 2.6, sweep));
			bool lit = sweep > 0.0 && sweep < 1.0 && band_ < 0.45;
			float out_ = uT > 0.6 ? ease3((uT - 0.6) / 0.22) : 0.0;
			float sk;
			float sh = shield(P, sk);
#ifdef SOFT
			if (uT < 0.84) {
				add(uRamp[2], (0.1 + 0.18 * smoothstep(0.6, 1.0, re)) * step(re, 1.0) * (1.0 - out_));
				add(uRamp[3], 0.3 * softBand(d, 0.12) * (1.0 - out_));
				if (lit && re < 1.0) add(uRamp[3], 0.18);
			}
			if (sk >= 0.0 && sk < 1.0) add(uRamp[3], 0.4 * (1.0 - 0.7 * sk) * exp(-max(sh, 0.0) * max(sh, 0.0) / 0.02));
#else
			float px = uSPP;
			if (sk >= 0.0 && sk < 1.0) {
				float s2;
				if (sh <= 0.0) {
					bool edge = shield(P + vec2(px, 0.0), s2) > 0.0 || shield(P - vec2(px, 0.0), s2) > 0.0 || shield(P + vec2(0.0, px), s2) > 0.0 || shield(P - vec2(0.0, px), s2) > 0.0;
					// A heater shield: a deep rim, its left half lit, a glint up at its left.
					put(edge ? 1 : P.x < 0.0 ? (sk < 0.6 ? 3 : 2) : 2);
					return;
				}
			}
			if (uT >= 0.84) return;
			// The rim: 2 art pixels, its outer pixel brighter; a highlight arc up at the left.
			if (d > -2.0 * px && d < 0.0) {
				float hl = dot(normalize(e), normalize(vec2(-0.7, 0.7)));
				put(out_ > 0.5 ? 3 : d > -px ? (hl > 0.85 ? 4 : 3) : 2);
				return;
			}
			// A few cells light where the sweep passes.
			if (lit && re < 0.9) {
				vec4 cell = hexCell(q / 0.75);
				if (hash21(cell.zw + 1.3) > 0.55 && (0.5 - hexDist(cell.xy)) * 0.75 * sc < 0.5 * px) put(band_ < 0.2 ? 3 : 2);
			}
			// The highlight inside the rim, up at its left.
			if (re > 0.78 && re < 0.86 && e.x < -0.3 && e.y > 0.35 && out_ < 0.5) put(4);
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "ward", glow: "glow", glsl, order: 2 })]);
}

// The goblin mage's Fireball where it strikes (fire_burst_big, at the target's feet: `ground` 0, `chest` 1.45; and
// fire_burst, the small one, at the target's middle: `ground` -1.8, `chest` 0, `scale` 0.72). Its colours: a dark
// brown that is both the outline and the char (0), the flame from deep red to a pale gold core (1 to 4, 0.86 luma at
// most: the flash's two frames are that core, never white), and smoke in three warm greys (5 dark, 6 mid, 7 light).
const BLAST = [
	[52, 28, 26],
	[148, 40, 28],
	[224, 88, 34],
	[250, 158, 54],
	[254, 220, 140],
	[86, 74, 72],
	[128, 114, 108],
	[170, 156, 146],
];

// GLSL that the blast's pieces share: where a body is age seconds after leaving o at v under gravity g and linear
// drag (exact; its velocity in vel), and a capsule's distance.
const BALLISTIC = /* glsl */ `
	vec2 fly(vec2 o, vec2 v, vec2 g, float drag, float age, out vec2 vel) {
		float e = exp(-drag * age);
		vel = v * e + g * (1.0 - e) / drag;
		return o + v * (1.0 - e) / drag + g * (age / drag - (1.0 - e) / (drag * drag));
	}
`;

// The blast, after the reference's fire: for its first two frames a pale gold star flashes at the chest, with eight
// thin rays; a ball of flame swells out of it, a pale gold core in orange, red-orange and deep red puffs, each
// outlined in dark brown; a thin ring of fire snaps out round it and breaks into embers; red-orange streak sparks
// fly out of it and arc down; and embers fall to the ground and smoulder there. The flame burns out in 0.3 s: its
// puffs cool to red at their edges and break into holes, so nothing stands on the target after that, while the
// smoke it throws up (three warm greys lit from up left, its underside red with the fire's light at first, a dark
// rim round it) rises over the target's head and wears away by 0.6 s. On the ground at its feet a scorch of soot
// spreads (dark brown char in grey soot with a few embers in it that cool), clear of the target's own feet, and
// wears away by the end. The glow is the flash's bloom, the fire's warmth and a pool of orange light on the ground.
function createFireBlast(ctx, { ground = 0, chest = 1.45, scale = 1 } = {}) {
	const ramp = BLAST;
	const S = scale;
	const SQ = battleSquash(ctx);
	const head = /* glsl */ `
		${MAGE_GLSL}
		${BALLISTIC}
		const float GY = ${f(ground)};
		const vec2 CH = vec2(0.0, ${f(chest)});
		const float S = ${f(S)};
		const float SQ = ${f(SQ)};
		float env4(float t, float a, float b, float c, float d) { return smoothstep(a, b, t) * (1.0 - smoothstep(c, d, t)); }
		float gauss(float d, float w) { return exp(-(d * d) / (w * w)); }
	`;
	// The flame and smoke puffs. Puff i now: its middle (xy), radius (z) and heat (w: 1 white-hot, 0 cold, below 0
	// smoke; -9 when it is not there). Fire puffs (0 to 10) swell round the chest and burn out; smoke puffs (11 to
	// 16) leave the ball's top and rise.
	const puffs = /* glsl */ `
		${head}
		const int N = 17;
		vec4 puff(int i, out float k) {
			float fi = float(i);
			vec4 h = hash41(fi * 5.31 + 1.7);
			vec4 g = hash41(fi * 1.93 + 6.1);
			k = -1.0;
			if (i < 11) {
				float birth = 0.008 + 0.04 * h.x;
				float life = mix(0.2, 0.3, h.y);
				k = (uT - birth) / life;
				if (k < 0.0 || k >= 1.0) return vec4(0.0, 0.0, 0.0, -9.0);
				float a = (fi + 0.6 * h.z) / 11.0 * TAU;
				vec2 dir = vec2(cos(a), sin(a) * 0.85);
				float out_ = S * mix(0.3, 0.9, g.x) * ease3(k * 2.2);
				vec2 c = CH + dir * out_ + vec2(0.0, S * (0.15 + 0.9 * k * k));
				float r = S * mix(0.4, 0.64, g.z) * (0.4 + 0.6 * ease3(k * 3.0)) * (1.0 - 0.45 * smoothstep(0.5, 1.0, k));
				float heat = 1.0 - k * mix(1.05, 1.35, g.w);
				if (heat < 0.06) return vec4(0.0, 0.0, 0.0, -9.0);
				return vec4(c, r, heat);
			}
			float j = fi - 11.0;
			float birth = 0.06 + 0.024 * mod(j * 3.0, 6.0) + 0.02 * h.x;
			float life = mix(0.26, 0.36, h.y);
			k = (uT - birth) / life;
			if (k < 0.0 || k >= 1.0) return vec4(0.0, 0.0, 0.0, -9.0);
			vec2 o = CH + vec2((j / 5.0 - 0.5) * 1.2 * S + 0.25 * (h.z - 0.5), mix(1.3, 1.7, g.w) * S);
			vec2 v = vec2((j / 5.0 - 0.5) * 2.6 + 0.6 * (g.x - 0.5) + 0.5, mix(4.5, 7.5, g.y)) * S;
			vec2 vel;
			vec2 c = fly(o, v, vec2(0.0, 0.0), 2.4, uT - birth, vel);
			float r = S * mix(0.28, 0.4, g.z) * (0.55 + 0.45 * ease3(k * 3.0)) * (1.0 - 0.4 * smoothstep(0.6, 1.0, k));
			return vec4(c, r, 0.25 - k * 1.8);
		}
		// Whether p is in puff i (its edge ragged), with its edge distance over its radius (dep, 0 at the edge, 1 in
		// the middle) and the way out from its middle (n); worn puffs break into holes.
		bool inPuff(vec2 p, vec4 b, float k, int i, out float dep, out vec2 n) {
			vec2 d = p - b.xy;
			float L = length(d);
			float ang = atan(d.y, d.x);
			float rag = b.z * (1.0 + 0.2 * (vnoise(vec2(ang * 2.2 + float(i) * 3.7, uT * 6.0)) - 0.5));
			dep = 1.0 - L / max(rag, 1e-3);
			n = d / max(b.z, 1e-3);
			if (dep <= 0.0) return false;
			float wear = smoothstep(0.35, 0.95, k);
			if (wear > 0.0 && vnoise(p * 5.0 / S + float(i) * 2.3) < wear * 1.3 - 0.2 + 0.4 * (1.0 - dep)) return false;
			return true;
		}
		// The puff that p shows (the hottest that holds it), or -1.
		int shown(vec2 p, out vec4 best, out float dep, out vec2 n) {
			int which = -1;
			float top = -99.0;
			for (int i = 0; i < N; i++) {
				float k;
				vec4 b = puff(i, k);
				if (b.w < -8.0) continue;
				float dd;
				vec2 nn;
				if (!inPuff(p, b, k, i, dd, nn)) continue;
				float rank = b.w + 0.3 * dd;
				if (rank > top) {
					top = rank;
					which = i;
					best = b;
					dep = dd;
					n = nn;
				}
			}
			return which;
		}
		void draw() {
			vec4 b;
			float dep;
			vec2 n;
			int i = shown(P, b, dep, n);
#ifdef SOFT
			if (i >= 0 && b.w > 0.0) add(uRamp[2], 0.32 * b.w * (0.4 + 0.6 * dep));
#else
			if (i < 0) {
				// The outline: dark brown round the smoke, deep red round the hot flame.
				vec4 b2;
				float d2;
				vec2 n2;
				float hot = -9.0;
				for (int s = 0; s < 4; s++) {
					vec2 o = s == 0 ? vec2(uSPP, 0.0) : s == 1 ? vec2(-uSPP, 0.0) : s == 2 ? vec2(0.0, uSPP) : vec2(0.0, -uSPP);
					if (shown(P + o, b2, d2, n2) >= 0) hot = max(hot, b2.w);
				}
				// A cooling flame breaks up without one, so it never leaves dark specks on the target.
				if (hot > 0.3) put(hot > 0.45 ? 1 : 0);
				else if (hot < 0.0 && hot > -8.0) put(0);
				return;
			}
			if (b.w > 0.14) {
				// Flame, hottest in the middle of the hottest puffs; a cooling puff keeps orange in its middle and
				// deep red only at its edge.
				float t = b.w * (0.45 + 0.75 * dep);
				put(t > 0.78 ? 4 : t > 0.5 ? 3 : t > 0.2 || dep > 0.35 ? 2 : 1);
				return;
			}
			if (b.w > 0.0) {
				// Burnt out: soot-dark smoke, lit from up left.
				put(dot(n, normalize(vec2(-0.55, 0.85))) > 0.2 ? 6 : 5);
				return;
			}
			// Smoke, lit from up left; its underside red with the fire's light while the fire still burns.
			float lit = dot(n, normalize(vec2(-0.55, 0.85)));
			if (b.w > -0.25 && n.y < -0.35 && dep < 0.55) {
				put(b.w > -0.1 ? 2 : 1);
				return;
			}
			put(lit > 0.3 ? 7 : lit > -0.3 ? 6 : 5);
#endif
		}
	`;
	// The flash: a pale gold star with eight thin rays for two frames; its bloom; the ring of fire; the pool of light.
	const flash = /* glsl */ `
		${head}
		#define STAR 1
		void draw() {
			vec2 q = P - CH;
			float r = length(q);
			float a = atan(q.y, q.x);
			bool hot = uT < 0.05;
			float R = S * mix(0.85, 1.15, clamp(uT / 0.05, 0.0, 1.0));
			float lobe = 10.0 * a / TAU;
			float Ra = R * (0.7 + 0.36 * pow(abs(cos(PI * lobe)), 3.0) * mix(0.5, 1.0, hash11(floor(lobe + 0.5) + 4.0)));
			float i8 = floor(a / (TAU / 8.0) + 0.5);
			float ra = i8 * TAU / 8.0 + 0.39;
			vec2 dir = vec2(cos(ra), sin(ra));
			float along = dot(q, dir);
			float reach = S * (mod(i8, 2.0) == 0.0 ? 2.1 : 1.4);
			float across = abs(dot(q, vec2(-dir.y, dir.x)));
			bool ray = hot && along > 0.0 && along < reach && across < uSPP * mix(1.5, 0.5, along / reach);
			// The ring of fire, squashed as it runs out round the target.
			float rk = (uT - 0.02) / 0.26;
			float RR = S * mix(0.6, 2.5, ease3(rk));
			vec2 e = q / vec2(1.0, 0.62);
			float rd = (length(e) - RR) / uSPP;
			bool ringBroken = rk > 0.2 && vnoise(vec2(atan(e.y, e.x) * 3.4, 9.0)) < (rk - 0.2) / 0.8 * 1.1;
#ifdef SOFT
			float bloom = hot ? 0.55 : 0.38 * (1.0 - smoothstep(0.05, 0.3, uT));
			add(uRamp[3], bloom * gauss(r, 1.3 * S));
			// The pool of firelight on the ground, then the scorch's smoulder, which lasts to the end.
			vec2 g = (P - vec2(0.0, GY)) / (S * vec2(2.4, 2.4 * SQ));
			add(uRamp[3], 0.34 * env4(uT, 0.0, 0.03, 0.12, 0.42) * exp(-dot(g, g) * 1.4));
			add(uRamp[2], 0.14 * smoothstep(0.03, 0.1, uT) * (1.0 - smoothstep(0.3, 1.0, uT)) * exp(-dot(g, g) * 3.0));
			if (rk >= 0.0 && rk < 1.0 && !ringBroken) add(uRamp[2], 0.26 * (1.0 - rk) * gauss(rd * uSPP, 0.14));
#else
#if STAR
			if (hot && r < Ra) {
				put(r < 0.62 * Ra ? 4 : 3);
				return;
			}
			if (ray) {
				put(along < 0.5 * reach ? 4 : 3);
				return;
			}
#else
			if (rk >= 0.0 && rk < 1.0 && !ringBroken && rd < 0.5 && rd > (rk < 0.3 ? -1.5 : -0.5)) {
				put(rd > -0.5 ? (rk < 0.5 ? 3 : 2) : 2);
				return;
			}
#endif
#endif
		}
	`;
	// The scorch on the ground: soot that spreads under the blast and wears away, clear of the target's feet.
	const scorch = /* glsl */ `
		${head}
		void draw() {
#ifndef SOFT
			if (uT < 0.03) return;
			vec2 q = vec2(P.x, (P.y - GY) / SQ) / S;
			float r = length(q);
			float R = mix(0.5, 1.75, ease3((uT - 0.03) / 0.14));
			if (r > R) return;
			// The target's feet stand in its middle, over the ground's far half.
			if (abs(P.x) < 0.5 * S && P.y > GY - 0.03) return;
			float wear = smoothstep(0.42, 0.76, uT);
			float n = vnoise(q * 2.6 + 3.0) * 0.65 + vnoise(q * 6.0 + 9.0) * 0.35;
			float edge = (r / R) * (r / R);
			if (n < 0.22 + 0.4 * edge + 0.75 * wear) return;
			// Embers in it that glow, then cool to char.
			vec2 cell = floor(q / 0.16);
			float spark = hash21(cell + 4.0);
			if (spark > 0.9 && uT < 0.5) {
				put(uT < 0.25 ? 3 : uT < 0.38 ? 2 : 1);
				return;
			}
			put(n > 0.46 + 0.3 * edge ? 0 : 5);
#endif
		}
	`;
	// Streak sparks flung out of the blast, most of them up and out, that arc down; red-orange, a pale gold head
	// while they are fast.
	const streaks = /* glsl */ `
		${head}
		void draw() {
			for (int i = 0; i < 22; i++) {
				float fi = float(i);
				vec4 h = hash41(fi * 7.31 + 2.0);
				vec4 g = hash41(fi * 3.17 + 8.0);
				float a = (fi + 0.8 * h.x) / 22.0 * TAU;
				vec2 d = vec2(cos(a), sin(a));
				float sp = S * mix(6.0, 14.0, h.y * h.y) * (1.0 - 0.45 * max(-d.y, 0.0));
				vec2 o = CH + d * 0.4 * S;
				float birth = 0.006 + 0.03 * h.z;
				float life = mix(0.2, 0.4, h.w);
				float age = uT - birth;
				if (age < 0.0 || age >= life) continue;
				float u = age / life;
				vec2 vel;
				vec2 pos = fly(o, d * sp, vec2(0.0, -11.0 * S), 3.0, age, vel);
				if (pos.y < GY - 0.25 * S) continue;
				float speed = length(vel);
				vec2 dir = vel / max(speed, 1e-3);
				float L = clamp(speed * 0.7, 3.0, 11.0) * uSPP * (1.0 - 0.5 * u);
				float dd = sdSeg(P, pos - dir * L, pos);
#ifdef SOFT
				add(uRamp[2], 0.22 * (1.0 - u) * exp(-dd * dd / 0.02));
#else
				if (dd < (g.x < 0.4 ? 0.6 : 1.1) * uSPP) {
					float al = clamp(dot(pos - P, dir) / max(L, 1e-4), 0.0, 1.0);
					put(al < 0.3 ? (u < 0.35 ? 4 : 3) : al < 0.65 ? (u < 0.6 ? 3 : 2) : (u < 0.5 ? 2 : 1));
					return;
				}
#endif
			}
		}
	`;
	// Embers thrown out that fall to the ground and smoulder there, cooling from orange to char.
	const fallen = /* glsl */ `
		${head}
		void draw() {
#ifndef SOFT
			for (int i = 0; i < 12; i++) {
				float fi = float(i);
				vec4 h = hash41(fi * 4.13 + 3.0);
				vec4 g = hash41(fi * 2.71 + 5.0);
				float side = fi < 6.0 ? -1.0 : 1.0;
				vec2 v = vec2(side * mix(1.0, 3.4, h.x), mix(1.5, 3.5, h.y)) * S;
				vec2 o = CH + vec2(side * 0.3, 0.2) * S;
				float birth = 0.02 + 0.06 * h.z;
				float age = uT - birth;
				if (age < 0.0) continue;
				// Where it lands: on the ground, a little nearer or farther than the target.
				float land = GY + (g.x - 0.5) * 0.9 * SQ * S;
				float gy = -22.0 * S;
				// The time it reaches the ground (solving o.y + v.y t + g t^2 / 2 = land).
				float A = 0.5 * gy;
				float tl = (-v.y - sqrt(max(v.y * v.y - 4.0 * A * (o.y - land), 0.0))) / (2.0 * A);
				vec2 pos = age < tl ? o + v * age + vec2(0.0, 0.5 * gy * age * age) : vec2(o.x + v.x * tl, land);
				float rest = age - tl;
				if (rest > mix(0.12, 0.26, g.y)) continue;
				vec2 c = cellsFrom(pos);
				bool big = g.z > 0.6 && rest < 0.1;
				if (c == vec2(0.0) || (big && dotStamp(c, 1.0))) {
					put(rest < 0.0 ? (age < 0.12 ? 4 : 3) : rest < 0.08 ? 3 : rest < 0.17 ? 2 : 1);
					return;
				}
			}
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "fire", glsl: scorch, order: 0 }),
		piece(ctx, { ramp, layer: "fire", glow: "glow", glsl: flash.replace("#define STAR 1", "#define STAR 0"), order: 1 }),
		piece(ctx, { ramp, layer: "fire", glsl: flash, order: 5 }),
		piece(ctx, { ramp, layer: "fire", glow: "glow", glsl: puffs, order: 2 }),
		piece(ctx, { ramp, layer: "fire", glow: "glow", glsl: streaks, order: 3 }),
		piece(ctx, { ramp, layer: "fire", glsl: fallen, order: 3 }),
	]);
}

// The spells, by name: books reach them through effects/magic.js's mageCharge `spell` option (the party mage's,
// and the goblin mage's fireBlast).
export const SPELLS = {
	arcaneBolt: createArcaneBolt,
	arcaneHit: createArcaneHit,
	frostLance: createFrostLance,
	frostBurst: createFrostBurst,
	thunderStrike: createThunderStrike,
	castGlow: createMageCastGlow,
	manaWard: createManaWardAura,
	fireBlast: createFireBlast,
};
