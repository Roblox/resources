#!/usr/bin/env python3
"""Bakes lighting into the party's field sprites, for the baked-light cave: each
frame lit five ways from its own normal map, so a flat billboard can look lit by a fire without lit quads. The
light is painted into the frames, as a pixel artist paints a lit variant.

    python3 tools/sprites/bake_light.py

Writes art/sprites/baked/party_baked_1.ase and _2.ase (FILES: two characters each, one AnimatedImage import each)
and baked.json beside them. Their tracks are "<character>.<clip>_<facing>_<light>" for every clip (idle, walk, run), facing (FR, BK, LS, RS: RS baked
as LS mirrored, its normals' X turned) and light (LIGHTS): dark (the cave's ambient only), fire_front, fire_back,
fire_left and fire_right (the fire on that side of the character as the camera sees it; back is a silhouette with a
warm rim). The .ase extension is the one Studio 0.748's Asset Manager imports.

Every light of one clip and facing has the same frames and times, so the game can fade one over another frame-locked.
Colours stay the art's: a pixel's colour times the light, in linear light, rounded back to 8 bits. The frames come
from the lit sheets (art/sprites/<character>/quad: colour and normal, x4), read one texel in four.
"""
from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import aseprite  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
SPRITES = json.loads((ROOT / "src" / "shared" / "Sprites.json").read_text())
OUT = ROOT / "art" / "sprites" / "baked"
PARTY = ("warrior", "cleric", "wizard", "archer")
# The light the lit quads get in the cave (areas/BakedLightCave.rbxm), so a baked sprite reads as its quad does
# under the same fire: the fire is the campfire PointLight's colour (255, 150, 70) in linear light, at the strength
# that matched the quads' captures (the warrior beside the fire and the archer at the back, within 39 of 765 summed over
# their mean colours); the ambient is the cave's, low and a little blue.
FIRE_COLOUR = (255, 150, 70)
FIRE_STRENGTH = 0.7
AMBIENT = np.array([0.08, 0.08, 0.104])
FACINGS = ("FR", "BK", "LS", "RS")


# The fire's light from each way round the character, in the normal maps' screen space (x right, y up, z toward the
# camera), a little from below (the fire is low). The game blends them by where the fire stands
# (src/client/BakedLight), so the light turns as the party walks round it. Front: the fire between the character
# and the camera, its face lit. Back: the fire behind it, its face in shade and only a warm rim round the silhouette.
# Left and right: one side lit and a rim on that edge. `rim` adds light where the normal turns away from the camera;
# `edges` paints a rim as a pixel artist does, on the silhouette's pixels whose neighbour that way (x right, y down in
# the image) is clear, and fainter one pixel in: warm light added over the colour, so it shows on the dark outline too.
EDGE_LIGHT = (0.55, 0.22)
LIGHTS = {
    "dark": None,
    "fire_front": {"dir": (0.0, -0.35, 1.0), "rim": 0.0, "edges": ()},
    "fire_back": {"dir": (0.0, -0.1, -1.0), "rim": 1.6, "edges": ((-1, 0), (1, 0), (0, -1))},
    "fire_left": {"dir": (-1.0, -0.25, 0.3), "rim": 0.5, "edges": ((-1, 0),)},
    "fire_right": {"dir": (1.0, -0.25, 0.3), "rim": 0.5, "edges": ((1, 0),)},
}


def light_dirs(facing: str) -> dict:
    return LIGHTS


def to_linear(c: np.ndarray) -> np.ndarray:
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def to_srgb(c: np.ndarray) -> np.ndarray:
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


FIRE = to_linear(np.array(FIRE_COLOUR) / 255) * FIRE_STRENGTH


def cells(path: Path, columns: int, frames: int, scale: int) -> list:
    """The sheet's frames at the art's own pixels (one texel in `scale`, from each block's middle)."""
    sheet = np.asarray(Image.open(path).convert("RGBA"), np.float64) / 255
    cell = sheet.shape[1] // columns
    out = []
    for k in range(frames):
        x, y = (k % columns) * cell, (k // columns) * cell
        block = sheet[y:y + cell, x:x + cell]
        out.append(block[scale // 2::scale, scale // 2::scale])
    return out


def edge_rim(solid: np.ndarray, edges) -> np.ndarray:
    """How much painted rim light each pixel takes: EDGE_LIGHT[0] where a neighbour along one of `edges` is clear,
    EDGE_LIGHT[1] one pixel further in."""
    def shifted(mask, dx, dy, k):
        out = np.zeros_like(mask)
        h, w = mask.shape
        xs, xd = (slice(0, w - k * dx), slice(k * dx, w)) if dx >= 0 else (slice(-k * dx, w), slice(0, w + k * dx))
        ys, yd = (slice(0, h - k * dy), slice(k * dy, h)) if dy >= 0 else (slice(-k * dy, h), slice(0, h + k * dy))
        out[yd, xd] = mask[ys, xs]
        return out
    rim = np.zeros(solid.shape)
    clear = ~solid
    for dx, dy in edges:
        # The neighbour at (x + dx, y + dy) is clear: shift the clear mask back by one (and by two for the inner pixel).
        outer = solid & shifted(clear, -dx, -dy, 1)
        inner = solid & ~outer & shifted(clear, -dx, -dy, 2)
        rim = np.maximum(rim, np.where(outer, EDGE_LIGHT[0], np.where(inner, EDGE_LIGHT[1], 0)))
    return rim


def lit(colour: np.ndarray, normal: np.ndarray, light) -> np.ndarray:
    albedo = to_linear(colour[..., :3])
    amount = np.broadcast_to(AMBIENT, albedo.shape).copy()
    if light is not None:
        n = normal[..., :3] * 2 - 1
        n /= np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-6)
        d = np.array(light["dir"]) / np.linalg.norm(light["dir"])
        lambert = np.clip((n * d).sum(axis=-1), 0, 1)
        # The rim: light on the edges that turn away from the camera, on the side the light comes from (any side for a
        # light from behind).
        side = d[:2] / max(np.linalg.norm(d[:2]), 1e-6) if abs(d[2]) < 0.9 else None
        edge = np.clip(1 - n[..., 2], 0, 1) ** 2
        toward = np.clip((n[..., :2] * side).sum(axis=-1), 0, 1) if side is not None else 1.0
        rim = light["rim"] * edge * toward
        amount = amount + FIRE * (lambert + rim)[..., None]
    painted = albedo * amount
    if light is not None and light["edges"]:
        painted = painted + FIRE * edge_rim(colour[..., 3] >= 0.5, light["edges"])[..., None]
    rgb = to_srgb(painted)
    out = np.concatenate([rgb, colour[..., 3:]], axis=-1)
    out[colour[..., 3] < 0.5] = 0
    return (out * 255).round().astype(np.uint8)


# The files, each one Asset Manager import: Studio 0.748 imports one file of all four (1040 frames, 240 tags) as an
# AnimatedImage with no clips, while 624 frames and 144 tags import whole, so the party goes in pairs.
FILES = {"party_baked_1": ("warrior", "cleric"), "party_baked_2": ("wizard", "archer")}


def bake(names) -> tuple:
    frames, tags = [], []
    for name in names:
        quad = SPRITES["characters"][name]["quad"]
        scale = quad.get("scale", 4)
        fps = {clip: SPRITES["characters"][name]["clips"][clip]["fps"] for clip in quad["clips"]}
        for clip in sorted(quad["clips"]):
            info = quad["clips"][clip]
            for facing in FACINGS:
                source = facing if facing in info["sheets"] else ("LS" if facing == "RS" else None)
                if source is None:
                    continue
                folder = ROOT / "art" / "sprites" / name / "quad"
                colours = cells(folder / f"{name}_{clip}_{source}.png", info["columns"], info["frames"], scale)
                normals = cells(folder / f"{name}_{clip}_{source}_n.png", info["columns"], info["frames"], scale)
                if facing == "RS" and source == "LS":
                    colours = [c[:, ::-1] for c in colours]
                    normals = [n[:, ::-1].copy() for n in normals]
                    for n in normals:
                        n[..., 0] = 1 - n[..., 0]
                for light, direction in light_dirs(facing).items():
                    first = len(frames)
                    for colour, normal in zip(colours, normals):
                        frames.append((Image.fromarray(lit(colour, normal, direction)), 1000 / fps[clip]))
                    tags.append((f"{name}.{clip}_{facing}_{light}", first, len(frames) - 1))
    return frames, tags


def main() -> int:
    OUT.mkdir(parents=True, exist_ok=True)
    meta = {"files": {}}
    first_file = None
    for stem, names in FILES.items():
        frames, tags = bake(names)
        path = OUT / f"{stem}.ase"
        aseprite.write(path, frames, tags)
        meta["files"][stem] = {"characters": list(names), "tracks": len(tags), "frames": len(frames),
                               "sha256": hashlib.sha256(path.read_bytes()).hexdigest()[:16], "id": 0}
        print(f"{path.relative_to(ROOT)}: {len(frames)} frames, {len(tags)} tracks, {path.stat().st_size // 1024} KB")
        first_file = first_file or (frames, tags, names[0])
    (OUT / "baked.json").write_text(json.dumps(meta, indent=1) + "\n")
    # A contact sheet of one walk's first frame in every facing (rows) under every light (columns), to judge by eye.
    frames, tags, name = first_file
    lights = list(LIGHTS)
    preview = Image.new("RGBA", (64 * len(lights), 64 * len(FACINGS)), (24, 22, 30, 255))
    starts = {t[0]: t[1] for t in tags}
    for row, facing in enumerate(FACINGS):
        for col, light in enumerate(lights):
            first = starts.get(f"{name}.walk_{facing}_{light}")
            if first is not None:
                preview.alpha_composite(frames[first][0], (64 * col, 64 * row))
    preview.resize((preview.width * 3, preview.height * 3), Image.NEAREST).save(OUT / "preview.png")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
