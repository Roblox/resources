"""Read Aseprite files: frames, their durations, layers, tags and slices.

Follows the file format spec at
https://github.com/aseprite/aseprite/blob/main/docs/ase-file-specs.md
(checked 2026-09-29). Frames composite visible normal layers in layer order,
with layer and cel opacity. Blend modes other than normal composite as
normal, and `Sprite.blends` lists the ones a file uses so a caller can say so.
A slice named `<sprite>.hit` is that sprite's collision rectangle: see
`hits`, which gives the kit's `hit` field.
"""

import struct
import zlib
from pathlib import Path

import numpy as np

HEADER = 128
LAYER, CEL, TAGS, PALETTE, OLD_PALETTE, SLICE = 0x2004, 0x2005, 0x2018, 0x2019, 0x0004, 0x2022


class Sprite:
    def __init__(self, width, height):
        self.width, self.height = width, height
        self.layers = []
        self.durations = []
        self.cels = []
        self.tags = []
        self.blends = set()
        self.palette = {}
        self.slices = []


def _string(data, at):
    (length,) = struct.unpack_from("<H", data, at)
    return data[at + 2 : at + 2 + length].decode("utf-8"), at + 2 + length


def read(path):
    data = Path(path).read_bytes()
    _size, magic, frames, width, height, depth, flags = struct.unpack_from("<IHHHHHI", data, 0)
    if magic != 0xA5E0:
        raise ValueError(f"{path} is not an Aseprite file")
    (transparent,) = struct.unpack_from("<B", data, 28)
    sprite = Sprite(width, height)
    palette = np.zeros((256, 4), np.uint8)
    at = HEADER
    for frame in range(frames):
        length, magic, old, duration, _, new = struct.unpack_from("<IHHH2sI", data, at)
        if magic != 0xF1FA:
            raise ValueError(f"{path}: bad frame {frame}")
        sprite.durations.append(duration)
        sprite.cels.append({})
        chunk = at + 16
        for _ in range(new or old):
            size, kind = struct.unpack_from("<IH", data, chunk)
            body = chunk + 6
            if kind == LAYER:
                layer_flags, layer_type, level, _, _, blend, opacity = struct.unpack_from("<HHHHHHB", data, body)
                name, _ = _string(data, body + 16)
                sprite.layers.append({
                    "name": name,
                    "visible": bool(layer_flags & 1),
                    "group": layer_type == 1,
                    "level": level,
                    "blend": blend,
                    "opacity": opacity if flags & 1 else 255,
                })
            elif kind == CEL:
                index, x, y, opacity, cel_type = struct.unpack_from("<HhhBH", data, body)
                rest = body + 16
                if cel_type == 1:
                    (linked,) = struct.unpack_from("<H", data, rest)
                    sprite.cels[frame][index] = sprite.cels[linked][index]
                elif cel_type in (0, 2):
                    w, h = struct.unpack_from("<HH", data, rest)
                    raw = data[rest + 4 : chunk + size]
                    if cel_type == 2:
                        raw = zlib.decompress(raw)
                    pixels = _pixels(raw, w, h, depth, palette, transparent)
                    sprite.cels[frame][index] = (x, y, opacity, pixels)
            elif kind == PALETTE:
                total, first, last = struct.unpack_from("<III", data, body)
                entry = body + 20
                for colour in range(first, last + 1):
                    (entry_flags,) = struct.unpack_from("<H", data, entry)
                    palette[colour] = struct.unpack_from("<BBBB", data, entry + 2)
                    sprite.palette[colour] = tuple(int(value) for value in palette[colour])
                    entry += 6
                    if entry_flags & 1:
                        _, entry = _string(data, entry)
            elif kind == TAGS:
                (count,) = struct.unpack_from("<H", data, body)
                entry = body + 10
                for _ in range(count):
                    start, end, direction = struct.unpack_from("<HHB", data, entry)
                    name, entry = _string(data, entry + 17)
                    sprite.tags.append({"name": name, "from": start, "to": end, "direction": direction})
            elif kind == SLICE:
                keys, slice_flags, _ = struct.unpack_from("<III", data, body)
                name, entry = _string(data, body + 12)
                if keys:
                    key_frame, x, y, w, h = struct.unpack_from("<IiiII", data, entry)
                    entry += 20
                    if slice_flags & 1:
                        entry += 16
                    pivot = struct.unpack_from("<ii", data, entry) if slice_flags & 2 else None
                    sprite.slices.append({
                        "name": name, "frame": key_frame, "x": x, "y": y, "w": w, "h": h, "pivot": pivot,
                    })
            chunk += size
        at += length
    return sprite


def hits(sprite):
    """Each `<sprite>.hit` slice as [x, y, w, h], by sprite name: the kit's `hit` field."""
    return {
        piece["name"][: -len(".hit")]: [piece["x"], piece["y"], piece["w"], piece["h"]]
        for piece in sprite.slices
        if piece["name"].endswith(".hit") and piece["w"] > 0 and piece["h"] > 0
    }


def _pixels(raw, w, h, depth, palette, transparent):
    if depth == 32:
        return np.frombuffer(raw, np.uint8).reshape(h, w, 4).copy()
    if depth == 16:
        grey = np.frombuffer(raw, np.uint8).reshape(h, w, 2)
        return np.dstack([grey[:, :, 0]] * 3 + [grey[:, :, 1]])
    index = np.frombuffer(raw, np.uint8).reshape(h, w)
    pixels = palette[index].copy()
    pixels[index == transparent, 3] = 0
    return pixels


def visible(sprite):
    """Layer indexes that draw: visible, not groups, inside visible groups."""
    shown, parents = [], []
    for index, layer in enumerate(sprite.layers):
        del parents[layer["level"] :]
        on = layer["visible"] and all(parents)
        if layer["group"]:
            parents.append(on)
        elif on:
            shown.append(index)
    return shown


def frame(sprite, number, skip=()):
    """One frame as an RGBA array, without the layers named in `skip`."""
    out = np.zeros((sprite.height, sprite.width, 4), np.float64)
    for index in visible(sprite):
        layer = sprite.layers[index]
        if layer["name"].lower() in skip or index not in sprite.cels[number]:
            continue
        if layer["blend"]:
            sprite.blends.add(layer["blend"])
        x, y, opacity, pixels = sprite.cels[number][index]
        h, w = pixels.shape[:2]
        x0, y0 = max(x, 0), max(y, 0)
        x1, y1 = min(x + w, sprite.width), min(y + h, sprite.height)
        if x1 <= x0 or y1 <= y0:
            continue
        src = pixels[y0 - y : y1 - y, x0 - x : x1 - x].astype(np.float64) / 255
        dst = out[y0:y1, x0:x1]
        alpha = src[:, :, 3:] * (opacity / 255) * (layer["opacity"] / 255)
        keep = dst[:, :, 3:] * (1 - alpha)
        total = alpha + keep
        colour = np.where(total > 0, (src[:, :, :3] * alpha + dst[:, :, :3] * keep) / np.maximum(total, 1e-9), 0)
        out[y0:y1, x0:x1] = np.concatenate([colour, total], axis=2)
    return np.round(out * 255).astype(np.uint8)
