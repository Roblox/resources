import * as THREE from "three";

// Flat effects, drawn on the screen's plane as the game's billboards show them. Each piece is a card that
// faces the camera at the effect's origin. Its shader gets vP, the point in studs on that plane from the
// origin: x to the screen's right, y up (BillboardGui.StudsOffset's axes).
//
// A pixel card decides each art pixel once, at the art pixel's middle P, on the frame's own grid (the
// bake renders tools/fx/pixel.json's supersample x supersample pixels for one art pixel), and either gives
// it one colour of the effect's ramp (put) or leaves it clear. The packer's average then holds that colour
// exactly, so the shader, not the average, draws every pixel. A soft card (SOFT defined) draws the piece's
// glow at P = vP with smooth alpha (add). One uniforms object serves both cards of a piece.
//
// The ground: an effect's origin is on the ground, unless its book says it is a point in the air. Under
// the field camera's pitch, a circle on the ground shows as an ellipse `squash(ctx)` times as tall as wide.

export const RAD = Math.PI / 180;
const EXTENT = 96;

// A GLSL float literal.
export const f = (x) => Number(x).toFixed(5);
export const v2 = ([x, y]) => `vec2(${f(x)}, ${f(y)})`;

export const squash = (ctx) => Math.sin(ctx.view.pitch * RAD);

export const LIB = /* glsl */ `
#define PI 3.14159265359
#define TAU 6.28318530718
uniform float uT;
uniform float uSS;
uniform float uSPP;
uniform vec3 uRamp[8];
varying vec2 vP;

// P: where this art pixel's middle is (a soft card: this pixel), in studs from the origin.
vec2 P;
vec2 gCorner;
vec2 gCell;
int K = -1;
vec3 C = vec3(0.0);
float A = 0.0;

// A pixel card's colour for this art pixel: ramp colour k.
void put(int k) { K = k; }
// A soft card's light over what it holds: colour c at alpha a.
void add(vec3 c, float a) {
	a = clamp(a, 0.0, 1.0);
	C = C * (1.0 - a) + c * a;
	A = A * (1.0 - a) + a;
}

// The whole art pixels from the art pixel that holds q to this one.
vec2 cellsFrom(vec2 q) { return gCell - floor((q - gCorner) / uSPP); }

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}
float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
vec4 hash41(float p) {
	vec4 p4 = fract(vec4(p) * vec4(0.1031, 0.1030, 0.0973, 0.1099));
	p4 += dot(p4, p4.wzxy + 33.33);
	return fract((p4.xxyz + p4.yzzw) * p4.zywx);
}
// Value noise, 0 to 1.
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 e = fract(p);
	vec2 u = e * e * (3.0 - 2.0 * e);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
// Value noise that repeats every n (a whole number) along x.
float vnoiseX(vec2 p, float n) {
	vec2 i = floor(p);
	vec2 e = fract(p);
	vec2 u = e * e * (3.0 - 2.0 * e);
	float x0 = mod(i.x, n);
	float x1 = mod(i.x + 1.0, n);
	float a = hash21(vec2(x0, i.y));
	float b = hash21(vec2(x1, i.y));
	float c = hash21(vec2(x0, i.y + 1.0));
	float d = hash21(vec2(x1, i.y + 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
float fbm(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		s += a * vnoise(p);
		p = p * 2.03 + vec2(17.1, 9.2);
		a *= 0.5;
	}
	return s / 0.9375;
}

// Turns a vector a radians anticlockwise.
mat2 rot(float a) {
	float c = cos(a);
	float s = sin(a);
	return mat2(c, s, -s, c);
}
float ease3(float x) {
	x = clamp(x, 0.0, 1.0);
	return 1.0 - (1.0 - x) * (1.0 - x) * (1.0 - x);
}
float sdSeg(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}
float sdBox(vec2 p, vec2 b) {
	vec2 d = abs(p) - b;
	return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}
float sdTri(vec2 p, vec2 p0, vec2 p1, vec2 p2) {
	vec2 e0 = p1 - p0;
	vec2 e1 = p2 - p1;
	vec2 e2 = p0 - p2;
	vec2 v0 = p - p0;
	vec2 v1 = p - p1;
	vec2 v2 = p - p2;
	vec2 pq0 = v0 - e0 * clamp(dot(v0, e0) / dot(e0, e0), 0.0, 1.0);
	vec2 pq1 = v1 - e1 * clamp(dot(v1, e1) / dot(e1, e1), 0.0, 1.0);
	vec2 pq2 = v2 - e2 * clamp(dot(v2, e2) / dot(e2, e2), 0.0, 1.0);
	float s = sign(e0.x * e2.y - e0.y * e2.x);
	vec2 d = min(min(vec2(dot(pq0, pq0), s * (v0.x * e0.y - v0.y * e0.x)), vec2(dot(pq1, pq1), s * (v1.x * e1.y - v1.y * e1.x))), vec2(dot(pq2, pq2), s * (v2.x * e2.y - v2.y * e2.x)));
	return -sqrt(d.x) * sign(d.y);
}
// A four-point star of reach r: <= 0 inside. e under 1 pinches its points (0.5 thin, 1 a diamond).
float star4(vec2 p, float r, float e) {
	vec2 q = abs(p) / r;
	return (pow(pow(q.x, e) + pow(q.y, e), 1.0 / e) - 1.0) * r * e;
}

// Pixel stamps: c is the whole art pixels from the stamp's middle (cellsFrom), n its reach in art pixels.
// A dot is n + 1 art pixels square: 1 x 1, 2 x 2, 3 x 3 and up.
bool dotStamp(vec2 c, float n) {
	float lo = -floor(n * 0.5);
	return c.x >= lo && c.x <= lo + n && c.y >= lo && c.y <= lo + n;
}
bool plusStamp(vec2 c, float n) {
	vec2 a = abs(c);
	return (a.x == 0.0 && a.y <= n) || (a.y == 0.0 && a.x <= n);
}
bool diamondStamp(vec2 c, float n) { return abs(c.x) + abs(c.y) <= n; }
bool starStamp(vec2 c, float n) { return plusStamp(c, n) || diamondStamp(c, floor(n / 3.0)); }
bool roundStamp(vec2 c, float n) { return dot(c, c) <= n * n + n * 0.8; }
`;

const MAIN = /* glsl */ `
void main() {
	gCorner = vP - gl_FragCoord.xy * (uSPP / uSS);
	gCell = floor(gl_FragCoord.xy / uSS);
#ifdef SOFT
	P = vP;
	draw();
	if (A < 0.003) discard;
	gl_FragColor = vec4(C / A, A);
#else
	P = gCorner + (gCell + 0.5) * uSPP;
	draw();
	if (K < 0) discard;
	gl_FragColor = vec4(uRamp[K], 1.0);
#endif
}
`;

const VERTEX = /* glsl */ `
varying vec2 vP;
void main() {
	vP = position.xy;
	gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
}
`;

// The ramp as the shader's uRamp: sRGB 0 to 255 in, 0 to 1 out (the shader writes sRGB as it is), padded
// to 8 with the last colour.
function rampUniform(ramp) {
	const list = ramp.map(([r, g, b]) => new THREE.Vector3(r / 255, g / 255, b / 255));
	while (list.length < 8) list.push(list[list.length - 1].clone());
	return list;
}

// The uniforms of one piece: time, the pixel grid, the ramp and the piece's own.
export function uniformsFor(ctx, ramp, extra = {}) {
	return {
		uT: { value: 0 },
		uSS: { value: ctx.pixel.supersample },
		uSPP: { value: ctx.pixel.studsPerPixel },
		uRamp: { value: rampUniform(ramp) },
		...extra,
	};
}

// One card of a piece. `glsl` defines void draw(), which reads P and calls put (pixel) or add (soft).
export function card(uniforms, { layer, glsl, soft = false, order = 1 }) {
	const material = new THREE.ShaderMaterial({
		defines: soft ? { SOFT: 1 } : {},
		uniforms,
		vertexShader: VERTEX,
		fragmentShader: LIB + glsl + MAIN,
		transparent: true,
		depthTest: false,
		depthWrite: false,
	});
	const mesh = new THREE.Mesh(new THREE.PlaneGeometry(EXTENT, EXTENT), material);
	mesh.userData = { layer, facesCamera: true };
	mesh.renderOrder = order + (soft ? 0 : 100);
	mesh.frustumCulled = false;
	return mesh;
}

// A piece's pixel card on `layer` and, with `glow`, its soft card on that layer, sharing one clock.
export function piece(ctx, { ramp, layer, glow = null, glsl, uniforms = {}, order = 1 }) {
	const u = uniformsFor(ctx, ramp, uniforms);
	const meshes = [card(u, { layer, glsl, order })];
	if (glow) meshes.push(card(u, { layer: glow, glsl, soft: true, order }));
	return { meshes, uniforms: u };
}

// A piece that is only soft light (smoke, sunbeams): one soft card on `layer`. Its `glsl` draws with add.
export function softPiece(ctx, { ramp, layer, glsl, uniforms = {}, order = 1 }) {
	const u = uniformsFor(ctx, ramp, uniforms);
	return { meshes: [card(u, { layer, glsl, soft: true, order })], uniforms: u };
}

// An effect from pieces: a root that holds every card, the ramp, and a clock that sets every piece's time
// (and calls `also(t)` for the rest).
export function assemble(ramp, pieces, also = () => {}) {
	const root = new THREE.Group();
	// Each card knows its piece, so a page can show the pieces one at a time.
	pieces.forEach((p, i) => {
		for (const m of p.meshes) m.userData.piece = i;
		root.add(...p.meshes);
	});
	return {
		root,
		palette: ramp,
		update(t) {
			for (const p of pieces) p.uniforms.uT.value = t;
			also(t);
		},
	};
}

// Particles with no simulation: each one's place at time t follows from its start, its velocity, gravity
// and drag (exact for linear drag), so any frame draws the same whenever it is drawn. `spawn` is GLSL that
// sets, from fi (the particle's number) and r and s (eight random numbers 0 to 1): o (the start, studs),
// v (studs a second), birth and life (seconds), size (reach in art pixels) and spin (radians). Each
// particle is a pixel stamp ("plus", "dot", "diamond", "star", "round", "streak" along its motion,
// `stretch` art pixels for each stud a second, or "ring") whose colour runs from `heat`[0] at birth to
// heat[1] at death over `colours` (ramp indices, coolest first). `outline` is a ramp index for a 1-pixel
// rim around each stamp. With `period` above 0 every particle repeats on that period (a loop book). The
// soft card draws a glow of ramp colour `glow.colour` around each particle. `offset` (GLSL, a vec2 of age
// and r) moves a particle off its path, and `show` (GLSL, of u, its life 0 to 1) says when it shows.
export function particles(ctx, spec) {
	const { ramp, layer, glowLayer = null, order = 2 } = spec;
	const glsl = particleGlsl(spec);
	return piece(ctx, { ramp, layer, glow: glowLayer, glsl, order });
}

function particleGlsl({
	count,
	seed = 1,
	spawn,
	gravity = [0, 0],
	drag = 0,
	period = 0,
	shape = "plus",
	colours,
	heat = [1, 0],
	sizeEnd = 1,
	outline = -1,
	twinkle = 0,
	stretch = 0.6,
	glow = { colour: colours[colours.length - 1], alpha: 0.5, reach: 2.5 },
	extra = "",
	offset = "",
	show = "",
}) {
	const travel =
		drag > 0
			? `float e = exp(-${f(drag)} * age);
				pos = o + v * (1.0 - e) / ${f(drag)} + ${v2(gravity)} * (age / ${f(drag)} - (1.0 - e) / ${f(drag * drag)});
				vel = v * e + ${v2(gravity)} * (1.0 - e) / ${f(drag)};`
			: `pos = o + v * age + 0.5 * ${v2(gravity)} * age * age;
				vel = v + ${v2(gravity)} * age;`;
	const stamps = {
		plus: "plusStamp(c, n)",
		dot: "dotStamp(c, n)",
		diamond: "diamondStamp(c, n)",
		star: "starStamp(c, n)",
		round: "roundStamp(c, n)",
		ring: "(roundStamp(c, n) && !roundStamp(c, n - 1.0))",
		streak: "(sdSeg(c, vec2(0.0), -dir * max(n, speed * " + f(stretch) + ")) < 0.5)",
	};
	const hit = stamps[shape];
	if (!hit) throw new Error(`particles: no stamp ${shape}`);
	return /* glsl */ `
		const int COLS[${colours.length}] = int[${colours.length}](${colours.join(", ")});
		${extra}
		int colourAt(float h) { return COLS[clamp(int(floor(h * ${f(colours.length)})), 0, ${colours.length - 1})]; }
		bool stampAt(vec2 c, float n, vec2 dir, float speed) { return ${hit}; }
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
				float spin = 0.0;
				{
					${spawn}
				}
				float age = uT - birth;
				${period > 0 ? `age = mod(age, ${f(period)});` : ""}
				if (age < 0.0 || age >= life) continue;
				float u = age / life;
				${show ? `if (!(${show})) continue;` : ""}
				vec2 pos;
				vec2 vel;
				${travel}
				${offset ? `pos += ${offset};` : ""}
				float speed = length(vel);
				vec2 dir = speed > 0.001 ? vel / length(vel) : vec2(1.0, 0.0);
				float n = size * mix(1.0, ${f(sizeEnd)}, u);
				${twinkle > 0 ? `n *= 0.55 + 0.45 * cos(age * ${f(twinkle)} + r.w * TAU);` : ""}
				n = floor(n + 0.5);
				if (n < 0.0) continue;
				int k = colourAt(mix(${f(heat[0])}, ${f(heat[1])}, u));
#ifdef SOFT
				float d = length(P - pos) / uSPP;
				float fade = 1.0 - u * u;
				add(uRamp[${glow.colour}], ${f(glow.alpha)} * fade * pow(max(1.0 - d / (n + ${f(glow.reach)}), 0.0), 2.0));
#else
				vec2 c = cellsFrom(pos);
				if (stampAt(c, n, dir, speed)) put(k);
				${
					outline >= 0
						? `else if (stampAt(c + vec2(1.0, 0.0), n, dir, speed) || stampAt(c - vec2(1.0, 0.0), n, dir, speed) || stampAt(c + vec2(0.0, 1.0), n, dir, speed) || stampAt(c - vec2(0.0, 1.0), n, dir, speed)) put(${outline});`
						: ""
				}
#endif
			}
		}
	`;
}
