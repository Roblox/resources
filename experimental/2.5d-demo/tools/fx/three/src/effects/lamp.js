import * as THREE from "three";
import { assemble, f, particles, piece, softPiece } from "../flat.js";
import { rng } from "../rng.js";

const TAU = Math.PI * 2;

// The flame's ramp from its edge to its core, in sRGB 0 to 255: deep red, red-orange, orange, yellow and a
// pale yellow core. A pixel book of this effect uses these colours and no other.
export const LAMP_RAMP = [
	[150, 36, 30],
	[214, 76, 30],
	[250, 146, 44],
	[255, 214, 102],
	[255, 247, 206],
];

const srgb = ([r, g, b]) => new THREE.Color().setRGB(r / 255, g / 255, b / 255, THREE.SRGBColorSpace);

// The flame of a gas lamp in an iron street lamp's glass head: a small teardrop on the burner (the effect's
// origin), about `height` studs tall, and a soft warm halo `glowRadius` studs out (layer "glow"). Both are
// cards that face the camera. The flicker steps through twelve held poses every `period` seconds, so a loop book of
// twelve frames closes and needs no cross-fade.
export function createLamp(ctx, options = {}) {
	// effects/index.js names no campfire yet, so its books reach it through this effect (books.js `fire`).
	if (options.fire) return createCampfire(ctx, options);
	const { period = 1.2, seed = 7, height = 0.64, width = 0.24, glowRadius = 1.6, poolRadius = 3 } = options;
	const r = rng(seed);
	const angles = Array.from({ length: 6 }, () => r() * TAU);
	// The flame's poses, one a frame of a 12-frame loop, each held a frame or two (a pixel flame flickers in steps, not
	// in sub-pixel drifts): [height, width, lean]. The tip hops a pixel or two and leans left and right while the
	// core stays put, as a gas flame's does.
	const POSES = [
		[1.0, 1.0, 0.0],
		[1.0, 1.0, 0.0],
		[1.13, 0.95, -0.07],
		[1.13, 0.95, -0.07],
		[0.93, 1.05, 0.03],
		[1.07, 1.0, 0.08],
		[1.07, 1.0, 0.08],
		[1.0, 1.02, 0.03],
		[1.16, 0.93, -0.03],
		[0.95, 1.04, -0.08],
		[0.95, 1.04, -0.08],
		[1.04, 1.0, 0.0],
	];
	function flicker(t) {
		const i = ((Math.round((t / period) * POSES.length) % POSES.length) + POSES.length) % POSES.length;
		const [h, w, lean] = POSES[i];
		return {
			height: height * h,
			width: width * w,
			lean,
			ripple: (i / POSES.length) * TAU * 2 + angles[5],
			strength: 1 + 0.8 * (h - 1),
		};
	}

	const ramp = LAMP_RAMP.map(srgb);
	const flame = new THREE.ShaderMaterial({
		uniforms: {
			uHeight: { value: height },
			uRest: { value: height },
			uWidth: { value: width },
			uLean: { value: 0 },
			uRipple: { value: 0 },
			uPixel: { value: ctx.pixel.studsPerPixel },
			uRamp: { value: ramp },
		},
		vertexShader: /* glsl */ `
			varying vec2 vP;
			void main() {
				vP = position.xy;
				gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
			}
		`,
		fragmentShader: /* glsl */ `
			uniform float uHeight;
			uniform float uRest;
			uniform float uWidth;
			uniform float uLean;
			uniform float uRipple;
			uniform float uPixel;
			uniform vec3 uRamp[5];
			varying vec2 vP;

			const float BASE = 0.02;

			float along(float y) { return clamp((y - BASE) / (uHeight - BASE), 0.0, 1.0); }
			// Round at the bottom, pointed at the tip; 0.37 is the peak of sqrt(v) * (1 - v)^1.1.
			float halfWidth(float y) {
				float v = along(y);
				return uWidth * sqrt(v) * pow(1.0 - v, 1.1) / 0.37;
			}
			float bend(float y) {
				float v = along(y);
				return uLean * v * v + 0.012 * v * sin(uRipple - v * 7.0);
			}

			void main() {
				float y = vP.y;
				if (y < BASE || y > uHeight) discard;
				float x = vP.x - bend(y);
				float hw = halfWidth(y);
				float field = hw - abs(x);
				if (field <= 0.0) discard;
				// The field over its slope is the distance to the edge, so the edge band is one art pixel wide.
				float e = 0.002;
				float slope = (halfWidth(y + e) - halfWidth(y - e) + sign(x) * (bend(y + e) - bend(y - e))) / (2.0 * e);
				float edge = field / sqrt(1.0 + slope * slope);
				// The bands follow the flame's rest height, so the core stays still while the tip flickers.
				float heat = (1.0 - abs(x) / hw) * (1.15 - 0.85 * (y - BASE) / (uRest - BASE));
				vec3 c = uRamp[4];
				if (edge < uPixel) c = uRamp[0];
				else if (heat < 0.3) c = uRamp[1];
				else if (heat < 0.5) c = uRamp[2];
				else if (heat < 0.72) c = uRamp[3];
				gl_FragColor = vec4(c, 1.0);
				#include <colorspace_fragment>
			}
		`,
		transparent: true,
		depthWrite: false,
	});
	const flameCard = new THREE.Mesh(new THREE.PlaneGeometry(0.8, 0.9).translate(0, 0.4, 0), flame);
	flameCard.userData = { layer: "flame", facesCamera: true };
	flameCard.renderOrder = 3;
	flameCard.frustumCulled = false;

	const centre = 0.4 * height;
	const glow = new THREE.ShaderMaterial({
		uniforms: {
			uRadius: { value: glowRadius },
			uCentre: { value: centre },
			uAlpha: { value: 0.4 },
			uInner: { value: ramp[3] },
			uOuter: { value: ramp[2] },
		},
		vertexShader: flame.vertexShader,
		fragmentShader: /* glsl */ `
			uniform float uRadius;
			uniform float uCentre;
			uniform float uAlpha;
			uniform vec3 uInner;
			uniform vec3 uOuter;
			varying vec2 vP;
			void main() {
				float r = length(vP - vec2(0.0, uCentre)) / uRadius;
				if (r >= 1.0) discard;
				float k = 1.0 - r * r;
				gl_FragColor = vec4(mix(uInner, uOuter, r), uAlpha * k * k);
				#include <colorspace_fragment>
			}
		`,
		transparent: true,
		depthWrite: false,
	});
	const side = 2 * glowRadius + 0.1;
	const glowCard = new THREE.Mesh(new THREE.PlaneGeometry(side, side).translate(0, centre, 0), glow);
	glowCard.userData = { layer: "glow", facesCamera: true };
	glowCard.renderOrder = 2;
	glowCard.frustumCulled = false;

	// The lamp's light on the ground under it (layer "pool", a floor book played at the ground): a warm ellipse
	// `poolRadius` studs out, alpha 0.15 at its middle, in step with the flame. It keeps the light on the cobbles where
	// the engine's small light pools drop out (quality 15 and below).
	const pool = softPiece(ctx, {
		ramp: LAMP_RAMP,
		layer: "pool",
		uniforms: { uStrength: { value: 1 } },
		glsl: /* glsl */ `
			uniform float uStrength;
			void draw() {
#ifdef SOFT
				float r = length(P) / ${f(poolRadius)};
				add(mix(uRamp[3], uRamp[2], clamp(r * 1.2, 0.0, 1.0)), 0.15 * uStrength * pow(max(1.0 - r * r, 0.0), 2.0));
#endif
			}
		`,
	});
	const root = new THREE.Group();
	root.add(glowCard, flameCard, ...pool.meshes);
	return {
		root,
		palette: LAMP_RAMP,
		// The light's strength at time t, 1 on average, in step with the flame's height.
		strength: (t) => flicker(t).strength,
		update(t) {
			const f = flicker(t);
			flame.uniforms.uHeight.value = f.height;
			flame.uniforms.uWidth.value = f.width;
			flame.uniforms.uLean.value = f.lean;
			flame.uniforms.uRipple.value = f.ripple;
			glow.uniforms.uAlpha.value = 0.4 * f.strength;
			pool.uniforms.uT.value = t;
			pool.uniforms.uStrength.value = f.strength;
		},
	};
}

// A campfire (books.js `fire`), as the field's camps show one: a low bed of flame on two
// charred logs, three tongues and two small flicks that lick up out of phase, each bending in an S as its wave runs up
// it, stretching, then tearing its tip off as a small flame that rises and shrinks while the tongue drops back, on a
// loop of `period` seconds. The flame keeps a 1-pixel dark red rim (red where the tongues thin, high up); its bands run
// red, orange and yellow inward, and its core, low in the middle, is the only pale colour, capped at (255, 226, 150).
// Layers: "fire" (the pixel flame and logs), "glow" (its warm halo, on the same clock), "embers" (sparks that leave
// the flame's top, rise 1.5 to 2.5 studs while they waver and drift right on the air, cool from yellow to red, blink
// and die, a few at a time; `embersPeriod`), "embersGlow" (theirs) and "pool" (a floor book: the warm light it lays
// on the ground round it, `poolRadius` studs out, flickering with the flame). The origin is the ground at the fire's
// middle.
export const CAMPFIRE_RAMP = [
	[104, 26, 24],
	[172, 42, 28],
	[218, 82, 32],
	[250, 146, 44],
	[255, 200, 92],
	[255, 226, 150],
	[40, 26, 24],
	[86, 54, 40],
];
function createCampfire(ctx, { period = 1, embersPeriod = 2, poolRadius = 2.5 } = {}) {
	const ramp = CAMPFIRE_RAMP;
	// Each tongue: its foot (x), its tallest (studs), its half-width at the foot, licks each loop (whole), its phase,
	// its lean (studs right at its tip for each stud of height) and how far its S bends (studs).
	const tongues = [
		[0.02, 1.5, 0.36, 3, 0.0, 0.03, 0.1],
		[-0.22, 1.06, 0.28, 2, 0.3, -0.1, 0.08],
		[0.25, 1.16, 0.28, 2, 0.75, 0.1, 0.08],
		[-0.38, 0.62, 0.17, 3, 0.55, -0.16, 0.05],
		[0.4, 0.56, 0.16, 3, 0.2, 0.18, 0.05],
	];
	// The tongues' licks, so the flame's light (its halo, its pool) swells as they stretch: the sum of their heights.
	const lickSum = tongues.map(([, h, , licks, phase]) => `${f(h)} * lickHeight(fract(ph * ${f(licks)} + ${f(phase)}))`).join(" + ");
	const total = tongues.reduce((s, [, h]) => s + h * 0.8, 0);
	const shape = /* glsl */ `
		const float BED = 0.14;
		// A tongue's height through one lick (k, 0 to 1): it stretches up, eased, then its tip tears off and it drops back.
		float lickHeight(float k) { return k < 0.66 ? mix(0.62, 1.0, sin(0.5 * PI * k / 0.66)) : mix(1.0, 0.62, smoothstep(0.66, 1.0, k)); }
		// How the light swells with the licks, about 1 on average.
		float swell(float ph) { return (${lickSum}) / ${f(total)}; }
		// One tongue's field at p (> 0 inside, 1 on its axis), with the field of the flame its torn tip becomes (tip).
		float tongue(vec2 p, float x0, float h, float w, float licks, float phase, float lean, float bend, float ph, inout float tip) {
			float run = ph * licks + phase;
			float k = fract(run);
			float H = h * lickHeight(k);
			float v = (p.y - BED) / (H - BED);
			float field = -1.0;
			// Its axis: it leans and bends in an S, the bend's wave running up it as it licks.
			float axis = x0 + lean * v * v * H + bend * v * sin(TAU * run - v * 4.2);
			if (v > 0.0 && v < 1.0) {
				float hw = w * pow(1.0 - v, 0.72) * min(1.0, 0.55 + v * 2.4);
				field = 1.0 - abs(p.x - axis) / max(hw, 1e-3);
			}
			// The torn tip: a small flame, pointed above, that leaves the tongue's top, rises and shrinks away.
			if (k > 0.62) {
				float e = (k - 0.62) / 0.38;
				float top = h * 0.92;
				vec2 c = vec2(x0 + lean * top + bend * sin(TAU * run - 4.2) + 0.04 * e, top + 0.5 * e);
				float r = w * 0.62 * (1.0 - 0.7 * e);
				vec2 q = (p - c) / vec2(r, r * (p.y > c.y ? 2.1 : 1.2));
				tip = max(tip, 1.0 - length(q));
				field = max(field, 1.0 - length(q));
			}
			return field;
		}
		// The flame's field at p: a low bed that the tongues rise out of, its upper edge eaten a little by rising noise.
		// torn: whether p belongs to a torn tip rather than to the flame below it.
		float flame(vec2 p, float ph, out bool torn) {
			float tip = -1.0;
			float l = 1.0 - length((p - vec2(0.01, 0.28)) / vec2(0.46, 0.24 + 0.03 * sin(TAU * ph * 2.0)));
			${tongues.map(([x0, h, w, licks, phase, lean, bend]) => `l = max(l, tongue(p, ${f(x0)}, ${f(h)}, ${f(w)}, ${f(licks)}, ${f(phase)}, ${f(lean)}, ${f(bend)}, ph, tip));`).join("\n\t\t\t")}
			float n = vnoiseX(vec2(ph * 6.0 - p.y * 4.0, p.x * 7.0), 6.0);
			torn = tip >= l - 1e-4 && tip > 0.0;
			return l - 0.14 * smoothstep(0.6, 1.5, p.y) * n;
		}
		float flame(vec2 p, float ph) {
			bool torn;
			return flame(p, ph, torn);
		}
		// How hot the flame is at p (d: its field there): hottest in a low core in its middle, cooler up the tongues.
		float heatAt(vec2 p, float d) {
			float core = 1.0 - length((p - vec2(0.02, 0.34)) / vec2(0.25, 0.42));
			return 0.78 * clamp(d, 0.0, 1.0) + 0.7 * max(core, 0.0) - 0.24 * clamp((p.y - 0.6) / 1.0, 0.0, 1.0);
		}
		// The logs: two short charred logs crossed under the flame, as the low camera sees them.
		float logs(vec2 p, out float top) {
			vec2 a = p - vec2(-0.12, 0.13);
			vec2 b = p - vec2(0.14, 0.11);
			float la = sdSeg(a, vec2(-0.44, -0.06), vec2(0.4, 0.07)) - 0.085;
			float lb = sdSeg(b, vec2(-0.4, 0.08), vec2(0.44, -0.07)) - 0.085;
			top = la < lb ? a.y - (0.078 * a.x + 0.005) : b.y - (-0.089 * b.x + 0.005);
			return min(la, lb);
		}
	`;
	const fire = /* glsl */ `
		${shape}
		void draw() {
			float ph = uT / ${f(period)};
#ifdef SOFT
			// The halo round the flame's middle, swelling with its licks; it fades out before the ground, so the ground
			// does not cut it.
			float r = length((P - vec2(0.03, 0.75)) / vec2(1.4, 1.3));
			add(mix(uRamp[4], uRamp[3], clamp(r, 0.0, 1.0)), 0.3 * swell(ph) * pow(max(1.0 - r, 0.0), 2.0) * smoothstep(0.0, 0.45, P.y));
#else
			bool torn;
			float d = flame(P, ph, torn);
			if (d > 0.0) {
				// The rim: a flame pixel next to a clear one.
				float s = uSPP;
				bool rim = flame(P + vec2(s, 0.0), ph) <= 0.0 || flame(P - vec2(s, 0.0), ph) <= 0.0 || flame(P + vec2(0.0, s), ph) <= 0.0 || flame(P - vec2(0.0, s), ph) <= 0.0;
				// A torn tip is a small hot flame: orange with a red-orange edge, yellow at its heart.
				if (torn) {
					put(rim ? 2 : d > 0.45 ? 4 : 3);
					return;
				}
				// High up, where the tongues thin and tear, the edge glows red rather than outlined.
				if (rim) {
					put(P.y > 0.8 ? 1 : 0);
					return;
				}
				float heat = heatAt(P, d);
				put(heat > 0.98 ? 5 : heat > 0.66 ? 4 : heat > 0.4 ? 3 : heat > 0.2 ? 2 : 1);
				return;
			}
			float top;
			float g = logs(P, top);
			if (g <= 0.0) {
				// Coals glow along the logs' tops where the flame sits, flickering.
				float coal = vnoiseX(vec2(ph * 3.0, P.x * 9.0), 3.0);
				if (top > -0.045 && abs(P.x) < 0.42 && coal > 0.42) put(coal > 0.68 ? 3 : 2);
				else put(top > -0.08 ? 7 : 6);
			}
#endif
		}
	`;
	const pool = /* glsl */ `
		${shape}
		void draw() {
#ifdef SOFT
			float r = length(P) / ${f(poolRadius)};
			add(mix(uRamp[4], uRamp[2], clamp(r * 1.2, 0.0, 1.0)), 0.25 * swell(uT / ${f(period)}) * pow(max(1.0 - r * r, 0.0), 2.0));
#endif
		}
	`;
	return assemble(ramp, [
		piece(ctx, { ramp, layer: "fire", glow: "glow", glsl: fire, order: 2 }),
		particles(ctx, {
			ramp,
			layer: "embers",
			glowLayer: "embersGlow",
			count: 9,
			seed: 4,
			period: embersPeriod,
			spawn: /* glsl */ `
				o = vec2((r.x - 0.5) * 0.6, mix(0.75, 1.15, r.y));
				v = vec2(mix(-0.15, 0.55, r.z), mix(1.7, 2.7, r.w));
				birth = (fi + 0.6 * s.x) / 9.0 * ${f(embersPeriod)};
				life = mix(0.85, 1.3, s.y);
				size = 0.0;
			`,
			drag: 0.75,
			gravity: [0.35, 0],
			extra: /* glsl */ `
				// It wavers side to side as it rides the hot air, more as it slows.
				vec2 waver(float age, vec4 r) { return vec2((0.04 + 0.1 * min(age, 1.0)) * sin(age * mix(6.0, 10.0, r.x) + r.y * 6.0), 0.0); }
			`,
			offset: "waver(age, s)",
			shape: "streak",
			stretch: 0.55,
			// Each blinks out for a frame now and then as it cools (frames of the book's 12 a second).
			show: `u < 0.45 || hash11(mod(floor(uT * 12.0), ${f(embersPeriod * 12)}) * 3.1 + fi * 7.7) > 0.3`,
			colours: [1, 2, 3, 4],
			heat: [0.99, 0.0],
			glow: { colour: 3, alpha: 0.5, reach: 3.0 },
		}),
		softPiece(ctx, { ramp, layer: "pool", glsl: pool }),
	]);
}
