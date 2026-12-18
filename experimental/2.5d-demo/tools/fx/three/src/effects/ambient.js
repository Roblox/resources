import { assemble, f, particles, piece } from "../flat.js";
import { PETAL, POLLEN } from "../ramps.js";

// Ambient loops for the field and the battle clearing. The origin is the ground at the middle of the
// patch they fill; every mote and petal stays inside the frame and comes back on the loop's period, so
// the game can lay copies side by side.

// Pollen: a few warm gold specks, one art pixel each, that drift lazily through a patch `width` studs wide on the
// wind toward +X, wandering and turning back now and then (each turn eased), over a loop of `period` seconds. Each
// lives one loop from its own start: it shows dim, warms to gold, twinkles between two golds, and dims away before
// it goes. No white and no crosses (the sparkly spot alone twinkles as a star); its brightest gold is luma 0.79.
const POLLEN_DRIFT = [
	[168, 126, 50],
	[214, 168, 72],
	[236, 200, 104],
];
export function createPollen(ctx, { period = 4, width = 9.0, low = 0.6, high = 5.0, count = 10, wind = 1.6 } = {}) {
	const ramp = POLLEN_DRIFT;
	const glsl = /* glsl */ `
		void draw() {
#ifndef SOFT
			for (int i = 0; i < ${count}; i++) {
				float fi = float(i);
				vec4 r = hash41(fi * 7.31 + 3.0);
				vec4 s = hash41(fi * 2.17 + 8.0);
				float u = fract(uT / ${f(period)} + r.x);
				// Its way: the wind carries it right; a slow wander (whole cycles a life) turns it back now and then.
				float x = mix(${f(-width / 2 + 0.5)}, ${f(width / 2 - 0.5 - wind)}, r.y) + ${f(wind)} * u + 0.45 * sin(TAU * u * (s.x < 0.5 ? 1.0 : 2.0) + s.y * 6.0);
				float y = mix(${f(low)}, ${f(high - 0.8)}, r.z) + 0.5 * u + 0.25 * sin(TAU * u * (s.z < 0.5 ? 1.0 : 2.0) + s.w * 6.0);
				if (cellsFrom(vec2(x, y)) != vec2(0.0)) continue;
				float twinkle = sin(TAU * u * 3.0 + r.w * 6.0);
				put(u < 0.08 || u > 0.92 ? 0 : twinkle > 0.55 ? 2 : 1);
				return;
			}
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "pollen", glsl })]);
}

// Petals: pink petals that fall through a patch `width` studs wide, swaying and tumbling, over a loop of
// `period` seconds. Each falls the patch's height once a loop, then starts again at its top.
export function createPetals(ctx, { period = 3.2, width = 9.0, low = 0.4, high = 5.6, count = 18 } = {}) {
	const ramp = PETAL;
	const glsl = /* glsl */ `
		const int N = ${count};
		// Petal i now: its middle (xy, on whole art pixels), its turn (z) and how open it shows (w, 0 edge-on).
		vec4 petalAt(int i) {
			float fi = float(i);
			vec4 r = hash41(fi * 6.13 + 4.0);
			float k = fract((uT / ${f(period)}) + r.x);
			float x = (r.y - 0.5) * ${f(width - 1.2)} + 0.45 * sin(TAU * k * 2.0 + r.z * 6.0);
			float y = mix(${f(high - 0.25)}, ${f(low + 0.25)}, k);
			vec2 c = gCorner + (floor((vec2(x, y) - gCorner) / uSPP) + 0.5) * uSPP;
			float turn = 0.5 * sin(TAU * k * 2.0 + r.z * 6.0) + r.w * 3.0;
			float open = abs(cos(TAU * k * (r.w < 0.5 ? 3.0 : 4.0) + r.y * 3.0));
			return vec4(c, turn, open);
		}
		// <= 0 inside a petal: an oval 0.34 by 0.2 studs, narrowed as it turns edge-on. side: its lit half.
		float petal(vec2 p, out float side) {
			float best = 1e3;
			side = 0.0;
			for (int i = 0; i < N; i++) {
				vec4 q4 = petalAt(i);
				vec2 q = rot(-q4.z) * (p - q4.xy);
				float h = mix(0.05, 0.11, q4.w);
				float d = length(q / vec2(0.17, h)) - 1.0;
				d *= min(0.17, h);
				if (d < best) {
					best = d;
					side = q.y + 0.04 * q.x;
				}
			}
			return best;
		}
		void draw() {
#ifndef SOFT
			float side;
			float d = petal(P, side);
			if (d > 0.0) {
				float s2;
				if (petal(P - vec2(0.0, uSPP), s2) <= 0.0 || petal(P + vec2(uSPP, 0.0), s2) <= 0.0) put(0);
				return;
			}
			put(side > 0.03 ? 3 : side > -0.03 ? 2 : 1);
#endif
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "petals", glsl })]);
}
