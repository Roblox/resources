import * as THREE from "three";
import { BOOKS } from "./books.js";
import { EFFECTS } from "./effects/index.js";
import { cameraAxes, faceCamera, floorAxes } from "./view.js";

const round = (x) => Number(x.toFixed(6));

// A book's offset with its frame seated on the pixel lines: the frame's left and bottom edges lie a whole number of
// art pixels from the book's origin, so its other edges do too. The origin (a unit's middle, its feet or a named
// point of its sprite) stands on the sprite's pixel lines, so each art pixel of a seated book draws on one pixel of
// the sprite, not across two. An offset that is already seated stays; else the frame moves by half a pixel or less,
// and the effect itself stays where it is. tools/fx/flipbooks.py refuses a book that is not seated.
export function seat(offset, pixels, studsPerPixel) {
	return offset.map((o, i) => {
		const edge = Math.floor(round(o / studsPerPixel - pixels[i] / 2) + 0.5);
		return round((edge + pixels[i] / 2) * studsPerPixel);
	});
}

// Draws one book's frames (books.js) for shoot.mjs --bake: its layers alone on a clear ground, through an
// orthographic camera that looks along the field camera's view (a floor book's camera looks straight
// down). One art pixel renders as supersample x supersample pixels, which the packer averages. A loop book
// also draws the span's end as frame `frames`, so that the packer can check that the loop closes. Lights
// and tone mapping stay off: the frames hold the effect's own colours.
export function startBake(name, { renderer, ctx }) {
	const book = BOOKS[name];
	if (!book) throw new Error(`books.js has no book ${name}`);
	if (!EFFECTS[book.effect]) throw new Error(`book ${name}: effects/index.js has no effect ${book.effect}`);
	const { studsPerPixel, supersample } = ctx.pixel;
	const pixels = book.size.map((s) => Math.round(s / studsPerPixel));
	const size = pixels.map((p) => round(p * studsPerPixel));
	const scene = new THREE.Scene();
	const effect = EFFECTS[book.effect](ctx, book.options);
	scene.add(effect.root);

	// A book in the world stands on the sprite's pixel lines; a screen book and a floor book have none to stand on.
	const offset = book.screen || book.floor ? book.offset : seat(book.offset, pixels, studsPerPixel);
	const { back, right, up } = book.floor ? floorAxes(ctx.view) : cameraAxes(ctx.view);
	const centre = new THREE.Vector3().addScaledVector(right, offset[0]).addScaledVector(up, offset[1]);
	const camera = new THREE.OrthographicCamera(-size[0] / 2, size[0] / 2, size[1] / 2, -size[1] / 2, 1, 400);
	camera.position.copy(centre).addScaledVector(back, 200);
	// Looking straight down, lookAt needs the frame's up; the tilted view takes its default.
	if (book.floor) camera.up.copy(up);
	camera.lookAt(centre);
	camera.updateMatrixWorld();

	renderer.setPixelRatio(1);
	renderer.setSize(pixels[0] * supersample, pixels[1] * supersample, false);
	renderer.toneMapping = THREE.NoToneMapping;
	renderer.setClearColor(0x000000, 0);

	const loop = book.mode === "loop";
	const [start, end] = book.span;
	const seconds = end - start;
	const step = loop ? seconds / book.frames : seconds / Math.max(book.frames - 1, 1);
	return {
		count: loop ? book.frames + 1 : book.frames,
		record: {
			name,
			effect: book.effect,
			layers: book.layers,
			look: book.look,
			mode: book.mode,
			frames: book.frames,
			fps: round(book.frames / seconds),
			seconds,
			pixels,
			size,
			offset,
			brightness: book.brightness ?? 1,
			studsPerPixel,
			supersample,
			view: { yaw: ctx.view.yaw, pitch: ctx.view.pitch },
			...(book.look === "pixel" ? { palette: effect.palette } : {}),
			...(book.outline !== undefined ? { outline: book.outline } : {}),
			...(book.glow ? { glow: book.glow } : {}),
			...(book.screen ? { screen: true } : {}),
			...(book.floor ? { floor: true } : {}),
			...(book.camera ? { camera: book.camera } : {}),
			...(book.light ? { light: book.light } : {}),
		},
		draw(i) {
			effect.update(start + step * i);
			effect.root.traverse((o) => {
				if (o.isMesh) o.visible = book.layers.includes(o.userData.layer);
			});
			faceCamera(scene, camera);
			renderer.render(scene, camera);
		},
	};
}
