import { burst, glint, puffs, rays, ring } from "../bits.js";
import { RAD, assemble, f, particles, piece, v2 } from "../flat.js";
import { ARCANE, ARROW, FROST, HALO, HAWK, HEAVY, SKY } from "../ramps.js";
import { ORB } from "./fire.js";
import { capsules } from "./impact.js";

// The party's skills: the archer, the mage and the cleric, who stand at +X and act toward the screen's left.
// A book that plays on a unit has its origin at the unit's anchor, its middle, 1.8 studs over its feet (the
// battle's cues play there), so the ground is 1.8 studs below the origin; a book that flies between two units
// is a loop whose origin is its own middle (the game moves it). Ground rings lie flat for the battle camera.

const GROUND = -1.8;
const flat = (ctx) => Math.sin(ctx.view.battle.pitch * RAD);

// This file's own ramps (ramps.js holds the shared ones). Hot cores are cream, not white, so that the bloom
// keeps their hue, and each class keeps its own colours: the cleric pale gold, healing a green, the archer green
// and gold. The reference's battle highlights cap near 0.77 to 0.88 luma, and the game's exposure lifts a book's light
// about a fifth, so a ramp's colours for what lasts (a held, looping or floor book, and everything after an
// impact's first two frames) stop at about 0.85 luma (Rec. 709 on sRGB); a ramp keeps one hotter colour, last,
// for the one or two frames of an impact's core.

// The cleric's holy light, pale gold with no reds: rim, ember orange, amber, gold, light gold, pale gold, cream
// (0.85 luma), and the burst's cream-white (0.95, an impact's first two frames only).
const HOLY = [
	[110, 62, 24],
	[214, 112, 38],
	[234, 152, 56],
	[242, 180, 76],
	[246, 196, 104],
	[250, 208, 132],
	[250, 214, 162],
	[255, 242, 208],
];
// Healing: rim, deep green, green, pale green, gold, pale gold, pale green-cream (0.85 luma), and the heal's
// cream-white (its two flash frames only).
const LIFE = [
	[24, 64, 38],
	[40, 112, 60],
	[104, 190, 96],
	[172, 224, 140],
	[246, 196, 100],
	[250, 208, 136],
	[210, 226, 160],
	[255, 244, 214],
];

// The mage's arcane light: rim, indigo, violet, blue, pale blue, pale, pale lilac-white (0.85 luma).
const ARC = [
	[24, 18, 70],
	[62, 44, 156],
	[118, 84, 230],
	[92, 150, 255],
	[150, 188, 250],
	[188, 208, 250],
	[206, 216, 246],
];

// GLSL that this file's pieces share.
const KIT = /* glsl */ `
	// Where a body is age seconds after leaving o at v, under gravity g and linear drag (exact); its velocity in vel.
	vec2 travel(vec2 o, vec2 v, vec2 g, float drag, float age, out vec2 vel) {
		if (drag <= 0.0) {
			vel = v + g * age;
			return o + v * age + 0.5 * g * age * age;
		}
		float e = exp(-drag * age);
		vel = v * e + g * (1.0 - e) / drag;
		return o + v * (1.0 - e) / drag + g * (age / drag - (1.0 - e) / (drag * drag));
	}
	// The middle of the art pixel that holds p.
	vec2 snap(vec2 p) { return gCorner + (floor((p - gCorner) / uSPP) + 0.5) * uSPP; }
	// Up from 0 to 1 over [a, b], down to 0 over [c, d].
	float env4(float t, float a, float b, float c, float d) { return smoothstep(a, b, t) * (1.0 - smoothstep(c, d, t)); }
	float gauss(float d, float w) { return exp(-(d * d) / (w * w)); }
	// About how far p is from the ellipse of radii rr round the origin, in studs on the screen (< 0 inside), so
	// that a ring on the ground keeps one thickness all the way round under the camera's pitch.
	float ellipseDist(vec2 p, vec2 rr) {
		vec2 n = p / rr;
		float r = length(n);
		vec2 g = p / (rr * rr) / max(r, 1e-4);
		return (r - 1.0) / max(length(g), 1e-4);
	}
`;

// Round motes of light that drift up and twinkle, like fireflies: each one a plus of `body` round a `core`
// pixel (or one pixel when `big` is 0), shrinking to its core before it goes. `spawn` is GLSL that sets, from fi
// and r, s (random 0 to 1): o, v, birth, life, big (0 or 1), sway (studs of side-to-side drift) and gold (0 or
// 1: the gold colours instead). The soft card draws a round glow round each.
function motes(ctx, ramp, { layer, glowLayer = null, count, seed = 1, spawn, gravity = [0, 0.6], drag = 1.5, core = 6, body = 2, goldCore = 5, goldBody = 4, glow = { colour: 2, alpha: 0.35, reach: 0.22 }, period = 0, order = 3, extra = "" }) {
	const glsl = /* glsl */ `
		${KIT}
		${extra}
		void draw() {
			for (int i = 0; i < ${count}; i++) {
				float fi = float(i);
				vec4 r = hash41(fi * 7.31 + ${f(seed * 13.7)});
				vec4 s = hash41(fi * 3.17 + ${f(seed * 5.3 + 11)});
				vec2 o = vec2(0.0);
				vec2 v = vec2(0.0);
				float birth = 0.0;
				float life = 1.0;
				float big = 0.0;
				float sway = 0.0;
				float gold = 0.0;
				{
					${spawn}
				}
				float age = uT - birth;
				${period > 0 ? `age = mod(age, ${f(period)});` : ""}
				if (age < 0.0 || age >= life) continue;
				float u = age / life;
				vec2 vel;
				vec2 pos = travel(o, v, ${v2(gravity)}, ${f(drag)}, age, vel);
				pos.x += sway * sin(age * 7.0 + r.w * TAU);
				float tw = 0.5 + 0.5 * cos(age * 26.0 + s.w * TAU);
#ifdef SOFT
				float d = length(P - pos);
				add(uRamp[${glow.colour}], ${f(glow.alpha)} * smoothstep(0.0, 0.15, u) * (1.0 - u) * (0.65 + 0.35 * tw) * gauss(d, ${f(glow.reach)}));
#else
				vec2 c = cellsFrom(pos);
				int kc = gold > 0.5 ? ${goldCore} : ${core};
				int kb = gold > 0.5 ? ${goldBody} : ${body};
				if (c.x == 0.0 && c.y == 0.0) {
					put(u > 0.8 ? kb : (tw > 0.3 ? kc : kb));
					return;
				}
				if (big > 0.5 && u > 0.08 && u < 0.72 && abs(c.x) + abs(c.y) <= 1.0) {
					put(kb);
					return;
				}
#endif
			}
		}
	`;
	return piece(ctx, { ramp, layer, glow: glowLayer, glsl, order });
}

// A pixel arrow 15 art pixels long pointing toward -x. c is whole art pixels from its tip, +x toward its
// tail; the colour is 4 or 3 for its steel head, 2 for its wooden shaft, 7 for its fletching, or -1.
const ARROW_GLSL = /* glsl */ `
	int arrowPix(vec2 c) {
		float y = abs(c.y);
		if (c.x < 0.0 || c.x > 14.0 || y > 2.0) return -1;
		if (c.x <= 2.0) return y <= min(c.x, 1.0) ? (c.y > 0.0 ? 4 : 3) : -1;
		if (y >= 1.0) return c.x >= 11.0 && c.x - 11.0 >= y - 1.0 ? 7 : -1;
		return c.x >= 12.0 ? 7 : 2;
	}
	// The arrow with a 1-pixel rim (0) round it.
	int arrow(vec2 c) {
		int k = arrowPix(c);
		if (k >= 0) return k;
		int n = max(max(arrowPix(c + vec2(1.0, 0.0)), arrowPix(c - vec2(1.0, 0.0))), max(arrowPix(c + vec2(0.0, 1.0)), arrowPix(c - vec2(0.0, 1.0))));
		return n >= 0 ? 0 : -1;
	}
`;

// Sparks flung round `at`: `count` streaks within `spread` (a share of the full turn) of the direction `turn`.
function sparks(ctx, ramp, { layer, glowLayer = null, at = [0, 0], count = 12, seed = 1, start = 0, speed = [5, 10], life = [0.1, 0.22], drag = 5, gravity = [0, -8], spread = 1, turn = 0, colours, shape = "streak", size = 1, glow }) {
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
			birth = ${f(start)} + 0.02 * r.z;
			life = mix(${f(life[0])}, ${f(life[1])}, r.w);
			size = ${f(size)};
		`,
		drag,
		gravity,
		shape,
		stretch: 0.4,
		colours,
		heat: [1, 0],
		glow,
	});
}

// Embers: capsules of light that fly along their motion, `width` art pixels wide (1 or 2) and `length` art
// pixels long (stretched by their speed, `stretch` art pixels for each stud a second, within [min, max]), their
// head `colours[0]`, their middle colours[1] and their tail colours[2]; they cool (the head takes the middle's
// colour) and shorten as they die. `spawn` is GLSL that sets o, v, birth and life from fi, r and s. The soft card
// draws a glow of `glow.colour` along each.
function embers(ctx, ramp, { layer, glowLayer = null, count, seed = 1, spawn, gravity = [0, 0], drag = 0, length = [3, 7], stretch = 0.5, width = 2, colours, glow = { colour: 3, alpha: 0.35, reach: 0.18 }, period = 0, order = 3, extra = "" }) {
	const [head, mid, tail] = colours;
	const glsl = /* glsl */ `
		${KIT}
		${extra}
		void draw() {
			for (int i = 0; i < ${count}; i++) {
				float fi = float(i);
				vec4 r = hash41(fi * 7.31 + ${f(seed * 13.7)});
				vec4 s = hash41(fi * 3.17 + ${f(seed * 5.3 + 11)});
				vec2 o = vec2(0.0);
				vec2 v = vec2(0.0);
				float birth = 0.0;
				float life = 1.0;
				{
					${spawn}
				}
				float age = uT - birth;
				${period > 0 ? `age = mod(age, ${f(period)});` : ""}
				if (age < 0.0 || age >= life) continue;
				float u = age / life;
				vec2 vel;
				vec2 pos = travel(o, v, ${v2(gravity)}, ${f(drag)}, age, vel);
				float speed = length(vel);
				vec2 dir = speed > 1e-3 ? vel / speed : vec2(0.0, 1.0);
				float L = clamp(speed * ${f(stretch)}, ${f(length[0])}, ${f(length[1])}) * uSPP * (1.0 - 0.55 * u);
				vec2 a = pos - dir * L;
				float d = sdSeg(P, a, pos);
#ifdef SOFT
				add(uRamp[${glow.colour}], ${f(glow.alpha)} * (1.0 - u) * gauss(d, ${f(glow.reach)}));
#else
				if (d < ${f(width * 0.5 + 0.1)} * uSPP) {
					float along = clamp(dot(pos - P, dir) / max(L, 1e-4), 0.0, 1.0);
					put(along < 0.34 ? (u < 0.55 ? ${head} : ${mid}) : along < 0.7 ? ${mid} : ${tail});
					return;
				}
#endif
			}
		}
	`;
	return piece(ctx, { ramp, layer, glow: glowLayer, glsl, order });
}

// The archer. Its colours are the hawk's green and gold (ARCHER), which read on the green field because
// their light is gold and cream, with dark olive rims.

// The archer's light arrows: rim, green, light green, gold, light gold, cream, wood, steel.
const ARCHER = [
	[30, 46, 24],
	[56, 132, 60],
	[150, 220, 110],
	[226, 180, 58],
	[250, 214, 132],
	[250, 222, 162],
	[124, 84, 48],
	[176, 184, 198],
];

// A pixel arrow 14 art pixels long pointing toward -x (ARCHER's colours). c is whole art pixels from its tip,
// +x toward its tail, in the arrow's own frame: a steel head with a cream glint at its point, a wooden shaft,
// two thin light-green vanes at its tail, and a 1-pixel rim round all of it.
const ARROW_PIX = /* glsl */ `
	int arrowPix(vec2 c) {
		float y = abs(c.y);
		if (c.x < 0.0 || c.x > 13.0 || y > 2.0) return -1;
		if (c.x == 0.0) return y == 0.0 ? 5 : -1;
		if (c.x <= 2.0) return y <= 1.0 ? (c.y > 0.0 ? 4 : 7) : -1;
		if (c.x == 3.0) return y == 0.0 ? 7 : -1;
		if (y == 0.0) return 6;
		if (y == 1.0 && c.x >= 10.0 && c.x <= 11.0) return 2;
		if (y == 2.0 && c.x >= 12.0) return 2;
		return -1;
	}
	int arrowAt(vec2 c) {
		int k = arrowPix(c);
		if (k >= 0) return k;
		int n = max(max(arrowPix(c + vec2(1.0, 0.0)), arrowPix(c - vec2(1.0, 0.0))), max(arrowPix(c + vec2(0.0, 1.0)), arrowPix(c - vec2(0.0, 1.0))));
		return n >= 0 ? 0 : -1;
	}
	// p in the frame of an arrow whose tip is at tip and which flies along dir: whole art pixels from its tip
	// toward its tail (x) and across it (y); along and across in studs.
	vec2 arrowCells(vec2 p, vec2 tip, vec2 dir, out vec2 st) {
		vec2 q = p - tip;
		st = vec2(dot(q, -dir), dot(q, vec2(dir.y, -dir.x)));
		return floor(st / uSPP + 0.5);
	}
`;

// Arrows in flight toward the screen's left, on a loop of `period` seconds (the game moves them; the origin
// is the flight's middle): an arrow with its tip at each of `tips` ([x, y, turn]: studs, and radians that dip
// its point), each trailing a steady streak of light `trails` studs long, a cream core over a light-gold row
// that cools to light green and clears; only its far end shimmers, and it is long enough to bridge the
// arrow's travel between two frames, so the flight never strobes. Each arrow's trail has its own length and
// shimmer. The glow is a thin halo along the trail and round the head.
export function createArrows(ctx, { period = 0.2, frames = 6, tips = [[-0.7, 0, 0]], trails = [2.7], seed = 1 } = {}) {
	const ramp = ARCHER;
	const n = tips.length;
	const glsl = /* glsl */ `
		${KIT}
		${ARROW_PIX}
		const vec3 TIPS[${n}] = vec3[${n}](${tips.map(([x, y, a]) => `vec3(${f(x)}, ${f(y)}, ${f(a)})`).join(", ")});
		const float TRAILS[${n}] = float[${n}](${tips.map((_, i) => f(trails[i % trails.length])).join(", ")});
		void draw() {
			float pick = mod(floor(fract(uT / ${f(period)}) * ${f(frames)} + 0.5), ${f(frames)});
			for (int i = 0; i < ${n}; i++) {
				vec3 t = TIPS[i];
				vec2 dir = vec2(-cos(t.z), -sin(t.z));
				vec2 st;
				vec2 c = arrowCells(P, t.xy, dir, st);
				vec4 h = hash41(float(i) * 3.1 + pick * 7.7 + ${f(seed * 1.9)});
				float len = TRAILS[i] * (0.86 + 0.14 * h.x) / uSPP;
				float x = c.x - 14.0;
#ifdef SOFT
				float along = st.x - 1.4;
				if (along > -1.4 && along < len * uSPP) {
					float u = max(along, 0.0) / (len * uSPP);
					add(uRamp[4], 0.38 * (1.0 - u) * gauss(st.y, 0.09 + 0.05 * u));
				}
				add(uRamp[5], 0.3 * gauss(length(P - t.xy), 0.2));
#else
				int k = arrowAt(c);
				if (k >= 0) {
					put(k);
					return;
				}
				if (x >= 0.0 && x < len) {
					float u = x / len;
					if (c.y == 0.0) {
						// The last fifth breaks into a dotted line, so the trail fades out instead of ending square.
						if (u > 0.8 && mod(x + pick, 2.0) > 0.5) continue;
						put(u < 0.38 ? 5 : u < 0.62 ? 4 : 2);
						return;
					}
					if (c.y == -1.0 && u < 0.62) {
						put(u < 0.3 ? 4 : 2);
						return;
					}
					if (c.y == 1.0 && u > 0.04 && u < 0.26) {
						put(2);
						return;
					}
				}
				// Flecks that shimmer off the far end.
				if (c.y == 0.0 && x > len + 1.0 && x < len + 1.0 + floor(3.0 * h.y) && h.z > 0.35) {
					put(2);
					return;
				}
				if (c.y == -1.0 && abs(x - len * (0.75 + 0.2 * h.w)) < 0.5 && h.w > 0.5) {
					put(2);
					return;
				}
#endif
			}
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "arrows", glow: "glow", glsl })]);
}

// The Piercing Arrow in flight toward the screen's left, on a loop of `period` seconds (the game moves it;
// the origin is its middle): the archer's signature shot. An arrow with a white-hot head, a bright gold shock
// cone that its point drives ahead of it (a bow wave whose arms sweep back, and a fainter one that flickers), two wind strands
// of green and gold that spiral round its line, a tapered trail 4.5 studs long, and embers it sheds behind it.
export function createPiercingArrow(ctx, { period = 0.2, frames = 6 } = {}) {
	const ramp = ARCHER;
	const tip = [-1.25, 0];
	const glsl = /* glsl */ `
		${KIT}
		${ARROW_PIX}
		void draw() {
			float ph = uT / ${f(period)};
			float pick = mod(floor(fract(ph) * ${f(frames)} + 0.5), ${f(frames)});
			vec4 h = hash41(pick * 5.3 + 1.0);
			vec2 q = P - ${v2(tip)};
			// The trail runs from the arrow's tail (x 1.4) back 4.5 studs, 3 art pixels tall at first.
			float along = q.x - 1.3;
			float u = along / (4.5 * (0.92 + 0.08 * h.x));
			float hw = mix(1.6, 0.5, clamp(u, 0.0, 1.0)) * uSPP;
			// Two strands wind round its line, half a turn apart, and run back along it.
			float wave = TAU * (q.x / 1.3 - ph);
			float amp = 0.26 * smoothstep(0.0, 1.0, q.x) * (1.0 - 0.4 * smoothstep(2.0, 4.4, q.x));
			float s1 = q.y - amp * sin(wave);
			float s2 = q.y + amp * sin(wave);
			bool strands = q.x > 0.2 && q.x < 4.4;
			// The shock cone the point drives through the air: a bright bow wave just ahead of it whose arms sweep
			// back, and a fainter one outside it that flickers, each 1 art pixel thick.
			float c1 = abs(q.y) < 0.5 ? abs(q.x - (-0.14 + 1.5 * q.y * q.y)) / sqrt(1.0 + 9.0 * q.y * q.y) : 1e3;
			bool odd = mod(pick, 2.0) > 0.5;
			float c2x = (odd ? 0.16 : 0.1) + 1.15 * q.y * q.y;
			float c2 = abs(q.y) < 0.66 && abs(q.y) > 0.12 ? abs(q.x - c2x) / sqrt(1.0 + 5.3 * q.y * q.y) : 1e3;
#ifdef SOFT
			if (along > -1.4 && u < 1.0) add(uRamp[4], 0.42 * (1.0 - max(u, 0.0)) * gauss(q.y, 0.16));
			add(uRamp[5], 0.4 * gauss(length(q - vec2(0.3, 0.0)), 0.32));
			if (c1 < 1e2) add(uRamp[4], 0.3 * gauss(c1, 0.07));
			if (strands) add(uRamp[2], 0.22 * (gauss(s1, 0.08) + gauss(s2, 0.08)) * (1.0 - q.x / 4.4));
#else
			vec2 st;
			vec2 c = arrowCells(P, ${v2(tip)}, vec2(-1.0, 0.0), st);
			int k = arrowAt(c);
			// The head glows white-hot.
			if (k >= 0) {
				put(c.x <= 2.0 && k != 0 ? (c.x == 0.0 || c.y == 0.0 ? 5 : 4) : k);
				return;
			}
			if (c1 < 0.55 * uSPP) {
				put(abs(q.y) < 0.16 ? 5 : abs(q.y) < 0.36 ? 4 : 3);
				return;
			}
			if (c2 < 0.5 * uSPP) {
				put(abs(q.y) < 0.4 ? 3 : 2);
				return;
			}
			bool trail = along > 0.0 && u < 1.0 && abs(q.y) < hw;
			if (strands && (abs(s1) < 0.5 * uSPP || abs(s2) < 0.5 * uSPP)) {
				// The near half of each turn passes over the trail in gold; the far half, in green, behind it.
				bool nearSide = cos(wave) * (abs(s1) < 0.5 * uSPP ? 1.0 : -1.0) > 0.0;
				if (nearSide) {
					put(3);
					return;
				}
				if (!trail) {
					put(1);
					return;
				}
			}
			if (trail) {
				put(abs(q.y) < 0.5 * uSPP ? (u < 0.45 ? 5 : u < 0.75 ? 4 : 2) : (u < 0.35 ? 4 : u < 0.7 ? 3 : 1));
				return;
			}
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "arrow", glow: "glow", glsl, order: 2 }),
		embers(ctx, ramp, {
			layer: "arrow",
			count: 8,
			seed: 4,
			period,
			spawn: /* glsl */ `
				o = vec2(${f(tip[0] + 1.6)} + 0.6 * r.x, (r.y - 0.5) * 0.3);
				v = vec2(mix(5.0, 9.0, r.z), (r.w - 0.5) * 3.0);
				birth = fi / 8.0 * ${f(period)};
				life = ${f(period * 0.95)};
			`,
			drag: 2,
			length: [1, 3],
			stretch: 0.3,
			width: 1,
			colours: [4, 3, 1],
			order: 1,
		}),
	]);
}

// An arrow's impact (arrow_hit), pale gold as the arrows' hit_spark_arrow, with the shaft's wood: 0 deep amber
// edge, 1 amber, 2 straw, 3 light straw, 4 pale gold (0.89 luma), 5 white-gold (the impact's first two frames only),
// 6 wood, 7 light wood. Its sparks cool through amber to clear: no olive, which draws a dithered veil like camouflage
// over the green goblin.
const ARROW_HIT = [
	[206, 122, 40],
	[232, 168, 52],
	[216, 196, 82],
	[232, 210, 112],
	[244, 228, 156],
	[254, 252, 236],
	[124, 84, 48],
	[176, 132, 78],
];

// An arrow striking home and piercing, at the contact (the target's middle; the arrow comes from the right):
// - frames 0 and 1: a white-gold four-point glint and a small hard star where it strikes;
// - a streak of light through the target along the arrow's line, a lens 5 art pixels thick in its middle, whose
//   head runs out of the far side to 3.3 studs left in 0.04 s and whose tail follows from 1.6 studs right; from
//   0.05 s it pulls through to the left and thins, gone by 0.18 s;
// - a collar of light round the line where it leaves, seen from the side as an upright ellipse 1.2 studs past the
//   contact on the far side (so the target's body stays clear), that runs out to 3 studs tall, drifts on along the
//   arrow's way and breaks up by 0.22 s;
// - fourteen splinters of light (pills 2 and 3 art pixels thick) thrown out of the far side in a cone, slowing and
//   skidding on the ground, with eight thin sparks after them, and four chips of the shaft's wood kicked back up
//   to the right that fall. Gone by 0.3 s.
export function createArrowHit(ctx) {
	const ramp = ARROW_HIT;
	const glsl = /* glsl */ `
		${KIT}
		void draw() {
			float k = uT;
			// The streak: u runs 0 at its head (the far side) to 1 at its tail.
			float head = mix(-0.2, -3.3, ease3(k / 0.04));
			float tail = mix(1.6, -3.0, smoothstep(0.05, 0.18, k));
			float u = (P.x - head) / max(tail - head, 1e-3);
			float thick = 1.0 - smoothstep(0.09, 0.18, k);
			float hw = 0.23 * pow(sin(PI * clamp(u, 0.0, 1.0)), 0.7) * thick + 0.45 * uSPP;
			bool streak = k < 0.18 && u >= 0.0 && u <= 1.0 && abs(P.y) < hw;
			// The collar: an upright ellipse round the line, 0.38 as wide as tall.
			float rk = (k - 0.012) / 0.21;
			float g = ease3(rk);
			float R = mix(0.35, 1.5, g);
			vec2 rq = P - vec2(-1.5 - 0.55 * g, 0.0);
			float rd = ellipseDist(rq, vec2(0.38 * R, R));
			float rw = mix(3.2, 1.0, rk) * uSPP;
			bool live = rk >= 0.0 && rk < 1.0 && vnoise(vec2(atan(rq.y, rq.x) * 2.2 + 3.1, 2.0)) >= rk * 1.15 - 0.35;
#ifdef SOFT
			if (k < 0.18 && u > -0.15 && u < 1.15) add(uRamp[4], 0.45 * thick * gauss(P.y, 0.22) * smoothstep(-0.15, 0.1, u) * (1.0 - smoothstep(0.9, 1.15, u)));
			add(uRamp[3], (k < 0.05 ? 0.45 : 0.26 * (1.0 - smoothstep(0.05, 0.3, k))) * gauss(length(P - vec2(-0.3, 0.0)), 0.6));
			if (live) add(uRamp[3], 0.38 * (1.0 - rk) * gauss(rd, 0.14));
#else
			if (streak) {
				float c = abs(P.y) / hw;
				put(k < 0.05 ? (c < 0.5 ? 5 : 4) : (c < 0.45 ? 4 : u < 0.5 ? 3 : 2));
				return;
			}
			if (live && abs(rd) < max(0.5 * rw, 0.5 * uSPP)) {
				put(rk < 0.3 ? 4 : rk < 0.6 ? 3 : 2);
				return;
			}
#endif
		}
	`;
	const FLOOR = -1.75;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "hit", glow: "glow", glsl, order: 2 }),
		glint(ctx, ramp, { layer: "hit", glowLayer: "glow", at: [-0.25, 0], start: -0.006, grow: 0.01, hold: 0.03, fade: 0.06, reach: 1.25, pinch: 0.4, phase: 0, rim: -1, core: 0.35, bands: [5, 4, 3], order: 5, glow: { colour: 4, alpha: 0.4, reach: 0.4 } }),
		glint(ctx, ramp, { layer: "hit", at: [-0.25, 0], start: -0.006, grow: 0.01, hold: 0.025, fade: 0.05, reach: 0.65, pinch: 0.45, phase: 45, rim: -1, bands: [5, 4, 3], order: 4 }),
		burst(ctx, ramp, { layer: "hit", at: [-0.25, 0], start: -0.006, grow: 0.008, hold: 0.03, fade: 0.04, radius: 0.7, inner: 0.45, spikes: 6, sharp: 2.5, alt: 0.4, phase: 0, rim: -1, core: 0.5, bands: [5, 5, 4, 3], order: 6 }),
		capsules(ctx, ramp, {
			layer: "hit",
			glowLayer: "glow",
			count: 14,
			seed: 6,
			spawn: /* glsl */ `
				float a = PI + (fi / 13.0 - 0.5) * 1.2 + 0.12 * (r.x - 0.5);
				vec2 dir = vec2(cos(a), sin(a));
				o = vec2(-0.5, 0.0) + dir * 0.2;
				v = dir * mix(8.0, 17.0, r.y);
				birth = 0.006 + 0.016 * r.z;
				life = mix(0.13, 0.19, r.w);
				size = s.x < 0.55 ? 3.0 : 2.0;
			`,
			drag: 4,
			gravity: [0, -3],
			stretch: 0.4,
			len: [4, 12],
			core: [2, 3, 4],
			edge: [0, 1, 2],
			heat: [1, 0.15],
			floor: FLOOR,
			glow: { colour: 3, alpha: 0.3, reach: 1.6 },
		}),
		embers(ctx, ramp, {
			layer: "hit",
			glowLayer: "glow",
			count: 8,
			seed: 3,
			spawn: /* glsl */ `
				float a = PI + (fi / 7.0 - 0.5) * 1.3 + 0.1 * (r.x - 0.5);
				o = vec2(-0.3, 0.0);
				v = vec2(cos(a), sin(a)) * mix(6.0, 18.0, fract(fi * 0.618 + 0.3 * r.y));
				birth = 0.01 + 0.03 * r.z;
				life = mix(0.12, 0.2, r.w);
			`,
			gravity: [0, -5],
			drag: 4,
			length: [2, 7],
			stretch: 0.5,
			width: 1,
			colours: [4, 3, 2],
			glow: { colour: 4, alpha: 0.3, reach: 0.12 },
			order: 3,
		}),
		particles(ctx, {
			ramp,
			layer: "hit",
			count: 4,
			seed: 5,
			spawn: /* glsl */ `
				float a = mix(0.35, 1.25, (fi + r.x) / 4.0);
				o = vec2(0.25, 0.05);
				v = vec2(cos(a), sin(a)) * mix(3.5, 5.5, r.y);
				birth = 0.01;
				life = mix(0.24, 0.29, r.z);
				size = 1.0;
			`,
			gravity: [0, -18],
			shape: "dot",
			colours: [6, 7],
			outline: 0,
			glowLayer: "glow",
			glow: { colour: 4, alpha: 0.22, reach: 1.5 },
			order: 4,
		}),
	]);
}

// A Piercing Arrow passing through its target, at the target's middle (it flies toward the left): first a
// frame of light pinching in where it enters, then a line of light runs through from the right, tapered at both
// ends, and fades out by 0.2 s; where it leaves, a burst of cream light, six long speed lines shot out in a
// narrow cone to the left, and fourteen sharp streaks thrown out after them.
export function createPierceBurst(ctx) {
	const ramp = ARCHER;
	const exit = [-0.7, 0];
	const glsl = /* glsl */ `
		${KIT}
		${CRESCENT}
		void draw() {
			float k = uT;
			// The pinch at the entry (x 0.5): four short points that close in on it.
			vec2 e = P - vec2(0.5, 0.0);
			float pin = k < 0.035 ? mix(0.55, 0.15, k / 0.035) : 0.0;
			// The line: its head runs from x 2.8 to -2.8 in 0.05 s; it tapers over 0.6 stud at both ends.
			float head = 2.8 - 5.6 * ease3(k / 0.05);
			float fade = 1.0 - smoothstep(0.08, 0.2, k);
			// Its far end is drawn out through the exit as it fades.
			float tailX = mix(2.8, -0.7, smoothstep(0.05, 0.19, k));
			float taper = smoothstep(head, head + 0.6, P.x) * (1.0 - smoothstep(tailX - 0.6, tailX, P.x));
			float hw = 1.6 * uSPP * taper * fade;
			vec2 x = P - ${v2(exit)};
			// Six speed lines shot out of the exit in a narrow cone to the left: each a thin line whose head runs out
			// 2.6 studs and whose tail follows it, cream at the head and cooling to green.
			float sl = 1e3;
			float su = 0.0;
			for (int j = 0; j < 6; j++) {
				float fj = float(j);
				float a = PI + (fj < 3.0 ? 1.0 : -1.0) * (0.07 + 0.11 * mod(fj, 3.0));
				vec2 dir = vec2(cos(a), sin(a));
				float t0 = 0.03 + 0.012 * mod(fj * 2.0, 5.0);
				float hd = 0.2 + 2.6 * ease3((k - t0) / 0.15);
				float tl = 0.2 + 2.6 * ease3((k - t0 - 0.06) / 0.15);
				if (k < t0 || hd - tl < 0.08) continue;
				float along = dot(x, dir);
				float across = abs(dot(x, vec2(-dir.y, dir.x)));
				if (along > tl && along < hd && across < sl) {
					sl = across;
					su = (hd - along) / max(hd - tl, 1e-3);
				}
			}
			float fl = k > 0.03 ? 0.42 * (1.0 - smoothstep(0.05, 0.11, k)) : 0.0;
#ifdef SOFT
			if (hw > 0.0) add(uRamp[4], 0.45 * fade * taper * gauss(P.y, 0.12));
			add(uRamp[5], (k > 0.03 ? 0.5 * (1.0 - smoothstep(0.05, 0.36, k)) : 0.0) * gauss(length(x), 0.5));
			if (sl < 0.3) add(uRamp[4], 0.3 * (1.0 - su) * gauss(sl, 0.06));
#else
			if (pin > 0.0 && star4(e, pin, 0.3) <= 0.0 && length(e) > 0.4 * pin) {
				put(4);
				return;
			}
			if (P.x > head && abs(P.y) < hw) {
				put(abs(P.y) < 0.5 * uSPP ? 5 : abs(P.y) < hw - uSPP ? 4 : 2);
				return;
			}
			if (fl > 0.0 && length(x * vec2(1.0, 1.2)) < fl) {
				put(length(x) < 0.55 * fl ? 5 : 4);
				return;
			}
			if (sl < 0.5 * uSPP) {
				put(su < 0.2 ? 5 : su < 0.55 ? 4 : su < 0.8 ? 3 : 2);
				return;
			}
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "pierce", glow: "glow", glsl, order: 1 }),
		embers(ctx, ramp, {
			layer: "pierce",
			glowLayer: "glow",
			count: 14,
			seed: 7,
			spawn: /* glsl */ `
				float a = PI + (fi / 13.0 - 0.5) * 1.0 + 0.08 * (r.x - 0.5);
				o = ${v2(exit)} + vec2(cos(a), sin(a)) * 0.15;
				v = vec2(cos(a), sin(a)) * mix(6.0, 17.0, fract(fi * 0.618 + 0.3 * r.y));
				birth = 0.03 + 0.025 * r.z;
				life = mix(0.17, 0.25, r.w);
			`,
			gravity: [0, -2],
			drag: 3,
			length: [3, 8],
			stretch: 0.5,
			width: 1,
			colours: [5, 4, 3],
			glow: { colour: 4, alpha: 0.3, reach: 0.14 },
			order: 3,
		}),
	]);
}

// Arrow Rain, at the target's middle (the ground 1.8 studs below; 0.2 s is the hit). First a shimmer of light
// lines high up as the arrows form; then nine arrows of light fall steeply from up right as streaks 2 to 2.4
// studs long, a cream core and gold round it, an arrowhead at the leading end, and land one after another
// between 0.1 and 0.27 s, scattered 1.8 studs either side of the target and up and down the ground. Each landing
// flashes for two frames, kicks up chunky dust and leaves a shadow tick; the arrow stands 0.45 to 0.75 studs out
// of the ground, its green vanes up, and from 0.27 s each sinks and breaks into motes, all gone by 0.45 s.
export function createArrowRain(ctx) {
	const ramp = ARCHER;
	const fall = [-0.3, -1];
	const n = Math.hypot(...fall);
	const D = [fall[0] / n, fall[1] / n];
	const xs = [-1.55, 0.45, -0.55, 1.5, -1.05, 0.05, 1.0, -0.2, 0.75];
	const ys = [0.12, -0.2, 0.22, -0.05, -0.24, 0.08, 0.2, -0.12, -0.28];
	const land = xs.map((x, i) => [x, GROUND + ys[i]]);
	const at = [0.1, 0.13, 0.155, 0.17, 0.19, 0.205, 0.22, 0.245, 0.27];
	const extra = /* glsl */ `
		const vec2 LAND[9] = vec2[9](${land.map(v2).join(", ")});
		const float AT[9] = float[9](${at.map(f).join(", ")});
		const vec2 D = ${v2(D)};
	`;
	const glsl = /* glsl */ `
		${KIT}
		${extra}
		void draw() {
			for (int i = 0; i < 9; i++) {
				float k = uT - AT[i];
				vec2 L = LAND[i];
				vec2 st;
				// Falling: the head runs 4 studs down to the ground in 0.1 s.
				if (k >= -0.1 && k < 0.0) {
					vec2 head = L - D * (-k / 0.1) * 4.0;
					float len = min(2.4, (k + 0.1) / 0.1 * 4.0 + 0.4);
					vec2 q = P - head;
					float along = dot(q, -D);
					float across = abs(dot(q, vec2(D.y, -D.x)));
					float u = along / len;
#ifdef SOFT
					if (u > -0.1 && u < 1.0) add(uRamp[4], 0.4 * (1.0 - max(u, 0.0)) * gauss(across, 0.12));
#else
					// The arrowhead: a chevron 3 art pixels each side.
					if (along > -0.05 && along < 0.32 && across < 0.06 + along * 0.55 && across > along * 0.55 - 0.13) {
						put(along < 0.12 ? 5 : 4);
						return;
					}
					if (u >= 0.0 && u < 1.0 && across < (u < 0.5 ? 1.0 : 0.6) * uSPP) {
						put(across < 0.45 * uSPP ? (u < 0.35 ? 5 : u < 0.7 ? 4 : 2) : (u < 0.4 ? 3 : 1));
						return;
					}
#endif
				}
				if (k < 0.0) continue;
				// The landing's flash, two frames.
				vec2 fq = P - (L + vec2(0.0, 0.05));
#ifdef SOFT
				add(uRamp[4], 0.45 * (1.0 - smoothstep(0.0, 0.12, k)) * gauss(length(fq * vec2(1.0, 1.6)), 0.35));
#else
				if (k < 0.06 && star4(fq, 0.38 * (1.0 - k / 0.1), 0.42) <= 0.0) {
					put(length(fq) < 0.12 ? 5 : 4);
					return;
				}
				// A short shock along the ground where it lands.
				float sw = mix(0.15, 0.5, ease3(k / 0.1));
				if (k < 0.1 && abs(fq.y + 0.05) < 0.5 * uSPP && abs(fq.x) < sw && abs(fq.x) > sw - 0.22) {
					put(k < 0.05 ? 4 : 3);
					return;
				}
				// The shadow tick under it.
				float sink = smoothstep(0.27 + 0.02 * float(i - 4 * (i / 4)), 0.42, uT);
				if (sink < 1.0 && abs(P.y - (L.y - 0.04)) < 0.5 * uSPP && abs(P.x - L.x + 0.04) < 0.17 * (1.0 - sink)) {
					put(0);
					return;
				}
				// The arrow standing in the ground: its shaft 0.45 to 0.75 studs out of it, its vanes up; it sinks and
				// breaks up.
				float stand = mix(0.45, 0.75, fract(float(i) * 0.618 + 0.3)) * (1.0 - sink);
				vec2 q = P - L;
				float along = dot(q, -D);
				float across = dot(q, vec2(D.y, -D.x));
				bool gone = vnoise(P * 9.0 + float(i)) < sink * 1.2 - 0.1;
				if (!gone && along > 0.0 && along < stand) {
					float fromTop = stand - along;
					if (across > -0.65 * uSPP && across < 0.35 * uSPP) {
						put(fromTop < 0.1 ? 5 : 4);
						return;
					}
					if (across >= 0.35 * uSPP && across < 1.2 * uSPP && fromTop > 0.1) {
						put(3);
						return;
					}
					if (fromTop > 0.04 && fromTop < 0.34 && abs(abs(across) - fromTop * 0.6 - 0.02) < 0.6 * uSPP) {
						put(2);
						return;
					}
				}
#endif
			}
#ifndef SOFT
			// The shimmer of light lines high up as the arrows form.
			for (int j = 0; j < 6; j++) {
				vec4 h = hash41(float(j) * 4.3 + 2.0);
				float t0 = -0.02 + 0.07 * h.x;
				float k = uT - t0;
				if (k < 0.0 || k > 0.07) continue;
				vec2 a = vec2(mix(-1.0, 2.2, h.y), mix(2.3, 3.2, h.z));
				vec2 q = P - a;
				float along = dot(q, -D);
				float across = abs(dot(q, vec2(D.y, -D.x)));
				if (across < 0.5 * uSPP && along > 0.0 && along < 0.6 * sin(PI * k / 0.07) + 0.1) {
					put(h.w > 0.5 ? 4 : 2);
					return;
				}
			}
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "rain", glow: "glow", glsl, order: 2 }),
		// Chunky dust kicked up where each arrow lands, and motes as each one breaks up.
		particles(ctx, {
			ramp,
			layer: "rain",
			count: 18,
			seed: 11,
			extra,
			spawn: /* glsl */ `
				int j = int(mod(fi, 9.0));
				float side = fi < 9.0 ? -1.0 : 1.0;
				o = LAND[j] + vec2(side * 0.08, 0.04);
				v = vec2(side * mix(1.2, 2.6, r.y), mix(1.4, 2.6, r.z));
				birth = AT[j] + 0.01 * r.w;
				life = mix(0.1, 0.16, s.x);
				size = 1.0;
			`,
			gravity: [0, -16],
			shape: "dot",
			colours: [6],
			sizeEnd: 0.5,
			order: 3,
		}),
		motes(ctx, ramp, {
			layer: "rain",
			glowLayer: "glow",
			count: 18,
			seed: 12,
			extra,
			spawn: /* glsl */ `
				int j = int(mod(fi, 9.0));
				o = LAND[j] - ${v2(D)} * (0.15 + 0.4 * r.x);
				v = vec2((r.y - 0.5) * 0.8, mix(0.8, 1.8, r.z));
				birth = 0.3 + 0.14 * r.w;
				life = mix(0.14, 0.22, s.x);
				big = s.y < 0.4 ? 1.0 : 0.0;
				sway = 0.04;
				gold = s.z < 0.5 ? 1.0 : 0.0;
			`,
			core: 5,
			body: 2,
			goldCore: 5,
			goldBody: 3,
			glow: { colour: 4, alpha: 0.25, reach: 0.15 },
			order: 4,
		}),
	]);
}

// Light gathering on the archer's drawn bow while it aims, on a loop of `period` seconds. The origin is the
// archer's middle; the light gathers at its bow, `bow` studs from there (held toward the foes, to the screen's
// left): twelve motes streak in to it from about 1.2 studs round it, speeding up as they near (each a streak
// along its path, longer as it goes faster); a thin ring closes in from 1.4 studs each loop; and a green-gold
// star at the bow brightens and swells over the last third of each loop.
export function createBowCharge(ctx, { period = 0.5, bow = [-1.0, -0.2] } = {}) {
	const ramp = ARCHER;
	const glsl = /* glsl */ `
		${KIT}
		void draw() {
			float ph = fract(uT / ${f(period)});
			vec2 q = P - ${v2(bow)};
			float swell = smoothstep(0.62, 1.0, ph);
			float R = 0.2 + 0.24 * swell + 0.06 * sin(TAU * ph);
			float ringR = mix(1.4, 0.22, ph * ph);
			float rd = abs(length(q) - ringR);
#ifdef SOFT
			add(uRamp[4], (0.28 + 0.2 * swell) * gauss(length(q), 0.38));
			add(uRamp[2], 0.2 * smoothstep(0.2, 0.5, ph) * (1.0 - ph) * gauss(rd, 0.08));
#else
			if (star4(q, R, 0.42) <= 0.0) {
				put(length(q) < 0.35 * R ? 5 : length(q) < 0.65 * R ? 4 : 3);
				return;
			}
#endif
			// The motes: each starts still and falls in to the bow (ease in), a streak along its path.
			for (int i = 0; i < 12; i++) {
				vec4 h = hash41(float(i) * 5.7 + 3.0);
				float a = (float(i) + 0.5 * h.x) / 12.0 * TAU;
				vec2 out_ = vec2(cos(a), sin(a));
				float u = fract(ph - float(i) / 12.0) / 0.6;
				if (u >= 1.0) continue;
				float R0 = mix(1.0, 1.3, h.y);
				float r = R0 * (1.0 - u * u) + 0.12;
				float len = 0.06 + 0.5 * u * R0 * 0.6;
				float along = dot(q, out_);
				float across = abs(dot(q, vec2(-out_.y, out_.x)));
#ifdef SOFT
				if (along > r - 0.1 && along < r + len) add(uRamp[3], 0.25 * gauss(across, 0.08));
#else
				if (across < 0.5 * uSPP && along > r && along < r + len) {
					put(along - r < 0.12 ? (u > 0.5 ? 5 : 4) : u > 0.4 ? 3 : 2);
					return;
				}
#endif
			}
#ifndef SOFT
			// The ring: six dashes that wind in as it closes, appearing a third of the way in and solid at the end.
			float da = fract(atan(q.y, q.x) / TAU * 6.0 + ph * 1.5);
			if (rd < 0.5 * uSPP && ph > 0.22 && ph < 0.94 && da < mix(0.25, 0.8, smoothstep(0.3, 0.85, ph))) put(ph < 0.6 ? 2 : ph < 0.8 ? 3 : 4);
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "charge", glow: "glow", glsl, order: 2 })]);
}

// Hawk Eye, on the archer (the origin is its middle; its feet 1.8 studs below). Ten wisps of green light lick
// upward round its body from its feet, green at the root and gold at the tip, each rising and going out by its
// head; a ring runs out over the ground at its feet; a hawk's slit eye opens over its head with a two-frame glint,
// holds and closes; gold and green motes rise; and the glow tints its body green-gold and lies on the ground.
// Layer "aura" holds what is in front of the archer (the wisps at its sides, the eye, the ring's near half, the
// motes); "back" holds the wisps behind it and the ring's far half, for a book drawn behind the unit.
export function createHawkEyeAura(ctx) {
	const ramp = ARCHER;
	const sq = flat(ctx);
	const eye = [0, 2.78];
	const wisps = (side) => /* glsl */ `
		${KIT}
		const float GY = ${f(GROUND)};
		const float SQ = ${f(sq)};
		void draw() {
			// The ring over the ground at its feet.
			float rk = (uT - 0.06) / 0.45;
			vec2 g = P - vec2(0.0, GY);
			if (rk >= 0.0 && rk < 1.0 && (g.y < 0.0) == ${side === "near"}) {
				float R = mix(0.5, 1.6, ease3(rk));
				float d = ellipseDist(g, vec2(R, R * SQ));
				bool broken = rk > 0.6 && vnoise(vec2(atan(g.y / SQ, g.x) * 2.6, 2.0)) < (rk - 0.6) / 0.4;
#ifdef SOFT
				add(uRamp[2], 0.3 * (1.0 - rk) * gauss(d, 0.14));
#else
				if (!broken && abs(d) < mix(1.2, 0.5, rk) * uSPP) {
					put(rk < 0.35 ? 4 : rk < 0.7 ? 2 : 1);
					return;
				}
#endif
			}
			for (int i = 0; i < 10; i++) {
				vec4 h = hash41(float(i) * 6.1 + 2.0);
				float th = (float(i) + 0.4 * h.x) / 10.0 * TAU;
				float xb = 0.78 * sin(th);
				bool near = cos(th) > 0.0;
				${side === "near" ? "if (abs(xb) < 0.5) continue;" : "if (near) continue;"}
				float u = (uT - 0.05 - 0.42 * h.y) / 0.34;
				if (u < 0.0 || u >= 1.0) continue;
				float yb = GY + 0.1 + 0.9 * h.z + 1.3 * u;
				float len = (0.9 + 0.6 * h.w) * pow(sin(PI * u), 0.6);
				float yt = min(yb + len, 1.9);
				if (P.y < yb || P.y > yt) continue;
				float v = (P.y - yb) / max(yt - yb, 1e-3);
				float x = xb * (1.0 - 0.25 * v) + 0.1 * sin((P.y - yb) * 5.0 + h.x * 6.0 - uT * 14.0) * v;
				float hw = mix(1.4, 0.45, v) * uSPP;
				float d = abs(P.x - x);
#ifdef SOFT
				add(uRamp[2], 0.3 * (1.0 - v) * gauss(d, 0.14));
#else
				if (d < hw) {
					${side === "near" ? "put(v < 0.3 ? 1 : v < 0.65 ? 2 : v < 0.85 ? 3 : 4);" : "put(v < 0.35 ? 1 : v < 0.75 ? 2 : 3);"}
					return;
				}
#endif
			}
#ifdef SOFT
			// The tint on its body and the pool of light on the ground.
			float tint = env4(uT, 0.08, 0.22, 0.4, 0.7);
			vec2 b = (P - vec2(0.0, 0.2)) / vec2(0.9, 1.7);
			add(uRamp[2], 0.38 * tint * exp(-dot(b, b) * 1.7));
			vec2 pg = g / vec2(1.6, 1.6 * SQ);
			add(uRamp[3], 0.3 * env4(uT, 0.04, 0.2, 0.45, 0.72) * exp(-dot(pg, pg) * 2.0));
#endif
		}
	`;
	// The hawk's eye, a sigil over its head that looks toward the foes (the screen's left), drawn on whole art
	// pixels: a line of light draws out from its middle, then its lids part into an almond 13 art pixels wide with
	// a pointed front corner, a cream upper lid, an amber lower lid and a dark rim round both; inside, a gold eye, a
	// light-green iris and a dark slit pupil, with a two-frame glint; a gold brow stroke rises back over it. It holds,
	// then breaks up into light.
	const eyeGlsl = /* glsl */ `
		${KIT}
		void draw() {
			float line = smoothstep(0.06, 0.15, uT);
			float open = smoothstep(0.15, 0.25, uT);
			float gone = smoothstep(0.52, 0.66, uT);
			if (line <= 0.0 || gone >= 1.0) return;
			vec2 e = P - ${v2(eye)};
			vec2 c = cellsFrom(${v2(eye)});
			float W = floor(6.0 * line + 0.5);
			float u = c.x / 6.5;
			float shape = max(1.0 - u * u, 0.0) * (u < 0.0 ? 1.0 + 0.45 * u : 1.0);
			float up = floor(3.3 * open * shape + 0.5);
			float lo = -floor(2.3 * open * shape + 0.5);
			bool inX = abs(c.x) <= W;
			bool marks = uT > 0.2;
			// The brow: a stroke that rises toward the back, from over the front corner to past the back one.
			float by = 5.0 + floor((c.x + 5.0) * 0.2);
			bool brow = false;
			bool browRim = false;
			bool dissolve = gone > 0.0 && hash21(c + 7.0) < gone * 1.1;
			vec2 ic = c - vec2(-1.0, 0.0);
			float ir = length(ic);
#ifdef SOFT
			add(uRamp[4], 0.38 * (1.0 - gone) * line * gauss(length(e * vec2(0.8, 1.7)), 0.55));
#else
			if (dissolve) return;
			if (brow) {
				put(c.x < 2.0 ? 4 : 3);
				return;
			}
			if (inX && c.y == up) {
				put(5);
				return;
			}
			if (inX && c.y == lo) {
				put(3);
				return;
			}
			if (inX && c.y < up && c.y > lo) {
				if (uT > 0.25 && uT < 0.31 && c.x == -2.0 && c.y == 1.0) {
					put(5);
					return;
				}
				if (ir <= 2.3) {
					put(c.x == -1.0 && abs(c.y) <= 1.0 ? 0 : ir <= 1.5 ? 2 : 1);
					return;
				}
				put(4);
				return;
			}
			// A dark rim round the lids and the brow, so the sigil reads on the bright field.
			if ((abs(c.x) <= W && (c.y == up + 1.0 || c.y == lo - 1.0)) || (abs(c.x) == W + 1.0 && c.y == 0.0) || browRim) put(0);
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "back", glsl: wisps("far"), order: 1 }),
		piece(ctx, { ramp, layer: "aura", glow: "glow", glsl: wisps("near"), order: 2 }),
		piece(ctx, { ramp, layer: "aura", glow: "glow", glsl: eyeGlsl, order: 3 }),
		glint(ctx, ramp, { layer: "aura", at: [eye[0] - 0.15, eye[1] + 0.15], start: 0.25, grow: 0.03, hold: 0.03, fade: 0.08, reach: 0.45, pinch: 0.42, rim: -1, bands: [5, 4, 3], order: 4 }),
		motes(ctx, ramp, {
			layer: "aura",
			glowLayer: "glow",
			count: 14,
			seed: 6,
			spawn: /* glsl */ `
				o = vec2((r.x - 0.5) * 2.2, -1.6 + 2.6 * r.y);
				v = vec2((r.z - 0.5) * 0.5, mix(1.0, 2.2, r.w));
				birth = 0.08 + 0.42 * s.x;
				life = mix(0.25, 0.4, s.y);
				big = s.z < 0.45 ? 1.0 : 0.0;
				sway = 0.06;
				gold = fract(fi * 0.41) < 0.5 ? 1.0 : 0.0;
			`,
			core: 5,
			body: 2,
			goldCore: 5,
			goldBody: 3,
			glow: { colour: 4, alpha: 0.28, reach: 0.18 },
			order: 5,
		}),
	]);
}

// The mage: arcane, frost and thunder (the goblins own fire). No book draws these now: the mage's books reach
// effects/mage.js's SPELLS through effects/magic.js's mageCharge `spell`. effects/index.js still names them.

// The Arcane Bolt in flight toward the screen's left, on a loop of `period` seconds (the game moves it; the
// origin is its middle): a violet-blue orb with a white core and a flickering tail, three sparks that circle
// it once a loop, and small crackles of light round it.
export function createArcaneBolt(ctx, { period = 0.3, radius = 0.3, length = 1.2 } = {}) {
	const ramp = ARCANE;
	const shape = (p, x) => `orb(${p}, vec2(1.0, 0.0), ${f(radius)}, ${f(length)}, uT / ${f(period)}, ${x})`;
	const glsl = /* glsl */ `
		${ORB}
		void draw() {
			float ph = uT / ${f(period)};
			float x;
			float d = ${shape("P", "x")};
#ifdef SOFT
			vec2 g = P - vec2(0.15, 0.0);
			add(uRamp[3], 0.5 * exp(-dot(g, g) / 0.22));
#else
			if (d <= 0.0) {
				float y;
				bool edge = ${shape("P + vec2(uSPP, 0.0)", "y")} > 0.0 || ${shape("P - vec2(uSPP, 0.0)", "y")} > 0.0 || ${shape("P + vec2(0.0, uSPP)", "y")} > 0.0 || ${shape("P - vec2(0.0, uSPP)", "y")} > 0.0;
				put(edge ? 1 : x < 0.25 ? 6 : x < 0.42 ? 5 : x < 0.6 ? 4 : x < 0.8 ? 3 : 2);
				return;
			}
			for (int i = 0; i < 3; i++) {
				float a = TAU * (ph + float(i) / 3.0);
				if (plusStamp(cellsFrom(vec2(cos(a) * 0.5, sin(a) * 0.38)), 1.0)) {
					put(5);
					return;
				}
			}
			float pick = floor(fract(ph) * 6.0 + 0.5);
			for (int i = 0; i < 2; i++) {
				vec4 h = hash41(float(i) * 4.1 + pick * 3.3);
				float a = h.x * TAU;
				vec2 a0 = vec2(cos(a), sin(a)) * 0.38;
				vec2 a1 = a0 + vec2(cos(a + h.y - 0.5), sin(a + h.y - 0.5)) * 0.22;
				vec2 a2 = a1 + vec2(cos(a - h.z + 0.5), sin(a - h.z + 0.5)) * 0.18;
				if (sdSeg(P, a0, a1) < 0.5 * uSPP || sdSeg(P, a1, a2) < 0.5 * uSPP) {
					put(4);
					return;
				}
			}
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "bolt", glow: "glow", glsl })]);
}

// An arcane hit, at the target's middle: a violet-blue burst with a cross of light, a ring that snaps out,
// sparks and twinkling stars.
export function createArcaneHit(ctx) {
	const ramp = ARCANE;
	return assemble(ramp, [
		ring(ctx, ramp, { layer: "hit", glowLayer: "glow", start: 0.015, life: 0.28, from: 0.4, to: 1.75, width: 0.24, widthEnd: 0.06, rim: 1, rimOut: true, bands: [6, 5, 4, 3], breakup: 0.5, seed: 3, order: 1, glow: { colour: 4, alpha: 0.45, reach: 0.4 } }),
		sparks(ctx, ramp, { layer: "hit", glowLayer: "glow", count: 16, seed: 4, speed: [6, 11], life: [0.12, 0.26], colours: [3, 4, 5, 6], glow: { colour: 4, alpha: 0.4, reach: 2 } }),
		particles(ctx, {
			ramp,
			layer: "hit",
			glowLayer: "glow",
			count: 10,
			seed: 5,
			spawn: /* glsl */ `
				float a = (fi + r.x) / 10.0 * TAU;
				o = vec2(cos(a), sin(a)) * 0.4;
				v = vec2(cos(a), sin(a)) * mix(2.0, 4.0, r.y);
				birth = 0.04 + 0.08 * r.z;
				life = mix(0.18, 0.26, r.w);
				size = 1.0 + floor(s.x * 1.99);
			`,
			drag: 3,
			shape: "star",
			twinkle: 36,
			colours: [4, 5, 6],
			heat: [1, 0],
			order: 2,
			glow: { colour: 4, alpha: 0.4, reach: 2 },
		}),
		burst(ctx, ramp, { layer: "hit", glowLayer: "glow", start: 0, grow: 0.025, hold: 0.03, fade: 0.13, radius: 0.95, inner: 0.4, spikes: 10, sharp: 2.2, alt: 0.4, rim: 1, rimOut: true, core: 0.45, bands: [6, 5, 4, 3], order: 3, glow: { colour: 5, alpha: 0.7, reach: 0.7 } }),
		glint(ctx, ramp, { layer: "hit", start: 0, grow: 0.02, hold: 0.04, fade: 0.14, reach: 1.4, pinch: 0.45, rim: -1, bands: [6, 5, 4], order: 4 }),
	]);
}

// The Frost Lance in flight toward the screen's left, on a loop of `period` seconds (the game moves it; the
// origin is its middle): a long spear of ice with a lit face above, a shaded face below and a white ridge, a
// glint that runs along it once a loop, and a trail of frost motes behind it.
export function createFrostLance(ctx, { period = 0.3 } = {}) {
	const ramp = FROST;
	const glsl = /* glsl */ `
		float spear(vec2 p) {
			if (p.x < -1.5 || p.x > 0.5) return 1.0;
			return abs(p.y) - (p.x < -0.9 ? 0.17 * (p.x + 1.5) / 0.6 : 0.17 * (0.5 - p.x) / 1.4);
		}
		void draw() {
			float ph = uT / ${f(period)};
#ifdef SOFT
			add(uRamp[5], 0.45 * exp(-P.y * P.y / 0.05) * smoothstep(2.4, 0.2, P.x) * smoothstep(-1.75, -1.3, P.x));
#else
			if (spear(P) > 0.0) {
				if (spear(P + vec2(uSPP, 0.0)) <= 0.0 || spear(P - vec2(uSPP, 0.0)) <= 0.0 || spear(P + vec2(0.0, uSPP)) <= 0.0 || spear(P - vec2(0.0, uSPP)) <= 0.0) put(0);
				return;
			}
			float glint = abs(P.x - mix(-1.3, 0.3, fract(ph)));
			if (abs(P.y) < 0.5 * uSPP || P.x < -1.25 || glint < 1.5 * uSPP) put(4);
			else put(P.y > 0.0 ? 3 : 2);
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "lance", glow: "glow", glsl, order: 2 }),
		particles(ctx, {
			ramp,
			layer: "lance",
			count: 14,
			seed: 7,
			period,
			spawn: /* glsl */ `
				o = vec2(mix(0.0, 0.6, r.x), (r.y - 0.5) * 0.3);
				v = vec2(mix(1.6, 3.2, r.z), (r.w - 0.5) * 1.2);
				birth = fi / 14.0 * ${f(period)};
				life = ${f(period * 0.85)};
				size = floor(s.x * 1.6);
			`,
			drag: 2,
			shape: "plus",
			twinkle: 40,
			colours: [5, 3, 4],
			heat: [1, 0],
			order: 1,
		}),
	]);
}

// Frost bursting on the target, at its middle: a white flash, a ring of frost, twelve long shards of ice that
// burst out, turn and fall, puffs of frost mist and glinting sparkles.
export function createFrostBurst(ctx) {
	const ramp = FROST;
	const glsl = /* glsl */ `
		// Shard i now: its middle (xy), turn (z) and scale (w); its half-length and half-width in hw.
		vec4 shard(int i, out vec2 hw) {
			vec4 h = hash41(float(i) * 3.3 + 1.7);
			float a = (float(i) + 0.4 * h.x) / 12.0 * TAU;
			vec2 out_ = vec2(cos(a), sin(a));
			hw = vec2(mix(0.3, 0.5, h.y), mix(0.06, 0.09, h.z));
			float k = max(uT - 0.02, 0.0);
			float e = exp(-3.0 * k);
			float speed = mix(4.0, 7.0, h.w);
			vec2 pos = out_ * (0.15 + speed * (1.0 - e) / 3.0) + vec2(0.0, -10.0) * (k / 3.0 - (1.0 - e) / 9.0);
			return vec4(pos, a + (h.x - 0.5) * 4.0 * k, 1.0 - smoothstep(0.24, 0.42, k));
		}
		bool onShard(vec2 p, out float side, out float e) {
			for (int i = 0; i < 12; i++) {
				vec2 hw;
				vec4 s = shard(i, hw);
				if (s.w <= 0.05 || uT < 0.02) continue;
				vec2 q = rot(-s.z) * (p - s.xy) / s.w;
				e = abs(q.x) / hw.x + abs(q.y) / hw.y;
				if (e <= 1.0) {
					side = q.y;
					return true;
				}
			}
			return false;
		}
		void draw() {
			float side;
			float e;
#ifdef SOFT
			if (onShard(P, side, e)) add(uRamp[3], 0.3);
#else
			if (onShard(P, side, e)) {
				put(e > 0.7 ? 4 : side > 0.0 ? 3 : 2);
				return;
			}
			if (onShard(P + vec2(uSPP, 0.0), side, e) || onShard(P - vec2(uSPP, 0.0), side, e) || onShard(P + vec2(0.0, uSPP), side, e) || onShard(P - vec2(0.0, uSPP), side, e)) put(0);
#endif
		}
	`;
	return assemble(ramp, [
		puffs(ctx, ramp, { layer: "frost", glowLayer: "glow", count: 9, seed: 5, spread: [0.6, 0.5], r0: 0.2, r1: 0.55, drift: [0, 0.3], rise: 0.3, start: 0.04, stagger: 0.08, life: 0.38, wear: 0.4, colours: [-1, 2, 5, 3], order: 1 }),
		ring(ctx, ramp, { layer: "frost", glowLayer: "glow", start: 0.02, life: 0.3, from: 0.4, to: 2.0, width: 0.22, widthEnd: 0.05, rim: 0, rimOut: true, bands: [4, 3, 2], breakup: 0.5, seed: 6, order: 2, glow: { colour: 3, alpha: 0.4, reach: 0.4 } }),
		piece(ctx, { ramp, layer: "frost", glow: "glow", glsl, order: 3 }),
		particles(ctx, {
			ramp,
			layer: "frost",
			glowLayer: "glow",
			count: 12,
			seed: 8,
			spawn: /* glsl */ `
				float a = r.x * TAU;
				o = vec2(cos(a), sin(a)) * mix(0.4, 1.4, r.y);
				v = vec2(cos(a), sin(a)) * 1.0 + vec2(0.0, 0.6);
				birth = 0.06 + 0.2 * r.z;
				life = mix(0.15, 0.25, r.w);
				size = 1.0;
			`,
			drag: 2,
			shape: "star",
			twinkle: 40,
			colours: [3, 4],
			heat: [1, 0],
			order: 4,
			glow: { colour: 3, alpha: 0.35, reach: 1.5 },
		}),
		burst(ctx, ramp, { layer: "frost", glowLayer: "glow", start: 0, grow: 0.02, hold: 0.03, fade: 0.1, radius: 0.9, inner: 0.45, spikes: 6, sharp: 3, alt: 0.3, phase: 90, rim: -1, core: 0.55, bands: [4, 3], order: 5, glow: { colour: 3, alpha: 0.7, reach: 0.8 } }),
	]);
}

// Thunder on the target (the origin is its middle; the ground is 1.8 studs below): a white-blue flash at the
// top of the frame, then a jagged bolt cracks down from it through the target to the ground, flickering into a
// new shape every 0.04 s with two branches, a burst of light where it strikes and a ring over the ground,
// sparks thrown up, and a dim afterglow.
export function createThunderStrike(ctx, { top = 7.0 } = {}) {
	const ramp = SKY;
	const glsl = /* glsl */ `
		vec2 boltPoint(int j, float e) {
			vec2 p = mix(vec2(0.0, ${f(top)}), vec2(0.0, ${f(GROUND)}), float(j) / 11.0);
			if (j > 0 && j < 11) p.x += (hash21(vec2(float(j), e)) - 0.5) * 0.9;
			return p;
		}
		float boltDist(vec2 p, float e) {
			float d = 1e3;
			for (int j = 0; j < 11; j++) d = min(d, sdSeg(p, boltPoint(j, e), boltPoint(j + 1, e)));
			for (int b = 0; b < 2; b++) {
				vec2 a = boltPoint(3 + 4 * b, e);
				float side = hash21(vec2(float(b) + 7.0, e)) < 0.5 ? -1.0 : 1.0;
				vec2 c = a + vec2(side * 0.7, -0.8);
				d = min(d, min(sdSeg(p, a, c) + 0.04, sdSeg(p, c, c + vec2(side * 0.3, -0.6)) + 0.07));
			}
			return d;
		}
		void draw() {
			float e = floor(uT / 0.04);
			float d = boltDist(P, e);
			bool on = uT > 0.03 && uT < 0.3 && hash21(vec2(e, 3.0)) > 0.15;
#ifdef SOFT
			if (uT > 0.03 && uT < 0.4) add(uRamp[3], 0.55 * (uT < 0.3 ? 1.0 : 1.0 - (uT - 0.3) / 0.1) * exp(-d * d / 0.06));
#else
			if (on) {
				if (d < 0.6 * uSPP) put(4);
				else if (d < 1.6 * uSPP) put(3);
				else if (d < 2.5 * uSPP) put(1);
			} else if (uT >= 0.3 && uT < 0.4 && d < 0.6 * uSPP) put(2);
#endif
		}
	`;
	return assemble(ramp, [
		ring(ctx, ramp, { layer: "thunder", glowLayer: "glow", at: [0, GROUND], start: 0.06, life: 0.32, from: 0.4, to: 1.7, width: 0.3, widthEnd: 0.08, squash: flat(ctx), bands: [4, 3, 2], breakup: 0.5, seed: 9, order: 1, glow: { colour: 3, alpha: 0.45, reach: 0.4 } }),
		piece(ctx, { ramp, layer: "thunder", glow: "glow", glsl, order: 2 }),
		sparks(ctx, ramp, { layer: "thunder", glowLayer: "glow", at: [0, GROUND + 0.1], count: 14, seed: 11, start: 0.05, speed: [4, 8], life: [0.15, 0.28], drag: 3, gravity: [0, -10], spread: 0.45, turn: Math.PI / 2, colours: [3, 4, 5], glow: { colour: 3, alpha: 0.4, reach: 2 } }),
		burst(ctx, ramp, { layer: "thunder", glowLayer: "glow", at: [0, top], start: 0, grow: 0.025, hold: 0.06, fade: 0.08, radius: 0.95, inner: 0.5, spikes: 8, sharp: 2.5, alt: 0.4, rim: -1, core: 0.6, bands: [4, 3, 2], order: 3, glow: { colour: 3, alpha: 0.8, reach: 1.0 } }),
		burst(ctx, ramp, { layer: "thunder", glowLayer: "glow", at: [0, 0], start: 0.04, grow: 0.025, hold: 0.04, fade: 0.12, radius: 1.0, inner: 0.4, spikes: 10, sharp: 2.5, alt: 0.45, rim: 1, bands: [4, 3, 2], order: 4, glow: { colour: 3, alpha: 0.7, reach: 0.8 } }),
	]);
}

// Light at the tip of the mage's staff while it casts, on a loop of `period` seconds. The origin is the mage's
// middle; the light is at its staff's tip, `tip` studs from there (up, and toward the foes on the screen's
// left): a blue-white star that pulses twice a loop over a white core, and four motes that circle it once a
// loop.
export function createMageCastGlow(ctx, { period = 0.6, tip = [-1.05, 1.8] } = {}) {
	const ramp = ARCANE;
	const glsl = /* glsl */ `
		void draw() {
			float ph = uT / ${f(period)};
			float pulse = 0.5 + 0.5 * cos(TAU * 2.0 * ph);
			vec2 q = P - ${v2(tip)};
#ifdef SOFT
			add(uRamp[4], (0.4 + 0.25 * pulse) * exp(-dot(q, q) / 0.1));
#else
			float r = length(q);
			if (r < 0.13 + 0.04 * pulse) {
				put(r < 0.07 ? 6 : 5);
				return;
			}
			if (star4(q, 0.3 + 0.18 * pulse, 0.4) <= 0.0) {
				put(r < 0.2 ? 5 : 4);
				return;
			}
			for (int i = 0; i < 4; i++) {
				float a = TAU * (ph + float(i) / 4.0);
				if (dotStamp(cellsFrom(${v2(tip)} + vec2(cos(a) * 0.45, sin(a) * 0.3)), i % 2 == 0 ? 1.0 : 0.0)) {
					put(i % 2 == 0 ? 4 : 3);
					return;
				}
			}
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "cast", glow: "glow", glsl })]);
}

// Mana Ward on an ally (the origin is its middle): a barrier of blue hexagons stands round it, a hexagon of
// cells 0.8 studs across with a bright outline, that grows from its middle; a band of light sweeps across it
// from up left, and then its cells go out one by one and the outline fades.
export function createManaWardAura(ctx) {
	const ramp = SKY;
	const glsl = /* glsl */ `
		const vec2 HS = vec2(1.0, 1.7320508);
		// The hexagon cell (pointy top, one unit across its flats) that holds p: p from its middle (xy), its id (zw).
		vec4 hexCell(vec2 p) {
			vec2 a = mod(p, HS) - HS * 0.5;
			vec2 b = mod(p - HS * 0.5, HS) - HS * 0.5;
			vec2 g = dot(a, a) < dot(b, b) ? a : b;
			return vec4(g, p - g);
		}
		// 0.5 on a unit hexagon's edge.
		float hexDist(vec2 g) {
			g = abs(g);
			return max(dot(g, normalize(HS)), g.x);
		}
		void draw() {
			float R = 2.1 * ease3(uT / 0.14);
			if (R <= 0.0) return;
			vec2 q = P - vec2(0.0, 0.1);
			float e = (0.5 - hexDist(q / (1.7320508 * R))) * 1.7320508 * R;
			if (e < 0.0) return;
			float fade = 1.0 - smoothstep(0.6, 0.9, uT);
			vec4 cell = hexCell(q / 0.8);
			bool lit = abs(q.x - 0.6 * q.y - mix(-3.2, 3.2, (uT - 0.12) / 0.4)) < 0.55;
#ifdef SOFT
			add(uRamp[2], (0.16 + (lit ? 0.25 : 0.0)) * fade);
#else
			if (e < 2.0 * uSPP && fade > 0.05) {
				put(lit ? 4 : 3);
				return;
			}
			if (hash21(cell.zw + 3.7) > fade) return;
			if ((0.5 - hexDist(cell.xy)) * 0.8 < 0.5 * uSPP) put(lit ? 4 : 1);
			else if (lit && hash21(cell.zw) > 0.6) put(3);
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "ward", glow: "glow", glsl })]);
}

// The cleric: its mace, healing, prayer, the holy pillar, blessing, revival and its sanctuary circle (the
// casting circle in gold with a twelve-point star; see effects/mage.js).

// Rising sparkles round `at` (half-size `spread`), born within `births` of `start`.
function rising(ctx, ramp, { layer, glowLayer = "glow", at, spread, count = 14, seed = 1, start = 0, births = 0.4, life = [0.2, 0.35], rise = [1.5, 3], shape = "star", colours, order = 3 }) {
	return particles(ctx, {
		ramp,
		layer,
		glowLayer,
		count,
		seed,
		spawn: /* glsl */ `
			o = ${v2(at)} + (vec2(r.x, r.y) * 2.0 - 1.0) * ${v2(spread)};
			v = vec2((r.z - 0.5) * 0.6, mix(${f(rise[0])}, ${f(rise[1])}, r.w));
			birth = ${f(start)} + ${f(births)} * s.x;
			life = mix(${f(life[0])}, ${f(life[1])}, s.y);
			size = floor(s.z * 1.99);
		`,
		drag: 0.5,
		shape,
		twinkle: 32,
		colours,
		heat: [1, 0],
		order,
		glow: { colour: colours[colours.length - 1], alpha: 0.35, reach: 1.5 },
	});
}

// The cleric's mace: HOLY's rim and golds, its cream (5), its burst's cream-white (6, the blow's first two frames
// only) and a dust colour (7).
const MACE = [...HOLY.slice(0, 5), HOLY[6], HOLY[7], [176, 150, 116]];

// A blow of the cleric's holy mace, at the target's middle (the ground 1.8 studs below; the blow lands at once):
// a crack star of seven uneven, kinked spikes up to 4.7 studs across that snaps out in 0.03 s round a white-gold
// heart 1 stud across on its first frame; on the second the heart opens into a thin cream ring and the spikes pull
// back from the middle, so from then on the target shows through it (hollow, as the reference's hits are; a filled
// cream disc covers the goblin). Held from the third frame, the spikes are gold to amber (0.73 luma at most, since the
// game lifts an unlit book's colours about 1.2 times), hold to 0.15 s and draw in by 0.24 s; a thin gold shock ring
// with an ember rim snaps out to 4.6 studs across and breaks by 0.2 s; embers flung out from the ring's middle, most of
// them out of the far side (to the screen's left), as pills 2 art pixels wide and up to 11 long; four chunks of glowing
// debris with dark rims kicked up to the left that tumble and fall; a ring of dust over the ground at its feet; and two
// gold sparkles that twinkle after it, the holy note.
export function createMaceHit(ctx) {
	const ramp = MACE;
	const sq = flat(ctx);
	const glsl = /* glsl */ `
		${KIT}
		const float GY = ${f(GROUND)};
		const float SQ = ${f(sq)};
		// The crack star's size now: it snaps out in 0.03 s, holds to 0.15 s, then draws in and thins by 0.24 s.
		float starSize(float k) { return k < 0.03 ? mix(0.8, 1.0, k / 0.03) : 1.0 - 0.75 * smoothstep(0.15, 0.24, k); }
		// Whether p is in spike i of the crack star (seven uneven spikes, each kinked once like a crack): its share
		// along the spike (u) and how near its edge (edge, in art pixels).
		bool spike(vec2 p, int i, float size, out float u, out float edge) {
			float fi = float(i);
			vec4 h = hash41(fi * 3.7 + 1.0);
			float ang = (fi + 0.35 * h.x) / 7.0 * TAU + 0.3;
			vec2 dir = vec2(cos(ang), sin(ang));
			vec2 nrm = vec2(-dir.y, dir.x);
			float L = mix(1.35, 2.35, h.y) * size;
			float along = dot(p, dir);
			if (along < 0.2 || along > L) return false;
			u = along / L;
			// The kink: the spike's line steps sideways at 45 percent of its length.
			float centre = (h.z - 0.5) * 0.36 * smoothstep(0.35, 0.55, u) * L;
			float w = mix(0.34, 0.0, u) * mix(0.8, 1.15, h.w) * (0.6 + 0.4 * size);
			float d = abs(dot(p, nrm) - centre);
			edge = (w - d) / uSPP;
			return d < max(w, 0.5 * uSPP);
		}
		void draw() {
			float k = uT;
			float size = starSize(k);
			// The first frame (the blow's flash) and the second (the heart opening).
			bool first = k < 0.025;
			bool hot = k < 0.05;
			float r = length(P * vec2(1.0, 1.1));
			// The spikes start this far out from the middle: from the second frame the middle is open.
			float open_ = first ? 0.2 : mix(0.62, 0.92, smoothstep(0.05, 0.2, k));
			// The shock ring: after the star's two hot frames it snaps out to 2.3 studs, thin, and breaks by 0.2 s.
			float g = ease3((k - 0.045) / 0.12);
			float RR = mix(1.5, 2.3, g);
			float half_ = mix(1.0, 0.5, smoothstep(0.03, 0.12, k)) * uSPP;
			float a = atan(P.y, P.x);
			bool broken = k < 0.045 || (k > 0.09 && vnoise(vec2(a * 3.4, 5.0)) < (k - 0.09) / 0.11);
			// The dust ring over the ground at the feet.
			float dk = (k - 0.02) / 0.3;
			vec2 gq = P - vec2(0.0, GY);
			float dd = dk >= 0.0 && dk < 1.0 ? ellipseDist(gq, vec2(mix(0.45, 1.5, ease3(dk)), mix(0.45, 1.5, ease3(dk)) * SQ)) : 1e3;
			bool dBroken = dk > 0.45 && vnoise(vec2(atan(gq.y / SQ, gq.x) * 2.6, 9.0)) < (dk - 0.45) / 0.55;
#ifdef SOFT
			// The flash's bloom on the first frame, a small one; then a faint warm ring round the open middle.
			if (first) add(uRamp[4], 0.42 * gauss(r, 0.75));
			else add(uRamp[3], 0.2 * (1.0 - smoothstep(0.05, 0.22, k)) * gauss(r - 1.0, 0.45));
			if (k < 0.2 && !broken) add(uRamp[3], 0.22 * (1.0 - k / 0.2) * gauss(length(P) - RR, 0.16));
			if (dk >= 0.0 && dk < 1.0 && !dBroken) add(uRamp[7], 0.2 * (1.0 - 0.7 * dk) * gauss(dd, 0.1));
#else
			// The heart: a white-gold disc 1 stud across on the first frame; a thin cream ring on the second.
			if (first && r < 0.5) {
				put(r < 0.32 ? 6 : 5);
				return;
			}
			if (!first && hot && abs(r - 0.56) < 0.75 * uSPP) {
				put(5);
				return;
			}
			if (k < 0.24 && r > open_) {
				for (int i = 0; i < 7; i++) {
					float u;
					float edge;
					if (!spike(P, i, size, u, edge)) continue;
					// White-gold toward the heart on the first frame, cream to amber on the second; then gold to amber
					// (held), with an amber edge.
					if (edge < 1.0) put(u < 0.5 ? 2 : 1);
					else if (first) put(u < 0.45 ? 6 : u < 0.7 ? 4 : 3);
					else if (hot) put(u < 0.4 ? 5 : u < 0.7 ? 4 : 3);
					else put(u < 0.55 ? 3 : 2);
					return;
				}
			}
			float dr = length(P) - RR;
			if (k < 0.2 && !broken && abs(dr) < half_ + 0.5 * uSPP) {
				put(dr > half_ - 0.5 * uSPP ? 1 : 3);
				return;
			}
			if (!dBroken && abs(dd) < mix(1.0, 0.5, dk) * uSPP) {
				put(gq.y < 0.0 && dd > 0.0 ? 0 : 7);
				return;
			}
#endif
		}
	`;
	// Two gold sparkles that twinkle after the blow.
	const sparkles = /* glsl */ `
		${KIT}
		void draw() {
#ifndef SOFT
			for (int i = 0; i < 2; i++) {
				vec2 at = i == 0 ? vec2(-0.95, 0.75) : vec2(0.7, -0.6);
				float k = (uT - (i == 0 ? 0.07 : 0.1)) / 0.13;
				if (k < 0.0 || k >= 1.0) continue;
				vec2 c = cellsFrom(at);
				float n = k < 0.3 ? 1.0 : k < 0.7 ? 2.0 : 1.0;
				if (plusStamp(c, n)) {
					put(abs(c.x) + abs(c.y) == 0.0 ? 4 : 3);
					return;
				}
			}
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "hit", glow: "glow", glsl, order: 2 }),
		embers(ctx, ramp, {
			layer: "hit",
			glowLayer: "glow",
			count: 14,
			seed: 6,
			spawn: /* glsl */ `
				// Ten out of the far side (to the left), four the other way, from outside the open middle.
				float a = fi < 10.0 ? PI + (fi / 9.0 - 0.5) * 1.9 : (fi - 11.5) * 0.55;
				a += 0.15 * (r.x - 0.5);
				o = vec2(cos(a), sin(a)) * 0.95;
				v = vec2(cos(a), sin(a)) * mix(7.0, 13.0, r.y);
				birth = 0.005 + 0.025 * r.z;
				life = mix(0.13, 0.22, r.w);
			`,
			gravity: [0, -6],
			drag: 4,
			length: [5, 11],
			stretch: 0.7,
			width: 2,
			colours: [4, 3, 2],
			glow: { colour: 4, alpha: 0.3, reach: 0.14 },
			order: 1,
		}),
		// Debris: chunks two and three art pixels across, glowing orange in dark rims, kicked up to the left.
		particles(ctx, {
			ramp,
			layer: "hit",
			count: 4,
			seed: 9,
			spawn: /* glsl */ `
				float a = mix(2.0, 2.75, (fi + r.x) / 4.0);
				o = vec2(-0.8, 0.1 + 0.05 * (r.y - 0.5));
				v = vec2(cos(a), sin(a)) * mix(5.0, 7.5, r.z);
				birth = 0.02 + 0.015 * r.w;
				life = mix(0.2, 0.26, s.x);
				size = fi < 2.0 ? 2.0 : 1.0;
			`,
			gravity: [0, -26],
			drag: 1.5,
			shape: "dot",
			colours: [2, 3],
			heat: [1, 0],
			sizeEnd: 0.6,
			outline: 0,
			order: 1,
		}),
		piece(ctx, { ramp, layer: "hit", glsl: sparkles, order: 5 }),
	]);
}

// Healing light rising round an ally (the origin is its middle; its feet 1.8 studs below), after the reference's
// heals: light gathers in a ring at its feet, and at the heal (0.18 s, the hit; its book starts at 0.03 s, so the
// heal lands 0.15 s after the cue) three ribbons of green light
// spring from the ground and spiral up round it to above its head, a ring bursts out over the ground, round
// motes rise like fireflies, and the glow blooms on its body and lies on the ground as a pool of light. Layer
// "heal" holds what passes in front of the ally (the ribbons' near turns, the ring's near half, the motes);
// "back" holds what passes behind it (their far turns and the ring's far half), for a book drawn behind the
// unit. Its colours: green from deep to pale, cream at the ribbons' heads, gold for the sparkles only.
export function createHealLight(ctx) {
	const ramp = LIFE;
	const sq = flat(ctx);
	const HIT = 0.18;
	const shared = /* glsl */ `
		${KIT}
		const float GY = ${f(GROUND)};
		const float SQ = ${f(sq)};
		// Ribbon i at height y now: its x on the screen; c the cosine of its turn (> 0 on the near side) and m
		// its slope dx/dy.
		float ribbonX(int i, float y, out float c, out float m) {
			float h = clamp((y - GY) / 4.6, 0.0, 1.0);
			float R = 0.74 + 0.2 * h;
			float k = 2.4;
			float th = k * (y - GY) + float(i) * TAU / 3.0 + 0.7 + 2.0 * uT;
			c = cos(th);
			m = R * k * c + 0.2 * sin(th) / 4.6;
			return R * sin(th);
		}
		// Ribbon i's head (x) and tail (y) heights now: the head springs up from the feet at the heal and slows
		// above the ally's head; the tail follows and catches it.
		vec2 ribbonSpan(int i) {
			float s0 = ${f(HIT - 0.02)} + 0.035 * float(i);
			float head = GY + 4.7 * ease3((uT - s0) / 0.4);
			float tail = GY + 4.7 * ease3((uT - s0 - 0.13) / 0.4);
			return vec2(head, tail);
		}
		// The ring on the ground: it gathers in to the feet before the heal, then bursts out. Its radius now (x),
		// its half-thickness in art pixels (y), and its age 0 to 1 (z; < 0 or >= 1 when it is not there).
		vec3 groundRing() {
			if (uT < ${f(HIT)}) {
				float k = uT / ${f(HIT)};
				return vec3(mix(1.45, 0.5, ease3(k)), 0.55, 0.999 * k * 0.3);
			}
			float k = (uT - ${f(HIT)}) / 0.45;
			return vec3(mix(0.5, 1.8, ease3(k)), mix(1.25, 0.55, k), k < 1.0 ? 0.3 + 0.7 * k : 1.0);
		}
	`;
	const ribbons = (side) => /* glsl */ `
		${shared}
		void draw() {
			// The ring: its near half (below its middle on the screen) on the near side.
			vec3 gr = groundRing();
			vec2 q = P - vec2(0.0, GY);
			bool near = q.y < 0.0;
			if (gr.z >= 0.0 && gr.z < 1.0 && near == ${side === "near"}) {
				float d = ellipseDist(q, vec2(gr.x, gr.x * SQ));
				float a = atan(q.y / SQ, q.x);
				bool broken = gr.z > 0.7 && vnoise(vec2(a * 2.6, 3.0)) < (gr.z - 0.7) / 0.3;
				bool dashed = uT < ${f(HIT)} && fract(a / TAU * 10.0 + uT * 3.0) < 0.35;
#ifdef SOFT
				add(uRamp[2], 0.4 * (1.0 - gr.z) * gauss(d, 0.16));
#else
				if (!broken && !dashed && abs(d) < gr.y * uSPP) {
					put(uT < ${f(HIT)} ? 2 : d < -0.3 * gr.y * uSPP ? (gr.z < 0.42 ? 6 : 3) : (gr.z < 0.6 ? 3 : 2));
					return;
				}
#endif
			}
			for (int i = 0; i < 3; i++) {
				vec2 sp = ribbonSpan(i);
				// Done rising, the last of it goes (motes take its place).
				if (sp.x - sp.y < 0.3 || P.y > sp.x + uSPP || P.y < sp.y) continue;
				float c;
				float m;
				float x = ribbonX(i, P.y, c, m);
				if ((c > 0.0) != ${side === "near"}) continue;
				float d = abs(P.x - x) / sqrt(1.0 + m * m);
				float u = clamp((sp.x - P.y) / max(sp.x - sp.y, 1e-3), 0.0, 1.0);
				// Done rising, the ribbon thins away from its tail.
				float hw = uSPP * mix(${side === "near" ? "1.05, 0.5" : "0.75, 0.5"}, u);
#ifdef SOFT
				add(uRamp[2], 0.4 * (1.0 - 0.6 * u) * gauss(d, 0.2));
#else
				if (d < hw) {
					${side === "near" ? "put(u < 0.1 ? 6 : u < 0.45 ? 3 : u < 0.8 ? 2 : 1);" : "put(u < 0.12 ? 3 : u < 0.55 ? 2 : 1);"}
					return;
				}
#endif
			}
#ifdef SOFT
			// The heal's bloom on the ally's body (it tints the sprite green), and the pool of light on the ground.
			float bloom = ${f(HIT)} <= uT ? (uT < ${f(HIT + 0.06)} ? 1.0 : 1.0 - smoothstep(${f(HIT + 0.06)}, ${f(HIT + 0.42)}, uT)) : smoothstep(0.0, ${f(HIT)}, uT) * 0.35;
			vec2 b = (P - vec2(0.0, 0.25)) / vec2(0.95, 1.75);
			add(uRamp[2], 0.6 * bloom * exp(-dot(b, b) * 1.6));
			float pool = env4(uT, 0.02, ${f(HIT + 0.05)}, 0.45, 0.72);
			vec2 g = (P - vec2(0.0, GY)) / vec2(1.75, 1.75 * SQ);
			add(uRamp[2], 0.38 * pool * exp(-dot(g, g) * 2.2));
#endif
		}
	`;
	// A four-point sparkle on its chest at the heal.
	const sparkle = /* glsl */ `
		${KIT}
		void draw() {
			float k = (uT - ${f(HIT)}) / 0.12;
			if (k < 0.0 || k >= 1.0) return;
			vec2 q = P - vec2(-0.12, 0.45);
			float R = 0.55 * (k < 0.25 ? 0.6 + 1.6 * k : 1.0 - 0.75 * (k - 0.25) / 0.75);
#ifndef SOFT
			if (star4(q, R, 0.42) <= 0.0) put(length(q) < 0.32 * R ? 6 : length(q) < 0.6 * R ? 5 : 4);
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "back", glsl: ribbons("far"), order: 1 }),
		piece(ctx, { ramp, layer: "heal", glow: "glow", glsl: ribbons("near"), order: 2 }),
		motes(ctx, ramp, {
			layer: "heal",
			glowLayer: "glow",
			count: 16,
			seed: 4,
			spawn: /* glsl */ `
				if (fi < 3.0) {
					// One mote where each ribbon ends, above the head.
					float th = 2.4 * 4.7 + fi * TAU / 3.0 + 0.7 + 2.0 * ${f(HIT + 0.47)};
					o = vec2(0.94 * sin(th), 2.75 + 0.1 * r.x);
					v = vec2((r.y - 0.5) * 0.8, 0.5);
					birth = ${f(HIT + 0.38)} + 0.035 * fi;
					life = mix(0.18, 0.24, r.z);
				} else {
					o = vec2((r.x - 0.5) * 1.9, -1.6 + 3.2 * r.y * r.y);
					v = vec2((r.z - 0.5) * 0.5, mix(0.6, 1.5, r.w));
					birth = ${f(HIT - 0.04)} + 0.32 * s.x;
					life = mix(0.3, 0.5, s.y);
				}
				big = s.z < 0.55 ? 1.0 : 0.0;
				sway = 0.08 + 0.1 * s.w;
				gold = fract(fi * 0.37) < 0.3 ? 1.0 : 0.0;
			`,
			core: 6,
			body: 2,
			order: 3,
		}),
		piece(ctx, { ramp, layer: "heal", glsl: sparkle, order: 4 }),
	]);
}

// The casting circles under the cleric (style "holy": sanctuary_floor) and the mage (style "arcane":
// arcane_circle_floor), floor books (drawn straight down; the origin is the middle, on the ground under the
// caster), on a loop of `period` seconds. Made for the battle camera's 12-degree pitch, which shows the ground
// at a fifth of its depth: a bold outer ring 4 art pixels thick, a band of `glyphs` fine marks 3 art pixels
// square that stand upright on the screen (drawn stretched along the ground's depth, which the pitch squashes
// back) and are clipped to the band, so they are whole at the sides and thin dashes at the front and back, an
// inner ring 3 pixels thick and a clear middle, where the glow lies as a pool of light. Two highlights run round
// the outer ring (half a turn a loop, so the loop closes) and light the glyphs they pass; a third runs the other
// way round the inner ring. Nothing turns, so no fine detail crawls, and a loop that starts on any frame looks the
// same. `stage` "in" is a one-shot that draws the circle on over 0.15 s (the outer ring traced clockwise from its
// near side with a bright pen, each glyph lit as the pen passes, the inner ring traced the other way, the pool of
// light rising), for a cue before the loop; "out" is a one-shot that breaks it into arcs that open out a little
// and go, glyphs first, over 0.2 s, for a cue as the loop stops. Its colours stop at 0.85 luma: it lies under
// the caster for a second or more.
const CIRCLES = {
	// edge: the outer ring's outer pixel; body, line, hot: its body, its inner line and where a highlight is;
	// inner: the inner ring; glow: the pool's colour.
	holy: { ramp: HOLY, edge: 2, body: 4, line: 5, hot: 6, inner: 3, glow: 4 },
	arcane: { ramp: null, edge: 1, body: 2, line: 4, hot: 5, inner: 3, glow: 3 },
};
function castCircleFloor(ctx, { style = "holy", period = 1.2, glyphs = 12, stage = "loop" } = {}) {
	const c = CIRCLES[style];
	const ramp = c.ramp ?? ARC;
	const STAGE = { loop: 0, in: 1, out: 2 }[stage];
	const glsl = /* glsl */ `
		${KIT}
		const float R0 = 2.72;
		const float RG = 2.2;
		const float R1 = 1.72;
		const float SQ = ${f(flat(ctx))};
		// Six marks of 3 x 3 art pixels (bit row * 3 + column, row 0 at the top): a plus, a saltire, a fork, a
		// diamond, a bar and a hook.
		const int MARK[6] = int[6](186, 341, 149, 170, 146, 409);
		bool markBit(int g, int col, int row) {
			if (col < 0 || col > 2 || row < 0 || row > 2) return false;
			return ((MARK[g] >> (row * 3 + col)) & 1) == 1;
		}
		void draw() {
			float ph = uT / ${f(period)};
			// The draw-on (in) and the break-up (out).
			float trace = ${STAGE === 1 ? "ease3(uT / 0.15)" : "1.0"};
			float brk = ${STAGE === 2 ? "clamp(uT / 0.2, 0.0, 1.0)" : "0.0"};
			vec2 p = P / (1.0 + 0.08 * brk);
			float r = length(p);
			float a = atan(p.y, p.x);
			// 0 at the circle's near side (toward the camera), rising anticlockwise.
			float around = fract((a + PI * 0.5) / TAU);
			bool drawnOut = 1.0 - around <= trace || around == 0.0;
			bool drawnIn = around <= trace;
			bool pen = trace < 1.0 && abs(1.0 - around - trace) < 0.03;
			bool penIn = trace < 1.0 && abs(around - trace) < 0.03;
			bool broken = brk > 0.0 && vnoise(vec2(a * 3.2, 2.0 + 3.0 * step(r, 2.0))) < brk;
			// Radians behind the nearest of the two highlights on the outer ring, and on the inner ring (the
			// other way round).
			float behind = mod(0.6 + PI * ph - a, PI);
			float lit = behind < 0.95 ? 1.0 - behind / 0.95 : 0.0;
			float behindIn = mod(a + PI * ph - 1.2, PI);
			float litIn = behindIn < 0.8 ? 1.0 - behindIn / 0.8 : 0.0;
			float step_ = TAU / ${f(glyphs)};
#ifdef SOFT
			float breathe = 0.88 + 0.12 * cos(TAU * 2.0 * ph);
			float shown = trace * (1.0 - brk);
			// A pool of light, brightest in the middle, that fades out past the outer ring.
			add(uRamp[${c.glow}], 0.3 * shown * breathe * exp(-r * r / 4.4) * (1.0 - smoothstep(2.6, 3.15, r)));
			if (drawnOut && !broken) add(uRamp[${c.body}], (0.3 * gauss(r - R0, 0.2) + 0.32 * lit * gauss(r - R0, 0.3)) * (1.0 - brk));
			if (drawnIn && !broken) add(uRamp[${c.inner}], 0.16 * gauss(r - R1, 0.18) * (1.0 - brk));
			if (pen) add(uRamp[${c.hot}], 0.45 * gauss(r - R0, 0.3));
#else
			if (broken) return;
			float dp = (r - R0) / uSPP;
			if (abs(dp) < 2.0 && drawnOut) {
				if (pen) put(${c.hot});
				else if (dp > 1.0) put(${c.edge});
				else if (dp > -1.0) put(lit > 0.55 ? ${c.line} : ${c.body});
				else put(lit > 0.3 ? ${c.hot} : ${c.line});
				return;
			}
			// The glyphs: fine marks that stand upright on the screen round the band, clipped to it, so that they are
			// whole at the circle's sides and thin dashes at its front and back; each lights as a highlight passes.
			if (r > R1 + 0.16 && r < R0 - 0.26) {
				vec2 sp = vec2(p.x, p.y * SQ);
				for (int i = 0; i < ${glyphs}; i++) {
					float ga = float(i) * step_;
					vec2 cellG = floor((sp - RG * vec2(cos(ga), sin(ga) * SQ)) / uSPP + 1.5);
					if (!markBit(i - 6 * (i / 6), int(cellG.x), 2 - int(cellG.y))) continue;
					if (1.0 - fract((ga + PI * 0.5) / TAU) > trace + 0.001) continue;
					if (brk > 0.0 && hash11(float(i) + 3.0) < brk * 1.8) continue;
					float bg = mod(0.6 + PI * ph - ga, PI);
					float litG = bg < 0.95 ? 1.0 - bg / 0.95 : 0.0;
					put(litG > 0.35 ? ${c.hot} : litG > 0.1 ? ${c.line} : ${c.body});
					return;
				}
			}
			float di = abs(r - R1) / uSPP;
			if (di < 1.5 && drawnIn) {
				put(penIn ? ${c.hot} : litIn > 0.4 ? ${c.line} : di < 0.5 ? ${c.body} : ${c.inner});
				return;
			}
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "circle", glow: "glow", glsl, order: 1 })]);
}

// The light that rises round the cleric while it holds its sanctuary circle, an upright loop of `period` seconds
// (the origin is the cleric's middle; its feet 1.8 studs below): ten round gold motes drift up from the ground
// round it, swaying and twinkling, each going out before it reaches its head, and a faint column of gold light
// stands in the glow.
function sanctuaryMotes(ctx, { period = 1.2 } = {}) {
	const ramp = HOLY;
	const column = /* glsl */ `
		${KIT}
		void draw() {
#ifdef SOFT
			float ph = uT / ${f(period)};
			float h = clamp((P.y - ${f(GROUND)}) / 3.8, 0.0, 1.0);
			add(uRamp[4], (0.14 + 0.03 * cos(TAU * 2.0 * ph)) * gauss(P.x, 0.75) * smoothstep(0.0, 0.08, h) * (1.0 - h));
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "motes", glow: "glow", glsl: column, order: 1 }),
		motes(ctx, ramp, {
			layer: "motes",
			glowLayer: "glow",
			count: 10,
			seed: 14,
			period,
			spawn: /* glsl */ `
				o = vec2((fract(fi * 0.618 + 0.1) - 0.5) * 2.2, ${f(GROUND)} + 0.1 + 1.0 * r.y);
				v = vec2((r.z - 0.5) * 0.3, mix(2.6, 3.6, r.w));
				birth = fi / 10.0 * ${f(period)};
				life = mix(0.7, 0.95, s.y) * ${f(period)};
				big = s.z < 0.7 ? 1.0 : 0.0;
				sway = 0.06;
				gold = 1.0;
			`,
			gravity: [0, 0],
			drag: 0.9,
			goldCore: 6,
			goldBody: 4,
			glow: { colour: 4, alpha: 0.3, reach: 0.18 },
			order: 2,
		}),
	]);
}

// Prayer's light on each ally it heals, an upright book to play with prayer_ring_floor (the origin is the ally's
// middle; its feet 1.8 studs below; 0.2 s is the heal, the hit): gold light gathers up the ally from its feet, at
// the heal a soft column of gold light stands on it and tints it gold, three thin streaks of light rise up it
// past its head and a small star flashes over it, and round gold motes drift up and go out by 0.6 s. The column
// and the tint are the glow's (alpha at most 0.32), so the light never covers the ally with white.
function prayerLight(ctx) {
	const ramp = HOLY;
	const HIT = 0.2;
	const glsl = /* glsl */ `
		${KIT}
		const float GY = ${f(GROUND)};
		const float HIT = ${f(HIT)};
		void draw() {
			float k = uT - HIT;
			float h = clamp((P.y - GY) / 4.3, 0.0, 1.0);
#ifdef SOFT
			// Light that gathers up from the feet before the heal, then the column, strongest at the heal.
			float rise = smoothstep(0.0, HIT, uT);
			float col = k < 0.0 ? 0.18 * rise * (1.0 - smoothstep(rise * 0.6, rise * 0.6 + 0.2, h)) : 0.32 * (1.0 - smoothstep(0.05, 0.38, k));
			add(uRamp[4], col * gauss(P.x, 0.62) * smoothstep(0.0, 0.06, h) * (1.0 - h));
			// The tint on the ally's body at the heal.
			float tint = env4(uT, HIT - 0.04, HIT + 0.01, HIT + 0.05, HIT + 0.3);
			vec2 b = (P - vec2(0.0, 0.2)) / vec2(0.85, 1.7);
			add(uRamp[5], 0.32 * tint * exp(-dot(b, b) * 1.8));
#else
			// Three streaks of light rising up the ally from the heal, each 1 art pixel wide and 0.9 stud long.
			for (int i = 0; i < 3; i++) {
				float x = (float(i) - 1.0) * 0.42 + 0.06 * float(i == 1);
				float t0 = HIT - 0.02 + 0.03 * float(i == 1 ? 0 : i + 1);
				float hd = GY + 0.3 + 4.4 * ease3((uT - t0) / 0.3);
				float tl = max(hd - 0.9 * (1.0 - smoothstep(0.24, 0.34, uT - t0)), GY + 0.15);
				if (uT < t0 || hd - tl < 0.05) continue;
				if (abs(P.x - x) < 0.5 * uSPP && P.y < hd && P.y > tl) {
					float u = (hd - P.y) / (hd - tl);
					put(u < 0.2 ? 6 : u < 0.6 ? 5 : 4);
					return;
				}
			}
			// A small star over its head at the heal.
			float sk = (uT - HIT - 0.04) / 0.12;
			vec2 q = P - vec2(-0.1, 2.35);
			if (sk >= 0.0 && sk < 1.0) {
				float R = 0.42 * (sk < 0.3 ? 0.5 + sk / 0.6 : 1.0 - (sk - 0.3) / 0.7 * 0.8);
				if (star4(q, R, 0.42) <= 0.0) {
					put(length(q) < 0.35 * R ? 6 : 5);
					return;
				}
			}
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "light", glow: "glow", glsl, order: 1 }),
		motes(ctx, ramp, {
			layer: "light",
			glowLayer: "glow",
			count: 8,
			seed: 17,
			spawn: /* glsl */ `
				o = vec2((fract(fi * 0.618 + 0.4) - 0.5) * 1.8, ${f(GROUND)} + 0.2 + 1.8 * r.y);
				v = vec2((r.z - 0.5) * 0.4, mix(1.4, 2.2, r.w));
				birth = fi < 1.0 ? -0.05 : ${f(HIT - 0.12)} + 0.3 * s.x;
				life = mix(0.26, 0.36, s.y);
				big = s.z < 0.5 ? 1.0 : 0.0;
				sway = 0.06;
				gold = 1.0;
			`,
			gravity: [0, 0],
			drag: 0.6,
			goldCore: 6,
			goldBody: 4,
			glow: { colour: 4, alpha: 0.28, reach: 0.18 },
			order: 2,
		}),
	]);
}

// Prayer, a floor book under each ally it heals (drawn straight down; the origin is the middle, on the ground
// under the ally), one shot: from 0 s a gold ring 1.55 studs across traces itself on round the ally clockwise,
// a bright glint at its pen, and its band of eight rune dashes lights one by one as the pen passes; at 0.2 s
// (the heal) it flares and its glints run round it; then it opens out a little, breaks into arcs and is gone by
// 0.62 s. Its lines are 3 or 4 art pixels thick, for the battle camera's pitch, and no spokes cross its middle,
// so four of them side by side read as four rings. The glow is a pool of gold light that peaks at the heal.
// The cleric's other books reach this file's effects through this one's options (effects/index.js names
// prayerRingFloor): `circle` the casting circles (castCircleFloor, with its `stage`), `motes` the light that
// rises round the cleric in its circle (sanctuaryMotes), and `light` Prayer's upright light on each ally
// (prayerLight).
export function createPrayerRingFloor(ctx, { circle = null, motes: rise = false, light = false, ...options } = {}) {
	if (circle) return castCircleFloor(ctx, { style: circle, ...options });
	if (rise) return sanctuaryMotes(ctx, options);
	if (light) return prayerLight(ctx, options);
	const ramp = HOLY;
	const glsl = /* glsl */ `
		${KIT}
		const float HIT = 0.2;
		void draw() {
			float r = length(P);
			// Clockwise from the top: 0 at the top, rising as the pen goes round.
			float a = mod(PI * 0.5 - atan(P.y, P.x), TAU);
			float pen = TAU * ease3(uT / 0.17);
			bool drawn = a <= pen;
			float k = clamp((uT - HIT) / 0.42, 0.0, 1.0);
			float R = 1.55 + 0.3 * ease3(k);
			float flare = env4(uT, HIT - 0.03, HIT, HIT + 0.02, HIT + 0.09);
			bool broken = k > 0.3 && vnoise(vec2(a * 2.4, 2.0)) < (k - 0.3) / 0.7 * 1.05;
			if (uT > 0.62 || broken) return;
			// Two glints that run round the ring from the heal on.
			float ga = mod(a - (uT - HIT) * 9.0, PI);
			bool glint = uT > HIT && (ga < 0.16);
			float step_ = TAU / 8.0;
			float cell = a / step_ - floor(a / step_) - 0.5;
#ifdef SOFT
			float pool = env4(uT, 0.0, HIT, HIT + 0.05, 0.7);
			add(uRamp[4], 0.32 * pool * exp(-r * r / 1.6) * (1.0 - smoothstep(1.6, 2.1, r)) + 0.25 * flare * gauss(r - R, 0.4));
			if (drawn) add(uRamp[4], 0.3 * (1.0 - k) * gauss(r - R, 0.18));
#else
			if (!drawn) return;
			float dp = (r - R) / uSPP;
			float half_ = mix(2.0, 1.4, k) + flare;
			if (abs(dp) < half_) {
				// The pen's glint while it traces.
				if (uT < 0.17 && pen - a < 0.22) {
					put(6);
					return;
				}
				put(glint && abs(dp) < 1.0 ? 6 : dp > half_ - 1.0 ? 2 : dp < 1.0 - half_ ? 5 : (flare > 0.3 ? 5 : 4));
				return;
			}
			float dg = abs(r - 0.72 * R) / uSPP;
			if (dg < 1.5 && abs(cell) < 0.3 && k < 0.75) {
				put(flare > 0.3 ? 5 : dg < 0.5 ? 4 : 3);
				return;
			}
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "prayer", glow: "glow", glsl, order: 1 })]);
}

// GLSL for crescents: arcs of light on an ellipse, thickest in their middle and thin at both ends.
const CRESCENT = /* glsl */ `
	// How far p is (studs on the screen) from the ellipse of radii rr round c, where the crescent whose head is
	// at angle h trails span radians behind it, moving anticlockwise (dirn 1) or clockwise (-1); 1e3 off it. u:
	// 0 at its head, 1 at its tail; hw: its half-thickness there for a peak of thick art pixels.
	float crescent(vec2 p, vec2 c, vec2 rr, float h, float span, float dirn, float thick, out float u, out float hw) {
		vec2 q = p - c;
		float a = atan(q.y / rr.y, q.x / rr.x);
		u = mod(dirn * (h - a), TAU) / max(span, 1e-3);
		hw = 0.0;
		if (span <= 0.0 || u > 1.0) return 1e3;
		hw = uSPP * max(0.5 * thick * pow(sin(PI * clamp(u, 0.0, 1.0)), 0.6), 0.45);
		return ellipseDist(q, rr);
	}
`;

// Holy Light on a foe, after the reference's (the origin is the foe's middle; the ground 1.8 studs below). Two books
// on one clock: holy_pillar, whose cue starts it `slam` (0.3 s) before the hit, is the ring; holy_burst, cued at
// the hit, is the blow. Both are drawn in thin lines, so the foe shows through all of it but the burst's two
// frames, and nothing after those two frames is hotter than HOLY's cream (0.85 luma).
//
// The ring: two thin gold arcs sweep round the foe from its lower left and its upper right and close into a ring
// 5 studs across, with a gap at its upper left and at its lower right; it turns slowly, a glint riding each arc's
// head, while orange embers drift round it, a faint light falls on the foe from above and a pool of gold light
// gathers on the ground at its feet. At the hit the ring flashes, then opens out, thins and breaks into arcs by
// 0.62 s. Each arc is 3 art pixels thick at its middle and 1 at its ends: a cream line in pale gold, gold at its
// edges, amber at its tails; the glow lays an amber halo along it.
export function createHolyPillar(ctx, { slam = 0.3 } = {}) {
	const ramp = HOLY;
	const sq = flat(ctx);
	const glsl = /* glsl */ `
		${KIT}
		${CRESCENT}
		const float GY = ${f(GROUND)};
		const float HIT = ${f(slam)};
		const vec2 CEN = vec2(0.0, 0.25);
		const float SQ = ${f(sq)};
		// The ring now: radius, arc A's head (B's is half a turn on), each arc's span, its peak thickness in art
		// pixels, and how far it has broken (0 to 1).
		void ringNow(out float R, out float head, out float span, out float thick, out float brk) {
			float a = ease3(uT / 0.15);
			float k = clamp((uT - HIT) / 0.32, 0.0, 1.0);
			R = mix(3.05, 2.45, a) + 0.7 * ease3(k);
			head = -0.46 + 2.05 * a + 1.4 * uT;
			span = 0.4 + 2.05 * a;
			thick = uT < HIT ? mix(1.6, 3.0, a) : uT < HIT + 0.04 ? 4.0 : mix(3.0, 1.0, clamp((uT - HIT - 0.04) / 0.2, 0.0, 1.0));
			brk = smoothstep(0.3, 1.0, k);
		}
		void draw() {
			if (uT > HIT + 0.32) return;
			float R;
			float head;
			float span;
			float thick;
			float brk;
			ringNow(R, head, span, thick, brk);
			vec2 rr = vec2(R, R * 0.96);
			float uA;
			float hA;
			float uB;
			float hB;
			float dA = crescent(P, CEN, rr, head, span, 1.0, thick, uA, hA);
			float dB = crescent(P, CEN, rr, head + PI, span, 1.0, thick, uB, hB);
			bool onA = abs(dA) < hA;
			bool onB = abs(dB) < hB;
			float u = onA ? uA : uB;
			float d = onA ? abs(dA) : abs(dB);
			vec2 q = P - CEN;
			float ang = atan(q.y / rr.y, q.x / rr.x);
			bool broken = brk > 0.0 && vnoise(vec2(ang * 3.4, 4.0)) < brk;
			float flash = uT >= HIT && uT < HIT + 0.04 ? 1.0 : 0.0;
#ifdef SOFT
			// The amber halo along the arcs, stronger at the flash.
			float near_ = min(abs(dA) - hA, abs(dB) - hB);
			if (!broken) add(uRamp[2], (0.26 + 0.2 * flash) * (1.0 - brk) * gauss(max(near_, 0.0), 0.2) * (uA < 1.0 || uB < 1.0 ? 1.0 : 0.0));
			// Light from above on the foe, before the hit.
			float fall = env4(uT, 0.1, 0.24, HIT, HIT + 0.08);
			float h = clamp((P.y - GY) / 6.0, 0.0, 1.0);
			add(uRamp[4], 0.14 * fall * gauss(P.x, 0.55) * smoothstep(0.0, 0.05, h) * (1.0 - h));
			// The pool of gold light on the ground at its feet.
			float pool = env4(uT, 0.05, HIT, HIT + 0.06, HIT + 0.36);
			vec2 g = (P - vec2(0.0, GY)) / vec2(2.3, 2.3 * SQ);
			add(uRamp[3], 0.34 * pool * exp(-dot(g, g) * 1.6));
#else
			if ((onA || onB) && !broken) {
				// A glint at each arc's head while the ring holds.
				if (u < 0.05 && uT < HIT + 0.04) {
					put(6);
					return;
				}
				if (u > 0.86) {
					put(2);
					return;
				}
				float px = d / uSPP;
				put(px < 0.5 ? (flash > 0.0 || u < 0.3 ? 6 : 5) : px < 1.25 ? 4 : 3);
				return;
			}
			// A four-point sparkle on each head, twinkling, until the flash.
			if (uT > 0.08 && uT < HIT + 0.04) {
				for (int i = 0; i < 2; i++) {
					float hh = head + float(i) * PI;
					vec2 sp = CEN + rr * vec2(cos(hh), sin(hh));
					float tw = 0.5 + 0.5 * cos(uT * 40.0 + float(i) * 2.0);
					vec2 c = cellsFrom(sp);
					float n = tw > 0.5 ? 2.0 : 1.0;
					if (plusStamp(c, n) && !(c.x == 0.0 && c.y == 0.0)) {
						put(abs(c.x) + abs(c.y) <= 1.0 ? 5 : 3);
						return;
					}
				}
			}
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "pillar", glow: "glow", glsl, order: 2 }),
		// Embers that drift round the ring: short pills, a pale gold head on an orange tail, flickering out.
		embers(ctx, ramp, {
			layer: "pillar",
			glowLayer: "glow",
			count: 26,
			seed: 3,
			spawn: /* glsl */ `
				float a = (fi + 0.8 * r.x) / 26.0 * TAU;
				float rad = 2.45 * mix(0.78, 1.28, r.y);
				o = vec2(0.0, 0.25) + vec2(cos(a), sin(a) * 0.96) * rad;
				v = vec2(cos(a), sin(a)) * mix(0.2, 1.1, r.z) + vec2(0.0, mix(0.3, 1.3, s.x));
				birth = 0.36 * fract(fi * 0.618 + 0.4 * s.y) - 0.02;
				life = mix(0.18, 0.34, r.w);
			`,
			gravity: [0, 0.6],
			drag: 0.8,
			length: [3, 4],
			stretch: 2,
			width: 2,
			colours: [5, 2, 1],
			glow: { colour: 1, alpha: 0.3, reach: 0.16 },
			order: 3,
		}),
	]);
}

// The blow (holy_burst, at the foe's middle; 0 s is the hit). For two frames a white-gold burst stands on the foe:
// a round flash in HOLY's burst colour with eight thin rays, the long ones 3 studs out, and a shaft of light 5 art
// pixels wide that falls through it from above onto the ground. From the third frame there is only a gold point
// that shrinks away by 0.15 s, and the shaft thins to a line and goes. Streak sparks fly out of it, most of them
// away from the caster (toward the screen's left) and few down into the ground: thick pills 4 to 10 art pixels
// long and thin streaks up to 14, each a pale gold head on an amber body and an orange tail, cooling as they
// slow. Then a few gold motes drift up. The glow blooms for the two burst frames, then is a fading halo.
export function createHolyBurst(ctx) {
	const ramp = HOLY;
	const glsl = /* glsl */ `
		${KIT}
		const float GY = ${f(GROUND)};
		const float BURST = 0.05;
		void draw() {
			float k = uT;
			vec2 q = P - vec2(0.0, 0.1);
			float r = length(q * vec2(1.0, 1.05));
			float a = atan(q.y, q.x);
			bool hot = k < BURST;
			// The flash: a round star of twelve uneven points; then a four-point star that shrinks away.
			float R = mix(0.95, 1.25, clamp(k / BURST, 0.0, 1.0));
			float lobe = 12.0 * a / TAU;
			float spike = pow(abs(cos(PI * lobe)), 3.0) * mix(0.45, 1.0, hash11(floor(lobe + 0.5) + 2.0));
			float Ra = R * (0.72 + 0.34 * spike);
			float fade = 1.0 - smoothstep(BURST, 0.16, k);
			// Eight rays (four long on the diagonals and the axes alternately), thin, in the burst only.
			float i8 = floor(a / (TAU / 8.0) + 0.5);
			float ra = i8 * TAU / 8.0 + 0.2;
			vec2 dir = vec2(cos(ra), sin(ra));
			float along = dot(q, dir);
			float across = abs(dot(q, vec2(-dir.y, dir.x)));
			float reach = mod(i8, 2.0) == 0.0 ? 3.0 : 1.9;
			reach *= hot ? mix(0.75, 1.0, k / BURST) : 0.0;
			float rayW = uSPP * mix(1.6, 0.5, clamp(along / max(reach, 1e-3), 0.0, 1.0));
			bool ray = along > 0.0 && along < reach && across < rayW;
			// The shaft from above.
			float sw = hot ? 0.21 : k < 0.13 ? 0.06 : 0.0;
			float top = 4.3 - (hot ? 0.0 : 30.0 * (k - BURST));
			bool shaft = abs(P.x) < sw && P.y > GY && P.y < top && vnoise(vec2(P.x * 9.0, P.y * 2.0 - k * 20.0)) > smoothstep(top - 1.4, top, P.y) - 0.1;
#ifdef SOFT
			float bloom = hot ? 0.6 : 0.42 * (1.0 - smoothstep(BURST, 0.3, k));
			add(uRamp[5], bloom * gauss(r, hot ? 1.7 : 1.2));
			float sh = hot ? 0.42 : 0.3 * (1.0 - smoothstep(BURST, 0.16, k));
			float h = clamp((P.y - GY) / 6.2, 0.0, 1.0);
			add(uRamp[4], sh * gauss(P.x, 0.42) * smoothstep(0.0, 0.04, h) * (1.0 - smoothstep(0.85, 1.0, h)));
			// The light on the ground under it.
			vec2 g = (P - vec2(0.0, GY)) / vec2(2.0, 0.45);
			add(uRamp[3], 0.3 * (1.0 - smoothstep(0.0, 0.3, k)) * exp(-dot(g, g) * 1.5));
#else
			if (hot && r < Ra) {
				put(r < 0.6 * R ? 7 : r < 0.84 * Ra ? 6 : 5);
				return;
			}
			if (!hot && fade > 0.0 && star4(q, 1.5 * fade, 0.42) <= 0.0) {
				float rr = length(q) / (1.5 * fade);
				put(rr < 0.18 ? 6 : rr < 0.45 ? 5 : 4);
				return;
			}
			if (ray) {
				put(along < 0.55 * reach ? 7 : 6);
				return;
			}
			if (shaft) {
				put(hot ? (abs(P.x) < 0.14 ? 7 : 6) : 5);
				return;
			}
#endif
		}
	`;
	// A spark's direction and speed, away from the caster (faster toward the screen's left), few down.
	const fling = (count, speed, from) => /* glsl */ `
		float a = (fi + 0.85 * r.x) / ${f(count)} * TAU + 0.3 * (s.x - 0.5);
		vec2 d = vec2(cos(a), sin(a));
		float sp = mix(${f(speed[0])}, ${f(speed[1])}, r.y * r.y) * (1.0 - 0.12 * d.x) * (1.0 - 0.4 * max(-d.y, 0.0));
		o = vec2(0.0, 0.1) + d * mix(${f(from[0])}, ${f(from[1])}, s.y);
		v = d * sp;
		birth = 0.004 + 0.03 * r.z;
	`;
	return assemble(ramp, [
		embers(ctx, ramp, {
			layer: "burst",
			glowLayer: "glow",
			count: 14,
			seed: 8,
			spawn: `${fling(14, [7, 16], [0.4, 0.75])} life = mix(0.24, 0.38, r.w);`,
			gravity: [0, -3],
			drag: 4,
			length: [4, 9],
			stretch: 0.6,
			width: 2,
			colours: [6, 3, 1],
			glow: { colour: 2, alpha: 0.2, reach: 0.14 },
			order: 2,
		}),
		embers(ctx, ramp, {
			layer: "burst",
			glowLayer: "glow",
			count: 20,
			seed: 11,
			spawn: `${fling(20, [16, 27], [0.7, 1.1])} life = mix(0.12, 0.22, r.w);`,
			gravity: [0, -2],
			drag: 7,
			length: [10, 18],
			stretch: 0.9,
			width: 1,
			colours: [6, 4, 2],
			glow: { colour: 2, alpha: 0.16, reach: 0.12 },
			order: 2,
		}),
		piece(ctx, { ramp, layer: "burst", glow: "glow", glsl, order: 3 }),
		motes(ctx, ramp, {
			layer: "burst",
			glowLayer: "glow",
			count: 8,
			seed: 9,
			spawn: /* glsl */ `
				float a = r.x * TAU;
				o = vec2(cos(a), sin(a)) * mix(0.8, 2.2, r.y);
				v = vec2((r.z - 0.5) * 0.5, mix(1.0, 2.0, r.w));
				birth = 0.1 + 0.12 * s.x;
				life = mix(0.2, 0.3, s.y);
				big = s.z < 0.5 ? 1.0 : 0.0;
				sway = 0.05;
				gold = 1.0;
			`,
			gravity: [0, 0],
			drag: 0.5,
			goldCore: 5,
			goldBody: 3,
			glow: { colour: 4, alpha: 0.26, reach: 0.18 },
			order: 4,
		}),
	]);
}

// Blessing on an ally (the origin is its middle; its feet 1.8 studs below; 0.16 s is when the buff lands). Gold
// motes streak in to a point in front of it (toward the foes, to the screen's left) while a shield's outline
// traces itself on there from its top down both sides; at 0.16 s the shield locks with a flash of pale gold, a
// ring bursts out over the ground at the ally's feet, and the glow lays a dome of gold light round the ally and
// tints it gold. A band of light sweeps across the shield, a glint runs round its rim, and from 0.56 s it
// shatters into gold shards that tumble up and fade, with motes. The shield is 1.7 studs tall: a dark rim, a bright
// gold rim lit from up left, an amber bevel, a clear face (the glow fills it with translucent gold) and a gold
// cross. Layer "bless" holds what is in front of the ally; "back" holds the ground ring's far half and the motes
// behind it, for a book drawn behind the unit.
export function createBlessingAura(ctx, { at = [-0.9, 0.25] } = {}) {
	const ramp = HOLY;
	const sq = flat(ctx);
	const APPLY = 0.16;
	const S = 1.28;
	const shield = [
		[-0.55, 0.62],
		[0.55, 0.62],
		[0.55, 0.0],
		[0.34, -0.42],
		[0.0, -0.72],
		[-0.34, -0.42],
		[-0.55, 0.0],
	].map(([x, y]) => [x * S, y * S]);
	const shared = /* glsl */ `
		${KIT}
		const float GY = ${f(GROUND)};
		const float SQ = ${f(sq)};
		const float APPLY = ${f(APPLY)};
		// The ring over the ground at the ally's feet: its radius (x), half-thickness in art pixels (y) and age 0
		// to 1 (z, < 0 or >= 1 when it is not there).
		vec3 groundRing() {
			float k = (uT - APPLY) / 0.42;
			return vec3(mix(0.45, 1.55, ease3(k)), mix(1.5, 0.5, clamp(k, 0.0, 1.0)), k);
		}
		bool ringAt(vec2 g, bool nearSide, out int k) {
			vec3 gr = groundRing();
			k = -1;
			if (gr.z < 0.0 || gr.z >= 1.0 || (g.y < 0.0) != nearSide) return false;
			float d = ellipseDist(g, vec2(gr.x, gr.x * SQ));
			bool broken = gr.z > 0.55 && vnoise(vec2(atan(g.y / SQ, g.x) * 2.8, 4.0)) < (gr.z - 0.55) / 0.45;
			if (broken || abs(d) >= gr.y * uSPP) return false;
			k = gr.z < 0.25 ? 6 : gr.z < 0.6 ? 5 : 4;
			return true;
		}
	`;
	const glsl = /* glsl */ `
		${shared}
		const vec2 SH[7] = vec2[7](${shield.map(v2).join(", ")});
		float sdShield(vec2 p) {
			float d = dot(p - SH[0], p - SH[0]);
			float s = 1.0;
			for (int i = 0, j = 6; i < 7; j = i, i++) {
				vec2 e = SH[j] - SH[i];
				vec2 w = p - SH[i];
				vec2 b = w - e * clamp(dot(w, e) / dot(e, e), 0.0, 1.0);
				d = min(d, dot(b, b));
				bvec3 c = bvec3(p.y >= SH[i].y, p.y < SH[j].y, e.x * w.y > e.y * w.x);
				if (all(c) || all(not(c))) s *= -1.0;
			}
			return s * sqrt(d);
		}
		void draw() {
			// The shield: it traces on before the buff, pops a little as it locks, and is gone at the shatter.
			float trace = ease3((uT - 0.02) / 0.13);
			float pop = uT < APPLY ? 0.94 : 1.0 + 0.06 * (1.0 - smoothstep(APPLY, APPLY + 0.06, uT));
			bool whole = uT >= APPLY && uT < 0.56;
			vec2 q = (P - ${v2(at)}) / pop;
			float d = sdShield(q);
			// Clockwise from the top of the shield, both ways: the trace has reached a point when this is under it.
			float a = abs(atan(q.x, q.y + 0.1)) / PI;
			bool traced = uT >= APPLY || a <= trace;
			float flash = uT >= APPLY && uT < APPLY + 0.035 ? 1.0 : 0.0;
			// The band of light that sweeps across it, and the glint that runs round its rim.
			float sw = q.x + 0.55 * q.y - mix(-1.5, 1.5, (uT - APPLY - 0.02) / 0.18);
			bool shine = uT > APPLY && abs(sw) < 2.0 * uSPP;
			float ga = fract((atan(q.x, q.y + 0.1) / TAU) - (uT - APPLY) * 1.4);
			bool glint = uT > APPLY + 0.2 && ga < 0.06;
			bool lit = -0.6 * q.x + 0.8 * q.y > -0.15;
			bool cross = (abs(q.x) < uSPP && q.y > -0.62 && q.y < 0.56) || (abs(q.y - 0.3) < uSPP && abs(q.x) < 0.34);
			bool crossRim = (abs(q.x) < 2.0 * uSPP && q.y > -0.72 && q.y < 0.66) || (abs(q.y - 0.3) < 2.0 * uSPP && abs(q.x) < 0.44);
			// The ground ring's near half.
			int rk;
			bool ring = ringAt(P - vec2(0.0, GY), true, rk);
#ifdef SOFT
			float fill = uT < APPLY ? 0.0 : (flash > 0.0 ? 0.55 : 0.34) * (1.0 - smoothstep(0.5, 0.58, uT));
			if (d < 0.0) add(uRamp[4], fill);
			if (traced && uT < 0.58) add(uRamp[5], 0.3 * gauss(d, 0.1));
			// The dome of light round the ally: a shell with a brighter cap, strongest as the buff lands.
			float dome = env4(uT, APPLY - 0.03, APPLY + 0.02, 0.45, 0.72);
			vec2 e = (P - vec2(0.0, 0.15)) / vec2(1.3, 2.15);
			float er = length(e);
			add(uRamp[4], dome * (0.2 * gauss(er - 1.0, 0.12) + 0.14 * smoothstep(0.55, 1.0, e.y) * step(er, 1.05)));
			// The tint on the ally's body, and the pool of light at its feet.
			float tint = env4(uT, APPLY - 0.02, APPLY + 0.03, APPLY + 0.06, APPLY + 0.34);
			vec2 b = (P - vec2(0.0, 0.2)) / vec2(0.85, 1.7);
			add(uRamp[5], 0.42 * tint * exp(-dot(b, b) * 1.8));
			vec2 g = (P - vec2(0.0, GY)) / vec2(1.6, 1.6 * SQ);
			add(uRamp[4], 0.3 * env4(uT, APPLY - 0.04, APPLY + 0.04, 0.4, 0.62) * exp(-dot(g, g) * 2.0));
			if (ring) add(uRamp[5], 0.3);
#else
			if (ring) {
				put(rk);
				return;
			}
			if (uT < 0.56 && traced && trace > 0.0) {
				if (d >= 0.0 && d < uSPP) {
					put(0);
					return;
				}
				if (d < 0.0 && d >= -2.0 * uSPP) {
					// The pen's head while it traces.
					if (uT < APPLY && a > trace - 0.06) put(6);
					else put(shine || glint || flash > 0.0 ? 6 : lit ? 5 : 4);
					return;
				}
				if (uT >= APPLY && d < -2.0 * uSPP && d >= -3.0 * uSPP) {
					put(shine ? 5 : 3);
					return;
				}
				if (whole && d < 0.0) {
					if (cross) {
						put(flash > 0.0 || shine ? 6 : 5);
						return;
					}
					if (crossRim) {
						put(shine ? 5 : 2);
						return;
					}
					if (flash > 0.0) {
						put(5);
						return;
					}
					if (shine) {
						put(abs(sw) < uSPP ? 6 : 5);
						return;
					}
				}
			}
#endif
		}
	`;
	// The far half of the ground ring, behind the ally.
	const back = /* glsl */ `
		${shared}
		void draw() {
#ifndef SOFT
			int rk;
			if (ringAt(P - vec2(0.0, GY), false, rk)) put(rk == 6 ? 5 : rk);
#endif
		}
	`;
	// Gold motes that streak in to the shield's middle while it forms, faster as they near it.
	const gather = /* glsl */ `
		${KIT}
		void draw() {
			vec2 q = P - ${v2(at)};
#ifdef SOFT
			// The light gathering where the shield will stand.
			if (uT < ${f(APPLY)}) add(uRamp[4], (0.08 + 0.3 * uT / ${f(APPLY)}) * gauss(length(q), 0.55));
#else
			for (int i = 0; i < 10; i++) {
				vec4 h = hash41(float(i) * 5.3 + 1.0);
				float u = (uT - 0.012 * float(i) * h.x) / ${f(APPLY - 0.01)};
				if (u < 0.0 || u >= 1.0) continue;
				float ang = (float(i) + 0.5 * h.y) / 10.0 * TAU;
				vec2 out_ = vec2(cos(ang), sin(ang));
				float R0 = mix(0.9, 1.15, h.z);
				float r = R0 * (1.0 - u * u) + 0.15;
				float len = 0.06 + 0.55 * u * R0 * 0.5;
				float along = dot(q, out_);
				float across = abs(dot(q, vec2(-out_.y, out_.x)));
				if (across < 0.5 * uSPP && along > r && along < r + len) {
					put(along - r < 0.12 ? 6 : u > 0.5 ? 4 : 3);
					return;
				}
			}
#endif
		}
	`;
	// The shards it shatters into: small triangles of gold that tumble (their face flickers lit and shaded as
	// they turn) up and away from the shield, and shrink away.
	const shards = /* glsl */ `
		${KIT}
		void draw() {
			for (int i = 0; i < 11; i++) {
				vec4 h = hash41(float(i) * 3.7 + 2.0);
				vec4 h2 = hash41(float(i) * 1.3 + 9.0);
				float birth = 0.56 + 0.03 * h.x;
				float age = uT - birth;
				float life = mix(0.18, 0.28, h.y);
				if (age < 0.0 || age >= life) continue;
				float u = age / life;
				float ang = (float(i) + 0.6 * h.z) / 11.0 * TAU;
				vec2 o = ${v2(at)} + vec2(cos(ang) * 0.55, sin(ang) * 0.72) * ${f(S)} * mix(0.5, 1.0, h.w);
				vec2 v = vec2(cos(ang) * mix(1.2, 2.2, h2.x), sin(ang) * 1.2 + mix(1.4, 2.6, h2.y));
				vec2 vel;
				vec2 pos = travel(o, v, vec2(0.0, 1.2), 2.0, age, vel);
				float spin = (h2.z - 0.5) * 22.0 * age + h2.w * TAU;
				float sz = mix(0.2, 0.3, h.w) * (1.0 - 0.6 * u * u);
				vec2 c = rot(-spin) * (P - snap(pos));
				float d = sdTri(c, vec2(0.0, sz), vec2(-0.7 * sz, -0.6 * sz), vec2(0.8 * sz, -0.4 * sz));
#ifdef SOFT
				add(uRamp[4], 0.3 * (1.0 - u) * gauss(length(P - pos), 0.22));
#else
				if (d < 0.0) {
					put(cos(spin * 1.7) > 0.0 ? (u < 0.4 ? 6 : 5) : (u < 0.6 ? 4 : 3));
					return;
				}
#endif
			}
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "back", glsl: back, order: 1 }),
		// Motes that well up behind the ally from the start.
		motes(ctx, ramp, {
			layer: "back",
			count: 8,
			seed: 3,
			spawn: /* glsl */ `
				o = vec2((fi / 7.0 - 0.5) * 1.9 + 0.1 * r.x, -1.5 + 2.2 * r.y);
				v = vec2((r.z - 0.5) * 0.4, mix(0.9, 1.6, r.w));
				birth = fi < 1.0 ? -0.05 : 0.38 * s.x;
				life = mix(0.24, 0.32, s.y);
				big = s.z < 0.5 ? 1.0 : 0.0;
				sway = 0.05;
				gold = 1.0;
			`,
			gravity: [0, 0],
			drag: 0.5,
			goldCore: 5,
			goldBody: 3,
			order: 2,
		}),
		piece(ctx, { ramp, layer: "bless", glow: "glow", glsl, order: 2 }),
		piece(ctx, { ramp, layer: "bless", glow: "glow", glsl: gather, order: 3 }),
		piece(ctx, { ramp, layer: "bless", glow: "glow", glsl: shards, order: 4 }),
		motes(ctx, ramp, {
			layer: "bless",
			glowLayer: "glow",
			count: 14,
			seed: 8,
			spawn: /* glsl */ `
				if (fi < 6.0) {
					// Motes round the ally as the buff lands.
					o = vec2((r.x - 0.5) * 2.2, -1.5 + 2.6 * r.y);
					birth = ${f(APPLY)} + 0.25 * s.x;
				} else {
					// Motes off the shards.
					o = ${v2(at)} + vec2((r.x - 0.5) * 1.2, (r.y - 0.5) * 1.4);
					birth = 0.57 + 0.12 * s.x;
				}
				v = vec2((r.z - 0.5) * 0.5, mix(0.9, 1.8, r.w));
				life = mix(0.22, 0.34, s.y);
				big = s.z < 0.5 ? 1.0 : 0.0;
				sway = 0.06;
				gold = 1.0;
			`,
			gravity: [0, 0],
			drag: 0.5,
			goldCore: 6,
			goldBody: 4,
			glow: { colour: 4, alpha: 0.28, reach: 0.18 },
			order: 5,
		}),
	]);
}

// Revival: white feathers with pale blue-grey shade, and gold light. Rim (the feathers' shade side), quill,
// shade, white vane, amber, gold, pale gold (0.85 luma at most, as HOLY), and cream (the revival's first two
// frames only).
const REVIVE = [
	[66, 60, 96],
	[128, 138, 178],
	[184, 194, 220],
	[216, 216, 212],
	[234, 150, 52],
	[246, 196, 96],
	[250, 212, 150],
	[255, 240, 206],
];

// Revival on a fallen ally (the origin is its middle; the ground 1.8 studs below; 0.3 s is the revival, the
// hit). Seven white feathers drift down round it, swaying and rocking, and the lowest come to lie flat on the
// ground by it; light gathers on the ground. At 0.3 s a column of gold-white light bursts up out of the ground
// through the ally (a cream core, pale gold, gold with light streaming up it, an amber edge, its top melting
// away), with a flare and a ring that runs out over the ground; the glow flashes white-gold on the ally's body.
// The updraft lifts every feather into a spiral that climbs round the ally, and each one dissolves into motes as
// it goes; the column thins and burns away by 0.7 s. A feather is 1.1 studs long and five art pixels wide at its
// widest: a white vane on its lit side, a pale blue-grey vane on its shade side with a dark rim there only, and a
// darker quill.
export function createReviveFeathers(ctx) {
	const ramp = REVIVE;
	const sq = flat(ctx);
	const HIT = 0.3;
	const glsl = /* glsl */ `
		${KIT}
		const float GY = ${f(GROUND)};
		const float SQ = ${f(sq)};
		const float HIT = ${f(HIT)};
		// Feather i now: its middle (on whole art pixels, xy), its tilt (z) and its scale (w, 0 when it is not
		// there).
		vec4 featherAt(int i) {
			vec4 h = hash41(float(i) * 2.9 + 4.0);
			vec4 h2 = hash41(float(i) * 1.7 + 8.0);
			float fi = float(i);
			// It falls from y0 at 2.8 studs a second, swaying, from its birth; the lowest land before the revival.
			float birth = -0.02 + 0.05 * h.x;
			float y0 = mix(-0.4, 2.9, fract(fi * 0.618 + 0.13 * h.y));
			float x0 = (fract(fi * 0.382 + 0.2) - 0.5) * 2.5 + 0.2 * (h.z - 0.5);
			float lift = HIT + 0.02 + 0.025 * fi * h.w;
			float tf = min(uT, lift) - birth;
			if (uT < birth) return vec4(0.0);
			float rest = GY + 0.12;
			float y = max(y0 - 2.8 * tf, rest);
			float sway = 0.32 * sin(TAU * 1.3 * tf + h.w * 6.0);
			float x = x0 + sway;
			float tilt = 0.45 * cos(TAU * 1.3 * tf + h.w * 6.0);
			// Lying flat once it lands.
			if (y0 - 2.8 * tf <= rest) {
				float landed = (y0 - rest) / 2.8;
				x = x0 + 0.32 * sin(TAU * 1.3 * landed + h.w * 6.0);
				tilt = 0.0;
			}
			float scale = smoothstep(birth, birth + 0.06, uT);
			if (uT > lift) {
				// The updraft: a spiral that climbs round the ally, faster and faster.
				float s = uT - lift;
				float R = 0.75 + 0.25 * h.y;
				float th0 = asin(clamp(x / R, -1.0, 1.0));
				float th = th0 + 8.5 * s + 4.0 * s * s;
				x = mix(x, R * sin(th), smoothstep(0.0, 0.12, s));
				y = y + 2.6 * s + 5.0 * s * s;
				tilt = 0.9 * cos(th) + 0.6;
				scale *= 1.0 - smoothstep(0.22 + 0.1 * h.z, 0.42 + 0.1 * h.z, s);
			}
			return vec4(gCorner + (floor((vec2(x, y) - gCorner) / uSPP) + 0.5) * uSPP, tilt, scale);
		}
		// What part of a feather p is on: 4 its white vane, 3 its shade vane, 2 its quill, 1 its rim (shade side
		// only), 0 off it; a feather that dissolves loses pixels to noise.
		int feather(vec2 p) {
			for (int i = 0; i < 6; i++) {
				vec4 fe = featherAt(i);
				if (fe.w < 0.05) continue;
				vec2 q = rot(-fe.z) * (p - fe.xy);
				float u = q.x / 0.55;
				if (abs(u) > 1.12) continue;
				// Its quill bends a little; the vane is widest a third of the way from its base (+x) and pointed at
				// its tip (-x).
				float spine = 0.05 * u * u - 0.03;
				float v = q.y - spine;
				float w = 0.25 * fe.w * pow(max(1.0 - abs(u + 0.1) * abs(u + 0.1), 0.0), 0.6) * (u < -0.1 ? 1.0 : 1.0 - 0.25 * (u + 0.1));
				if (fe.w < 0.98 && vnoise(p * 14.0 + float(i) * 3.0) > fe.w * 1.3) continue;
				if (abs(v) < 0.5 * uSPP && u > -0.95) return 2;
				if (u > 0.92 && abs(v) < 0.5 * uSPP) return 2;
				if (v > 0.0 && v < w) return 4;
				if (v < 0.0 && v > -w + uSPP) return 4;
				if (v < 0.0 && v > -w) return 3;
				if (v < 0.0 && v > -w - uSPP && abs(u) < 1.0) return 1;
			}
			return 0;
		}
		// The column's half-width at height y now (0 where it is not).
		float column(float y) {
			float k = uT - HIT;
			if (k < -0.02 || y < GY) return 0.0;
			float top = GY + 5.7 * ease3((k + 0.02) / 0.08);
			if (y > top) return 0.0;
			float taper = mix(0.48, 0.24, clamp((y - GY) / 5.6, 0.0, 1.0));
			float pulse = k < 0.04 ? 1.2 : 1.0 - 0.15 * sin(PI * clamp((k - 0.04) / 0.18, 0.0, 1.0));
			// Its head is pointed while it rises.
			float head = sqrt(clamp((top - y) / 0.7, 0.0, 1.0));
			return taper * pulse * head * (1.0 - 0.5 * smoothstep(0.2, 0.4, k));
		}
		void draw() {
			float k = uT - HIT;
			float w = column(P.y);
			float x = w > 0.0 ? abs(P.x) / w : 9.0;
			float melt = smoothstep(GY + 3.2, GY + 5.5, P.y) + (k > 0.0 ? smoothstep(0.2, 0.42, k) * (1.15 - 0.35 * clamp((P.y - GY) / 5.6, 0.0, 1.0)) : 0.0);
			bool gone = vnoise(vec2(P.x * 7.0, P.y * 1.6 - uT * 12.0)) < melt - 0.05;
			// The ring over the ground at the revival.
			float rk = k / 0.45;
			vec2 gq = P - vec2(0.0, GY);
			float rd = rk >= 0.0 && rk < 1.0 ? ellipseDist(gq, vec2(mix(0.5, 1.85, ease3(rk)), mix(0.5, 1.85, ease3(rk)) * SQ)) : 1e3;
			bool rBroken = rk > 0.55 && vnoise(vec2(atan(gq.y / SQ, gq.x) * 2.6, 6.0)) < (rk - 0.55) / 0.45;
			int fk = feather(P);
#ifdef SOFT
			// The light that gathers on the ground before the revival and lies there after it.
			vec2 g = gq / vec2(1.7, 1.7 * SQ);
			add(uRamp[5], 0.36 * env4(uT, 0.0, HIT, HIT + 0.12, HIT + 0.5) * exp(-dot(g, g) * 2.0));
			// The column's halo, never a slab, fading up its height.
			if (w > 0.0) add(uRamp[6], 0.42 * (1.0 - smoothstep(0.2, 0.42, k)) * exp(-x * x / 2.4) * (1.0 - smoothstep(GY + 3.0, GY + 6.0, P.y)));
			// The flash on the ally's body: white-gold for two frames, then fading.
			float flash = k < 0.0 ? 0.0 : k < 0.07 ? 1.0 : 1.0 - smoothstep(0.07, 0.35, k);
			vec2 b = (P - vec2(0.0, 0.1)) / vec2(0.85, 1.7);
			add(uRamp[7], 0.58 * flash * exp(-dot(b, b) * 1.8));
			// A faint warmth stays on the revived ally.
			add(uRamp[6], 0.09 * smoothstep(HIT, HIT + 0.1, uT) * exp(-dot(b, b) * 1.8));
			if (rk >= 0.0 && rk < 1.0 && !rBroken) add(uRamp[6], 0.3 * (1.0 - rk) * gauss(rd, 0.14));
			if (fk > 0) add(uRamp[6], 0.22);
#else
			if (fk > 0) {
				put(fk == 4 ? 3 : fk == 3 ? 2 : fk == 2 ? 1 : 0);
				return;
			}
			if (w > 0.0 && !gone) {
				float streak = fract(P.y * 0.9 - uT * 8.0 + hash11(floor(P.x / 0.14) + 5.0));
				float cool = smoothstep(0.16, 0.32, k);
				if (x < 0.3) {
					put(k < 0.045 ? 7 : 6);
					return;
				}
				if (x < 0.62) {
					put(cool > 0.7 ? 5 : 6);
					return;
				}
				if (x < 0.88) {
					put(streak < 0.2 && cool < 0.6 ? 6 : 5);
					return;
				}
				if (x < 1.0) {
					put(4);
					return;
				}
			}
			// The flare where the column bursts out of the ground.
			if (k >= 0.0 && k < 0.08) {
				vec2 e = gq / vec2(1.1, 1.1 * SQ * 1.7);
				float r = length(e);
				if (r < 1.0) {
					put(r < 0.5 && k < 0.045 ? 7 : r < 0.8 ? 6 : 5);
					return;
				}
			}
			if (!rBroken && abs(rd) < mix(1.4, 0.5, rk) * uSPP) {
				put(rk < 0.08 ? 7 : rk < 0.5 ? 6 : 5);
				return;
			}
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "revive", glow: "glow", glsl, order: 2 }),
		// Motes: a few drift down with the feathers, then many rise from the ground and off the dissolving feathers.
		motes(ctx, ramp, {
			layer: "revive",
			glowLayer: "glow",
			count: 22,
			seed: 5,
			spawn: /* glsl */ `
				if (fi < 4.0) {
					o = vec2((r.x - 0.5) * 2.0, 1.2 + 1.6 * r.y);
					v = vec2((r.z - 0.5) * 0.4, -1.6);
					birth = -0.05 + 0.12 * s.x;
					life = 0.3;
				} else if (fi < 12.0) {
					o = vec2((r.x - 0.5) * 1.4, ${f(GROUND)} + 0.15 + 0.4 * r.y);
					v = vec2((r.z - 0.5) * 0.6, mix(2.2, 3.6, r.w));
					birth = ${f(HIT)} + 0.2 * s.x;
					life = mix(0.3, 0.45, s.y);
				} else {
					float th = r.x * TAU;
					o = vec2(0.85 * sin(th), -1.0 + 3.2 * r.y);
					v = vec2((r.z - 0.5) * 0.8, mix(1.2, 2.2, r.w));
					birth = fi > 20.5 ? 0.83 : ${f(HIT + 0.22)} + 0.5 * s.x;
					life = mix(0.25, 0.36, s.y);
				}
				big = s.z < 0.5 ? 1.0 : 0.0;
				sway = 0.07;
				gold = s.w < 0.6 ? 1.0 : 0.0;
			`,
			gravity: [0, 0],
			drag: 0.6,
			core: 3,
			body: 2,
			goldCore: 6,
			goldBody: 5,
			glow: { colour: 6, alpha: 0.3, reach: 0.18 },
			order: 3,
		}),
	]);
}
