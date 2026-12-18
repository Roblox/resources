#!/usr/bin/env python3
"""Build every Hollowmere page, kit.json and the builder index into art/out/."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

import actors
import fx
import objects
import tiles
from canvas import Canvas
from preview import contact

OUT = Path(__file__).with_name("out")
PREVIEW = Path(__file__).with_name("preview")
PAD = 2
CELL = 16
FACING_ORDER = ("down", "up", "right", "left")
FLAT = {"rug", "bones", "bones 2", "lily", "lily flower", "glow mushrooms", "herb", "herb glow"}
FX_STANDING = {"campfire", "wall torch", "fireplace"}
FX_MARKERS = {"marker alert", "marker quest"}
FX_FLAT = {"landing shadow"}
FX_IMPACT = {"slash right", "slash down", "slash left", "slash up", "hit spark", "poof", "coin", "heart",
             "level up"}


class Shelf:
    def __init__(self, width):
        self.width, self.x, self.y, self.row = width, PAD, PAD, 0
        self.items = []

    def place(self, canvas):
        if self.x + canvas.w + PAD > self.width:
            self.x, self.y, self.row = PAD, self.y + self.row + PAD, 0
        rect = [self.x, self.y, canvas.w, canvas.h]
        self.items.append((canvas, rect))
        self.x += canvas.w + PAD
        self.row = max(self.row, canvas.h)
        return rect

    def render(self):
        h = self.y + self.row + PAD
        page = Canvas(self.width, h)
        for canvas, (x, y, _, _) in self.items:
            page.blit(canvas, x, y)
        return page


def cells(n):
    return -(-n // CELL) * CELL


def to_cells(canvas, w=None, h=None):
    """Pad a sprite to whole cells: new rows go on top so the base stays on the bottom edge,
    new columns split left and right. Returns (canvas, dx, dy)."""
    W, H = cells(w or canvas.w), cells(h or canvas.h)
    if (W, H) == (canvas.w, canvas.h):
        return canvas, 0, 0
    dx, dy = (W - canvas.w) // 2, H - canvas.h
    out = Canvas(W, H)
    out.blit(canvas, dx, dy)
    return out, dx, dy


class CellShelf:
    """Shelf packing on the cell grid with no spacing, like a Tiled tileset."""

    def __init__(self, width):
        self.width, self.x, self.y, self.row = width, 0, 0, 0
        self.items = []

    def place(self, canvas):
        assert canvas.w % CELL == 0 and canvas.h % CELL == 0, (canvas.w, canvas.h)
        if self.x + canvas.w > self.width:
            self.x, self.y, self.row = 0, self.y + self.row, 0
        rect = [self.x, self.y, canvas.w, canvas.h]
        self.items.append((canvas, rect))
        self.x += canvas.w
        self.row = max(self.row, canvas.h)
        return rect

    def newline(self):
        if self.x:
            self.x, self.y, self.row = 0, self.y + self.row, 0

    def render(self):
        page = Canvas(self.width, self.y + self.row)
        for canvas, (x, y, _, _) in self.items:
            page.blit(canvas, x, y)
        return page


class DedupShelf(Shelf):
    def __init__(self, width):
        super().__init__(width)
        self.seen = {}

    def place(self, canvas):
        key = hashlib.sha1(canvas.a.tobytes() + bytes([canvas.w, canvas.h])).hexdigest()
        if key not in self.seen:
            self.seen[key] = super().place(canvas)
        return self.seen[key]


def hit_value(hit):
    if not hit:
        return None
    if len(hit) == 1:
        return hit[0]
    return [{"shape": "rect", "offset": {"x": x + w / 2, "y": y + h / 2}, "size": {"w": w, "h": h}}
            for x, y, w, h in hit]


def slice_sheet(file, items, width):
    """Whole-cell sprites, tallest first, packed on the grid with no spacing."""
    shelf = CellShelf(width)
    entries = []
    order = sorted(items.items(), key=lambda kv: (-cells(kv[1].canvas.h), -cells(kv[1].canvas.w), kv[0]))
    for name, obj in order:
        canvas, dx, dy = to_cells(obj.canvas)
        rect = shelf.place(canvas)
        hit = [[x + dx, y + dy, w, h] for x, y, w, h in obj.hit] if obj.hit else None
        entry = {"name": "rpg " + name, "rect": rect, "kind": obj.kind,
                 "collision": "solid" if hit else "none"}
        if hit:
            entry["hit"] = hit_value(hit)
        if obj.tags:
            entry["tags"] = obj.tags
        if obj.properties:
            entry["properties"] = obj.properties
        px = dx + obj.canvas.w / 2
        entry["pivot"] = [px, canvas.h]
        entry["sortOrigin"] = {"x": px, "y": 0 if name in FLAT else canvas.h}
        entries.append(entry)
    page = shelf.render()
    return page, {"file": file, "size": [page.w, page.h], "slices": entries}


def fx_props(file, width):
    """One row per effect; every frame of an effect uses the same whole-cell size."""
    shelf = CellShelf(width)
    props = []
    for name, (frames, durations, once, *rest) in fx.table().items():
        w, h = frames[0].w, frames[0].h
        assert all((f.w, f.h) == (w, h) for f in frames), name
        shelf.newline()
        seen, rects = {}, []
        for f in frames:
            key = f.a.tobytes()
            if key not in seen:
                padded, dx, dy = to_cells(f)
                seen[key] = shelf.place(padded)
            rects.append(seen[key])
        _, dx, dy = to_cells(frames[0])
        cx, cy, base = dx + w / 2, dy + h / 2, dy + h
        if name in FX_STANDING:
            pivot, sort_y = [cx, base], base
        elif name in FX_MARKERS:
            pivot, sort_y = [cx, base], base + 26
        elif name in FX_FLAT:
            pivot, sort_y = [cx, cy], 0
        elif name in FX_IMPACT:
            pivot, sort_y = [cx, cy], cy + 9
        else:
            pivot, sort_y = [cx, cy], base
        props.append({"name": "rpg " + name, "sheet": file, "frames": rects, "durations": durations,
                      "kind": "decor", "collision": "none", "pivot": pivot,
                      "sortOrigin": {"x": cx, "y": sort_y}})
    return shelf.render(), props


def characters(file, width):
    """One block per character: a row per state and facing, a column per frame."""
    blocks = []
    for name, (states, size) in actors.roster().items():
        W, H = cells(size[0]), cells(size[1])
        rows = [(state, facing) for state in states
                for facing in FACING_ORDER + tuple(f for f in states[state] if f not in FACING_ORDER)
                if facing in states[state]]
        cols = max(len(states[s][f]) for s, f in rows)
        block = Canvas(W * cols, H * len(rows))
        local = {}
        for ri, (state, facing) in enumerate(rows):
            for ci, frame in enumerate(states[state][facing]):
                assert (frame.w, frame.h) == tuple(size), (name, state, facing, frame.w, frame.h)
                padded, _, _ = to_cells(frame)
                block.blit(padded, ci * W, ri * H)
                local.setdefault((state, facing), []).append((ci * W, ri * H))
        blocks.append((name, states, (W, H), block, local))
    shelf = CellShelf(width)
    entries = []
    for name, states, (W, H), block, local in sorted(blocks, key=lambda b: (-b[3].h, b[0])):
        ox, oy, _, _ = shelf.place(block)
        st = {}
        for (state, facing), spots in local.items():
            n = len(spots)
            durations = (actors.DURATIONS.get(state) or [150] * n)[:n]
            durations += [durations[-1]] * (n - len(durations))
            st.setdefault(state, {})[facing] = {
                "variants": {"default": {"sheet": file, "frames": [[ox + x, oy + y, W, H] for x, y in spots]}},
                "durations": durations}
        entries.append({"name": name, "size": [W, H], "states": st})
    names = [b[0] for b in blocks]
    entries.sort(key=lambda e: names.index(e["name"]))
    return shelf.render(), entries


def validate(pages, kit):
    problems = []
    sizes = {name: (p.w, p.h) for name, p in pages.items()}
    for name, (w, h) in sizes.items():
        if w > 1024 or h > 1024:
            problems.append(f"{name} is {w}x{h}, over one upload part")
    for sheet in kit["sheets"]:
        if tuple(sheet["size"]) != sizes[sheet["file"]]:
            problems.append(f"{sheet['file']} kit size mismatch")
        for s in sheet.get("slices", []):
            x, y, w, h = s["rect"]
            if x + w > sheet["size"][0] or y + h > sheet["size"][1]:
                problems.append(f"{s['name']} outside page")
            hit = s.get("hit")
            shapes = [hit] if hit and isinstance(hit[0], (int, float)) else (hit or [])
            for shp in shapes:
                if isinstance(shp, dict):
                    hx, hy = shp["offset"]["x"] - shp["size"]["w"] / 2, shp["offset"]["y"] - shp["size"]["h"] / 2
                    hw, hh = shp["size"]["w"], shp["size"]["h"]
                else:
                    hx, hy, hw, hh = shp
                if hx < 0 or hy < 0 or hx + hw > w or hy + hh > h:
                    problems.append(f"{s['name']} hit outside slice")
    terrain = pages["rpg-terrain.png"]
    named = set(next(s for s in kit["sheets"] if s["file"] == "rpg-terrain.png")["tiles"])
    for row in range(terrain.h // 16):
        for col in range(terrain.w // 16):
            block = terrain.a[row * 16:(row + 1) * 16, col * 16:(col + 1) * 16, 3]
            if block.any() and f"{col}:{row}" not in named:
                problems.append(f"terrain cell {col}:{row} has pixels but no name")
    names = [s["name"] for sh in kit["sheets"] for s in sh.get("slices", [])] + [p["name"] for p in kit["props"]]
    dupes = {n for n in names if names.count(n) > 1}
    if dupes:
        problems.append(f"duplicate names {sorted(dupes)}")
    return problems


def main():
    OUT.mkdir(exist_ok=True)
    PREVIEW.mkdir(exist_ok=True)
    terrain, terrain_sheet, index = tiles.build()
    village, village_sheet = slice_sheet("rpg-village.png", objects.village(), 512)
    wild, wild_sheet = slice_sheet("rpg-wild.png", objects.wild(), 512)
    cave, cave_sheet = slice_sheet("rpg-cave.png", objects.cave(), 512)
    fxpage, props = fx_props("rpg-fx.png", 512)
    actor_page, chars = characters("rpg-actors.png", 1024)
    pages = {"rpg-terrain.png": terrain, "rpg-village.png": village, "rpg-wild.png": wild,
             "rpg-cave.png": cave, "rpg-fx.png": fxpage, "rpg-actors.png": actor_page}
    kit = {"format": "studio2d.kit.v1",
           "sheets": [terrain_sheet, village_sheet, wild_sheet, cave_sheet,
                      {"file": "rpg-fx.png", "size": [fxpage.w, fxpage.h]},
                      {"file": "rpg-actors.png", "size": [actor_page.w, actor_page.h]}],
           "props": props, "characters": chars}
    problems = validate(pages, kit)
    for name, page in pages.items():
        page.image().save(OUT / name, optimize=True)
        contact(page, PREVIEW / ("page-" + name), 2)
    (OUT / "hollowmere.kit.json").write_text(json.dumps(kit, separators=(",", ":")))
    (OUT / "builder-index.json").write_text(json.dumps(index, indent=1))
    summary = {name: [p.w, p.h, (OUT / name).stat().st_size] for name, p in pages.items()}
    print(json.dumps(summary))
    print("slices", sum(len(s.get("slices", [])) for s in kit["sheets"]), "props", len(props),
          "characters", len(chars), "tiles", len(terrain_sheet["tiles"]))
    print("problems:", problems or "none")


if __name__ == "__main__":
    main()
