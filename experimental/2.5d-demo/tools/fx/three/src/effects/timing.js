import { assemble, f, particles, piece } from "../flat.js";
import { TIMING, WHITE } from "../ramps.js";
import { RUNE_GLSL } from "./mage.js";

// The timing ring, four square screen books on one canvas, `size`
// studs (64 art pixels) across with the ring's radius R at 2 studs (20 art pixels, the sprites' pixel scale),
// so the game lays them over one another at one scale: the fixed ring, the sigil that closes onto it (the game
// scales it from about 2.6 to 1.0), the success's sunburst and the press's flash. TIMING colours the ring,
// the sigil and the burst (the game does not tint them); the flash is white, for the game to tint.
const R = 2.0;

// The fixed ring, on a loop of `period` seconds: a gold band from 0.86 to 1.14 R (Perfect, parry) with dark
// rims, a gilded line at 1.0 R and ticks across it every 15 degrees, inside a blue band from 0.66 to 1.34 R
// (Good, dodge) drawn as a checker so that it reads as see-through, with pale edges; four gold diamonds and
// four dots stand outside it. A shine runs round the ring once a loop.
export function createTimingRing(ctx, { period = 2.4 } = {}) {
	const ramp = TIMING;
	const glsl = /* glsl */ `
		void draw() {
			float r = length(P) / ${f(R)};
			float a = atan(P.y, P.x);
			float px = uSPP / ${f(R)};
			float sh = fract(a / TAU - uT / ${f(period)});
			bool shine = sh < 0.06 || sh > 0.98;
			if (r >= 0.86 && r <= 1.14) {
				if (abs(r - 0.86) < px || abs(r - 1.14) < px) put(0);
				else if (abs(r - 1.0) < 0.6 * px) put(shine ? 7 : 3);
				else if (abs(fract(a / TAU * 24.0) - 0.5) * TAU / 24.0 * r < 0.5 * px) put(1);
				else put(shine ? 3 : r < 1.0 ? 2 : 1);
				return;
			}
			if (r >= 0.66 && r <= 1.34) {
				if (abs(r - 0.66) < 0.6 * px || abs(r - 1.34) < 0.6 * px) put(6);
				else if (mod(gCell.x + gCell.y, 2.0) < 0.5) put(shine ? 6 : 5);
				return;
			}
			for (int k = 0; k < 8; k++) {
				float ak = float(k) * PI / 4.0;
				vec2 c = cellsFrom(vec2(cos(ak), sin(ak)) * ${f(1.43 * R)});
				if (k % 2 == 0 && diamondStamp(c, 2.0)) {
					put(abs(c.x) + abs(c.y) == 2.0 ? 0 : 2);
					return;
				}
				if (k % 2 == 1 && dotStamp(c, 0.0)) {
					put(2);
					return;
				}
			}
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "ring", glsl })]);
}

// The closing sigil, on a loop of `period` seconds: a ring of twelve gold runes at 1.0 R between two thin gold
// lines, its runes turning 90 degrees a loop (three patterns round the ring, so a quarter turn maps it onto
// itself).
export function createTimingSigil(ctx, { period = 3.0 } = {}) {
	const ramp = TIMING;
	const glsl = /* glsl */ `
		${RUNE_GLSL}
		void draw() {
			float r = length(P);
			if (abs(r - ${f(R)} - 4.0 * uSPP) < 0.55 * uSPP || abs(r - ${f(R)} + 4.0 * uSPP) < 0.55 * uSPP) {
				put(2);
				return;
			}
			int rune = ringRune(P, 12.0, ${f(R)}, uT / ${f(period)} * PI / 2.0, 3, 0);
			if (rune == 1) put(3);
			else if (rune == 2) put(0);
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "sigil", glsl })]);
}

// A success at the ring, one shot: a gold sunburst of 24 tick rays, long and short, that shoot out of the ring
// and run out as they fade, a gold circle that grows from the ring and thins, a white flash on the ring at
// first, and sparkles round it.
export function createTimingBurst(ctx, { life = 0.32 } = {}) {
	const ramp = TIMING;
	const glsl = /* glsl */ `
		void draw() {
			float k = uT / ${f(life)};
			if (k >= 1.0) return;
			float r = length(P);
			float a = atan(P.y, P.x);
			if (uT < 0.06 && abs(r - ${f(R)}) < ${f(0.16 * R)}) {
				put(7);
				return;
			}
			float i = floor(a / TAU * 24.0 + 0.5);
			float len = (mod(i, 2.0) < 0.5 ? 0.4 : 0.24) * ${f(R)} * ease3(min(k / 0.4, 1.0));
			float root = ${f(R)} * (1.0 + 0.15 * smoothstep(0.4, 1.0, k));
			if (r > root && r < root + len && abs(sin(a - i * TAU / 24.0)) * r < mix(1.2, 0.4, k) * uSPP) {
				put(k < 0.4 ? 7 : k < 0.7 ? 3 : 2);
				return;
			}
			if (abs(r - ${f(R)} * mix(1.0, 1.45, ease3(k))) < mix(2.0, 0.6, k) * uSPP) put(k < 0.3 ? 7 : 3);
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "burst", glsl, order: 1 }),
		particles(ctx, {
			ramp,
			layer: "burst",
			count: 10,
			seed: 5,
			spawn: /* glsl */ `
				float a = (fi + r.x) / 10.0 * TAU;
				o = vec2(cos(a), sin(a)) * ${f(R)};
				v = vec2(cos(a), sin(a)) * mix(1.0, 2.0, r.y);
				birth = 0.04 + 0.1 * r.z;
				life = mix(0.12, 0.18, r.w);
				size = 1.0;
			`,
			shape: "star",
			twinkle: 40,
			colours: [3, 7],
			heat: [1, 0],
			order: 2,
		}),
	]);
}

// The press, one shot over `life` seconds: a white ring at 1.0 R that flares wider, runs out a little and
// breaks up, with eight short rays at first. White, for the game to tint.
export function createTimingFlash(ctx, { life = 0.15 } = {}) {
	const ramp = WHITE;
	const glsl = /* glsl */ `
		void draw() {
			float k = uT / ${f(life)};
			float r = length(P);
			float a = atan(P.y, P.x);
			float hw = mix(2.0, 5.0, k) * (1.0 - 0.6 * k * k) * uSPP;
			bool broken = k > 0.6 && vnoiseX(vec2((a / TAU + 0.5) * 16.0, 1.0), 16.0) < (k - 0.6) * 1.5;
			if (!broken && abs(r - ${f(R)} * mix(1.0, 1.12, k)) < hw) {
				put(0);
				return;
			}
			float i = floor(a / TAU * 8.0 + 0.5);
			if (k < 0.5 && r > ${f(1.2 * R)} && r < ${f(1.45 * R)} && abs(sin(a - i * TAU / 8.0)) * r < 0.6 * uSPP) put(0);
		}
	`;
	return assemble(ramp, [piece(ctx, { ramp, layer: "flash", glsl })]);
}
