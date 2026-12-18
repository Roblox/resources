import { assemble, f, piece, softPiece, v2 } from "../flat.js";
import { WHITE } from "../ramps.js";
import { rng } from "../rng.js";

const TAU = Math.PI * 2;

// The battle's opening: the screen shatters like glass. It is a screen book (books.js `screen`): its
// frame is the whole view, `size` studs wide and 16:9, and its origin is the view's middle.
//
// A small glint at the middle sends cracks racing out over the field, which shows through the clear glass
// between them; just before `cover` seconds the panes go dark from the middle out until the view is covered
// (the game can swap the field for the battle behind it then). Each pane is a facet of the broken sheet, tilted
// its own way: its own tone of navy, blue or steel, and the sheen that crosses the sheet shifted on it. Then the
// shards break away, the middle ones first, and fall out of the view fast, tumbling: a shard turned edge-on is a
// pale sliver, its face brightens as it turns to the light, and its edge glints white.

// The glass: deepest navy, navy, blue, steel, pale, a white glint, and the cracks' cold light.
const GLASS_SCREEN = [
	[10, 12, 30],
	[26, 32, 72],
	[48, 64, 128],
	[92, 122, 196],
	[176, 204, 248],
	[244, 248, 255],
	[136, 176, 240],
];

// The panes: Voronoi cells round seeds in rings about the middle, stretched to the view, clipped to it;
// `k` scales the rings to the view (1 for a view 25.6 studs wide).
function panes(half, seed, k = 1) {
	const r = rng(seed);
	const seeds = [];
	for (const [radius, count] of [[0.9, 5], [2.4, 8], [4.0, 10], [6.0, 12], [8.4, 13], [11.4, 15]]) {
		const turn = r() * TAU;
		for (let j = 0; j < count; j++) {
			const a = turn + ((j + r.range(-0.3, 0.3)) / count) * TAU;
			const reach = radius * k * r.range(0.82, 1.15);
			const p = [Math.cos(a) * reach * 1.25, Math.sin(a) * reach * 0.72];
			if (Math.abs(p[0]) < half[0] + 0.8 && Math.abs(p[1]) < half[1] + 0.8) seeds.push(p);
		}
	}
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
	const cells = seeds.map((s, i) => {
		let poly = [
			[-half[0], -half[1]],
			[half[0], -half[1]],
			[half[0], half[1]],
			[-half[0], half[1]],
		];
		seeds.forEach((t, j) => {
			if (j === i || poly.length === 0) return;
			const a = t[0] - s[0];
			const b = t[1] - s[1];
			poly = clip(poly, a, b, a * (s[0] + t[0]) * 0.5 + b * (s[1] + t[1]) * 0.5);
		});
		let area = 0;
		let cx = 0;
		let cy = 0;
		poly.forEach((p, k) => {
			const q = poly[(k + 1) % poly.length];
			const w = p[0] * q[1] - q[0] * p[1];
			area += w;
			cx += (p[0] + q[0]) * w;
			cy += (p[1] + q[1]) * w;
		});
		const middle = area > 1e-6 ? [cx / (3 * area), cy / (3 * area)] : s;
		const reach = Math.max(0, ...poly.map((p) => Math.hypot(p[0] - middle[0], p[1] - middle[1])));
		return { seed: s, middle, reach, area: area / 2 };
	});
	return cells;
}

export function createBattleIntro(ctx, { size = [33.6, 18.9], cover = 0.18, seed = 4, gravity = 640 } = {}) {
	const ramp = GLASS_SCREEN;
	const half = [size[0] / 2, size[1] / 2];
	const scale = size[0] / 25.6;
	const cells = panes(half, seed, scale);
	if (cells.some((c) => c.area <= 0)) throw new Error("battle_intro: a pane holds no area");
	const far = Math.max(...cells.map((c) => Math.hypot(...c.middle)));
	const r = rng(seed + 11);
	// Each shard: when it breaks away (the middle first), its velocity, spin, tumble and the turn it starts at.
	const moves = cells.map((c) => {
		const d = Math.hypot(...c.middle) / far;
		const out = d > 0.01 ? [c.middle[0] / (d * far), c.middle[1] / (d * far)] : [0, 1];
		const speed = r.range(2, 5) * scale * (0.5 + 0.8 * d);
		return {
			start: cover + 0.03 + 0.06 * d + r.range(0, 0.012),
			velocity: [out[0] * speed, out[1] * speed * 0.5 - r.range(5, 11) * scale],
			spin: r.range(-6, 6),
			tumble: r.range(9, 17) * (r() < 0.5 ? -1 : 1),
		};
	});
	const n = cells.length;
	const list = (values) => values.join(", ");
	const glsl = /* glsl */ `
		const int N = ${n};
		const vec2 SEED[N] = vec2[N](${list(cells.map((c) => v2(c.seed)))});
		const vec2 MID[N] = vec2[N](${list(cells.map((c) => v2(c.middle)))});
		const float REACH[N] = float[N](${list(cells.map((c) => f(c.reach)))});
		const vec4 MOVE[N] = vec4[N](${list(moves.map((m) => `vec4(${f(m.start)}, ${f(m.velocity[0])}, ${f(m.velocity[1])}, ${f(m.spin)})`))});
		const float TUMBLE[N] = float[N](${list(moves.map((m) => f(m.tumble)))});
		const vec2 HALF = ${v2(half)};
		const float FAR = ${f(far + 1.0)};

		// How far q (on the unbroken glass) lies inside pane i from the cracks round it; < 0 outside it.
		float inside(int i, vec2 q) {
			if (abs(q.x) > HALF.x || abs(q.y) > HALF.y) return -1.0;
			float e = 1e3;
			vec2 si = SEED[i];
			for (int j = 0; j < N; j++) {
				if (j == i) continue;
				vec2 d = SEED[j] - si;
				float s = dot((si + SEED[j]) * 0.5 - q, d) / length(d);
				if (s < 0.0) return -1.0;
				e = min(e, s);
			}
			return e;
		}
		// Shard i now: its middle (xy), turn (z) and size (w: it falls away from the camera); flip: the cosine
		// of its tumble, phase: the tumble's angle.
		vec4 motion(int i, out float flip, out float phase) {
			vec4 m = MOVE[i];
			float k = uT - m.x;
			flip = 1.0;
			phase = 0.0;
			if (k <= 0.0) return vec4(MID[i], 0.0, 1.0);
			phase = TUMBLE[i] * k;
			flip = cos(phase);
			return vec4(MID[i] + m.yz * k + vec2(0.0, -0.5 * ${f(gravity * scale)}) * k * k, m.w * k, 1.0 - 0.35 * smoothstep(0.0, 0.3, k));
		}
		void draw() {
#ifndef SOFT
			// The glint at the middle as it is struck.
			{
				float g = 1.0 - uT / 0.06;
				if (g > 0.0) {
					vec2 c = abs(cellsFrom(vec2(0.0)));
					float h = floor(10.0 * g + 0.5);
					float v = floor(6.0 * g + 0.5);
					if ((c.y == 0.0 && c.x <= h) || (c.x == 0.0 && c.y <= v) || c.x + c.y <= 1.0) {
						put(c.x + c.y <= 1.0 ? 5 : 4);
						return;
					}
				}
			}
			int best = -1;
			float edge = 0.0;
			float flip = 1.0;
			float phase = 0.0;
			vec2 home = vec2(0.0);
			vec2 edgeAt = vec2(0.0);
			for (int i = 0; i < N; i++) {
				float fl;
				float ph;
				vec4 mo = motion(i, fl, ph);
				if (mo.w <= 0.02) continue;
				vec2 q = rot(-mo.z) * (P - mo.xy) / mo.w;
				q.x /= max(abs(fl), 0.15);
				if (length(q) > REACH[i] + 0.05) continue;
				q += MID[i];
				float e = inside(i, q);
				if (e < 0.0) continue;
				best = i;
				edge = e * mo.w * max(abs(fl), 0.15);
				flip = fl;
				phase = ph;
				home = q;
				edgeAt = mo.xy;
			}
			if (best < 0) return;
			float k = uT - MOVE[best].x;
			// Cracks race out from the middle over the clear glass; the panes go dark just before the cover.
			float crack = FAR * ease3(uT / ${f(cover * 0.55)});
			float fill = FAR * smoothstep(${f(cover * 0.62)}, ${f(cover)}, uT);
			bool filled = k > 0.0 || length(MID[best]) < fill;
			if (!filled) {
				float rr = length(P);
				if (edge < 0.6 * uSPP && rr < crack) put(rr > crack - 1.0 * ${f(scale)} ? 5 : 4);
				return;
			}
			// Each pane is a facet of the broken sheet, tilted its own way: its own tone, and the sheen that
			// crosses the sheet shifted on it, so the cover reads as shattered glass and not a flat panel.
			float tone = hash11(float(best) * 3.71 + 1.3);
			int face = tone < 0.45 ? 1 : tone < 0.86 ? 2 : 3;
			float u = dot(home, normalize(vec2(1.0, 0.55))) / ${f(scale)} + (tone - 0.5) * 2.4;
			if (abs(u - 2.5) < 0.32 || abs(u + 7.0) < 0.22) face = min(face + 2, 4);
			else if (abs(u - 2.5) < 1.3) face = min(face + 1, 3);
			if (k <= 0.0) {
				// The covering glass: its cracks light up as it gives.
				if (edge < 1.1 * uSPP) {
					put(uT > ${f(cover - 0.02)} ? 6 : 3);
					return;
				}
				put(face);
				return;
			}
			float c = abs(flip);
			// Edge-on, a pale sliver.
			if (c < 0.28) { put(4); return; }
			if (edge < 1.1 * uSPP) {
				// The edge toward the light (up and to the left) glints as the shard turns to it.
				bool lit = dot(normalize(P - edgeAt + 1e-4), normalize(vec2(-0.6, 0.8))) > 0.2;
				put(lit && sin(phase) > 0.4 ? 5 : 3);
				return;
			}
			// The face: its facet's tone toward the camera, a step brighter as it turns to the light, a step darker
			// turned away.
			if (flip > 0.0) put(min(face + (c < 0.7 ? 1 : 0), 4));
			else put(max(face - 1, 0));
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "glass", glsl, order: 1 })]);
}

// Focus lines (concentration lines), a square screen book `size` studs across that the game centres on a hit and
// scales past the screen's edges, one shot over `life` seconds. `count` white lines, tapered from 1.5 to 3.5 art
// pixels where they leave the frame to a point at their inner ends, run in toward the middle and stop short of it,
// so that the middle `clear` of the frame's width stays clear; over the first frames their inner ends close in by
// `close`, and frame by frame they thin and fade (alpha 1, 0.8, 0.5, 0.2), some dropping out. Pure white, for the
// game to tint. A soft book (books.js): the game scales it to one and a half times the screen's diagonal, about 9
// screen pixels an art pixel at the 360 that the bake can draw, too coarse for crisp pixel lines, so each line has
// a soft edge an art pixel wide (filtered, it draws smooth, not in steps) and fades toward its inner end.
export function createFocusLines(ctx, { kind = "focus", size = 36, count = 46, clear = 0.36, close = 0.15, life = 0.18, ...rest } = {}) {
	if (kind === "edge") return createEdgeFlash(ctx, { life, ...rest });
	const ramp = WHITE;
	const half = size / 2;
	const glsl = /* glsl */ `
		void draw() {
			float k = uT / ${f(life)};
			float r = length(P);
			float a = atan(P.y, P.x);
			float slot = a / TAU * ${f(count)};
			// Closing in, then thinning and fading as they go.
			float shut = ${f(close)} * ease3(min(k / 0.67, 1.0));
			float last = smoothstep(0.5, 1.0, k);
			float fade = 1.0 - 0.8 * k;
			float best = 0.0;
			for (int j = -1; j <= 1; j++) {
				float i = mod(floor(slot) + float(j), ${f(count)});
				vec4 h = hash41(i * 7.13 + 3.0);
				if (last > 0.0 && h.w < 0.4 * last) continue;
				float da = mod(a - (i + 0.8 * h.x) / ${f(count)} * TAU + PI, TAU) - PI;
				float inner = ${f(clear * half)} * mix(1.0, 1.7, h.y * h.y) * (1.0 - shut) * (1.0 + 0.2 * last);
				if (r < inner) continue;
				float base = mix(1.5, 3.5, h.z) * (1.0 - 0.45 * last);
				float u = clamp((r - inner) / (${f(half)} - inner), 0.0, 1.0);
				float hw = 0.5 * uSPP * base * pow(u, 0.7);
				float d = abs(sin(da)) * r;
				float cover = clamp((hw + 0.5 * uSPP - d) / uSPP, 0.0, 1.0);
				best = max(best, cover * smoothstep(0.0, 0.35, u));
			}
			if (best > 0.0) add(vec3(1.0), best * fade);
		}
	`;
	// A soft card: every rendered pixel takes its own coverage, so the packer's average keeps the smooth edge.
	return assemble(ramp, [softPiece(ctx, { ramp, layer: "lines", glsl, order: 1 })]);
}

// An impact frame's star, a square screen book `size` studs across for black and white impact frames (the
// game shows it white on black, then black on white); frame k is drawn at k times `step` seconds (the bake's
// step: books.js spans 0.09 s with three frames, so the game shows each for 0.03 s and all three land inside the
// impact frame's 0.085 s). A jagged burst of `spikes` spikes round a jagged middle, white on
// clear, stretched along the blow (the screen's left and right: every impact frame is a party member's blow)
// and cut through by three slash gaps across it: frame 0 is the burst, frame 1 its spikes longer and thinner
// round a middle that breaks open, frame 2 the spikes broken into shards with the middle gone.
export function createImpactStar(ctx, { size = 32, spikes = 18, step = 0.05 } = {}) {
	const ramp = WHITE;
	const half = size / 2;
	const glsl = /* glsl */ `
		bool star(vec2 p, float k) {
			float r = length(p);
			float a = atan(p.y, p.x);
			float edge = ${f(half * 0.22)} * (0.75 + 0.5 * vnoiseX(vec2((a / TAU + 0.5) * 16.0, 7.0 + k), 16.0));
			if (r < edge * (1.0 - 0.25 * k) && (k < 0.5 || r > edge * 0.55 * k)) return true;
			for (int i = 0; i < ${spikes}; i++) {
				float fi = float(i);
				vec4 h = hash41(fi * 4.27 + 1.9);
				vec2 dir = vec2(cos((fi + 0.6 * (h.x - 0.5)) / ${f(spikes)} * TAU), sin((fi + 0.6 * (h.x - 0.5)) / ${f(spikes)} * TAU));
				float along = dot(p, dir);
				float r0 = ${f(half * 0.12)};
				float len = ${f(half)} * mix(0.42, 0.92, h.y) * (1.0 + 0.12 * k) * mix(0.62, 1.0, abs(dir.x));
				if (along < r0 || along > len) continue;
				float u = (along - r0) / (len - r0);
				// Its edges step in and out, so it reads as a cut shard and not a smooth ray.
				float hw = ${f(half * 0.22)} * mix(0.35, 0.8, h.z) * (1.0 - 0.3 * k) * (1.0 - u) * (0.75 + 0.5 * hash21(vec2(fi, floor(along * 1.6))));
				// From frame 1 a spike breaks across into shards; the gaps widen in frame 2.
				if (k > 0.5 && fract(u * (2.0 + k) + h.w) < 0.12 * k) continue;
				if (abs(p.x * dir.y - p.y * dir.x) < hw) return true;
			}
			return false;
		}
		void draw() {
			float k = floor(uT / ${f(step)} + 0.5);
			// Three slash gaps across it, down to the left, widening frame by frame.
			vec2 n = normalize(vec2(0.5, 0.87));
			float s = dot(P, n);
			for (int i = 0; i < 3; i++) {
				float c = (float(i) - 1.0) * ${f(half * 0.3)} + ${f(half * 0.05)};
				if (abs(s - c) < (0.9 + 0.8 * k) * uSPP && length(P) > ${f(half * 0.08)}) return;
			}
			if (star(P, k)) put(0);
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "star", glsl, order: 1 })]);
}

// A judgement's flash at the screen's edges (focusLines with `kind` "edge"; effects/index.js names no other screen
// effect), a 16:9 screen book `size` studs wide over the whole view, at its middle, one shot over `life` seconds:
// light floods in from the four edges as a band a sixth of the view deep, with `count` streaks reaching further in
// toward the middle (the corners deepest), then the band pulls back to the edges as it fades and the streaks shrink
// back into it; the middle of the view stays clear throughout, so the fighters and the words stay readable. It is a
// glow, not a frame: alpha 0.5 at most, at the very edge on its first frame, the band falling off softly inward and
// the streaks fainter still (a white border at alpha 1 washed the screen). Pure white, a soft book, for the game to
// tint (a parry cyan) and stretch over the view.
function createEdgeFlash(ctx, { size = [19.2, 10.8], count = 30, life = 0.2 } = {}) {
	const ramp = WHITE;
	const half = [size[0] / 2, size[1] / 2];
	const glsl = /* glsl */ `
		void draw() {
			float k = uT / ${f(life)};
			if (k >= 1.0) return;
			vec2 n = P / ${v2(half)};
			// How far in from the edges, 0 at an edge and 1 at the middle, on a rounded rectangle, by the view's height.
			vec2 a = abs(n);
			float e = 1.0 - pow(pow(a.x, 6.0) + pow(a.y, 6.0), 1.0 / 6.0);
			float depth = max(e, 0.0) * ${f(half[1])} / ${f(size[1])};
			float fade = pow(1.0 - k, 1.4);
			float band = mix(0.15, 0.05, ease3(k));
			float light = pow(max(1.0 - depth / band, 0.0), 2.2);
			// Streaks reaching in from the edges, thin and tapered, retreating as it fades.
			float ang = atan(n.y, n.x);
			float slot = ang / TAU * ${f(count)};
			float streak = 0.0;
			for (int j = -1; j <= 1; j++) {
				float i = mod(floor(slot) + float(j), ${f(count)});
				vec4 h = hash41(i * 3.71 + 1.3);
				float da = mod(ang - (i + 0.5 + 0.7 * (h.x - 0.5)) / ${f(count)} * TAU + PI, TAU) - PI;
				float reach = mix(0.18, 0.3, h.y) * mix(1.0, 0.35, ease3(k));
				if (depth > reach) continue;
				float u = depth / reach;
				float w = mix(0.006, 0.016, h.z) * (1.0 - u) * length(n) * ${f(size[0])};
				float d = abs(sin(da)) * length(P);
				streak = max(streak, clamp((w - d) / (0.012 * ${f(size[0])}) + 0.5, 0.0, 1.0) * (1.0 - u * u) * mix(0.55, 1.0, h.w));
			}
			float alpha = min(max(0.5 * light, 0.32 * streak) * fade, 0.5);
			if (alpha > 0.0) add(vec3(1.0), alpha);
		}
	`;
	return assemble(ramp, [softPiece(ctx, { ramp, layer: "edge", glsl, order: 1 })]);
}
