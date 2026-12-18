import { RAD, assemble, f, particles, piece, softPiece, v2 } from "../flat.js";
import { ALERT, BIRD, FOAM, GRASS, GUST, LEAF, RIPPLE, SPARKLE, TURN, WIND } from "../ramps.js";

// The field's effects for Green Hills (its farmland and meadows),
// and the battle's turn ring. Every loop is a function of its phase uT / period with whole cycles in one
// period, or of particles that come back on the period, so each loop book closes. Each effect's comment
// names its origin; anything on the ground is drawn foreshortened, as the camera that sees it does.

// Butterflies round the flowers they visit (the origin is the ground under the flowers), 9 x 7 art pixels each with
// a dark body, two-tone wings and a dark outline, so they read on bright grass. They flit: a short hover, a quick
// eased hop in a new direction (some hops a glide on level wings), and now and then one settles on a flower with its
// wings folded for half a second. While flying their wings beat through four poses (up, half, down, half) at the
// book's 12 frames a second, and the body lifts a pixel on each down stroke.
const BUTTERFLY_RAMP = [
	[52, 40, 34],
	[92, 68, 48],
	[242, 222, 124],
	[214, 174, 72],
	[156, 98, 40],
	[236, 232, 214],
	[194, 194, 186],
	[104, 102, 110],
];
// Poses, 9 x 7 art pixels, rows from the top: . clear, o outline, b body, w wing, s its shade, t its tip.
const BUTTERFLY_POSES = [
	// 0 up
	[".oo...oo.", "otwo.owto", ".owwowwo.", "..owbwo..", "...obo...", "....o....", "........."],
	// 1 half
	[".........", ".oo...oo.", "otwobowto", "owwwbwwwo", ".oswbwso.", "...ooo...", "........."],
	// 2 down
	[".........", ".........", "...obo...", ".oowbwoo.", "owwwbwwwo", "otso.osto", ".oo...oo."],
	// 3 level (a glide)
	[".........", "ooo...ooo", "otwobowto", "owwwbwwwo", ".oswbwso.", "..ooooo..", "........."],
	// 4 folded (settled on a flower)
	[".........", "...oo....", "..otwo...", "..owwo...", "..oswbo..", "...ooo...", "........."],
];
const POSE_CODE = { ".": 0, o: 1, b: 2, w: 3, s: 4, t: 5 };
export function createButterflies(ctx, { period = 3 } = {}) {
	const ramp = BUTTERFLY_RAMP;
	// Each flier's way over one loop: [time, x, y, how it leaves this point] (studs over the ground; "f" hovers, then
	// hops to the next point flapping, "g" hovers, then glides there, "l" sits folded until the next time). The last
	// point is the first a loop later.
	// Each keeps to its own part of the patch (left, high right, low right), so the three rarely cross.
	const fliers = [
		{
			white: false,
			beat: 0,
			way: [
				[0.0, -1.2, 1.2, "f"],
				[0.4, -0.55, 1.6, "f"],
				[0.75, -0.3, 1.1, "g"],
				[1.25, -0.95, 0.85, "f"],
				[1.55, -1.05, 0.55, "l"],
				[2.15, -1.05, 0.55, "f"],
				[2.55, -1.5, 1.45, "f"],
			],
		},
		{
			white: true,
			beat: 1,
			way: [
				[0.0, 0.95, 1.55, "f"],
				[0.35, 1.35, 1.75, "f"],
				[0.7, 0.55, 1.72, "g"],
				[1.3, -0.25, 1.68, "f"],
				[1.7, 0.35, 1.45, "f"],
				[2.05, 1.05, 1.72, "f"],
				[2.5, 1.45, 1.5, "f"],
			],
		},
		{
			white: false,
			beat: 2,
			way: [
				[0.0, 0.1, 0.6, "g"],
				[0.6, 1.35, 0.85, "f"],
				[0.95, 0.95, 0.55, "f"],
				[1.35, 1.5, 0.95, "f"],
				[1.65, 1.2, 0.5, "l"],
				[2.2, 1.2, 0.5, "f"],
				[2.6, 0.4, 0.8, "f"],
			],
		},
	];
	const codes = BUTTERFLY_POSES.flatMap((pose) => pose.flatMap((row) => [...row].map((ch) => POSE_CODE[ch])));
	const kind = { f: 0, g: 1, l: 2 };
	const flierGlsl = (b, i) => {
		const way = [...b.way, [period, b.way[0][1], b.way[0][2], b.way[0][3]]];
		const n = way.length;
		return `{
				const float T[${n}] = float[${n}](${way.map((w) => f(w[0])).join(", ")});
				const vec2 W[${n}] = vec2[${n}](${way.map((w) => v2([w[1], w[2]])).join(", ")});
				const int M[${n}] = int[${n}](${way.map((w) => kind[w[3]]).join(", ")});
				float t = mod(uT, ${f(period)});
				vec2 at = W[0];
				int pose = 0;
				for (int k = 0; k < ${n - 1}; k++) {
					if (t < T[k] || t >= T[k + 1]) continue;
					float e = (t - T[k]) / (T[k + 1] - T[k]);
					if (M[k] == 2) {
						at = W[k];
						// Settled, it opens its wings once, briefly.
						pose = e > 0.45 && e < 0.6 ? 0 : 4;
						break;
					}
					// A short hover, then a quick eased hop that arcs up a little on its way.
					float go = smoothstep(0.3, 1.0, e);
					at = mix(W[k], W[k + 1], go) + vec2(0.0, 0.18 * sin(PI * go));
					int beat = int(floor(t * 12.0 + 0.5)) + ${b.beat};
					int stroke = beat - 4 * (beat / 4);
					pose = M[k] == 1 && go > 0.05 && go < 0.95 ? 3 : stroke == 0 ? 0 : stroke == 2 ? 2 : 1;
					if (pose == 2) at.y += 0.1;
					break;
				}
				vec2 c = cellsFrom(at + vec2(0.05, 0.05));
				int col = int(c.x) + 4;
				int row = 3 - int(c.y);
				if (col >= 0 && col < 9 && row >= 0 && row < 7) {
					int code = CODES[pose * 63 + row * 9 + col];
					if (code > 0) {
						put(code == 1 ? 0 : code == 2 ? 1 : ${b.white ? 5 : 2} + (code - 3));
						return;
					}
				}
			}`;
	};
	const glsl = /* glsl */ `
		const int CODES[${codes.length}] = int[${codes.length}](${codes.join(", ")});
		void draw() {
#ifndef SOFT
			${fliers.map(flierGlsl).join("\n\t\t\t")}
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "butterflies", glsl })]);
}

// Leaves drifting down from a tree, swaying and tumbling: olive and yellow-green, two warm orange. Each
// falls from `top` studs to the ground (the origin, under the tree), lies there a moment and is gone,
// then falls again on the loop.
export function createLeaves(ctx, { period = 4, top = 6.0 } = {}) {
	const ramp = LEAF;
	const glsl = /* glsl */ `
		const int N = 8;
		// 0 olive, 1 yellow-green, 2 orange.
		const int KIND[8] = int[8](0, 1, 0, 2, 1, 0, 2, 0);
		// Leaf i now: its middle (on whole art pixels, xy), its turn (z) and how wide it shows as it
		// tumbles (w); scale is 0 while it is not there.
		vec4 leafAt(int i, out float scale) {
			float fi = float(i);
			vec4 r = hash41(fi * 4.37 + 2.0);
			float k = fract(uT / ${f(period)} + r.x);
			float x0 = (r.y - 0.5) * 2.0;
			float swing = TAU * 2.0 * min(k, 0.84) + r.z * 6.0;
			vec2 at;
			float turn;
			float open;
			if (k < 0.84) {
				// It levels out as it comes down to land.
				float land = smoothstep(0.7, 0.84, k);
				at = vec2(x0 + 0.42 * sin(swing), mix(${f(top)}, 0.24, k / 0.84));
				turn = mix(0.65 * cos(swing) + (r.w - 0.5), 0.15 * (r.w - 0.5), land);
				open = mix(0.35 + 0.65 * abs(cos(TAU * 3.0 * k + r.w * 5.0)), 0.5, land);
			} else {
				// Lying on the ground where it landed.
				at = vec2(x0 + 0.42 * sin(swing) + (k - 0.84) * 0.3, 0.22);
				turn = 0.15 * (r.w - 0.5);
				open = 0.5;
			}
			scale = smoothstep(0.0, 0.05, k) * (1.0 - smoothstep(0.95, 1.0, k));
			at = gCorner + (floor((at - gCorner) / uSPP) + 0.5) * uSPP;
			return vec4(at, turn, open);
		}
		// The leaf that holds p (-1 for none): a pointed lens 0.68 studs long with a stem; side > 0 on its lit half.
		int leafHolding(vec2 p, out float side) {
			int hit = -1;
			side = 0.0;
			for (int i = 0; i < N; i++) {
				float scale;
				vec4 l = leafAt(i, scale);
				if (scale < 0.05) continue;
				vec2 q = rot(-l.z) * (p - l.xy) / scale;
				q.y /= l.w;
				float u = q.x / 0.34;
				bool blade = abs(q.x) <= 0.34 && abs(q.y) <= 0.15 * (1.0 - u * u);
				bool stem = q.x < -0.33 && q.x > -0.44 && abs(q.y) < 0.035 / l.w;
				if (blade || stem) {
					hit = i;
					side = q.y + 0.03;
				}
			}
			return hit;
		}
		void draw() {
#ifndef SOFT
			float side;
			int i = leafHolding(P, side);
			if (i >= 0) {
				int kind = KIND[i];
				put(kind == 2 ? (side > 0.0 ? 5 : 4) : kind == 1 ? (side > 0.0 ? 3 : 2) : (side > 0.0 ? 2 : 1));
				return;
			}
			// Each leaf's outline lies outside it, so the thin blade keeps its colours.
			float s2;
			for (int k = 0; k < 4; k++) {
				vec2 d = k == 0 ? vec2(uSPP, 0.0) : k == 1 ? vec2(-uSPP, 0.0) : k == 2 ? vec2(0.0, uSPP) : vec2(0.0, -uSPP);
				int j = leafHolding(P + d, s2);
				if (j >= 0) {
					put(KIND[j] == 2 ? 6 : 0);
					return;
				}
			}
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "leaves", glsl })]);
}

// White water churning where the brook falls, `width` studs wide: a band of foam whose crest heaves, its
// lower edge breaking into lace and bubbles, and droplets thrown up; the soft card is the mist over it.
// The origin is the middle of the fall's foot, on the water.
// Foam, its whites capped under the bloom (near white (236, 244, 238), never 255).
const FOAM_CAPPED = [...FOAM.slice(0, 3), [194, 218, 210], [220, 234, 228], [236, 244, 238]];
export function createWaterfallFoam(ctx, { period = 1, width = 8 } = {}) {
	const ramp = FOAM_CAPPED;
	const half = width / 2;
	const glsl = /* glsl */ `
		// Noise that churns with the loop: it comes back to itself each period.
		float churn(float x, float y, float ph, float n) { return vnoiseX(vec2(ph * n, x * 2.3 + y * 7.0), n); }
		void draw() {
			float ph = uT / ${f(period)};
			float end = 1.0 - smoothstep(${f(half - 0.8)}, ${f(half)}, abs(P.x));
			float top = end * (0.18 + 0.36 * churn(P.x * 0.8, 0.0, ph, 4.0) + 0.12 * churn(P.x * 2.6, 1.3, ph, 8.0));
			float bottom = -end * (0.24 + 0.14 * churn(P.x * 0.8, 4.0, ph, 4.0));
			// Boils of white water heave along the crest, each swelling and sinking on the loop.
			for (int i = 0; i < 9; i++) {
				float fi = float(i);
				float x = (fi - 4.0) * ${f((width - 1.4) / 8)} + 0.25 * sin(fi * 2.1);
				float swell = sin(TAU * (ph * (i % 2 == 0 ? 1.0 : 2.0)) + fi * 1.9);
				float rad = (0.2 + 0.12 * swell * swell) * (1.0 - smoothstep(${f(half - 1.0)}, ${f(half)}, abs(x)));
				vec2 c = vec2(x, 0.3 + 0.1 * swell);
				vec2 d = P - c;
				if (length(d) < rad) top = max(top, P.y + 0.001);
			}
#ifdef SOFT
			float rise = smoothstep(-0.5, 0.25, P.y) * (1.0 - smoothstep(0.35, 2.1, P.y));
			add(uRamp[4], 0.42 * end * rise * (0.7 + 0.3 * churn(P.x * 0.4, P.y * 0.2, ph, 4.0)));
#else
			if (end <= 0.0 || P.y > top || P.y < bottom) return;
			float x = (top - P.y) / max(top - bottom, 1e-3);
			float hole = churn(P.x * 3.6, P.y * 1.9 + 7.0, ph, 4.0);
			// Bubbles in the lower foam, and its lower edge breaking into lace.
			if (x > 0.82 && hole > 0.5) return;
			if (x > 0.5 && hole > 0.7) {
				put(1);
				return;
			}
			put(x < 0.22 ? 5 : x < 0.45 ? 4 : x < 0.7 ? 3 : 2);
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "foam", glow: "glow", glsl, order: 1 }),
		particles(ctx, {
			ramp,
			layer: "foam",
			count: 14,
			seed: 9,
			period,
			spawn: /* glsl */ `
				o = vec2((r.x - 0.5) * ${f(width - 1.6)}, 0.45 + 0.15 * r.y);
				v = vec2((r.z - 0.5) * 0.4, mix(3.0, 4.6, r.w));
				birth = fi / 14.0 * ${f(period)};
				life = mix(0.12, 0.2, s.x) * ${f(period)};
				size = 1.0;
			`,
			gravity: [0, -10],
			shape: "streak",
			stretch: 0.5,
			colours: [3, 4, 5],
			heat: [1, 0.2],
			order: 2,
		}),
		particles(ctx, {
			ramp,
			layer: "foam",
			glowLayer: "glow",
			count: 26,
			seed: 6,
			period,
			spawn: /* glsl */ `
				o = vec2((r.x - 0.5) * ${f(width - 1.0)}, 0.3 + 0.2 * r.y);
				v = vec2((r.z - 0.5) * 1.4, mix(2.0, 3.8, r.w));
				birth = fi / 26.0 * ${f(period)};
				life = mix(0.32, 0.5, s.x) * ${f(period)};
				size = s.y < 0.3 ? 1.0 : 0.0;
			`,
			gravity: [0, -13],
			shape: "dot",
			colours: [3, 4, 5],
			heat: [1, 0.3],
			order: 2,
			glow: { colour: 4, alpha: 0.3, reach: 2 },
		}),
	]);
}

// The sun's glitter on still water, a floor book (drawn straight down; the origin is the middle of the water): brief
// flashes, each 0.15 s, of one to three art pixels across, scattered along the sun's path on the water, which runs from
// near the camera toward the sun, far off up to the left, the flashes thicker toward it, on a loop of `period` seconds;
// each flash lands somewhere new. A flash is four art pixels deep, so the field camera's low pitch still shows it a pixel
// tall. The soft card is a faint bokeh round each flash and a faint sheen along the path. Its cream is capped at
// (244, 234, 200), under the bloom; no crosses (the sparkly spot alone twinkles as a star).
const GLITTER = [
	[176, 160, 112],
	[230, 214, 160],
	[244, 234, 200],
];
export function createWaterGlints(ctx, { period = 2, count = 16, near = [1.3, -1.3], far = [-2.6, 1.1], flash = 0.15 } = {}) {
	const ramp = GLITTER;
	const glsl = /* glsl */ `
		const vec2 NEAR = ${v2(near)};
		const vec2 FAR = ${v2(far)};
		void draw() {
			float ph = uT / ${f(period)};
			vec2 path = normalize(FAR - NEAR);
			vec2 across = vec2(-path.y, path.x);
#ifdef SOFT
			float t = clamp(dot(P - NEAR, path) / length(FAR - NEAR), 0.0, 1.0);
			float side = dot(P - NEAR, across) / mix(0.5, 1.1, t);
			add(uRamp[1], 0.07 * t * exp(-side * side) * smoothstep(0.0, 0.2, t) * (1.0 - smoothstep(0.9, 1.0, t)));
#endif
			for (int i = 0; i < ${count}; i++) {
				vec4 r = hash41(float(i) * 3.91 + 5.0);
				float cycles = r.y < 0.5 ? 2.0 : 3.0;
				float run = ph * cycles + r.x;
				float u = fract(run);
				float L = ${f(flash / period)} * cycles;
				if (u >= L) continue;
				float k = u / L;
				// Where this flash lands: a new place each time it comes round (the loop holds whole cycles).
				vec4 q = hash41(float(i) * 7.7 + mod(floor(run), cycles) * 19.3 + 1.0);
				float t = sqrt(q.x);
				vec2 at = mix(NEAR, FAR, t) + across * (q.y - 0.5) * mix(0.6, 1.4, t);
				float b = sin(PI * k);
#ifdef SOFT
				vec2 d = (P - at) / vec2(1.0, 3.6);
				add(uRamp[1], 0.3 * b * pow(max(1.0 - length(d) / 0.28, 0.0), 2.0));
#else
				vec2 c = cellsFrom(at);
				float n = floor(mix(0.0, q.z < 0.3 ? 1.0 : 0.0, b) + (b > 0.6 && q.w < 0.4 ? 1.0 : 0.0));
				if (c.y >= -1.0 && c.y <= 2.0 && abs(c.x) <= n) {
					put(c.x == 0.0 && b > 0.6 ? 2 : 1);
					return;
				}
#endif
			}
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "glints", glow: "glow", glsl })]);
}

// Smoke from a chimney (a soft book): one column that leaves the chimney's top (the origin) thin and dense and swells
// as it rises and slows, bending away to the right on the wind and swaying. It is built of overlapping puffs whose
// densities add, so they run together into one body with soft lobes (never a string of beads); noise that rises with
// it wears its edges, more as it ages, and it thins away high up. It is lit from up left across the whole column (the
// light falls on the side where its density drops toward the sun), darker and warmer at its foot and paler and
// thinner above, and its alpha takes three steps, as the pixel world's shading does, `alpha` at most. With `campfire`
// it is a campfire's thin smoke instead: it leaves above the flame's tips `base` studs up, lit orange from below,
// flickering as the fire does.
const SMOKE_RAMP = [
	[124, 114, 106],
	[168, 160, 150],
	[214, 208, 198],
	[214, 128, 70],
];
export function createChimneySmoke(ctx, options = {}) {
	const fire = !!options.campfire;
	const {
		period = 3,
		count = fire ? 20 : 26,
		rise = fire ? 3.4 : 5.0,
		drift = fire ? 0.9 : 1.8,
		base = fire ? 1.3 : 0.3,
		r0 = fire ? 0.16 : 0.3,
		r1 = fire ? 0.66 : 1.5,
		alpha = fire ? 0.24 : 0.34,
	} = options;
	const ramp = SMOKE_RAMP;
	const glsl = /* glsl */ `
		// The column's middle at height h over its foot: it bends away on the wind and sways slowly (whole cycles a loop).
		float midAt(float h, float ph) {
			float k = clamp(h / ${f(rise)}, 0.0, 1.0);
			return ${f(drift)} * k * k + 0.2 * k * sin(TAU * ph - h * 0.9);
		}
		// The smoke's density at p (the puffs' sum) and the mean age of the puffs there (0 new, 1 old).
		float density(vec2 p, float ph, out float age) {
			float sum = 0.0;
			float aged = 0.0;
			for (int i = 0; i < ${count}; i++) {
				float fi = float(i);
				float u = fract(ph + fi / ${f(count)});
				vec4 r = hash41(fi * 3.7 + 1.0);
				float h = ${f(rise)} * (1.0 - pow(1.0 - u, 1.6));
				// Higher up the puffs part and spread, and their weights grow uneven, so the plume breaks into lobes.
				vec2 c = vec2(midAt(h, ph) + (r.x - 0.5) * 0.9 * u * ${f(r1)}, ${f(base)} + h + (r.z - 0.5) * 0.45 * u * ${f(r1)});
				float rad = mix(${f(r0)}, ${f(r1)}, pow(u, 0.75)) * mix(0.65, 1.25, r.y);
				float strength = smoothstep(0.0, 0.08, u) * (1.0 - smoothstep(0.3, 1.0, u)) * mix(1.0, mix(0.25, 1.0, r.w), smoothstep(0.08, 0.35, u));
				// Near the foot a puff is stretched along its rise, so the column starts as one thin stream.
				vec2 q = (p - c) / vec2(rad, rad * mix(1.5, 0.9, smoothstep(0.0, 0.3, u)));
				float k = max(1.0 - dot(q, q), 0.0);
				float w = strength * k * k;
				sum += w;
				aged += w * u;
			}
			age = aged / max(sum, 1e-4);
			return sum;
		}
		void draw() {
			float ph = uT / ${f(period)};
			float age;
			float dense = density(P, ph, age);
			if (dense <= 0.02) return;
			// Worn edges: noise that rises with the smoke eats it, more as it ages.
			float n = vnoiseX(vec2(ph * 3.0 - P.y * ${f(fire ? 1.3 : 0.8)}, P.x * ${f(fire ? 2.6 : 1.6)} - P.y * 0.5), 3.0) * 0.6 + vnoiseX(vec2(ph * 6.0 - P.y * 3.0, P.x * 5.0), 6.0) * 0.4;
			float d = 0.95 * dense - (0.08 + 0.85 * age) * n;
			if (d <= 0.12) return;
			// Lit from up left: where the density falls toward the sun, the smoke faces it.
			float age2;
			float toward = density(P + vec2(-0.15, 0.2) * ${f(fire ? 0.8 : 1.4)}, ph, age2);
			float lit = clamp(0.5 + 1.6 * (dense - toward), 0.0, 1.0);
			// Three steps of alpha.
			float a = d > 0.7 ? 1.0 : d > 0.36 ? 0.66 : 0.36;
			a *= 0.82 + 0.18 * lit;
			float h01 = clamp((P.y - ${f(base)}) / ${f(rise)}, 0.0, 1.0);
			vec3 colour = lit > 0.62 ? uRamp[2] : lit > 0.34 ? uRamp[1] : uRamp[0];
			colour = mix(colour, uRamp[2], 0.3 * smoothstep(0.25, 0.9, h01));
			${
				fire
					? `// Firelight from below on its first stud, flickering.
			float lick = 0.85 + 0.15 * sin(TAU * ph * 6.0) * sin(TAU * ph * 4.0 + 1.0);
			colour = mix(colour, uRamp[3], (1.0 - smoothstep(0.0, 1.0, P.y - ${f(base)})) * 0.7 * lick);
			a *= smoothstep(${f(base - 0.05)}, ${f(base + 0.35)}, P.y);`
					: ""
			}
			add(colour, ${f(alpha)} * a * (1.0 - 0.45 * h01));
		}
	`;
	return assemble(ramp, [softPiece(ctx, { ramp, layer: "smoke", glsl })]);
}

// The sun's shafts through the tree line, which the sunbeams, their pools on the ground (sun_pool), the motes that
// drift in them (dust_motes) and the god rays share, so the motes glow only inside a shaft and each pool lies under a
// shaft's foot. The sun stands far up to the left, behind the trees: each shaft falls `lean` studs to the right for
// each stud it drops (a little more for those to the right, as rays from one sun fan out), from the canopy `canopy`
// studs up to the ground at the origin, where its foot is. A shaft is [its foot's x, its width at the foot, its
// strength, its phase, its lean, how far under the canopy its gap lies]: one wide shaft and three thin ones, unequal
// and unevenly spaced, in one cluster, never a comb, each from its own gap in the leaves. Its light is even along its
// length (it fades in over a few studs under its gap, raggedly, and stops at the ground), its core flat, its edges soft
// and a little ragged, with a faint skirt of haze, a faint grain along it that drifts, and a slow breath of a tenth.
const SHAFTS = [
	[-0.5, 3.4, 1.0, 0.0, 0.42, 0.0],
	[-3.6, 1.1, 0.7, 2.1, 0.39, 2.6],
	[2.3, 1.5, 0.8, 4.2, 0.44, 1.3],
	[4.3, 0.7, 0.55, 1.3, 0.46, 3.6],
];
// Sunlight, warm and saturated: it adds warmth where it falls and never greys what it covers.
const BEAM = [
	[255, 194, 112],
	[255, 206, 128],
	[255, 222, 160],
];
function shaftGlsl({ shafts = SHAFTS, canopy = 16.5, scale = 1, breath = 0.08, streak = 0.12, bands = 3, spread = 1 } = {}) {
	return /* glsl */ `
		// One shaft's light at p (0 to 1) and how far across it p lies (a, 0 in the middle, 1 at its edge).
		float shaft(vec2 p, float foot, float w, float s, float phase, float lean, float drop, float ph, out float a) {
			float y = p.y;
			float hw = 0.5 * w * ${f(scale * spread)} * (1.0 - 0.18 * y / ${f(canopy)});
			a = (p.x - (foot * ${f(scale)} - lean * y)) / sqrt(1.0 + lean * lean) / hw;
			a += 0.16 * (vnoise(vec2(y * ${f(0.5 / scale)} + phase * 3.0, phase)) - 0.5);
			float profile = max(1.0 - smoothstep(0.3, 1.05, abs(a)), 0.28 * exp(-a * a / 3.5));
			if (profile <= 0.002) return 0.0;
			float top = ${f(canopy)} - drop * ${f(scale)} + ${f(0.9 * scale)} * (vnoise(vec2(a * 1.4 + phase * 3.0, phase)) - 0.5);
			float ends = smoothstep(top, top - ${f(4.0 * scale)}, y) * smoothstep(-0.02, 0.3, y);
			float along = 0.9 + 0.1 * vnoise(vec2(y * ${f(0.3 / scale)}, phase * 2.0));
			float streaks = ${f(1 - streak)} + ${f(streak)} * vnoiseX(vec2(ph * ${f(bands)}, a * 1.2 + phase * 5.0), ${f(bands)});
			return s * profile * ends * along * streaks * (1.0 + ${f(breath)} * sin(TAU * ph + phase));
		}
		// The light of every shaft at p, 0 to 1, and the across of the strongest there.
		float shafts(vec2 p, float ph, out float across) {
			float l = 0.0;
			float top = 0.0;
			float a;
			across = 1.0;
			${shafts
				.map(
					([foot, w, s, phase, lean, drop]) => `{
				float k = shaft(p, ${f(foot)}, ${f(w)}, ${f(s)}, ${f(phase)}, ${f(lean)}, ${f(drop)}, ph, a);
				l += k;
				if (k > top) {
					top = k;
					across = a;
				}
			}`,
				)
				.join("\n\t\t\t")}
			return min(l, 1.0);
		}
		// The pools of light on the ground under the feet (P on the ground, y away from the camera): each a soft
		// ellipse a little longer than its shaft is wide.
		float pools(vec2 p, float ph) {
			float l = 0.0;
			${shafts
				.map(
					([foot, w, s, phase]) => `{
				vec2 q = (p - vec2(${f(foot * scale)}, 0.0)) / vec2(${f((0.7 * w + 0.4) * scale)}, ${f((0.55 * w + 0.5) * scale)});
				l += ${f(s)} * pow(max(1.0 - dot(q, q), 0.0), 1.5) * (1.0 + ${f(breath * 0.6)} * sin(TAU * ph + ${f(phase)}));
			}`,
				)
				.join("\n\t\t\t")}
			return min(l, 1.0);
		}
	`;
}

// Sunbeams (a soft book), light through a tree line: shafts of warm light from the canopy to the
// ground, at alpha `alpha` at most, and (layer "pool", a floor book) the warm pool each lays on the ground at its foot.
// The origin is the ground under the shafts' feet; place it behind the action (at the tree line), never in front of a
// building or the walk, so the light hangs behind what it lights.
export function createSunbeams(ctx, { period = 6, alpha = 0.16, pool = 0.18 } = {}) {
	const ramp = BEAM;
	const beams = /* glsl */ `
		${shaftGlsl()}
		void draw() {
			float ph = uT / ${f(period)};
			float a;
			float l = shafts(P, ph, a);
			if (l <= 0.0) return;
			add(mix(uRamp[0], uRamp[2], l * (1.0 - 0.6 * abs(a))), ${f(alpha)} * l);
		}
	`;
	const pools = /* glsl */ `
		${shaftGlsl()}
		void draw() {
			float l = pools(P, uT / ${f(period)});
			if (l > 0.0) add(mix(uRamp[0], uRamp[1], l), ${f(pool)} * l);
		}
	`;
	return assemble(ramp, [softPiece(ctx, { ramp, layer: "beams", glsl: beams }), softPiece(ctx, { ramp, layer: "pool", glsl: pools })]);
}

// Dust motes in the sunbeams: warm one-pixel points that drift slowly on closed paths and show only while they are
// inside a shaft (the sunbeams' own, so place this at the sunbeams' origin), brighter the stronger its light; now and
// then one catches the sun. `count` motes live near the shafts, between the ground and `top` studs up.
const MOTE = [
	[196, 160, 92],
	[226, 194, 124],
	[240, 216, 160],
];
export function createDustMotes(ctx, { period = 5, count = 16, top = 6.8, size = [10, 8], offset = [0, 4] } = {}) {
	const ramp = MOTE;
	const glsl = /* glsl */ `
		${shaftGlsl()}
		const vec4 FEET[${SHAFTS.length}] = vec4[${SHAFTS.length}](${SHAFTS.map(([foot, w, , , lean]) => `vec4(${f(foot)}, ${f(w)}, ${f(lean)}, 0.0)`).join(", ")});
		void draw() {
			float ph = uT / ${f(period)};
			for (int i = 0; i < ${count}; i++) {
				vec4 r = hash41(float(i) * 2.73 + 9.0);
				vec4 s = hash41(float(i) * 6.11 + 1.0);
				// Its home: a point in one of the shafts (the wide one most), drifting on a slow eased loop.
				int k = r.x < 0.5 ? 0 : r.x < 0.67 ? 1 : r.x < 0.85 ? 2 : 3;
				vec4 sh = FEET[k];
				float y = mix(0.7, ${f(top)}, r.y);
				// Kept 0.6 studs inside the frame, past the farthest it drifts.
				vec2 home = clamp(vec2(sh.x - sh.z * y + (r.z - 0.5) * sh.y * 0.9, y), ${v2([offset[0] - size[0] / 2 + 0.7, offset[1] - size[1] / 2 + 0.7])}, ${v2([offset[0] + size[0] / 2 - 0.7, offset[1] + size[1] / 2 - 0.7])});
				float u = ph + s.x;
				vec2 at = home + vec2(0.4 * sin(TAU * u) + 0.12 * sin(TAU * 2.0 * u + r.w * 6.0), 0.3 * sin(TAU * u + 1.6 + s.y * 2.0) - 0.08 * cos(TAU * 2.0 * u));
				float a;
				float lit = shafts(at, ph, a);
				// One rare glint each loop, a quarter of a second long.
				float glint = s.z < 0.4 ? 1.0 - smoothstep(0.0, 0.05, abs(fract(ph + s.w) - 0.5)) : 0.0;
				float b = lit * (0.7 + 0.3 * sin(TAU * 2.0 * u + s.y * 6.0)) + glint * lit;
				if (b < 0.3) continue;
#ifdef SOFT
				float d = length(P - at) / uSPP;
				add(uRamp[2], 0.22 * min(b, 1.0) * pow(max(1.0 - d / 2.5, 0.0), 2.0));
#else
				if (cellsFrom(at) == vec2(0.0)) put(b > 0.95 ? 2 : b > 0.55 ? 1 : 0);
#endif
			}
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "motes", glow: "glow", glsl })]);
}

// Gusts over the grass (a soft book): faint pale lines, each gently waved, that sweep from left to right
// and thin away, one after another. The origin is the ground under the frame's middle.
export function createWindStreaks(ctx, { period = 3, count = 6, reach = 5.2, height = 1.2, band = 1.6 } = {}) {
	const ramp = WIND;
	const glsl = /* glsl */ `
		void draw() {
			for (int i = 0; i < ${count}; i++) {
				vec4 r = hash41(float(i) * 5.77 + 3.0);
				float u = fract(uT / ${f(period)} + float(i) / ${f(count)} + 0.08 * r.x);
				if (u > 0.62) continue;
				float k = u / 0.62;
				float head = -${f(reach)} + 2.0 * ${f(reach)} * k;
				float len = mix(2.2, 3.6, r.z) * sin(PI * k);
				float along = (P.x - head + len) / max(len, 1e-3);
				if (along < 0.0 || along > 1.0) continue;
				float y = ${f(height)} + (r.w - 0.5) * ${f(band)} + 0.12 * sin(P.x * 1.4 + r.y * 6.0) + 0.06 * k;
				float line = 1.0 - smoothstep(0.04, 0.1, abs(P.y - y));
				float a = 0.5 * line * smoothstep(0.0, 0.35, along) * (1.0 - smoothstep(0.8, 1.0, along)) * sin(PI * k);
				add(uRamp[along > 0.7 ? 1 : 0], a);
			}
		}
	`;
	return assemble(ramp, [softPiece(ctx, { ramp, layer: "wind", glsl })]);
}

// A small flock far away, flapping across the sky from left to right. Each bird crosses the frame once a
// loop and comes back in at the left as it leaves at the right, a dot at either end, so the loop closes
// and some birds always show. The origin is the middle of their flight.
export function createBirds(ctx, { period = 6, span = 27, beats = 12 } = {}) {
	const ramp = BIRD;
	const glsl = /* glsl */ `
		// Wing poses, 5 x 3 art pixels round the body: 0 up (a "v"), 1 level, 2 down.
		const int POSE[9] = int[9](17, 14, 0, 0, 31, 0, 0, 14, 17);
		const vec2 FLOCK[4] = vec2[4](vec2(0.0, 0.0), vec2(-0.9, 0.42), vec2(-1.7, -0.22), vec2(-2.6, 0.3));
		int wingAt(int pose, vec2 c) {
			int row = 1 - int(c.y);
			int col = int(c.x) + 2;
			if (row < 0 || row > 2 || col < 0 || col > 4) return 0;
			return (POSE[pose * 3 + row] >> (4 - col)) & 1;
		}
		void draw() {
			float ph = uT / ${f(period)};
			for (int i = 0; i < 4; i++) {
				float fi = float(i);
				float x = -${f(span / 2)} + mod(${f(span)} * ph + FLOCK[i].x + 1.5, ${f(span)});
				float y = FLOCK[i].y + 0.14 * sin(TAU * 2.0 * ph + fi * 1.7);
				vec2 c = cellsFrom(vec2(x, y));
				// Near either end of its crossing a bird is only a dot in the haze.
				if (${f(span / 2)} - abs(x) < 0.6) {
					if (c == vec2(0.0)) put(1);
					continue;
				}
				float beat = fract(ph * ${f(beats)} + fi * 0.37);
				int step_ = int(floor(beat * 4.0));
				int pose = step_ == 0 ? 0 : step_ == 2 ? 2 : 1;
				if (wingAt(pose, c) == 1) put(c.y > 0.0 ? 1 : 0);
			}
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "birds", glsl })]);
}

// The battle's turn ring: a gold ring on the ground under whoever acts (the origin), pulsing, with a ring
// of light that runs out to it each loop. It lies flat on the ground as the battle camera sees it
// (ViewConfig.json battle pitch), and the soft card is its glow.
export function createTurnRing(ctx, { period = 1.2, radius = 1.5 } = {}) {
	const ramp = TURN;
	const sq = Math.sin(ctx.view.battle.pitch * RAD);
	const glsl = /* glsl */ `
		void draw() {
			float ph = fract(uT / ${f(period)});
			vec2 g = vec2(P.x, P.y / ${f(sq)});
			float r = length(g);
			float R = ${f(radius)} * (1.0 + 0.04 * sin(TAU * ph));
			// An art pixel on the screen, in ground studs across the ring at this point (along its normal).
			vec2 n = g / max(r, 1e-3);
			float px = uSPP / length(vec2(n.x, n.y * ${f(sq)}));
			float pulse = 0.5 + 0.5 * sin(TAU * ph);
#ifdef SOFT
			float d = abs(r - R) / ${f(radius * 0.22)};
			add(uRamp[2], (0.3 + 0.15 * pulse) * exp(-d * d) + 0.12 * (1.0 - smoothstep(0.0, R, r)) * (0.6 + 0.4 * pulse));
#else
			if (abs(r - R) < 0.85 * px) {
				// The near side of the ring is brighter, and its middle brightest as it pulses.
				put(P.y < 0.0 ? (abs(P.x) < 0.5 && pulse > 0.5 ? 4 : 2) : 1);
				return;
			}
			// The ping runs out from inside the ring and stops short of it.
			float run = mix(0.6, 0.9, ph) * R;
			if (ph < 0.8 && abs(r - run) < 0.5 * px && abs(r - R) > 2.0 * px) put(ph < 0.4 ? 3 : 2);
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "ring", glow: "glow", glsl })]);
}

// A field enemy's alert, a start of surprise: a white balloon with a red "!" pops up
// over its head (the origin is the top of its head), overshoots and settles with lines of surprise, holds
// with a little bob, and shrinks away.
export function createGoblinAlert(ctx) {
	const ramp = ALERT;
	const glsl = /* glsl */ `
		// How big the balloon is at time t, and how far it bobs up.
		float popAt(float t) {
			if (t < 0.06) return mix(0.3, 1.25, t / 0.06);
			if (t < 0.11) return mix(1.25, 0.9, (t - 0.06) / 0.05);
			if (t < 0.16) return mix(0.9, 1.0, (t - 0.11) / 0.05);
			if (t < 0.5) return 1.0;
			return mix(1.0, 0.55, clamp((t - 0.5) / 0.1, 0.0, 1.0));
		}
		// The balloon in its own studs, its tail's tip at (0, 0): <= 0 inside. part: 0 balloon, 1 "!".
		float balloon(vec2 q, out int part) {
			vec2 b = q - vec2(0.0, 0.72);
			vec2 e = abs(b) - vec2(0.34, 0.33);
			float box = length(max(e, 0.0)) + min(max(e.x, e.y), 0.0) - 0.18;
			float tail = sdTri(q, vec2(-0.16, 0.3), vec2(0.12, 0.3), vec2(0.0, 0.06));
			float shell = min(box, tail);
			part = 0;
			// The "!": a bar and a dot.
			float bar = sdBox(q - vec2(0.0, 0.88), vec2(0.1, 0.2));
			float dot_ = sdBox(q - vec2(0.0, 0.5), vec2(0.1, 0.08));
			if (min(bar, dot_) <= 0.0) part = 1;
			return shell;
		}
		void draw() {
#ifndef SOFT
			float s = popAt(uT);
			float bob = uT > 0.16 && uT < 0.5 ? 0.05 * sin((uT - 0.16) * 18.0) : 0.0;
			vec2 q = (P - vec2(0.0, bob)) / s;
			int part;
			float d = balloon(q, part);
			if (d > 0.0) {
				// Lines of surprise up left, up and up right of the balloon while it pops.
				if (uT > 0.04 && uT < 0.3) {
					float grow = clamp((uT - 0.04) / 0.08, 0.0, 1.0);
					for (int i = 0; i < 3; i++) {
						float a = radians(130.0 - 40.0 * float(i));
						vec2 dir = vec2(cos(a), sin(a));
						vec2 from = vec2(0.0, 0.72) + dir * 0.62;
						vec2 to = from + dir * 0.26 * grow;
						if (sdSeg(q, from, to) < 0.55 * uSPP / s) {
							put(5);
							return;
						}
					}
				}
				return;
			}
			int p2;
			float m = uSPP / s;
			if (balloon(q + vec2(m, 0.0), p2) > 0.0 || balloon(q - vec2(m, 0.0), p2) > 0.0 || balloon(q + vec2(0.0, m), p2) > 0.0 || balloon(q - vec2(0.0, m), p2) > 0.0) {
				put(0);
				return;
			}
			if (part == 1) {
				put(q.x > 0.03 ? 4 : 3);
				return;
			}
			// The balloon's lower right is in its own shade.
			put(q.x + (0.72 - q.y) > 0.42 ? 1 : 2);
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "alert", glsl })]);
}

// Green Hills' ambience: god rays, the creek's ripples and glints, a gust of leaves, and wind over the grass.

// God rays (a soft book), the sunbeams' shafts half as large again from a canopy 25.5 studs up, for a tall tree line:
// the same cluster (so the sunbeams' pool, played at scale 1.5, lies under their feet), at alpha `alpha` at most, each
// breathing a tenth, with soft dust specks one or two art pixels across that hang in the shafts and brighten and dim
// as much as the shaft they hang in is lit. The glow card is a faint wide haze round the shafts. Its six frames are a 1024 sheet's most at this size, so
// it changes slowly between them. The origin is the ground under the shafts' feet; place it behind the action.
export function createGodRays(ctx, { period = 4.8, alpha = 0.18, haze = 0.07 } = {}) {
	const ramp = BEAM;
	const shape = { scale: 1.5, canopy: 25.5, breath: 0.1, streak: 0.1, bands: 2 };
	const rays = /* glsl */ `
		${shaftGlsl(shape)}
		void draw() {
			float ph = uT / ${f(period)};
			float a;
			float l = shafts(P, ph, a);
			if (l > 0.0) add(mix(uRamp[0], uRamp[2], l * (1.0 - 0.6 * abs(a))), ${f(alpha)} * l);
			for (int i = 0; i < 28; i++) {
				vec4 r = hash41(float(i) * 2.93 + 7.0);
				vec4 s = hash41(float(i) * 5.71 + 3.0);
				int k = r.x < 0.5 ? 0 : r.x < 0.7 ? 1 : r.x < 0.88 ? 2 : 3;
				float y = mix(1.0, 22.0, r.y);
				vec2 sh = k == 0 ? ${v2([SHAFTS[0][0], SHAFTS[0][4]])} : k == 1 ? ${v2([SHAFTS[1][0], SHAFTS[1][4]])} : k == 2 ? ${v2([SHAFTS[2][0], SHAFTS[2][4]])} : ${v2([SHAFTS[3][0], SHAFTS[3][4]])};
				// They hang nearly still (the book's six frames are 0.8 s apart, so a drifting speck would hop) and breathe.
				vec2 at = vec2(sh.x * 1.5 - sh.y * y + (r.z - 0.5) * 2.0, y) + 0.05 * vec2(sin(TAU * ph + r.w * 6.0), sin(TAU * ph + s.x * 6.0));
				float d = length(P - at);
				if (d > 0.2) continue;
				float b;
				float lit = shafts(at, ph, b) * (0.7 + 0.3 * sin(TAU * ph + s.y * 6.0));
				add(uRamp[2], 0.14 * lit * pow(max(1.0 - d / mix(0.1, 0.2, s.z), 0.0), 2.0));
			}
		}
	`;
	const glow = /* glsl */ `
		${shaftGlsl({ ...shape, spread: 2.4, streak: 0 })}
		void draw() {
			float a;
			float l = shafts(P, uT / ${f(period)}, a);
			if (l > 0.0) add(uRamp[1], ${f(haze)} * l);
		}
	`;
	return assemble(ramp, [softPiece(ctx, { ramp, layer: "rays", glsl: rays }), softPiece(ctx, { ramp, layer: "glow", glsl: glow })]);
}

// Ripples where rocks break a creek's surface, a floor book (drawn straight down; the origin is its middle,
// on the water), on a loop of `period` seconds: from four fixed points (the rocks), two rings each, half a
// loop apart, and from three loose points, small rings run out to under a stud, fading from white to cyan
// and breaking into arcs as they go, some with a fainter ring inside; all drift a little with the flow
// toward +X. Their lines are two art pixels thick, so a ring's near and far sides still show under the
// field camera's low pitch.
export function createRippleRings(ctx, { period = 2.5, flow = 0.25 } = {}) {
	const ramp = RIPPLE;
	const rocks = [
		[-1.6, 0.9],
		[0.4, -1.2],
		[-0.3, 1.5],
		[1.0, 0.4],
	];
	const glsl = /* glsl */ `
		const vec2 ROCK[4] = vec2[4](${rocks.map(v2).join(", ")});
		void draw() {
			float ph = uT / ${f(period)};
			for (int i = 0; i < 11; i++) {
				float fi = float(i);
				vec4 h = hash41(fi * 3.73 + 2.9);
				vec2 home = i < 8 ? ROCK[i / 2] : vec2(mix(-1.9, 1.2, h.z), mix(-1.9, 1.9, h.w));
				float u = fract(ph + (i < 8 ? 0.5 * float(i % 2) + 0.13 * float(i / 2) : h.x));
				float life = mix(0.5, 0.7, h.y);
				if (u >= life) continue;
				float k = u / life;
				vec2 q = P - home - vec2(${f(flow)} * u * ${f(period)}, 0.0);
				float r = length(q);
				float R = mix(0.08, mix(0.6, 0.9, h.z), ease3(k));
				if (k > 0.6 && vnoiseX(vec2((atan(q.y, q.x) / TAU + 0.5) * 8.0, fi * 3.1), 8.0) < (k - 0.6) / 0.4) continue;
				if (abs(r - R) < uSPP) {
					put(k < 0.25 ? 3 : k < 0.5 ? 2 : k < 0.8 ? 1 : 0);
					return;
				}
				if (h.y > 0.45 && k > 0.2 && abs(r - 0.62 * R) < 0.55 * uSPP) {
					put(k < 0.55 ? 1 : 0);
					return;
				}
			}
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "ripples", glsl })]);
}

// The creek's glints: a cool reflection, gold and pale gold, its cream capped under the bloom (no pure white).
const CREEK_GLINT = [
	[150, 206, 220],
	[240, 214, 140],
	[248, 236, 196],
	[246, 240, 212],
];
// Sun glints dancing on a creek's flowing water, a floor book (drawn straight down; the origin is its
// middle, on the water), on a loop of `period` seconds: small bright stars and short streaks that drift with
// the flow toward +X (the frame's long side), each flaring and fading as it goes. A star stands taller than
// it is wide and a streak is two art pixels thick, so both still show under the field camera's low pitch;
// streaks lie along the flow. Only a rare glint flares into a star; the rest are streaks (the sparkly spot alone
// twinkles as a star).
export function createCreekSparkle(ctx, options = {}) {
	// effects/index.js names no sparkle spot yet, so its books reach it through this effect (books.js `spot`).
	if (options.spot) return createSparkleSpot(ctx, options);
	const { period = 2.0, count = 30, flow = 1.2 } = options;
	const ramp = CREEK_GLINT;
	const glsl = /* glsl */ `
		void draw() {
			float ph = uT / ${f(period)};
			for (int i = 0; i < ${count}; i++) {
				float fi = float(i);
				vec4 r = hash41(fi * 2.91 + 4.0);
				vec4 s = hash41(fi * 5.37 + 1.0);
				float cycles = s.x < 0.5 ? 1.0 : 2.0;
				float u = fract(ph * cycles + r.x);
				float life = mix(0.45, 0.8, r.y);
				if (u >= life) continue;
				float k = u / life;
				vec2 at = vec2(mix(-3.4, 1.4, r.z) + ${f(flow)} * u * ${f(period)} / cycles, mix(-1.5, 1.5, r.w));
				float b = sin(PI * k) * (0.6 + 0.4 * sin(TAU * 3.0 * k + s.y * 6.0));
				vec2 c = cellsFrom(at);
				vec2 a = abs(c);
				if (s.z < 0.08) {
					if (b > 0.75) {
						if ((a.y == 0.0 && a.x <= 2.0) || (a.x == 0.0 && a.y <= 4.0)) {
							put(a.x + a.y == 0.0 ? 3 : a.x <= 1.0 && a.y <= 1.0 ? 2 : 1);
							return;
						}
					} else if (b > 0.4) {
						if ((a.y == 0.0 && a.x <= 1.0) || (a.x == 0.0 && a.y <= 2.0)) {
							put(a.x + a.y == 0.0 ? 2 : 1);
							return;
						}
					} else if (b > 0.15 && a.x == 0.0 && a.y <= 1.0) {
						put(1);
						return;
					}
				} else {
					float len = floor(mix(2.0, 5.0, s.w) * b + 0.5);
					if (c.y >= 0.0 && c.y <= 1.0 && a.x <= len) {
						put(a.x == 0.0 ? 3 : a.x <= 1.0 ? 2 : 0);
						return;
					}
				}
			}
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "sparkle", glsl })]);
}

// A gust of leaves and petals on the wind toward +X, one shot; the origin is the ground under its middle.
// The gust's front runs in from the left edge at 22 studs a second and picks up 52 pieces (green leaves,
// gold leaves and a few pink petals) as it reaches them, nearly half at the left edge and the rest along the way;
// each then races to the right, slower than the front, while it tumbles, flips and rises, and shrinks away
// over the last third of the way, gone at the right edge.
export function createLeafGust(ctx) {
	const ramp = GUST;
	const glsl = /* glsl */ `
		// Piece i now: its middle (on whole art pixels, xy), turn (z) and how wide it shows as it tumbles
		// (w); scale is 0 while it is not there. kind: 0 a green leaf, 1 a gold leaf, 2 a pink petal.
		vec4 pieceAt(int i, out float scale, out int kind) {
			float fi = float(i);
			vec4 r = hash41(fi * 3.17 + 5.0);
			vec4 s = hash41(fi * 7.41 + 2.0);
			kind = s.w < 0.18 ? 2 : s.w < 0.46 ? 1 : 0;
			// Where the gust picks it up, and when its front gets there (it enters 0.06 s before the book starts).
			float x0 = r.x < 0.45 ? mix(-11.3, -9.0, r.x / 0.45) : mix(-9.0, 5.0, (r.x - 0.45) / 0.55);
			float t = uT + 0.06 - (x0 + 11.3) / 22.0 - 0.05 * s.z;
			float x = x0 + mix(10.0, 20.0, r.y) * max(t, 0.0) * max(t, 0.0) / (max(t, 0.0) + 0.08);
			scale = t < 0.0 ? 0.0 : smoothstep(0.0, 0.06, t) * smoothstep(-11.3, -10.4, x) * (1.0 - smoothstep(6.5, 11.0, x));
			float y = mix(0.6, 2.4, r.z) + mix(1.0, 3.4, r.w) * (1.0 - exp(-1.6 * max(t, 0.0))) + 0.32 * sin(TAU * mix(1.0, 2.5, s.x) * t + s.y * 6.0);
			float turn = s.z * 6.0 + mix(6.0, 14.0, s.x) * t * (s.y < 0.5 ? 1.0 : -1.0);
			float open = 0.3 + 0.7 * abs(cos(mix(5.0, 11.0, s.y) * t + r.w * 4.0));
			return vec4(gCorner + (floor((vec2(x, y) - gCorner) / uSPP) + 0.5) * uSPP, turn, open);
		}
		// The piece that holds p (-1 for none) and its kind; side > 0 on its lit half. A leaf is a pointed
		// lens 0.6 studs long with a stem, a petal a small oval.
		int pieceHolding(vec2 p, out float side, out int kind) {
			int hit = -1;
			side = 0.0;
			kind = 0;
			for (int i = 0; i < 52; i++) {
				float scale;
				int k;
				vec4 l = pieceAt(i, scale, k);
				if (scale < 0.05) continue;
				vec2 q = rot(-l.z) * (p - l.xy) / scale;
				q.y /= l.w;
				float u = q.x / 0.3;
				bool on = k == 2
					? length(q / vec2(0.16, 0.1)) <= 1.0
					: (abs(q.x) <= 0.3 && abs(q.y) <= 0.13 * (1.0 - u * u)) || (q.x < -0.29 && q.x > -0.4 && abs(q.y) < 0.035 / l.w);
				if (on) {
					hit = i;
					side = q.y + 0.03;
					kind = k;
				}
			}
			return hit;
		}
		void draw() {
#ifndef SOFT
			float side;
			int kind;
			if (pieceHolding(P, side, kind) >= 0) {
				put(kind == 2 ? (side > 0.0 ? 6 : 5) : kind == 1 ? (side > 0.0 ? 4 : 3) : (side > 0.0 ? 2 : 1));
				return;
			}
			// Each piece's outline lies outside it, so a thin blade keeps its colours.
			for (int k = 0; k < 4; k++) {
				vec2 d = k == 0 ? vec2(uSPP, 0.0) : k == 1 ? vec2(-uSPP, 0.0) : k == 2 ? vec2(0.0, uSPP) : vec2(0.0, -uSPP);
				if (pieceHolding(P + d, side, kind) >= 0) {
					put(0);
					return;
				}
			}
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "gust", glsl })]);
}

// A wave of wind over tall grass (a soft book), as the field camera sees the grass, on a loop of `period`
// seconds: two bands of lighter blades, one after the other, travel left to right across the frame `size`
// studs; in each, the blades bend over toward +X and catch the light, most at the band's front. Its light
// peaks at alpha `peak`. The origin is the ground under the frame's middle.
export function createGrassRipple(ctx, { period = 2.5, size = [30, 6], peak = 0.35 } = {}) {
	const ramp = GRASS;
	const [w, h] = size;
	const glsl = /* glsl */ `
		// The wave at x (studs from the frame's middle), 0 to 1: each band rises fast at its front and
		// falls away slowly behind it.
		float wave(float x, float ph) {
			float l = 0.0;
			for (int k = 0; k < 2; k++) {
				float d = x - (${f(-w / 2 - 4)} + ${f(w + 8)} * fract(ph + 0.5 * float(k)));
				l += (k == 0 ? 1.0 : 0.7) * exp(-d * d / (d > 0.0 ? 0.8 : 14.0));
			}
			return min(l, 1.0);
		}
		void draw() {
			float ph = uT / ${f(period)};
			// The front leans a little: its far side, higher on the screen, runs ahead.
			float bend = wave(P.x - 0.25 * (P.y - ${f(h / 2)}), ph);
			if (bend < 0.01) return;
			// Blades in rows: each stands from the bottom of its cell and leans toward +X as the wave passes.
			float blades = 0.0;
			vec2 cell = vec2(0.24, 0.34);
			vec2 c0 = floor(P / cell);
			for (int j = 0; j <= 1; j++) {
				for (int i = -1; i <= 1; i++) {
					vec2 c = c0 - vec2(float(i), float(j));
					vec4 r = hash41(c.x * 13.1 + c.y * 71.7 + 3.0);
					vec2 base = (c + vec2(r.x, 0.0)) * cell;
					float lean = mix(0.1, 0.25, r.z) + 0.95 * bend;
					float d = sdSeg(P, base, base + mix(0.28, 0.5, r.y) * vec2(sin(lean), cos(lean)));
					blades = max(blades, 1.0 - smoothstep(0.025, 0.07, d));
				}
			}
			float edge = smoothstep(0.0, 2.0, ${f(w / 2)} - abs(P.x)) * smoothstep(0.3, 1.3, P.y) * (1.0 - smoothstep(${f(h - 1.3)}, ${f(h - 0.3)}, P.y));
			add(mix(uRamp[1], uRamp[2], blades), ${f(peak)} * bend * (0.55 + 0.45 * blades) * edge);
		}
	`;
	return assemble(ramp, [softPiece(ctx, { ramp, layer: "wave", glsl })]);
}

// The sparkly spot where something lies to pick up (KitPieces.sparkle, Kind "sparkle"): a
// loop of `period` seconds in which three thin four-point twinkles flare one after another round a point `height`
// studs over the ground (the origin), each growing for 0.08 s, holding 0.06 s and fading for 0.25 s, then a
// one-pixel mote rises 0.6 studs from the cluster and fades, and the spot rests dark for the rest of the loop. Cream
// and gold with no dark rim, so it reads as treasure and not as the battle's wind-up glint (WARN's red rim); only
// the middle pixel of the biggest twinkle at its peak takes the cream. Layer "twinkle" is the pixel art, "glow" its
// faint halo (on the same clock), "pool" a faint gold pool on the ground under it for a floor book, and "near" all of
// it pre-blurred for a spot on the blurred near bank.
const SPOT = [
	[190, 140, 56],
	[228, 182, 84],
	[246, 222, 150],
	[250, 238, 196],
];
function createSparkleSpot(ctx, { period = 2.4, height = 0.5 } = {}) {
	const ramp = SPOT;
	// Each twinkle: its place from the spot's middle (studs), its start (s), its reach at its peak (art pixels).
	// Places lie on whole art pixels from the middle, which lies on an art pixel's middle (the book's frame edges
	// fall on whole tenths of a stud), so each twinkle's arms are one pixel wide and even.
	const twinkles = [
		[[0.0, 0.0], 0.0, 4],
		[[-0.3, -0.2], 0.17, 2],
		[[0.3, 0.2], 0.33, 3],
	];
	const [grow, hold, fade] = [0.08, 0.06, 0.25];
	const life = grow + hold + fade;
	const twinkleGlsl = /* glsl */ `
		const vec2 MID = vec2(0.05, ${f(height + 0.05)});
		// A twinkle's strength at age k: 0 before and after, rising over its grow, 1 while it holds, falling.
		float strength(float k) {
			if (k < 0.0 || k >= ${f(life)}) return 0.0;
			if (k < ${f(grow)}) return 0.35 + 0.65 * k / ${f(grow)};
			if (k < ${f(grow + hold)}) return 1.0;
			float e = (k - ${f(grow + hold)}) / ${f(fade)};
			return 1.0 - e * (0.4 + 0.6 * e) ;
		}
		// The ramp colour of a twinkle's pixel c (whole art pixels from its middle), -1 for none.
		int twinkle(vec2 c, float s, float reach, bool big) {
			if (s <= 0.0) return -1;
			float r = floor(reach * s + 0.5);
			vec2 a = abs(c);
			float d = a.x + a.y;
			bool arm = (a.x == 0.0 && a.y <= r) || (a.y == 0.0 && a.x <= r);
			// At its peak the middle is a small diamond: the four diagonal neighbours light dimly.
			bool core = r >= 3.0 && a.x == 1.0 && a.y == 1.0;
			if (!arm && !core) return -1;
			if (d == 0.0) return big && s > 0.9 ? 3 : s > 0.45 ? 2 : 1;
			if (core) return 0;
			float level = s * (1.0 - d / (r + 1.0));
			return level > 0.4 ? 2 : level > 0.2 ? 1 : 0;
		}
	`;
	const pixel = /* glsl */ `
		${twinkleGlsl}
		void draw() {
#ifndef SOFT
			float t = mod(uT, ${f(period)});
			int best = -1;
			${twinkles
				.map(
					([at, start, reach], i) => `{
				int k = twinkle(cellsFrom(MID + ${v2(at)}), strength(t - ${f(start)}), ${f(reach)}, ${i === 0 ? "true" : "false"});
				best = max(best, k);
			}`,
				)
				.join("\n\t\t\t")}
			// The mote: it leaves the cluster as the last twinkle peaks, rises 0.6 studs with a little sway, and fades.
			float m = (t - 0.42) / 0.95;
			if (m >= 0.0 && m < 1.0) {
				vec2 at = MID + vec2(0.06 + 0.07 * sin(m * 7.0), 0.12 + 0.6 * (1.0 - (1.0 - m) * (1.0 - m)));
				if (cellsFrom(at) == vec2(0.0)) best = max(best, m < 0.35 ? 2 : m < 0.75 ? 1 : 0);
			}
			// At rest one deep gold pixel stays at the middle, so the spot can still be found.
			if (best < 0 && cellsFrom(MID) == vec2(0.0)) best = 0;
			if (best >= 0) put(best);
#else
			float t = mod(uT, ${f(period)});
			${twinkles
				.map(
					([at, start, reach]) => `{
				float s = strength(t - ${f(start)});
				float d = length(P - MID - ${v2(at)}) / uSPP;
				if (s > 0.0) add(uRamp[2], 0.3 * s * s * pow(max(1.0 - d / ${f(reach + 3)}, 0.0), 2.0));
			}`,
				)
				.join("\n\t\t\t")}
			add(uRamp[1], 0.07 * pow(max(1.0 - length(P - MID) / 0.22, 0.0), 2.0));
#endif
		}
	`;
	// The pool on the ground (a floor book: P lies on the ground), a round gold light a stud across that breathes
	// once a loop; it stays while the twinkles rest, so the spot can be found.
	const pool = /* glsl */ `
		void draw() {
#ifdef SOFT
			float breath = 0.85 + 0.15 * cos(TAU * uT / ${f(period)});
			float r = length(P) / 0.5;
			add(uRamp[2], 0.2 * breath * pow(max(1.0 - r * r, 0.0), 1.5));
#endif
		}
	`;
	// The same twinkles and mote drawn soft, blurred about as the depth of field blurs the near bank (sigma about 1.5
	// art pixels at its cap), for a spot in front of the focus, where a billboard takes no blur.
	const near = /* glsl */ `
		${twinkleGlsl}
		void draw() {
#ifdef SOFT
			float t = mod(uT, ${f(period)});
			${twinkles
				.map(
					([at, start, reach]) => `{
				float s = strength(t - ${f(start)});
				vec2 q = abs(P - MID - ${v2(at)});
				float R = uSPP * (${f(reach)} * s + 0.5);
				float arm = max(exp(-q.x * q.x / 0.0225) * (1.0 - smoothstep(0.0, R, q.y)), exp(-q.y * q.y / 0.0225) * (1.0 - smoothstep(0.0, R, q.x)));
				float core = exp(-dot(q, q) / 0.02);
				if (s > 0.0) add(mix(uRamp[2], uRamp[3], core), 0.85 * s * max(arm, core));
			}`,
				)
				.join("\n\t\t\t")}
			float m = (t - 0.42) / 0.95;
			if (m >= 0.0 && m < 1.0) {
				vec2 at = MID + vec2(0.06 + 0.07 * sin(m * 7.0), 0.12 + 0.6 * (1.0 - (1.0 - m) * (1.0 - m)));
				add(uRamp[2], 0.7 * (1.0 - m) * exp(-dot(P - at, P - at) / 0.02));
			}
			add(uRamp[1], 0.3 * exp(-dot(P - MID, P - MID) / 0.015));
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "twinkle", glow: "glow", glsl: pixel }),
		softPiece(ctx, { ramp, layer: "pool", glsl: pool }),
		softPiece(ctx, { ramp, layer: "near", glsl: near }),
	]);
}
