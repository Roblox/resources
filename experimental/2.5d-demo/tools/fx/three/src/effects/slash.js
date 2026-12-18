import { burst, cracks, glint, puffs, ring } from "../bits.js";
import { RAD, assemble, f, particles, piece, v2 } from "../flat.js";
import { capsules, pool } from "./impact.js";

// The melee cuts: the fighter's combo, Heavy Cleave, Dash Strike, Ember Slash, the counters and the goblin's
// blow. Each book's origin is the target's middle (BattleActors.anchor, 1.8 studs over its feet), where the
// battle plays its cues and BattleFeedback its reactions, so the ground under the target is FEET below it. A
// floor book (`*_floor`) lies on the ground under the target instead: its origin is the feet.
//
// The reference's sword arcs are crescents of light with a hot edge on the leading part of the cut, no dark rim,
// capsule sparks flung along the cut and warm light on the ground; its plain Attack draws the blade's
// trail white with a pale cyan rim over a warm gold burst. So the fighter's cuts are cold steel light, a white edge
// cooling through pale cyan to steel blue, and their sparks and the hit under them (hit_spark) are warm gold: the cut
// and the impact read apart on the gold stage. The counters are richer gold, Ember Slash fire, and the goblin's blow
// crimson with a hot orange edge (the dodge-and-parry reference's foe cuts). Each ramp keeps its top colours (luma over 0.9) for the
// fresh leading edge and the impact frames only, so the bloom keeps its hue.
const FEET = -1.8;

// The fighter's cuts: the sparks' 0 orange, 1 amber and 2 gold, then the blade's 3 steel blue, 4 sky cyan, 5 pale
// cyan (0.84 luma), 6 cool white (its freshest edge) and 7 cream white (the cut's flash, frames of the hit only).
const BLADE = [
	[228, 124, 40],
	[250, 172, 62],
	[255, 212, 112],
	[70, 136, 200],
	[118, 188, 234],
	[178, 222, 246],
	[226, 242, 252],
	[255, 250, 236],
];
// The counters' gold: 0 deep gold-orange, 1 orange-gold, 2 gold, 3 yellow-gold, 4 pale gold, 5 cream.
const GILT = [
	[196, 96, 22],
	[234, 146, 34],
	[252, 192, 58],
	[255, 222, 106],
	[255, 228, 138],
	[255, 248, 222],
];
// The goblin's blow: 0 a chip's dark, 1 dark crimson, 2 crimson, 3 red-orange, 4 hot orange, 5 orange-yellow.
const CRIMSON = [
	[64, 14, 20],
	[100, 16, 26],
	[170, 30, 34],
	[220, 70, 40],
	[255, 170, 70],
	[255, 224, 150],
];
// Ember Slash: 0 red (the tongues' tips), 1 red-orange, 2 orange, 3 amber, 4 yellow (the core band), 5 pale.
const EMBER = [
	[196, 52, 28],
	[232, 92, 32],
	[250, 140, 42],
	[255, 184, 66],
	[255, 214, 112],
	[255, 240, 190],
];
// Heavy Cleave: the soil's dark (0), the road's dust (1 shadow, 2 body, 3 light), then the blade (4 orange,
// 5 gold, 6 light gold, 7 cream).
const CLEAVE = [
	[78, 60, 52],
	[110, 84, 60],
	[150, 118, 82],
	[196, 168, 128],
	[228, 124, 40],
	[250, 176, 70],
	[255, 218, 140],
	[255, 244, 214],
];
// The Dash Strike's streak: 0 blue, 1 sky, 2 pale blue, 3 near white.
const STREAK = [
	[70, 120, 200],
	[120, 170, 236],
	[190, 220, 255],
	[236, 244, 255],
];
const RAMPS = { blade: BLADE, gilt: GILT, crimson: CRIMSON, ember: EMBER, cleave: CLEAVE };
// The fighter's cuts take BLADE's steel light, from cream white at the fresh outer edge to steel blue; their sparks
// are warm, cream at a fresh spark's head, then gold, amber and orange, with orange edges on the fat ones.
const BLADE_LOOK = { bands: [6, 5, 4, 4, 3], cuts: [1.07, 0.8, 0.62, 0.44], across: 0.5, fresh: 0.65 };
const WARM_SPARKS = { core: [0, 1, 2, 7], edge: [0, 1, 2], emberCore: [0, 1, 2], emberEdge: [0, 0, 1], glow: { colour: 2, alpha: 0.3, reach: 2 } };

// How an arc takes its colours (ramp indices in `bands`, hottest first). Its heat is across * `across` +
// fresh * `fresh` (across 1 on the outer edge and 0 on the inner; fresh 1 as the tip passes and 0 when that part
// is gone), and `cuts` (falling) split it into the bands. With `core` the heat runs from a band at `core` across
// the smear instead of from the outer edge (a fire's core). `solid` draws the whole smear in one colour.
const LOOK = { bands: [5, 4, 3, 2, 1], cuts: [1.0, 0.8, 0.62, 0.44], across: 0.5, fresh: 0.65 };

// A blade's smear: a crescent swept along an arc on the screen's plane. The arc is a circle of `radius` around
// `centre`, squashed to `squash` across its `tilt` (an ellipse), from angle `from` to `to` (degrees in the arc's
// own space; to < from sweeps clockwise). The blade's tip passes along the outer edge over `swing` seconds from
// `start`, easing out (`ease` "in": speeding up, a blow into the ground). Each part of the smear is `width` thick
// (radially, so a squashed arc shows thinner across its flat sides) when the tip passes, keeps fresh for `hold`,
// then thins away over `life` (`fadeW` 0 keeps its width: an afterimage) and, past `breakAt` of its life,
// breaks into dashes. `swell` [at, from, over] draws it `from` times as thick until `at`, then swells to full
// over `over`. `jag` rags the inner edge (a crude blade) and `jagOut` the outer; `flame` licks `flame.size` of
// fire out of the outer edge in `flame.tongues` tongues, coloured `flame.bands` from the edge to the tips.
// `hollow` opens the smear's middle wherever it stands more than `hollow.least` art pixels thick on the screen: its
// outer edge stays solid for `hollow.edge` of that thickness (2 art pixels at least) and its inner edge for one art
// pixel (ramp colour `hollow.rim`), and between them only speed lines run along the cut, one art pixel thick every
// `hollow.gap`, broken into dashes (`hollow.lines`: their colour while fresh, then once old), so a broad cut never
// covers its target with a slab of light.
function arcGlsl(a, look, glow) {
	const L = { ...LOOK, ...look };
	const fl = a.flame ?? { size: 0, tongues: 3, noise: 0.3, bands: [3, 2, 1, 0] };
	const ho = a.hollow ? { least: 4, edge: 0.3, gap: 3, lines: [3, 2], rim: 2, ...a.hollow } : null;
	const sw = a.swell ?? [0, 1, 0.01];
	const easeIn = a.ease === "in";
	const colour = (v) =>
		L.solid !== undefined ? `${L.solid}` : L.cuts.map((c, i) => `${v} > ${f(c)} ? ${L.bands[i]} : `).join("") + `${L.bands[L.bands.length - 1]}`;
	const heat = L.core !== undefined ? `(1.0 - 2.0 * abs(across - ${f(L.core)})) * ${f(L.across)} + fr * ${f(L.fresh)}` : `across * ${f(L.across)} + fr * ${f(L.fresh)}`;
	const flameBands = fl.bands.map((k, i) => (i < fl.bands.length - 1 ? `out_ < ${f((i + 1) / fl.bands.length)} ? ${k} : ` : `${k}`)).join("");
	return /* glsl */ `
		const vec2 O = ${v2(a.centre)};
		const float R = ${f(a.radius)};
		const float W = ${f(a.width)};
		const float A0 = ${f(a.from * RAD)};
		const float SWEEP = ${f((a.to - a.from) * RAD)};
		const float TILT = ${f((a.tilt ?? 0) * RAD)};
		const float SQ = ${f(a.squash ?? 1)};
		const float START = ${f(a.start)};
		const float SWING = ${f(a.swing)};
		const float LIFE = ${f(a.life)};
		const float HOLD = ${f(a.hold ?? 0)};
		const float SEED = ${f(a.seed ?? 1)};
		const float BREAK = ${f(a.breakAt ?? 0.45)};

		// When the tip passes u (0 to 1 along the sweep), and how far along it is at time t.
		float passAt(float u) { return START + SWING * ${easeIn ? "sqrt(max(u, 0.0))" : "(1.0 - pow(max(1.0 - u, 0.0), 1.0 / 3.0))"}; }
		float tipAt(float t) { float x = clamp((t - START) / SWING, 0.0, 1.0); return ${easeIn ? "x * x" : "ease3(x)"}; }

		// p in the arc's space: (how far along the sweep, 0 to 1; distance from the centre).
		vec2 arcSpace(vec2 p) {
			vec2 q = rot(-TILT) * (p - O);
			q.y /= SQ;
			float span = abs(SWEEP);
			float da = mod((atan(q.y, q.x) - A0) * sign(SWEEP), TAU);
			if (da > 0.5 * (TAU + span)) da -= TAU;
			return vec2(da / span, length(q));
		}

		float widthAt(float u, float fresh, float since) {
			float w = W * pow(max(sin(PI * u), 0.0), ${f(a.taper ?? 0.55)}) * pow(clamp(fresh, 0.0, 1.0), ${f(a.fadeW ?? 0.8)}) * smoothstep(0.0, 0.3 * SWING, since);
			return w * mix(${f(sw[1])}, 1.0, smoothstep(${f(sw[0])}, ${f(sw[0] + sw[2])}, uT));
		}

		// <= 0 inside the smear. b runs from 0 on the outer edge to 1 on the inner; fresh from 1 as the tip
		// passes to 0 when that part is gone.
		float smear(vec2 p, out float b, out float fresh) {
			vec2 ur = arcSpace(p);
			float u = ur.x;
			float r = ur.y;
			float uc = clamp(u, 0.0, 1.0);
			float since = uT - passAt(uc);
			float age = max(since - HOLD, 0.0) / LIFE;
			fresh = 1.0 - age;
			float w = widthAt(uc, fresh, since);
			float outer = R;
			${
				fl.size > 0
					? `// Tongues of flame along the outer edge, running back along the cut.
			float wave = 0.5 + 0.5 * sin(u * TAU * ${f(fl.tongues)} + uT * 30.0 + ${f(fl.noise)} * 2.0 * vnoise(vec2(u * 5.0 + SEED, uT * 4.0)));
			outer += ${f(fl.size)} * pow(wave, 3.0) * (1.0 - ${f(fl.noise)} + ${f(fl.noise)} * vnoise(vec2(u * 7.0, uT * 6.0 + SEED))) * pow(max(sin(PI * uc), 0.0), 0.7) * step(0.0, since) * clamp(fresh * 1.5, 0.0, 1.0);`
					: ""
			}
			float inner = R - w;
			${a.jag ? `inner += ${f(a.jag)} * w * (vnoise(vec2(u * 15.0 + SEED, 3.7)) - 0.4);` : ""}
			${a.jagOut ? `outer -= ${f(a.jagOut)} * w * 0.35 * vnoise(vec2(u * 23.0 + SEED, 8.1));` : ""}
			b = clamp((outer - r) / max(outer - inner, 1e-4), 0.0, 1.0);
			float d = max(r - outer, inner - r);
			bool gone = u < 0.0 || u > 1.0 || since < 0.0 || age >= 1.0 || w <= 0.001;
			if (!gone && age > BREAK) gone = vnoise(vec2(u * ${f(a.dashes ?? 8)} + SEED * 3.1, SEED)) < (age - BREAK) / (1.0 - BREAK) * 1.1;
			return gone ? max(d, 0.0) + 1.0 : d;
		}

		void draw() {
			float b;
			float fr;
#ifdef SOFT
			float uHead = tipAt(uT);
			float uTail = tipAt(uT - LIFE - HOLD);
			if (uT < START || uTail >= 1.0) return;
			float uc = clamp(arcSpace(P).x, uTail, uHead);
			float since = uT - passAt(uc);
			float fresh = clamp(1.0 - max(since - HOLD, 0.0) / LIFE, 0.0, 1.0);
			float w = widthAt(uc, fresh, since);
			float an = A0 + SWEEP * uc;
			vec2 c = O + rot(TILT) * (vec2(cos(an), sin(an) * SQ) * (R - 0.5 * w));
			float d = max(length(P - c) - 0.5 * w * mix(SQ, 1.0, 0.5), 0.0);
			add(uRamp[${glow.colour}], ${f(glow.alpha)} * pow(fresh, 1.8) * pow(max(1.0 - d / ${f(glow.reach)}, 0.0), 2.0));
#else
			if (smear(P, b, fr) > 0.0) return;
			${
				fl.size > 0
					? `// Flame tongues past the blade's edge cool from the edge out to their tips.
			float r = arcSpace(P).y;
			if (r > R) {
				float out_ = clamp((r - R) / ${f(fl.size)}, 0.0, 0.999);
				put(${flameBands});
				return;
			}`
					: ""
			}
			${
				ho
					? `// The hollow: how thick the smear stands on the screen here (the arc space's stretch along the way out
			// of the arc), and how far in from its outer and inner edges this pixel lies, in art pixels.
			{
				vec2 hq = rot(-TILT) * (P - O);
				hq.y /= SQ;
				float hr = max(length(hq), 1e-4);
				float stretch = length(rot(TILT) * vec2(hq.x, hq.y / SQ)) / hr;
				float huc = clamp(arcSpace(P).x, 0.0, 1.0);
				float hsince = uT - passAt(huc);
				float hfresh = 1.0 - max(hsince - HOLD, 0.0) / LIFE;
				float thick = widthAt(huc, hfresh, hsince) / max(stretch, 1e-3) / uSPP;
				if (thick > ${f(ho.least)}) {
					float fromOut = b * thick;
					float fromIn = (1.0 - b) * thick;
					float edgePx = max(2.0, ${f(ho.edge)} * thick);
					if (fromIn < 1.0) {
						put(${ho.rim});
						return;
					}
					if (fromOut > edgePx) {
						float s = floor(fromOut - edgePx);
						if (mod(s, ${f(ho.gap)}) < ${f(ho.gap - 1)}) return;
						if (vnoise(vec2(huc * 34.0 + s * 3.1, SEED * 1.7)) < 0.4) return;
						put(hfresh > 0.55 ? ${ho.lines[0]} : ${ho.lines[1]});
						return;
					}
				}
			}`
					: ""
			}
			float across = 1.0 - b;
			float v = ${heat};
			put(${colour("v")});
#endif
		}
	`;
}

// GLSL for the arcs' points, for particles that start on them: arcPoint(k, u, inset) is the point of arc k a
// share u along its sweep, `inset` studs inside its outer edge; arcPass(k, u) is when the tip passes it;
// arcOut(k, u) points out of the arc there and arcAlong(k, u) along the blade's motion.
function arcPoints(arcs) {
	const branch = (fn) => arcs.map((a, k) => `${k < arcs.length - 1 ? `if (k == ${k}) ` : ""}{ ${fn(a)} }`).join(" else ");
	const point = (a) =>
		`float ang = ${f(a.from * RAD)} + ${f((a.to - a.from) * RAD)} * u; return ${v2(a.centre)} + rot(${f((a.tilt ?? 0) * RAD)}) * (vec2(cos(ang), sin(ang) * ${f(a.squash ?? 1)}) * (${f(a.radius)} - inset));`;
	const pass = (a) => `return ${f(a.start)} + ${f(a.swing)} * ${a.ease === "in" ? "sqrt(max(u, 0.0))" : "(1.0 - pow(max(1.0 - u, 0.0), 1.0 / 3.0))"};`;
	return /* glsl */ `
		vec2 arcPoint(int k, float u, float inset) { ${branch(point)} }
		float arcPass(int k, float u) { ${branch(pass)} }
		vec2 arcOut(int k, float u) { return normalize(arcPoint(k, u, 0.0) - arcPoint(k, u, 0.2)); }
		vec2 arcAlong(int k, float u) { return normalize(arcPoint(k, min(u + 0.02, 1.0), 0.0) - arcPoint(k, max(u - 0.02, 0.0), 0.0)); }
	`;
}

// The point of arc `a` a share u along its sweep, on its outer edge (in JavaScript, for pieces placed on it).
function arcAt(a, u) {
	const ang = (a.from + (a.to - a.from) * u) * RAD;
	const t = (a.tilt ?? 0) * RAD;
	const [x, y] = [Math.cos(ang) * a.radius, Math.sin(ang) * a.radius * (a.squash ?? 1)];
	return [a.centre[0] + x * Math.cos(t) - y * Math.sin(t), a.centre[1] + x * Math.sin(t) + y * Math.cos(t)];
}

// A shockwave on the ground (for a floor book, whose P is studs on the ground): a band round `at` whose leading
// edge runs out from `from` to `to` studs over `life`, easing out, `width` thick thinning to `widthEnd`. Its colours
// (`bands`, ramp indices) run from the leading edge back: bands[0] only while it is new (`hot`, a share of its life),
// then bands[1] to bands[3]. Its trailing edge is ragged, and it frays into pieces over the last `breakup` of its
// life.
function shock(ctx, ramp, { layer, at = [0, 0], start = 0, life = 0.3, from = 0.5, to = 3, width = 0.6, widthEnd = 0.25, bands, hot = 0.15, breakup = 0.5, seed = 1, order = 1 }) {
	const glsl = /* glsl */ `
		void draw() {
			float k = (uT - ${f(start)}) / ${f(life)};
			if (k < 0.0 || k >= 1.0) return;
			float g = ease3(k);
			float R = mix(${f(from)}, ${f(to)}, g);
			float w = mix(${f(width)}, ${f(widthEnd)}, g);
			vec2 q = P - ${v2(at)};
			float r = length(q);
			float a = atan(q.y, q.x);
			float x = (R - r) / w;
			if (x < 0.0 || x > 1.0) return;
			if (x > 0.45 + 0.55 * vnoise(vec2(a * 7.0 + ${f(seed * 3.1)}, r * 2.5))) return;
			if (vnoise(vec2(a * 3.5 + ${f(seed * 7.3)}, ${f(seed)})) < (k - ${f(1 - breakup)}) / ${f(breakup)}) return;
#ifndef SOFT
			put(x < 0.22 && k < ${f(hot)} ? ${bands[0]} : x < 0.4 ? ${bands[1]} : x < 0.7 ? ${bands[2]} : ${bands[3]});
#endif
		}
	`;
	return piece(ctx, { ramp, layer, glsl, order });
}

// The reference's capsule sparks and embers off the arcs' paths as the tip passes (each arc of `arcs` in turn). Two
// kinds, so that they never read as a comb of parallel sticks:
// - sparks (a share `spray` of `count`), from `sparkFrom` to `sparkTo` of the sweep (the blade's follow-through
//   past the target, more of them toward the end): flung fast along the blade's motion, turned `turn` [least, most] radians
//   toward the outside of the arc (negative: its inside), at `speed` studs a second; `drag` stops them hard, so
//   each is a long hot streak for a frame or two, then a short dot, out by `life`.
// - embers (the rest), from `from` to `to` of the sweep: they leave the edge slowly (`drift` studs a second) anywhere outward and a little up, float,
//   sink and flicker out by `emberLife`, cooling from gold to deep orange (never to a dark colour).
// A share `three` of the sparks are 3-pixel pills and up to `two` 2-pixel ones (the rest 1 pixel). None falls through
// the ground at `floor` (studs from the origin). Colours are ramp indices, coolest first (capsules()); `core` and
// `edge` serve the sparks, `emberCore` and `emberEdge` the embers.
function embers(ctx, ramp, arcs, { count, seed = 5, from = 0.15, to = 0.97, sparkFrom = 0.55, sparkTo = 1.0, spray = 0.55, speed = [9, 18], turn = [0.15, 0.95], drag = 6, gravity = [0, -9], life = [0.14, 0.26], delay = [0.0, 0.03], two = 0.55, three = 0, stretch = 0.6, len = [3, 10], drift = [1.4, 4.0], rise = 0.6, emberLife = [0.24, 0.4], emberDelay = [0.01, 0.07], emberGravity = [0, -3.5], core, edge, emberCore = null, emberEdge = null, heat = [1, 0.15], floor = FEET + 0.05, glow = { colour: 2, alpha: 0.4, reach: 2 } }) {
	const nSpark = Math.round(count * spray);
	const where = (a, b, p) => /* glsl */ `
		int k = int(mod(fi, ${f(arcs.length)}));
		float u = mix(${f(a)}, ${f(b)}, pow(r.x, ${f(p)}));
	`;
	const pieces = [];
	if (nSpark > 0)
		pieces.push(
			capsules(ctx, ramp, {
				layer: "sparks",
				glowLayer: "glow",
				count: nSpark,
				seed,
				extra: arcPoints(arcs),
				spawn: /* glsl */ `
					${where(sparkFrom, sparkTo, 0.7)}
					o = arcPoint(k, u, r.y * 0.15);
					float th = mix(${f(turn[0])}, ${f(turn[1])}, s.w);
					v = (arcAlong(k, u) * cos(th) + arcOut(k, u) * sin(th)) * mix(${f(speed[0])}, ${f(speed[1])}, r.z * r.z);
					birth = arcPass(k, u) + mix(${f(delay[0])}, ${f(delay[1])}, r.w);
					life = mix(${f(life[0])}, ${f(life[1])}, s.x);
					size = s.y < ${f(three)} ? 3.0 : s.y < ${f(two)} ? 2.0 : 1.0;
				`,
				drag,
				gravity,
				stretch,
				len,
				core,
				edge,
				heat,
				floor,
				glow,
			})
		);
	if (count - nSpark > 0)
		pieces.push(
			capsules(ctx, ramp, {
				layer: "sparks",
				glowLayer: "glow",
				count: count - nSpark,
				seed: seed + 17,
				extra: arcPoints(arcs),
				spawn: /* glsl */ `
					${where(from, to, 1)}
					o = arcPoint(k, u, 0.05 + r.y * 0.3);
					float th = (s.w - 0.5) * 2.2;
					vec2 dir = normalize(arcOut(k, u) * cos(th) + arcAlong(k, u) * sin(th) + vec2(0.0, ${f(rise)}));
					v = dir * mix(${f(drift[0])}, ${f(drift[1])}, r.z);
					birth = arcPass(k, u) + mix(${f(emberDelay[0])}, ${f(emberDelay[1])}, r.w);
					life = mix(${f(emberLife[0])}, ${f(emberLife[1])}, s.x);
					size = s.y < 0.7 ? 2.0 : 1.0;
				`,
				drag: 2.5,
				gravity: emberGravity,
				stretch: 0.35,
				len: [1, 3],
				core: emberCore ?? core,
				edge: emberEdge ?? edge,
				heat: [0.9, 0],
				flicker: 0.5,
				floor,
				glow: { ...glow, alpha: glow.alpha * 0.8, reach: 1.5 },
				order: 2,
			})
		);
	return pieces;
}

// The cut's flash on the hit: a lens of light `length` studs long through `at` (the contact), turned `angle` degrees,
// that opens from a hairline to `width` studs thick over `grow` from `start`, holds for `hold`, then thins to a
// hairline and out while it stretches a fifth longer over `fade`. Its middle is bands[0], cooling through the rest to
// its edges and its ends. It is the blade passing through the target, drawn over the hit's burst (hit_spark).
function cutFlash(ctx, ramp, { layer = "sparks", glowLayer = "glow", at = [0, 0], angle = 0, length = 5, width = 0.5, start = 0.04, grow = 0.012, hold = 0.025, fade = 0.04, bands, glow = { colour: 5, alpha: 0.32, reach: 0.6 }, order = 7 }) {
	const n = bands.length;
	const glsl = /* glsl */ `
		const int BANDS[${n}] = int[${n}](${bands.join(", ")});
		void draw() {
			float k = uT - ${f(start)};
			if (k < 0.0) return;
			float e = clamp((k - ${f(grow + hold)}) / ${f(fade)}, 0.0, 1.0);
			if (e >= 1.0) return;
			float g = ease3(clamp(k / ${f(grow)}, 0.0, 1.0));
			vec2 q = rot(${f(-angle * RAD)}) * (P - ${v2(at)});
			float L = 0.5 * ${f(length)} * (0.6 + 0.4 * g) * (1.0 + 0.2 * e);
			float u = q.x / L;
			if (abs(u) >= 1.0) return;
			float hw = max(0.5 * ${f(width)} * g * (1.0 - e) * pow(1.0 - u * u, 0.9), 0.55 * uSPP * (1.0 - smoothstep(0.7, 1.0, e)) * step(abs(u), 0.92));
			float d = abs(q.y) - hw;
#ifdef SOFT
			add(uRamp[${glow.colour}], ${f(glow.alpha)} * (1.0 - e) * pow(max(1.0 - max(d, 0.0) / ${f(glow.reach)}, 0.0), 2.0));
#else
			if (d > 0.0) return;
			float h = abs(q.y) / max(hw, 1e-4) * 0.75 + 0.35 * abs(u) * abs(u) + 0.6 * e;
			put(BANDS[clamp(int(floor(h * ${f(n)})), 0, ${n - 1})]);
#endif
		}
	`;
	return piece(ctx, { ramp, layer, glow: glowLayer, glsl, order });
}

// Tongues of flame that the blade leaves behind it (Ember Slash): `count` teardrops born on arc k's path as its tip
// passes (from `from` to `to` of the sweep, `inset` studs inside its outer edge), each `height` [least, most] studs
// tall and `base` studs round at its foot. Each leaps up to its height in its first third, sways, rises at `rise`
// studs a second and drifts back against the blade's motion, then shrinks to its tip and goes out by `life`. Its
// colours run from `bands[0]` at the hot middle of its foot through the rest to its tip, and cool as it dies.
function tongues(ctx, ramp, arcs, { count, seed = 3, from = 0.05, to = 0.95, inset = 0.35, height = [0.6, 1.1], base = 0.2, rise = 2.2, life = [0.16, 0.26], delay = [0.0, 0.03], bands, glow = { colour: 2, alpha: 0.5, reach: 0.4 }, layer = "arc", order = 0 }) {
	const n = bands.length;
	const glsl = /* glsl */ `
		${arcPoints(arcs)}
		const int BANDS[${n}] = int[${n}](${bands.join(", ")});
		void draw() {
			for (int i = 0; i < ${count}; i++) {
				float fi = float(i);
				vec4 r = hash41(fi * 6.13 + ${f(seed * 9.7)});
				vec4 s = hash41(fi * 2.71 + ${f(seed * 4.1 + 3.0)});
				int k = int(mod(fi, ${f(arcs.length)}));
				float u = mix(${f(from)}, ${f(to)}, (fi + 0.5 + 0.95 * (r.x - 0.5)) / ${f(count)});
				float birth = arcPass(k, u) + mix(${f(delay[0])}, ${f(delay[1])}, r.y);
				float life = mix(${f(life[0])}, ${f(life[1])}, r.z);
				float age = uT - birth;
				if (age < 0.0 || age >= life) continue;
				float a = age / life;
				vec2 foot = arcPoint(k, u, ${f(inset)}) + vec2(0.0, ${f(rise)} * age) - arcAlong(k, u) * 1.2 * age;
				float H = mix(${f(height[0])}, ${f(height[1])}, r.w * r.w) * smoothstep(0.0, 0.33, a) * (1.0 - 0.75 * smoothstep(0.55, 1.0, a));
				float rB = ${f(base)} * mix(0.8, 1.2, s.x) * (1.0 - 0.6 * smoothstep(0.5, 1.0, a));
				vec2 q = P - foot;
				float y = q.y;
				// It sways: its upper part bends with a wave that runs up it.
				float sway = 0.18 * (y / max(H, 0.01)) * sin(y * 5.0 - uT * 38.0 + s.y * 6.28);
				float x = q.x - sway * clamp(y / max(H, 0.01), 0.0, 1.0);
				float w = y < 0.0 ? sqrt(max(rB * rB - y * y, 0.0)) : (y < H ? rB * pow(1.0 - y / H, 0.75) : -1.0);
				if (abs(x) > w) continue;
#ifdef SOFT
				add(uRamp[${glow.colour}], ${f(glow.alpha)} * (1.0 - a));
#else
				float h = clamp((y + rB) / max(H + rB, 0.01), 0.0, 1.0);
				float heat = 1.0 - h + 0.35 * (1.0 - abs(x) / max(w, 0.001)) - 0.7 * a;
				put(BANDS[clamp(int(floor((1.0 - heat) * ${f(n)})), 0, ${n - 1})]);
#endif
				return;
			}
		}
	`;
	return piece(ctx, { ramp, layer, glow: "glow", glsl, order });
}

// The cuts, each drawn for the hero striking toward the screen's left (the game mirrors them for enemies).
// `arcs` are drawn in order (later over earlier), each with its own `look`; `extras` adds the pieces that are not
// arcs.
const CUT_1 = { centre: [0.0, 0.2], radius: 3.5, width: 1.15, from: -2, to: 182, squash: 0.42, tilt: 48 };
const CUT_2 = { centre: [0.1, -0.05], radius: 3.68, width: 1.15, from: 2, to: -190, squash: 0.44, tilt: -30 };
const CUT_3 = { centre: [0.15, 1.95], radius: 4.5, width: 1.3, from: -8, to: -172, squash: 0.5, tilt: -5 };
// The X: two long, nearly straight cuts through CROSS, the first along "/" and the second along "\".
const CROSS = [0, -0.05];
const X_A = { centre: [CROSS[0] + 9 * Math.cos(-40 * RAD), CROSS[1] + 9 * Math.sin(-40 * RAD)], radius: 9, width: 0.34, from: 120, to: 160 };
const X_B = { centre: [CROSS[0] + 9 * Math.cos(40 * RAD), CROSS[1] + 9 * Math.sin(40 * RAD)], radius: 9, width: 0.34, from: -120, to: -160 };
// The big counter's cut, from up right over the target's head and down its far side into the ground at its feet; it
// swings before the book starts, so that frame 0 (which the counter's hitstop holds) is the whole hot cut.
const BIG = { centre: [1.0, 1.0], radius: 4.3, width: 1.15, from: 10, to: 196, squash: 0.42, tilt: 38, start: -0.06, swing: 0.075, life: 0.24, seed: 11 };
const BIG_END = arcAt(BIG, 1);
// Heavy Cleave's crescent: over the top and down into the ground just short of the target, which it reaches
// at SLAM (the hit: its cue starts 0.095 s before the hit).
const SLAM = 0.095;
const SLAM_AT = [-0.25, FEET + 0.08];
const CLEAVE_ARC = (() => {
	const radius = 3.6;
	const to = 246;
	const centre = [SLAM_AT[0] - radius * Math.cos(to * RAD), SLAM_AT[1] + 0.1 - radius * Math.sin(to * RAD)];
	return { centre, radius, width: 0.8, from: 62, to, start: SLAM - 0.1, swing: 0.1, life: 0.11, breakAt: 0.35, ease: "in", seed: 5 };
})();
const X_HIT = 0.115;

const SLASHES = {
	// The first cut, from up right down through the target to the ground at the left, bulging up and away: a
	// crescent 7 studs long and up to 1.5 thick, white at its fresh edge and cooling through pale cyan, that holds
	// whole for about 0.1 s after the swing and breaks into dashes by 0.25 s. On the hit (0.05 s) the blade's flash, a
	// white lens 7 studs long, cuts through the target from a frame before hit_spark's burst and out past it. Its sparks are warm 2- and 3-pixel
	// pills that spray off the end of the cut and skid on the ground; a few embers drift and sink.
	slash_1: {
		ramp: "blade",
		arcs: [{ ...CUT_1, width: 1.5, start: 0, swing: 0.07, hold: 0.03, life: 0.17, breakAt: 0.5, seed: 1 }],
		look: BLADE_LOOK,
		glow: { colour: 5, alpha: 0.35, reach: 0.6 },
		extras: (ctx, ramp, arcs) => [
			cutFlash(ctx, ramp, { at: [0, 0.1], angle: 48, length: 7.0, width: 0.6, start: 0.036, hold: 0.03, bands: [7, 6, 5, 4] }),
			...embers(ctx, ramp, arcs, { count: 22, seed: 5, spray: 0.65, turn: [0.0, 0.8], two: 0.85, three: 0.35, life: [0.12, 0.22], emberLife: [0.14, 0.2], emberDelay: [0.0, 0.04], ...WARM_SPARKS }),
			pool(ctx, ramp, { at: [-0.2, FEET], radius: 2.4, colour: 2, alpha: 0.3, start: 0.03, grow: 0.03, hold: 0.04, fade: 0.4 }),
		],
	},
	// The rising cut back, from low right up past the target's head to the left, bulging down: larger than the
	// first and not its mirror, thicker, with its flash (7.6 studs) along the rising line and more sparks.
	slash_2: {
		ramp: "blade",
		arcs: [{ ...CUT_2, width: 1.6, start: 0, swing: 0.07, hold: 0.03, life: 0.18, breakAt: 0.5, seed: 2 }],
		look: BLADE_LOOK,
		glow: { colour: 5, alpha: 0.35, reach: 0.65 },
		extras: (ctx, ramp, arcs) => [
			cutFlash(ctx, ramp, { at: [0, 0.1], angle: -30, length: 7.6, width: 0.65, start: 0.036, hold: 0.03, bands: [7, 6, 5, 4] }),
			...embers(ctx, ramp, arcs, { count: 26, seed: 6, spray: 0.65, speed: [10, 20], turn: [0.0, 0.8], two: 0.85, three: 0.35, life: [0.12, 0.22], emberLife: [0.14, 0.2], emberDelay: [0.0, 0.04], ...WARM_SPARKS }),
			pool(ctx, ramp, { at: [-0.2, FEET], radius: 2.6, colour: 2, alpha: 0.3, start: 0.03, grow: 0.03, hold: 0.04, fade: 0.4 }),
		],
	},
	// The finisher: a wide flat cut round the target from right to left, passing in front of its middle (the
	// contact) with a sky-cyan afterimage just outside it; on the hit a white star and the blade's flash, a lens 9
	// studs long across the target; warm pills thrown along the cut and light on the ground. Its shockwave is
	// slash_3_floor.
	slash_3: {
		ramp: "blade",
		arcs: [
			{ ...CUT_3, radius: CUT_3.radius + 0.42, width: 0.55, from: -14, to: -166, start: 0.03, swing: 0.08, life: 0.15, fadeW: 0, breakAt: 0.3, dashes: 11, seed: 4, look: { solid: 4 } },
			{ ...CUT_3, width: 1.7, start: 0, swing: 0.08, hold: 0.03, life: 0.2, breakAt: 0.5, seed: 3 },
		],
		look: BLADE_LOOK,
		glow: { colour: 5, alpha: 0.35, reach: 0.7 },
		extras: (ctx, ramp, arcs) => [
			cutFlash(ctx, ramp, { at: [0.1, -0.2], angle: -5, length: 9.0, width: 0.75, start: 0.036, hold: 0.035, bands: [7, 6, 5, 4] }),
			...embers(ctx, ramp, [arcs[1]], { count: 30, seed: 7, sparkFrom: 0.4, spray: 0.6, speed: [11, 22], turn: [-1.3, 1.1], two: 0.85, three: 0.4, life: [0.13, 0.24], emberLife: [0.14, 0.22], emberDelay: [0.0, 0.04], ...WARM_SPARKS }),
			burst(ctx, ramp, { layer: "sparks", glowLayer: "glow", at: [0.15, -0.2], start: 0.036, grow: 0.012, hold: 0.03, fade: 0.04, radius: 1.5, inner: 0.24, spikes: 6, sharp: 3, alt: 0.45, phase: 18, rim: -1, core: 0.4, bands: [7, 6, 5], order: 6, glow: { colour: 5, alpha: 0.35, reach: 0.8 } }),
			pool(ctx, ramp, { at: [0, FEET], radius: 3.2, colour: 2, alpha: 0.34, start: 0.04, grow: 0.03, hold: 0.05, fade: 0.5 }),
		],
	},
	// Its shockwave, a floor book at the target's feet, from the hit (its cue is the hit's time): a band of gold
	// light with a cream leading edge runs out on the ground, frays and breaks up, with a thinner ring behind it.
	slash_3_floor: {
		ramp: "blade",
		arcs: [],
		extras: (ctx, ramp) => [
			shock(ctx, ramp, { layer: "ring", start: -0.004, life: 0.32, from: 0.7, to: 3.4, width: 0.7, widthEnd: 0.3, bands: [7, 2, 1, 0], hot: 0.12, breakup: 0.55, seed: 4 }),
			shock(ctx, ramp, { layer: "ring", start: 0.03, life: 0.3, from: 0.4, to: 2.2, width: 0.3, widthEnd: 0.14, bands: [2, 2, 1, 0], hot: 0, breakup: 0.6, seed: 9 }),
		],
	},
	// Heavy Cleave: a crescent over the top that speeds down into the ground just short of the target. On the slam
	// (SLAM, the hit), a warm flash on the ground, cracks that glow orange and cool to dark soil, the road's dust
	// rolling out along the ground, stones and sparks thrown up, and light on the ground. Its shockwave is
	// cleave_floor.
	cleave: {
		ramp: "cleave",
		arcs: [CLEAVE_ARC],
		look: { bands: [7, 6, 5, 4], cuts: [1.0, 0.8, 0.58], across: 0.5, fresh: 0.65 },
		glow: { colour: 5, alpha: 0.45, reach: 0.6 },
		extras: (ctx, ramp, arcs) => {
			const sq = 0.27;
			const crack = { at: [SLAM_AT[0], SLAM_AT[1] - 0.02], count: 7, length: 2.4, squash: sq, seed: 3, start: SLAM - 0.004, grow: 0.05 };
			return [
				cracks(ctx, ramp, { ...crack, layer: "ground", life: 0.4, width: 3.2, bands: [0] }),
				cracks(ctx, ramp, { ...crack, layer: "ground", life: 0.16, width: 1, bands: [6, 5, 4], order: 2 }),
				puffs(ctx, ramp, { layer: "dust", at: [SLAM_AT[0], SLAM_AT[1] + 0.12], count: 18, seed: 4, spread: [0.45, 0.05], r0: 0.1, r1: 0.3, ground: 1.6, rise: 0.4, start: SLAM, stagger: 0.05, life: 0.3, wear: 0.4, colours: [-1, 1, 2, 3] }),
				particles(ctx, {
					ramp,
					layer: "dust",
					count: 8,
					seed: 9,
					spawn: /* glsl */ `
						o = vec2(${f(SLAM_AT[0])} + (r.x - 0.5) * 0.6, ${f(SLAM_AT[1] + 0.06)});
						v = vec2((r.x - 0.5) * 7.0, mix(4.5, 8.0, r.y));
						birth = ${f(SLAM)} + 0.02 * r.z;
						life = mix(0.3, 0.4, r.w);
						size = floor(s.x * 1.99);
					`,
					gravity: [0, -30],
					shape: "diamond",
					colours: [0, 1],
					heat: [1, 0],
					order: 3,
				}),
				capsules(ctx, ramp, {
					layer: "sparks",
					glowLayer: "glow",
					count: 16,
					seed: 13,
					spawn: /* glsl */ `
						float a = mix(0.3, 2.85, (fi + r.x) / 16.0);
						o = ${v2(SLAM_AT)} + vec2(cos(a), sin(a)) * 0.2;
						v = vec2(cos(a) * mix(6.0, 12.0, r.y), sin(a) * mix(7.0, 14.0, r.z));
						birth = ${f(SLAM)} + 0.01 * r.w;
						life = mix(0.2, 0.32, s.x);
						size = s.y < 0.5 ? 2.0 : 1.0;
					`,
					drag: 3,
					gravity: [0, -22],
					stretch: 0.6,
					len: [2, 7],
					core: [4, 5, 6],
					edge: [4, 5],
					heat: [1, 0.1],
					glow: { colour: 5, alpha: 0.35, reach: 2 },
				}),
				burst(ctx, ramp, { layer: "arc", glowLayer: "glow", at: [SLAM_AT[0], SLAM_AT[1] + 0.3], start: SLAM - 0.01, grow: 0.01, hold: 0.03, fade: 0.05, radius: 1.5, inner: 0.2, spikes: 7, sharp: 4, alt: 0.5, phase: 90, squash: 0.62, rim: -1, core: 0.45, bands: [7, 6, 5], order: 5, glow: { colour: 5, alpha: 0.6, reach: 0.8 } }),
				pool(ctx, ramp, { at: [SLAM_AT[0], FEET], radius: 3.0, colour: 5, alpha: 0.4, start: SLAM - 0.005, grow: 0.02, hold: 0.05, fade: 0.65 }),
			];
		},
	},
	// Its shockwave, a floor book at the target's feet, from the slam (its cue is the hit's time): a ragged band of
	// the road's dust, lit gold on its leading edge for its first moments, rolls out on the ground and breaks up.
	cleave_floor: {
		ramp: "cleave",
		arcs: [],
		extras: (ctx, ramp) => [
			shock(ctx, ramp, { layer: "ring", at: [-0.25, 0], start: -0.004, life: 0.42, from: 0.6, to: 3.7, width: 0.95, widthEnd: 0.4, bands: [6, 3, 2, 1], hot: 0.16, breakup: 0.45, seed: 2 }),
			shock(ctx, ramp, { layer: "ring", at: [-0.25, 0], start: 0.05, life: 0.36, from: 0.4, to: 2.3, width: 0.5, widthEnd: 0.25, bands: [3, 2, 1, 1], hot: 0, breakup: 0.55, seed: 7 }),
		],
	},
	// The parry's counter, one quick rising gold cut (a back-cut after counter_big; the Counter skill plays it on its
	// own, its hit 0.05 s after the cue): a crescent 7 studs long and up to 1.3 thick that holds whole for about
	// 0.1 s; on the hit a gold lens 7 studs long flashes through the target, and fat gold pills spray off the cut.
	counter_slash: {
		ramp: "gilt",
		arcs: [{ centre: [0.05, 0.0], radius: 3.5, width: 1.3, from: 4, to: -186, squash: 0.45, tilt: -38, start: 0, swing: 0.055, hold: 0.03, life: 0.16, breakAt: 0.5, seed: 6 }],
		glow: { colour: 3, alpha: 0.35, reach: 0.6 },
		extras: (ctx, ramp, arcs) => [
			cutFlash(ctx, ramp, { at: [0, 0.1], angle: -38, length: 7.0, width: 0.6, start: 0.036, hold: 0.03, bands: [5, 4, 3, 2], glow: { colour: 3, alpha: 0.32, reach: 0.6 } }),
			...embers(ctx, ramp, arcs, { count: 18, seed: 8, spray: 0.65, two: 0.85, three: 0.35, life: [0.12, 0.22], emberLife: [0.14, 0.2], emberDelay: [0.0, 0.04], core: [1, 2, 3, 5], edge: [0, 1, 2], emberCore: [0, 1, 2, 3], emberEdge: [0, 1, 2], glow: { colour: 2, alpha: 0.3, reach: 2 } }),
			pool(ctx, ramp, { at: [-0.2, FEET], radius: 2.4, colour: 2, alpha: 0.3, start: 0.02, grow: 0.03, hold: 0.04, fade: 0.4 }),
		],
	},
	// The counter, dialled up: one huge gold crescent from up right over the target down into the ground at its feet,
	// already whole on frame 0 (under the counter's hitstop), with two afterimages just outside it; a flash where it
	// strikes the ground, a ring that runs out on the ground there, sparks off its end, embers that drift down along
	// it, and light on the ground. The afterimages come first so that the cut draws over them. The crescent is
	// hollow (`hollow`) and mostly gold, not cream: a hairline of cream and pale gold on its fresh outer edge, a gold
	// body, an orange-gold inner rim and speed lines where it is thick, so the target shows through it while the
	// hitstop holds it, and the parry's ring before it stays the brighter moment.
	counter_big: {
		ramp: "gilt",
		arcs: [
			...[2, 1].map((k) => ({ ...BIG, radius: BIG.radius + 0.33 * k, width: 0.42, start: BIG.start + 0.018 * k, life: 0.2 - 0.03 * k, fadeW: 0, breakAt: 0.25, dashes: 12, seed: 11 + k, look: { solid: k } })),
			{ ...BIG, hollow: { least: 3.5, edge: 0.34, gap: 3, lines: [2, 1], rim: 1 }, look: { bands: [5, 4, 2, 1, 1], cuts: [1.1, 0.95, 0.78, 0.6] } },
		],
		look: { cuts: [1.06, 0.82, 0.64, 0.46] },
		glow: { colour: 2, alpha: 0.4, reach: 0.6 },
		extras: (ctx, ramp, arcs) => [
			...embers(ctx, ramp, [arcs[arcs.length - 1]], { count: 30, seed: 9, sparkFrom: 0.6, spray: 0.55, speed: [11, 21], turn: [-0.2, 0.9], emberLife: [0.3, 0.46], core: [1, 2, 3], edge: [0, 1, 2], emberCore: [0, 1, 2, 3], emberEdge: [0, 1, 2] }),
			ring(ctx, ramp, { layer: "sparks", at: [BIG_END[0], FEET], start: -0.005, life: 0.26, from: 0.5, to: 2.6, width: 0.3, widthEnd: 0.1, squash: 0.32, bands: [3, 2, 1, 0], breakup: 0.7, seed: 5, order: 1 }),
			burst(ctx, ramp, { layer: "sparks", glowLayer: "glow", at: BIG_END, start: -0.014, grow: 0.012, hold: 0.04, fade: 0.08, radius: 1.25, inner: 0.24, spikes: 8, sharp: 3.2, alt: 0.45, phase: 22.5, rim: -1, core: 0.22, bands: [5, 3, 2], order: 6, glow: { colour: 3, alpha: 0.36, reach: 0.8 } }),
			pool(ctx, ramp, { at: [-1.0, FEET], radius: 3.4, colour: 2, alpha: 0.32, start: -0.02, grow: 0.02, hold: 0.06, fade: 0.6 }),
		],
	},
	// The goblin's crude heavy cut, on the hero: a broad crimson crescent with a hot orange leading edge and a
	// ragged inner edge, throwing orange sparks along the blow and dark chips.
	goblin_slash: {
		ramp: "crimson",
		arcs: [{ centre: [0.05, -0.2], radius: 2.8, width: 1.1, from: -4, to: 186, squash: 0.6, tilt: 52, start: 0, swing: 0.08, life: 0.22, jag: 0.35, seed: 4 }],
		look: { bands: [5, 4, 3, 2, 1], cuts: [1.05, 0.88, 0.7, 0.5], across: 0.9, fresh: 0.35 },
		glow: { colour: 4, alpha: 0.45, reach: 0.6 },
		extras: (ctx, ramp, arcs) => [
			...embers(ctx, ramp, arcs, { count: 18, seed: 5, spray: 0.6, speed: [9, 17], turn: [0.0, 0.8], two: 0.65, core: [3, 4, 5], edge: [2, 3, 4], emberCore: [2, 3, 4], emberEdge: [2, 3], heat: [1, 0.2], glow: { colour: 4, alpha: 0.38, reach: 2 } }),
			pool(ctx, ramp, { at: [-0.2, FEET], radius: 2.4, colour: 3, alpha: 0.3, start: 0.03, grow: 0.03, hold: 0.04, fade: 0.5 }),
			particles(ctx, {
				ramp,
				layer: "sparks",
				count: 4,
				seed: 6,
				extra: arcPoints(arcs),
				spawn: /* glsl */ `
					float u = mix(0.35, 0.65, r.x);
					o = arcPoint(0, u, 0.3);
					v = arcAlong(0, u) * mix(2.5, 4.5, r.z) + arcOut(0, u) * 1.5 + vec2(0.0, 2.5);
					birth = arcPass(0, u) + 0.02;
					life = mix(0.2, 0.26, r.w);
					size = fi < 1.5 ? 1.0 : 0.0;
				`,
				drag: 1.5,
				gravity: [0, -22],
				shape: "dot",
				colours: [0],
				heat: [1, 0],
				order: 2,
			}),
		],
	},
	// Ember Slash: a burning cut, a yellow core band in an orange body with a ragged flaming edge; tongues of flame
	// leap up off its path as the blade passes, sway, drift back and burn out yellow to red; embers rise from it and
	// flicker out, and it lights the ground.
	ember_slash: {
		ramp: "ember",
		arcs: [{ ...CUT_1, centre: [0.0, 0.1], radius: 3.3, width: 0.9, from: -4, to: 186, squash: 0.5, start: 0, swing: 0.075, life: 0.2, flame: { size: 0.3, tongues: 7, noise: 0.3, bands: [3, 2, 1, 0] }, seed: 8 }],
		look: { bands: [5, 4, 3, 2, 1], cuts: [1.12, 0.86, 0.6, 0.38], across: 0.75, fresh: 0.5, core: 0.62 },
		glow: { colour: 2, alpha: 0.55, reach: 0.75 },
		extras: (ctx, ramp, arcs) => [
			tongues(ctx, ramp, arcs, { count: 13, seed: 3, from: 0.06, to: 0.96, inset: 0.3, height: [0.45, 1.45], base: 0.22, rise: 2.4, life: [0.17, 0.27], delay: [0.0, 0.03], bands: [4, 3, 2, 1, 0], glow: { colour: 1, alpha: 0.45, reach: 0.4 } }),
			...embers(ctx, ramp, arcs, { count: 22, seed: 11, from: 0.08, to: 0.95, spray: 0.3, speed: [8, 14], turn: [0.2, 1.0], drift: [1.5, 3.5], rise: 1.4, emberLife: [0.26, 0.42], emberDelay: [0.02, 0.12], emberGravity: [0, 3.0], core: [2, 3, 4], edge: [1, 2, 3], emberCore: [0, 1, 2, 3], emberEdge: [0, 1, 2], glow: { colour: 2, alpha: 0.42, reach: 2 } }),
			pool(ctx, ramp, { at: [-0.2, FEET], radius: 3.0, colour: 2, alpha: 0.45, start: 0.02, grow: 0.03, hold: 0.08, fade: 0.55 }),
		],
	},
	// The Dash Strike's X (its cue starts X_HIT before the hit): the cut along "/" and then the one along "\"
	// appear through the target thin and still, as if the blade had already passed; on the hit the crossing
	// flashes white, both cuts swell to 6 pixels and flash along their length (two lenses 7 studs long), hold whole
	// for about 0.07 s and burst into dashes, and warm pills fly out of the crossing.
	dash_x: {
		ramp: "blade",
		arcs: [
			{ ...X_A, width: 0.62, start: 0, swing: 0.03, hold: X_HIT - 0.008 + 0.05, life: 0.12, swell: [X_HIT - 0.01, 0.3, 0.02], taper: 0.4, breakAt: 0.4, dashes: 14, seed: 9 },
			{ ...X_B, width: 0.62, start: 0.03, swing: 0.03, hold: X_HIT - 0.04 + 0.05, life: 0.12, swell: [X_HIT - 0.01, 0.3, 0.02], taper: 0.4, breakAt: 0.4, dashes: 14, seed: 10 },
		],
		look: { ...BLADE_LOOK, cuts: [1.08, 0.86, 0.66, 0.46] },
		glow: { colour: 5, alpha: 0.35, reach: 0.5 },
		extras: (ctx, ramp) => [
			cutFlash(ctx, ramp, { at: CROSS, angle: 50, length: 7, width: 0.55, start: X_HIT - 0.008, hold: 0.03, bands: [7, 6, 5, 4] }),
			cutFlash(ctx, ramp, { at: CROSS, angle: -50, length: 7, width: 0.55, start: X_HIT - 0.004, hold: 0.03, bands: [7, 6, 5, 4] }),
			burst(ctx, ramp, { layer: "flash", glowLayer: "glow", at: CROSS, start: X_HIT - 0.01, grow: 0.012, hold: 0.03, fade: 0.05, radius: 1.6, inner: 0.22, spikes: 8, sharp: 4, alt: 0.5, phase: 5, rim: -1, core: 0.38, bands: [7, 6, 5], order: 8, glow: { colour: 5, alpha: 0.35, reach: 0.8 } }),
			capsules(ctx, ramp, {
				layer: "flash",
				glowLayer: "glow",
				count: 18,
				seed: 13,
				spawn: /* glsl */ `
					float a = (fi + 0.5 * r.x) / 18.0 * TAU + 0.3;
					vec2 dir = vec2(cos(a), sin(a));
					o = ${v2(CROSS)} + dir * mix(0.3, 0.9, s.y);
					v = dir * mix(10.0, 26.0, r.y);
					birth = ${f(X_HIT - 0.005)} + 0.015 * r.z;
					life = mix(0.13, 0.2, r.w);
					size = s.x < 0.4 ? 3.0 : s.x < 0.85 ? 2.0 : 1.0;
				`,
				drag: 6,
				gravity: [0, -10],
				stretch: 0.38,
				len: [3, 9],
				core: [0, 1, 2, 7],
				edge: [0, 1, 2],
				heat: [1, 0.15],
				floor: FEET + 0.05,
				glow: { colour: 2, alpha: 0.3, reach: 2 },
			}),
			capsules(ctx, ramp, {
				layer: "flash",
				glowLayer: "glow",
				count: 4,
				seed: 17,
				spawn: /* glsl */ `
					float a = 0.6 + (fi + r.x) / 4.0 * 2.0;
					o = ${v2(CROSS)} + vec2(cos(a), sin(a)) * 0.8;
					v = vec2(cos(a) * mix(1.5, 3.0, r.y), mix(1.5, 3.0, r.z));
					birth = ${f(X_HIT + 0.02)} + 0.01 * fi;
					life = 0.15 + 0.01 * fi;
					size = 2.0;
				`,
				drag: 2,
				gravity: [0, -14],
				stretch: 0.5,
				len: [2, 3],
				core: [0, 1, 2],
				edge: [0, 0, 1],
				heat: [1, 0.1],
				glow: { colour: 1, alpha: 0.3, reach: 1.5 },
			}),
			pool(ctx, ramp, { at: [0, FEET], radius: 2.6, colour: 2, alpha: 0.3, start: X_HIT - 0.01, grow: 0.02, hold: 0.04, fade: 0.35 }),
		],
	},
};

export function createSlash(ctx, { style }) {
	const spec = SLASHES[style];
	if (!spec) throw new Error(`slash: no style ${style}`);
	const ramp = RAMPS[spec.ramp];
	const glow = { colour: 2, alpha: 0.5, reach: 0.55, ...spec.glow };
	const pieces = spec.arcs.map((a, i) => piece(ctx, { ramp, layer: "arc", glow: "glow", glsl: arcGlsl(a, { ...spec.look, ...a.look }, glow), order: 1 + i }));
	if (spec.extras) pieces.push(...spec.extras(ctx, ramp, spec.arcs));
	return assemble(ramp, pieces);
}

// The Dash Strike's streak: speed left behind a runner going toward the screen's left, one shot on the runner
// (its origin is the runner's middle, 1.8 studs over its feet). A wedge of speed lines, widest at the runner's
// body and closing to a point `length` studs behind it: six lines of one or two pixels, of varied lengths, that
// shoot back over `sweep`, then draw back from the runner toward their tails and thin away, stepping from near
// white at the runner through pale blue to blue at their tails.
export function createDashStreak(ctx, { length = 5.4, height = 1.0 } = {}) {
	const ramp = STREAK;
	const LINES = 6;
	const glsl = /* glsl */ `
		void draw() {
			for (int i = 0; i < ${LINES}; i++) {
				float fi = float(i);
				vec4 r = hash41(fi * 4.13 + 2.7);
				// Its height in the wedge (-1 to 1), and its length: the middle lines are the longest.
				float y = (fi + 0.5) / ${f(LINES)} * 2.0 - 1.0 + 0.25 * (r.x - 0.5);
				float len = ${f(length)} * (1.0 - 0.55 * abs(y)) * mix(0.7, 1.0, r.y);
				float k = uT - 0.012 * r.z;
				if (k < 0.0) continue;
				float tail = 0.25 + len * ease3(k / 0.06);
				float head = 0.25 + len * smoothstep(0.08, 0.26, k) * mix(0.85, 1.0, r.w);
				if (head >= tail - 0.05) continue;
				float h = ${f(height)} * y * (1.0 - 0.0);
				// The wedge closes toward the tails: a line far behind sits nearer the middle.
				float x = P.x;
				float yy = h * (1.0 - 0.45 * clamp((x - 0.25) / ${f(length)}, 0.0, 1.0));
				float thick = (abs(y) < 0.5 && k < 0.14 ? 0.95 : 0.55) * uSPP;
				if (abs(P.y - yy) > thick || x < head || x > tail) continue;
				float along = (x - head) / max(tail - head, 0.001);
				float cool = along + 1.6 * smoothstep(0.06, 0.26, k);
#ifdef SOFT
				add(uRamp[1], 0.3 * (1.0 - smoothstep(0.1, 0.42, k)));
#else
				put(cool < 0.2 ? 3 : cool < 0.7 ? 2 : cool < 1.3 ? 1 : 0);
#endif
				return;
			}
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "streak", glow: "glow", glsl })]);
}
