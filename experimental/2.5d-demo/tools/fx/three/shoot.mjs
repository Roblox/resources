#!/usr/bin/env node
// Draws the effects demo through the installed Chrome, headless, and saves PNGs: captures to check by eye,
// and the frames of each flipbook for tools/fx/flipbooks.py.
//
//   node shoot.mjs --times 0,0.4 [--view game|close] [--mode source|baked] [--size 1280x800] [--out out]
//   node shoot.mjs --every 0.1           every 0.1 s over one period of the lamp
//   node shoot.mjs --bake all            every book in src/books.js (or --bake NAME[,NAME])
//
// It serves the repository root itself (the page reads src/shared/, tools/fx/pixel.json and art/fx/) and
// prints the page's errors. A capture goes to <out>/<view>_<mode>_<time>.png. --bake writes each book's
// frames (000.png and up, and a loop's span end as end.png) and its book.json into out/bake/<name>/.
// Chrome is --chrome PATH, else the CHROME environment variable, else Google Chrome or Chromium where it installs
// on macOS, Windows or Linux.
import fs from "node:fs";
import http from "node:http";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import puppeteer from "puppeteer-core";
import { BOOKS } from "./src/books.js";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, "../../..");
const TYPES = { ".html": "text/html", ".js": "text/javascript", ".mjs": "text/javascript", ".json": "application/json", ".png": "image/png", ".luau": "text/plain" };

const args = Object.fromEntries(
	process.argv.slice(2).reduce((pairs, word, i, all) => (word.startsWith("--") ? [...pairs, [word.slice(2), all[i + 1]]] : pairs), [])
);
const framing = args.view ?? "game";
const mode = args.mode ?? "baked";
const size = args.size ?? "1280x800";
const out = path.resolve(HERE, args.out ?? "out");
fs.mkdirSync(out, { recursive: true });

function findChrome() {
	const given = args.chrome ?? process.env.CHROME;
	if (given) return fs.existsSync(given) ? given : null;
	const onPath = (names) =>
		(process.env.PATH ?? "").split(path.delimiter).flatMap((dir) => names.map((name) => path.join(dir, name)));
	const places = {
		darwin: [
			"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
			"/Applications/Chromium.app/Contents/MacOS/Chromium",
		],
		win32: [process.env.PROGRAMFILES, process.env["PROGRAMFILES(X86)"], process.env.LOCALAPPDATA]
			.filter(Boolean)
			.map((dir) => path.join(dir, "Google", "Chrome", "Application", "chrome.exe")),
		linux: onPath(["google-chrome", "google-chrome-stable", "chromium", "chromium-browser"]),
	}[process.platform] ?? [];
	return places.find((place) => fs.existsSync(place)) ?? null;
}
const CHROME = findChrome();
if (!CHROME) {
	console.error("shoot: no Chrome found; install Google Chrome, or pass --chrome PATH or set CHROME to its executable");
	process.exit(1);
}

// Chrome on this Mac can hang on exit, so everything runs under a deadline and Chrome is killed after.
const deadline = setTimeout(() => {
	console.error("shoot: timed out");
	process.exit(2);
}, Number(args.timeout ?? 120) * 1000);

const server = http.createServer((req, res) => {
	const file = path.join(ROOT, decodeURIComponent(new URL(req.url, "http://x").pathname));
	if (!file.startsWith(ROOT) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) {
		res.writeHead(404).end();
		return;
	}
	res.writeHead(200, { "content-type": TYPES[path.extname(file)] ?? "application/octet-stream" });
	fs.createReadStream(file).pipe(res);
});
await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
const port = server.address().port;

// One book's frames and record, from the page's bake mode.
async function bake(page, name) {
	const dir = path.join(HERE, "out", "bake", name);
	fs.rmSync(dir, { recursive: true, force: true });
	fs.mkdirSync(dir, { recursive: true });
	await page.goto(`http://127.0.0.1:${port}/tools/fx/three/index.html?bake=${name}`, { waitUntil: "networkidle0" });
	await page.waitForFunction("window.fxReady === true", { timeout: 30000 });
	const { record, count } = await page.evaluate(() => ({ record: window.fx.record, count: window.fx.count }));
	for (let i = 0; i < count; i++) {
		const png = await page.evaluate((i) => window.fx.draw(i), i);
		const file = i < record.frames ? `${String(i).padStart(3, "0")}.png` : "end.png";
		fs.writeFileSync(path.join(dir, file), Buffer.from(png.split(",")[1], "base64"));
	}
	fs.writeFileSync(path.join(dir, "book.json"), JSON.stringify(record, null, 1) + "\n");
	console.log(`${name}: ${record.frames} frames of ${record.pixels.join(" x ")} art pixels, each art pixel ${record.supersample} x ${record.supersample}`);
}

const profile = fs.mkdtempSync(path.join(os.tmpdir(), "fx-chrome-"));
const browser = await puppeteer.launch({
	executablePath: CHROME,
	headless: true,
	userDataDir: profile,
	args: ["--use-mock-keychain", "--password-store=basic", "--no-first-run", "--no-default-browser-check", "--ignore-gpu-blocklist", "--enable-gpu"],
});
let failed = false;
try {
	const page = await browser.newPage();
	const [w, h] = size.split("x").map(Number);
	await page.setViewport({ width: w, height: h, deviceScaleFactor: 1 });
	page.on("console", (m) => {
		if (m.type() !== "error" && m.type() !== "warning") return;
		console.log(`page ${m.type()}: ${m.text()}`);
		// A shader that does not compile only logs an error; a bake with it would hold empty frames.
		if (args.bake && m.type() === "error") failed = true;
	});
	page.on("response", (r) => {
		if (r.status() >= 400) console.log(`page ${r.status()}: ${r.url()}`);
	});
	page.on("pageerror", (e) => {
		failed = true;
		console.log(`page error: ${e.message}`);
	});
	if (args.bake) {
		const names = args.bake === "all" ? Object.keys(BOOKS) : args.bake.split(",");
		for (const name of names) await bake(page, name);
		throw { done: true };
	}
	await page.goto(`http://127.0.0.1:${port}/tools/fx/three/index.html?capture&view=${framing}&mode=${mode}&size=${size}`, { waitUntil: "networkidle0" });
	await page.waitForFunction("window.fxReady === true", { timeout: 30000 });
	let times = (args.times ?? "0").split(",").filter(Boolean).map(Number);
	if (args.every) {
		const period = await page.evaluate(() => window.fx.period);
		times = [];
		for (let t = 0; t < period - 1e-6; t += Number(args.every)) times.push(Number(t.toFixed(3)));
	}
	for (const t of times) {
		await page.evaluate((time, v, m) => window.fx.show(time, v, m), t, framing, mode);
		const file = path.join(out, `${framing}_${mode}_${t.toFixed(3)}.png`);
		await page.screenshot({ path: file });
		console.log(file);
	}
} catch (e) {
	if (!e.done) {
		failed = true;
		console.error(`shoot: ${e.message}`);
	}
} finally {
	const chrome = browser.process();
	await Promise.race([browser.close(), new Promise((r) => setTimeout(r, 3000))]);
	if (chrome && chrome.exitCode === null) chrome.kill("SIGKILL");
	fs.rmSync(profile, { recursive: true, force: true });
	server.close();
	clearTimeout(deadline);
}
process.exit(failed ? 1 : 0);
