import { burst, puffs, ring } from "../bits.js";
import { RAD, assemble, f, particles, piece, squash, v2 } from "../flat.js";
import { FIRE } from "../ramps.js";
import { SPELLS } from "./mage.js";

// The goblin mage's fire: the Fireball in flight, its explosion, and Rain Fire's meteor. FIRE holds the
// flame (0 rim, 1 red to 5 pale) and smoke (6 dark, 7 light).

// A ball of flame with a tail: the ball `radius` studs round the origin, the tail `reach` studs long
// along `tail` (a unit vector), its tongues running back along it. `phase` (0 to 1) moves the tongues by
// one whole period of their noise, so a loop that runs phase from 0 to 1 closes. Heat x is 0 hottest.
export const ORB = /* glsl */ `
	float orb(vec2 p, vec2 tail, float radius, float reach, float phase, out float x) {
		vec2 q = vec2(dot(p, tail), dot(p, vec2(-tail.y, tail.x)));
		float ball = radius - length(q * vec2(q.x < 0.0 ? 1.0 : 0.85, 1.0));
		float along = clamp(q.x / reach, 0.0, 1.0);
		float n = vnoiseX(vec2(q.x / reach * 5.0 - phase * 5.0, q.y / radius * 1.4 + 3.0), 5.0);
		float half_ = radius * pow(1.0 - along, 0.75) * (0.7 + 0.6 * n);
		float flame = q.x >= 0.0 && q.x <= reach ? half_ - abs(q.y) : -1.0;
		float inside = max(ball, flame);
		float depth = max(ball / radius, flame / radius * (1.0 - along));
		// The front of the ball is the hottest.
		x = clamp(1.0 - depth * 1.35 + max(q.x, 0.0) / reach * 0.45, 0.0, 0.999);
		return -inside;
	}
`;

const BANDS = "int fireBand(float x) { return x < 0.28 ? 5 : x < 0.45 ? 4 : x < 0.62 ? 3 : x < 0.8 ? 2 : 1; }";

function outlined(shape) {
	return /* glsl */ `
		bool edgeOf(vec2 p) {
			float y;
			return ${shape("p + vec2(uSPP, 0.0)", "y")} > 0.0 || ${shape("p - vec2(uSPP, 0.0)", "y")} > 0.0 || ${shape("p + vec2(0.0, uSPP)", "y")} > 0.0 || ${shape("p - vec2(0.0, uSPP)", "y")} > 0.0;
		}
	`;
}

// The Fireball in flight toward the screen's left, its tail to the right, flickering on a loop of
// `period` seconds. The origin is the ball's middle (the game moves it).
export function createFireball(ctx, { period = 0.4, radius = 0.34, length = 1.05 } = {}) {
	const ramp = FIRE;
	const shape = (p, x) => `orb(${p}, vec2(1.0, 0.0), ${f(radius)}, ${f(length)}, uT / ${f(period)}, ${x})`;
	const glsl = /* glsl */ `
		${ORB}
		${BANDS}
		${outlined(shape)}
		void draw() {
			float x;
			float d = ${shape("P", "x")};
#ifdef SOFT
			float flicker = 0.9 + 0.1 * sin(TAU * uT / ${f(period)} * 2.0);
			float g = length(P * vec2(0.8, 1.0) - vec2(0.12, 0.0));
			add(uRamp[3], 0.5 * flicker * pow(max(1.0 - g / 0.95, 0.0), 2.0));
#else
			if (d > 0.0) return;
			if (edgeOf(P)) { put(0); return; }
			put(fireBand(x));
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "ball", glow: "glow", glsl, order: 2 }),
		particles(ctx, {
			ramp,
			layer: "ball",
			count: 7,
			seed: 3,
			period,
			spawn: /* glsl */ `
				o = vec2(mix(0.1, 0.6, r.x), (r.y - 0.5) * 0.4);
				v = vec2(mix(2.0, 3.2, r.z), (r.w - 0.5) * 1.2);
				birth = fi / 7.0 * ${f(period)};
				life = ${f(period * 0.7)};
				size = floor(s.x * 1.4);
			`,
			drag: 1.5,
			shape: "dot",
			colours: [1, 2, 3, 4],
			heat: [1, 0],
			order: 1,
		}),
	]);
}

// A cloud of fire that cools to smoke: `count` blobs round `at` (spread `spread`, out along the ground by
// `ground`) that swell from r0 to r1 studs and rise `rise`, the share of the rise at age k being k to the
// power `climb` (under 1, a blob rises fast while it burns); each blob's heat falls from white to red over
// `burn` of its life, then it is smoke that wears away. Light comes from up left.
function fireCloud(ctx, ramp, s) {
	const c = { at: [0, 0], count: 9, seed: 1, spread: [0.4, 0.3], ground: 0, squash: 1, r0: 0.25, r1: 0.6, rise: 0.8, climb: 1.5, start: 0, stagger: 0.06, life: 0.55, burn: 0.45, ...s };
	const glsl = /* glsl */ `
		${BANDS}
		vec4 blob(int i, out float heat) {
			float fi = float(i);
			vec4 r = hash41(fi * 5.31 + ${f(c.seed * 11.7)});
			vec4 q = hash41(fi * 1.93 + ${f(c.seed * 2.9 + 4)});
			float birth = ${f(c.start)} + ${f(c.stagger)} * r.w;
			float life = ${f(c.life)} * mix(0.8, 1.2, q.x);
			float k = (uT - birth) / life;
			heat = 0.0;
			if (k < 0.0 || k >= 1.0) return vec4(0.0, 0.0, -1.0, 1.0);
			float g = 1.0 - pow(1.0 - k, 2.5);
			vec2 side = vec2(r.x * 2.0 - 1.0, r.y * 2.0 - 1.0);
			vec2 start = ${v2(c.at)} + side * ${v2(c.spread)};
			vec2 out_ = ${f(c.ground)} * vec2(side.x, side.y * ${f(c.squash)});
			vec2 centre = start + out_ * g + vec2(0.0, ${f(c.rise)}) * pow(k, ${f(c.climb)}) * mix(0.6, 1.4, q.y);
			float rad = mix(${f(c.r0)}, ${f(c.r1)}, g) * mix(0.75, 1.2, q.z);
			rad *= 1.0 - 0.4 * smoothstep(0.7, 1.0, k);
			// Blobs near the middle burn longest.
			heat = 1.0 - k / (${f(c.burn)} * mix(1.25, 0.8, length(side) / 1.42));
			return vec4(centre, rad, k);
		}
		float cloud(vec2 p, out vec2 n, out float heat, out float depth) {
			float best = 1e3;
			n = vec2(0.0);
			heat = 0.0;
			depth = 0.0;
			for (int i = 0; i < ${c.count}; i++) {
				float h;
				vec4 b = blob(i, h);
				if (b.z <= 0.0) continue;
				vec2 d = p - b.xy;
				float e = length(d) - b.z;
				float wear = smoothstep(0.5, 1.0, b.w);
				float eat = wear * 1.25 - 0.25 + 0.45 * (length(d) / b.z - 0.5);
				if (wear > 0.0 && vnoise(p * 4.5 + float(i) * 2.3) < eat) e = max(e, 0.01);
				if (e < best) {
					best = e;
					n = d / max(b.z, 1e-3);
					heat = h;
					depth = clamp(-e / b.z, 0.0, 1.0);
				}
			}
			return best;
		}
		void draw() {
			vec2 n;
			float heat;
			float depth;
			float d = cloud(P, n, heat, depth);
#ifdef SOFT
			if (heat > 0.0) add(uRamp[3], 0.55 * heat * pow(max(1.0 - max(d, 0.0) / 0.5, 0.0), 2.0));
#else
			if (d > 0.0) return;
			vec2 m;
			float h2;
			float d2;
			bool edge = cloud(P + vec2(uSPP, 0.0), m, h2, d2) > 0.0 || cloud(P - vec2(uSPP, 0.0), m, h2, d2) > 0.0 || cloud(P + vec2(0.0, uSPP), m, h2, d2) > 0.0 || cloud(P - vec2(0.0, uSPP), m, h2, d2) > 0.0;
			// A burning blob is hottest at its middle; once it has cooled it is smoke, lit from up left.
			float hot = heat * (0.55 + 0.6 * depth);
			if (heat > 0.0 && hot > 0.12) {
				put(edge ? 0 : fireBand(1.0 - hot));
				return;
			}
			if (edge) { put(6); return; }
			// Smoke is its light grey, with a thin shadow under it.
			put(dot(n, vec2(-0.6, 0.8)) < -0.4 && length(n) > 0.68 ? 6 : 7);
#endif
		}
	`;
	return piece(ctx, { ramp, layer: c.layer, glow: c.glowLayer, glsl, order: c.order ?? 2 });
}

// Embers thrown out of a blast, falling; with `land` (studs up from the origin) they come to rest on the
// ground there.
function embers(ctx, ramp, { at = [0, 0], count = 14, seed = 5, start = 0, speed = [2.5, 5], up = 2.5, life = [0.3, 0.5], spread = 1, gravity = [0, -9], land = null, layer, glowLayer = null }) {
	return particles(ctx, {
		ramp,
		layer,
		glowLayer,
		count,
		seed,
		spawn: /* glsl */ `
			float a = PI * 0.5 + (r.x - 0.5) * PI * ${f(spread)};
			o = ${v2(at)} + vec2(cos(a), sin(a)) * 0.2;
			v = vec2(cos(a), sin(a)) * mix(${f(speed[0])}, ${f(speed[1])}, r.y) + vec2(0.0, ${f(up)}) * r.z;
			birth = ${f(start)} + 0.04 * r.w;
			life = mix(${f(life[0])}, ${f(life[1])}, s.x);
			size = floor(s.y * 1.4);
		`,
		drag: 1.8,
		gravity,
		shape: "dot",
		colours: [1, 2, 3, 4, 5],
		heat: [1, 0],
		glow: { colour: 3, alpha: 0.4, reach: 2 },
		order: 3,
		offset: land === null ? "" : `vec2(0.0, max(${f(land)} - pos.y, 0.0))`,
	});
}

// The Fireball's explosion where it strikes: a white flash, a swelling ball of fire that breaks into
// smoke and rises, a ring and embers. The origin is the point of impact (the target's middle).
export function createFireBurst(ctx) {
	const ramp = FIRE;
	return assemble(ramp, [
		fireCloud(ctx, ramp, { layer: "fire", glowLayer: "glow", at: [0, 0], count: 11, seed: 2, spread: [0.35, 0.3], ground: 0.55, r0: 0.28, r1: 0.64, rise: 1.8, start: 0, stagger: 0.07, life: 0.52, burn: 0.55 }),
		burst(ctx, ramp, { layer: "fire", glowLayer: "glow", start: 0, grow: 0.025, hold: 0.025, fade: 0.08, radius: 0.85, inner: 0.55, spikes: 8, sharp: 2.5, alt: 0.35, phase: 0, rim: -1, core: 0.6, bands: [5, 4], order: 4, glow: { colour: 4, alpha: 0.75, reach: 0.9 } }),
		ring(ctx, ramp, { layer: "fire", start: 0.02, life: 0.24, from: 0.4, to: 1.5, width: 0.16, widthEnd: 0.05, bands: [4, 3, 2], breakup: 0.55, seed: 3, order: 1 }),
		embers(ctx, ramp, { layer: "fire", glowLayer: "glow", count: 14, seed: 5, start: 0.02, spread: 1.6, speed: [2.5, 5.0], up: 1.5, life: [0.35, 0.6] }),
	]);
}

// Rain Fire's meteor, one shot at the target's feet (the origin is the ground there). A ball of fire falls from
// about 6 studs up and to the right (the cast is drawn toward the screen's left like every attack), speeding up,
// with a streak of fire behind it (pale gold at the ball, then orange, then deep red, breaking into dashes toward its
// end) and sparks shed along its path; it strikes just over the ground at `fall` seconds, its streak running down
// into the strike, and bursts as the goblin mage's Fireball does (effects/mage.js fireBlast, fire_burst_big's
// drawing at `scale`, its flash `chest` over the ground): a pale gold star, a ball of shaded, outlined flame that
// burns off by 0.3 s, streak sparks, embers that land and smoulder, smoke in three warm greys that rises and wears
// away, and a soot scorch round the target's feet. Its colours are the blast's (BLAST: 0 the outline and char, 1 to
// 4 the flame from deep red to pale gold, 5 to 7 the smoke).
export function createRainfireDrop(ctx, { fall = 0.2, from = [0.95, 5.8], scale = 0.62, chest = 0.75 } = {}) {
	const blast = SPELLS.fireBlast(ctx, { ground: 0, chest, scale });
	const ramp = blast.palette;
	const land = [0, chest];
	const dx = land[0] - from[0];
	const dy = land[1] - from[1];
	const dist = Math.hypot(dx, dy);
	// Toward the streak's end (up the path), and across it.
	const tail = [-dx / dist, -dy / dist];
	const path = /* glsl */ `
		// The ball's middle at time t: it speeds up as it falls (ease in), landing at ${f(fall)} s.
		vec2 meteorAt(float t) {
			float k = clamp(t / ${f(fall)}, 0.0, 1.0);
			return mix(${v2(from)}, ${v2(land)}, k * k * (0.4 + 0.6 * k));
		}
	`;
	const shape = (p, x) => `orb(${p} - meteorAt(uT), ${v2(tail)}, 0.34, 0.45, uT * 3.0, ${x})`;
	const BAND = "int blastBand(float x) { return x < 0.3 ? 4 : x < 0.55 ? 3 : x < 0.8 ? 2 : 1; }";
	const glsl = /* glsl */ `
		${ORB}
		${BAND}
		${path}
		${outlined(shape)}
		// The streak behind the ball (it was falling before the book starts, so it is 1.8 studs long at once): its
		// length now (studs), shortening as its end runs down into the strike.
		float streakLen() {
			float travelled = length(meteorAt(min(uT, ${f(fall)})) - ${v2(from)});
			return min(1.8 + travelled, 3.0) * (1.0 - smoothstep(${f(fall)}, ${f(fall + 0.06)}, uT));
		}
		void draw() {
			if (uT >= ${f(fall + 0.06)}) return;
			vec2 head = meteorAt(uT);
			vec2 q = P - head;
			float along = dot(q, ${v2(tail)});
			float across = dot(q, ${v2([-tail[1], tail[0]])});
			float L = streakLen();
			float u = along / max(L, 1e-3);
			float hw = (0.25 * pow(max(1.0 - u, 0.0), 0.8) + 0.03) * (0.85 + 0.3 * vnoise(vec2(along * 5.0 - uT * 40.0, 2.0)));
			bool gap = u > 0.5 && vnoise(vec2(along * 7.0 - uT * 30.0, 5.0)) < (u - 0.5) * 1.5;
			bool streak = along > 0.0 && u < 1.0 && abs(across) < hw && !gap;
#ifdef SOFT
			if (uT < ${f(fall)}) add(uRamp[3], 0.42 * pow(max(1.0 - length(q) / 1.1, 0.0), 2.0));
			if (along > 0.0 && u < 1.0) add(uRamp[2], 0.2 * (1.0 - u) * pow(max(1.0 - abs(across) / 0.45, 0.0), 2.0));
#else
			if (uT < ${f(fall)}) {
				float x;
				float d = ${shape("P", "x")};
				if (d <= 0.0) {
					if (edgeOf(P)) { put(0); return; }
					put(blastBand(x));
					return;
				}
			}
			if (streak) {
				float c = abs(across) / hw;
				if (c > 1.0 - uSPP / hw) { put(u < 0.35 ? 2 : 1); return; }
				put(u < 0.22 ? (c < 0.45 ? 4 : 3) : u < 0.55 ? (c < 0.5 ? 3 : 2) : 2);
				return;
			}
#endif
		}
	`;
	const meteor = [
		piece(ctx, { ramp, layer: "fire", glow: "glow", glsl, order: 6 }),
		// Sparks shed along the path, drifting off and cooling out.
		particles(ctx, {
			ramp,
			layer: "fire",
			glowLayer: "glow",
			count: 12,
			seed: 7,
			extra: path,
			spawn: /* glsl */ `
				birth = ${f(fall)} * mix(0.15, 0.95, r.x);
				o = meteorAt(birth) + vec2((r.y - 0.5) * 0.3, (r.z - 0.5) * 0.3);
				v = vec2((r.w - 0.5) * 2.4, mix(0.4, 1.6, s.x));
				life = mix(0.12, 0.22, s.y);
				size = s.z < 0.4 ? 1.0 : 0.0;
			`,
			drag: 2,
			gravity: [0, -5],
			shape: "dot",
			colours: [1, 2, 3, 4],
			heat: [1, 0],
			order: 5,
			glow: { colour: 2, alpha: 0.3, reach: 1.2 },
		}),
	];
	const effect = assemble(ramp, meteor, (t) => {
		// The blast on its own clock, from the strike (its star shows on the strike's frame).
		blast.update(t - fall);
		blast.root.visible = t >= fall - 0.006;
	});
	effect.root.add(blast.root);
	return effect;
}

// The Fireball, dialled up, flying toward the screen's left (its trail to the right) and flickering on a loop
// of `period` seconds; the origin is the ball's middle (the game moves it). A bigger ball with a long tail
// of flame inside an outer flame of darker red, embers shed along the tail, and wisps of smoke off its end.
export function createFireballBig(ctx, { period = 0.4, radius = 0.66, length = 3.0 } = {}) {
	const ramp = FIRE;
	const inner = (p, x) => `orb(${p}, vec2(1.0, 0.0), ${f(radius)}, ${f(length)}, uT / ${f(period)}, ${x})`;
	const outer = (p, x) => `orb(${p}, vec2(1.0, 0.0), ${f(radius * 1.3)}, ${f(length * 1.2)}, uT / ${f(period)} + 0.37, ${x})`;
	const both = (p, x) => `min(${inner(p, x)}, ${outer(p, x)})`;
	const glsl = /* glsl */ `
		${ORB}
		${BANDS}
		${outlined(both)}
		void draw() {
			float x;
			float xo;
			float d = ${inner("P", "x")};
			float o = ${outer("P", "xo")};
#ifdef SOFT
			// Round in front of the ball, drawn out along the tail behind it.
			float flicker = 0.9 + 0.1 * sin(TAU * uT / ${f(period)} * 2.0);
			vec2 q = P - vec2(0.3, 0.0);
			float g = max(1.0 - length(q * vec2(q.x < 0.0 ? 1.0 : 0.45, 1.0)) / 1.4, 0.0);
			add(uRamp[3], 0.55 * flicker * g * g);
#else
			if (min(d, o) > 0.0) return;
			if (edgeOf(P)) { put(0); return; }
			if (d <= 0.0) { put(fireBand(x)); return; }
			// The outer flame: orange-red, deep red toward its tail.
			put(xo < 0.55 ? 2 : 1);
#endif
		}
	`;
	return assemble(ramp, [
		puffs(ctx, ramp, { layer: "ball", at: [2.9, 0.15], count: 5, seed: 4, spread: [0.3, 0.12], r0: 0.08, r1: 0.26, drift: [0.7, 0.3], rise: 0.2, start: 0, stagger: period, life: period * 0.8, period, wear: 0.35, colours: [-1, 6, 7, 7], order: 0 }),
		piece(ctx, { ramp, layer: "ball", glow: "glow", glsl, order: 2 }),
		particles(ctx, {
			ramp,
			layer: "ball",
			glowLayer: "glow",
			count: 16,
			seed: 7,
			period,
			spawn: /* glsl */ `
				o = vec2(mix(0.2, 2.4, r.x), (r.y - 0.5) * 0.7);
				v = vec2(mix(2.0, 4.0, r.z), mix(0.2, 1.4, r.w));
				birth = fi / 16.0 * ${f(period)};
				life = ${f(period * 0.8)};
				size = floor(s.x * 1.6);
			`,
			drag: 1.2,
			gravity: [0, 1.5],
			shape: "dot",
			colours: [1, 2, 3, 4, 5],
			heat: [1, 0],
			order: 3,
			glow: { colour: 3, alpha: 0.35, reach: 1.5 },
		}),
	]);
}

// The Fireball's explosion, dialled up, at the target's feet: a white flash where it strikes, `chest` high,
// with a ring that snaps out there; a ball of fire that swells and breaks into smoke; a column of fire that
// roars up from the ground and cools to smoke at its top; a scorch ring that runs out over the ground and
// smoulders, flat on the ground as the battle camera sees it; and embers thrown out that fall and come to
// rest on the ground.
export function createFireBurstBig(ctx, { chest = 1.4 } = {}) {
	const ramp = FIRE;
	const sq = Math.sin(ctx.view.battle.pitch * RAD);
	const scorch = /* glsl */ `
		void draw() {
			if (uT < 0.04) return;
			// On the ground, from the feet.
			vec2 q = vec2(P.x, P.y / ${f(sq)});
			float r = length(q);
			float a = atan(q.y, q.x);
			float k = clamp((uT - 0.04) / 0.3, 0.0, 1.0);
			float R = mix(0.4, 2.7, ease3(k));
			// At least 1.2 pixels thick on the screen at its near and far sides.
			float hw = max(0.5 * mix(0.55, 0.32, k), 0.6 * uSPP / ${f(sq)});
			float cool = smoothstep(0.1, 0.8, uT);
			bool broken = vnoiseX(vec2((a / TAU + 0.5) * 10.0, 3.0), 10.0) < 0.25 + 0.5 * smoothstep(0.45, 0.8, uT);
			if (abs(r - R) < hw && !broken) {
				bool middle = abs(r - R) < 0.5 * hw;
				put(cool < 0.3 ? (middle ? 4 : 3) : cool < 0.6 ? (middle ? 3 : 2) : (middle ? 1 : 0));
				return;
			}
			// The scorch inside it: charred ground that breaks up as it cools.
			if (r < min(R - hw, 1.6) && vnoise(q * 2.5) > 0.35 + 0.6 * smoothstep(0.5, 0.8, uT)) put(vnoise(q * 6.0 + 4.0) > 0.7 ? 0 : 6);
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "fire", glsl: scorch, order: 0 }),
		fireCloud(ctx, ramp, { layer: "fire", glowLayer: "glow", at: [0, 3.3], count: 8, seed: 6, spread: [0.5, 0.3], ground: 0.5, r0: 0.3, r1: 0.62, rise: 1.0, start: 0.22, stagger: 0.12, life: 0.5, burn: 0.12, order: 1 }),
		fireCloud(ctx, ramp, { layer: "fire", glowLayer: "glow", at: [0, 0.3], count: 16, seed: 4, spread: [0.28, 0.2], r0: 0.32, r1: 0.6, rise: 3.4, climb: 0.7, start: 0.03, stagger: 0.18, life: 0.62, burn: 0.8, order: 1 }),
		fireCloud(ctx, ramp, { layer: "fire", glowLayer: "glow", at: [0, chest], count: 12, seed: 2, spread: [0.45, 0.35], ground: 0.8, r0: 0.35, r1: 0.85, rise: 1.4, start: 0, stagger: 0.06, life: 0.55, burn: 0.62, order: 2 }),
		ring(ctx, ramp, { layer: "fire", at: [0, chest], start: 0.02, life: 0.26, from: 0.5, to: 2.3, width: 0.22, widthEnd: 0.05, squash: 0.6, bands: [5, 4, 3, 2], breakup: 0.5, seed: 5, order: 3 }),
		embers(ctx, ramp, { layer: "fire", glowLayer: "glow", at: [0, chest], count: 28, seed: 8, start: 0.02, spread: 1.3, speed: [3, 6.5], up: 3, life: [0.45, 0.8], land: 0.05 }),
		burst(ctx, ramp, { layer: "fire", glowLayer: "glow", at: [0, chest], start: 0, grow: 0.025, hold: 0.03, fade: 0.09, radius: 1.4, inner: 0.5, spikes: 10, sharp: 2.5, alt: 0.35, phase: 0, rim: -1, core: 0.6, bands: [5, 5, 4, 3], order: 5, glow: { colour: 4, alpha: 0.8, reach: 1.1 } }),
	]);
}
