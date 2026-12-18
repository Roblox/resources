import * as THREE from "three";

// Plays the packed sheets (art/fx/<book>.png, laid out by src/shared/FxArt.json) as
// src/client/FxLibrary plays them: one card for each book that faces the camera, its middle at the
// book's offset along the screen's right and up from the origin, the glow book behind the book on the same
// clock, nearest sampling for a pixel book, and the book's brightness. A book with no sheet does not show.
export async function loadSheets(root) {
	const response = await fetch(new URL("src/shared/FxArt.json", root));
	const books = response.ok ? ((await response.json()).books ?? {}) : {};
	const loader = new THREE.TextureLoader();
	const textures = {};
	for (const [name, book] of Object.entries(books)) {
		try {
			const texture = await loader.loadAsync(new URL(`art/fx/${name}.png`, root).href);
			const filter = book.look === "pixel" ? THREE.NearestFilter : THREE.LinearFilter;
			texture.colorSpace = THREE.SRGBColorSpace;
			texture.magFilter = texture.minFilter = filter;
			texture.generateMipmaps = false;
			textures[name] = texture;
		} catch {
			// Not packed yet.
		}
	}
	return { books, textures };
}

// One book's card. FxArt gives cell and pad in art pixels and scale in sheet pixels for each art pixel.
function card(sheets, name, order) {
	const book = sheets.books[name];
	const source = sheets.textures[name];
	if (!book || !source) return null;
	const texture = source.clone();
	const { width, height } = texture.image;
	const stride = book.cell.map((c) => (c + 2 * book.pad) * book.scale);
	const [w, h] = book.cell.map((c) => c * book.scale);
	texture.repeat.set(w / width, h / height);
	const material = new THREE.MeshBasicMaterial({ map: texture, transparent: true, depthWrite: false });
	material.color.setScalar(book.brightness ?? 1);
	const mesh = new THREE.Mesh(new THREE.PlaneGeometry(book.size[0], book.size[1]), material);
	mesh.renderOrder = order;
	mesh.frustumCulled = false;
	return {
		mesh,
		book,
		show(t) {
			const frame = ((Math.floor(t * book.fps) % book.frames) + book.frames) % book.frames;
			const x = (frame % book.columns) * stride[0] + book.pad * book.scale;
			const y = Math.floor(frame / book.columns) * stride[1] + book.pad * book.scale;
			texture.offset.set(x / width, 1 - (y + h) / height);
		},
	};
}

export function sheetCard(sheets, name) {
	const main = card(sheets, name, 3);
	if (!main) return null;
	const glow = main.book.glow ? card(sheets, main.book.glow, 2) : null;
	const cards = glow ? [glow, main] : [main];
	const group = new THREE.Group();
	for (const c of cards) group.add(c.mesh);
	const right = new THREE.Vector3();
	const up = new THREE.Vector3();
	return {
		group,
		// Shows the frame of time t for an effect whose origin is `origin`.
		update(t, origin, camera) {
			right.setFromMatrixColumn(camera.matrixWorld, 0);
			up.setFromMatrixColumn(camera.matrixWorld, 1);
			for (const c of cards) {
				c.mesh.position.copy(origin).addScaledVector(right, c.book.offset[0]).addScaledVector(up, c.book.offset[1]);
				c.mesh.quaternion.copy(camera.quaternion);
				c.show(t);
			}
		},
	};
}
