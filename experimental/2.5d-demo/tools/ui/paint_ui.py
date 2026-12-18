#!/usr/bin/env python3
"""Paints the battle UI's "gilded storybook" pieces into art/ui, at the
kit's pixel scale: near-opaque ink panels with a bevelled gold double rule and diamond rivets at the corners,
the chosen row's cream band, the skill-name plate with pointed ends, a white glove cursor (the classic JRPG
hand) with a gold cuff, and the same glove turned in the art to point down, the command and weakness icons
(light glyphs in a full ink outline, 14 art pixels square), the level up's gold arrow, the side badges (a plain diamond
for the party, a spiked one for foes: shape as well as colour, XAG 102) and the turn cards' smaller side marks, the
target's corner bracket and a soft glow. Each piece is drawn at 1 art pixel and saved
pre-scaled by SCALE with nearest-neighbour. art/ui/slices.json records each 9-slice piece's centre in
pixels of the saved image, for src/client/Battle/UiKit.

    python3 tools/ui/paint_ui.py
"""
from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "art/ui"
SCALE = 3

CLEAR = (0, 0, 0, 0)
INK_TOP = (16, 18, 30, 242)
INK_BOTTOM = (24, 24, 38, 242)
GOLD_HI = (240, 216, 150, 255)
GOLD = (206, 168, 96, 255)
GOLD_LO = (132, 96, 50, 255)
GOLD_DK = (58, 38, 18, 255)
CREAM = (246, 234, 206, 255)
CREAM_LO = (214, 194, 150, 255)
WHITE = (255, 255, 255, 255)
GREY = (196, 196, 204, 255)
OUTLINE = (20, 14, 10, 255)


def save(name: str, image: Image.Image) -> None:
    image.resize((image.width * SCALE, image.height * SCALE), Image.NEAREST).save(OUT / f"{name}.png")


def ink_fill(image: Image.Image, box: tuple[int, int, int, int]) -> None:
    x0, y0, x1, y1 = box
    pixels = image.load()
    for y in range(y0, y1 + 1):
        t = (y - y0) / max(1, y1 - y0)
        colour = tuple(int(a + (b - a) * t) for a, b in zip(INK_TOP, INK_BOTTOM))
        for x in range(x0, x1 + 1):
            pixels[x, y] = colour


def bevel_rule(draw: ImageDraw.ImageDraw, x0: int, y0: int, x1: int, y1: int) -> None:
    """A 2-pixel gold rule lit from the upper left: bright on the top and left, dark on the bottom and right."""
    draw.rectangle((x0, y0, x1, y1), outline=GOLD)
    draw.line((x0, y0, x1, y0), fill=GOLD_HI)
    draw.line((x0, y0, x0, y1), fill=GOLD_HI)
    draw.line((x0 + 1, y1, x1, y1), fill=GOLD_LO)
    draw.line((x1, y0 + 1, x1, y1), fill=GOLD_LO)
    draw.rectangle((x0 + 1, y0 + 1, x1 - 1, y1 - 1), outline=GOLD)


def rivet(draw: ImageDraw.ImageDraw, cx: int, cy: int) -> None:
    """A gold diamond, 7 pixels across, with a dark rim and a bright point."""
    draw.polygon([(cx, cy - 3), (cx + 3, cy), (cx, cy + 3), (cx - 3, cy)], fill=GOLD, outline=GOLD_DK)
    draw.point((cx - 1, cy - 1), fill=GOLD_HI)
    draw.point((cx, cy - 2), fill=GOLD_HI)


def panel(size: int = 48, corner: int = 14) -> tuple[Image.Image, int]:
    image = Image.new("RGBA", (size, size), CLEAR)
    draw = ImageDraw.Draw(image)
    last = size - 1
    draw.rectangle((0, 0, last, last), outline=GOLD_DK)
    ink_fill(image, (3, 3, last - 3, last - 3))
    bevel_rule(draw, 1, 1, last - 1, last - 1)
    draw.rectangle((4, 4, last - 4, last - 4), outline=GOLD_LO)
    for cx, cy in ((4, 4), (last - 4, 4), (4, last - 4), (last - 4, last - 4)):
        rivet(draw, cx, cy)
    # Filigree: short ticks running from each corner along the rule.
    for k in range(7, 12, 2):
        for x, y in ((k, 4), (last - k, 4), (k, last - 4), (last - k, last - 4), (4, k), (4, last - k), (last - 4, k), (last - 4, last - k)):
            draw.point((x, y), fill=GOLD)
    return image, corner


def band(width: int = 32, height: int = 14) -> tuple[Image.Image, int]:
    image = Image.new("RGBA", (width, height), CLEAR)
    pixels = image.load()
    for y in range(height):
        t = y / (height - 1)
        colour = tuple(int(a + (b - a) * t) for a, b in zip(CREAM, CREAM_LO))
        for x in range(width):
            edge = min(x, width - 1 - x)
            alpha = 255 if edge >= 4 else int(255 * (edge + 1) / 5)
            pixels[x, y] = colour[:3] + (alpha,)
    draw = ImageDraw.Draw(image)
    draw.line((4, 0, width - 5, 0), fill=GOLD_HI)
    draw.line((4, height - 1, width - 5, height - 1), fill=GOLD_LO)
    return image, 5


def plate(width: int = 48, height: int = 18) -> tuple[Image.Image, int]:
    """The skill name's plate: ink with gold rules top and bottom and pointed ends."""
    image = Image.new("RGBA", (width, height), CLEAR)
    draw = ImageDraw.Draw(image)
    mid, last, tip = height // 2, width - 1, 8
    outline = [(0, mid), (tip, 0), (last - tip, 0), (last, mid), (last - tip, height - 1), (tip, height - 1)]
    draw.polygon(outline, fill=INK_TOP, outline=GOLD_DK)
    inner = [(2, mid), (tip + 1, 2), (last - tip - 1, 2), (last - 2, mid), (last - tip - 1, height - 3), (tip + 1, height - 3)]
    draw.line(inner + [inner[0]], fill=GOLD, width=1)
    draw.line((tip + 1, 2, last - tip - 1, 2), fill=GOLD_HI)
    rivet(draw, 4, mid)
    rivet(draw, last - 4, mid)
    return image, tip + 3


# The glyphs: light fills that the ink outline rings whole (outlined()), so each reads on the navy panels and the dark
# weakness boxes. Each letter is a colour of GLYPH; "." is clear.
GLYPH = {
    "W": (252, 252, 248, 255),  # white
    "L": (196, 204, 222, 255),  # steel shade
    "G": (246, 214, 130, 255),  # gold
    "g": (196, 150, 72, 255),  # gold shade
    "H": (255, 244, 200, 255),  # gold or steel highlight
    "w": (240, 204, 146, 255),  # light wood
    "d": (196, 146, 88, 255),  # wood shade
    "s": (255, 246, 220, 255),  # cream (the bow's string)
    "B": (168, 222, 255, 255),  # pale blue
    "b": (104, 170, 236, 255),  # blue shade
    "R": (255, 132, 150, 255),  # potion pink
    "r": (214, 78, 104, 255),  # potion shade
    "C": (222, 238, 248, 255),  # glass
    "t": (238, 214, 172, 255),  # tan (the boot)
    "k": (176, 132, 92, 255),  # the boot's sole, a cork
    "Y": (255, 214, 120, 255),  # full gold (the target's brackets)
    "A": (96, 196, 230, 255),  # the party's blue (a turn card's side mark)
    "a": (190, 240, 255, 255),  # its light
    "E": (226, 82, 70, 255),  # the foes' red
    "e": (255, 170, 150, 255),  # its light
}


def outlined(rows: list[str]) -> Image.Image:
    """A fill grid drawn with a full 1-pixel ink outline round it (the fill's 8-neighbour ring): the image is one
    pixel larger than the grid on every side."""
    h, w = len(rows), len(rows[0])
    assert all(len(row) == w for row in rows), rows
    data = np.zeros((h + 2, w + 2, 4), dtype=np.uint8)
    mask = np.zeros((h + 2, w + 2), dtype=bool)
    for y, row in enumerate(rows):
        for x, ch in enumerate(row):
            if ch != ".":
                data[y + 1, x + 1] = GLYPH[ch]
                mask[y + 1, x + 1] = True
    ring = np.zeros_like(mask)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            ring |= np.roll(np.roll(mask, dy, 0), dx, 1)
    data[ring & ~mask] = OUTLINE
    return Image.fromarray(data)


# The glove, pointing right (20 x 13 with its outline): the thumb over the index finger, the curled fingers under it
# with steel lines between them, and a gold cuff at the wrist (the classic JRPG hand, crisply outlined).
GLOVE = [
    "....WWWW..........",
    "...WWWWWW.........",
    "gGHWWWWWWWWWWWWWWW",
    "gGHWWWWWWWWWWWWWWW",
    "gGHWWWWWWWLLLLLLL.",
    "gGHWWWWWWWWWW.....",
    "gGHWWWWWWWLLL.....",
    "gGHWWWWWWWWWW.....",
    "gGHWWWWWWWLLL.....",
    "gGHLWWWWWWWW......",
    "....LLLLLLL.......",
]


def glove() -> Image.Image:
    return outlined(GLOVE)


def turned(rows: list[str]) -> list[str]:
    """A fill grid turned a quarter clockwise, pixel for pixel."""
    return ["".join(row[x] for row in reversed(rows)) for x in range(len(rows[0]))]


def glove_down() -> Image.Image:
    """The glove pointing down (13 x 20 with its outline), turned in the art: a GUI image turned a quarter is
    resampled, its edges go grey and its outline vanishes on navy."""
    return outlined(turned(GLOVE))


# The command and weakness icons, 12 x 12 fills (14 x 14 art pixels with the outline), drawn at a whole step: 28
# units at scale 1 (ICON_MENU). Attack and Melee are the sword, Ranged the bow, Magic the staff, a skill with no type
# the star, an item the potion, Defend the shield, Flee the boot.
ICONS = {
    "sword": [
        "..........HW",
        ".........HWL",
        "........HWL.",
        ".......HWL..",
        "......HWL...",
        ".G...HWL....",
        "..G.HWL.....",
        "...GWL......",
        "...dGG......",
        "..dd..G.....",
        ".GG.........",
        "GG..........",
    ],
    "staff": [
        "........GBB.",
        ".......GBWBb",
        ".......BBBbb",
        "........Bbbg",
        ".......w.bg.",
        "......wd....",
        ".....wd.....",
        "....wd......",
        "...wd.......",
        "..wd........",
        ".wd.........",
        "wd..........",
    ],
    "skill": [
        ".....HG.....",
        ".....HG.....",
        ".G...HG...G.",
        "..GG.HG.GG..",
        "...GHHGGG...",
        "HHHHHWWGGGGG",
        "GGGGGWWggggg",
        "...GGGgGg...",
        "..GG.Gg.gg..",
        ".g...Gg...g.",
        ".....Gg.....",
        ".....Gg.....",
    ],
    "potion": [
        "....kkkk....",
        "....tttt....",
        ".....CC.....",
        ".....CC.....",
        "...CCCCCC...",
        "..CWCCCCCC..",
        ".CWCCCCCCCC.",
        ".RWRRRRRRRR.",
        ".RRRRRRRRRr.",
        ".RRRRRRRRrr.",
        "..RRRRRRrr..",
        "...rrrrrr...",
    ],
    "defend": [
        "GGGGGGGGGGGG",
        "GWWWWWBBBBBG",
        "GWWWWWBBBBBG",
        "GWWWWWBBBBBG",
        "GWWWWWBBBBBG",
        "GWWWWWBBBBbG",
        ".GWWWWBBBbG.",
        ".GWWWWBBBbG.",
        "..GWWWBBbG..",
        "...GWWBbG...",
        "....GWbG....",
        ".....GG.....",
    ],
    "flee": [
        "............",
        ".....tttt...",
        ".....tttt...",
        ".....tttt...",
        "WW...tttt...",
        ".....tttt...",
        "WWW..ttttt..",
        ".....tttttt.",
        "WW...ttttttt",
        ".....ttttttt",
        ".....kkkkkkk",
        "............",
    ],
}


def bow() -> list[str]:
    """The bow: a light wooden arc (its inner edge shaded) bent toward the upper right, and its cream string."""
    rows = [["."] * 12 for _ in range(12)]
    cx, cy, r = 3.34, 7.66, 7.06
    for y in range(12):
        for x in range(12):
            d = float(np.hypot(x - cx, y - cy))
            if x - y >= 0 and r - 0.75 <= d < r + 1.05:
                rows[y][x] = "d" if d < r + 0.15 else "w"
    for i in range(1, 11):
        rows[i][i] = "s"
    return ["".join(row) for row in rows]


# The gold arrow of a level up on the results board ("Lv 3 > 4"), 5 x 7 with its outline.
ARROW = ["G..", "GG.", "GGH", "GG.", "G.."]


def badge(spiked: bool) -> Image.Image:
    size = 15
    image = Image.new("RGBA", (size, size), CLEAR)
    draw = ImageDraw.Draw(image)
    c = size // 2
    fill = (226, 82, 70, 255) if spiked else (96, 196, 230, 255)
    light = (255, 170, 150, 255) if spiked else (190, 240, 255, 255)
    if spiked:
        for dx, dy in ((0, -7), (7, 0), (0, 7), (-7, 0)):
            draw.line((c, c, c + dx, c + dy), fill=OUTLINE, width=3)
        for dx, dy in ((5, -5), (5, 5), (-5, 5), (-5, -5)):
            draw.line((c, c, c + dx, c + dy), fill=OUTLINE, width=2)
            draw.line((c, c, c + dx, c + dy), fill=fill, width=1)
    draw.polygon([(c, c - 5), (c + 5, c), (c, c + 5), (c - 5, c)], fill=fill, outline=OUTLINE)
    draw.point((c - 1, c - 2), fill=light)
    draw.point((c, c - 3), fill=light)
    return image


# The target's upper-left corner bracket (12 x 12 with its outline): arms 2 art pixels thick in full gold, in a full ink
# outline, so it reads under the target's veil (a 1-pixel pale rule reads as a khaki hairline). The other
# corners turn it.
BRACKET = ["YYYYYYYYYY", "YYYYYYYYYY"] + ["YY........"] * 8


def bracket() -> Image.Image:
    return outlined(BRACKET)


# A turn card's side mark, 9 x 9 with its outline, tucked into the card's corner rivet: a plain diamond for the party, a
# four-point star for the foes (shape as well as colour, XAG 102). The 15-pixel badges cover 42 percent of a card; they
# stay for the goblin crest's icon.
MARK_ALLY = ["...A...", "..AaA..", ".AaAAA.", "AAAAAAA", ".AAAAA.", "..AAA..", "...A..."]
MARK_FOE = ["...E...", "...E...", "..EeE..", "EEEEEEE", "..EEE..", "...E...", "...E..."]


def glow() -> Image.Image:
    size = 64
    y, x = np.mgrid[0:size, 0:size]
    d = np.hypot(x - (size - 1) / 2, y - (size - 1) / 2) / (size / 2)
    alpha = np.clip(1 - d, 0, 1) ** 2
    data = np.zeros((size, size, 4), dtype=np.uint8)
    data[..., :3] = 255
    data[..., 3] = (alpha * 255).astype(np.uint8)
    return Image.fromarray(data)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    slices = {}
    for name, (image, inset) in {"frame_panel": panel(), "band_select": band(), "plate_banner": plate()}.items():
        save(name, image)
        w, h = image.size
        slices[name] = {"centre": [inset * SCALE, inset * SCALE, (w - inset) * SCALE, (h - inset) * SCALE]}
        if name == "band_select":
            slices[name]["centre"] = [inset * SCALE, 0, (w - inset) * SCALE, h * SCALE]
        if name == "plate_banner":
            slices[name]["centre"] = [inset * SCALE, 0, (w - inset) * SCALE, h * SCALE]
    save("cursor_hand", glove())
    save("cursor_hand_down", glove_down())
    save("mark_ally", outlined(MARK_ALLY))
    save("mark_foe", outlined(MARK_FOE))
    for name, rows in {**ICONS, "bow": bow()}.items():
        save(f"icon_{name}", outlined(rows))
    save("arrow_gold", outlined(ARROW))
    save("badge_ally", badge(False))
    save("badge_foe", badge(True))
    save("bracket", bracket())
    glow().save(OUT / "glow_soft.png")
    (OUT / "slices.json").write_text(json.dumps(slices, indent=1, sort_keys=True) + "\n")
    print(
        "wrote",
        sorted(slices),
        "cursor_hand cursor_hand_down badge_ally badge_foe mark_ally mark_foe bracket glow_soft arrow_gold",
        sorted(ICONS) + ["bow"],
    )


if __name__ == "__main__":
    main()
