#!/usr/bin/env python3
"""Paints the dialogue's portrait art into art/ui/portraits, pre-scaled by PAINT (src/shared/Portraits.json records
the crops and ids that src/client/Battle/UiKit reads):

- `emblem_<name>.png`: the things' pixel emblems that the dialogue's portrait shows when no character speaks (a sign, a
  chest, the goblins' cache, a sparkle, the anvil, the guild board, the lectern's book, a speech bubble).
- `bust_<name>.png`: each drawn bust (art/sprites/<name>/<name>_bust.png) or, where there is none, a placeholder
  (art/ui/busts/<name>.png).

    python3 tools/portrait_crops.py
"""
from __future__ import annotations

import shutil
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
ART = ROOT / "art/sprites"
PORTRAIT_ART = ROOT / "art/ui/portraits"
PLACEHOLDERS = ROOT / "art/ui/busts"
# Image pixels an art pixel of the uploaded portrait art (the UI art's own, UiKit.PAINT).
PAINT = 3
# A drawn bust's side in art pixels: 46 (drawn at 4 screen pixels an art pixel at 1080 rows) or 60 (at 3, the field
# sprites' own density).
DRAWN_BUSTS = (46, 60)


def drawn_source(name: str) -> Path | None:
    """The drawn bust of character or speaker `name` (art/sprites/<name>/<name>_bust.png) first, else this tool's
    placeholder (art/ui/busts/<name>.png), else None."""
    for path in (ART / name / f"{name}_bust.png", PLACEHOLDERS / f"{name}.png"):
        if path.exists():
            return path
    return None


def drawn(name: str) -> list[int] | None:
    """Scales `name`'s drawn bust (drawn_source) into art/ui/portraits/bust_<name>.png and gives its size in art
    pixels, or None without one."""
    source = drawn_source(name)
    if not source:
        return None
    image = Image.open(source).convert("RGBA")
    if image.width != image.height or image.width not in DRAWN_BUSTS:
        raise SystemExit(f"{source}: a drawn bust is square, one of {DRAWN_BUSTS} art pixels a side at 1x")
    side = image.width
    PORTRAIT_ART.mkdir(parents=True, exist_ok=True)
    image.resize((side * PAINT, side * PAINT), Image.NEAREST).save(PORTRAIT_ART / f"bust_{name}.png")
    return [side, side]


# The emblems' fills, lit from the upper left; each grid is ringed with a 1-pixel ink outline (outlined()), as the
# command icons are (tools/ui/paint_ui.py). "." is clear.
FILL = {
    "W": (252, 252, 248),  # white
    "H": (255, 244, 200),  # gold or paper highlight
    "G": (246, 214, 130),  # gold
    "g": (196, 150, 72),  # gold shade
    "w": (240, 204, 146),  # light wood
    "d": (196, 146, 88),  # wood shade
    "D": (128, 86, 50),  # dark wood, a carved line, a seam
    "L": (196, 204, 222),  # steel
    "I": (128, 136, 156),  # iron
    "i": (84, 90, 110),  # iron shade
    "P": (246, 234, 206),  # paper, cream
    "p": (204, 184, 140),  # paper shade, a written line
    "R": (214, 78, 72),  # red: a pin, a book's cover, a cord
    "r": (148, 48, 50),  # red shade
    "S": (214, 184, 130),  # sacking
    "s": (164, 128, 82),  # sacking shade
    "V": (150, 204, 112),  # grass
    "v": (92, 146, 74),  # grass shade
    "K": (62, 50, 44),  # ink: the speech bubble's dots
}
OUTLINE = (20, 14, 10)

EMBLEMS = {
    # A signpost: an arrow board with carved lines on its post, in a tuft of grass (signs, and a talk part that reads).
    "sign": [
        "..................",
        "wwwwwwwwwwwwww....",
        "wHHHHHHHHHHHHHw...",
        "wwDDDDwwDDDDDwww..",
        "wwwwwwwwwwwwwwwww.",
        "wwDDDwwDDDDDDwdd..",
        "ddddddddddddddd...",
        "dddddddddddddd....",
        "......wwd.........",
        "......wwd.........",
        "......wwd.........",
        "......wwd.........",
        "......wwd.........",
        "......wwd.........",
        "......wwd.........",
        "......wwd.........",
        "......wwd.........",
        "...vvVVwwdVVvv....",
    ],
    # A chest: an arched lid, gold bands and a lock (chests).
    "chest": [
        "..................",
        "..................",
        "....wwwwwwwwww....",
        "..wwHHHHHHHHHHww..",
        ".wGwwwwwwwwwwwwGw.",
        "wwGwwwwwwwwwwwwGww",
        "wdGddddddddddddGdw",
        "DDGDDDDDGGDDDDDGDD",
        "wwGwwwwgGGgwwwwGww",
        "wwGwwwwgDDgwwwwGww",
        "wwGwwwwwggwwwwwGww",
        "wwGwwwwwwwwwwwwGww",
        "wwGDDDDDDDDDDDDGww",
        "wwGwwwwwwwwwwwwGww",
        "wwGwwwwwwwwwwwwGww",
        "ddgddddddddddddgdd",
        "ddgddddddddddddgdd",
        "..................",
    ],
    # A sack tied with a red cord (pickups: the goblins' cache).
    "sack": [
        "..................",
        "........ss........",
        ".......sSSs.......",
        "........SS........",
        ".......rRRr.......",
        "......SSSSSs......",
        ".....SSHSSSSs.....",
        "....SSHHSSSSSs....",
        "...SSHHSSSSSSSs...",
        "..SSHSSSSSSSSSSs..",
        "..SSSSSSSSSSSSSs..",
        ".SSSSSSsSSSSSSSss.",
        ".SSSSSSSsSSSSSSss.",
        ".SSSSSSSSSSSSSsss.",
        ".sSSSSSSSSSSSSsss.",
        "..ssSSSSSSSSSssss.",
        "...ssssssssssss...",
        "..................",
    ],
    # A four-point glint with two small ones (sparkles).
    "sparkle": [
        "..................",
        "........W.....H...",
        "........W....HWH..",
        "........H.....H...",
        ".......GHG........",
        ".......GWG........",
        "......GHWHG.......",
        ".....GHWWWHG......",
        "WHGGGHWWWWWHGGGHW.",
        ".....gGWWWGg......",
        "......gGWGg.......",
        ".......gGg........",
        "...G...gGg........",
        "..GWG...g.........",
        "...G....g.........",
        "........g.........",
        "..................",
        "..................",
    ],
    # An anvil with two sparks (the forge).
    "anvil": [
        "..................",
        "...G.......H......",
        "..GWG.....HWH.....",
        "...G.......H......",
        "..................",
        ".....WWWWWWWWWWW..",
        "LLLLLLLLLLLLLLLLL.",
        ".IILLLLLLLLLLLLLi.",
        "...IIIIIIIIIIIii..",
        ".......IIIi.......",
        ".......IIIi.......",
        "......IIIIii......",
        ".....IIIIIIii.....",
        "...IIIIIIIIIIii...",
        "...iiiiiiiiiiii...",
        "..................",
        "..................",
        "..................",
    ],
    # A notice board with two pinned papers (the guild board).
    "board": [
        "..................",
        "wwwwwwwwwwwwwwwwww",
        "wDDDDDDDDDDDDDDDDd",
        "wDPPRPPDDDDDDDDDDd",
        "wDPpppPDDPPPRPPPDd",
        "wDPPPPPDDPpppppPDd",
        "wDPpppPDDPPPPPPPDd",
        "wDPPPPPDDPpppppPDd",
        "wDPpppPDDPPPPPPPDd",
        "wDPPPPPDDPpppPPPDd",
        "wDDDDDDDDPPPPPPPDd",
        "wDDDDDDDDDDDDDDDDd",
        "wddddddddddddddddd",
        "..wd..........wd..",
        "..wd..........wd..",
        "..wd..........wd..",
        "..wd..........wd..",
        "..................",
    ],
    # An open book on a stand (the lectern, and the story's pages).
    "book": [
        "..................",
        "..................",
        "..................",
        "..PPPPPP..PPPPPP..",
        ".PPPPPPPPpPPPPPPPP",
        ".PppppPPPpPPPppppP",
        ".PPPPPPPPpPPPPPPPP",
        ".PpppppPPpPPpppppP",
        ".PPPPPPPPpPPPPPPPP",
        ".PppppPPPpPPPppppP",
        ".PPPPPPPPpPPPPPPPP",
        "RRRRRRRRRpRRRRRRRR",
        ".rrrrrrrrrrrrrrrr.",
        ".......wwd........",
        ".......wwd........",
        ".......wwd........",
        ".....wwwwdd.......",
        "..................",
    ],
    # A speech bubble (a talk part with no character of its own).
    "speech": [
        "..................",
        "..................",
        "..................",
        "...PPPPPPPPPPPP...",
        "..PPHHHHHHHHHPPP..",
        ".PPHPPPPPPPPPPPPp.",
        ".PPPPPPPPPPPPPPPp.",
        ".PPPKKPPKKPPKKPPp.",
        ".PPPKKPPKKPPKKPPp.",
        ".PPPPPPPPPPPPPPPp.",
        "..PPPPPPPPPPPPpp..",
        "...pppPPppppppp...",
        ".....pPp..........",
        "....pp............",
        "..................",
        "..................",
        "..................",
        "..................",
    ],
}
def outlined(rows: list[str]) -> Image.Image:
    """A fill grid with a full 1-pixel ink outline round it (the fill's 8-neighbour ring): one pixel larger than the
    grid on every side."""
    h, w = len(rows), len(rows[0])
    assert all(len(row) == w for row in rows), [len(row) for row in rows]
    data = np.zeros((h + 2, w + 2, 4), dtype=np.uint8)
    mask = np.zeros((h + 2, w + 2), dtype=bool)
    for y, row in enumerate(rows):
        for x, ch in enumerate(row):
            if ch != ".":
                data[y + 1, x + 1] = FILL[ch] + (255,)
                mask[y + 1, x + 1] = True
    ring = np.zeros_like(mask)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            ring |= np.roll(np.roll(mask, dy, 0), dx, 1)
    data[ring & ~mask] = OUTLINE + (255,)
    return Image.fromarray(data)


def paint_emblems() -> dict:
    """Paints each emblem into art/ui/portraits/emblem_<name>.png, pre-scaled by PAINT; gives { name: [w, h] } in art
    pixels."""
    PORTRAIT_ART.mkdir(parents=True, exist_ok=True)
    sizes = {}
    for name, rows in EMBLEMS.items():
        image = outlined(rows)
        image.resize((image.width * PAINT, image.height * PAINT), Image.NEAREST).save(PORTRAIT_ART / f"emblem_{name}.png")
        sizes[name] = [image.width, image.height]
    return sizes


def main() -> int:
    if PORTRAIT_ART.exists():
        shutil.rmtree(PORTRAIT_ART)
    paint_emblems()
    delivered = {path.parent.name for path in ART.glob("*/*_bust.png")}
    for name in sorted(delivered | {path.stem for path in PLACEHOLDERS.glob("*.png")}):
        drawn(name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
