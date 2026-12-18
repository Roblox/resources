// Seeded random numbers (mulberry32): an effect made twice from one seed is the same both times.
export function rng(seed) {
	let a = seed >>> 0;
	const next = () => {
		a = (a + 0x6d2b79f5) >>> 0;
		let t = a;
		t = Math.imul(t ^ (t >>> 15), t | 1);
		t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
		return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
	};
	next.range = (lo, hi) => lo + (hi - lo) * next();
	return next;
}

export const clamp01 = (x) => Math.min(Math.max(x, 0), 1);
export const smooth = (a, b, x) => {
	const t = clamp01((x - a) / (b - a));
	return t * t * (3 - 2 * t);
};
export const easeOut = (x) => 1 - (1 - clamp01(x)) ** 3;
