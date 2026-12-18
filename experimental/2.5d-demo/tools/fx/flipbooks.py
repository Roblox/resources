#!/usr/bin/env python3
"""Packs the effect books that tools/fx/three bakes into the sheets that the game plays, and writes their
previews and their record.

    node tools/fx/three/shoot.mjs --bake all
    python3 tools/fx/flipbooks.py [--only NAME ...]

Input: the frames and book.json of each book in tools/fx/three/out/bake/<name>/. Output: art/fx/<name>.png
(the sheet), art/fx/preview/<name>.gif and <name>_strip.png, and src/shared/FxArt.json, which
src/client/FxLibrary reads.

A pixel book becomes pixel art. The packer averages each frame down to its art pixels (tools/fx/pixel.json)
and makes each art pixel clear or solid. It gives each solid pixel the nearest colour of the effect's ramp
(8 colours or fewer, no dithering). Then it scales the frame up by a whole number with nearest-neighbour
(pixel.json upscale; 1, as the game draws a pixel book with ResampleMode Pixelated, which keeps each art pixel
square at any size). A soft book (a glow) keeps its smooth alpha and colour, averaged down to pixel.json
softScale sheet pixels for each art pixel (0.5: a blur looks the same from a quarter of the pixels). A sheet is 1024
pixels or less along each side. Each frame has a clear border of one art pixel in its cell, so that
filtering does not take pixels from the next frame. The packer keeps each book's image id in FxArt.json as it
is: the ids are the sheets the game plays, and a repacked sheet plays only once it is uploaded and its id set.

A book in the world stands on the pixel lines of the sprite it plays on: its frame's edges lie whole art pixels
from its origin (the bake seats it: bake.js `seat`). The packer fails a baked book that is not seated, and does
not write a record that holds one.

A screen book (books.js `screen`) is drawn over the view, not in the world: its frame is the screen (16:9,
as a battle's opening transition) or a square that the game centres on a point and scales past the screen's
edges (focus lines), so it may touch its frame's edge. A floor book (books.js `floor`) lies on the ground or
on water: it is drawn straight down, and the game shows it flat there, where the camera's own view
foreshortens it; its previews at game scale show it foreshortened by the pitch of the camera it plays under
(books.js `camera`: the field camera, or the battle camera).
"""
from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]

BAKED = ROOT / "tools" / "fx" / "three" / "out" / "bake"
CONFIG = ROOT / "tools" / "fx" / "pixel.json"
VIEW = ROOT / "src" / "shared" / "ViewConfig.json"
OUT = ROOT / "art" / "fx"
PREVIEW = OUT / "preview"
RECORD = ROOT / "src" / "shared" / "FxArt.json"

MAX_SHEET = 1024
MAX_COLOURS = 8
PAD = 1
# An art pixel that the effect covers by half or more is solid.
SOLID = 128
# A soft frame's alpha under this becomes 0, so that its faint edge does not show a square.
HAZE = 2
# "Game scale" in the previews is a view of SCREEN pixels tall.
SCREEN = 1080
ZOOM = 4
GROUND = (20, 26, 44)
INK = (236, 232, 222)

ABOUT = (
    "Written by tools/fx/flipbooks.py; do not edit it by hand. src/client/FxLibrary reads it. Each book: "
    "id is the sheet's image (art/fx/<name>.png uploaded), 0 until it is uploaded; the game does not show a book "
    "with id 0, and the packer keeps each id as it is. frames and fps: the frames and their rate. "
    "durations: when present, each frame's own time in seconds (frames held unevenly, from an edit in Aseprite); "
    "fps is then the frames over their total, and src/shared/FxFrames.luau plays them. "
    "columns and rows: the sheet's grid. cell: one frame in art pixels, width and height. pad: the clear art "
    "pixels around each frame in its cell. scale: the sheet pixels along each side of one art pixel: for a pixel "
    "book a whole number (nearest-neighbour), for a soft book 1 or a fraction such as 0.5 (averaged down, so a "
    "frame may start between sheet pixels). Frame k is in column k % columns and row floor(k / columns), and its top left "
    "sheet pixel is ((column * (cell width + 2 * pad)) + pad) * scale across and the same with rows and cell "
    "height down. size: the frame in studs, the BillboardGui's size. offset: the frame's middle from the "
    "effect's origin, in studs to the screen's right and up (BillboardGui.StudsOffset); the frame's edges lie whole "
    "art pixels from the origin, so the book's pixels draw on the pixels of the sprite it plays on. brightness: the "
    "BillboardGui's Brightness. mode: loop or oneshot. look: pixel (pixel art, drawn with ResampleMode "
    "Pixelated) or soft (smooth alpha, drawn with filtering). glow: the soft book that plays behind this one "
    "on the same clock. palette: a pixel book's colours, sRGB 0 to 255. screen: true for a book drawn on a "
    "ScreenGui over the view, not on a BillboardGui: 16:9 for the whole view, or square for one that the game "
    "centres on a point and scales; its size is only its art. floor: true for a book that lies on the ground "
    "or on water, drawn straight down, for a SurfaceGui flat there: its frame's top points away from the "
    "camera and its right is the screen's right; its size and offset are studs on the ground. light: the PointLight "
    "the book casts (books.js LIGHTS; src/client/FxLibrary plays at most two at once, without shadows): colour "
    "(sRGB 0 to 255), brightness, range (studs, scaled with the book), up and right (studs from the origin, right "
    "toward the screen's right and mirrored with the book), and its envelope on the book's clock in seconds: a "
    "one-shot book's light rises over rise to its peak at peak, then falls to dark in fall; a loop's rises over rise, "
    "holds while it plays and fades in fall when it stops; flicker shakes it by that share at rate a second. A light "
    "is a record, not art: each run of the packer copies every book's light from its latest bake, packed or not."
)


def downsample(rgba: np.ndarray, s: int) -> np.ndarray:
    """Averages each s x s block of straight RGBA into one pixel. Colour is weighted by alpha, so the edge
    of a shape keeps the shape's colour."""
    h, w = rgba.shape[0] // s, rgba.shape[1] // s
    if (h * s, w * s) != rgba.shape[:2]:
        raise ValueError(f"{rgba.shape[1]} x {rgba.shape[0]} pixels do not divide into {s} x {s} blocks")
    alpha = rgba[..., 3:] / 255
    blocks = np.concatenate([rgba[..., :3] * alpha, alpha], axis=2).reshape(h, s, w, s, 4).mean(axis=(1, 3))
    cover = blocks[..., 3:]
    colour = np.where(cover > 0, blocks[..., :3] / np.maximum(cover, 1e-9), 0.0)
    return np.concatenate([colour, cover * 255], axis=2)


def quantize(rgba: np.ndarray, palette) -> np.ndarray:
    """Makes each pixel clear or solid and gives each solid pixel the nearest palette colour, with no
    dithering. A palette holds 1 to MAX_COLOURS colours."""
    colours = np.asarray(palette, np.float64).reshape(-1, 3)
    if not 1 <= len(colours) <= MAX_COLOURS:
        raise ValueError(f"a palette holds 1 to {MAX_COLOURS} colours, not {len(colours)}")
    nearest = ((rgba[..., None, :3] - colours) ** 2).sum(axis=-1).argmin(axis=-1)
    solid = rgba[..., 3] >= SOLID
    out = np.zeros(rgba.shape)
    out[solid, :3] = colours[nearest[solid]]
    out[solid, 3] = 255
    return out


def outlined(frame: np.ndarray, colour) -> np.ndarray:
    """Gives `colour` to each solid pixel that has a clear pixel above, below or at a side: a 1-pixel
    outline on the silhouette."""
    solid = frame[..., 3] > 0
    inside = solid.copy()
    for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
        inside &= shifted(solid, dy, dx)
    out = frame.copy()
    out[solid & ~inside, :3] = colour
    return out


def upscale(frame: np.ndarray, k) -> np.ndarray:
    """Scales a frame up by the whole number k with nearest-neighbour: each pixel becomes k x k pixels."""
    if isinstance(k, bool) or not float(k).is_integer() or k < 1:
        raise ValueError(f"scale {k}: a sheet scales by a whole number, 1 or more")
    k = int(k)
    return frame.repeat(k, axis=0).repeat(k, axis=1)


def layout(count: int, width: int, height: int) -> tuple:
    """The columns and rows for `count` cells of width x height pixels that give the sheet the shortest
    longest side."""
    best = None
    for columns in range(1, count + 1):
        rows = math.ceil(count / columns)
        key = (max(columns * width, rows * height), columns * rows, rows)
        if best is None or key < best[0]:
            best = (key, columns, rows)
    return best[1], best[2]


def fit(count: int, art: tuple, wanted) -> tuple:
    """The largest whole scale up to `wanted` at which `count` frames of art = (width, height) art pixels,
    each in a clear border of PAD art pixels, fit on one sheet: (scale, columns, rows)."""
    if isinstance(wanted, bool) or not float(wanted).is_integer() or wanted < 1:
        raise ValueError(f"upscale {wanted}: a sheet scales by a whole number, 1 or more")
    for k in range(int(wanted), 0, -1):
        cell = ((art[0] + 2 * PAD) * k, (art[1] + 2 * PAD) * k)
        columns, rows = layout(count, *cell)
        if max(columns * cell[0], rows * cell[1]) <= MAX_SHEET:
            return k, columns, rows
    raise ValueError(f"{count} frames of {art[0]} x {art[1]} art pixels do not fit on one {MAX_SHEET}-pixel sheet")


def pack(cells: list, columns: int, rows: int, border: int) -> np.ndarray:
    """A sheet with cell i in column i % columns and row i // columns, inside a clear border of `border` pixels."""
    h, w = cells[0].shape[:2]
    sheet = np.zeros((rows * (h + 2 * border), columns * (w + 2 * border), 4))
    for i, cell in enumerate(cells):
        row, column = divmod(i, columns)
        y, x = row * (h + 2 * border) + border, column * (w + 2 * border) + border
        sheet[y:y + h, x:x + w] = cell
    return sheet


def shifted(a: np.ndarray, dy: int, dx: int) -> np.ndarray:
    """a moved dy pixels down and dx pixels right. The pixels that it uncovers are 0."""
    out = np.zeros_like(a)
    h, w = a.shape[:2]
    out[max(dy, 0):h + min(dy, 0), max(dx, 0):w + min(dx, 0)] = a[max(-dy, 0):h + min(-dy, 0), max(-dx, 0):w + min(-dx, 0)]
    return out


def bleed(rgba: np.ndarray, copy: bool, steps: int = 8) -> np.ndarray:
    """Gives each clear pixel the colour of the painted pixels near it and keeps its alpha, so that
    filtering does not pull a dark edge into the art. A pixel `steps` or more pixels from paint takes the
    most frequent painted colour. With copy True, a clear pixel takes the colour of one neighbour, not a
    mean, so that a pixel sheet holds only its palette's colours."""
    rgb, alpha = rgba[..., :3].astype(np.float64), rgba[..., 3]
    painted = alpha > 0
    colour = np.where(painted[..., None], rgb, 0.0)
    filled = painted.copy()
    for _ in range(steps):
        total = np.zeros_like(colour)
        count = np.zeros(alpha.shape)
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            near = shifted(filled, dy, dx) & ~filled
            if copy:
                near &= count == 0
            total[near] += shifted(colour, dy, dx)[near]
            count[near] += 1
        grow = count > 0
        colour[grow] = total[grow] / count[grow][:, None]
        filled |= grow
    if painted.any() and not filled.all():
        values, counts = np.unique(rgb[painted], axis=0, return_counts=True)
        colour[~filled] = values[counts.argmax()]
    return np.dstack([colour, alpha]).round().clip(0, 255).astype(np.uint8)


LIGHT_KEYS = {"colour", "brightness", "range", "peak", "rise", "fall", "up", "right", "flicker", "rate"}


def seated(offset, pixels, studs_per_pixel: float) -> list:
    """The offset nearest `offset` whose frame of `pixels` art pixels has its edges whole art pixels from the
    book's origin, on the sprite's pixel lines (bake.js `seat`)."""
    out = []
    for o, p in zip(offset, pixels):
        edge = math.floor(round(o / studs_per_pixel - p / 2, 6) + 0.5)
        out.append(round((edge + p / 2) * studs_per_pixel, 6))
    return out


def line_problems(book: dict, pixels, studs_per_pixel: float) -> list:
    """What is wrong with where a world book's frame stands, in words: nothing for a screen or a floor book."""
    if book.get("screen") or book.get("floor"):
        return []
    want = seated(book["offset"], pixels, studs_per_pixel)
    if all(abs(a - b) < 1e-6 for a, b in zip(want, book["offset"])):
        return []
    return [f"its frame is off the sprite's pixel lines: offset {book['offset']} and not {want}; bake it again"]


def light_problems(light) -> list:
    """The problems of a book's light (books.js LIGHTS), in words. The list is empty when there are none."""
    if not isinstance(light, dict):
        return ["its light is not a table"]

    def number(v) -> bool:
        return isinstance(v, (int, float)) and not isinstance(v, bool)

    problems = [f"its light has an unknown field {key}" for key in sorted(set(light) - LIGHT_KEYS)]
    colour = light.get("colour")
    if not (isinstance(colour, list) and len(colour) == 3 and all(number(c) and 0 <= c <= 255 for c in colour)):
        problems.append(f"its light's colour {colour} is not [r, g, b] from 0 to 255")
    for key, low, high in (("brightness", 0, 4), ("range", 0.5, 20)):
        if not (number(light.get(key)) and low < light[key] <= high):
            problems.append(f"its light's {key} {light.get(key)} is not over {low} and at most {high}")
    for key in ("peak", "rise", "fall", "flicker", "rate"):
        if key in light and not (number(light[key]) and light[key] >= 0):
            problems.append(f"its light's {key} {light[key]} is not a number of 0 or more")
    for key in ("up", "right"):
        if key in light and not number(light[key]):
            problems.append(f"its light's {key} {light[key]} is not a number")
    if number(light.get("flicker")) and light["flicker"] > 1:
        problems.append(f"its light's flicker {light['flicker']} is more than 1")
    return problems


def baked() -> dict:
    """{name: book.json} for every baked book."""
    return {path.parent.name: json.loads(path.read_text()) for path in sorted(BAKED.glob("*/book.json"))}


def art_frames(book: dict) -> tuple:
    """A baked book's frames at its art pixels, as the sheet holds them before the scale (a pixel book's
    quantized, a soft book's without its haze), and a loop's end frame (None for a one-shot)."""
    folder = BAKED / book["name"]

    def frame(file: str) -> np.ndarray:
        rgba = downsample(np.asarray(Image.open(folder / file).convert("RGBA"), np.float64), book["supersample"])
        if book["look"] == "pixel":
            art = quantize(rgba, book["palette"])
            return art if book.get("outline") is None else outlined(art, book["palette"][book["outline"]])
        rgba[rgba[..., 3] < HAZE] = 0
        return rgba

    frames = [frame(f"{i:03d}.png") for i in range(book["frames"])]
    return frames, frame("end.png") if book["mode"] == "loop" else None


def shrink(sheet: np.ndarray, scale: float) -> np.ndarray:
    """A soft sheet averaged down to `scale` of its size (1 / scale a whole number), padded clear to fit."""
    s = round(1 / scale)
    if s < 1 or not math.isclose(s * scale, 1):
        raise ValueError(f"soft scale {scale}: one over it is a whole number")
    h, w = sheet.shape[:2]
    padded = np.zeros((-(-h // s) * s, -(-w // s) * s, 4))
    padded[:h, :w] = sheet
    return downsample(padded, s)


def sheet_of(book: dict, frames: list, upscale_max, soft_scale: float = 1) -> tuple:
    """The packed sheet as 8-bit RGBA, and its grid: {scale, columns, rows}. A soft sheet is packed at one sheet pixel
    for each art pixel, then averaged down to soft_scale of that: a glow is a blur, so it holds its look at a quarter
    of the texture memory at 0.5."""
    pixel = book["look"] == "pixel"
    h, w = frames[0].shape[:2]
    scale, columns, rows = fit(len(frames), (w, h), upscale_max if pixel else 1)
    cells = [upscale(frame, scale) for frame in frames]
    sheet = pack(cells, columns, rows, PAD * scale)
    if not pixel and soft_scale != 1:
        sheet, scale = shrink(sheet, soft_scale), soft_scale
    return bleed(sheet, copy=pixel), {"scale": scale, "columns": columns, "rows": rows}


def checks(book: dict, frames: list, end, config: dict, view: dict, books: dict) -> list:
    """The problems of a baked book, in words. The list is empty when there are none."""
    problems = []
    pixel = book["look"] == "pixel"
    if (book["studsPerPixel"], book["supersample"]) != (config["studsPerPixel"], config["supersample"]):
        problems.append("baked with other numbers than tools/fx/pixel.json: bake it again")
    if (book["view"]["yaw"], book["view"]["pitch"]) != (view["yaw"], view["pitch"]):
        problems.append(f"baked for yaw {book['view']['yaw']} and pitch {book['view']['pitch']}, but ViewConfig.json "
                        f"gives {view['yaw']} and {view['pitch']}: bake it again")
    if list(frames[0].shape[1::-1]) != list(book["pixels"]):
        problems.append(f"frames of {frames[0].shape[1]} x {frames[0].shape[0]} art pixels, not {book['pixels']}")
    empty = [i for i, f in enumerate(frames) if not (f[..., 3] >= (SOLID if pixel else 8)).any()]
    if empty:
        problems.append(f"empty frames {empty}")
    w, h = book["pixels"]
    if book.get("screen"):
        if w * 9 != h * 16 and w != h:
            problems.append(f"a screen book is 16:9 or square, not {w} x {h} art pixels")
    else:
        touching = [i for i, f in enumerate(frames) if max(f[0, :, 3].max(), f[-1, :, 3].max(), f[:, 0, 3].max(), f[:, -1, 3].max()) > 0]
        if touching:
            problems.append(f"the effect touches the frame's edge in frames {touching}: make its size larger in books.js")
    if pixel:
        used = {tuple(c) for f in frames for c in f[f[..., 3] > 0][:, :3].astype(int).tolist()}
        extra = used - {tuple(c) for c in book["palette"]}
        if extra:
            problems.append(f"colours that are not in the palette: {sorted(extra)[:4]}")
    if end is not None:
        moved = np.abs(end - frames[0]).max(axis=-1) > (0.5 if pixel else 4.0)
        if moved.mean() > 0.01:
            problems.append(f"the loop does not close: its end differs from frame 0 in {moved.mean():.0%} of the pixels")
    problems += line_problems(book, book["pixels"], config["studsPerPixel"])
    if book.get("glow") and book["glow"] not in books:
        problems.append(f"its glow {book['glow']} is not baked")
    if book.get("light") is not None:
        problems += light_problems(book["light"])
    return problems


def entry(book: dict, grid: dict, image: int) -> dict:
    out = {
        "id": image,
        "frames": book["frames"],
        "fps": book["fps"],
        "columns": grid["columns"],
        "rows": grid["rows"],
        "cell": book["pixels"],
        "pad": PAD,
        "scale": grid["scale"],
        "size": book["size"],
        "offset": book["offset"],
        "brightness": book["brightness"],
        "mode": book["mode"],
        "look": book["look"],
    }
    if book.get("glow"):
        out["glow"] = book["glow"]
    if book.get("palette"):
        out["palette"] = book["palette"]
    if book.get("screen"):
        out["screen"] = True
    if book.get("floor"):
        out["floor"] = True
    if book.get("light"):
        out["light"] = book["light"]
    return out


def write(entries: dict):
    RECORD.write_text(json.dumps({"about": ABOUT, "books": dict(sorted(entries.items()))}, indent=1) + "\n")


def game_scale(view: dict) -> float:
    """Screen pixels a stud at the camera's focus, on a view SCREEN pixels tall."""
    return SCREEN / (2 * view["distance"] * math.tan(math.radians(view["fieldOfView"] / 2)))


def drawn(frame: np.ndarray, book: dict, ppx: float) -> Image.Image:
    """A frame as the game draws it at ppx screen pixels a stud: nearest-neighbour for a pixel book
    (Pixelated), smooth for a soft book."""
    image = Image.fromarray(frame.round().clip(0, 255).astype(np.uint8))
    size = (max(1, round(book["size"][0] * ppx)), max(1, round(book["size"][1] * ppx)))
    return image.resize(size, Image.NEAREST if book["look"] == "pixel" else Image.BILINEAR)


def scene(layers: list, ppx: float) -> tuple:
    """Layers [(frame, book)], back to front, over the night ground, each at its offset from the effect's
    origin: (picture, the origin's pixel)."""
    margin = 6
    lo = [min(b["offset"][i] - b["size"][i] / 2 for _, b in layers) for i in (0, 1)]
    hi = [max(b["offset"][i] + b["size"][i] / 2 for _, b in layers) for i in (0, 1)]
    size = (round((hi[0] - lo[0]) * ppx) + 2 * margin, round((hi[1] - lo[1]) * ppx) + 2 * margin)
    picture = Image.new("RGBA", size, GROUND + (255,))
    origin = (margin - lo[0] * ppx, margin + hi[1] * ppx)
    for frame, book in layers:
        image = drawn(frame, book, ppx)
        x = round(origin[0] + book["offset"][0] * ppx - image.width / 2)
        y = round(origin[1] - book["offset"][1] * ppx - image.height / 2)
        layer = Image.new("RGBA", picture.size, (0, 0, 0, 0))
        layer.paste(image, (x, y))
        picture.alpha_composite(layer)
    return picture, origin


def side_by_side(pictures: list, gap: int = 6) -> tuple:
    """Pictures of one height and one origin height in a row: (row, the first origin)."""
    row = Image.new("RGBA", (sum(p.width for p, _ in pictures) + gap * (len(pictures) - 1), pictures[0][0].height), GROUND + (255,))
    x = 0
    for picture, _ in pictures:
        row.paste(picture, (x, 0))
        x += picture.width + gap
    return row, pictures[0][1]


def ruled(picture: Image.Image, origin: tuple, ppx: float, title: str) -> Image.Image:
    """The picture with a title above it and a ruler at its left: one stud up from the origin's height, with
    a tick at each tenth of a stud."""
    left, head = 50, 14
    lift = max(0, math.ceil(ppx + 14 - origin[1]))
    out = Image.new("RGB", (left + picture.width, head + lift + picture.height), GROUND)
    out.paste(picture.convert("RGB"), (left, head + lift))
    draw = ImageDraw.Draw(out)
    zero = head + lift + origin[1]
    x = left - 8
    draw.line([(x, zero), (x, zero - ppx)], fill=INK)
    for k in range(11):
        y = zero - k * ppx / 10
        reach = 6 if k % 5 == 0 else 3
        draw.line([(x - reach, y), (x, y)], fill=INK)
    draw.text((4, zero - ppx - 12), "1 stud", fill=INK)
    draw.text((left, 1), title, fill=INK)
    return out


def stacked(images: list, gap: int = 10) -> Image.Image:
    out = Image.new("RGB", (max(i.width for i in images), sum(i.height for i in images) + gap * (len(images) - 1)), GROUND)
    y = 0
    for image in images:
        out.paste(image, (0, y))
        y += image.height + gap
    return out


def foreshortened(book: dict, view: dict) -> dict:
    """A floor book as its camera sees it on the ground: its height and its offset's height times the sine of
    the camera's pitch. The camera is ViewConfig.json's field camera, or the one the book's `camera` names."""
    squash = math.sin(math.radians((view[book["camera"]] if book.get("camera") else view)["pitch"]))
    return {**book, "size": [book["size"][0], book["size"][1] * squash], "offset": [book["offset"][0], book["offset"][1] * squash]}


def previews(name: str, book: dict, frames: list, glow, view: dict):
    """art/fx/preview/<name>.gif plays the book, with its glow behind it, at its rate, at game scale and at
    ZOOM times game scale. <name>_strip.png shows every frame at both scales. Both have a 1-stud ruler. A
    floor book shows foreshortened at game scale (by its camera's pitch) and straight down at ZOOM."""
    ppx = game_scale(view)
    scale = f"game scale, {ppx:.1f} px a stud ({SCREEN} px tall view, ViewConfig.json)"
    def seen(b: dict) -> dict:
        return foreshortened(b, view) if book.get("floor") else b

    def layers(i: int) -> list:
        behind = [(glow[1][i % len(glow[1])], seen(glow[0]))] if glow else []
        return behind + [(frames[i], seen(book))]

    shots = []
    for i in range(len(frames)):
        small = ruled(*scene(layers(i), ppx), ppx, "game scale")
        large = ruled(*scene([(frames[i], book)], ppx * ZOOM), ppx * ZOOM, f"x{ZOOM}, alone")
        head = 18
        shot = Image.new("RGB", (small.width + 16 + large.width, head + max(small.height, large.height)), GROUND)
        shot.paste(small, (0, shot.height - small.height))
        shot.paste(large, (small.width + 16, shot.height - large.height))
        ImageDraw.Draw(shot).text((4, 3), f"{name}, {book['fps']:g} fps, {ppx:.1f} px a stud at {SCREEN} px", fill=INK)
        shots.append(shot.quantize(colors=255, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE))
    shots[0].save(PREVIEW / f"{name}.gif", save_all=True, append_images=shots[1:], duration=round(1000 / book["fps"]), loop=0)
    rows = [
        ruled(*side_by_side([scene(layers(i), ppx) for i in range(len(frames))]), ppx, f"{name}, every frame, {scale}"),
        ruled(*side_by_side([scene([(f, book)], ppx * ZOOM) for f in frames]), ppx * ZOOM, f"{name} alone, x{ZOOM}"),
    ]
    stacked(rows).save(PREVIEW / f"{name}_strip.png")


def screen_previews(name: str, book: dict, frames: list):
    """A screen book's previews: each frame at twice its art pixels over a stand-in scene (sky and grass),
    as the game lays it over the view. The GIF plays it at its rate; the strip holds every frame, four to a
    row, each with its time."""
    w, h = book["pixels"]
    k = 2
    top, bottom = np.array([150, 196, 230], float), np.array([104, 150, 70], float)
    ramp = np.linspace(0, 1, h * k)[:, None, None]
    behind = Image.fromarray(np.broadcast_to(top * (1 - ramp) + bottom * ramp, (h * k, w * k, 3)).astype(np.uint8)).convert("RGBA")
    shots = []
    for frame in frames:
        shot = behind.copy()
        shot.alpha_composite(Image.fromarray(frame.round().clip(0, 255).astype(np.uint8)).resize((w * k, h * k), Image.NEAREST))
        shots.append(shot.convert("RGB"))
    gifs = [s.quantize(colors=255, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE) for s in shots]
    gifs[0].save(PREVIEW / f"{name}.gif", save_all=True, append_images=gifs[1:], duration=round(1000 / book["fps"]), loop=0)
    columns, gap, head = 4, 6, 14
    rows = math.ceil(len(shots) / columns)
    strip = Image.new("RGB", (columns * (w * k + gap), head + rows * (h * k + head + gap)), GROUND)
    draw = ImageDraw.Draw(strip)
    draw.text((4, 1), f"{name}, every frame, screen book at x{k} ({w} x {h} art pixels), {book['fps']:g} fps", fill=INK)
    step = 1 / book["fps"]
    for i, shot in enumerate(shots):
        row, column = divmod(i, columns)
        x, y = column * (w * k + gap), head + row * (h * k + head + gap)
        draw.text((x + 2, y), f"frame {i}, shown at {i * step:.3f} s", fill=INK)
        strip.paste(shot, (x, y + head))
    strip.save(PREVIEW / f"{name}_strip.png")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--only", nargs="*", help="pack only these books")
    args = parser.parse_args()
    config = json.loads(CONFIG.read_text())
    view = json.loads(VIEW.read_text())
    books = baked()
    names = args.only or sorted(books)
    if not names:
        print("nothing to pack" if books else "no baked books: run node tools/fx/three/shoot.mjs --bake all")
        return 0 if books else 1
    OUT.mkdir(parents=True, exist_ok=True)
    PREVIEW.mkdir(parents=True, exist_ok=True)
    entries = dict(json.loads(RECORD.read_text()).get("books", {})) if RECORD.exists() else {}
    packed, failed = {}, False
    for name in names:
        book = books.get(name)
        if book is None:
            print(f"{name}: not baked")
            failed = True
            continue
        frames, end = art_frames(book)
        problems = checks(book, frames, end, config, view, books)
        sheet, grid = sheet_of(book, frames, config["upscale"], config.get("softScale", 1))
        path = OUT / f"{name}.png"
        Image.fromarray(sheet).save(path)
        entries[name] = entry(book, grid, entries.get(name, {}).get("id", 0))
        packed[name] = (book, frames)
        w, h = book["pixels"]
        print(f"{name}: {book['frames']} frames at {book['fps']:g} fps, cell {w} x {h} art pixels, scale {grid['scale']}, "
              f"{grid['columns']} x {grid['rows']} grid, sheet {sheet.shape[1]} x {sheet.shape[0]}"
              + (f"  FAIL {'; '.join(problems)}" if problems else "  ok"))
        failed |= bool(problems)
    glows = {book.get("glow") for book, _ in packed.values()}
    for name, (book, frames) in packed.items():
        if name in glows:
            continue
        if book.get("screen"):
            screen_previews(name, book, frames)
            continue
        glow = book.get("glow")
        behind = packed.get(glow) or ((books[glow], art_frames(books[glow])[0]) if glow in books else None)
        previews(name, book, frames, behind, view)
    if failed:
        print(f"{RECORD.relative_to(ROOT)} is not written")
        return 1
    # A light is a record, not art: every book takes its light from its latest bake, whether it was packed now or not.
    for name, record in entries.items():
        book = books.get(name)
        if book is None or name in packed:
            continue
        if book.get("light") and not light_problems(book["light"]):
            record["light"] = book["light"]
        elif not book.get("light"):
            record.pop("light", None)
    # The whole record stands on the pixel lines, the books that were not packed now too.
    off = {name: line_problems(record, record["cell"], config["studsPerPixel"]) for name, record in entries.items()}
    off = {name: problems for name, problems in off.items() if problems}
    if off:
        for name, problems in sorted(off.items()):
            print(f"{name}: FAIL {'; '.join(problems)}")
        print(f"{RECORD.relative_to(ROOT)} is not written")
        return 1
    write(entries)
    print(f"{RECORD.relative_to(ROOT)} holds {len(entries)} books")
    return 0


if __name__ == "__main__":
    sys.exit(main())
