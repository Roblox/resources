#!/usr/bin/env python3
"""Builds every art file that a generator in tools/ makes, so those files stay out of git (.gitignore lists them).

    python3 tools/build_art.py              # paints them all into art/
    python3 tools/build_art.py --out DIR    # into DIR/art/... instead, for a comparison
    python3 tools/build_art.py --check      # paints them into a scratch folder and compares with art/generated.json

Each step runs in a scratch copy of the repo (tools/, art/, src/) holding the committed sources and the outputs of the
steps before it, and only that step's listed outputs are copied back, so no generator rewrites a committed file (the
painters also rewrite records such as cards.json, tiles.json and src/shared/Portraits.json, which stay as committed).
art/generated.json records each output's pixels (sha256 of the decoded RGBA image; of the bytes for an .ase), as the
uploaded asset was made from them; tools/build_art.py --record writes it again after a generator changes on purpose.
Needs Python 3 with Pillow and numpy. The effect sheets (art/fx) come from the three.js bake instead (tools/fx).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
RECORD = ROOT / "art" / "generated.json"
PY = sys.executable

KIT_WORLD = [
    "brick", "cobble", "creekbed", "flagstone", "grass", "grass_soft", "iron", "meadow", "meadow_soft", "path", "rock",
    "rockface", "roof", "roof_soft", "sand", "slab", "soil", "stone", "turf", "water", "wood",
]
MAPS = ("color", "normal", "rough")
SOFT_CARDS = ["bush", "fg_buttercups", "fg_clover", "fg_daisies", "fg_fern", "fg_grass", "fg_meadow", "fg_shrub",
              "grass_tuft"]
ATLASES = [
    "archer", "archer_battle", "baker_mara", "cleric", "cleric_battle", "farmer", "goblin_bow",
    "goblin_bow_battle", "goblin_club", "goblin_club_battle", "goblin_mage", "goblin_mage_battle", "guild_adventurer",
    "innkeeper", "scholar_rowan", "smith_garrick", "steward", "warrior", "warrior_battle", "wizard",
    "wizard_battle",
]
UI = ["arrow_gold", "badge_ally", "badge_foe", "band_select", "bracket", "cursor_hand", "cursor_hand_down",
      "frame_panel", "glow_soft", "icon_bow", "icon_defend", "icon_flee", "icon_potion", "icon_skill",
      "icon_staff", "icon_sword", "mark_ally", "mark_foe", "plate_banner"]
BUSTS = ["archer", "baker_mara", "cleric", "farmer", "guild_adventurer", "innkeeper", "scholar_rowan", "smith_garrick",
         "steward", "warrior", "wizard"]
EMBLEMS = ["anvil", "board", "book", "chest", "sack", "sign", "sparkle", "speech"]


def maps(folder: str, *names: str) -> list[str]:
    return [f"{folder}/{name}_{kind}.png" for name in names for kind in MAPS]


def soft_sigmas() -> list[tuple[list[str], list[str]]]:
    """soften_cards.py runs, one per sigma, from each twin's soft_sigma in cards.json."""
    cards = json.loads((ROOT / "art/kit/cards/cards.json").read_text())
    by_sigma: dict[float, list[str]] = {}
    for name in SOFT_CARDS:
        by_sigma.setdefault(cards[f"{name}_soft"]["soft_sigma"], []).append(name)
    return [
        (["tools/kit/soften_cards.py", *names, "--sigma", str(sigma)], [f"art/kit/cards/{n}_soft.png" for n in names])
        for sigma, names in sorted(by_sigma.items())
    ]


def steps() -> list[tuple[list[str], dict[str, str]]]:
    """(command, {output: where the command writes it}) in build order: a later step may read an earlier one's output."""
    same = lambda paths: {p: p for p in paths}  # noqa: E731
    out = [
        (["tools/paint_world.py", "out/world"], {p: p.replace("art/kit/", "out/world/") for p in maps("art/kit", *KIT_WORLD)}),
        (["tools/kit/paint_surfaces.py", "ashlar", "drystone", "--out", "out/surfaces"],
         {p: p.replace("art/kit/", "out/surfaces/") for p in maps("art/kit", "ashlar", "drystone")}),
        (["tools/kit/soften_surfaces.py", "drystone", "plaster"],
         same(maps("art/kit", "drystone_soft") + maps("art/kit", "plaster_soft"))),
        (["tools/kit/soften_surfaces.py", "drystone", "grass", "plaster", "--sigma", "0.5", "--contrast", "0.9",
          "--relief", "0.6", "--suffix", "_half"],
         same([f"art/kit/{n}_half_rough.png" for n in ("drystone", "grass", "plaster")])),
        *[(command, same(paths)) for command, paths in soft_sigmas()],
        (["tools/kit/paint_near.py", "--only", "fg_bushmass"],
         same([f"art/kit/cards/fg_bushmass_{v}{s}.png" for v in "abc" for s in ("", "_soft")])),
        (["tools/kit/paint_water.py"], same(["art/kit/cards/water_ripple.png"])),
        (["tools/ui/paint_ui.py"], same([f"art/ui/{name}.png" for name in UI])),
        (["tools/portrait_crops.py"],
         same([f"art/ui/portraits/bust_{n}.png" for n in BUSTS] + [f"art/ui/portraits/emblem_{n}.png" for n in EMBLEMS])),
        (["tools/sprites/atlas_sheets.py"],
         same([f"art/sprites/{n}/atlas/{n}_atlas{s}.png" for n in ATLASES for s in ("", "_n")])),
        (["tools/sprites/make_animated.py", "--cast"], same(["art/sprites/animated/cast.aseprite"])),
        (["tools/sprites/bake_light.py"], same([f"art/sprites/baked/party_baked_{i}.ase" for i in (1, 2)])),
    ]
    return out


def outputs() -> list[str]:
    return sorted(p for _, made in steps() for p in made)


def digest(path: Path) -> str:
    """The pixels' sha256 for a PNG (its metadata and compression aside), else the bytes'."""
    if path.suffix == ".png":
        image = Image.open(path).convert("RGBA")
        return hashlib.sha256(f"{image.width}x{image.height}:".encode() + image.tobytes()).hexdigest()
    return hashlib.sha256(path.read_bytes()).hexdigest()


def scratch_copy(dest: Path, built: Path) -> None:
    """The repo's sources, with the outputs built so far laid over them (and no stale copy of the rest)."""
    ignore = shutil.ignore_patterns("node_modules", "__pycache__", "*.rbxl", "*.rbxm")
    for folder in ("tools", "art", "src"):
        shutil.copytree(ROOT / folder, dest / folder, ignore=ignore)
    for rel in outputs():
        (dest / rel).unlink(missing_ok=True)
        if (built / rel).exists():
            (dest / rel).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(built / rel, dest / rel)


def build(target: Path, quiet: bool) -> int:
    for command, made in steps():
        with tempfile.TemporaryDirectory(prefix="build_art_") as tmp:
            work = Path(tmp)
            scratch_copy(work, target)
            print("$ python3 " + " ".join(command), flush=True)
            run = subprocess.run([PY, *command], cwd=work, capture_output=quiet, text=True)
            if run.returncode:
                if quiet:
                    sys.stderr.write(run.stdout + run.stderr)
                print(f"failed: {' '.join(command)}", file=sys.stderr)
                return 1
            for rel, src in made.items():
                if not (work / src).exists():
                    print(f"failed: {' '.join(command)} wrote no {src}", file=sys.stderr)
                    return 1
                (target / rel).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(work / src, target / rel)
    print(f"built {len(outputs())} files into {target / 'art'}")
    return 0


def compare(target: Path) -> int:
    record = json.loads(RECORD.read_text())["files"]
    bad = [rel for rel in outputs() if record.get(rel) != digest(target / rel)]
    for rel in bad:
        print(f"differs from art/generated.json: {rel}")
    print(f"{len(outputs()) - len(bad)} of {len(outputs())} match art/generated.json")
    return 1 if bad else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", type=Path, help="build into this folder instead of the repo")
    parser.add_argument("--check", action="store_true", help="build into a scratch folder and compare with the record")
    parser.add_argument("--record", action="store_true", help="write art/generated.json from the files in art/")
    parser.add_argument("--verbose", action="store_true", help="show the generators' output")
    args = parser.parse_args()
    if args.record:
        files = {rel: digest(ROOT / rel) for rel in outputs()}
        RECORD.write_text(json.dumps({
            "about": "The art files tools/build_art.py paints (not in git), and the sha256 of each one's decoded RGBA "
            "pixels (of the bytes for an .ase): what tools/build_art.py --check compares a fresh build with.",
            "files": files,
        }, indent=1, sort_keys=True) + "\n")
        print(f"recorded {len(files)} files")
        return 0
    if args.check:
        with tempfile.TemporaryDirectory(prefix="build_art_check_") as tmp:
            return build(Path(tmp), not args.verbose) or compare(Path(tmp))
    target = args.out.resolve() if args.out else ROOT
    return build(target, not args.verbose)


if __name__ == "__main__":
    raise SystemExit(main())
