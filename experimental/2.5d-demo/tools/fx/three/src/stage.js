import * as THREE from "three";
import { rng } from "./rng.js";

// A night street to judge the effects on: pixel cobbles and a plaster wall, three iron street lamps along
// the wall, and a cool blue night light. The textures have one texel for each art pixel, shaded from the
// upper left, as the look's textures are. Each lamp's `burner` is the origin of its flame.
export function createStage(scene, { studsPerPixel }) {
	scene.add(new THREE.HemisphereLight(0x5a6ea8, 0x141018, 0.9));

	const cobbles = pixelTexture(Math.round(4 / studsPerPixel), paintCobbles);
	cobbles.repeat.set(30, 30);
	const ground = new THREE.Mesh(new THREE.PlaneGeometry(120, 120).rotateX(-Math.PI / 2), new THREE.MeshStandardMaterial({ map: cobbles, roughness: 0.9 }));
	scene.add(ground);

	const plaster = pixelTexture(Math.round(4 / studsPerPixel), paintWall);
	plaster.repeat.set(20, 5);
	const wall = new THREE.Mesh(new THREE.PlaneGeometry(80, 20), new THREE.MeshStandardMaterial({ map: plaster, roughness: 0.95 }));
	wall.position.set(0, 10, -10);
	scene.add(wall);

	const iron = new THREE.MeshStandardMaterial({ color: 0x1b1d24, roughness: 0.55, metalness: 0.45 });
	const glass = new THREE.MeshStandardMaterial({ color: 0xffd9a0, emissive: 0xff9a40, emissiveIntensity: 0.3, transparent: true, opacity: 0.16, depthWrite: false });
	const lamps = [-9, 0, 9].map((x) => {
		const post = lampPost(iron, glass);
		post.position.set(x, 0, -3.5);
		scene.add(post);
		const burner = new THREE.Vector3(x, 7.3, -3.5);
		const light = new THREE.PointLight(0xffa24c, 1, 18, 1.6);
		light.position.copy(burner).add(new THREE.Vector3(0, 0.3, 0));
		scene.add(light);
		return { burner, light };
	});
	return { lamps, lightStrength: 14 };
}

function pixelTexture(size, paint) {
	const canvas = document.createElement("canvas");
	canvas.width = canvas.height = size;
	paint(canvas.getContext("2d"), size);
	const texture = new THREE.CanvasTexture(canvas);
	texture.colorSpace = THREE.SRGBColorSpace;
	texture.wrapS = texture.wrapT = THREE.RepeatWrapping;
	texture.magFilter = THREE.NearestFilter;
	texture.minFilter = THREE.NearestMipmapLinearFilter;
	return texture;
}

const css = ([r, g, b]) => `rgb(${r}, ${g}, ${b})`;
const shade = ([r, g, b], k) => [r * k, g * k, b * k].map(Math.round);

// Stones in staggered rows, each with a light top and left edge and a dark bottom and right edge.
function paintCobbles(g, size) {
	const r = rng(3);
	g.fillStyle = css([28, 30, 40]);
	g.fillRect(0, 0, size, size);
	const rows = 5;
	const tall = size / rows;
	for (let row = 0; row < rows; row++) {
		const wide = size / 4;
		const shift = (row % 2) * (wide / 2);
		for (let k = -1; k < 4; k++) {
			const x = Math.round(k * wide + shift);
			const y = Math.round(row * tall);
			const base = shade([92, 100, 126], r.range(0.75, 1.1));
			const w = Math.round(wide) - 1;
			const h = Math.round(tall) - 1;
			g.fillStyle = css(base);
			g.fillRect(x + 1, y + 1, w - 1, h - 1);
			g.fillStyle = css(shade(base, 1.25));
			g.fillRect(x + 1, y + 1, w - 1, 1);
			g.fillRect(x + 1, y + 1, 1, h - 1);
			g.fillStyle = css(shade(base, 0.7));
			g.fillRect(x + 1, y + h - 1, w - 1, 1);
			g.fillRect(x + w - 1, y + 1, 1, h - 1);
		}
	}
}

// Speckled plaster.
function paintWall(g, size) {
	const r = rng(5);
	const base = [104, 98, 96];
	g.fillStyle = css(base);
	g.fillRect(0, 0, size, size);
	for (let i = 0; i < size * 3; i++) {
		g.fillStyle = css(shade(base, r.range(0.84, 1.1)));
		g.fillRect(Math.floor(r() * size), Math.floor(r() * size), 1, 1);
	}
}

// An iron post with a lantern head: a cage of four bars around a glass box, a cap and a burner.
function lampPost(iron, glass) {
	const post = new THREE.Group();
	const add = (geometry, material, x, y, z) => {
		const mesh = new THREE.Mesh(geometry, material);
		mesh.position.set(x, y, z);
		post.add(mesh);
		return mesh;
	};
	add(new THREE.CylinderGeometry(0.34, 0.4, 0.6, 12), iron, 0, 0.3, 0);
	add(new THREE.CylinderGeometry(0.12, 0.16, 6.3, 12), iron, 0, 3.75, 0);
	add(new THREE.CylinderGeometry(0.22, 0.22, 0.16, 12), iron, 0, 6.95, 0);
	add(new THREE.BoxGeometry(0.82, 0.08, 0.82), iron, 0, 7.06, 0);
	add(new THREE.CylinderGeometry(0.05, 0.06, 0.22, 8), iron, 0, 7.19, 0);
	for (const [x, z] of [[-0.38, -0.38], [0.38, -0.38], [-0.38, 0.38], [0.38, 0.38]]) add(new THREE.BoxGeometry(0.06, 1.16, 0.06), iron, x, 7.66, z);
	add(new THREE.BoxGeometry(0.96, 0.08, 0.96), iron, 0, 8.26, 0);
	add(new THREE.ConeGeometry(0.66, 0.5, 4).rotateY(Math.PI / 4), iron, 0, 8.55, 0);
	add(new THREE.SphereGeometry(0.08, 8, 6), iron, 0, 8.86, 0);
	add(new THREE.BoxGeometry(0.74, 1.12, 0.74), glass, 0, 7.66, 0).renderOrder = 1;
	return post;
}
