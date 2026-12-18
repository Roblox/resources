#!/usr/bin/env python3
"""Writes each sprite character as an Aseprite file for Studio to import as one AnimatedImage
(art/sprites/<character>/animated/<character>.aseprite), from the lit sheets (art/sprites/<character>/quad), at the
art's own pixels (the x4 sheets read back one texel in four, checked to give the sheet again).

    python3 tools/sprites/make_animated.py [CHARACTER ...]
    python3 tools/sprites/make_animated.py --cast       every character in one file, art/sprites/animated/cast.aseprite

Field characters: a tag (an AnimatedImage track) for every clip and facing, "<clip>_<facing>", its frames timed at the
clip's fps in Sprites.json. RS without sheets of its own is LS mirrored, baked in, since an AnimationPlayer drives the
ImageLabel's rect and so cannot be flipped by it. Battle characters: one frame per battleQuad cell, named by tags
"cell_<row>_<column>" of one frame each, mirrored when BattlePoses mirrors the character; their poses are tracks
that BattleActors builds from those frames at run time (AnimatedImageService:AddAnimatedImageClipAsync).
Writes animated.json beside it: tracks, frame counts and the file's hash, for upload records. --cast puts every
character in one file, its tracks named "<character>.<track>", so the whole cast is one asset and one import (an import
keeps every tag as a track with its timing; frames are named frame1, frame2, ...).
"""
from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

from PIL import Image, ImageOps

sys.path.insert(0, str(Path(__file__).resolve().parent))
import aseprite  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
RECORD = ROOT / "src" / "shared" / "Sprites.json"
FACINGS = ("FR", "BK", "LS", "RS")


def native(character: str, sheet: str, scale: int, columns: int, rows: int, k: int) -> Image.Image:
    big = Image.open(ROOT / "art" / "sprites" / character / "quad" / f"{sheet}.png").convert("RGBA")
    cell = big.width // columns
    box = ((k % columns) * cell, (k // columns) * cell)
    crop = big.crop((*box, box[0] + cell, box[1] + cell))
    small = crop.resize((cell // scale, cell // scale), Image.NEAREST)
    if small.resize(crop.size, Image.NEAREST).tobytes() != crop.tobytes():
        raise SystemExit(f"{character}: {sheet} frame {k} is not a clean x{scale} of its art")
    return small


def field(name: str, character: dict) -> tuple[list, list]:
    quad = character["quad"]
    scale = quad.get("scale", 4)
    frames, tags = [], []
    for clip in sorted(quad["clips"]):
        info = quad["clips"][clip]
        fps = character["clips"][clip]["fps"]
        for facing in FACINGS:
            own = info["sheets"].get(facing)
            source = own or (info["sheets"].get("LS") if facing == "RS" else None)
            if not source:
                continue
            first = len(frames)
            for k in range(info["frames"]):
                image = native(name, source["color"], scale, info["columns"], info["rows"], k)
                frames.append((image if own else ImageOps.mirror(image), 1000 / fps))
            tags.append((f"{clip}_{facing}", first, len(frames) - 1))
    return frames, tags


def battle(name: str, character: dict) -> tuple[list, list]:
    quad = character["battleQuad"]
    # BattlePoses' mirror flips a whole sheet for its side; an AnimationPlayer cannot, so mirrored cells are baked.
    poses = json.loads((ROOT / "src" / "shared" / "BattlePoses.json").read_text())["characters"].get(name, {})
    mirror = poses.get("mirror") is True
    frames, tags, on_page = [], [], {}
    for cell in quad["cells"]:
        index = on_page.get(cell["page"], 0)
        on_page[cell["page"]] = index + 1
        page = quad["pages"][cell["page"] - 1]
        image = native(name, page["color"], quad.get("scale", 4), page["columns"], page["rows"], index)
        frames.append((ImageOps.mirror(image) if mirror else image, 100))
        tags.append((f"cell_{cell['row']}_{cell['column']}", len(frames) - 1, len(frames) - 1))
    return frames, tags


def save(out: Path, stem: str, frames: list, tags: list) -> None:
    out.mkdir(parents=True, exist_ok=True)
    path = out / f"{stem}.aseprite"
    aseprite.write(path, frames, tags)
    summary = aseprite.read_summary(path)
    assert summary["frames"] == len(frames) and summary["tags"] == tags and summary["cels"] == len(frames)
    meta = {"tracks": {t: [a, b] for t, a, b in tags}, "frames": len(frames), "size": list(frames[0][0].size),
            "sha256": hashlib.sha256(path.read_bytes()).hexdigest()[:16]}
    (out / "animated.json").write_text(json.dumps(meta, indent=1, sort_keys=True) + "\n")
    print(f"{stem}: {len(frames)} frames, {len(tags)} tracks, {frames[0][0].size}, {path.stat().st_size // 1024} KB")


def main() -> int:
    record = json.loads(RECORD.read_text())
    cast = "--cast" in sys.argv[1:]
    names = [a for a in sys.argv[1:] if a != "--cast"]
    names = names or [n for n, c in record["characters"].items() if c.get("quad") or c.get("battleQuad")]
    all_frames, all_tags = [], []
    for name in names:
        character = record["characters"][name]
        frames, tags = field(name, character) if character.get("quad") else battle(name, character)
        if cast:
            base = len(all_frames)
            all_frames += frames
            all_tags += [(f"{name}.{t}", a + base, b + base) for t, a, b in tags]
            continue
        save(ROOT / "art" / "sprites" / name / "animated", name, frames, tags)
    if cast:
        save(ROOT / "art" / "sprites" / "animated", "cast", all_frames, all_tags)
    return 0


if __name__ == "__main__":
    sys.exit(main())
