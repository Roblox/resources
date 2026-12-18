import { glint, ring } from "../bits.js";
import { RAD, assemble, f, particles, piece, softPiece, squash } from "../flat.js";
import { HEX, RALLY } from "../ramps.js";
import { cameraAxes } from "../view.js";
import { SPELLS } from "./mage.js";

// Healing, items, buffs, the level-up, the war cry, the victory sparkles and the goblin mage's old casting
// circle (mageCharge, which also reaches the party mage's spells in effects/mage.js).
//
// The battle plays the first six at the unit's middle, BattleActors.anchor, 1.8 studs over its feet
// (BattleFeedback's heal and buff, the potion's and the war cry's cues on the actor without `feet`, and
// BattleClient's level-up and victory). Each is drawn with the ground under the unit at y 0, then lowered 1.8
// studs (atMiddle), so its origin is that middle and its rings lie at the feet. Their rings on the ground are
// squashed by the battle camera's pitch. Their light holds its hue: a body or a ring is at most a pale colour
// (under 0.9 luma), and cream only marks a spark's core or a frame or two of a flash.

// The unit's middle above its feet, where the battle plays these books.
const MIDDLE = 1.8;
const battleSquash = (ctx) => Math.sin(ctx.view.battle.pitch * RAD);
// Lowers an effect drawn from the ground so that its origin is the unit's middle.
function atMiddle(ctx, effect) {
	effect.root.position.copy(cameraAxes(ctx.view).up.multiplyScalar(-MIDDLE));
	return effect;
}

// This file's ramps stop at about 0.86 luma (Rec. 709 on sRGB), as the reference's battle highlights do once the game's
// exposure lifts them: their creams are pale, never white.

// Healing's leaves: 0 rim, 1 deep green, 2 green, 3 leaf, 4 pale leaf, 5 cream (sparks only).
const LEAF = [
	[16, 54, 40],
	[36, 116, 64],
	[80, 176, 84],
	[146, 220, 112],
	[196, 232, 150],
	[228, 222, 178],
];
// A potion's bubbles: 0 rim, 1 deep teal, 2 teal, 3 aqua, 4 pale aqua, 5 white (a highlight only).
const BUBBLE = [
	[18, 48, 82],
	[34, 102, 156],
	[66, 166, 206],
	[140, 218, 236],
	[184, 228, 240],
	[204, 228, 234],
];
// A buff's chevrons: gold for attack, sky for resistance. 0 rim, 1 deep, 2 body, 3 light, 4 pale, 5 cream.
const BUFF = {
	att: [
		[72, 34, 12],
		[152, 82, 22],
		[216, 140, 34],
		[250, 192, 66],
		[252, 220, 128],
		[252, 222, 160],
	],
	res: [
		[16, 30, 82],
		[36, 78, 172],
		[70, 134, 228],
		[130, 188, 250],
		[198, 228, 255],
		[208, 226, 250],
	],
};
// The level-up's and the victory's gold: 0 rim, 1 deep, 2 gold, 3 light gold, 4 pale gold, 5 cream.
const LUX = BUFF.att;

// Rising sparkles: `count` stamps that start in a box round `at` (half-size `spread`) and rise `rise`
// studs a second, twinkling, each born within `births` seconds of `start`.
function rising(ctx, ramp, { layer, glowLayer = null, at = [0, 0.4], spread = [0.6, 0.3], count = 12, seed = 1, start = 0, births = 0.3, life = [0.25, 0.45], rise = [1.5, 3], size = [1, 2], shape = "plus", colours, twinkle = 30, sway = 0.4, period = 0, order = 3, glow }) {
	return particles(ctx, {
		ramp,
		layer,
		glowLayer,
		count,
		seed,
		period,
		spawn: /* glsl */ `
			o = vec2(${f(at[0])} + (r.x * 2.0 - 1.0) * ${f(spread[0])}, ${f(at[1])} + (r.y * 2.0 - 1.0) * ${f(spread[1])});
			v = vec2((s.w - 0.5) * ${f(sway * 2)}, mix(${f(rise[0])}, ${f(rise[1])}, r.z));
			birth = ${f(start)} + ${f(births)} * ${period > 0 ? "fi / " + f(count) : "r.w"};
			life = mix(${f(life[0])}, ${f(life[1])}, s.x);
			size = ${f(size[0])} + floor(s.y * ${f(size[1] - size[0] + 0.99)});
		`,
		drag: 0.5,
		shape,
		twinkle,
		colours,
		heat: [1, 0],
		order,
		glow: glow ?? { colour: colours[colours.length - 1], alpha: 0.4, reach: 2 },
	});
}

// Healing, as the reference's healing light: a cream glint on the chest as the heal lands, a ring of green light
// that runs out over the ground, green light pooled on the ground and washed over the body (it tints the
// sprite), eight leaves (6 art pixels long, a dark rim, a pale midrib) that spring up round the body in a
// spiral, darker as they pass behind it, and slow and shrink away near the head, and sparkles that rise.
// Everything is gone by 0.95 s.
export function createHeal(ctx) {
	const ramp = LEAF;
	const S = battleSquash(ctx);
	const leaves = /* glsl */ `
		const int N = 8;
		// Leaf i now: its middle (xy, on whole art pixels), turn (z) and age (w, -1 when it is not there);
		// front: whether it passes in front of the body.
		vec4 leafAt(int i, out bool front) {
			float fi = float(i);
			vec4 r = hash41(fi * 3.7 + 1.3);
			float birth = 0.04 * fi + 0.03 * r.x;
			float life = mix(0.58, 0.68, r.y);
			float k = (uT - birth) / life;
			front = true;
			if (k < 0.0 || k >= 1.0) return vec4(0.0, 0.0, 0.0, -1.0);
			float a = r.z * TAU + k * 4.4;
			front = cos(a) > -0.2;
			vec2 c = vec2(sin(a) * mix(0.62, 0.85, r.w), 0.2 + ease3(k * 1.1) * mix(2.5, 3.1, r.x));
			c = gCorner + (floor((c - gCorner) / uSPP) + 0.5) * uSPP;
			return vec4(c, 0.6 * a + 0.5 * sin(k * 9.0 + r.w * 6.0), k);
		}
		// <= 0 inside a leaf: a lens 0.6 studs long and 0.3 across, pointed at both ends. side: across it.
		float leaf(vec2 p, out float side, out float age, out bool front) {
			float best = 1e3;
			side = 0.0;
			age = 1.0;
			front = true;
			for (int i = 0; i < N; i++) {
				bool fr;
				vec4 l = leafAt(i, fr);
				if (l.w < 0.0) continue;
				float grow = smoothstep(0.0, 0.1, l.w) * (1.0 - smoothstep(0.72, 1.0, l.w));
				float g = max(grow, 0.05);
				vec2 q = rot(-l.z) * (p - l.xy) / g;
				float u = q.x / 0.3;
				float d = max(abs(q.y) - 0.15 * (1.0 - u * u), abs(q.x) - 0.3) * g;
				if (d < best) {
					best = d;
					side = q.y;
					age = l.w;
					front = fr;
				}
			}
			return best;
		}
		void draw() {
			float side;
			float age;
			bool front;
			float d = leaf(P, side, age, front);
#ifdef SOFT
			add(uRamp[3], 0.28 * (1.0 - age) * pow(max(1.0 - max(d, 0.0) / 0.3, 0.0), 2.0));
#else
			float s2;
			float a2;
			bool f2;
			if (d > 0.0) {
				if (leaf(P + vec2(uSPP, 0.0), s2, a2, f2) <= 0.0 || leaf(P - vec2(uSPP, 0.0), s2, a2, f2) <= 0.0 || leaf(P + vec2(0.0, uSPP), s2, a2, f2) <= 0.0 || leaf(P - vec2(0.0, uSPP), s2, a2, f2) <= 0.0) put(0);
				return;
			}
			put(front ? (side > 0.05 ? 3 : side > -0.05 ? 4 : 2) : (side > 0.0 ? 2 : 1));
#endif
		}
	`;
	// The light on the ground and over the body (soft only).
	const light = /* glsl */ `
		void draw() {
			float pool = smoothstep(0.0, 0.06, uT) * (1.0 - smoothstep(0.3, 1.05, uT));
			vec2 g = vec2(P.x / 1.5, P.y / ${f(1.5 * S)});
			add(uRamp[2], 0.45 * pool * exp(-dot(g, g) * 2.0));
			float wash = smoothstep(0.0, 0.05, uT) * (1.0 - smoothstep(0.1, 0.5, uT));
			vec2 b = (P - vec2(0.0, 1.6)) / vec2(0.8, 1.5);
			add(uRamp[3], 0.3 * wash * exp(-dot(b, b) * 1.5));
		}
	`;
	return atMiddle(
		ctx,
		assemble(ramp, [
			softPiece(ctx, { ramp, layer: "glow", glsl: light, order: 0 }),
			ring(ctx, ramp, { layer: "heal", glowLayer: "glow", at: [0, 0], start: 0.02, life: 0.5, from: 0.35, to: 1.3, width: 0.22, widthEnd: 0.06, squash: S, rim: 1, rimOut: true, bands: [4, 3, 2, 2], breakup: 0.45, seed: 2, order: 1, glow: { colour: 3, alpha: 0.4, reach: 0.4 } }),
			piece(ctx, { ramp, layer: "heal", glow: "glow", glsl: leaves, order: 2 }),
			rising(ctx, ramp, { layer: "heal", glowLayer: "glow", at: [0, 1.3], spread: [0.85, 1.0], count: 16, seed: 4, start: 0.04, births: 0.42, life: [0.26, 0.42], rise: [1.0, 2.2], colours: [2, 3, 4], glow: { colour: 3, alpha: 0.35, reach: 2 } }),
			glint(ctx, ramp, { layer: "heal", glowLayer: "glow", at: [0.1, 1.95], start: 0, grow: 0.03, hold: 0.03, fade: 0.1, reach: 0.5, pinch: 0.45, rim: 1, bands: [5, 4, 3], order: 4, glow: { colour: 4, alpha: 0.5, reach: 0.4 } }),
		]),
	);
}

// A potion drunk: three drops splash up from the hand (a gulp), then bubbles rise round the body, wobbling,
// and pop into four drops; an aqua light washes over the body. Gone by 0.8 s.
export function createPotionPop(ctx) {
	const ramp = BUBBLE;
	const glsl = /* glsl */ `
		const int N = 11;
		// Bubble i now: its middle (xy, on whole art pixels), radius in art pixels (z), age (w, -1 when gone).
		vec4 bubbleAt(int i) {
			float fi = float(i);
			vec4 r = hash41(fi * 4.9 + 2.0);
			float birth = 0.12 + 0.032 * fi + 0.03 * r.x;
			float life = mix(0.3, 0.42, r.y);
			float k = (uT - birth) / life;
			if (k < 0.0 || k >= 1.0) return vec4(0.0, 0.0, 0.0, -1.0);
			vec2 c = vec2((r.z - 0.5) * 1.1 + 0.1 * sin(k * 9.0 + r.w * 6.0), 1.0 + (r.w - 0.5) * 0.9 + k * mix(1.0, 1.7, r.x));
			c = gCorner + (floor((c - gCorner) / uSPP) + 0.5) * uSPP;
			return vec4(c, 1.0 + floor(r.y * 3.99), k);
		}
		void draw() {
#ifdef SOFT
			float wash = smoothstep(0.08, 0.16, uT) * (1.0 - smoothstep(0.3, 0.7, uT));
			vec2 b = (P - vec2(0.0, 1.6)) / vec2(0.8, 1.0);
			add(uRamp[3], 0.22 * wash * exp(-dot(b, b) * 1.6));
#endif
			for (int i = 0; i < N; i++) {
				vec4 b = bubbleAt(i);
				if (b.w < 0.0) continue;
				vec2 c = cellsFrom(b.xy);
#ifdef SOFT
				float d = length(P - b.xy) / uSPP;
				add(uRamp[3], 0.28 * pow(max(1.0 - d / (b.z + 2.0), 0.0), 2.0));
#else
				// The last sixth of its life it has popped: four drops flung out from where it was.
				if (b.w > 0.84) {
					float n = b.z + 1.0 + floor((b.w - 0.84) * 12.0);
					vec2 a = abs(c);
					if ((a.x == n && a.y == 0.0) || (a.y == n && a.x == 0.0)) put(3);
					continue;
				}
				float r2 = dot(c, c);
				float n2 = b.z * b.z + b.z * 0.8;
				float m2 = (b.z - 1.0) * (b.z - 1.0) + (b.z - 1.0) * 0.8;
				if (r2 <= n2 && (b.z < 1.5 || r2 > m2)) put(b.z < 1.5 ? 3 : 2);
				// A highlight up left inside the bigger bubbles.
				if (b.z >= 2.0 && c == vec2(-1.0, 1.0)) put(b.z >= 3.0 ? 5 : 4);
#endif
			}
		}
	`;
	return atMiddle(
		ctx,
		assemble(ramp, [
			piece(ctx, { ramp, layer: "bubbles", glow: "glow", glsl, order: 2 }),
			// The gulp: three drops arc up from the hand and fall back.
			particles(ctx, {
				ramp,
				layer: "bubbles",
				glowLayer: "glow",
				count: 3,
				seed: 12,
				spawn: /* glsl */ `
					o = vec2(-0.35, 1.35);
					float a = mix(1.2, 2.2, (fi + 0.5 * r.x) / 3.0);
					v = vec2(cos(a), sin(a)) * mix(2.6, 3.4, r.y);
					birth = 0.02 * fi;
					life = mix(0.26, 0.32, r.z);
					size = 1.0;
				`,
				gravity: [0, -14],
				shape: "dot",
				outline: 1,
				colours: [3, 4],
				heat: [1, 0.3],
				order: 3,
				glow: { colour: 3, alpha: 0.3, reach: 1.5 },
			}),
		]),
	);
}

// A buff, as a stat goes up: three chevrons 0.9 studs wide (a 2-pixel stroke, pale over light, in a dark rim)
// rise round the body one after another with an ease-out and shrink away, while motes streak up. `stat` "att"
// draws them gold, "res" (Mana Ward) sky blue. Gone by 0.6 s.
export function createBuffUp(ctx, { stat = "att" } = {}) {
	const ramp = BUFF[stat];
	const glsl = /* glsl */ `
		// <= 0 inside a chevron: each a "^" 0.9 studs wide with a 0.2-stud stroke, rising and shrinking away.
		// half: whether p is in its upper half (its lit side); age: its life, 0 to 1.
		float chevron(vec2 p, out float age, out bool upper) {
			float best = 1e3;
			age = 1.0;
			upper = false;
			for (int i = 0; i < 3; i++) {
				float fi = float(i);
				float birth = 0.11 * fi - 0.03;
				float k = (uT - birth) / 0.4;
				if (k < 0.0 || k >= 1.0) continue;
				vec2 c = vec2((fi - 1.0) * 0.5, 0.9 + 0.5 * mod(fi * 2.0, 3.0) + 1.3 * ease3(k));
				float s = smoothstep(0.0, 0.12, k) * (1.0 - smoothstep(0.62, 1.0, k));
				if (s <= 0.02) continue;
				vec2 q = (p - c) / s;
				float mid = -abs(q.x) * 0.8;
				float d = max(abs(q.y - mid) - 0.1, abs(q.x) - 0.45) * s;
				if (d < best) {
					best = d;
					age = k;
					upper = q.y > mid;
				}
			}
			return best;
		}
		void draw() {
			float age;
			bool upper;
			float d = chevron(P, age, upper);
#ifdef SOFT
			add(uRamp[3], 0.4 * (1.0 - age) * pow(max(1.0 - max(d, 0.0) / 0.35, 0.0), 2.0));
#else
			float a2;
			bool u2;
			if (d > 0.0) {
				if (chevron(P + vec2(uSPP, 0.0), a2, u2) <= 0.0 || chevron(P - vec2(uSPP, 0.0), a2, u2) <= 0.0 || chevron(P + vec2(0.0, uSPP), a2, u2) <= 0.0 || chevron(P - vec2(0.0, uSPP), a2, u2) <= 0.0) put(0);
				return;
			}
			put(upper ? (age < 0.5 ? 4 : 3) : (age < 0.5 ? 3 : 2));
#endif
		}
	`;
	return atMiddle(
		ctx,
		assemble(ramp, [
			piece(ctx, { ramp, layer: "buff", glow: "glow", glsl, order: 3 }),
			particles(ctx, {
				ramp,
				layer: "buff",
				glowLayer: "glow",
				count: 14,
				seed: 6,
				spawn: /* glsl */ `
					o = vec2((r.x * 2.0 - 1.0) * 0.75, 0.2 + r.y * 1.2);
					v = vec2(0.0, mix(2.5, 4.5, r.z));
					birth = 0.4 * (fi + r.w) / 14.0;
					life = mix(0.18, 0.24, s.x);
					size = 1.0;
				`,
				shape: "streak",
				stretch: 0.6,
				colours: [2, 3, 4],
				heat: [1, 0],
				order: 2,
				glow: { colour: 3, alpha: 0.3, reach: 1.5 },
			}),
		]),
	);
}

// The level-up: a pillar of gold light rises from the feet round the hero and thins away (hollow: two bright
// edges and a thin line down its middle, so the hero shows inside it, and its glow fills it), rings of light
// run out over the ground, gold light pools there, sparkles climb the pillar and a glint caps it.
export function createLevelUp(ctx, { height = 6.0 } = {}) {
	const ramp = LUX;
	const S = battleSquash(ctx);
	const glsl = /* glsl */ `
		// <= 0 inside the pillar; x from 0 (its middle) to 1 (its edge).
		float pillar(vec2 p, out float x) {
			x = 1.0;
			if (uT < 0.0 || uT >= 0.78) return 1.0;
			float rise = smoothstep(0.0, 0.14, uT);
			float thin = 1.0 - smoothstep(0.35, 0.78, uT);
			float top = ${f(height)} * rise;
			float base = ${f(height)} * smoothstep(0.42, 0.78, uT);
			float w = (0.62 + 0.05 * sin(uT * 40.0)) * thin;
			if (p.y > top || p.y < base - 0.05) return 1.0;
			// Its top is pointed while it rises.
			float tip = clamp((top - p.y) / 0.6, 0.0, 1.0);
			float hw = w * mix(0.25, 1.0, tip) * (1.0 - 0.25 * p.y / ${f(height)});
			x = clamp(abs(p.x) / max(hw, 1e-3), 0.0, 0.999);
			return abs(p.x) - hw;
		}
		void draw() {
			float x;
			float d = pillar(P, x);
#ifdef SOFT
			if (uT < 0.78) add(uRamp[3], 0.3 * (1.0 - smoothstep(0.35, 0.78, uT)) * pow(max(1.0 - max(d, 0.0) / 0.6, 0.0), 2.0));
			// The gold pool on the ground.
			float pool = smoothstep(0.0, 0.08, uT) * (1.0 - smoothstep(0.4, 0.78, uT));
			vec2 g = vec2(P.x / 1.5, P.y / ${f(1.5 * S)});
			add(uRamp[2], 0.42 * pool * exp(-dot(g, g) * 2.0));
#else
			if (d > 0.0) return;
			float px = uSPP;
			float y;
			// Its edges: 2 art pixels, the outer one darker; its middle line: 1 art pixel; clear between.
			bool outer = pillar(P + vec2(px, 0.0), y) > 0.0 || pillar(P - vec2(px, 0.0), y) > 0.0;
			bool inner = pillar(P + vec2(2.0 * px, 0.0), y) > 0.0 || pillar(P - vec2(2.0 * px, 0.0), y) > 0.0;
			if (outer) put(2);
			else if (inner) put(4);
			else if (abs(P.x) < 0.5 * px && uT < 0.6) put(uT < 0.3 ? 4 : 3);
#endif
		}
	`;
	return atMiddle(
		ctx,
		assemble(ramp, [
			ring(ctx, ramp, { layer: "level", glowLayer: "glow", at: [0, 0], start: 0.02, life: 0.45, from: 0.4, to: 1.4, width: 0.22, widthEnd: 0.06, squash: S, rim: 1, rimOut: true, bands: [4, 3, 3, 2], breakup: 0.4, seed: 1, order: 1, glow: { colour: 3, alpha: 0.4, reach: 0.4 } }),
			ring(ctx, ramp, { layer: "level", glowLayer: "glow", at: [0, 0], start: 0.18, life: 0.45, from: 0.3, to: 1.3, width: 0.18, widthEnd: 0.05, squash: S, rim: 1, rimOut: true, bands: [4, 3, 2], breakup: 0.4, seed: 2, order: 1, glow: { colour: 3, alpha: 0.35, reach: 0.4 } }),
			piece(ctx, { ramp, layer: "level", glow: "glow", glsl, order: 2 }),
			rising(ctx, ramp, { layer: "level", glowLayer: "glow", at: [0, 1.2], spread: [0.75, 1.0], count: 18, seed: 3, start: 0.05, births: 0.5, life: [0.25, 0.4], rise: [2.5, 5], colours: [2, 3, 4], glow: { colour: 3, alpha: 0.35, reach: 2 } }),
			glint(ctx, ramp, { layer: "level", glowLayer: "glow", at: [0, height * 0.92], start: 0.12, grow: 0.05, hold: 0.06, fade: 0.2, reach: 0.7, pinch: 0.5, rim: 1, bands: [5, 4, 3], order: 4, glow: { colour: 4, alpha: 0.5, reach: 0.5 } }),
		]),
	);
}

// The war cry: a spark at the chest for two frames, then rings of red and gold light burst out from it one after
// another (thin as they open, with red rims and broken trailing edges), a ring runs out over the ground, and
// motes fly up.
export function createWarCry(ctx, { chest = 1.9 } = {}) {
	const ramp = RALLY;
	const S = battleSquash(ctx);
	const at = [0, chest];
	const rings = [0.02, 0.1, 0.18].map((start, i) =>
		ring(ctx, ramp, { layer: "cry", glowLayer: "glow", at, start, life: 0.36, from: 0.2, to: 2.15 - 0.25 * i, width: 0.12, widthEnd: 0.1 + 0.02 * (2 - i), rim: 1, rimOut: true, bands: i === 0 ? [4, 4, 3, 3] : [4, 3, 3], breakup: 0.5, seed: 3 + i, order: 2 + i, glow: { colour: 3, alpha: 0.4, reach: 0.4 } }),
	);
	return atMiddle(
		ctx,
		assemble(ramp, [
			glint(ctx, ramp, { layer: "cry", glowLayer: "glow", at, start: 0, grow: 0.02, hold: 0.03, fade: 0.04, reach: 0.55, pinch: 0.45, rim: 1, bands: [5, 4, 3], order: 6, glow: { colour: 4, alpha: 0.5, reach: 0.4 } }),
			...rings,
			ring(ctx, ramp, { layer: "cry", at: [0, 0], start: 0.02, life: 0.4, from: 0.4, to: 2.0, width: 0.18, widthEnd: 0.05, squash: S, bands: [4, 3, 2], breakup: 0.4, seed: 7, order: 1 }),
			rising(ctx, ramp, { layer: "cry", glowLayer: "glow", at: [0, 1.4], spread: [1.0, 1.0], count: 16, seed: 5, start: 0.04, births: 0.35, life: [0.2, 0.34], rise: [2, 4], shape: "dot", size: [0, 1], twinkle: 0, colours: [3, 4] }),
		]),
	);
}

// The goblin mage's casting circle, on a loop of `period` seconds: two rings on the ground with eight
// upright runes between them that turn one rune's step a loop, a pulse of light, and motes rising off it.
//
// With `spell` it draws one of the party mage's spells instead (effects/mage.js SPELLS: arcaneBolt, arcaneHit,
// frostLance, frostBurst, thunderStrike, castGlow, manaWard), with the rest of the options: effects/index.js
// still names party.js's first versions of those effects, so the books reach the new ones through this key.
export function createMageCharge(ctx, options = {}) {
	const { spell, ...rest } = options;
	if (spell) return SPELLS[spell](ctx, rest);
	const { period = 0.8, radius = 1.45 } = rest;
	const ramp = HEX;
	const sq = squash(ctx);
	const glsl = /* glsl */ `
		// p on the ground's plane, from the circle's middle.
		vec2 ground(vec2 p) { return vec2(p.x, p.y / ${f(sq)}); }
		// The circle at p: 0 nothing, else the ramp colour.
		int circle(vec2 p) {
			vec2 q = ground(p);
			float r = length(q);
			float phase = uT / ${f(period)};
			float pulse = 0.5 + 0.5 * cos(TAU * phase);
			// Distances in art pixels on the screen: the rings stay 1 pixel thick top and bottom.
			float px = uSPP / mix(${f(sq)}, 1.0, abs(q.x) / max(r, 1e-3));
			if (abs(r - ${f(radius)}) < 0.75 * px) return pulse > 0.6 ? 5 : 4;
			if (abs(r - ${f(radius * 0.6)}) < 0.6 * px) return 3;
			// Eight runes that stand up off the ring between the two, 3 pixels tall, one step round a loop.
			for (int i = 0; i < 8; i++) {
				float a = (float(i) + phase) * TAU / 8.0;
				vec2 at = vec2(cos(a) * ${f(radius * 0.8)}, sin(a) * ${f(radius * 0.8 * sq)});
				vec2 c = cellsFrom(at);
				if (c.x == 0.0 && c.y >= 0.0 && c.y <= 2.0) return c.y == 2.0 ? 5 : 4;
				if (abs(c.x) == 1.0 && c.y == 1.0) return 2;
			}
			return 0;
		}
		void draw() {
#ifdef SOFT
			vec2 q = ground(P);
			float r = length(q);
			float pulse = 0.5 + 0.5 * cos(TAU * uT / ${f(period)});
			add(uRamp[3], (0.25 + 0.15 * pulse) * pow(max(1.0 - abs(r - ${f(radius * 0.8)}) / ${f(radius * 0.75)}, 0.0), 2.0));
#else
			int k = circle(P);
			if (k > 0) put(k);
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "circle", glow: "glow", glsl, order: 1 }),
		particles(ctx, {
			ramp,
			layer: "circle",
			glowLayer: "glow",
			count: 10,
			seed: 4,
			period,
			spawn: /* glsl */ `
				float a = r.x * TAU;
				o = vec2(cos(a) * ${f(radius * 0.85)}, sin(a) * ${f(radius * 0.85 * sq)});
				v = vec2(0.0, mix(1.0, 1.8, r.y));
				birth = fi / 10.0 * ${f(period)};
				life = ${f(period * 0.65)};
				size = floor(s.x * 1.4);
			`,
			shape: "dot",
			colours: [2, 3, 4, 5],
			heat: [1, 0],
			order: 2,
			glow: { colour: 3, alpha: 0.35, reach: 1.5 },
		}),
	]);
}

// Victory: gold stars burst out round the hero, slow with drag and twinkle out, two large four-point stars
// flash and fade, and four more fall to the ground.
export function createVictoryStars(ctx, { chest = 2.0 } = {}) {
	const ramp = LUX;
	return atMiddle(
		ctx,
		assemble(ramp, [
			particles(ctx, {
				ramp,
				layer: "stars",
				glowLayer: "glow",
				count: 18,
				seed: 8,
				spawn: /* glsl */ `
					float a = (fi + r.x) / 18.0 * TAU;
					o = vec2(0.0, ${f(chest)}) + vec2(cos(a), sin(a)) * 0.3;
					v = vec2(cos(a), sin(a)) * mix(3.0, 6.5, r.y) + vec2(0.0, 0.6);
					birth = 0.05 * r.z;
					life = mix(0.5, 0.72, r.w);
					size = 1.0 + floor(s.x * 2.99);
				`,
				drag: 3.2,
				gravity: [0, -1.5],
				shape: "star",
				outline: 1,
				twinkle: 26,
				colours: [2, 3, 4],
				heat: [1, 0.1],
				order: 2,
				glow: { colour: 3, alpha: 0.4, reach: 2.5 },
			}),
			particles(ctx, {
				ramp,
				layer: "stars",
				glowLayer: "glow",
				count: 4,
				seed: 13,
				spawn: /* glsl */ `
					float a = mix(0.5, 2.6, (fi + r.x) / 4.0);
					o = vec2(0.0, ${f(chest)}) + vec2(cos(a), sin(a)) * 0.3;
					v = vec2(cos(a) * mix(1.6, 2.6, r.y), mix(2.0, 3.0, r.z));
					birth = 0.03 + 0.04 * r.w;
					life = 0.62;
					size = 1.0;
				`,
				gravity: [0, -16],
				shape: "star",
				outline: 1,
				colours: [3, 4],
				heat: [1, 0],
				order: 3,
				glow: { colour: 3, alpha: 0.35, reach: 2 },
			}),
			glint(ctx, ramp, { layer: "stars", glowLayer: "glow", at: [-0.9, chest + 0.8], start: 0.1, grow: 0.03, hold: 0.04, fade: 0.2, reach: 0.75, pinch: 0.45, rim: 1, bands: [5, 4, 3], order: 4, glow: { colour: 4, alpha: 0.45, reach: 0.4 } }),
			glint(ctx, ramp, { layer: "stars", glowLayer: "glow", at: [1.0, chest - 0.4], start: 0.24, grow: 0.03, hold: 0.04, fade: 0.2, reach: 0.65, pinch: 0.45, rim: 1, bands: [5, 4, 3], order: 4, glow: { colour: 4, alpha: 0.45, reach: 0.4 } }),
		]),
	);
}
