#!/usr/bin/env python3
"""Hollowmere's seasons as colour maps over its palette ramps.

  python3 hollowmere_seasons.py [season ...]      default: every season below

For each season this writes <season>.rules.json, runs recolor.py on the outdoor pages, and
copies the other pages, the kit and the import settings unchanged, so that <season>/ is a
complete source set for a reimport. A season replaces a whole ramp with one of the same
length, so every shading step keeps its place; "mix" moves a ramp toward one colour.
"""
from __future__ import annotations

import json
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ART = HERE.parent
sys.path.insert(0, str(ART))
import palette  # noqa: E402

OUTDOOR = ["rpg-terrain.png", "rpg-wild.png", "rpg-village.png"]
COPIED = ["rpg-actors.png", "rpg-cave.png", "rpg-fx.png", "hollowmere.kit.json", "import-settings.json"]
# A page variant reaches every map that draws the page, so art that these maps draw keeps
# its summer pixels, even where an outdoor map draws it too.
INVARIANT = ["house", "cave"]

SEASONS = {
    "autumn": {
        "ramps": {
            "gr": ["#3a3820", "#575226", "#776c2c", "#978634", "#b39f42", "#cbb656", "#e0cd76"],
            "fg": ["#2f2b1b", "#423b21", "#584c28", "#6e5f30", "#88763a", "#a18e46"],
            "lf": ["#3e1913", "#612616", "#8a391a", "#b4521f", "#d67228", "#ec9a37", "#f7c65c"],
            "ld": ["#2f1612", "#472119", "#612d1e", "#7d3d23", "#9a532b", "#b56c34"],
            "mo": ["#3b2f18", "#53411d", "#6d5523", "#896c2a", "#a68737", "#c2a348"],
            "m": ["#3d3019", "#58461f", "#776027", "#987d31", "#b99c40"],
        },
    },
    "winter": {
        "ramps": {
            "gr": ["#5f6d88", "#8190ab", "#a3b1c8", "#c3cfe0", "#dbe3ef", "#edf2f8", "#fbfdff"],
            "fg": ["#55627d", "#7484a0", "#93a2bb", "#b3c0d4", "#ccd7e6", "#e1e8f2"],
            "lf": ["#22343a", "#2f4650", "#486069", "#6b858e", "#9fb4bf", "#d3dee8", "#f4f8fc"],
            "ld": ["#16282b", "#1f363a", "#2b474b", "#3c5c5f", "#577677", "#7d9798"],
            "mo": ["#2a3c3c", "#3a5050", "#506767", "#6c8484", "#94aaae", "#c5d3da"],
            "m": ["#2a3a38", "#3d514e", "#566c69", "#7a908f", "#a9bcbf"],
            "pn": ["#14292b", "#1c3c3c", "#26524d", "#346a60", "#4d8576"],
            "wa": ["#23324e", "#30486a", "#456589", "#6385a6", "#8fadc8", "#bcd3e4", "#e0edf6", "#f8fcff"],
        },
        "mix": {
            "dt": ("#6b7385", 0.3),
            "d": ("#6b7385", 0.25),
            "s": ("#dfe6f0", 0.45),
            "cbl": ("#9fb0cc", 0.12),
            "st": ("#9fb0cc", 0.12),
            "rk": ("#9fb0cc", 0.15),
        },
        "snow": ["#f7faff", "#dbe4f0"],
    },
    "spring": {
        "ramps": {
            "gr": ["#2b4a2c", "#3b6a36", "#539044", "#6fae4f", "#8fc75c", "#b3df74", "#dcf29a"],
            "lf": ["#1d4630", "#28603a", "#3a7d44", "#5a9a4f", "#e78fb0", "#f4b6cc", "#ffdbe7"],
        },
    },
}


def hexrgb(text):
    h = text.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def mix(a, b, t):
    a, b = hexrgb(a), hexrgb(b)
    return "#" + "".join(f"{round(x + (y - x) * t):02x}" for x, y in zip(a, b))


def keep_rects():
    """Page rectangles of every tile and slice that an INVARIANT map draws."""
    sys.path.insert(0, str(ART.parent / "maps"))
    import build  # noqa: E402

    kit = json.loads((ART / "out/hollowmere.kit.json").read_text())
    sheets = {s["file"]: s for s in kit["sheets"]}
    terrain = sheets["rpg-terrain.png"]
    size = terrain["grid"]["w"], terrain["grid"]["h"]
    tiles, slices = set(), set()
    for name in INVARIANT:
        b = build.BUILDERS[name]()
        for cells in b.cells.values():
            tiles.update(cells.values())
        for o in b.objects:
            slices.update(a for a in o["states"].values() if isinstance(a, str))
    for clip in terrain.get("clips", []):
        for cell in clip["cells"]:
            c, r = map(int, cell.split(":"))
            if (c, r) in tiles:
                tiles.update((c + dx, r + dy) for dx, dy in clip["shifts"])
    keep = {"rpg-terrain.png": [[c * size[0], r * size[1], *size] for c, r in sorted(tiles)]}
    for page in OUTDOOR[1:]:
        keep[page] = [s["rect"] for s in sheets[page].get("slices", []) if s["name"] in slices]
    return keep


def rules(spec, keep):
    table, owner = {}, {}
    for name, ramp in palette.RAMPS.items():
        new = spec["ramps"].get(name)
        assert new is None or len(new) == len(ramp), name
        for i, colour in enumerate(ramp):
            if new:
                value = new[i]
            elif name in spec.get("mix", {}):
                value = mix(colour, *spec["mix"][name])
            else:
                value = colour
            if colour in table and table[colour] != value:
                print(f"  note: {colour} is in ramps {owner[colour]} and {name}; {name} wins")
            table[colour], owner[colour] = value, name
    out = {"map": table, "near": 48, "pages": OUTDOOR, "keep": keep}
    if "snow" in spec:
        out["snow"] = {"pages": ["rpg-wild.png", "rpg-village.png"], "rows": spec["snow"]}
    return out


def main(argv):
    keep = keep_rects()
    print("kept:", {page: len(rects) for page, rects in keep.items()})
    for season in argv or list(SEASONS):
        target = HERE / season
        path = HERE / f"{season}.rules.json"
        path.write_text(json.dumps(rules(SEASONS[season], keep), indent=1) + "\n")
        subprocess.run([sys.executable, str(HERE / "recolor.py"), str(path), str(ART / "out"), str(target)],
                       check=True, stdout=subprocess.DEVNULL)
        for name in COPIED:
            shutil.copyfile(ART / "out" / name, target / name)
        print(season, flush=True)
        subprocess.run([sys.executable, str(HERE / "check_variant.py"), str(ART / "out"), str(target),
                        *OUTDOOR, *COPIED])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
