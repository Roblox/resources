"""Map builder core: vertex-mask terrain, placements, request chunks and offline previews.

Positions are world art pixels at the object's pivot. Cells are 16 px. Layouts name
Library records ("rpg oak"); ids come from state/ids.json, written after the import.
"""
from __future__ import annotations

import json
import math
import random
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
T = 16
INDEX = json.loads((ROOT / "art/out/builder-index.json").read_text())
IDS = json.loads((ROOT / "state/ids.json").read_text())
MAX_REQUEST = 29000


def cell_px(u, v):
    """Bottom centre of cell (u, v), the natural pivot of a one-cell object."""
    return (u + 0.5) * T, (v + 1) * T


class Mask:
    """Boolean vertex grid, (w+1) x (h+1), for marching-squares terrain."""

    def __init__(self, w, h):
        self.w, self.h = w, h
        self.a = np.zeros((h + 1, w + 1), dtype=bool)
        vv, uu = np.mgrid[0:h + 1, 0:w + 1]
        self.uu, self.vv = uu.astype(float), vv.astype(float)

    def rect(self, u0, v0, u1, v1, on=True):
        """Vertices with u0 <= u <= u1 and v0 <= v <= v1."""
        u0, v0, u1, v1 = math.ceil(u0), math.ceil(v0), math.floor(u1), math.floor(v1)
        self.a[max(0, v0):v1 + 1, max(0, u0):u1 + 1] = on
        return self

    def disc(self, cu, cv, r, on=True, squash=1.0):
        d = ((self.uu - cu) ** 2 + ((self.vv - cv) / squash) ** 2) <= r * r
        self.a[d] = on
        return self

    def path(self, points, width, on=True):
        half = width / 2
        for (u0, v0), (u1, v1) in zip(points, points[1:]):
            du, dv = u1 - u0, v1 - v0
            length2 = du * du + dv * dv or 1e-9
            t = np.clip(((self.uu - u0) * du + (self.vv - v0) * dv) / length2, 0, 1)
            d = (self.uu - (u0 + t * du)) ** 2 + (self.vv - (v0 + t * dv)) ** 2
            self.a[d <= half * half] = on
        return self

    def rough(self, rng, amount=0.18):
        """Flip a few boundary vertices so edges are not ruler-straight."""
        a = self.a
        edge = np.zeros_like(a)
        edge[1:, :] |= a[1:, :] != a[:-1, :]
        edge[:-1, :] |= a[1:, :] != a[:-1, :]
        edge[:, 1:] |= a[:, 1:] != a[:, :-1]
        edge[:, :-1] |= a[:, 1:] != a[:, :-1]
        flip = edge & (np.array([[rng.random() for _ in range(a.shape[1])] for _ in range(a.shape[0])]) < amount)
        a[flip] = ~a[flip]
        return self

    def clean(self):
        """Drop single-vertex specks and pinholes, which read as noise."""
        a = self.a
        p = np.pad(a, 1, mode="edge")
        n = (p[:-2, 1:-1].astype(int) + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:])
        a[(a) & (n <= 1)] = False
        a[(~a) & (n >= 3)] = True
        return self

    def grow(self, n=1):
        a = self.a.copy()
        for _ in range(n):
            p = np.pad(a, 1, mode="edge")
            a = a | p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]
        out = Mask(self.w, self.h)
        out.a = a
        return out

    def minus(self, other):
        out = Mask(self.w, self.h)
        out.a = self.a & ~other.a
        return out

    def cell_full(self, u, v):
        if not (0 <= u < self.w and 0 <= v < self.h):
            return False
        a = self.a
        return bool(a[v, u] and a[v, u + 1] and a[v + 1, u] and a[v + 1, u + 1])

    def cell_any(self, u, v):
        if not (0 <= u < self.w and 0 <= v < self.h):
            return False
        a = self.a
        return bool(a[v, u] or a[v, u + 1] or a[v + 1, u] or a[v + 1, u + 1])


class MapBuild:
    def __init__(self, map_id, name, w, h, cells_high, seed):
        self.id, self.name, self.w, self.h = map_id, name, w, h
        self.cells_high = cells_high
        self.rng = random.Random(seed)
        self.layers = []  # [(layer id, display name)], bottom to top, all in the Ground band
        self.cells = {}  # layer id -> {(u, v): (col, row)}
        self.objects = []
        self.keys = set()
        self.colliders = []
        self.spawns = {}
        self.exits = {}
        self.default_spawn = None
        self.layer("ground", "Ground")

    # ---- terrain -------------------------------------------------------------
    def layer(self, lid, name):
        if lid not in self.cells:
            self.layers.append((lid, name))
            self.cells[lid] = {}
        return lid

    def put(self, lid, u, v, tile):
        if 0 <= u < self.w and 0 <= v < self.h:
            self.cells[lid][(u, v)] = tuple(tile)

    def erase(self, lid, u, v):
        self.cells[lid].pop((u, v), None)

    def base(self, lid, variants, weights=None):
        for v in range(self.h):
            for u in range(self.w):
                self.put(lid, u, v, self.rng.choices(variants, weights)[0])

    def terrain(self, lid, mask, name):
        """Paint a marching-squares overlay from a vertex mask (bits TL=1, TR=2, BR=4, BL=8)."""
        info = INDEX[name]
        a = mask.a
        for v in range(self.h):
            for u in range(self.w):
                cfg = int(a[v, u]) | int(a[v, u + 1]) << 1 | int(a[v + 1, u + 1]) << 2 | int(a[v + 1, u]) << 3
                if cfg == 0:
                    continue
                if cfg == 15:
                    self.put(lid, u, v, self.rng.choice(info["full"]))
                else:
                    self.put(lid, u, v, info["configs"][str(cfg)])

    def scatter(self, lid, tiles, count, allowed, weights=None):
        """Sparse detail tiles on cells where allowed(u, v) is true."""
        spots = [(u, v) for v in range(self.h) for u in range(self.w) if allowed(u, v)]
        self.rng.shuffle(spots)
        for u, v in spots[:count]:
            self.put(lid, u, v, self.rng.choices(tiles, weights)[0])

    # ---- objects -------------------------------------------------------------
    def obj(self, art, x, y, key=None, name=None, states=None, state=None, collision=None,
            facing=None, hidden=False, tags=None, properties=None):
        """art: a slice name ("rpg oak"), or ("char", "rpg slime", clip). states: {state: art}."""
        if states is None:
            states = {"default": art}
            state = "default"
        n = len(self.objects) + 1
        key = key or f"{self.id[8:]}-{n}"
        assert key not in self.keys, key
        self.keys.add(key)
        self.objects.append({
            "id": f"obj-{self.id[8:]}-{key}"[:120], "key": key, "name": name or _label(states[state]),
            "states": states, "state": state, "x": round(x, 2), "y": round(y, 2),
            "collision": collision, "facing": facing, "hidden": hidden, "tags": tags, "properties": properties,
        })
        return key

    def block(self, name, x0, y0, x1, y1):
        """A Block collider over a world-pixel rectangle."""
        self.colliders.append((name, "block", x0, y0, x1, y1))

    def spawn(self, name, u, v, default=False):
        self.spawns[name] = (u, v)
        if default or self.default_spawn is None:
            self.default_spawn = name

    def exit(self, eid, u, v, w, h, target_map, target_spawn, mode="walk", name=None, object_key=None,
             requires=None):
        self.exits[eid] = dict(u=u, v=v, w=w, h=h, targetMap=target_map, targetSpawn=target_spawn, mode=mode,
                               name=name, objectKey=object_key, requires=requires)

    # ---- operations ----------------------------------------------------------
    def object_id(self, key):
        for o in self.objects:
            if o["key"] == key:
                return o["id"]
        raise KeyError(key)

    def operations(self, create=True):
        """Request-sized operation batches, in dependency order."""
        mid = self.id
        batches = []
        head = []
        if create:
            head.append({"kind": "createMap", "id": mid, "name": self.name, "view": "top",
                         "width": self.w, "length": self.h, "cellSize": T})
        for lid, name in self.layers:
            if lid == "ground":
                head.append({"kind": "setLayer", "mapId": mid, "id": "ground", "patch": {"name": name}})
                continue
            head.append({"kind": "createLayer", "mapId": mid, "id": lid, "name": name})
            head.append({"kind": "moveNodes", "mapId": mid, "keys": ["layer/" + lid], "before": "folder/world"})
        batches.append(head)
        for lid, _ in self.layers:
            cells = [{"u": u, "v": v, "ref": {"definitionId": f"{IDS['terrain']}.{c}.{r}"}}
                     for (u, v), (c, r) in sorted(self.cells[lid].items(), key=lambda kv: (kv[0][1], kv[0][0]))]
            for chunk in _chunks(cells, lambda part: {"kind": "paint", "mapId": mid, "layerId": lid, "cells": part}):
                batches.append([chunk])
        ops = []
        for o in self.objects:
            record = {"name": o["name"], "key": o["key"], "u": 0, "v": 0, "state": o["state"],
                      "states": {s: {"art": _art(a)} for s, a in o["states"].items()}}
            for field in ("collision", "facing", "tags", "properties"):
                if o[field] is not None:
                    record[field] = o[field]
            if o["hidden"]:
                record["hidden"] = True
            ops.append({"kind": "createInstance", "mapId": mid, "id": o["id"], "record": record,
                        "x": o["x"], "y": o["y"]})
        for i, (name, kind, x0, y0, x1, y1) in enumerate(self.colliders, 1):
            cid = f"col-{mid[8:]}-{i}"
            ops.append({"kind": "setCollider", "mapId": mid, "id": cid, "record": {
                "id": cid, "name": name, "kind": kind,
                "geometry": {"shape": "rect", "offset": {"x": (x0 + x1) / 2, "y": (y0 + y1) / 2},
                             "size": {"w": x1 - x0, "h": y1 - y0}}}})
        for name, (u, v) in self.spawns.items():
            ops.append({"kind": "setSpawn", "mapId": mid, "id": name, "record": {"u": u, "v": v}})
        batches.extend(_pack(ops))
        return batches

    def link_operations(self):
        """Exits and map settings; sent after every map exists, because exits name other maps."""
        mid = self.id
        ops = []
        for eid, e in self.exits.items():
            record = {k: e[k] for k in ("u", "v", "w", "h", "targetMap", "targetSpawn", "mode")}
            if e["name"]:
                record["name"] = e["name"]
            if e["objectKey"]:
                record["objectId"] = self.object_id(e["objectKey"])
            if e["requires"]:
                record["requires"] = {"objectId": self.object_id(e["requires"][0]), "state": e["requires"][1]}
            ops.append({"kind": "setExit", "mapId": mid, "id": eid, "record": record})
        ops.append({"kind": "setMap", "mapId": mid, "patch": {
            "camera": {"cellsHigh": self.cells_high}, "defaultSpawn": self.default_spawn}})
        return _pack(ops)


def cover(blocked, w, h):
    """Greedy rectangles (u0, v0, u1, v1), exclusive ends, covering every blocked cell."""
    left = {(u, v) for (u, v) in blocked if 0 <= u < w and 0 <= v < h}
    rects = []
    for v in range(h):
        for u in range(w):
            if (u, v) not in left:
                continue
            u1 = u
            while (u1, v) in left:
                u1 += 1
            v1 = v + 1
            while all((x, v1) in left for x in range(u, u1)):
                v1 += 1
            for y in range(v, v1):
                for x in range(u, u1):
                    left.discard((x, y))
            rects.append((u, v, u1, v1))
    return rects


def _label(art):
    if isinstance(art, tuple):
        return art[1][4:].title()
    return art[4:].title()


def _art(art):
    if isinstance(art, tuple):
        _, name, clip = art
        return {"kind": "character", "sprite": IDS["characters"][name]["id"], "clip": clip}
    return {"kind": "slice", "slice": IDS["slices"][art]}


def _size(value):
    return len(json.dumps(value, separators=(",", ":")))


def _chunks(items, wrap):
    out, part = [], []
    for item in items:
        part.append(item)
        if _size(wrap(part)) > MAX_REQUEST:
            part.pop()
            out.append(wrap(part))
            part = [item]
    if part:
        out.append(wrap(part))
    return out


def _pack(ops):
    out, part = [], []
    for op in ops:
        part.append(op)
        if _size(part) > MAX_REQUEST:
            part.pop()
            out.append(part)
            part = [op]
    if part:
        out.append(part)
    return out


# ---- offline preview ------------------------------------------------------------
class Art:
    def __init__(self, library, art_dir=None):
        """art_dir holds variant page images by page name; a page it lacks comes from art/out."""
        self.lib = library
        self.pages = {}
        for pid, page in library["pages"].items():
            path = ROOT / "art/out" / page["name"]
            if art_dir and (Path(art_dir) / page["name"]).exists():
                path = Path(art_dir) / page["name"]
            if path.exists():
                self.pages[pid] = Image.open(path).convert("RGBA")
        self.by_name = {s["name"]: s for s in library["slices"].values()}
        self.terrain = next(pid for pid, page in library["pages"].items() if page["name"] == "rpg-terrain.png")

    def tile(self, col, row):
        return self.pages[self.terrain].crop((col * T, row * T, col * T + T, row * T + T))

    def slice_image(self, slice_record):
        px = slice_record["pixels"]
        r = px["rect"]
        img = self.pages[px["page"]].crop((r["x"], r["y"], r["x"] + r["w"], r["y"] + r["h"]))
        canvas = Image.new("RGBA", (px["size"]["w"], px["size"]["h"]))
        canvas.paste(img, (px["trim"]["x"], px["trim"]["y"]))
        return canvas

    def resolve(self, art, facing="down"):
        """Image, pivot and sort origin of the first frame of an art reference."""
        if isinstance(art, tuple):
            _, name, clip = art
            ch = next(c for c in self.lib["characters"].values() if c["name"] == name)
            frame = ch["clips"][clip]["facings"][facing or "down"][0]
            s = self.lib["slices"][frame["slice"]]
            return self.slice_image(s), ch["pivot"], ch["pivot"]
        s = self.by_name[art]
        if s.get("clip"):
            s0 = self.lib["slices"][s["clip"]["frames"][0]["slice"]]
            img = self.slice_image(s0)
        else:
            img = self.slice_image(s)
        pivot = s.get("pivot") or {"x": s["pixels"]["size"]["w"] / 2, "y": s["pixels"]["size"]["h"]}
        return img, pivot, s.get("sortOrigin") or pivot


def render(build, art, path, debug=False, scale=1):
    img = Image.new("RGBA", (build.w * T, build.h * T), (20, 20, 28, 255))
    for lid, _ in build.layers:
        for (u, v), (c, r) in build.cells[lid].items():
            tile = art.tile(c, r)
            img.alpha_composite(tile, (u * T, v * T))
    drawn = []
    for o in build.objects:
        if o["hidden"]:
            continue
        a = o["states"][o["state"]]
        im, pivot, sort = art.resolve(a, o["facing"])
        left, top = o["x"] - pivot["x"], o["y"] - pivot["y"]
        drawn.append((top + sort["y"], o["x"], im, int(round(left)), int(round(top))))
    for _, _, im, left, top in sorted(drawn, key=lambda d: (d[0], d[1])):
        img.alpha_composite(im, (max(0, left), max(0, top)),
                            (max(0, -left), max(0, -top)))
    if debug:
        from PIL import ImageDraw
        d = ImageDraw.Draw(img)
        for name, kind, x0, y0, x1, y1 in build.colliders:
            d.rectangle((x0, y0, x1 - 1, y1 - 1), outline=(255, 60, 60, 255))
        for eid, e in build.exits.items():
            d.rectangle((e["u"] * T, e["v"] * T, (e["u"] + e["w"]) * T - 1, (e["v"] + e["h"]) * T - 1),
                        outline=(80, 200, 255, 255))
        for name, (u, v) in build.spawns.items():
            d.ellipse((u * T + 4, v * T + 4, u * T + 12, v * T + 12), outline=(255, 255, 0, 255))
    if scale != 1:
        img = img.resize((img.width * scale, img.height * scale), Image.NEAREST)
    img.save(path)
    return img
