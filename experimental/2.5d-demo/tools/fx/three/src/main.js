import * as THREE from "three";
import { EffectComposer } from "three/addons/postprocessing/EffectComposer.js";
import { OutputPass } from "three/addons/postprocessing/OutputPass.js";
import { RenderPass } from "three/addons/postprocessing/RenderPass.js";
import { UnrealBloomPass } from "three/addons/postprocessing/UnrealBloomPass.js";
import { BOOKS } from "./books.js";
import { createLamp } from "./effects/lamp.js";
import { loadSheets, sheetCard } from "./sheets.js";
import { createStage } from "./stage.js";
import { cameraAxes, faceCamera } from "./view.js";

// The game's effects in three.js, under the field camera of src/shared/ViewConfig.json. Each effect is a
// function of its own time, so that shoot.mjs can capture any frame (?capture) or bake a book (?bake=NAME).
// "Source" draws the effects. "Baked" draws the packed sheets (art/fx, src/shared/FxArt.json) as the game
// plays them.

const ROOT = new URL("../../../", location.href);
const query = new URLSearchParams(location.search);
const BAKE = query.get("bake");
const CAPTURE = query.has("capture");

const load = async (path) => (await fetch(new URL(path, ROOT))).json();
const ctx = { view: await load("src/shared/ViewConfig.json"), pixel: await load("tools/fx/pixel.json") };

const canvas = document.getElementById("view");
const renderer = new THREE.WebGLRenderer({ canvas, antialias: !BAKE, alpha: true, powerPreference: "high-performance" });

if (BAKE) {
	// draw(i) returns the canvas's own pixels, with alpha; a screenshot would add the page behind them.
	const { startBake } = await import("./bake.js");
	const bake = startBake(BAKE, { renderer, ctx });
	document.body.classList.add("capture");
	window.fx = {
		record: bake.record,
		count: bake.count,
		draw(i) {
			bake.draw(i);
			return canvas.toDataURL("image/png");
		},
	};
	window.fxReady = true;
} else {
	await startDemo();
}

async function startDemo() {
	renderer.setPixelRatio(CAPTURE ? 1 : Math.min(window.devicePixelRatio, 2));
	renderer.toneMapping = THREE.NeutralToneMapping;
	const scene = new THREE.Scene();
	scene.background = new THREE.Color(0x0a0f1c);
	// Fog counts from the camera, so it starts past the field camera's distance.
	scene.fog = new THREE.Fog(0x0a0f1c, ctx.view.distance + 30, ctx.view.distance + 110);
	const stage = createStage(scene, ctx.pixel);
	const sheets = await loadSheets(ROOT);
	const lamps = stage.lamps.map((lamp, i) => {
		const source = createLamp(ctx, BOOKS.lamp_flame.options);
		source.root.position.copy(lamp.burner);
		scene.add(source.root);
		const baked = sheetCard(sheets, "lamp_flame");
		if (baked) scene.add(baked.group);
		// The game starts each loop at a random frame, so that no two lamps flicker together.
		return { ...lamp, source, baked, phase: i * 0.37 };
	});
	const period = BOOKS.lamp_flame.span[1] - BOOKS.lamp_flame.span[0];

	const camera = new THREE.PerspectiveCamera(ctx.view.fieldOfView, 1, 0.5, 600);
	const { back } = cameraAxes(ctx.view);
	// The game camera looks lookHeight above the character's feet; the close-up looks at the middle lamp.
	const feet = new THREE.Vector3(0, 0, 3);
	const FRAMINGS = {
		game: { label: "Game camera 1:1", focus: feet.clone().setY(ctx.view.lookHeight), distance: ctx.view.distance },
		close: { label: "Close-up", focus: lamps[1].burner.clone().setY(lamps[1].burner.y + 0.3), distance: 7 },
	};
	let framing = query.get("view") ?? "game";
	let mode = query.get("mode") ?? (lamps[0].baked ? "baked" : "source");

	const composer = new EffectComposer(renderer);
	composer.addPass(new RenderPass(scene, camera));
	const bloom = new UnrealBloomPass(new THREE.Vector2(1, 1), 0.7, 0.45, 0.8);
	composer.addPass(bloom);
	composer.addPass(new OutputPass());

	function renderAt(t) {
		const { focus, distance } = FRAMINGS[framing];
		camera.position.copy(focus).addScaledVector(back, distance);
		camera.lookAt(focus);
		camera.updateMatrixWorld();
		for (const lamp of lamps) {
			const time = t + lamp.phase;
			lamp.source.update(time);
			lamp.source.root.visible = mode === "source" || !lamp.baked;
			if (lamp.baked) {
				lamp.baked.group.visible = mode === "baked";
				lamp.baked.update(time, lamp.burner, camera);
			}
			lamp.light.intensity = stage.lightStrength * lamp.source.strength(time);
		}
		faceCamera(scene, camera);
		composer.render();
	}

	function resize(width, height) {
		renderer.setSize(width, height, false);
		composer.setSize(width, height);
		bloom.resolution.set(width, height);
		camera.aspect = width / height;
		camera.updateProjectionMatrix();
	}

	if (CAPTURE) {
		const [w, h] = (query.get("size") ?? "1280x800").split("x").map(Number);
		resize(w, h);
		document.body.classList.add("capture");
		window.fx = {
			period,
			show(t, view, drawn) {
				if (view) framing = view;
				if (drawn) mode = drawn;
				renderAt(t);
				return true;
			},
		};
		window.fxReady = true;
		return;
	}

	const modeButton = document.getElementById("mode");
	const framingButton = document.getElementById("framing");
	const slowButton = document.getElementById("slow");
	const label = () => {
		modeButton.textContent = mode === "baked" ? "Baked sheets" : "Source effect";
		modeButton.disabled = !lamps[0].baked;
		framingButton.textContent = FRAMINGS[framing].label;
	};
	modeButton.onclick = () => {
		mode = mode === "baked" ? "source" : "baked";
		label();
	};
	framingButton.onclick = () => {
		framing = framing === "game" ? "close" : "game";
		label();
	};
	let speed = 1;
	slowButton.onclick = () => {
		speed = speed === 1 ? 0.25 : 1;
		slowButton.classList.toggle("on", speed !== 1);
	};
	let paused = false;
	window.addEventListener("keydown", (e) => {
		if (e.key === " ") paused = !paused;
	});
	label();

	const fit = () => resize(window.innerWidth, window.innerHeight);
	window.addEventListener("resize", fit);
	fit();
	let clock = 0;
	let last = performance.now();
	renderer.setAnimationLoop((now) => {
		if (!paused) clock += (Math.min(now - last, 50) / 1000) * speed;
		last = now;
		renderAt(clock);
	});
}
