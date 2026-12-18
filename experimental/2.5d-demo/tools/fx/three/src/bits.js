import { RAD, f, piece, v2 } from "./flat.js";

// Pieces that many effects build from, each a function of the effect's time: starbursts, glints, rings,
// puffs of dust or smoke and cracks in the ground. Every piece takes a ramp, its layer and, with
// `glowLayer`, a soft card for its glow. Colours are ramp indices: `rim` is the 1-pixel outline (-1 for
// none) and `bands` run from the hottest to the coolest. Times are seconds of the effect's clock, places
// studs on the screen's plane from the origin.

const glowOf = (g) => ({ colour: 3, alpha: 0.5, reach: 0.5, ...g });
const intList = (list) => `int[${list.length}](${list.join(", ")})`;
const band = (bands) => `const int BANDS[${bands.length}] = ${intList(bands)};
	int bandAt(float x) { return BANDS[clamp(int(floor(x * ${f(bands.length)})), 0, ${bands.length - 1})]; }`;

// Draws a shape given as GLSL `float shape(vec2 p, out float x)` (<= 0 inside; x from 0 hottest to 1
// coolest): its bands inside, its rim, and its glow on the soft card, `glowAt` (GLSL, 0 to 1) as strong.
// The rim takes the shape's own edge pixels, or with `rimOut` the pixels just outside it, so that thin
// points keep their colours.
function shaded(shape, { rim, rimOut = false, bands, glow, glowAt = "1.0", extra = "" }) {
	const g = glowOf(glow);
	const near = (test) =>
		`(${["vec2(uSPP, 0.0)", "vec2(-uSPP, 0.0)", "vec2(0.0, uSPP)", "vec2(0.0, -uSPP)"].map((d) => `shape(P + ${d}, y) ${test}`).join(" || ")})`;
	const pixel =
		rim < 0
			? `if (shape(P, x) > 0.0) return;
			put(bandAt(x));`
			: rimOut
				? `float y;
			if (shape(P, x) > 0.0) {
				if (${near("<= 0.0")}) put(${rim});
				return;
			}
			put(bandAt(x));`
				: `float y;
			if (shape(P, x) > 0.0) return;
			if (${near("> 0.0")}) {
				put(${rim});
				return;
			}
			put(bandAt(x));`;
	return /* glsl */ `
		${band(bands)}
		${extra}
		${shape}
		void draw() {
			float x;
#ifdef SOFT
			float s = ${glowAt};
			if (s <= 0.0) return;
			float d = shape(P, x);
			add(uRamp[${g.colour}], ${f(g.alpha)} * s * pow(max(1.0 - max(d, 0.0) / ${f(g.reach)}, 0.0), 2.0));
#else
			${pixel}
#endif
		}
	`;
}

// A starburst at `at`: `spikes` points around a round core, every other one `alt` shorter, turned `phase`
// degrees and turning `spin` degrees a second, squashed to `squash` up and down. It grows to `radius` over
// `grow`, holds for `hold`, then shrinks and thins over `fade`. `inner` is the share of the radius between
// the points; `sharp` narrows them. `core` is the share of the radius drawn in the hottest band.
export function burst(ctx, ramp, b) {
	const s = { at: [0, 0], start: 0, grow: 0.04, hold: 0.03, fade: 0.12, radius: 0.6, inner: 0.3, spikes: 8, sharp: 6, alt: 0.4, phase: 0, spin: 0, squash: 1, core: 0.35, rim: 0, bands: [5, 4, 3, 2], ...b };
	const shape = /* glsl */ `
		float life(out float e) {
			float k = uT - ${f(s.start)};
			e = clamp((k - ${f(s.grow + s.hold)}) / ${f(s.fade)}, 0.0, 1.0);
			return k;
		}
		float shape(vec2 p, out float x) {
			float e;
			float k = life(e);
			x = 1.0;
			if (k < 0.0 || e >= 1.0) return 1.0;
			float g = ease3(k / ${f(s.grow)});
			float R = ${f(s.radius)} * (0.35 + 0.65 * g) * (1.0 - 0.45 * e);
			vec2 q = p - ${v2(s.at)};
			q.y /= ${f(s.squash)};
			float r = length(q);
			float a = atan(q.y, q.x) - ${f(s.phase * RAD)} - ${f(s.spin * RAD)} * k;
			float c = cos(${f(s.spikes / 2)} * a);
			float inner = ${f(s.inner)} * (1.0 - 0.6 * e);
			float edge = R * mix(inner, 1.0, pow(abs(c), ${f(s.sharp)} * (1.0 + e))) * (c >= 0.0 ? 1.0 : 1.0 - ${f(s.alt)});
			float core = R * ${f(s.core)} * (1.0 - e);
			x = r < core ? 0.0 : clamp(0.25 + 0.75 * (r - core) / max(edge - core, 1e-3) * (0.6 + 0.4 * e) + 0.5 * e, 0.0, 0.999);
			return r - edge;
		}
		float glowAt() {
			float e;
			float k = life(e);
			return k < 0.0 ? 0.0 : 1.0 - e;
		}
	`;
	return piece(ctx, { ramp, layer: s.layer, glow: s.glowLayer, order: s.order ?? 3, glsl: shaded(shape, { rim: s.rim, rimOut: s.rimOut, bands: s.bands, glow: s.glow, glowAt: "glowAt()" }) });
}

// Light rays out of `at`: `count` tapered rays, every other one `alt` shorter, turned `phase` degrees. Each
// shoots out to `reach` studs over `grow` (each a little late, up to `lag`), holds for `hold`, then its base
// runs out after its tip and it thins away over `fade`. `width` is a ray's half-width at its base (studs);
// its colour cools through `bands` from the middle out to its tip.
export function rays(ctx, ramp, b) {
	const s = { at: [0, 0], count: 12, reach: 3, alt: 0.3, width: 0.2, start: 0, grow: 0.05, lag: 0.012, hold: 0.06, fade: 0.2, phase: 0, seed: 1, rim: -1, bands: [5, 4, 3, 2], ...b };
	const shape = /* glsl */ `
		float shape(vec2 p, out float x) {
			float best = 1e3;
			x = 1.0;
			vec2 q = p - ${v2(s.at)};
			for (int i = 0; i < ${s.count}; i++) {
				float fi = float(i);
				vec4 r = hash41(fi * 6.13 + ${f(s.seed * 2.9)});
				float k = uT - ${f(s.start)} - ${f(s.lag)} * r.x;
				if (k < 0.0) continue;
				float e = clamp((k - ${f(s.grow + s.hold)}) / ${f(s.fade)}, 0.0, 1.0);
				if (e >= 1.0) continue;
				float a = ${f(s.phase * RAD)} + (fi + 0.3 * (r.y - 0.5)) / ${f(s.count)} * TAU;
				vec2 dir = vec2(cos(a), sin(a));
				float len = ${f(s.reach)} * (mod(fi, 2.0) < 0.5 ? 1.0 : ${f(1 - s.alt)}) * mix(0.88, 1.0, r.z);
				float tip = len * (0.2 + 0.8 * ease3(k / ${f(s.grow)}));
				float base = tip * 0.9 * e;
				float along = dot(q, dir);
				float across = abs(q.x * dir.y - q.y * dir.x);
				float u = clamp((along - base) / max(tip - base, 1e-3), 0.0, 1.0);
				float hw = ${f(s.width)} * (1.0 - 0.75 * e) * pow(1.0 - u, 0.8) + 0.45 * uSPP * (1.0 - u);
				float d = max(across - hw, max(base - along, along - tip));
				if (d < best) {
					best = d;
					x = clamp(along / max(tip, 1e-3) * 0.85 + 0.5 * e, 0.0, 0.999);
				}
			}
			return best;
		}
		float glowAt() {
			float k = uT - ${f(s.start)};
			return k < 0.0 ? 0.0 : 1.0 - clamp((k - ${f(s.grow + s.hold)}) / ${f(s.fade)}, 0.0, 1.0);
		}
	`;
	return piece(ctx, { ramp, layer: s.layer, glow: s.glowLayer, order: s.order ?? 2, glsl: shaded(shape, { rim: s.rim, rimOut: s.rimOut ?? true, bands: s.bands, glow: s.glow, glowAt: "glowAt()" }) });
}

// A four-point glint at `at`: thin points `reach` long (pinch under 1 thins them), turned `phase` and
// turning `spin` degrees a second. It flares over `grow`, holds, then shrinks over `fade`. Its rim lies
// outside its points unless `rimOut` is false.
export function glint(ctx, ramp, b) {
	const s = { at: [0, 0], start: 0, grow: 0.04, hold: 0.04, fade: 0.14, reach: 0.6, pinch: 0.45, phase: 0, spin: 0, core: 0.3, rim: -1, bands: [5, 4, 3], ...b };
	const shape = /* glsl */ `
		float life(out float e) {
			float k = uT - ${f(s.start)};
			e = clamp((k - ${f(s.grow + s.hold)}) / ${f(s.fade)}, 0.0, 1.0);
			return k;
		}
		float shape(vec2 p, out float x) {
			float e;
			float k = life(e);
			x = 1.0;
			if (k < 0.0 || e >= 1.0) return 1.0;
			float g = ease3(k / ${f(s.grow)});
			float R = ${f(s.reach)} * (0.3 + 0.7 * g) * (1.0 - 0.7 * e * e);
			vec2 q = rot(-${f(s.phase * RAD)} - ${f(s.spin * RAD)} * k) * (p - ${v2(s.at)});
			float d = star4(q, R, ${f(s.pinch)} * (1.0 - 0.3 * e));
			float r = length(q) / R;
			x = clamp(r / ${f(s.core)} * 0.34 + 0.35 * e, 0.0, 0.999);
			if (r < ${f(s.core)} * 0.45 * (1.0 - e)) x = 0.0;
			// Outside, at least the distance past the points' reach, so the glow stays round the star.
			return max(d, length(q) - R);
		}
		float glowAt() {
			float e;
			float k = life(e);
			return k < 0.0 ? 0.0 : 1.0 - e;
		}
	`;
	return piece(ctx, { ramp, layer: s.layer, glow: s.glowLayer, order: s.order ?? 4, glsl: shaded(shape, { rim: s.rim, rimOut: s.rimOut ?? true, bands: s.bands, glow: s.glow, glowAt: "glowAt()" }) });
}

// A ring at `at` that runs out from `from` to `to` studs over `life`, easing out, `width` studs thick
// thinning to `widthEnd`, squashed to `squash` up and down (a ring on the ground takes squash(ctx)). Its
// colour cools through `bands` as it runs out; near its end it breaks into arcs (`breakup`, 0 to 1). With
// `rimOut` its rim lies outside it.
export function ring(ctx, ramp, b) {
	const s = { at: [0, 0], start: 0, life: 0.3, from: 0.2, to: 1.2, width: 0.25, widthEnd: 0.06, squash: 1, rim: -1, bands: [5, 4, 3, 2], breakup: 0.6, seed: 1, ...b };
	const shape = /* glsl */ `
		float shape(vec2 p, out float x) {
			float k = (uT - ${f(s.start)}) / ${f(s.life)};
			x = 1.0;
			if (k < 0.0 || k >= 1.0) return 1.0;
			float g = ease3(k);
			float R = mix(${f(s.from)}, ${f(s.to)}, g);
			float w = mix(${f(s.width)}, ${f(s.widthEnd)}, g);
			vec2 q = p - ${v2(s.at)};
			q.y /= ${f(s.squash)};
			float r = length(q);
			float a = atan(q.y, q.x);
			// Under the squash the ring's top and bottom stay a pixel or more thick.
			float d = abs(r - R) - 0.5 * max(w, uSPP / ${f(s.squash)} * 0.75);
			x = clamp(k * 1.1 + abs(r - R) / max(w, 1e-3) * 0.3, 0.0, 0.999);
			if (k > 1.0 - ${f(s.breakup)} && vnoise(vec2(a * 3.0 + ${f(s.seed * 7.1)}, ${f(s.seed)})) < (k - 1.0 + ${f(s.breakup)}) / ${f(s.breakup)} * 0.9) return 1.0;
			return d;
		}
		float glowAt() {
			float k = (uT - ${f(s.start)}) / ${f(s.life)};
			return k < 0.0 || k >= 1.0 ? 0.0 : 1.0 - k;
		}
	`;
	return piece(ctx, { ramp, layer: s.layer, glow: s.glowLayer, order: s.order ?? 2, glsl: shaded(shape, { rim: s.rim, rimOut: s.rimOut, bands: s.bands, glow: s.glow, glowAt: "glowAt()" }) });
}

// Puffs of dust or smoke: `count` round blobs that start round `at` (spread `spread`), grow from `r0` to
// `r1` studs, drift along `drift` (studs over their life) with `rise` added, and wear away into holes in
// their last third. Each lives `life` seconds from start + its share of `stagger`. Light comes from up
// left: `colours` = [rim, shadow, body, light] (rim -1 for none); a puff is mostly its body, lit toward the
// light with only a thin shadow under it, so it reads as a cloud and not a stone. `ground` sets their drift
// out along the ground both ways (squashed), for a puff where something lands; `wear` is when, as a share of
// its life, a puff starts to break into wisps. With `period` above 0 every puff repeats on that period (a
// loop book: let `stagger` be the period and `life` shorter than it).
export function puffs(ctx, ramp, b) {
	const s = { at: [0, 0], count: 7, seed: 1, spread: [0.5, 0.15], r0: 0.12, r1: 0.4, drift: [0, 0], rise: 0.3, ground: 0, start: 0, stagger: 0.05, life: 0.4, wear: 0.5, colours: [0, 1, 2, 3], period: 0, ...b };
	const [rim, dark, body, light] = s.colours;
	const glsl = /* glsl */ `
		const int N = ${s.count};
		// Blob i now: its middle (xy) and radius (z); z <= 0 when it is not there. w: its age, 0 to 1.
		vec4 blob(int i) {
			float fi = float(i);
			vec4 r = hash41(fi * 5.13 + ${f(s.seed * 17.3)});
			vec4 q = hash41(fi * 2.71 + ${f(s.seed * 3.9 + 5)});
			float birth = ${f(s.start)} + ${f(s.stagger)} * r.w;
			float life = ${f(s.life)} * mix(0.75, 1.15, q.x);
			float k = ${s.period > 0 ? `mod(uT - birth, ${f(s.period)}) / life` : "(uT - birth) / life"};
			if (k < 0.0 || k >= 1.0) return vec4(0.0, 0.0, -1.0, 1.0);
			float g = ease3(k);
			vec2 side = vec2(r.x * 2.0 - 1.0, r.y * 2.0 - 1.0);
			vec2 start = ${v2(s.at)} + side * ${v2(s.spread)};
			vec2 out_ = ${f(s.ground)} * vec2(sign(side.x) * (0.5 + abs(side.x)), side.y * 0.3);
			vec2 c = start + (${v2(s.drift)} * mix(0.6, 1.3, q.y) + out_) * g + vec2(0.0, ${f(s.rise)}) * g * mix(0.6, 1.4, q.z);
			float rad = mix(${f(s.r0)}, ${f(s.r1)}, g) * mix(0.7, 1.25, q.w);
			// In the last third it shrinks a little as it wears away.
			rad *= 1.0 - 0.35 * smoothstep(0.66, 1.0, k);
			return vec4(c, rad, k);
		}
		// <= 0 inside the puffs; n: the outward direction of the blob that holds p, k its age.
		float cloud(vec2 p, out vec2 n, out float k) {
			float best = 1e3;
			n = vec2(0.0);
			k = 1.0;
			for (int i = 0; i < N; i++) {
				vec4 b = blob(i);
				if (b.z <= 0.0) continue;
				vec2 d = p - b.xy;
				float e = length(d) - b.z;
				// Worn holes: noise eats the blob, from its edge inward, in its last third.
				float wear = smoothstep(${f(s.wear)}, 1.0, b.w);
				float eat = wear * 1.2 - 0.2 + 0.4 * (length(d) / b.z - 0.5);
				if (wear > 0.0 && vnoise(p * 4.0 + float(i) * 3.7) < eat) e = max(e, 0.01);
				if (e < best) {
					best = e;
					n = d / max(b.z, 1e-3);
					k = b.w;
				}
			}
			return best;
		}
		void draw() {
			vec2 n;
			float k;
			float d = cloud(P, n, k);
#ifdef SOFT
			add(uRamp[${body}], 0.35 * (1.0 - k) * pow(max(1.0 - max(d, 0.0) / 0.3, 0.0), 2.0));
#else
			if (d > 0.0) return;
			${
				rim >= 0
					? `vec2 m;
			float j;
			if (cloud(P + vec2(uSPP, 0.0), m, j) > 0.0 || cloud(P - vec2(uSPP, 0.0), m, j) > 0.0 || cloud(P + vec2(0.0, uSPP), m, j) > 0.0 || cloud(P - vec2(0.0, uSPP), m, j) > 0.0) {
				put(${rim});
				return;
			}`
					: ""
			}
			float l = dot(n, vec2(-0.6, 0.8));
			float out_ = length(n);
			put(l > 0.2 && out_ > 0.3 ? ${light} : l < -0.45 && out_ > 0.72 ? ${dark} : ${body});
#endif
		}
	`;
	return piece(ctx, { ramp, layer: s.layer, glow: s.glowLayer, order: s.order ?? 1, glsl });
}

// Speed left behind a body that moved `toward` (-1 the screen's left, 1 its right) and ended at `at`: a
// band `band` studs thick at its head (0 for none) running `length` studs back, and `lines` 1-pixel speed
// lines round it within `spread` studs up and down. The head crosses from the far end over `sweep`; after
// `hold` the band draws back toward the head and thins away over `fade`, and the lines drift back.
export function streaks(ctx, ramp, b) {
	const s = { at: [0, 0], toward: -1, start: 0, length: 4, sweep: 0.06, hold: 0.04, fade: 0.2, band: 0.3, lines: 6, spread: 1.2, seed: 1, rim: 0, bands: [5, 4, 3, 2], lineBands: null, ...b };
	const lineBands = s.lineBands ?? s.bands;
	const glsl = /* glsl */ `
		${band(s.bands)}
		const int LINEB[${lineBands.length}] = ${intList(lineBands)};
		int lineAt(float x) { return LINEB[clamp(int(floor(x * ${f(lineBands.length)})), 0, ${lineBands.length - 1})]; }
		// Where the head and the tail are now (studs behind the end) and how far the band has drawn back.
		vec3 ends() {
			float k = uT - ${f(s.start)};
			float head = ${f(s.length)} * (1.0 - ease3(k / ${f(s.sweep)}));
			float back = clamp((k - ${f(s.sweep + s.hold)}) / ${f(s.fade)}, 0.0, 1.0);
			float tail = mix(${f(s.length)}, head, ease3(back));
			return vec3(head, tail, back);
		}
		vec2 behind(vec2 p) {
			vec2 q = p - ${v2(s.at)};
			q.x *= ${f(-s.toward)};
			return q;
		}
		// <= 0 inside the band; x from 0 hottest to 1.
		float bandShape(vec2 p, out float x) {
			x = 1.0;
			if (${f(s.band)} <= 0.0 || uT < ${f(s.start)}) return 1.0;
			vec3 e = ends();
			if (e.z >= 1.0) return 1.0;
			vec2 q = behind(p);
			float h = ${f(s.band)} * (1.0 - 0.6 * e.z);
			float along = (q.x - e.x) / max(e.y - e.x, 1e-3);
			float hw = -1.0;
			if (q.x < e.x) {
				float c = (e.x - q.x) / (0.8 * h);
				if (c < 1.0) hw = h * sqrt(1.0 - c * c);
			} else if (along <= 1.0) {
				hw = h * pow(1.0 - along, 0.7);
			}
			if (hw <= 0.0) return 1.0;
			x = clamp(abs(q.y) / hw * 0.6 + max(along, 0.0) * 0.45 + e.z * 0.4, 0.0, 0.999);
			return abs(q.y) - hw;
		}
		// The speed line that holds p, if any: its colour band in x.
		bool lineAtP(vec2 p, out float x) {
			x = 1.0;
			if (uT < ${f(s.start)}) return false;
			vec3 e = ends();
			if (e.z >= 1.0) return false;
			vec2 q = behind(p);
			float k = uT - ${f(s.start)};
			for (int i = 0; i < ${s.lines}; i++) {
				vec4 r = hash41(float(i) * 6.7 + ${f(s.seed * 3.3)});
				float y = (r.x - 0.5) * ${f(s.spread)};
				if (abs(q.y - y) >= 0.5 * uSPP) continue;
				float a0 = mix(e.x, e.y, 0.15 + 0.55 * r.y) + k * mix(1.0, 4.0, r.z);
				float a1 = a0 + ${f(s.length)} * mix(0.12, 0.4, r.w) * (1.0 - e.z);
				if (q.x >= a0 && q.x <= min(a1, e.y + 0.3)) {
					x = clamp(0.2 + 0.5 * (q.x - a0) / max(a1 - a0, 1e-3) + 0.4 * e.z, 0.0, 0.999);
					return true;
				}
			}
			return false;
		}
		void draw() {
			float x;
#ifdef SOFT
			float d = bandShape(P, x);
			vec3 e = ends();
			if (uT >= ${f(s.start)} && e.z < 1.0) add(uRamp[${glowOf(s.glow).colour}], ${f(glowOf(s.glow).alpha)} * (1.0 - e.z) * pow(max(1.0 - max(d, 0.0) / ${f(glowOf(s.glow).reach)}, 0.0), 2.0));
#else
			if (bandShape(P, x) <= 0.0) {
				${
					s.rim >= 0
						? `float y;
				if (bandShape(P + vec2(uSPP, 0.0), y) > 0.0 || bandShape(P - vec2(uSPP, 0.0), y) > 0.0 || bandShape(P + vec2(0.0, uSPP), y) > 0.0 || bandShape(P - vec2(0.0, uSPP), y) > 0.0) {
					put(${s.rim});
					return;
				}`
						: ""
				}
				put(bandAt(x));
				return;
			}
			if (lineAtP(P, x)) put(lineAt(x));
#endif
		}
	`;
	return piece(ctx, { ramp, layer: s.layer, glow: s.glowLayer, order: s.order ?? 1, glsl });
}

// Cracks that run out along the ground from `at`: `count` jagged lines `length` studs long, squashed to
// `squash` up and down, wider near their start. They open over `grow` and cool through `bands` over
// `life`, then close from their tips.
export function cracks(ctx, ramp, b) {
	const s = { at: [0, 0], count: 6, length: 1.6, squash: 0.3, seed: 1, start: 0, grow: 0.06, life: 0.4, width: 2, bands: [5, 4, 3, 2, 1], rim: -1, ...b };
	const shape = /* glsl */ `
		float shape(vec2 p, out float x) {
			float k = uT - ${f(s.start)};
			x = 1.0;
			if (k < 0.0 || k >= ${f(s.life)}) return 1.0;
			float g = ease3(k / ${f(s.grow)});
			float cool = k / ${f(s.life)};
			vec2 q = p - ${v2(s.at)};
			// Each line's joints lie on the ground and show squashed; distances are on the screen.
			vec2 sq = vec2(1.0, ${f(s.squash)});
			float best = 1e3;
			float along = 0.0;
			for (int i = 0; i < ${s.count}; i++) {
				vec4 r = hash41(float(i) * 9.17 + ${f(s.seed * 4.3)});
				// The lines spread round the full circle, but more of them run along the screen's width.
				float a = (float(i) + 0.5 * r.x) / ${f(s.count)} * TAU;
				a += 0.35 * sin(2.0 * a);
				float len = ${f(s.length)} * mix(0.55, 1.0, r.y) * g * (1.0 - 0.7 * smoothstep(0.55, 1.0, cool));
				vec2 a0 = vec2(0.0);
				for (int j = 0; j < 4; j++) {
					float t1 = float(j + 1) / 4.0;
					vec2 jog = (vec2(hash11(float(i * 4 + j) + ${f(s.seed)}), hash11(float(i * 4 + j) * 1.3 + ${f(s.seed + 2)})) - 0.5) * 0.45 * ${f(s.length)} / 4.0;
					vec2 a1 = vec2(cos(a), sin(a)) * len * t1 + (j < 3 ? jog : vec2(0.0));
					float d = sdSeg(q, a0 * sq, a1 * sq);
					if (d < best) {
						best = d;
						along = (float(j) + clamp(dot(q - a0 * sq, (a1 - a0) * sq) / max(dot((a1 - a0) * sq, (a1 - a0) * sq), 1e-6), 0.0, 1.0)) / 4.0;
					}
					a0 = a1;
				}
			}
			float w = uSPP * (0.5 * ${f(s.width)} * (1.0 - 0.6 * along) + 0.25);
			x = clamp(cool * 0.85 + along * 0.4, 0.0, 0.999);
			return best - w;
		}
		float glowAt() {
			float k = (uT - ${f(s.start)}) / ${f(s.life)};
			return k < 0.0 || k >= 1.0 ? 0.0 : 1.0 - k;
		}
	`;
	return piece(ctx, { ramp, layer: s.layer, glow: s.glowLayer, order: s.order ?? 1, glsl: shaded(shape, { rim: s.rim, bands: s.bands, glow: s.glow, glowAt: "glowAt()" }) });
}
