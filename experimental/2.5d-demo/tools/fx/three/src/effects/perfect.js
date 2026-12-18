import { assemble, f, piece, v2 } from "../flat.js";
import { rng } from "../rng.js";

// The timing judgements' books: what a Perfect, a parry, a dodge and a Break look
// like where they land, and the ring under whoever acts. Each judgement has one shape and one colour, in one
// language for the battle's effects: tapered calligraphic crescents, capsule embers thrown one way with gravity,
// and light on the floor.
//
// Each of the three timing judgements reads at the same scale (6 to 8 studs, larger than both fighters) and by its
// own colour and shape: the Perfect gold crescents, the parry a white-cyan ring, the dodge blue wind.
//
//   Perfect: a gold four-point star held on its first two frames, two gold crescents that sweep out to 7 studs
//            across as they grow, a few hot streaks along the blow and gold embers shed round the crescents
//            (perfect_burst), hot needles at the contact (kind "crit", made for hit_crit), a gold ring and pool of
//            light on the floor (perfect_ring_floor).
//   Parry:   a white-cyan X of crossed blades with electric crackle (parry_flash); a small white core for two
//            frames inside a shock ring, outlined in deep blue, that is there from the first frame and runs out round
//            both fighters to 7 studs by 0.1 s, a dome where the floor cuts it, with splinters of light and a needle
//            spray (parry_burst); its ring on the floor (parry_ring_floor).
//   Dodge:   tall crescents of blue wind swept along the leap, speed streaks and ice glints where the dodger
//            stood (dodge_dust); ground dust kicked toward the attacker and skid marks at its feet (dodge_dust_feet).
//   Break:   cracks of light, then large glass shards that burst apart, tumble, fall and bounce (break_shatter),
//            with gold crescents, ember streaks and a crack of light (break_burst); a shield hit short of it
//            cracks and throws glass chips (shield_chip). Neither draws a whole shield: the foe's mark is that.
//
// Heat (highlights cap near 0.77 luma): white or hot cream only in a core of an art pixel or two or in a first frame;
// light is saturated gold, orange or cyan; no light shape carries a dark rim (matter does: shards and dust). The books
// that land on a hit are drawn so that their first frame reads well held, since a hitstop (FxLibrary.slow(0)) freezes
// it.
//
// effects/index.js names two effects of this file, perfectBurst and perfectRingFloor; the family's other
// books pick their drawing with the option `kind` (KINDS and FLOOR_KINDS below).

const RAD = Math.PI / 180;
const fl = (list) => list.map(f).join(", ");
const ints = (list) => `int[${list.length}](${list.join(", ")})`;

// The Perfect's light: ash red, orange, deep gold, gold, light gold, cream, and a hot cream that only a first
// frame's core takes.
const PERFECT_LIGHT = [
	[150, 44, 18],
	[226, 102, 30],
	[246, 154, 40],
	[255, 198, 70],
	[255, 224, 120],
	[255, 240, 170],
	[255, 250, 222],
];

// The parry: deep blue, blue, cyan, pale cyan, ice, and white (the core and the ring's leading edge in its first
// frames only). No gold: gold is the Perfect's.
const PARRY_LIGHT = [
	[30, 64, 168],
	[44, 128, 226],
	[72, 186, 250],
	[150, 222, 255],
	[208, 242, 255],
	[255, 255, 255],
];

// The Break's light: PERFECT_LIGHT's golds.
const BREAK_LIGHT = PERFECT_LIGHT;

// The Break's glass: navy rim, deep blue, blue, pale blue, white glint, then the shield's gold rim (5 gold, 6
// deep gold) and a cold flash (7).
const GLASS_SHIELD = [
	[26, 30, 78],
	[52, 82, 172],
	[96, 148, 236],
	[176, 214, 255],
	[246, 252, 255],
	[255, 210, 92],
	[190, 122, 38],
	[128, 196, 255],
];

// Dust on the battle's ground, lit from the sun up and to the left: skid and underside, shadow, body, light,
// highlight; then the dodge's own light, the wind's ice, sky blue and blue.
const DUST_KICK = [
	[86, 66, 52],
	[128, 104, 82],
	[172, 150, 120],
	[212, 196, 164],
	[238, 228, 204],
	[206, 236, 255],
	[112, 180, 250],
	[52, 110, 216],
];

// The floor ring of a Perfect: ash, orange, deep gold, gold, light gold (no white: it is light on the ground).
const FLOOR_GOLD = [
	[168, 66, 20],
	[230, 112, 32],
	[248, 160, 44],
	[255, 202, 76],
	[255, 230, 140],
];

// The parry's ring on the floor: deep blue, blue, cyan, pale cyan, ice (light on the ground, as FLOOR_GOLD).
const FLOOR_CYAN = [
	[30, 64, 168],
	[44, 128, 226],
	[72, 186, 250],
	[150, 222, 255],
	[208, 242, 255],
];

// The ring under whoever acts: deep gold, gold, light gold, pale gold.
const TURN_GOLD = [
	[176, 108, 26],
	[232, 168, 52],
	[255, 208, 96],
	[255, 228, 150],
];

// ---------------------------------------------------------------------------------------------------------
// Light shapes. Each takes a ramp, its layer and, with glowLayer, a soft card for its glow on the glow book.

// Tapered crescents: each arc in `list` is { at, start, life, from, to (radius, studs), angle (its middle,
// degrees, 0 toward the screen's right, anticlockwise), span (degrees), sweep (degrees it turns as it grows),
// width and widthEnd (art pixels at its thickest, at birth and at death), draw (seconds to draw on to its full
// span), breakAt (the share of its life when it starts to break into dashes), seed, squash (up and down; 1 on
// the screen's plane), bands: [core, body, edge, tip] ramp indices, cool: the index each band cools to }. The
// floor (`ground`, studs) cuts every arc.
// An arc 2.5 art pixels thick or more has a core 1 art pixel wide on its middle line, its body inside it and
// its edge outside; a thinner one is its body, and its tips its tip colour.
function crescents(ctx, ramp, { layer, glowLayer = null, list, order = 2, ground = -1e3, glow = { colour: 2, alpha: 0.5, reach: 0.45 } }) {
	const n = list.length;
	const arcs = list.map((a) => ({ squash: 1, draw: 0.04, breakAt: 0.55, seed: 1, widthEnd: 1, sweep: 0, ...a }));
	const P2 = (key) => `vec2[${n}](${arcs.map((a) => v2(a[key])).join(", ")})`;
	const B = (i) => `ivec4[${n}](${arcs.map((a) => `ivec4(${a.bands[i].join(", ")})`).join(", ")})`;
	const L = (key) => `float[${n}](${fl(arcs.map((a) => a[key]))})`;
	const glsl = /* glsl */ `
		const vec2 AT[${n}] = ${P2("at")};
		const float START[${n}] = ${L("start")};
		const float LIFE[${n}] = ${L("life")};
		const float FROM[${n}] = ${L("from")};
		const float TO[${n}] = ${L("to")};
		const float MID[${n}] = float[${n}](${fl(arcs.map((a) => a.angle * RAD))});
		const float SPAN[${n}] = float[${n}](${fl(arcs.map((a) => a.span * RAD))});
		const float SWEEP[${n}] = float[${n}](${fl(arcs.map((a) => a.sweep * RAD))});
		const float W0[${n}] = ${L("width")};
		const float W1[${n}] = ${L("widthEnd")};
		const float DRAW[${n}] = ${L("draw")};
		const float BRK[${n}] = ${L("breakAt")};
		const float SEED[${n}] = ${L("seed")};
		const float SQ[${n}] = ${L("squash")};
		const ivec4 HOT[${n}] = ${B(0)};
		const ivec4 COOL[${n}] = ${B(1)};
		// Arc i at p: the distance outside it (<= 0 inside), its thickness here (art pixels; 0 off its span),
		// the signed distance from its middle line (studs, + outward), its age (0 to 1) and whether a gap
		// breaks it here.
		float arc(int i, vec2 p, out float w, out float d, out float k, out bool gap) {
			k = (uT - START[i]) / LIFE[i];
			w = 0.0;
			d = 1e3;
			gap = false;
			if (k < 0.0 || k >= 1.0) return 1e3;
			float g = ease3(k);
			float R = mix(FROM[i], TO[i], g);
			float mid = MID[i] + SWEEP[i] * g;
			float half_ = 0.5 * SPAN[i] * mix(0.5, 1.0, ease3((uT - START[i]) / max(DRAW[i], 1e-3)));
			vec2 q = p - AT[i];
			q.y /= SQ[i];
			float r = length(q);
			d = (r - R) * SQ[i];
			float da = mod(atan(q.y, q.x) - mid + PI, TAU) - PI;
			float u = da / half_;
			if (abs(u) >= 1.0) return 1e3;
			// Thickest a little ahead of its middle, toward the way it sweeps; it thins to hairline points.
			float s = sign(SWEEP[i] + 1e-4);
			float tap = pow(max(1.0 - u * u, 0.0), 1.1) * (1.0 + 0.22 * u * s);
			w = mix(W0[i], W1[i], smoothstep(0.1, 1.0, k)) * tap;
			if (k > BRK[i]) {
				float e = (k - BRK[i]) / (1.0 - BRK[i]);
				float cut = vnoise(vec2(u * 6.0 + SEED[i] * 3.7, SEED[i] * 9.1));
				gap = cut < e * 1.2 - 0.05;
			}
			if (w < 0.6 || gap) return 1e3;
			return abs(r - R) - 0.5 * w * uSPP;
		}
		void draw() {
			if (P.y < ${f(ground)}) return;
			for (int i = 0; i < ${n}; i++) {
				float w;
				float d;
				float k;
				bool gap;
				float e = arc(i, P, w, d, k, gap);
#ifdef SOFT
				if (w <= 0.0 || gap) continue;
				float o = max(abs(d) - 0.5 * w * uSPP, 0.0);
				add(uRamp[${glow.colour}], ${f(glow.alpha)} * (1.0 - k * k) * min(w / 2.0, 1.0) * pow(max(1.0 - o / ${f(glow.reach)}, 0.0), 2.0));
#else
				if (e > 0.0) continue;
				ivec4 b = k < 0.62 ? HOT[i] : COOL[i];
				if (w < 1.7) put(b.w);
				else if (w >= 2.5 && abs(d) < 0.5 * uSPP) put(b.x);
				else if (d > 0.0) put(b.z);
				else put(b.y);
#endif
			}
		}
	`;
	return piece(ctx, { ramp, layer, glow: glowLayer, glsl, order });
}

// Capsule embers: `count` streaks from round `at` (radius `ring` [min, max] studs), thrown at `angle` +- half
// of `cone` degrees (a share `stray` of them anywhere), `speed` [min, max] studs a second, slowed by `drag`
// and pulled by `gravity`, born over `birth` [min, max] and living `life` [min, max] seconds. A streak runs
// back from its head along its motion, `stretch` studs for each stud a second, `len` [min, max] art pixels,
// 1 art pixel thick (or a capsule 2 thick, for a share `big` of them, its hot colour down its middle). Its
// colour runs from `colours`[0] (the head, when young) to the last (the tail, when old); in its last fifth it
// flickers out. The floor (`ground`, studs) hides what falls under it.
function embers(ctx, ramp, e) {
	const s = { at: [0, 0], ring: [0.05, 0.25], angle: 180, cone: 120, stray: 0, speed: [6, 12], drag: 3, gravity: [0, -12], birth: [0, 0.02], life: [0.2, 0.4], stretch: 0.03, len: [1, 6], big: 0.3, seed: 1, order: 3, ground: -1e3, glow: { colour: 1, alpha: 0.45, reach: 0.35 }, ...e };
	const cols = s.colours;
	const glsl = /* glsl */ `
		const int COLS[${cols.length}] = ${ints(cols)};
		int colourAt(float h) { return COLS[clamp(int(floor(h * ${f(cols.length)})), 0, ${cols.length - 1})]; }
		void draw() {
			if (P.y < ${f(s.ground)}) return;
			for (int i = 0; i < ${s.count}; i++) {
				float fi = float(i);
				vec4 r = hash41(fi * 7.31 + ${f(s.seed * 13.7)});
				vec4 q = hash41(fi * 3.17 + ${f(s.seed * 5.3 + 11.0)});
				float birth = mix(${f(s.birth[0])}, ${f(s.birth[1])}, r.x);
				float life = mix(${f(s.life[0])}, ${f(s.life[1])}, r.y);
				float age = uT - birth;
				if (age < 0.0 || age >= life) continue;
				float u = age / life;
				float a = ${f(s.angle * RAD)} + (r.z - 0.5) * ${f(s.cone * RAD)};
				if (q.w < ${f(s.stray)}) a = q.z * TAU;
				vec2 dir0 = vec2(cos(a), sin(a));
				float sp = mix(${f(s.speed[0])}, ${f(s.speed[1])}, pow(r.w, 0.8));
				vec2 o = ${v2(s.at)} + dir0 * mix(${f(s.ring[0])}, ${f(s.ring[1])}, q.x);
				vec2 v = dir0 * sp;
				float ex = exp(-${f(s.drag)} * age);
				vec2 pos = o + v * (1.0 - ex) / ${f(s.drag)} + ${v2(s.gravity)} * (age / ${f(s.drag)} - (1.0 - ex) / ${f(s.drag * s.drag)});
				vec2 vel = v * ex + ${v2(s.gravity)} * (1.0 - ex) / ${f(s.drag)};
				float spd = length(vel);
				vec2 dir = spd > 1e-3 ? vel / spd : dir0;
				float len = clamp(spd * ${f(s.stretch)}, ${f(s.len[0])} * uSPP, ${f(s.len[1])} * uSPP) * (1.0 - 0.45 * u);
				// A streak never trails back past the point it left.
				len = min(len, length(pos - o) + 0.5 * uSPP);
				bool big = q.y < ${f(s.big)};
				float rad = (big && u < 0.7 ? 0.9 : 0.52) * uSPP;
				float dd = sdSeg(P, pos, pos - dir * len);
#ifdef SOFT
				add(uRamp[${s.glow.colour}], ${f(s.glow.alpha)} * (1.0 - u * u) * pow(max(1.0 - dd / ${f(s.glow.reach)}, 0.0), 2.0));
#else
				if (u > 0.8 && fract(age * 24.0 + r.x) < 0.45) continue;
				if (dd < rad) {
					float along = clamp(dot(pos - P, dir) / max(len, 1e-4), 0.0, 1.0);
					float h = along * 0.55 + u * 0.75 - (big && dd < 0.45 * uSPP ? 0.3 : 0.0);
					put(colourAt(clamp(h, 0.0, 0.999)));
				}
#endif
			}
		}
	`;
	return piece(ctx, { ramp, layer: s.layer, glow: s.glowLayer ?? null, glsl, order: s.order });
}

// Twinkles: small four-point stars that flare and shrink, each { at, start, life, reach (art pixels) }; their
// middle `colours`[0], arms [1], tips [2].
function twinkles(ctx, ramp, { layer, glowLayer = null, list, colours, order = 4, glow = { colour: 3, alpha: 0.5, reach: 0.3 } }) {
	const n = list.length;
	const glsl = /* glsl */ `
		const vec2 AT[${n}] = vec2[${n}](${list.map((t) => v2(t.at)).join(", ")});
		const float START[${n}] = float[${n}](${fl(list.map((t) => t.start))});
		const float LIFE[${n}] = float[${n}](${fl(list.map((t) => t.life))});
		const float REACH[${n}] = float[${n}](${fl(list.map((t) => t.reach))});
		void draw() {
			for (int i = 0; i < ${n}; i++) {
				float k = (uT - START[i]) / LIFE[i];
				if (k < 0.0 || k >= 1.0) continue;
				float env = k < 0.25 ? ease3(k / 0.25) : 1.0 - smoothstep(0.25, 1.0, k);
				float m = floor(REACH[i] * env + 0.5);
#ifdef SOFT
				add(uRamp[${glow.colour}], ${f(glow.alpha)} * env * pow(max(1.0 - length(P - AT[i]) / (${f(glow.reach)} + m * uSPP), 0.0), 2.0));
#else
				if (m < 1.0) continue;
				vec2 c = cellsFrom(AT[i]);
				vec2 a = abs(c);
				bool arm = (a.x == 0.0 && a.y <= m) || (a.y == 0.0 && a.x <= m);
				if (!arm && !(m >= 3.0 && a.x + a.y <= 1.0)) continue;
				float t = max(a.x, a.y) / m;
				put(t < 0.2 ? ${colours[0]} : t < 0.7 ? ${colours[1]} : ${colours[2]});
#endif
			}
		}
	`;
	return piece(ctx, { ramp, layer, glow: glowLayer, glsl, order });
}

// A hit's flash at `at`, a pixel stamp: a four-point star with arms `arms` [across, up] art pixels long round
// a diamond middle `core` art pixels in reach, whole for `hold` seconds from `start`, then shrinking away over
// `fade`. `bands` [hot, core, arm, tip]: the hot colour takes only its middle pixel, and only while it holds.
function flash(ctx, ramp, { layer, glowLayer = null, at = [0, 0], start = 0, hold = 0.03, fade = 0.06, arms = [7, 4], core = 2, bands, order = 5, glow = { colour: 4, alpha: 0.6, reach: 0.6 } }) {
	const glsl = /* glsl */ `
		void draw() {
			float k = uT - ${f(start)};
			if (k < 0.0) return;
			float e = clamp((k - ${f(hold)}) / ${f(fade)}, 0.0, 1.0);
			if (e >= 1.0) return;
#ifdef SOFT
			float r = length((P - ${v2(at)}) / vec2(1.0, 0.75));
			add(uRamp[${glow.colour}], ${f(glow.alpha)} * (1.0 - e) * pow(max(1.0 - r / ${f(glow.reach)}, 0.0), 2.0));
#else
			vec2 c = abs(cellsFrom(${v2(at)}));
			float h = floor(${f(arms[0])} * (1.0 - 0.7 * e) + 0.5);
			float v = floor(${f(arms[1])} * (1.0 - 0.7 * e) + 0.5);
			float m = e < 0.5 ? ${f(core)} : max(${f(core)} - 1.0, 0.0);
			if (c.x + c.y <= m) {
				put(c.x + c.y == 0.0 && e <= 0.0 ? ${bands[0]} : ${bands[1]});
				return;
			}
			if (c.y == 0.0 && c.x <= h) put(c.x < h * 0.5 ? ${bands[2]} : ${bands[3]});
			else if (c.x == 0.0 && c.y <= v) put(c.y < v * 0.5 ? ${bands[2]} : ${bands[3]});
			else if (e <= 0.0 && c.x + c.y == m + 1.0 && min(c.x, c.y) >= 1.0) put(${bands[3]});
#endif
		}
	`;
	return piece(ctx, { ramp, layer, glow: glowLayer, glsl, order });
}

// A four-point lens star at `at`, the Perfect's hard core: arms `reach` [across, up] studs from its middle,
// pinched to points (`pinch` under 1), whole for `hold` seconds (the Perfect's hitstop holds its first frame, and
// the second shows it too), then drawing in over `fade`. Hot cream only in its middle on the first frame, then
// cream, light gold, gold to the tips; its glow a gold bloom that goes with it. A plus, not the parry's X.
function goldStar(ctx, ramp, { layer, glowLayer, at = [0, 0], reach = [1.7, 1.1], pinch = 0.55, hold = 0.045, fade = 0.06, order = 5 }) {
	const glsl = /* glsl */ `
		void draw() {
			if (uT > ${f(hold + fade)}) return;
			float e = clamp((uT - ${f(hold)}) / ${f(fade)}, 0.0, 1.0);
			vec2 q = P - ${v2(at)};
#ifdef SOFT
			add(uRamp[3], 0.5 * (1.0 - 0.7 * e) * pow(max(1.0 - length(q / vec2(1.3, 1.0)) / 1.5, 0.0), 1.7));
#else
			vec2 a = abs(q) / (${v2(reach)} * mix(1.0, 0.4, e));
			float v = pow(a.x, ${f(pinch)}) + pow(a.y, ${f(pinch)});
			if (v > 1.0) return;
			if (e <= 0.0) put(v < 0.22 ? 6 : v < 0.5 ? 5 : v < 0.78 ? 4 : 3);
			else put(v < 0.4 ? 5 : v < 0.7 ? 4 : 3);
#endif
		}
	`;
	return piece(ctx, { ramp, layer, glow: glowLayer, glsl, order });
}

// ---------------------------------------------------------------------------------------------------------
// The Perfect.

// The Perfect's two crescents (studs round the target's middle): the great one sweeps round the blow's side,
// the small one answers it on the far side, inside it, so their tips never run side by side.
const PERFECT_ARCS = [
	{ at: [0.05, 0.25], start: 0, life: 0.36, from: 1.0, to: 3.55, angle: 172, span: 205, sweep: 40, width: 5.0, widthEnd: 1.4, draw: 0.07, breakAt: 0.5, seed: 3, bands: [[5, 3, 2, 2], [4, 3, 2, 2]] },
	{ at: [0.4, 0.35], start: 0.04, life: 0.29, from: 0.6, to: 2.5, angle: 352, span: 100, sweep: 44, width: 3.8, widthEnd: 1.1, draw: 0.04, breakAt: 0.42, seed: 7, bands: [[5, 3, 2, 2], [4, 3, 2, 2]] },
];
// The floor under the target's middle, in the Perfect's studs.
const PERFECT_GROUND = -1.8;

// Where a crescent's tips stand when it has grown (studs), for the twinkles that flash there as it breaks.
function arcTips({ at, to, angle, span, sweep }) {
	return [-1, 1].map((s) => {
		const a = (angle + sweep + (s * span) / 2) * RAD;
		return [at[0] + Math.cos(a) * to, at[1] + Math.sin(a) * to];
	});
}

// A Perfect beat's hit, at the target's middle, drawn for a blow toward the screen's left. Frame 0, held by
// the Perfect's hitstop, is a small cream flash (1.2 studs across, its hot middle a few art pixels) with the
// great crescent's first stroke. Then the two gold crescents spring out and sweep a third of a turn as they
// grow (to 5.5 studs across), thin to hairlines and break into dashes, a twinkle flashing at each tip as it
// goes; orange capsule embers burst out along the blow in a 125 degree cone, past the crescents, slow in the
// air and fall; a few hang and drift down to half a second. hit_crit, played with it, is the hot needles at
// the contact in its first frames.
export function createPerfectBurst(ctx, { kind = "perfect", ...options } = {}) {
	if (kind !== "perfect") {
		const make = KINDS[kind];
		if (!make) throw new Error(`perfectBurst: no kind ${kind}`);
		return make(ctx, options);
	}
	const ramp = PERFECT_LIGHT;
	const [a0, a1] = arcTips(PERFECT_ARCS[0]);
	const [b0, b1] = arcTips(PERFECT_ARCS[1]);
	return assemble(ramp, [
		crescents(ctx, ramp, { layer: "burst", glowLayer: "glow", order: 2, ground: PERFECT_GROUND, glow: { colour: 2, alpha: 0.38, reach: 0.5 }, list: PERFECT_ARCS }),
		// The burst: thin hot streaks shot out along the blow from round the contact, past the crescents, gone
		// in a tenth of a second or so.
		embers(ctx, ramp, {
			layer: "burst",
			glowLayer: "glow",
			count: 6,
			seed: 5,
			at: [0, 0],
			ring: [0.5, 0.8],
			angle: 170,
			cone: 110,
			stray: 0.05,
			speed: [34, 46],
			drag: 3,
			gravity: [0, -6],
			birth: [0.0, 0.025],
			life: [0.06, 0.11],
			stretch: 0.05,
			len: [7, 15],
			big: 0.25,
			ground: PERFECT_GROUND,
			colours: [5, 4, 3, 3],
			glow: { colour: 2, alpha: 0.4, reach: 0.26 },
		}),
		// The embers: capsules shed round the crescents and the spray, spread wide, drifting out and falling.
		embers(ctx, ramp, {
			layer: "burst",
			glowLayer: "glow",
			count: 16,
			seed: 17,
			at: [0, 0.2],
			ring: [1.6, 3.5],
			angle: 168,
			cone: 210,
			stray: 0.1,
			speed: [2, 7],
			ground: PERFECT_GROUND,
			drag: 3,
			gravity: [0, -6],
			birth: [0.05, 0.15],
			life: [0.22, 0.4],
			stretch: 0.03,
			len: [3, 6],
			big: 0.85,
			colours: [5, 4, 3, 3, 2, 1],
			glow: { colour: 2, alpha: 0.5, reach: 0.36 },
		}),
		// The embers that hang where the spray thinned and drift down, flickering, to the end of the book.
		embers(ctx, ramp, {
			layer: "burst",
			glowLayer: "glow",
			count: 9,
			seed: 31,
			at: [-2.9, 0.6],
			ring: [0.3, 1.6],
			ground: PERFECT_GROUND,
			angle: 0,
			cone: 360,
			speed: [0.4, 1.4],
			drag: 1.2,
			gravity: [0, -2],
			birth: [0.14, 0.22],
			life: [0.34, 0.42],
			stretch: 0.02,
			len: [1, 2],
			big: 0.25,
			colours: [4, 3, 2, 1],
			glow: { colour: 1, alpha: 0.38, reach: 0.24 },
		}),
		twinkles(ctx, ramp, {
			layer: "burst",
			glowLayer: "glow",
			colours: [5, 3, 2],
			glow: { colour: 3, alpha: 0.45, reach: 0.25 },
			list: [
				{ at: a1, start: 0.17, life: 0.17, reach: 5 },
				{ at: b0, start: 0.13, life: 0.15, reach: 4 },
				{ at: a0, start: 0.21, life: 0.16, reach: 4 },
				{ at: b1, start: 0.17, life: 0.14, reach: 3 },
			],
		}),
		goldStar(ctx, ramp, { layer: "burst", glowLayer: "glow" }),
	]);
}

// The Perfect's hot needles at the contact, drawn for a blow toward the screen's left: from the first frame
// (which the hitstop holds) thin cream needles shoot out along the blow and are gone in a tenth of a second;
// short sparks ricochet wider, arc down and cool to orange and red; three or four linger as embers. It stays
// inside 1.8 studs of the contact, where perfect_burst's crescents and spray take over.
function createCritSpray(ctx) {
	const ramp = PERFECT_LIGHT;
	return assemble(ramp, [
		embers(ctx, ramp, {
			layer: "burst",
			glowLayer: "glow",
			count: 7,
			seed: 9,
			at: [0, 0],
			ring: [0.12, 0.3],
			angle: 174,
			cone: 64,
			speed: [13, 18],
			drag: 9,
			gravity: [0, 0],
			birth: [0.0, 0.012],
			life: [0.07, 0.11],
			stretch: 0.07,
			len: [5, 12],
			big: 0,
			colours: [5, 4, 3, 2],
			glow: { colour: 3, alpha: 0.45, reach: 0.25 },
		}),
		embers(ctx, ramp, {
			layer: "burst",
			glowLayer: "glow",
			count: 10,
			seed: 19,
			at: [0, 0],
			ring: [0.2, 0.4],
			angle: 168,
			cone: 150,
			stray: 0.12,
			speed: [6, 10],
			drag: 7,
			gravity: [0, -9],
			birth: [0.0, 0.03],
			life: [0.12, 0.2],
			stretch: 0.05,
			len: [2, 5],
			big: 0.3,
			colours: [5, 4, 3, 2, 1],
			glow: { colour: 2, alpha: 0.45, reach: 0.28 },
		}),
		embers(ctx, ramp, {
			layer: "burst",
			glowLayer: "glow",
			count: 5,
			seed: 21,
			at: [0, 0],
			ring: [0.3, 0.5],
			angle: 160,
			cone: 90,
			speed: [2.5, 4],
			drag: 3,
			gravity: [0, -6],
			birth: [0.05, 0.08],
			life: [0.27, 0.32],
			stretch: 0.02,
			len: [1, 2],
			big: 0,
			colours: [4, 3, 2, 1],
			glow: { colour: 2, alpha: 0.3, reach: 0.2 },
		}),
	]);
}

// ---------------------------------------------------------------------------------------------------------
// The parry, drawn for a blow from the screen's left: the books' origin is the parrier's middle (1.8 studs over
// its feet) and the blades meet at CLANG, toward the attacker. Its shape is a ring, as the Perfect's is a pair of
// crescents and the dodge's a sweep of wind: the parry's force throws a white-cyan shock ring out round both
// fighters (7 studs across; the floor cuts it into a dome), thickest on the attacker's side.

const CLANG = [-0.45, 0.1];
// The shock ring's middle, between the blades and the parrier, and the floor in the books' studs.
const PARRY_AT = [-0.55, 0.35];
const PARRY_GROUND = -1.8;

// The core where the blades meet: a hard white disc `reach` studs round with four points along the crossed
// blades (to `spike` times as far: 1 stud across at most, so it never hides the parrier), an ice rim, held through
// the parry's hitstop on the first frame; smaller on the second, its rim wider; gone by the third. Its glow is a
// pale cyan bloom that goes with it.
function parryCore(ctx, ramp, { layer, glowLayer, at = CLANG, reach = 0.3, spike = 1.65, hold = 0.036, fade = 0.032, order = 6 }) {
	const glsl = /* glsl */ `
		void draw() {
			if (uT > ${f(hold + fade)}) return;
			float e = clamp((uT - ${f(hold)}) / ${f(fade)}, 0.0, 1.0);
			vec2 q = (P - ${v2(at)}) / vec2(1.0, 0.92);
			float r = length(q);
			float a = atan(q.y, q.x);
#ifdef SOFT
			add(uRamp[3], 0.5 * (1.0 - 0.6 * e) * pow(max(1.0 - r / 1.0, 0.0), 1.7));
#else
			// A disc with four points along the crossed blades (36 and 144 degrees), so it reads as struck metal.
			float along = max(abs(cos(a - ${f(36 * RAD)})), abs(cos(a - ${f(144 * RAD)})));
			float R = ${f(reach)} * mix(1.0, 0.7, e) * (1.0 + ${f(spike - 1)} * pow(along, 24.0));
			if (r > R) return;
			put(r < R - (e > 0.0 ? 2.6 : 1.1) * uSPP ? 5 : 4);
#endif
		}
	`;
	return piece(ctx, { ramp, layer, glow: glowLayer, glsl, order });
}

// The shock ring round `at` (an ellipse `squash` times as tall as wide): it is there from `start`, already `from`
// studs round on the first frame (the one the parry's hitstop holds), springs out to `to` studs in `grow` seconds
// and drifts `drift` studs further while it lives (`life` seconds). It is `width` art pixels thick (half that as it
// springs out of the blades) and thicker on the attacker's side (the screen's left), thinning to `widthEnd`, and
// breaks into arcs from `breakAt` of its life. Its leading edge is white for its first frames, then ice; its body
// pale cyan; its inner edge cyan, cooling to blue; a 1-pixel deep blue outline on both sides keeps it apart from a
// white robe or a pale sky behind it. Short electric arcs crackle along it while it runs out, a thin blue echo
// trails inside it, and the floor (`ground`) cuts it. Its glow is the ring's light and a faint cool haze inside it.
function shockRing(ctx, ramp, { layer, glowLayer, at = PARRY_AT, start = -0.004, from = 0.85, to = 3.55, grow = 0.1, drift = 0.22, life = 0.36, squash = 0.88, width = 6.5, widthEnd = 1.2, breakAt = 0.48, ground = PARRY_GROUND, seed = 3, order = 2 }) {
	const glsl = /* glsl */ `
		// Its radius now (k its share of its life): it springs out, easing out, then drifts.
		float springK(float k) { return clamp(k * ${f(life / grow)}, 0.0, 1.0); }
		float ringR(float k) {
			float g = springK(k);
			return mix(${f(from)}, ${f(to)}, 1.0 - (1.0 - g) * (1.0 - g)) + ${f(drift)} * smoothstep(${f(grow / life)}, 1.0, k);
		}
		// The jag of electric arc j at step i along it, re-drawn every tick.
		float jag(float i, float j, float tk) { return (hash21(vec2(i + j * 17.0, tk * 1.37)) - 0.35) * 0.34; }
		void draw() {
			float k = (uT - ${f(start)}) / ${f(life)};
			if (k < 0.0 || k >= 1.0) return;
			if (P.y < ${f(ground)}) return;
			vec2 q = P - ${v2(at)};
			q.y /= ${f(squash)};
			float r = length(q);
			float a = atan(q.y, q.x);
			float R = ringR(k);
			// 1 on the attacker's side (the screen's left), 0 on the far side.
			float side = 0.5 - 0.5 * cos(a);
			float w = mix(${f(width)}, ${f(widthEnd)}, smoothstep(0.0, 1.0, k)) * mix(0.5, 1.3, side) * mix(0.55, 1.0, springK(k));
			float d = (r - R) / uSPP;
			bool gap = false;
			if (k > ${f(breakAt)}) {
				float e = (k - ${f(breakAt)}) / ${f(1 - breakAt)};
				gap = vnoiseX(vec2((a / TAU + 0.5) * 22.0, ${f(seed)}), 22.0) < e * 1.15 - 0.1;
			}
#ifdef SOFT
			float o = max(abs(d) - 0.5 * w, 0.0) * uSPP;
			add(uRamp[2], 0.4 * (1.0 - k) * (gap ? 0.35 : 1.0) * pow(max(1.0 - o / 0.6, 0.0), 2.0));
			if (r < R) add(uRamp[1], 0.1 * (1.0 - k) * smoothstep(0.3 * R, R, r));
#else
			if (!gap && abs(d) < 0.5 * w && w >= 0.8) {
				// -1 at the inner edge, 1 at the leading edge.
				float u = d / max(0.5 * w, 1e-3);
				if (u > 0.3) put(k < 0.12 ? 5 : k < 0.45 ? 4 : 3);
				else if (u > -0.4) put(k < 0.3 ? 4 : k < 0.62 ? 3 : 2);
				else put(k < 0.45 ? 2 : 1);
				return;
			}
			// The deep blue outline, one art pixel outside each edge, while the ring is still bright.
			if (!gap && w >= 0.8 && k < 0.62 && abs(d) < 0.5 * w + 1.25) {
				put(0);
				return;
			}
			// Electric arcs: short zigzag strokes just outside the ring, at angles re-picked every tick.
			if (k > 0.05 && k < 0.72) {
				float tk = floor((uT - ${f(start)}) / 0.034);
				for (int j = 0; j < 4; j++) {
					float fj = float(j);
					float ca = (hash21(vec2(fj * 3.1 + ${f(seed)}, tk)) - 0.5) * TAU;
					float da = mod(a - ca + PI, TAU) - PI;
					if (abs(da) > 0.3) continue;
					float s = (da + 0.3) * 16.0;
					float i = floor(s);
					float off = 0.16 + mix(jag(i, fj, tk), jag(i + 1.0, fj, tk), fract(s));
					if (abs(r - R - off) < 0.55 * uSPP) {
						put(abs(da) < 0.14 && k < 0.4 ? 5 : 4);
						return;
					}
				}
			}
			// The echo: a thin blue ring trailing inside it, broken early.
			float R2 = R * 0.8;
			if (k > 0.12 && abs(r - R2) < 0.5 * uSPP && vnoiseX(vec2((a / TAU + 0.5) * 16.0, ${f(seed + 5)}), 16.0) > 0.2 + 0.85 * k) put(k < 0.4 ? 2 : 1);
#endif
		}
	`;
	return piece(ctx, { ramp, layer, glow: glowLayer, glsl, order });
}

// Splinters of light: `count` slim kites thrown out from round `at` (radius `ring` [min, max] studs) at `angle`
// +- half of `cone` degrees (a share `stray` of them anywhere), `speed` [min, max] studs a second, slowed by `drag`
// and pulled down by `gravity`, born over `birth` and living `life` [min, max] seconds. Each is `len` [min, max]
// studs long and `width` art pixels at its widest, pointed at both ends (its head 0.4 of its length ahead of its
// widest point), shorter as it slows. Its head is white while it is young, then ice; its body pale cyan; its tail
// cyan, cooling to blue; it flickers out over its last fifth. The floor (`ground`) hides what falls under it.
function splinters(ctx, ramp, e) {
	const s = { at: [0, 0], ring: [0.3, 0.6], angle: 180, cone: 360, stray: 0, speed: [20, 30], drag: 9, gravity: -3, birth: [0, 0.02], life: [0.2, 0.3], len: [0.5, 1.0], width: 3, seed: 1, ground: -1e3, order: 3, glow: { colour: 2, alpha: 0.35, reach: 0.3 }, ...e };
	const glsl = /* glsl */ `
		void draw() {
			if (P.y < ${f(s.ground)}) return;
			for (int i = 0; i < ${s.count}; i++) {
				float fi = float(i);
				vec4 r = hash41(fi * 7.31 + ${f(s.seed * 13.7)});
				vec4 q = hash41(fi * 3.17 + ${f(s.seed * 5.3 + 11.0)});
				float birth = mix(${f(s.birth[0])}, ${f(s.birth[1])}, r.x);
				float life = mix(${f(s.life[0])}, ${f(s.life[1])}, r.y);
				float age = uT - birth;
				if (age < 0.0 || age >= life) continue;
				float u = age / life;
				float a = ${f(s.angle * RAD)} + (r.z - 0.5) * ${f(s.cone * RAD)};
				if (q.w < ${f(s.stray)}) a = q.z * TAU;
				vec2 dir0 = vec2(cos(a), sin(a));
				float sp = mix(${f(s.speed[0])}, ${f(s.speed[1])}, r.w);
				vec2 o = ${v2(s.at)} + dir0 * mix(${f(s.ring[0])}, ${f(s.ring[1])}, q.x);
				float ex = exp(-${f(s.drag)} * age);
				vec2 g = vec2(0.0, ${f(s.gravity)});
				vec2 pos = o + dir0 * sp * (1.0 - ex) / ${f(s.drag)} + g * (age / ${f(s.drag)} - (1.0 - ex) / ${f(s.drag * s.drag)});
				vec2 vel = dir0 * sp * ex + g * (1.0 - ex) / ${f(s.drag)};
				float spd = length(vel);
				vec2 dir = spd > 1e-3 ? vel / spd : dir0;
				// Sizes vary: a few large shards among slim ones.
				vec4 z = hash41(fi * 1.91 + ${f(s.seed * 2.9 + 5.0)});
				float big = z.x < 0.3 ? 1.45 : mix(0.65, 1.0, z.y);
				float L = mix(${f(s.len[0])}, ${f(s.len[1])}, q.y) * big * (0.5 + 0.5 * clamp(spd / sp * 2.5, 0.0, 1.0)) * (1.0 - 0.4 * smoothstep(0.7, 1.0, u));
#ifdef SOFT
				float dd = sdSeg(P, pos + dir * 0.4 * L, pos - dir * 0.6 * L);
				add(uRamp[${s.glow.colour}], ${f(s.glow.alpha)} * (1.0 - u * u) * pow(max(1.0 - dd / ${f(s.glow.reach)}, 0.0), 2.0));
#else
				if (u > 0.8 && fract(age * 26.0 + r.x) < 0.45) continue;
				vec2 rel = P - pos;
				float along = dot(rel, dir);
				float across = abs(rel.x * dir.y - rel.y * dir.x);
				float t = along >= 0.0 ? along / (0.4 * L) : -along / (0.6 * L);
				if (t >= 1.0) continue;
				float hw = max(0.5 * ${f(s.width)} * big * uSPP * (1.0 - t), 0.5 * uSPP);
				if (across >= hw) continue;
				if (along > 0.12 * L) put(u < 0.35 ? 5 : 4);
				else if (along > -0.3 * L) put(u < 0.6 ? 3 : 2);
				else put(u < 0.5 ? 2 : 1);
				return;
#endif
			}
		}
	`;
	return piece(ctx, { ramp, layer: s.layer, glow: s.glowLayer ?? null, glsl, order: s.order });
}

// Electric crackle round the clang: `count` jagged filaments that fork out from it at the angles `angles`
// (degrees), each re-drawn every `tick` seconds (so it crackles), growing out and then breaking from its root.
function crackle(ctx, ramp, { layer, glowLayer, at = CLANG, count = 4, angles, seed = 3, tick = 0.034, born = [0.008, 0.05], life = [0.12, 0.2], reach = [0.6, 1.2], order = 4 }) {
	const glsl = /* glsl */ `
		const float ANG[${count}] = float[${count}](${fl(angles.map((a) => a * RAD))});
		void draw() {
			float tk = floor(uT / ${f(tick)});
			for (int j = 0; j < ${count}; j++) {
				float fj = float(j);
				vec4 h = hash41(fj * 5.13 + ${f(seed * 7.7)});
				float b = mix(${f(born[0])}, ${f(born[1])}, h.x);
				float k = (uT - b) / mix(${f(life[0])}, ${f(life[1])}, h.y);
				if (k < 0.0 || k >= 1.0) continue;
				// Some ticks drop a filament as it fades, so it flickers.
				if (k > 0.45 && mod(tk + fj, 3.0) < 1.0) continue;
				float a = ANG[j] + (hash21(vec2(fj, tk * 0.37)) - 0.5) * 0.5;
				vec2 dir = vec2(cos(a), sin(a));
				vec2 nrm = vec2(-dir.y, dir.x);
				float L = mix(${f(reach[0])}, ${f(reach[1])}, h.z) * ease3(min(k / 0.3, 1.0));
				float gone = smoothstep(0.5, 1.0, k) * L;
				vec2 prev = ${v2(at)} + dir * 0.12;
				for (int s = 1; s <= 5; s++) {
					float fs = float(s) / 5.0;
					float jog = (hash21(vec2(fj * 13.0 + float(s), tk)) - 0.5) * 0.42 * L;
					vec2 pt = ${v2(at)} + dir * (0.12 + L * fs) + nrm * jog * (s < 5 ? 1.0 : 0.5);
					if (L * fs > gone) {
						float d = sdSeg(P, prev, pt);
#ifdef SOFT
						add(uRamp[2], 0.4 * (1.0 - k) * pow(max(1.0 - d / 0.3, 0.0), 2.0));
#else
						if (d < 0.55 * uSPP) {
							put(fs < 0.35 && k < 0.5 ? 4 : 3);
							return;
						}
						// A short fork off the second joint.
						if (s == 2) {
							vec2 fork = pt + (dir + nrm * (hash21(vec2(fj, tk + 3.0)) - 0.5) * 3.0) * 0.18 * L;
							if (sdSeg(P, pt, fork) < 0.55 * uSPP) {
								put(2);
								return;
							}
						}
#endif
					}
					prev = pt;
				}
			}
		}
	`;
	return piece(ctx, { ramp, layer, glow: glowLayer, glsl, order });
}

// The clang where the blades meet: two long blade strokes crossed in an X, `reach` studs from the middle to each
// point (3 studs across), and a thin horizontal glint through them; whole for `hold` seconds (the parry's hitstop
// holds the first frame), then the points draw in and the strokes thin away over `fade`. Each stroke tapers from
// `width` art pixels to its points: white near the middle while it holds, then ice, pale cyan, cyan at the tips.
function clangX(ctx, ramp, { layer, glowLayer, at = CLANG, reach = 1.55, glint = 1.3, width = 4.2, hold = 0.04, fade = 0.1, order = 5 }) {
	const glsl = /* glsl */ `
		void draw() {
			float e = clamp((uT - ${f(hold)}) / ${f(fade)}, 0.0, 1.0);
			if (e >= 1.0) return;
			vec2 q = P - ${v2(at)};
			float best = 2.0;
			float near = 1e3;
			for (int i = 0; i < 3; i++) {
				float ang = i == 0 ? ${f(36 * RAD)} : i == 1 ? ${f(144 * RAD)} : 0.0;
				vec2 dir = vec2(cos(ang), sin(ang));
				float L = (i < 2 ? ${f(reach)} : ${f(glint)}) * mix(1.0, 0.4, e);
				float t = abs(dot(q, dir)) / L;
				if (t >= 1.0) continue;
				float across = abs(q.x * dir.y - q.y * dir.x);
				float W = (i < 2 ? ${f(width)} : 1.6) * mix(1.0, 0.55, e);
				float hw = max(0.5 * W * uSPP * pow(1.0 - t, 1.3), i < 2 && t < 0.9 ? 0.5 * uSPP : 0.0);
				near = min(near, across / max(hw, 1e-4) + t);
				if (across < hw) best = min(best, t);
			}
#ifdef SOFT
			add(uRamp[3], 0.5 * (1.0 - e) * pow(max(1.0 - (near - 1.0) * 0.5, 0.0), 2.0) * step(near, 3.0));
#else
			if (best > 1.0) return;
			if (best < 0.4 && e <= 0.0) put(5);
			else if (best < 0.62) put(e < 0.5 ? 4 : 3);
			else if (best < 0.85) put(3);
			else put(2);
#endif
		}
	`;
	return piece(ctx, { ramp, layer, glow: glowLayer, glsl, order });
}

// The parry's clang, at the parrier's middle (the blades meet 0.45 studs toward the attacker): a white-cyan X of
// crossed blades 3 studs across, held through the hitstop, and electric crackle forking out of it for a quarter
// of a second. parry_burst, played with it, is the core, the shock ring and the splinters.
function createParryClang(ctx) {
	const ramp = PARRY_LIGHT;
	return assemble(ramp, [
		crackle(ctx, ramp, { layer: "flash", glowLayer: "glow", count: 5, angles: [128, 172, 214, 250, 70], seed: 3, born: [0.004, 0.05], life: [0.15, 0.24], reach: [1.1, 1.9] }),
		clangX(ctx, ramp, { layer: "flash", glowLayer: "glow" }),
	]);
}

// The parry's force, at the parrier's middle: a white core for two frames where the blades meet, then a white-cyan
// shock ring that runs out round both fighters to 7 studs across (thickest toward the attacker; the floor cuts it
// into a dome) with electric arcs crackling on it and a blue echo inside it; splinters of light thrown out with it,
// most toward the attacker, and a fast needle spray; ice glints that blink where it broke up.
function createParrySparks(ctx) {
	const ramp = PARRY_LIGHT;
	const glints = [
		[-3.6, 1.6, 0.2],
		[-2.2, 3.1, 0.24],
		[0.6, 3.3, 0.27],
		[2.4, 1.9, 0.22],
		[-3.9, -0.9, 0.29],
		[2.7, -0.8, 0.31],
	].map(([x, y, start], i) => ({ at: [x, y], start, life: 0.16, reach: i % 2 ? 2 : 3 }));
	return assemble(ramp, [
		shockRing(ctx, ramp, { layer: "flash", glowLayer: "glow" }),
		splinters(ctx, ramp, {
			layer: "flash",
			glowLayer: "glow",
			count: 20,
			seed: 7,
			at: CLANG,
			ring: [0.4, 0.8],
			angle: 165,
			cone: 150,
			stray: 0.14,
			speed: [26, 40],
			drag: 9,
			gravity: -4,
			birth: [0.0, 0.05],
			life: [0.18, 0.3],
			len: [0.5, 1.15],
			width: 3,
			ground: PARRY_GROUND,
		}),
		embers(ctx, ramp, {
			layer: "flash",
			glowLayer: "glow",
			count: 14,
			seed: 13,
			at: CLANG,
			ring: [0.2, 0.4],
			angle: 175,
			cone: 170,
			stray: 0.2,
			speed: [36, 48],
			drag: 11,
			gravity: [0, -2],
			birth: [0.0, 0.03],
			life: [0.07, 0.13],
			stretch: 0.06,
			len: [5, 13],
			big: 0,
			colours: [5, 4, 3, 2],
			glow: { colour: 3, alpha: 0.35, reach: 0.22 },
		}),
		twinkles(ctx, ramp, { layer: "flash", glowLayer: "glow", colours: [5, 3, 2], glow: { colour: 2, alpha: 0.4, reach: 0.25 }, list: glints }),
		parryCore(ctx, ramp, { layer: "flash", glowLayer: "glow" }),
	]);
}

// ---------------------------------------------------------------------------------------------------------
// The Break. BattleFeedback plays break_burst (scale 1.1) and break_shatter (scale 1.3) together at the target's
// middle, so the two books are drawn as halves of one moment that meet on the screen: break_shatter is the
// shield and its glass, break_burst its light. Both burst at BREAK_AT, the third frame of each; their first two
// frames (the Break's hitstop holds the first, then its slow motion plays the second) are the anticipation.

const BREAK_AT = 0.07;
// The shards' fall: gravity (studs a second squared) and the air's drag across (per second).
const SHARD_G = 30;
const SHARD_DRAG = 3.2;
const SHATTER_SCALE = 1.3;
const LIGHT_SCALE = 1.1;

// The shield, a heater shield in break_shatter's own studs round its middle SHIELD_AT (2.2 tall, so 2.9 studs
// on the screen), the point CUT where the blow cracks it (the blow comes from the screen's right), and the seeds
// of its ten shards.
const SHIELD_AT = [0, 0.15];
const BIG = 1.15;
const SHIELD = [
	[-0.9, 1.0],
	[0.9, 1.0],
	[0.96, 0.15],
	[0.6, -0.62],
	[0, -1.2],
	[-0.6, -0.62],
	[-0.96, 0.15],
].map(([x, y]) => [x * BIG, y * BIG]);
const CUT = [0.24 * BIG, 0.24 * BIG];
// How far (studs) the burst throws each shard clear of the others at once, out from the cut.
const POP = 0.3;
const SHARD_SEEDS = [
	[0.22, 0.22],
	[-0.5, 0.68],
	[0.08, 0.76],
	[0.66, 0.66],
	[0.7, -0.02],
	[0.32, -0.5],
	[-0.22, -0.72],
	[-0.68, -0.12],
	[-0.34, 0.2],
	[0.0, -0.2],
].map(([x, y]) => [x * BIG, y * BIG]);

// The convex pieces of a convex polygon round each seed (its Voronoi cells, clipped to it), each listed
// anticlockwise.
function cells(outline, seeds) {
	const clip = (poly, a, b, c) => {
		const out = [];
		poly.forEach((p, i) => {
			const q = poly[(i + 1) % poly.length];
			const fp = a * p[0] + b * p[1] - c;
			const fq = a * q[0] + b * q[1] - c;
			if (fp <= 0) out.push(p);
			if (fp <= 0 !== fq <= 0) {
				const t = fp / (fp - fq);
				out.push([p[0] + t * (q[0] - p[0]), p[1] + t * (q[1] - p[1])]);
			}
		});
		return out;
	};
	return seeds.map((s, i) => {
		let poly = outline.map((p) => [...p]);
		seeds.forEach((t, j) => {
			if (j === i || poly.length === 0) return;
			const a = t[0] - s[0];
			const b = t[1] - s[1];
			poly = clip(poly, a, b, a * (s[0] + t[0]) * 0.5 + b * (s[1] + t[1]) * 0.5);
		});
		let area = 0;
		poly.forEach((p, k) => {
			const q = poly[(k + 1) % poly.length];
			area += p[0] * q[1] - q[0] * p[1];
		});
		return area < 0 ? poly.reverse() : poly;
	});
}

// The shield's shards, flying: break_shatter's whole drawing. Ground: the target's feet in the book's studs.
function shardGlsl({ scale = SHATTER_SCALE, ground = -1.8 / SHATTER_SCALE, seed = 5, gone = [0.48, 0.58] } = {}) {
	// The outline runs clockwise in SHIELD's order; the cells need it anticlockwise.
	const outline = [...SHIELD].reverse();
	const pieces = cells(outline, SHARD_SEEDS);
	const MAXV = Math.max(...pieces.map((p) => p.length));
	const r = rng(seed);
	// The frame (break_shatter's own studs): x within HALF_X of the middle, y from FLOOR_Y up to TOP_Y.
	const HALF_X = 2.6;
	const TOP_Y = 2.3;
	const shards = pieces.map((poly) => {
		const m = poly.reduce((a, p) => [a[0] + p[0] / poly.length, a[1] + p[1] / poly.length], [0, 0]);
		const reach = Math.max(...poly.map((p) => Math.hypot(p[0] - m[0], p[1] - m[1])));
		const away = [m[0] - CUT[0], m[1] - CUT[1]];
		const len = Math.hypot(...away) || 1;
		const out = [away[0] / len, away[1] / len];
		// Burst out from the cut, carried along the blow (toward the screen's left) and lifted; the air slows it
		// across (SHARD_DRAG), so it runs at most v / SHARD_DRAG studs, kept inside the frame as it turns.
		const room = HALF_X - reach - 0.08 - POP;
		const vx = Math.max(Math.min(out[0] * r.range(3.4, 5.8) - r.range(1.0, 2.2), (room - m[0]) * SHARD_DRAG), (-room - m[0]) * SHARD_DRAG);
		const y0 = SHIELD_AT[1] + m[1] + Math.max(out[1], 0) * POP;
		const vy = Math.min(out[1] * r.range(1.2, 2.4) + r.range(2.0, 3.4), Math.sqrt(2 * SHARD_G * Math.max(TOP_Y - reach - y0, 0.05)));
		return {
			poly: [...poly, ...Array(MAXV - poly.length).fill(poly[0])],
			count: poly.length,
			m,
			v: [vx, vy],
			pop: [out[0] * POP, out[1] * POP],
			spin: r.range(-7, 7),
			tumble: r.range(7, 13) * (r() < 0.5 ? -1 : 1),
			axis: r.range(0, Math.PI),
			tone: Math.floor(r() * 3),
			gone: r.range(gone[0], gone[1] - 0.04),
		};
	});
	const n = shards.length;
	const list = (fn) => shards.map(fn).join(", ");
	void scale;
	return {
		n,
		glsl: /* glsl */ `
		const int NS = ${n};
		const int MAXV = ${MAXV};
		const vec2 SHAT = ${v2(SHIELD_AT)};
		const vec2 OUTL[${outline.length}] = vec2[${outline.length}](${outline.map(v2).join(", ")});
		const vec2 SEEDS[NS] = vec2[NS](${SHARD_SEEDS.map(v2).join(", ")});
		const vec2 VERT[NS * MAXV] = vec2[NS * MAXV](${shards.flatMap((s) => s.poly.map(v2)).join(", ")});
		const int NV[NS] = int[NS](${list((s) => s.count)});
		const vec2 MID[NS] = vec2[NS](${list((s) => v2(s.m))});
		const vec2 VEL[NS] = vec2[NS](${list((s) => v2(s.v))});
		const vec2 POP[NS] = vec2[NS](${list((s) => v2(s.pop))});
		const vec4 TURN[NS] = vec4[NS](${list((s) => `vec4(${f(s.spin)}, ${f(s.tumble)}, ${f(s.axis)}, ${f(s.tone)})`)});
		const float GONE[NS] = float[NS](${list((s) => f(s.gone))});
		const vec2 CUTP = ${v2(CUT)};
		const float GROUND = ${f(ground)};
		const float G = ${f(SHARD_G)};
		const float DRAG = ${f(SHARD_DRAG)};
		// How far q (shield studs, round SHAT) lies inside shard i, by its nearest edge; < 0 outside. e: the
		// outward normal of that edge.
		float insideShard(int i, vec2 q, out vec2 e) {
			float best = 1e3;
			e = vec2(0.0);
			for (int k = 0; k < MAXV; k++) {
				if (k >= NV[i]) break;
				vec2 a = VERT[i * MAXV + k];
				vec2 b = VERT[i * MAXV + (k + 1 == NV[i] ? 0 : k + 1)];
				vec2 d = b - a;
				vec2 nrm = normalize(vec2(d.y, -d.x));
				float s = -dot(q - a, nrm);
				if (s < best) {
					best = s;
					e = nrm;
				}
			}
			return best;
		}
		// How far q lies inside the whole shield; < 0 outside.
		float insideShield(vec2 q) {
			float best = 1e3;
			for (int k = 0; k < ${outline.length}; k++) {
				vec2 a = OUTL[k];
				vec2 b = OUTL[k + 1 == ${outline.length} ? 0 : k + 1];
				vec2 d = b - a;
				best = min(best, -dot(q - a, normalize(vec2(d.y, -d.x))));
			}
			return best;
		}
		// The distance from q to the nearest crack (a border between two shards' seeds).
		float crackAt(vec2 q) {
			float d1 = 1e3;
			float d2 = 1e3;
			int i1 = 0;
			int i2 = 0;
			for (int i = 0; i < NS; i++) {
				float d = length(q - SEEDS[i]);
				if (d < d1) {
					d2 = d1;
					i2 = i1;
					d1 = d;
					i1 = i;
				} else if (d < d2) {
					d2 = d;
					i2 = i;
				}
			}
			vec2 a = SEEDS[i1];
			vec2 b = SEEDS[i2];
			return (dot(q - b, q - b) - dot(q - a, q - a)) / (2.0 * length(b - a));
		}
		// Shard i at time k after the burst: its middle (xy, round the book's origin), turn (z) and size (w);
		// flip: its tumble, the cosine of its turn about its axis.
		vec4 shardNow(int i, float k, out float flip, out float phase) {
			vec2 m = SHAT + MID[i];
			flip = 1.0;
			phase = 0.0;
			if (k <= 0.0) return vec4(m, 0.0, 1.0);
			// The burst throws every shard clear of the others at once (a gap of light between each), and turns it a
			// little, so the pieces never sit together as a shield.
			m += POP[i] * (0.6 + 0.4 * smoothstep(0.0, 0.04, k));
			vec2 v = VEL[i];
			// Along: slowed by the air. Up and down: thrown, falling, one bounce on the ground, then lying there.
			float x = m.x + v.x * (1.0 - exp(-DRAG * k)) / DRAG;
			float floor_ = GROUND + 0.12;
			float y0 = m.y;
			float kc = (v.y + sqrt(v.y * v.y + 2.0 * G * max(y0 - floor_, 0.0))) / G;
			float y;
			if (k < kc) {
				y = y0 + v.y * k - 0.5 * G * k * k;
			} else {
				float up = 0.32 * (G * kc - v.y);
				float j = k - kc;
				y = max(floor_ + up * j - 0.5 * G * j * j, floor_);
			}
			vec4 t = TURN[i];
			float spinK = (k < kc ? k : kc + 0.15 * (k - kc)) + 0.05;
			phase = t.y * spinK;
			flip = cos(phase);
			// Once down, a shard lies face up or face down, not edge-on, and stops glinting.
			if (k >= kc) {
				flip = sign(flip + 1e-4) * max(abs(flip), 0.45);
				phase = -0.5 * PI;
			}
			// It blinks out over its last tenth of a second, whole (a shard never shrinks to a dot).
			float left = GONE[i] - ${f(BREAK_AT)} - k;
			float size = left <= 0.0 || (left < 0.1 && fract(k * 13.0 + float(i) * 0.37) < 0.5) ? 0.0 : 1.0;
			return vec4(x, y, t.x * spinK, size);
		}
		`,
	};
}

// The Break's glass, at the target's middle: shards only, never a whole shield (a shield outline over the foe reads
// as a UI glyph; the foe's own shield mark is the shield that breaks). Over the first two frames cracks of white light
// race out from the blow's cut, with no glass round them; at BREAK_AT ten large glass shards burst apart (each thrown
// clear of the others at once, so they never sit together as a shield) and fly along the blow, tumble (a shard edge-on
// is a pale sliver; its lit edge glints white as it turns), fall, bounce once on the ground at the target's feet and
// blink away. break_burst is its light.
function createBreakShield(ctx) {
	const ramp = GLASS_SHIELD;
	const { n, glsl: lib } = shardGlsl();
	const glsl = /* glsl */ `
		${lib}
		void draw() {
			float k = uT - ${f(BREAK_AT)};
#ifdef SOFT
			// A cold glow behind the glass as it cracks and bursts, then a faint one round each shard.
			float hot = 1.0 - smoothstep(0.0, 0.25, k);
			float d = length(P - SHAT - CUTP);
			add(uRamp[7], 0.5 * hot * pow(max(1.0 - d / 1.6, 0.0), 2.0));
			if (k > 0.0) {
				for (int i = 0; i < NS; i++) {
					float flip;
					float phase;
					vec4 s = shardNow(i, k, flip, phase);
					add(uRamp[7], 0.22 * s.w * pow(max(1.0 - length(P - s.xy) / (0.55 * s.w + 0.2), 0.0), 2.0));
				}
			}
			return;
#else
			if (k <= 0.0) {
				// Only the cracks, racing out from the cut over the first frames: white near the cut, pale blue at their
				// running ends, a deep blue line beside each so they read on a pale foe.
				vec2 q = P - SHAT;
				if (insideShield(q) < 0.0) return;
				float grow = clamp(uT / ${f(BREAK_AT * 0.8)}, 0.0, 1.0);
				float reach = mix(0.35, 2.0, grow);
				float c = abs(crackAt(q));
				float from = length(q - CUTP);
				if (from > reach) return;
				if (c < 0.6 * uSPP) { put(from < reach - 0.3 ? 4 : 3); return; }
				if (c < 1.4 * uSPP && from < reach - 0.15) { put(1); return; }
				return;
			}
			int hit = -1;
			vec2 home = vec2(0.0);
			vec2 edgeN = vec2(0.0);
			float edge = 0.0;
			float flipHit = 1.0;
			float phaseHit = 0.0;
			for (int i = 0; i < NS; i++) {
				float flip;
				float phase;
				vec4 s = shardNow(i, k, flip, phase);
				if (s.w <= 0.05) continue;
				vec2 q = rot(-s.z) * (P - s.xy) / s.w;
				// The tumble squashes the shard along its axis.
				vec2 ax = vec2(cos(TURN[i].z), sin(TURN[i].z));
				float c = max(abs(flip), 0.18);
				float along = dot(q, ax);
				q = q - ax * along + ax * (along / c);
				vec2 h = q + MID[i];
				vec2 en;
				float in_ = insideShard(i, h, en);
				if (in_ < 0.0) continue;
				hit = i;
				home = h;
				edgeN = rot(s.z) * en;
				edge = in_ * s.w * c;
				flipHit = flip;
				phaseHit = phase;
			}
			if (hit < 0) return;
			float c = abs(flipHit);
			// Edge-on: a pale sliver that catches the light.
			if (c < 0.3) { put(sin(phaseHit) > 0.0 ? 4 : 3); return; }
			if (edge < uSPP) {
				// The edge that faces the light (up and to the left) glints white as the shard turns toward it;
				// the others are the glass's dark rim (it is matter).
				bool lit = dot(edgeN, normalize(vec2(-0.6, 0.8))) > 0.3;
				put(lit ? (sin(phaseHit) > 0.35 ? 4 : 3) : 0);
				return;
			}
			int tone = int(TURN[hit].w);
			// The face toward the camera is lit, pale toward the light (up and to the left) and bluer away from
			// it; the back (flip < 0) is in shade; tones differ by shard.
			vec2 hl = home - MID[hit];
			float side = dot(hl, normalize(vec2(-0.6, 0.8)));
			int base;
			if (flipHit > 0.0) base = side > (c > 0.7 ? -0.05 : 0.12) ? 3 : 2;
			else base = c > 0.7 && side > 0.0 ? 2 : 1;
			if (tone == 1 && base == 3 && side < 0.15) base = 2;
			// A sheen line across each lit face.
			float sh = abs(dot(hl, normalize(vec2(0.55, 0.85))) - (tone == 2 ? 0.14 : 0.0));
			if (flipHit > 0.0 && sh < 0.6 * uSPP) base = 4;
			put(base);
#endif
		}
	`;
	void n;
	return assemble(ramp, [piece(ctx, { ramp, layer: "shards", glow: "glow", glsl, order: 2 })]);
}

// The Break's light, at the target's middle: while the shield cracks (the hitstop and the slow motion), gold
// motes are drawn in to the cut and a faint gold ring closes on it; at BREAK_AT a crack of cream light flashes
// at the cut, two great gold crescents (8 to 9 studs across on the screen) sweep out round the target, thin and
// break up, orange ember streaks burst out along the blow and fall, and gold twinkles and drifting embers
// follow it out.
function createBreakLight(ctx) {
	const ramp = BREAK_LIGHT;
	const k = SHATTER_SCALE / LIGHT_SCALE;
	const cut = [(SHIELD_AT[0] + CUT[0]) * k, (SHIELD_AT[1] + CUT[1]) * k];
	const B = BREAK_AT;
	return assemble(ramp, [
		// Gathering: motes drawn in toward the cut.
		embers(ctx, ramp, {
			layer: "flash",
			glowLayer: "glow",
			count: 7,
			seed: 51,
			at: cut,
			ring: [1.6, 2.4],
			angle: 0,
			cone: 360,
			speed: [-26, -20],
			drag: 6,
			gravity: [0, 0],
			birth: [-0.02, 0.0],
			life: [0.085, 0.09],
			stretch: 0.0,
			len: [1, 1],
			big: 0,
			colours: [4, 3, 2],
			glow: { colour: 3, alpha: 0.4, reach: 0.25 },
		}),
		crescents(ctx, ramp, {
			layer: "flash",
			glowLayer: "glow",
			order: 1,
			glow: { colour: 2, alpha: 0.32, reach: 0.4 },
			list: [{ at: cut, start: -0.01, life: B + 0.01, from: 2.4, to: 0.9, angle: 90, span: 300, sweep: -60, width: 1.6, widthEnd: 1.4, draw: 0.01, breakAt: 0.99, seed: 2, bands: [[3, 3, 2, 2], [3, 3, 2, 2]] }],
		}),
		crescents(ctx, ramp, {
			layer: "flash",
			glowLayer: "glow",
			order: 2,
			glow: { colour: 2, alpha: 0.38, reach: 0.45 },
			list: [
				{ at: [0, 0.1], start: B, life: 0.42, from: 1.4, to: 3.9, angle: 150, span: 224, sweep: 42, width: 3.6, widthEnd: 1.2, draw: 0.06, breakAt: 0.5, seed: 11, bands: [[5, 3, 2, 2], [4, 2, 1, 1]] },
				{ at: [0.35, -0.1], start: B + 0.03, life: 0.34, from: 0.9, to: 2.6, angle: 335, span: 96, sweep: 46, width: 3.0, widthEnd: 1, draw: 0.05, breakAt: 0.42, seed: 13, bands: [[5, 3, 2, 2], [4, 2, 1, 1]] },
			],
		}),
		embers(ctx, ramp, {
			layer: "flash",
			glowLayer: "glow",
			count: 24,
			seed: 53,
			at: cut,
			ring: [0.4, 0.9],
			angle: 150,
			cone: 200,
			stray: 0.15,
			speed: [10, 17],
			drag: 2.6,
			gravity: [0, -11],
			birth: [B, B + 0.06],
			life: [0.2, 0.36],
			stretch: 0.05,
			len: [3, 8],
			big: 0.5,
			colours: [5, 4, 3, 2, 1, 0],
			glow: { colour: 1, alpha: 0.4, reach: 0.3 },
		}),
		embers(ctx, ramp, {
			layer: "flash",
			glowLayer: "glow",
			count: 9,
			seed: 57,
			at: cut,
			ring: [0.6, 2.2],
			angle: 120,
			cone: 220,
			speed: [1.5, 3.5],
			drag: 1.5,
			gravity: [0, -2.5],
			birth: [B + 0.08, B + 0.2],
			life: [0.38, 0.46],
			stretch: 0.02,
			len: [1, 2],
			big: 0,
			colours: [4, 3, 2, 1],
			glow: { colour: 2, alpha: 0.35, reach: 0.22 },
		}),
		twinkles(ctx, ramp, {
			layer: "flash",
			glowLayer: "glow",
			colours: [5, 3, 2],
			list: [
				{ at: [-2.9, 2.0], start: B + 0.1, life: 0.22, reach: 5 },
				{ at: [2.6, 1.7], start: B + 0.14, life: 0.2, reach: 4 },
				{ at: [-2.2, -2.3], start: B + 0.18, life: 0.22, reach: 4 },
				{ at: [2.9, -1.0], start: B + 0.24, life: 0.2, reach: 3 },
				{ at: [0.1, 3.2], start: B + 0.3, life: 0.2, reach: 4 },
			],
		}),
		flash(ctx, ramp, { layer: "flash", glowLayer: "glow", at: cut, start: B - 0.005, hold: 0.025, fade: 0.06, arms: [11, 7], core: 2, bands: [6, 5, 4, 3], glow: { colour: 4, alpha: 0.65, reach: 0.9 } }),
	]);
}

// A shield hit short of Break, at the point the game names (the foe's shield mark): glass chips only, never a whole
// shield (a small shield on the foe's body reads as a UI glyph; the mark itself is the shield). On its first frame a
// white glint and three short cracks of light fork out from where the blow lands (from the blow's side, the screen's
// right), a deep blue line beside each; then five glass chips (4 to 6 art pixels: pale faces, a white glint on the edge
// toward the light, a navy rim) spring out of the cracks, most along the blow (to the left) and one back toward it,
// slow, fall and blink out by 0.26 s. Its glow is a quick cold flash.
function createShieldCrack(ctx, { at = [0, 0.08], start = 0.016 } = {}) {
	const ramp = GLASS_SHIELD;
	// The cracks, from where the blow lands (`at`, studs), each a polyline.
	const cracks = [
		[[0.0, 0.0], [-0.2, 0.15], [-0.33, 0.09], [-0.54, 0.3]],
		[[0.0, 0.0], [-0.18, -0.12], [-0.24, -0.33], [-0.45, -0.45]],
		[[0.0, 0.0], [0.09, 0.24], [0.03, 0.45]],
	];
	const segs = cracks.flatMap((line) => line.slice(1).map((b, i) => [line[i], b]));
	// The chips: where each sits in the cracks (studs from `at`), its throw (studs a second), turn (radians a
	// second) and shape (a triangle round its middle, studs).
	const chips = [
		{ from: [-0.18, 0.2], v: [-4.4, 3.0], spin: 16, tri: [[-0.32, 0.2], [0.33, 0.14], [-0.03, -0.29]] },
		{ from: [-0.24, -0.14], v: [-5.0, 0.4], spin: -13, tri: [[-0.26, -0.17], [0.27, -0.14], [0.0, 0.27]] },
		{ from: [0.06, 0.3], v: [-2.6, 3.4], spin: 11, tri: [[-0.2, 0.17], [0.22, 0.17], [0.03, -0.22]] },
		{ from: [-0.3, -0.36], v: [-3.4, -0.4], spin: -18, tri: [[-0.18, -0.14], [0.21, -0.08], [-0.03, 0.18]] },
		{ from: [0.14, 0.0], v: [2.0, 2.4], spin: 20, tri: [[-0.15, 0.13], [0.16, 0.11], [0.0, -0.16]] },
	];
	const DRAG = 5;
	const glsl = /* glsl */ `
		const vec2 AT = ${v2(at)};
		const vec4 SEG[${segs.length}] = vec4[${segs.length}](${segs.map(([a, b]) => `vec4(${f(a[0])}, ${f(a[1])}, ${f(b[0])}, ${f(b[1])})`).join(", ")});
		// Chip i's middle and turn at time k after the hit.
		vec2 chipAt(vec2 from, vec2 v, float k) { return from + v * (1.0 - exp(-${f(DRAG)} * k)) / ${f(DRAG)} + vec2(0.0, -4.5) * k * k; }
		void draw() {
			float k = uT - ${f(start)};
			if (k < -0.001) return;
			vec2 q = P - AT;
#ifdef SOFT
			float flash = 0.55 * (1.0 - smoothstep(0.0, 0.12, k));
			add(uRamp[7], flash * pow(max(1.0 - length(q) / 0.75, 0.0), 2.0));
			${chips
				.map(
					(c) => `{
				vec2 pos = chipAt(${v2(c.from)}, ${v2(c.v)}, k);
				add(uRamp[7], 0.18 * (1.0 - smoothstep(0.12, 0.26, k)) * pow(max(1.0 - length(q - pos) / 0.35, 0.0), 2.0));
			}`
				)
				.join("\n")}
#else
			// The chips, springing out of the cracks from the second frame, slowing and falling; they blink out at the end.
			bool show = k > 0.02 && (k < 0.2 || (k < 0.26 && fract(k * 30.0) < 0.5));
			if (show) {
				${chips
					.map(
						(c, i) => `{
				vec2 pos = chipAt(${v2(c.from)}, ${v2(c.v)}, k);
				float a = ${f(c.spin)} * k + ${f(i * 0.7)};
				vec2 h = rot(-a) * (q - pos) / 1.25;
				float d = sdTri(h, ${v2(c.tri[0])}, ${v2(c.tri[1])}, ${v2(c.tri[2])}) * 1.25;
				if (d <= 0.0) {
					// A white glint on the edge toward the light (up and to the left, on the screen), a navy rim on the
					// edge away from it, and a pale face, bluer as the chip turns away.
					bool edge = d > -0.75 * uSPP;
					float side = dot(rot(a) * h, normalize(vec2(-0.6, 0.8)));
					if (edge && side > 0.05) put(4);
					else if (edge && side < -0.05) put(0);
					else put(sin(a * 1.3 + ${f(i)}) > -0.3 ? 3 : 2);
					return;
				}
			}`
					)
					.join("\n")}
			}
			// The cracks and the glint, on the first frame only: white light with a deep blue line beside it.
			if (k > 0.035) return;
			vec2 c = cellsFrom(AT);
			if (plusStamp(c, 2.0)) { put(4); return; }
			float best = 1e3;
			for (int j = 0; j < ${segs.length}; j++) best = min(best, sdSeg(q, SEG[j].xy, SEG[j].zw));
			if (best < 0.55 * uSPP) { put(4); return; }
			if (best < 1.35 * uSPP) { put(1); return; }
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "chip", glow: "glow", glsl, order: 2 })]);
}

// ---------------------------------------------------------------------------------------------------------
// The dodge, at the dodger's middle (the anchor, 1.8 studs over its feet, where the dodge reaction and the
// Flee cue play it), for a dodger that leaps back to the screen's right. Its read is blue wind, as the Perfect's
// is gold crescents and the parry's a white-cyan ring: three tall crescents of wind sweep round the body on the
// leap's side and run on with it (to 4.5 studs tall), blue speed streaks pull after it from where it stood, and ice
// glints blink there where the blow found nothing. Its feet kick a low cloud of dust toward the attacker (left):
// round puffs that roll out along the ground, each lit from the sun up and to the left (a pale top, a body, a
// shaded underside) and outlined in shade where it lies over the one behind it; they swell, lift a little and
// wear away into holes from their edges. Two small puffs stay behind under the leap, three pebbles hop out and
// two short skid marks run back to the right where the feet slid. BattleActors.trail draws the afterimage.
// `part` picks what one book draws: "wind" (dodge_dust, at the dodger's middle), "dust" (dodge_dust_feet, with `ground`
// 0: its origin is the dodger's feet, so the game lays it on the ground whatever the anchor's height; otherwise the
// dust floats at head height) or "all".

// The wind: crescents { radius (studs, across; 1.35 times as tall), width (art pixels), start (s) }, round a
// middle that runs from x0 to x1 studs with the leap over `life` seconds; streaks pulled after the body; glints.
function dodgeWind(ctx, ramp, { layer, glowLayer, ground, life = 0.25, x0 = -0.55, x1 = 0.8, order = 3 }) {
	const arcs = [
		[1.75, 5.0, 0.0],
		[2.25, 2.6, 0.02],
		[1.3, 2.2, 0.035],
	];
	const glsl = /* glsl */ `
		const vec3 ARC[3] = vec3[3](${arcs.map((a) => `vec3(${a.map(f).join(", ")})`).join(", ")});
		void draw() {
			if (P.y < ${f(ground)}) return;
			// The crescents of wind, opening toward the leap (the screen's right), tallest at the body.
			for (int j = 0; j < 3; j++) {
				vec3 A = ARC[j];
				float k = (uT - A.z) / ${f(life)};
				if (k < 0.0 || k >= 1.0) continue;
				vec2 c = vec2(mix(${f(x0)}, ${f(x1)}, ease3(k)) - 0.22 * float(j), 0.15);
				vec2 q = (P - c) / vec2(1.0, 1.35);
				float r = length(q);
				float a = atan(q.y, q.x);
				float half_ = mix(1.3, 0.85, k);
				float u = a / half_;
				if (abs(u) >= 1.0) continue;
				float R = A.x * mix(0.85, 1.12, ease3(k));
				float w = pow(1.0 - u * u, 1.2) * mix(A.y, 1.0, smoothstep(0.0, 1.0, k));
				float d = (r - R) / uSPP;
				bool gap = k > 0.5 && vnoise(vec2(u * 5.0 + float(j) * 3.3, float(j) * 7.1)) < (k - 0.5) * 2.2 - 0.1;
#ifdef SOFT
				if (!gap) add(uRamp[6], 0.38 * (1.0 - k) * pow(max(1.0 - max(abs(d) - 0.5 * w, 0.0) * uSPP / 0.45, 0.0), 2.0));
#else
				if (gap || w < 0.7 || abs(d) >= 0.5 * w) continue;
				float v = d / max(0.5 * w, 1e-3);
				put(v > 0.25 ? (k < 0.45 ? 5 : 6) : v > -0.35 ? 6 : 7);
				return;
#endif
			}
			// Speed streaks pulled after the body from where it stood, each running right and shortening.
			for (int i = 0; i < 9; i++) {
				vec4 h = hash41(float(i) * 5.7 + 3.1);
				float k = (uT - 0.035 * h.x) / mix(0.12, 0.2, h.y);
				if (k < 0.0 || k >= 1.0) continue;
				float y = mix(-1.35, 1.75, (float(i) + 0.8 * h.z) / 9.0);
				float len = mix(0.8, 2.0, h.w) * (1.0 - 0.55 * k);
				float head = mix(-1.5, -0.35, ease3(k)) + 0.35 * h.z;
				float tail = head - len;
				float t = (P.x - tail) / len;
				if (t < 0.0 || t > 1.0) continue;
				float thick = h.x < 0.35 && t > 0.55 ? 1.0 : 0.5;
#ifdef SOFT
				add(uRamp[6], 0.22 * (1.0 - k) * t * pow(max(1.0 - abs(P.y - y) / 0.2, 0.0), 2.0));
#else
				if (abs(P.y - y) < thick * uSPP) {
					put(t > 0.75 ? 5 : t > 0.35 ? 6 : 7);
					return;
				}
#endif
			}
			// Ice glints where the body stood, as the blow passes through nothing, blinking one after another.
			for (int i = 0; i < 5; i++) {
				vec4 h = hash41(float(i) * 2.3 + 8.0);
				float k = (uT - 0.03 - 0.045 * float(i) - 0.02 * h.x) / 0.13;
				if (k < 0.0 || k >= 1.0) continue;
				vec2 at = vec2(mix(-1.2, 0.2, h.y), mix(-0.9, 1.4, h.z));
#ifdef SOFT
				add(uRamp[6], 0.4 * (1.0 - k) * pow(max(1.0 - length(P - at) / 0.35, 0.0), 2.0));
#else
				float m = floor((k < 0.3 ? 3.0 : 2.0) * (1.0 - k * k) + 0.5);
				vec2 c = cellsFrom(at);
				if (m >= 1.0 && plusStamp(c, m)) {
					put(abs(c.x) + abs(c.y) < 1.0 ? 5 : 6);
					return;
				}
#endif
			}
		}
	`;
	return piece(ctx, { ramp, layer, glow: glowLayer, glsl, order });
}

function createDodgeKick(ctx, { ground = -1.8, part = "all" } = {}) {
	const ramp = DUST_KICK;
	// Each puff: where it rolls to (studs from the feet: across, and its middle's height over the ground), its
	// radius at its fullest, birth and life (seconds). A low row rolls out toward the attacker, largest nearest
	// the feet; a smaller row rides on it; two small puffs stay behind under the leap. Later puffs draw over
	// earlier ones.
	const puffs = [
		{ to: [-0.42, 0.34], r1: 0.38, birth: 0.0, life: 0.34 },
		{ to: [-0.94, 0.3], r1: 0.32, birth: 0.012, life: 0.32 },
		{ to: [-1.4, 0.25], r1: 0.26, birth: 0.024, life: 0.3 },
		{ to: [-1.78, 0.2], r1: 0.2, birth: 0.036, life: 0.27 },
		{ to: [-2.06, 0.15], r1: 0.14, birth: 0.048, life: 0.24 },
		{ to: [-0.72, 0.74], r1: 0.25, birth: 0.03, life: 0.3 },
		{ to: [-1.18, 0.6], r1: 0.19, birth: 0.045, life: 0.27 },
		{ to: [0.36, 0.2], r1: 0.19, birth: 0.03, life: 0.26 },
		{ to: [0.7, 0.14], r1: 0.13, birth: 0.05, life: 0.22 },
	].map((p) => ({ ...p, to: [p.to[0] * 1.25, p.to[1] * 1.15], r1: p.r1 * 1.25 }));
	const n = puffs.length;
	const list = (fn) => puffs.map(fn).join(", ");
	const glsl = /* glsl */ `
		const float GY = ${f(ground)};
		const int NP = ${n};
		const vec2 TO[NP] = vec2[NP](${list((p) => v2(p.to))});
		const vec3 LIFE[NP] = vec3[NP](${list((p) => `vec3(${f(p.r1)}, ${f(p.birth)}, ${f(p.life)})`)});
		// Puff i now: middle (xy), radius (z), age 0 to 1 (w; < 0 when it is not there). It rolls out from the
		// feet and swells, then lifts a little and thins as it wears.
		vec4 puff(int i) {
			vec3 L = LIFE[i];
			float k = (uT - L.y) / L.z;
			if (k < 0.0 || k >= 1.0) return vec4(0.0, 0.0, 0.0, -1.0);
			vec2 c = vec2(0.0, GY + 0.1) + (TO[i] - vec2(0.0, 0.1)) * ease3(min(k / 0.5, 1.0)) + vec2(-0.12 * k, 0.3 * k * k);
			float rad = mix(0.1, L.x, ease3(min(k / 0.45, 1.0))) * (1.0 - 0.2 * smoothstep(0.6, 1.0, k));
			return vec4(c, rad, k);
		}
		// How far p lies inside puff b (> 0 inside), worn into holes from its edge as it ages.
		float inside(vec4 b, vec2 p, int i) {
			vec2 d = (p - b.xy) / vec2(1.2, 1.0);
			float e = b.z - length(d);
			float wear = smoothstep(0.5, 1.0, b.w);
			if (wear > 0.0 && vnoise(p * 6.0 + float(i) * 3.1) < wear * 1.15 - 0.2 + 0.5 * (0.5 - e / max(b.z, 1e-3))) e = min(e, -0.01);
			return e;
		}
		void draw() {
#ifndef SOFT
			// Pebbles hopping out of the dust toward the attacker.
			for (int i = 0; i < 3; i++) {
				vec4 h = hash41(float(i) * 9.1 + 2.0);
				float k = uT - 0.01 - 0.03 * h.x;
				if (k < 0.0 || k > 0.3) continue;
				vec2 v = vec2(-mix(2.4, 4.0, h.y), mix(2.0, 3.2, h.z));
				vec2 p = vec2(0.0, GY + 0.1) + v * k + vec2(0.0, -16.0) * k * k;
				if (p.y < GY + 0.03) continue;
				if (dotStamp(cellsFrom(p), 0.0)) {
					put(0);
					return;
				}
			}
			// The puffs: the topmost one here, and whether a later puff's edge lies just above it.
			int top = -1;
			vec4 tb = vec4(0.0);
			bool contour = false;
			for (int i = 0; i < NP; i++) {
				vec4 b = puff(i);
				if (b.w < 0.0) continue;
				// The ground hides what would lie under it.
				float e = P.y < GY - 0.03 ? -1.0 : inside(b, P, i);
				if (e > 0.0) {
					top = i;
					tb = b;
					contour = false;
				} else if (top >= 0 && e > -0.75 * uSPP && P.y < b.y + 0.3 * b.z) {
					// Just outside a puff drawn over the one here, below its middle: its shadow on the puff behind.
					contour = true;
				}
			}
			if (top >= 0) {
				if (contour) { put(2); return; }
				vec2 nn = (P - tb.xy) / max(tb.z, 1e-3);
				float l = dot(nn, normalize(vec2(-0.6, 0.8)));
				float rim = length(nn);
				// Sunlit dust is pale: a cream rim toward the sun, a light body, a shaded underside and, along
				// the bottom of the rim away from the sun, its darkest tone.
				int c = 3;
				if (l > 0.3 && rim > 0.45) c = tb.w < 0.5 ? 4 : 3;
				else if (l < -0.25) c = rim > 0.75 && l < -0.5 ? 1 : 2;
				put(c);
				return;
			}
			// Skid marks: two short dark lines on the ground that run back to the right, then shorten away.
			for (int j = 0; j < 2; j++) {
				float y = GY + (j == 0 ? 0.0 : 0.1);
				float x0 = j == 0 ? -0.05 : 0.15;
				float grow = ease3(clamp(uT / 0.1, 0.0, 1.0)) * (j == 0 ? 1.1 : 0.75);
				float fade = smoothstep(0.12, 0.4, uT);
				float a = x0 + grow * fade;
				float b = x0 + grow;
				if (abs(P.y - y) < 0.5 * uSPP && P.x > a && P.x < b) {
					put(P.x > b - 0.15 ? 0 : 1);
					return;
				}
			}
#endif
		}
	`;
	const pieces = [];
	if (part !== "wind") pieces.push(piece(ctx, { ramp, layer: "dust", glsl, order: 1 }));
	if (part !== "dust") pieces.push(dodgeWind(ctx, ramp, { layer: "dust", glowLayer: "glow", ground }));
	if (pieces.length === 0) throw new Error(`dodge: no part ${part}`);
	return assemble(ramp, pieces);
}

// ---------------------------------------------------------------------------------------------------------
// The kinds that perfectBurst draws besides the Perfect (books.js `options.kind`).
const KINDS = {
	crit: createCritSpray,
	clang: createParryClang,
	parry: createParrySparks,
	breakShield: createBreakShield,
	breakLight: createBreakLight,
	chip: createShieldCrack,
	dodge: createDodgeKick,
};

// The Perfect hit's ring on the ground, a floor book (drawn straight down; the origin is its middle, under the
// target), for the battle camera, which foreshortens the ground to `squash` of its depth. A thin saturated gold
// ring runs out to `reach` studs, breaking into arcs from a third of its life; a fainter orange ring trails it.
// Each ring keeps one thickness on the screen: an art pixel or two across at its sides and about five times
// that in depth at its near and far sides, which the camera's pitch squashes back to the same. The glow is the
// pool of light the hit casts on the floor: bright under the target as it lands, then spreading and fading.
export function createPerfectRingFloor(ctx, { kind = "perfect", ...options } = {}) {
	if (kind !== "perfect") {
		const make = FLOOR_KINDS[kind];
		if (!make) throw new Error(`perfectRingFloor: no kind ${kind}`);
		return make(ctx, options);
	}
	return ringFloor(ctx, { ramp: FLOOR_GOLD, ...options });
}

// The ring on the floor of a Perfect (FLOOR_GOLD) or a parry (FLOOR_CYAN), round `at` (studs on the ground from the
// book's origin).
function ringFloor(ctx, { ramp, at = [0, 0], start = 0, reach = 4.6, life = 0.44, squash = Math.sin(12 * RAD) }) {
	const glsl = /* glsl */ `
		// How far p lies from a ring of radius R on the screen, in art pixels across, as the camera sees it.
		float onScreen(vec2 p, float R) {
			float r = length(p);
			vec2 n = r > 1e-4 ? p / r : vec2(1.0, 0.0);
			return (r - R) / sqrt(n.x * n.x + n.y * n.y / ${f(squash * squash)}) / uSPP;
		}
		void draw() {
			float k = (uT - ${f(start)}) / ${f(life)};
			if (k < 0.0 || k >= 1.0) return;
			float g = ease3(k);
			float R = mix(0.5, ${f(reach)}, g);
			P -= ${v2(at)};
			float a = atan(P.y, P.x);
#ifdef SOFT
			// The pool: a warm disc under the target as the hit lands, spreading and fading.
			float pool = (1.0 - smoothstep(0.0, 0.85, k));
			vec2 e = P * vec2(1.0, 1.0);
			float rp = length(e) / mix(1.6, 3.8, ease3(min(k / 0.6, 1.0)));
			add(uRamp[3], 0.55 * pool * pow(max(1.0 - rp, 0.0), 1.5));
			add(uRamp[2], 0.35 * (1.0 - 0.8 * k) * pow(max(1.0 - abs(length(P) - R) / 0.45, 0.0), 2.0));
#else
			float w = mix(2.2, 1.0, g);
			float d = onScreen(P, R);
			bool broken = k > 0.34 && vnoiseX(vec2((a / TAU + 0.5) * 14.0, 3.3), 14.0) < (k - 0.34) / 0.66 * 0.8;
			if (abs(d) < 0.5 * w && !broken) {
				put(d > 0.25 * w ? (k < 0.5 ? 4 : 3) : k < 0.55 ? 3 : 2);
				return;
			}
			float R2 = R * 0.72;
			float d2 = onScreen(P, R2);
			bool broken2 = k > 0.2 && vnoiseX(vec2((a / TAU + 0.5) * 10.0, 8.1), 10.0) < (k - 0.2) / 0.8 * 1.1;
			if (k > 0.08 && abs(d2) < 0.5 && !broken2) put(k < 0.5 ? 1 : 0);
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "ring", glow: "glow", glsl, order: 1 })]);
}

// The ring under whoever acts, a floor book (drawn straight down; its origin is the unit's feet) for the battle
// camera, on a loop of `period` seconds: a thin gold ring `radius` studs round the feet, one art pixel on the
// screen (its near and far sides 1 / squash times as deep, which the camera's pitch squashes back), its far half
// deeper gold; four small diamond ticks on it that turn a quarter turn a loop (a turn every four loops, so the
// loop closes), and a shine that runs round it once a loop. The glow hugs the line and breathes with the loop;
// BattleActors' spotlight lights the ground inside it.
function createTurnRingFloor(ctx, { period = 1.2, radius = 1.55, squash = Math.sin(12 * RAD) } = {}) {
	const ramp = TURN_GOLD;
	const glsl = /* glsl */ `
		// Screen-space offsets (art pixels across) of p from a point q on the ground.
		vec2 seen(vec2 p) { return vec2(p.x, p.y * ${f(squash)}) / uSPP; }
		float onScreen(vec2 p, float R) {
			float r = length(p);
			vec2 n = r > 1e-4 ? p / r : vec2(1.0, 0.0);
			return (r - R) / sqrt(n.x * n.x + n.y * n.y / ${f(squash * squash)}) / uSPP;
		}
		void draw() {
			float t = uT / ${f(period)};
			float d = onScreen(P, ${f(radius)});
			float a = atan(P.y, P.x);
#ifdef SOFT
			float breathe = 0.3 + 0.12 * cos(t * TAU);
			add(uRamp[1], breathe * pow(max(1.0 - abs(d) / 2.2, 0.0), 2.0));
#else
			// The ticks: small diamonds on the screen, a quarter turn a loop.
			for (int i = 0; i < 4; i++) {
				float ai = float(i) * PI * 0.5 + PI * 0.25 - t * PI * 0.5;
				vec2 c = seen(P - vec2(cos(ai), sin(ai)) * ${f(radius)});
				float m = abs(c.x) + abs(c.y);
				if (m <= 2.2) {
					put(m < 1.1 ? 3 : 2);
					return;
				}
			}
			if (abs(d) < 0.55) {
				float sh = mod(a / TAU - t, 1.0);
				float shine = min(sh, 1.0 - sh);
				put(shine < 0.025 ? 3 : shine < 0.07 ? 2 : P.y > 0.0 ? 0 : 1);
			}
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "ring", glow: "glow", glsl, order: 1 })]);
}

// The parry's ring on the floor, at the parrier's feet: a cyan ring that runs out from under the blades to 3.6
// studs, where parry_burst's dome meets the ground, and a cool pool of light that spreads and fades.
function createParryRingFloor(ctx, { reach = 3.6, life = 0.38 } = {}) {
	return ringFloor(ctx, { ramp: FLOOR_CYAN, at: [PARRY_AT[0], 0], reach, life });
}

const FLOOR_KINDS = {
	turn: createTurnRingFloor,
	parry: createParryRingFloor,
};

void rng;
void BREAK_LIGHT;
void GLASS_SHIELD;
void DUST_KICK;
void PARRY_LIGHT;
void TURN_GOLD;
void FLOOR_CYAN;
