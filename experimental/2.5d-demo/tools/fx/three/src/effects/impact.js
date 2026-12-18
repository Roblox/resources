import { burst, glint, puffs, rays, ring, streaks } from "../bits.js";
import { assemble, f, particles, piece, softPiece, v2 } from "../flat.js";
import { BREAK, DUST, GOLD, KNIFE, PARRY, PERFECT, POOF, SHATTER, SPARK, SPEED } from "../ramps.js";

// Hits, parries, glints, dust and the knife. Each effect's comment says where its origin is.

// The melee hits' light (hit_spark, hit_heavy, hit_crit): warm, with no white, so that the fields mood's bloom
// keeps its hue (the reference's highlights stop near 0.77 luma). 0 ember red, 1 orange, 2 amber, 3 gold, 4 light
// gold (0.89 luma: a capsule's core), 5 cream (0.96: the impact frame only), then two dust tones (6 shadow, 7 body).
const HIT = [
	[184, 66, 26],
	[234, 116, 36],
	[252, 162, 54],
	[255, 204, 100],
	[255, 226, 150],
	[255, 246, 218],
	[92, 70, 52],
	[146, 116, 82],
];

// The same roles for each element's blow (hit_spark and hit_heavy take `element`), so that a hit carries the colour
// of what struck instead of one orange for every blow: 0 the darkest edge, 1, 2, 3 the body, 4 the light core (about
// 0.9 luma), 5 the impact frame's white (0.96 to 0.98), then HIT's two dust tones (6 shadow, 7 body).
const DUST_TONES = [HIT[6], HIT[7]];
const HIT_RAMPS = {
	// HIT itself: the Perfect's spray (hit_crit) and an untyped blow.
	gold: HIT,
	// The fighter's blade: white through ice and sky to a deep steel blue edge, the colours of its cuts (ramps.js STEEL).
	steel: [[38, 70, 156], [58, 116, 210], [96, 168, 240], [150, 210, 252], [200, 232, 250], [244, 250, 255], ...DUST_TONES],
	// The archer's arrows: straw and pale gold with an olive-brown edge, no orange (the archer's gold and cream).
	arrow: [[96, 78, 22], [160, 150, 44], [216, 196, 82], [232, 210, 112], [244, 228, 156], [254, 252, 236], ...DUST_TONES],
	// The mage's arcane light: indigo, violet, orchid and lilac to a pale lilac white (mage.js ARCANA).
	arcane: [[66, 30, 140], [116, 52, 206], [170, 88, 236], [212, 140, 250], [236, 196, 255], [250, 238, 255], ...DUST_TONES],
	// The cleric's holy light: cream and pale gold over an amber edge (party.js HOLY), creamier than HIT.
	holy: [[150, 92, 30], [206, 128, 44], [240, 182, 80], [250, 206, 118], [254, 226, 166], [255, 250, 236], ...DUST_TONES],
	// Fire (Ember Slash): ember red and orange to a gold core, deeper than HIT.
	fire: [[140, 30, 20], [204, 56, 24], [240, 104, 32], [252, 156, 52], [255, 208, 108], [255, 240, 196], ...DUST_TONES],
};
const hitRamp = (element) => {
	const ramp = HIT_RAMPS[element];
	if (!ramp) throw new Error(`impact.js: no hit colours for element ${element}`);
	return ramp;
};

// A foe's blow on a hero (hit_foe), the reference's orange-red spray: 0 tail red, 1 deep red-orange, 2 red-orange,
// 3 body orange, 4 hot orange, 5 core gold, 6 cream (the impact frame only).
const FOE_HIT = [
	[150, 34, 20],
	[190, 48, 22],
	[222, 80, 28],
	[240, 112, 32],
	[255, 166, 66],
	[255, 220, 120],
	[255, 242, 206],
];

// The road's dust (Green Hills' tan dirt): 0 shadow, 1 body, 2 light, then a pebble's dark (3).
const ROAD = [
	[110, 84, 60],
	[150, 118, 82],
	[196, 168, 128],
	[78, 60, 46],
];

// Capsule sparks and embers, the reference's signature: each a short streak along its motion, `size` art pixels
// thick (1, 2 or 3: a 3-pixel pill has a 1-pixel hot middle in its `edge` colours, and thins to 2 and then 1
// pixel as it dies), `stretch` art pixels long for each stud a second, within `len` [shortest, longest] art pixels.
// `spawn` is GLSL as particles() takes it (o, v, birth, life, size; r and s are random). Colours are ramp
// indices, coolest first: `core` runs from heat[0] at birth to heat[1] at death, and a 2-pixel capsule's outer
// half takes `edge`; the head is a little hotter than the tail. In its last half a capsule shortens and thins
// and goes out (it never cools to a dark colour); `flicker` blinks it out on some frames as it dies. The soft
// card glows round each in ramp colour `glow.colour` (reach in art pixels). With `floor` (studs up from the
// origin) a capsule that reaches the ground there skids along it (it bounces a quarter as high and keeps going),
// so that none falls through the stage.
export function capsules(ctx, ramp, { layer, glowLayer = null, count, seed = 1, spawn, extra = "", drag = 0, gravity = [0, 0], stretch = 0.6, len = [1, 6], core, edge = null, heat = [1, 0], flicker = 0, floor = null, glow = { colour: 2, alpha: 0.4, reach: 2 }, order = 3 }) {
	const edges = edge ?? core;
	const travel =
		drag > 0
			? `float e = exp(-${f(drag)} * age);
				pos = o + v * (1.0 - e) / ${f(drag)} + ${v2(gravity)} * (age / ${f(drag)} - (1.0 - e) / ${f(drag * drag)});
				vel = v * e + ${v2(gravity)} * (1.0 - e) / ${f(drag)};`
			: `pos = o + v * age + 0.5 * ${v2(gravity)} * age * age;
				vel = v + ${v2(gravity)} * age;`;
	const glsl = /* glsl */ `
		const int CORE[${core.length}] = int[${core.length}](${core.join(", ")});
		const int EDGE[${edges.length}] = int[${edges.length}](${edges.join(", ")});
		${extra}
		int coreAt(float h) { return CORE[clamp(int(floor(h * ${f(core.length)})), 0, ${core.length - 1})]; }
		int edgeAt(float h) { return EDGE[clamp(int(floor(h * ${f(edges.length)})), 0, ${edges.length - 1})]; }
		void draw() {
			for (int i = 0; i < ${count}; i++) {
				float fi = float(i);
				vec4 r = hash41(fi * 7.31 + ${f(seed * 13.7)});
				vec4 s = hash41(fi * 3.17 + ${f(seed * 5.3 + 11)});
				vec2 o = vec2(0.0);
				vec2 v = vec2(0.0);
				float birth = 0.0;
				float life = 1.0;
				float size = 1.0;
				{
					${spawn}
				}
				float age = uT - birth;
				if (age < 0.0 || age >= life) continue;
				float u = age / life;
				${flicker > 0 ? `if (u > 0.45 && hash21(vec2(fi * 1.7 + ${f(seed)}, floor(uT * 37.0))) < ${f(flicker)} * (u - 0.45) * 1.8) continue;` : ""}
				vec2 pos;
				vec2 vel;
				${travel}
				${floor === null ? "" : `if (pos.y < ${f(floor)}) { pos.y = ${f(floor)} + 0.25 * (${f(floor)} - pos.y); vel.y = -0.25 * vel.y; }`}
				float speed = length(vel);
				vec2 dir = speed > 0.001 ? vel / speed : vec2(1.0, 0.0);
				float out_ = smoothstep(0.5, 1.0, u);
				float len = clamp(speed * ${f(stretch)}, ${f(len[0])}, ${f(len[1])}) * (1.0 - 0.7 * out_);
				float h = mix(${f(heat[0])}, ${f(heat[1])}, u);
#ifdef SOFT
				float d = sdSeg((P - pos) / uSPP, vec2(0.0), -dir * len);
				add(uRamp[${glow.colour}], ${f(glow.alpha)} * (1.0 - u * u) * pow(max(1.0 - d / (size + ${f(glow.reach)}), 0.0), 2.0));
#else
				vec2 q = (P - pos) / uSPP;
				float d = sdSeg(q, vec2(0.0), -dir * len);
				bool two = size > 1.5 && out_ < 0.6;
				bool three = size > 2.5 && out_ < 0.3;
				if (d >= (three ? 1.5 : two ? 1.0 : 0.55)) continue;
				float along = clamp(dot(q, -dir) / max(len, 0.001), 0.0, 1.0);
				put(two && d >= 0.5 ? edgeAt(h - 0.12 * along) : coreAt(h + 0.1 - 0.2 * along));
#endif
			}
		}
	`;
	return piece(ctx, { ramp, layer, glow: glowLayer, glsl, order });
}

// Light thrown on the ground (a soft card, for a glow book): a soft ellipse round `at`, `radius` studs along the
// ground across the screen and squashed to `squash` up and down (the ground under the field camera), in ramp
// colour `colour` at `alpha`. It flares over `grow` from `start`, holds for `hold` and fades over `fade`.
export function pool(ctx, ramp, { layer = "glow", at = [0, 0], radius = 2, squash: sq = 0.27, colour = 2, alpha = 0.3, start = 0, grow = 0.03, hold = 0.04, fade = 0.2, order = 0 }) {
	const glsl = /* glsl */ `
		void draw() {
			float k = uT - ${f(start)};
			if (k < 0.0) return;
			float e = clamp((k - ${f(grow + hold)}) / ${f(fade)}, 0.0, 1.0);
			if (e >= 1.0) return;
			float g = ease3(k / ${f(grow)});
			vec2 q = P - ${v2(at)};
			q.y /= ${f(sq)};
			float r = length(q) / (${f(radius)} * (0.55 + 0.45 * g));
			add(uRamp[${colour}], ${f(alpha)} * g * (1.0 - e) * (1.0 - e) * pow(max(1.0 - r, 0.0), 1.6));
		}
	`;
	return softPiece(ctx, { ramp, layer, glsl, order });
}

// GLSL for a spark thrown along a blow toward the screen's left: its direction from a spread round the left
// (`spread`, a share of the full circle) and a pull `bias` further along the blow, a little upward.
const thrown = (spread, bias) => /* glsl */ `
	float a = ${f(Math.PI)} + ((fi + 0.5 + 0.9 * (r.x - 0.5)) / float(N) - 0.5) * TAU * ${f(spread)} + 0.35 * (s.z - 0.5);
	vec2 dir = normalize(vec2(cos(a), sin(a)) + vec2(-${f(bias)}, ${f(bias * 0.25)}));
`;

// Sparks flung out of a point: `count` streaks round `at`, `speed` studs a second, slowed by drag.
function sparkBurst(ctx, ramp, { layer = "sparks", glowLayer = null, at = [0, 0], count = 8, seed = 1, start = 0, speed = [5, 9], life = [0.08, 0.16], drag = 6, gravity = [0, 0], colours, spread = 1, turn = 0, shape = "streak", size = 1, stretch = 0.4, glow }) {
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
		stretch,
		colours,
		heat: [1, 0],
		glow,
	});
}

// A shockwave of broken arcs round `at`, for a hit seen from the side: it runs out from `from` to `to` studs over
// `life`, easing out, `width` studs thick thinning to `widthEnd`, squashed to `squash` up and down. A share `gaps` of
// it is open from the start (more as it runs out), so it never closes into a reticle. Colours cool through `bands`.
function brokenRing(ctx, ramp, { layer, glowLayer = null, at = [0, 0], start = 0, life = 0.14, from = 0.4, to = 1.6, width = 0.24, widthEnd = 0.08, squash = 1, gaps = 0.4, seed = 1, bands, glow = { colour: 2, alpha: 0.4, reach: 0.3 }, order = 2 }) {
	const glsl = /* glsl */ `
		void draw() {
			float k = (uT - ${f(start)}) / ${f(life)};
			if (k < 0.0 || k >= 1.0) return;
			float g = ease3(k);
			float R = mix(${f(from)}, ${f(to)}, g);
			float w = mix(${f(width)}, ${f(widthEnd)}, g);
			vec2 q = P - ${v2(at)};
			q.y /= ${f(squash)};
			float r = length(q);
			float a = atan(q.y, q.x);
			if (vnoise(vec2(a * 1.9 + ${f(seed * 5.3)}, ${f(seed)})) < ${f(gaps)} + 0.45 * k) return;
#ifdef SOFT
			float d = max(abs(r - R) - 0.5 * w, 0.0);
			add(uRamp[${glow.colour}], ${f(glow.alpha)} * (1.0 - k) * pow(max(1.0 - d / ${f(glow.reach)}, 0.0), 2.0));
#else
			if (abs(r - R) > 0.5 * max(w, uSPP / ${f(squash)} * 0.75)) return;
			put(k < 0.3 ? ${bands[0]} : k < 0.6 ? ${bands[1]} : ${bands[2]});
#endif
		}
	`;
	return piece(ctx, { ramp, layer, glow: glowLayer, glsl, order });
}

// A hit's body after its flash, at `at`: a thick lumpy ring of light that runs out from `from` to `to` studs over
// `life`, easing out. It starts as a disc (or with its hole `open` of the way open) and hollows from the middle (its
// hole opens to `hollow` of its radius by 0.35 of its life), so the target shows through it; it drifts `push` studs along the blow (toward the screen's
// left) and is thicker on that side (`lean`), with `lobes` bumps round its edge. From `breakAt` of its life it
// breaks into fragments, its outer side first. Its colours run through `bands` (hottest first) from its inner
// edge out, and cool as it ages; the soft card glows `glow.colour` over it.
function blastRing(ctx, ramp, { layer, glowLayer = null, at = [0, 0], start = 0, life = 0.17, from = 0.9, to = 2.3, hollow = 0.8, push = 0.4, lean = 0.4, lobes = 7, squash = 1, open = 0, breakAt = 0.33, seed = 1, bands, glow = { colour: 3, alpha: 0.3, reach: 0.3 }, order = 2 }) {
	const n = bands.length;
	const glsl = /* glsl */ `
		const int BANDS[${n}] = int[${n}](${bands.join(", ")});
		void draw() {
			float k = (uT - ${f(start)}) / ${f(life)};
			if (k < 0.0 || k >= 1.0) return;
			float g = ease3(k);
			vec2 q = P - ${v2(at)} - vec2(-${f(push)} * g, 0.0);
			q.y /= ${f(squash)};
			float r = length(q);
			float a = atan(q.y, q.x);
			// 1 on the side the blow goes on (the screen's left), -1 behind it.
			float side = -q.x / max(r, 1e-3);
			float bump = 0.1 * sin(a * ${f(lobes)} + ${f(seed * 1.7)}) + 0.16 * (vnoise(vec2(a * 2.6 + ${f(seed * 3.3)}, 1.0 + 2.0 * k)) - 0.5);
			float R = mix(${f(from)}, ${f(to)}, g) * (1.0 + bump) * (1.0 + 0.12 * ${f(lean)} * side);
			float hole = R * ${f(hollow)} * mix(${f(open)}, 1.0, smoothstep(0.0, 0.35, k)) * (1.0 - 0.45 * ${f(lean)} * max(side, 0.0));
			float d = max(r - R, hole - r);
			float x = clamp((r - hole) / max(R - hole, 1e-3), 0.0, 1.0);
			bool broken = vnoise(vec2(a * 5.5 + ${f(seed * 2.1)}, r * 2.6)) < (k - ${f(breakAt)}) / ${f(1 - breakAt)} * 1.15 - 0.25 * (1.0 - x);
#ifdef SOFT
			if (broken) return;
			add(uRamp[${glow.colour}], ${f(glow.alpha)} * (1.0 - k) * pow(max(1.0 - max(d, 0.0) / ${f(glow.reach)}, 0.0), 2.0));
#else
			if (d > 0.0 || broken) return;
			float h = (1.0 - x) * 0.75 + (1.0 - k) * 0.55;
			put(BANDS[clamp(int(floor((1.3 - h) / 1.3 * ${f(n)})), 0, ${n - 1})]);
#endif
		}
	`;
	return piece(ctx, { ramp, layer, glow: glowLayer, glsl, order });
}

// A hit's impact flash, at `at`, on frames 0 and 1 (the hitstop holds frame 0): a hard round star `radius` studs
// across its points, its middle half in the hottest band, and `count` long thin rays out to `reach` studs round
// it; both are gone by about 0.07 s. The reference's plain Attack opens on a white-gold burst about the foe's
// size; this is its pixel-art frame.
function impactFlash(ctx, ramp, { layer = "burst", at = [0, 0], start = -0.008, hold = 0.03, radius = 1.3, spikes = 8, sharp = 3, inner = 0.42, phase = 12, reach = 2.7, count = 10, width = 0.14, alt = 0.42, seed = 4, core = [5, 5, 4, 3], rayBands = [5, 4, 3, 2], glow = 4 }) {
	return [
		rays(ctx, ramp, { layer, glowLayer: "glow", at, count, reach, alt, width, start, grow: 0.012, lag: 0.006, hold: hold - 0.008, fade: 0.05, phase: phase + 7, seed, rim: -1, bands: rayBands, order: 5, glow: { colour: glow, alpha: 0.3, reach: 0.5 } }),
		burst(ctx, ramp, { layer, glowLayer: "glow", at, start, grow: 0.008, hold, fade: 0.035, radius, inner, spikes, sharp, alt: 0.4, phase, rim: -1, core: 0.5, bands: core, order: 6, glow: { colour: glow, alpha: 0.35, reach: 1.0 } }),
	];
}

// A blow landing, at the contact (the target's middle): the hero's hit on a foe (and a counter), drawn for a blow
// toward the screen's left. It is as tall as the foe and more from its first frame, as the reference's plain Attack is:
// - frames 0 and 1 (the hitstop holds frame 0): the impact flash, a near-white star 2.7 studs across with ten thin
//   rays 5 studs across, gone by 0.07 s;
// - to about 0.2 s, the body: 26 fat capsule sparks (pills 1 to 3 art pixels thick and 5 to 12 long) burst out
//   of it, most of them along the blow, 2 to 4 studs past the contact, hot at their heads with dark edges that
//   hold them off the stage; they slow hard and hang, shorten and go out; a shockwave of broken arcs 4 pixels
//   thick runs out to 5 studs across; a few sparks fly wide;
// - then the tail: four embers drop, skid on the ground and go out by 0.29 s.
// Its glow is a soft bloom 5.6 studs across and light on the ground under it (1.8 studs below the contact, at the
// feet). Its colours are `element`'s (HIT_RAMPS: steel for the fighter's blade, arrow, arcane, holy, fire, or
// gold). With `foe`, a foe's blow on a hero instead (hit_foe).
export function createHitSpark(ctx, { foe = false, element = "gold" } = {}) {
	if (foe) return createHitFoe(ctx);
	const ramp = hitRamp(element);
	const N = 26;
	const FLOOR = -1.75;
	return assemble(ramp, [
		pool(ctx, ramp, { layer: "glow", at: [-0.5, -1.8], radius: 2.8, colour: 2, alpha: 0.3, start: 0, grow: 0.015, hold: 0.05, fade: 0.24 }),
		pool(ctx, ramp, { layer: "glow", at: [-0.5, 0], radius: 2.8, squash: 1, colour: 3, alpha: 0.34, start: 0, grow: 0.01, hold: 0.03, fade: 0.17 }),
		...impactFlash(ctx, ramp, { radius: 1.5, inner: 0.3, sharp: 4, reach: 2.8, count: 10, width: 0.2, phase: 12, seed: 4 }),
		blastRing(ctx, ramp, { layer: "burst", glowLayer: "glow", start: 0.006, life: 0.2, from: 1.0, to: 2.3, hollow: 0.8, push: 0.45, lean: 0.4, lobes: 7, breakAt: 0.42, seed: 5, bands: [5, 4, 3, 2], glow: { colour: 3, alpha: 0.3, reach: 0.4 }, order: 2 }),
		capsules(ctx, ramp, {
			layer: "burst",
			glowLayer: "glow",
			count: N,
			seed: 2,
			extra: `const int N = ${N};`,
			spawn: /* glsl */ `
				${thrown(0.62, 0.5)}
				o = dir * mix(0.3, 1.1, s.y) + vec2(-dir.y, dir.x) * (s.w - 0.5) * 0.5;
				v = dir * mix(10.0, 34.0, r.y);
				birth = 0.015 * r.z;
				life = mix(0.13, 0.22, r.w);
				size = s.x < 0.45 ? 3.0 : s.x < 0.9 ? 2.0 : 1.0;
			`,
			drag: 7,
			gravity: [0, -10],
			stretch: 0.35,
			len: [3, 9],
			core: [2, 3, 4],
			edge: [0, 1, 2],
			heat: [1, 0.2],
			floor: FLOOR,
			glow: { colour: 2, alpha: 0.3, reach: 2 },
		}),
		capsules(ctx, ramp, {
			layer: "burst",
			glowLayer: "glow",
			count: 8,
			seed: 11,
			spawn: /* glsl */ `
				float a = (fi + 0.6 * r.x) / 8.0 * TAU + 0.4;
				vec2 dir = vec2(cos(a), sin(a));
				o = dir * 0.4;
				v = dir * mix(12.0, 19.0, r.y);
				birth = 0.006 + 0.01 * r.z;
				life = mix(0.13, 0.19, r.w);
				size = s.x < 0.5 ? 2.0 : 1.0;
			`,
			drag: 7,
			gravity: [0, -8],
			stretch: 0.5,
			len: [3, 8],
			core: [2, 3, 4],
			edge: [0, 1, 2],
			heat: [1, 0.2],
			floor: FLOOR,
			glow: { colour: 2, alpha: 0.25, reach: 1.5 },
		}),
		capsules(ctx, ramp, {
			layer: "burst",
			glowLayer: "glow",
			count: 4,
			seed: 7,
			spawn: /* glsl */ `
				float a = 1.8 + 1.5 * (fi + r.x) / 4.0;
				o = vec2(cos(a), sin(a)) * 0.9;
				v = vec2(cos(a) * mix(3.5, 6.0, r.y), mix(2.0, 4.0, r.z));
				birth = 0.035 + 0.008 * fi;
				life = 0.27 + 0.01 * fi;
				size = 2.0;
			`,
			drag: 1.5,
			gravity: [0, -16],
			stretch: 0.4,
			len: [2, 4],
			core: [1, 2, 3],
			edge: [0, 1, 2],
			heat: [1, 0.1],
			flicker: 0.4,
			floor: FLOOR,
			glow: { colour: 1, alpha: 0.3, reach: 1.5 },
		}),
	]);
}

// A foe's blow on a hero, at the contact (hit_foe), drawn for a blow toward the screen's left like every
// directional book (the game mirrors it, as a foe's): the reference's orange-red spray, as tall as the hero. A cream
// and gold impact flash with thin rays on frames 0 and 1; then 26 fat pills burst out round it, more along the
// blow, gold-orange at their heads with dark red edges; 14 thin streaks shoot out round it and are gone by 0.14 s;
// a broken shockwave runs out; and five embers drop and go out by 0.27 s.
function createHitFoe(ctx) {
	const ramp = FOE_HIT;
	const N = 26;
	const S = 14;
	const FLOOR = -1.75;
	const glsl = /* glsl */ `
		const int N = ${S};
		void draw() {
			for (int i = 0; i < N; i++) {
				float fi = float(i);
				vec4 r = hash41(fi * 5.37 + 2.1);
				vec4 s = hash41(fi * 3.31 + 7.9);
				${thrown(1.0, 0.3)}
				float k = uT - 0.008 * r.z;
				float life = mix(0.1, 0.14, r.w);
				if (k < 0.0 || k >= life) continue;
				float u = k / life;
				float reach = mix(1.8, 2.8, r.y) * (1.0 - 0.45 * max(-dir.y, 0.0));
				// The head shoots out and slows; the tail follows it and catches it up as the streak dies.
				float head = 0.4 + (reach + 0.4) * (1.0 - exp(-9.0 * k)) / (1.0 - exp(-9.0 * life));
				float tail = max(head - reach * (1.0 - u) * mix(0.7, 1.0, r.x), 0.35 + 0.6 * u);
				if (tail >= head) continue;
				vec2 q = P;
				float along = dot(q, dir);
				float across = abs(q.x * dir.y - q.y * dir.x);
#ifdef SOFT
				float d = max(across, max(tail - along, along - head));
				add(uRamp[4], 0.3 * (1.0 - u) * pow(max(1.0 - max(d, 0.0) / 0.22, 0.0), 2.0));
#else
				if (along < tail || along > head) continue;
				float x = (head - along) / max(head - tail, 0.001);
				float hw = (x < 0.4 && u < 0.5 ? 0.95 : 0.55) * uSPP;
				if (across > hw) continue;
				float hot = 1.0 - x - 0.5 * u;
				put(hot > 0.7 ? 5 : hot > 0.45 ? 4 : hot > 0.2 ? 3 : hot > -0.1 ? 2 : 1);
#endif
			}
		}
	`;
	return assemble(ramp, [
		pool(ctx, ramp, { layer: "glow", at: [0.2, -1.8], radius: 2.6, colour: 3, alpha: 0.28, start: 0, grow: 0.015, hold: 0.04, fade: 0.22 }),
		pool(ctx, ramp, { layer: "glow", at: [-0.3, 0], radius: 2.6, squash: 1, colour: 4, alpha: 0.32, start: 0, grow: 0.01, hold: 0.03, fade: 0.16 }),
		...impactFlash(ctx, ramp, { radius: 1.2, spikes: 7, reach: 2.4, count: 9, width: 0.13, phase: 8, seed: 7, core: [6, 6, 5, 4], rayBands: [6, 5, 4, 3], glow: 5 }),
		blastRing(ctx, ramp, { layer: "burst", glowLayer: "glow", start: 0.006, life: 0.2, from: 0.95, to: 2.2, hollow: 0.8, push: 0.4, lean: 0.4, lobes: 6, breakAt: 0.42, seed: 3, bands: [5, 4, 3, 2], glow: { colour: 4, alpha: 0.28, reach: 0.4 }, order: 2 }),
		piece(ctx, { ramp, layer: "burst", glow: "glow", glsl, order: 3 }),
		capsules(ctx, ramp, {
			layer: "burst",
			glowLayer: "glow",
			count: N,
			seed: 9,
			extra: `const int N = ${N};`,
			spawn: /* glsl */ `
				${thrown(0.7, 0.45)}
				o = dir * mix(0.3, 1.1, s.y) + vec2(-dir.y, dir.x) * (s.w - 0.5) * 0.5;
				v = dir * mix(10.0, 32.0, r.y);
				birth = 0.015 * r.z;
				life = mix(0.13, 0.21, r.w);
				size = s.x < 0.45 ? 3.0 : s.x < 0.9 ? 2.0 : 1.0;
			`,
			drag: 7,
			gravity: [0, -10],
			stretch: 0.35,
			len: [3, 9],
			core: [3, 4, 5],
			edge: [1, 2, 3],
			heat: [1, 0.2],
			floor: FLOOR,
			glow: { colour: 3, alpha: 0.3, reach: 2 },
		}),
		capsules(ctx, ramp, {
			layer: "burst",
			glowLayer: "glow",
			count: 5,
			seed: 6,
			spawn: /* glsl */ `
				float a = 1.6 + 2.6 * (fi + r.x) / 5.0;
				o = vec2(cos(a), sin(a)) * mix(0.6, 1.0, r.y);
				v = vec2(cos(a) * mix(3.0, 5.0, r.z), mix(2.0, 4.0, r.w));
				birth = 0.035 + 0.008 * fi;
				life = 0.25 + 0.01 * fi;
				size = 2.0;
			`,
			drag: 2,
			gravity: [0, -14],
			stretch: 0.5,
			len: [2, 4],
			core: [2, 3, 4],
			edge: [1, 2, 3],
			heat: [1, 0.1],
			flicker: 0.4,
			floor: FLOOR,
			glow: { colour: 3, alpha: 0.3, reach: 1.5 },
		}),
	]);
}

// A Perfect hit's sharp spark layer (hit_crit), at the contact, drawn for a blow toward the screen's left; played
// with hit_spark and perfect_burst, so it is no second round star: on frames 0 and 1 (the Perfect's hitstop holds
// frame 0) sixteen long needles, every other one half as long, flash cream and gold 6.6 studs across and are gone
// by 0.07 s; 34 fat capsule sparks burst out along the blow to 3 to 5 studs, hang, arc down and skid on the
// ground (hit_spark's blast ring frames them); and six embers carry the tail, dropping and flickering out by 0.27 s.
export function createHitCrit(ctx) {
	const ramp = HIT;
	const N = 34;
	const FLOOR = -1.75;
	return assemble(ramp, [
		pool(ctx, ramp, { layer: "glow", at: [-0.8, -1.8], radius: 3.2, colour: 2, alpha: 0.32, start: 0, grow: 0.02, hold: 0.05, fade: 0.3 }),
		pool(ctx, ramp, { layer: "glow", at: [-0.6, 0], radius: 3.3, squash: 1, colour: 3, alpha: 0.34, start: 0, grow: 0.008, hold: 0.03, fade: 0.18 }),
		burst(ctx, ramp, { layer: "burst", glowLayer: "glow", start: -0.008, grow: 0.008, hold: 0.026, fade: 0.04, radius: 3.3, inner: 0.07, spikes: 16, sharp: 7, alt: 0.5, phase: 11, rim: -1, core: 0.16, bands: [5, 4, 3, 2], order: 5, glow: { colour: 4, alpha: 0.3, reach: 0.5 } }),
		burst(ctx, ramp, { layer: "burst", start: -0.008, grow: 0.008, hold: 0.03, fade: 0.035, radius: 1.0, inner: 0.55, spikes: 8, sharp: 2.5, alt: 0.35, phase: 33, rim: -1, core: 0.6, bands: [5, 5, 4], order: 6 }),
		capsules(ctx, ramp, {
			layer: "burst",
			glowLayer: "glow",
			count: N,
			seed: 21,
			extra: `const int N = ${N};`,
			spawn: /* glsl */ `
				${thrown(0.6, 0.6)}
				o = dir * mix(0.4, 1.4, s.y) + vec2(-dir.y, dir.x) * (s.w - 0.5) * 0.7;
				v = dir * mix(14.0, 42.0, r.y);
				birth = 0.015 * r.z;
				life = mix(0.14, 0.22, r.w);
				size = s.x < 0.45 ? 3.0 : s.x < 0.9 ? 2.0 : 1.0;
			`,
			drag: 6.5,
			gravity: [0, -12],
			stretch: 0.35,
			len: [3, 10],
			core: [2, 3, 4],
			edge: [0, 1, 2],
			heat: [1, 0.15],
			floor: FLOOR,
			glow: { colour: 2, alpha: 0.3, reach: 2 },
		}),
		capsules(ctx, ramp, {
			layer: "burst",
			glowLayer: "glow",
			count: 6,
			seed: 23,
			spawn: /* glsl */ `
				float a = 1.7 + 1.9 * (fi + r.x) / 6.0;
				o = vec2(cos(a), sin(a)) * mix(1.2, 1.8, r.y);
				v = vec2(cos(a) * mix(4.0, 7.0, r.z), mix(3.0, 5.5, r.w));
				birth = 0.035 + 0.006 * fi;
				life = mix(0.21, 0.23, s.x);
				size = 2.0;
			`,
			drag: 1.5,
			gravity: [0, -14],
			stretch: 0.4,
			len: [2, 4],
			core: [1, 2, 3],
			edge: [0, 1, 2],
			heat: [1, 0],
			flicker: 0.35,
			floor: FLOOR,
			glow: { colour: 1, alpha: 0.3, reach: 1.5 },
		}),
	]);
}

// The parry's moment: a white flash, a cross glint with a smaller one turned 45 degrees,
// a ring and radial sparks, at the contact between the blades.
export function createParryFlash(ctx) {
	const ramp = PARRY;
	return assemble(ramp, [
		ring(ctx, ramp, { layer: "flash", glowLayer: "glow", start: 0.01, life: 0.37, from: 0.3, to: 1.55, width: 0.2, widthEnd: 0.05, bands: [5, 4, 3, 2], breakup: 0.45, seed: 5, glow: { colour: 3, alpha: 0.5, reach: 0.4 } }),
		sparkBurst(ctx, ramp, { layer: "flash", glowLayer: "glow", count: 16, seed: 6, start: 0.01, speed: [6, 10], life: [0.15, 0.3], drag: 5, colours: [2, 3, 4, 5], glow: { colour: 3, alpha: 0.4, reach: 2 } }),
		burst(ctx, ramp, { layer: "flash", glowLayer: "glow", start: 0, grow: 0.02, hold: 0.02, fade: 0.06, radius: 0.42, inner: 1, spikes: 4, sharp: 1, alt: 0, rim: -1, core: 0.6, bands: [5, 4], glow: { colour: 4, alpha: 0.8, reach: 0.9 } }),
		glint(ctx, ramp, { layer: "flash", glowLayer: "glow", start: 0, grow: 0.03, hold: 0.07, fade: 0.34, reach: 1.7, pinch: 0.52, phase: 0, rim: -1, core: 0.4, bands: [5, 5, 4, 3], order: 5, glow: { colour: 4, alpha: 0.6, reach: 0.5 } }),
		glint(ctx, ramp, { layer: "flash", start: 0.012, grow: 0.03, hold: 0.04, fade: 0.18, reach: 0.9, pinch: 0.55, phase: 45, rim: -1, bands: [5, 4, 3], order: 4 }),
	]);
}

// A Perfect timing: a small sharp gold star that turns as it flares, at the point the game names.
export function createPerfectGlint(ctx) {
	const ramp = GOLD;
	return assemble(ramp, [
		glint(ctx, ramp, { layer: "glint", glowLayer: "glow", start: 0, grow: 0.04, hold: 0.06, fade: 0.19, reach: 0.5, pinch: 0.5, phase: 0, spin: 0, rim: 1, bands: [5, 4, 3], glow: { colour: 4, alpha: 0.6, reach: 0.4 } }),
		sparkBurst(ctx, ramp, { layer: "glint", count: 4, seed: 7, start: 0.03, speed: [2.5, 3.5], life: [0.12, 0.2], drag: 4, colours: [3, 4, 5], shape: "dot", size: 0, turn: Math.PI / 4 }),
	]);
}

// An enemy's wind-up glint (the tell before its blow): white and gold light with no dark rim, 0 deep gold, 1 gold,
// 2 light gold, 3 pale cream (0.93 luma), 4 white (the star's middle at its peak only).
const GLEAM = [
	[214, 146, 50],
	[248, 196, 90],
	[255, 226, 150],
	[255, 240, 204],
	[255, 252, 242],
];

// An enemy's wind-up glint, the tell before its blow. The game plays it at the foe's middle (its anchor), so it is
// drawn where the goblin holds its club raised behind its head in the wind-up pose: `at` studs from the middle,
// toward the back (the screen's right before the game mirrors it for a foe) and up. A glint of light runs up the
// handle from `from` to the club's head over 0.08 s; there a sharp four-point star pops, its level rays 2.6 studs
// across and its upright ones 2, hairlines to their tips, with a small diagonal cross turning inside it and a white
// middle 3 pixels across; it holds, pulses once and shrinks to a point by 0.34 s. Its glow is a soft halo at alpha 0.3.
export function createGlint(ctx, { at = [0.8, 1.95], from = [-0.1, 0.85] } = {}) {
	const ramp = GLEAM;
	const glsl = /* glsl */ `
		const vec2 AT = ${v2(at)};
		const vec2 FROM = ${v2(from)};
		// A thin lens along x of half-length L and half-width W at its middle, tapering hard to its tips: <= 0 inside;
		// u is how far along it (0 middle, 1 tip).
		float lens(vec2 q, float L, float W, out float u) {
			u = abs(q.x) / L;
			if (u >= 1.0) return 1.0;
			return abs(q.y) - max(W * pow(1.0 - u, 2.0), 0.55 * uSPP);
		}
		// The star at time t: its size (0 to 1, a pulse at its peak) and how far it has cooled (0 to 1).
		float starSize(float t, out float cool) {
			float k = t - 0.07;
			cool = clamp((k - 0.13) / 0.14, 0.0, 1.0);
			if (k < 0.0 || cool >= 1.0) return 0.0;
			float grow = ease3(clamp(k / 0.05, 0.0, 1.0));
			float pulse = 1.0 + 0.12 * sin(clamp((k - 0.05) / 0.09, 0.0, 1.0) * PI);
			return grow * pulse * (1.0 - 0.85 * cool * cool);
		}
		void draw() {
			float cool;
			float g = starSize(uT, cool);
			vec2 q = P - AT;
			float u1, u2, u3, u4;
			float d = 1e3;
			float u = 1.0;
			if (g > 0.0) {
				float dh = lens(q, 1.3 * g, 0.17 * g, u1);
				float dv = lens(q.yx, 1.0 * g, 0.14 * g, u2);
				vec2 qd = rot(-0.6 - 1.2 * uT) * q;
				float dx = min(lens(qd, 0.5 * g, 0.08 * g, u3), lens(qd.yx, 0.5 * g, 0.08 * g, u4));
				float dc = length(q) - 0.17 * g;
				d = min(min(dh, dv), min(dx, dc));
				u = clamp(length(q) / (1.3 * g), 0.0, 1.0);
			}
			// The glint running up the handle before the star: a small cross that slides from FROM to AT.
			float run = (uT + 0.004) / 0.08;
			if (run >= 0.0 && run < 1.0) {
				vec2 c = mix(FROM, AT, ease3(run));
				vec2 qr = P - c;
				float ua, ub;
				float dr = min(lens(qr, 0.4, 0.09, ua), lens(qr.yx, 0.3, 0.09, ub));
				if (dr < d) {
					d = dr;
					u = 0.35 + 0.65 * clamp(length(qr) / 0.34, 0.0, 1.0);
				}
			}
#ifdef SOFT
			float halo = g * (1.0 - cool);
			float r = length(q);
			add(uRamp[2], 0.3 * halo * pow(max(1.0 - r / (1.0 + 0.4 * g), 0.0), 2.0));
			if (d < 0.0) add(uRamp[3], 0.25 * (1.0 - cool));
#else
			if (d > 0.0) return;
			float h = u * 1.25 + 0.6 * cool;
			put(h < 0.12 && cool < 0.4 ? 4 : h < 0.32 ? 3 : h < 0.6 ? 2 : h < 0.9 ? 1 : 0);
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "glint", glow: "glow", glsl, order: 5 })]);
}

// A knife striking home: a little metal spark, at the contact.
export function createKnifeHit(ctx) {
	const ramp = SPARK;
	return assemble(ramp, [
		burst(ctx, ramp, { layer: "spark", start: 0, grow: 0.02, hold: 0.03, fade: 0.16, radius: 0.45, inner: 0.36, spikes: 8, sharp: 2.2, alt: 0.5, phase: 0, rim: 1, core: 0.4, bands: [5, 5, 4, 3] }),
		sparkBurst(ctx, ramp, { layer: "spark", count: 7, seed: 8, speed: [3, 5.5], life: [0.12, 0.21], drag: 6, gravity: [0, -10], colours: [3, 4, 5], spread: 0.55, turn: 0 }),
	]);
}

// The shield of Break, a heater shield about 1.2 studs wide, cut into fan shards round a point near its
// middle. Its outline, then the rim points that cut it (the outline with the long edges halved).
const SHIELD = [
	[-0.84, 0.87],
	[0.84, 0.87],
	[0.84, 0.0],
	[0.53, -0.64],
	[0.0, -1.09],
	[-0.53, -0.64],
	[-0.84, 0.0],
];
const CUT = [0.06, 0.1];
function rimPoints() {
	const out = [];
	SHIELD.forEach((p, i) => {
		const q = SHIELD[(i + 1) % SHIELD.length];
		out.push(p);
		const long = Math.hypot(q[0] - p[0], q[1] - p[1]) > 1.2;
		if (long) out.push([(p[0] + q[0]) / 2 + 0.05 * (i % 2 ? 1 : -1), (p[1] + q[1]) / 2]);
	});
	return out;
}

// The shield bursting into shards round the point `cut`: each shard is a triangle of the shield (`shards`, a
// list of [a, b, c]). The shield shows whole until `burstAt`, while cracks run from `cut` to each point of
// `rim`; then each shard flies out from `cut` at `speed` studs a second (drag `drag`), lifted by `lift` and
// falling by `fall`, turns by up to `turn` and shrinks away by `gone` seconds. `outline` is the shield's
// outline. Colours: 0 rim, 1 shade, 2 glass, 3 sheen, 4 cracks, 5 and 6 the gold rim. The gold rim runs
// `bands` studs in from the outline, the sheen is a band `sheenAt` [middle, half-width] along up-right,
// and the glass below `shadeBelow` is in shade.
function shatter(ctx, ramp, { outline, rim, shards, cut, burstAt, speed = [2.6, 4.6], drag = 2.2, lift = 1.2, fall = 11, turn = 16, gone = 0.62, bands = [0.1, 0.21], sheenAt = [0.25, 0.12], shadeBelow = -0.35, layer, glowLayer = null, order = 2 }) {
	const vecs = (list) => list.map(v2).join(", ");
	const n = rim.length;
	const m = shards.length;
	const glsl = /* glsl */ `
		const vec2 SH[${outline.length}] = vec2[${outline.length}](${vecs(outline)});
		const vec2 RIM[${n}] = vec2[${n}](${vecs(rim)});
		const vec2 TA[${m}] = vec2[${m}](${vecs(shards.map((s) => s[0]))});
		const vec2 TB[${m}] = vec2[${m}](${vecs(shards.map((s) => s[1]))});
		const vec2 TC[${m}] = vec2[${m}](${vecs(shards.map((s) => s[2]))});
		const vec2 CUT = ${v2(cut)};
		float sdShield(vec2 p) {
			float d = dot(p - SH[0], p - SH[0]);
			float s = 1.0;
			for (int i = 0, j = ${outline.length - 1}; i < ${outline.length}; j = i, i++) {
				vec2 e = SH[j] - SH[i];
				vec2 w = p - SH[i];
				vec2 b = w - e * clamp(dot(w, e) / dot(e, e), 0.0, 1.0);
				d = min(d, dot(b, b));
				bvec3 c = bvec3(p.y >= SH[i].y, p.y < SH[j].y, e.x * w.y > e.y * w.x);
				if (all(c) || all(not(c))) s *= -1.0;
			}
			return s * sqrt(d);
		}
		// Shard i now: its middle (xy), turn (z) and scale (w); w <= 0 once it is gone.
		vec4 shard(int i) {
			vec2 m = (TA[i] + TB[i] + TC[i]) / 3.0;
			float k = uT - ${f(burstAt)};
			if (k <= 0.0) return vec4(m, 0.0, 1.0);
			vec4 r = hash41(float(i) * 4.7 + 3.0);
			vec2 out_ = normalize(m - CUT + 0.0001);
			float speed = mix(${f(speed[0])}, ${f(speed[1])}, r.x);
			float e = exp(-${f(drag)} * k);
			vec2 pos = m + out_ * speed * (1.0 - e) / ${f(drag)} + vec2(0.0, ${f(lift)}) * (1.0 - e) / ${f(drag)} + vec2(0.0, -${f(fall)}) * (k / ${f(drag)} - (1.0 - e) / (${f(drag)} * ${f(drag)}));
			float turn = (r.y - 0.5) * ${f(turn)} * (1.0 - e) / ${f(drag)};
			float scale = 1.0 - smoothstep(0.25, ${f(gone - burstAt)}, k * mix(0.85, 1.1, r.z));
			return vec4(pos, turn, scale);
		}
		// The shard that holds p (-1 for none) and p in the unbroken shield's frame.
		int shardAt(vec2 p, out vec2 home, out float edge) {
			int hit = -1;
			for (int i = 0; i < ${m}; i++) {
				vec4 s = shard(i);
				if (s.w <= 0.02) continue;
				vec2 m = (TA[i] + TB[i] + TC[i]) / 3.0;
				vec2 q = rot(-s.z) * (p - s.xy) / s.w;
				float d = sdTri(q, TA[i] - m, TB[i] - m, TC[i] - m);
				if (d <= 0.0) {
					hit = i;
					home = q + m;
					edge = -d * s.w;
				}
			}
			return hit;
		}
		void draw() {
			vec2 home;
			float edge;
#ifdef SOFT
			float k = uT - ${f(burstAt)};
			if (shardAt(P, home, edge) >= 0) add(uRamp[3], 0.06 + 0.3 * (1.0 - clamp(k / 0.3, 0.0, 1.0)));
#else
			int i = shardAt(P, home, edge);
			if (i < 0) return;
			vec2 h2;
			float e2;
			if (shardAt(P + vec2(uSPP, 0.0), h2, e2) < 0 || shardAt(P - vec2(uSPP, 0.0), h2, e2) < 0 || shardAt(P + vec2(0.0, uSPP), h2, e2) < 0 || shardAt(P - vec2(0.0, uSPP), h2, e2) < 0) {
				put(0);
				return;
			}
			float inside = -sdShield(home);
			// Cracks from the cut point draw on before the burst.
			float k = uT - ${f(burstAt)};
			if (k < 0.0) {
				float grow = clamp(uT / ${f(burstAt * 0.85)}, 0.0, 1.0);
				for (int j = 0; j < ${n}; j++) {
					if (sdSeg(home, CUT, mix(CUT, RIM[j], grow)) < 0.6 * uSPP) {
						put(4);
						return;
					}
				}
			}
			if (inside < ${f(bands[0])}) { put(6); return; }
			if (inside < ${f(bands[1])}) { put(5); return; }
			// A broken edge catches the light.
			if (k > 0.0 && edge < 1.2 * uSPP) { put(3); return; }
			float sheen = dot(home, vec2(0.6, 0.8));
			put(abs(sheen - ${f(sheenAt[0])}) < ${f(sheenAt[1])} ? 3 : home.y < ${f(shadeBelow)} ? 1 : 2);
#endif
		}
	`;
	return piece(ctx, { ramp, layer, glow: glowLayer, glsl, order });
}

// The Break: the shield shows, cracks from its middle, and bursts into shards that tumble out and fall,
// with a white flash, a gold ring and sparkles. The origin is the shield's middle (the target's middle).
export function createBreakShatter(ctx, { burstAt = 0.07 } = {}) {
	const ramp = BREAK;
	const rim = rimPoints();
	const shards = rim.map((a, i) => [CUT, a, rim[(i + 1) % rim.length]]);
	return assemble(ramp, [
		shatter(ctx, ramp, { outline: SHIELD, rim, shards, cut: CUT, burstAt, layer: "shards", glowLayer: "glow" }),
		burst(ctx, ramp, { layer: "flash", glowLayer: "glow", start: burstAt - 0.01, grow: 0.025, hold: 0.025, fade: 0.08, radius: 0.9, inner: 0.4, spikes: 8, sharp: 4, alt: 0.4, phase: 22.5, rim: -1, core: 0.5, bands: [4, 3], order: 4, glow: { colour: 4, alpha: 0.75, reach: 0.9 } }),
		ring(ctx, ramp, { layer: "flash", glowLayer: "glow", start: burstAt, life: 0.34, from: 0.45, to: 1.9, width: 0.2, widthEnd: 0.05, bands: [4, 5, 5, 6], breakup: 0.5, seed: 4, order: 1, glow: { colour: 5, alpha: 0.5, reach: 0.4 } }),
		particles(ctx, {
			ramp,
			layer: "flash",
			count: 10,
			seed: 6,
			spawn: /* glsl */ `
				float a = (fi + r.x) / 10.0 * TAU;
				o = vec2(cos(a), sin(a)) * mix(0.3, 0.8, r.y);
				v = vec2(cos(a), sin(a)) * mix(1.5, 3.5, r.z);
				birth = ${f(burstAt)} + 0.03 + 0.12 * r.w;
				life = mix(0.15, 0.3, s.x);
				size = 1.0 + floor(s.y * 1.99);
			`,
			drag: 3,
			shape: "star",
			twinkle: 40,
			colours: [5, 4],
			heat: [1, 0],
		}),
	]);
}

// A shield hit short of Break: a few small fragments chip off with a spark, at the target's middle.
export function createShieldChip(ctx) {
	const ramp = BREAK;
	return assemble(ramp, [
		burst(ctx, ramp, { layer: "chip", start: 0, grow: 0.02, hold: 0.02, fade: 0.1, radius: 0.36, inner: 0.35, spikes: 6, sharp: 4, alt: 0.4, phase: 0, rim: -1, core: 0.5, bands: [4, 3, 2] }),
		particles(ctx, {
			ramp,
			layer: "chip",
			count: 6,
			seed: 3,
			spawn: /* glsl */ `
				float a = 0.4 + (fi + 0.6 * r.x) / 6.0 * 2.4;
				o = vec2(cos(a), sin(a)) * 0.12;
				v = vec2(cos(a), sin(a)) * mix(1.8, 3.0, r.y) + vec2(0.0, 0.8);
				birth = 0.01 + 0.02 * r.z;
				life = mix(0.24, 0.32, r.w);
				size = 1.0 + floor(s.x * 1.5);
			`,
			drag: 2,
			gravity: [0, -14],
			shape: "diamond",
			outline: 0,
			colours: [2, 3, 5],
			heat: [1, 0.2],
		}),
	]);
}

// Dust for a dodge, at the dodger's feet where the dodge starts: a puff kicked forward and up, and the
// afterimage of the body leaping back to the right.
export function createDodgeDust(ctx) {
	const ramp = DUST;
	return assemble(ramp, [
		streaks(ctx, ramp, { layer: "dust", at: [1.3, 1.5], toward: 1, start: 0, length: 1.9, sweep: 0.06, hold: 0.04, fade: 0.2, band: 0, lines: 6, spread: 2.2, seed: 3, rim: -1, bands: [5, 6], lineBands: [6, 5] }),
		puffs(ctx, ramp, { layer: "dust", at: [0.05, 0.14], count: 9, seed: 2, spread: [0.4, 0.05], r0: 0.14, r1: 0.32, drift: [-0.8, 0.08], rise: 0.35, ground: 0.3, start: 0, stagger: 0.06, life: 0.33, colours: [-1, 2, 3, 4] }),
	]);
}

// A goblin pushing off to run toward the screen's left (the game mirrors it, as a foe's), one shot on the goblin.
// Its origin is the goblin's middle, where the battle plays its cues, 1.8 studs over the feet: a low wedge of the
// road's dust kicked back from the feet, which grows and thins away by 0.25 s, and four pebbles.
export function createGoblinDust(ctx, { feet = -1.8 } = {}) {
	const ramp = ROAD;
	return assemble(ramp, [
		puffs(ctx, ramp, { layer: "dust", at: [0.2, feet + 0.14], count: 12, seed: 5, spread: [0.3, 0.05], r0: 0.12, r1: 0.3, drift: [2.3, 0.05], rise: 0.45, start: -0.004, stagger: 0.05, life: 0.24, wear: 0.4, colours: [-1, 0, 1, 2] }),
		puffs(ctx, ramp, { layer: "dust", at: [0.0, feet + 0.1], count: 6, seed: 9, spread: [0.25, 0.03], r0: 0.08, r1: 0.18, drift: [0.9, 0.02], rise: 0.14, ground: 0.4, start: 0.0, stagger: 0.04, life: 0.22, wear: 0.4, colours: [-1, 0, 1, 2] }),
		particles(ctx, {
			ramp,
			layer: "dust",
			count: 4,
			seed: 3,
			spawn: /* glsl */ `
				o = vec2(0.1 + 0.2 * r.x, ${f(feet + 0.08)});
				v = vec2(mix(2.0, 4.2, r.y), mix(2.4, 4.0, r.z));
				birth = 0.02 * fi;
				life = mix(0.2, 0.26, r.w);
				size = 0.0;
			`,
			gravity: [0, -30],
			shape: "dot",
			colours: [3],
			heat: [1, 0],
			order: 3,
		}),
	]);
}

// An enemy defeated, as the reference shows it: a white pop, then a cloud of lilac puffs over its body that breaks
// away, and gold sparkles that rise and twinkle out. The origin is the enemy's feet.
export function createKoPoof(ctx, { height = 1.4 } = {}) {
	const ramp = POOF;
	return assemble(ramp, [
		puffs(ctx, ramp, { layer: "poof", at: [0, height], count: 12, seed: 3, spread: [0.7, 0.95], r0: 0.22, r1: 0.52, drift: [0, 0.2], rise: 0.5, start: 0.01, stagger: 0.16, life: 0.38, colours: [0, 2, 3, 4] }),
		burst(ctx, ramp, { layer: "poof", start: 0, grow: 0.025, hold: 0.02, fade: 0.08, at: [0, height], radius: 0.9, inner: 1, spikes: 4, sharp: 1, alt: 0, rim: -1, core: 0.7, bands: [4, 3], order: 0 }),
		particles(ctx, {
			ramp,
			layer: "poof",
			count: 14,
			seed: 7,
			spawn: /* glsl */ `
				float a = (fi + r.x) / 14.0 * TAU;
				o = vec2(0.0, ${f(height)}) + vec2(cos(a) * 0.7, sin(a) * 1.0) * mix(0.3, 1.0, r.y);
				v = vec2(cos(a) * mix(0.6, 1.6, r.z), mix(1.0, 2.6, s.z));
				birth = 0.06 + 0.3 * r.w;
				life = mix(0.2, 0.34, s.x);
				size = 1.0 + floor(s.y * 2.5);
			`,
			drag: 2,
			shape: "star",
			twinkle: 36,
			colours: [5, 6, 4],
			heat: [1, 0],
			order: 4,
		}),
	]);
}

// A throwing knife, spinning: one turn anticlockwise over `period` (the tip goes over the top toward the
// screen's left, where the hero throws). The origin is the knife's middle, which the game moves.
export function createKnife(ctx, { period = 0.24 } = {}) {
	const ramp = KNIFE;
	const glsl = /* glsl */ `
		// The knife lying along +x: blade to the tip at x = 0.7, guard at 0, grip and pommel behind.
		// Returns <= 0 inside; part: 0 blade, 1 guard, 2 grip, 3 pommel.
		float knife(vec2 q, out int part) {
			float blade = sdTri(q, vec2(0.05, 0.11), vec2(0.05, -0.11), vec2(0.7, 0.0));
			float guard = sdBox(q - vec2(0.0, 0.0), vec2(0.05, 0.18));
			float grip = sdBox(q - vec2(-0.2, 0.0), vec2(0.15, 0.05));
			float pommel = length(q - vec2(-0.39, 0.0)) - 0.07;
			float d = blade;
			part = 0;
			if (guard < d) { d = guard; part = 1; }
			if (grip < d) { d = grip; part = 2; }
			if (pommel < d) { d = pommel; part = 3; }
			return d;
		}
		float turnAt(float t) { return TAU * t / ${f(period)}; }
		void draw() {
			float a = turnAt(uT);
			vec2 q = rot(-a) * P;
			int part;
#ifdef SOFT
			add(uRamp[3], 0.25 * pow(max(1.0 - max(knife(q, part), 0.0) / 0.25, 0.0), 2.0));
#else
			float d = knife(q, part);
			if (d > 0.0) {
				// Its outline lies outside it, so the thin blade keeps its colours.
				int p2;
				if (knife(rot(-a) * (P + vec2(uSPP, 0.0)), p2) <= 0.0 || knife(rot(-a) * (P - vec2(uSPP, 0.0)), p2) <= 0.0 || knife(rot(-a) * (P + vec2(0.0, uSPP)), p2) <= 0.0 || knife(rot(-a) * (P - vec2(0.0, uSPP)), p2) <= 0.0) {
					put(0);
					return;
				}
				// The tip's path just behind it: a faint arc of its spin.
				float r = length(P);
				float behind = mod(a - atan(P.y, P.x), TAU);
				if (abs(r - 0.78) < 0.55 * uSPP && behind > 0.35 && behind < 1.0) put(1);
				return;
			}
			if (part == 0) put(q.y > 0.03 ? 3 : 2);
			else if (part == 1 || part == 3) put(5);
			else put(4);
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "knife", glow: "glow", glsl })]);
}

// The battle, dialled up: a heavy hit, the big parry, the big Break and a runner's speed lines.

// A heavy hit (the weakness hit), at the contact, for a blow toward the screen's left; it plays with hit_spark, so
// it adds weight rather than a second copy:
// - frames 0 and 1 (its hitstop holds frame 0): seven thick tapered rays 6.8 studs across round a hot core, cream
//   only there, gone by 0.08 s;
// - to about 0.2 s: a second, wider blast ring 6.6 studs across that runs out just after hit_spark's, cooler
//   (gold to deep orange) and heavier along the blow; heavy 3-pixel capsule sparks flung along the blow, arcing
//   down and skidding on the ground; dark dust knocked out of the target along the blow and chips of it;
// - then three embers and the thinning dust, gone by 0.32 s. Light falls on the ground under it (the glow's
//   pool, 1.8 studs below the contact, at the feet). Its colours are `element`'s, as hit_spark's.
export function createHitHeavy(ctx, { element = "gold" } = {}) {
	const ramp = hitRamp(element);
	const N = 18;
	const FLOOR = -1.75;
	return assemble(ramp, [
		pool(ctx, ramp, { layer: "glow", at: [-0.6, -1.8], radius: 3.2, colour: 2, alpha: 0.32, start: 0, grow: 0.02, hold: 0.05, fade: 0.3 }),
		pool(ctx, ramp, { layer: "glow", at: [-0.6, 0], radius: 3.3, squash: 1, colour: 3, alpha: 0.32, start: 0, grow: 0.01, hold: 0.03, fade: 0.18 }),
		puffs(ctx, ramp, { layer: "burst", at: [-0.6, -0.1], count: 14, seed: 6, spread: [0.35, 0.4], r0: 0.12, r1: 0.34, drift: [-3.2, 0.25], rise: 0.25, start: 0.03, stagger: 0.05, life: 0.27, wear: 0.4, colours: [-1, 6, 7, 7], order: 1 }),
		blastRing(ctx, ramp, { layer: "burst", glowLayer: "glow", start: 0.022, life: 0.2, from: 1.4, to: 3.3, hollow: 0.84, open: 0.6, push: 0.7, lean: 0.55, lobes: 5, seed: 8, bands: [4, 3, 2, 1], glow: { colour: 2, alpha: 0.28, reach: 0.4 }, order: 2 }),
		capsules(ctx, ramp, {
			layer: "burst",
			glowLayer: "glow",
			count: N,
			seed: 12,
			extra: `const int N = ${N};`,
			spawn: /* glsl */ `
				${thrown(0.7, 0.7)}
				o = dir * mix(0.4, 1.2, s.y) + vec2(-dir.y, dir.x) * (s.w - 0.5) * 0.5;
				v = dir * mix(12.0, 30.0, r.y);
				birth = 0.015 * r.z;
				life = mix(0.18, 0.28, r.w);
				size = s.x < 0.6 ? 3.0 : 2.0;
			`,
			drag: 5,
			gravity: [0, -22],
			stretch: 0.4,
			len: [3, 10],
			floor: FLOOR,
			core: [2, 3, 4],
			edge: [0, 1, 2],
			heat: [1, 0.15],
			glow: { colour: 2, alpha: 0.3, reach: 2 },
		}),
		particles(ctx, {
			ramp,
			layer: "burst",
			count: 7,
			seed: 14,
			spawn: /* glsl */ `
				float a = 2.3 + 1.6 * (fi + r.x) / 7.0;
				o = vec2(cos(a), sin(a)) * 0.6;
				v = vec2(cos(a), sin(a)) * mix(6.0, 10.0, r.y) + vec2(-2.0, 3.0);
				birth = 0.02 + 0.01 * r.z;
				life = mix(0.24, 0.3, r.w);
				size = s.x < 0.5 ? 1.0 : 0.0;
			`,
			drag: 1.5,
			gravity: [0, -30],
			shape: "diamond",
			colours: [6],
			heat: [1, 0],
			order: 2,
		}),
		capsules(ctx, ramp, {
			layer: "burst",
			glowLayer: "glow",
			count: 3,
			seed: 19,
			spawn: /* glsl */ `
				float a = 1.9 + 1.2 * (fi + r.x) / 3.0;
				o = vec2(cos(a), sin(a)) * 1.2;
				v = vec2(cos(a) * mix(3.0, 5.0, r.y), mix(2.0, 3.5, r.z));
				birth = 0.04 + 0.01 * fi;
				life = 0.27 + 0.01 * fi;
				size = 2.0;
			`,
			drag: 1.5,
			gravity: [0, -14],
			stretch: 0.4,
			len: [2, 4],
			core: [1, 2, 3],
			edge: [0, 1, 2],
			heat: [1, 0.1],
			flicker: 0.3,
			floor: FLOOR,
			glow: { colour: 1, alpha: 0.3, reach: 1.5 },
		}),
		rays(ctx, ramp, { layer: "burst", glowLayer: "glow", count: 7, reach: 3.4, alt: 0.35, width: 0.34, start: -0.008, grow: 0.012, lag: 0.004, hold: 0.026, fade: 0.05, phase: 8, seed: 3, rim: -1, bands: [5, 4, 3, 2], order: 5, glow: { colour: 3, alpha: 0.3, reach: 0.5 } }),
		burst(ctx, ramp, { layer: "burst", glowLayer: "glow", start: -0.008, grow: 0.008, hold: 0.03, fade: 0.04, radius: 1.5, inner: 0.5, spikes: 10, sharp: 2.5, alt: 0.4, phase: 25, rim: -1, core: 0.55, bands: [5, 5, 4, 3], order: 6, glow: { colour: 4, alpha: 0.35, reach: 1.0 } }),
	]);
}

// The parry, dialled up, at the contact between the blades: a white-gold flash, a great cross of light with
// a smaller one turned 45 degrees, two rings that snap out, sparks flung round and gold embers that fall.
export function createParryBurst(ctx) {
	const ramp = PERFECT;
	return assemble(ramp, [
		ring(ctx, ramp, { layer: "flash", glowLayer: "glow", start: 0.01, life: 0.36, from: 0.4, to: 2.55, width: 0.32, widthEnd: 0.06, rim: 1, rimOut: true, bands: [6, 5, 4, 3], breakup: 0.45, seed: 9, order: 1, glow: { colour: 4, alpha: 0.5, reach: 0.45 } }),
		ring(ctx, ramp, { layer: "flash", start: 0.06, life: 0.28, from: 0.3, to: 1.7, width: 0.14, widthEnd: 0.04, bands: [5, 4, 3], breakup: 0.5, seed: 10, order: 1 }),
		sparkBurst(ctx, ramp, { layer: "flash", glowLayer: "glow", count: 26, seed: 14, start: 0.01, speed: [8, 14], life: [0.14, 0.3], drag: 5, colours: [3, 4, 5, 6], glow: { colour: 4, alpha: 0.4, reach: 2 } }),
		particles(ctx, {
			ramp,
			layer: "flash",
			glowLayer: "glow",
			count: 14,
			seed: 15,
			spawn: /* glsl */ `
				float a = r.x * TAU;
				o = vec2(cos(a), sin(a)) * mix(0.2, 0.6, r.y);
				v = vec2(cos(a), sin(a)) * mix(2.5, 5.5, r.z) + vec2(0.0, 2.5);
				birth = 0.03 + 0.06 * r.w;
				life = mix(0.3, 0.45, s.x);
				size = floor(s.y * 1.99);
			`,
			drag: 2.5,
			gravity: [0, -12],
			shape: "plus",
			twinkle: 30,
			colours: [1, 2, 3, 4],
			heat: [1, 0],
			order: 2,
			glow: { colour: 3, alpha: 0.35, reach: 1.5 },
		}),
		burst(ctx, ramp, { layer: "flash", glowLayer: "glow", start: 0, grow: 0.02, hold: 0.03, fade: 0.07, radius: 0.8, inner: 1, spikes: 4, sharp: 1, alt: 0, rim: -1, core: 0.6, bands: [6, 5], order: 3, glow: { colour: 5, alpha: 0.85, reach: 1.0 } }),
		glint(ctx, ramp, { layer: "flash", glowLayer: "glow", start: 0, grow: 0.03, hold: 0.09, fade: 0.33, reach: 2.75, pinch: 0.45, phase: 0, rim: -1, core: 0.4, bands: [6, 6, 5, 4, 3], order: 5, glow: { colour: 5, alpha: 0.65, reach: 0.55 } }),
		glint(ctx, ramp, { layer: "flash", start: 0.012, grow: 0.03, hold: 0.05, fade: 0.2, reach: 1.5, pinch: 0.5, phase: 45, rim: -1, bands: [6, 5, 4], order: 4 }),
	]);
}

// The big Break's shield: Break's shield 1.5 times as large, its rim cut every 0.9 studs or so, and each
// fan wedge split across a jagged line into a shard round the cut point and two beyond it.
function bigShield(grow = 1.5) {
	const outline = SHIELD.map(([x, y]) => [x * grow, y * grow]);
	const cut = [CUT[0] * grow, CUT[1] * grow];
	const rim = [];
	outline.forEach((p, i) => {
		const q = outline[(i + 1) % outline.length];
		const pieces = Math.max(1, Math.round(Math.hypot(q[0] - p[0], q[1] - p[1]) / 0.9));
		for (let k = 0; k < pieces; k++) {
			const t = k / pieces + (k > 0 ? 0.05 * Math.sin(i * 7.1 + k * 3.3) : 0);
			rim.push([p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t]);
		}
	});
	const split = rim.map((p, i) => {
		const t = 0.42 + 0.14 * Math.sin(i * 2.3 + 0.7);
		return [cut[0] + (p[0] - cut[0]) * t, cut[1] + (p[1] - cut[1]) * t];
	});
	const shards = rim.flatMap((a, i) => {
		const j = (i + 1) % rim.length;
		return [
			[cut, split[i], split[j]],
			[split[i], a, rim[j]],
			[split[i], rim[j], split[j]],
		];
	});
	return { outline, cut, rim, shards };
}

// The Break, dialled up, at the target's middle: a larger shield cracks and bursts into 27 shards that spin
// out and fall, ten light rays and a white flash shoot out, a white-cyan shockwave and a thinner ring run
// out, and sparkles and bits of glass are flung round.
export function createBreakBurst(ctx, { burstAt = 0.09 } = {}) {
	const ramp = SHATTER;
	return assemble(ramp, [
		shatter(ctx, ramp, { ...bigShield(), burstAt, speed: [4.0, 8.0], drag: 2.2, lift: 2.0, fall: 13, turn: 24, gone: 0.68, bands: [0.15, 0.32], sheenAt: [0.38, 0.18], shadeBelow: -0.52, layer: "shards", glowLayer: "glow" }),
		rays(ctx, ramp, { layer: "flash", glowLayer: "glow", count: 10, reach: 3.4, alt: 0.35, width: 0.2, start: burstAt, grow: 0.04, hold: 0.05, fade: 0.2, phase: 18, seed: 5, rim: 1, bands: [4, 7, 3, 2], order: 1, glow: { colour: 7, alpha: 0.5, reach: 0.5 } }),
		ring(ctx, ramp, { layer: "flash", glowLayer: "glow", start: burstAt, life: 0.36, from: 0.8, to: 4.0, width: 0.55, widthEnd: 0.1, rim: 1, rimOut: true, bands: [4, 7, 3, 2], breakup: 0.45, seed: 11, order: 1, glow: { colour: 7, alpha: 0.55, reach: 0.5 } }),
		ring(ctx, ramp, { layer: "flash", start: burstAt + 0.05, life: 0.3, from: 0.6, to: 2.9, width: 0.22, widthEnd: 0.05, bands: [7, 3, 2], breakup: 0.5, seed: 12, order: 1 }),
		particles(ctx, {
			ramp,
			layer: "flash",
			glowLayer: "glow",
			count: 18,
			seed: 16,
			spawn: /* glsl */ `
				float a = (fi + r.x) / 18.0 * TAU;
				o = vec2(cos(a), sin(a)) * mix(0.5, 1.2, r.y);
				v = vec2(cos(a), sin(a)) * mix(2.0, 5.0, r.z);
				birth = ${f(burstAt)} + 0.03 + 0.15 * r.w;
				life = mix(0.16, 0.3, s.x);
				size = 1.0 + floor(s.y * 1.99);
			`,
			drag: 3,
			shape: "star",
			twinkle: 40,
			colours: [3, 7, 4],
			heat: [1, 0],
			order: 3,
			glow: { colour: 7, alpha: 0.4, reach: 2 },
		}),
		particles(ctx, {
			ramp,
			layer: "flash",
			count: 22,
			seed: 18,
			spawn: /* glsl */ `
				float a = r.x * TAU;
				o = vec2(cos(a), sin(a)) * mix(0.3, 1.0, r.y);
				v = vec2(cos(a), sin(a)) * mix(4.0, 9.0, r.z) + vec2(0.0, 2.0);
				birth = ${f(burstAt)} + 0.01 * r.w;
				life = mix(0.22, 0.4, s.x);
				size = floor(s.y * 1.99);
			`,
			drag: 2.5,
			gravity: [0, -14],
			shape: "diamond",
			outline: 0,
			colours: [2, 3, 4],
			heat: [1, 0.2],
			order: 3,
		}),
		burst(ctx, ramp, { layer: "flash", glowLayer: "glow", start: burstAt - 0.01, grow: 0.02, hold: 0.03, fade: 0.1, radius: 1.6, inner: 0.5, spikes: 10, sharp: 3, alt: 0.4, phase: 18, rim: -1, core: 0.55, bands: [4, 4, 7, 3], order: 4, glow: { colour: 7, alpha: 0.8, reach: 1.1 } }),
	]);
}

// Speed behind a runner going toward the screen's left, on a loop of `period` seconds, at its feet: white
// speed lines stream back from its body to the right and thin away, and dust kicked up at its feet rolls
// back after them, with a few pebbles.
export function createSpeedLines(ctx, { period = 0.4, height = 2.5, count = 14 } = {}) {
	const ramp = SPEED;
	const glsl = /* glsl */ `
		void draw() {
			for (int i = 0; i < ${count}; i++) {
				float fi = float(i);
				vec4 r = hash41(fi * 3.91 + 1.7);
				// Its age on the loop, 0 to 1: it shows for the first 85 percent.
				float u = fract(uT / ${f(period)} + r.x);
				if (u > 0.85) continue;
				float y = mix(0.25, ${f(height)}, (fi + 0.5 + 0.4 * (r.y - 0.5)) / ${f(count)});
				if (abs(P.y - y) >= (r.w > 0.7 ? 1.0 : 0.5) * uSPP) continue;
				float len = mix(1.2, 2.6, r.z) * (1.0 - u / 0.85);
				float x0 = 0.45 + 0.3 * r.w + u * 4.2;
				if (P.x < x0 || P.x > x0 + len) continue;
				float along = (P.x - x0) / max(len, 1e-3);
				put(u < 0.35 ? (along < 0.6 ? 0 : 1) : u < 0.65 ? 1 : 2);
				return;
			}
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "lines", glsl, order: 2 }),
		puffs(ctx, ramp, { layer: "lines", at: [0.35, 0.12], count: 8, seed: 3, spread: [0.25, 0.04], r0: 0.12, r1: 0.36, drift: [1.8, 0.05], rise: 0.28, start: 0, stagger: period, life: period * 0.8, period, wear: 0.4, colours: [-1, 3, 4, 5], order: 1 }),
		particles(ctx, {
			ramp,
			layer: "lines",
			count: 6,
			seed: 9,
			period,
			spawn: /* glsl */ `
				o = vec2(0.3 + 0.3 * r.x, 0.1);
				v = vec2(mix(2.0, 4.0, r.y), mix(1.2, 2.6, r.z));
				birth = fi / 6.0 * ${f(period)};
				life = ${f(period * 0.6)};
				size = 0.0;
			`,
			gravity: [0, -14],
			shape: "dot",
			colours: [3, 4],
			heat: [1, 0],
			order: 3,
		}),
	]);
}
