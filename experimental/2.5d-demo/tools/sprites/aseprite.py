"""Writes Aseprite files (.aseprite), the format Studio imports as an AnimatedImage: frames with their durations, and
tags, which become the AnimatedImage's named tracks. Follows Aseprite's file specification
(github.com/aseprite/aseprite/blob/main/docs/ase-file-specs.md): RGBA (32 bits a pixel), one layer or more, one
compressed cel a layer and frame, the tags in the first frame. Nothing else of the format is used.

    write(path, frames, tags)   frames: [(PIL RGBA image, duration ms)], all one size; tags: [(name, first, last)]
    write(path, frames, tags, layers=["glow", "effect"])   frames: [([one image a layer], duration ms)], layers bottom
                                                            first
"""
from __future__ import annotations

import struct
import zlib
from pathlib import Path

from PIL import Image


def _string(text: str) -> bytes:
    data = text.encode("utf-8")
    return struct.pack("<H", len(data)) + data


def _chunk(kind: int, data: bytes) -> bytes:
    return struct.pack("<IH", 6 + len(data), kind) + data


def _layer(name: str) -> bytes:
    # flags (visible, editable), normal layer, child level 0, default size, normal blend, opaque
    return _chunk(0x2004, struct.pack("<HHHHHHB3x", 3, 0, 0, 0, 0, 0, 255) + _string(name))


def _palette() -> bytes:
    # One entry; RGBA files carry pixels, not indices, but Aseprite always writes a palette.
    return _chunk(0x2019, struct.pack("<III8x", 1, 0, 0) + struct.pack("<HBBBB", 0, 0, 0, 0, 255))


def _tags(tags: list[tuple[str, int, int]]) -> bytes:
    body = struct.pack("<H8x", len(tags))
    for name, first, last in tags:
        # from, to, direction forward, repeat forever, colour
        body += struct.pack("<HHBH6x3Bx", first, last, 0, 0, 0, 0, 0) + _string(name)
    return _chunk(0x2018, body)


def _cel(image: Image.Image, layer: int = 0) -> bytes:
    w, h = image.size
    pixels = zlib.compress(image.convert("RGBA").tobytes(), 9)
    # the layer at (0, 0), opaque, compressed image, z-index 0
    return _chunk(0x2005, struct.pack("<HhhBHh5x", layer, 0, 0, 255, 2, 0) + struct.pack("<HH", w, h) + pixels)


def _frame(chunks: list[bytes], duration: int) -> bytes:
    body = b"".join(chunks)
    count = len(chunks)
    return struct.pack("<IHHH2xI", 16 + len(body), 0xF1FA, min(count, 0xFFFF), duration, count) + body


def write(path: Path, frames: list, tags: list[tuple[str, int, int]], layers: list[str] | None = None) -> None:
    if not frames:
        raise ValueError("no frames")
    if layers is None:
        layers, frames = ["frames"], [([image], duration) for image, duration in frames]
    if any(len(images) != len(layers) for images, _ in frames):
        raise ValueError(f"every frame must have one image for each of the {len(layers)} layers")
    w, h = frames[0][0][0].size
    if any(image.size != (w, h) for images, _ in frames for image in images):
        raise ValueError("every frame must have the same size")
    for name, first, last in tags:
        if not 0 <= first <= last < len(frames):
            raise ValueError(f"tag {name}: frames {first} to {last} of {len(frames)}")
    blocks = []
    for index, (images, duration) in enumerate(frames):
        chunks = [_layer(name) for name in layers] + [_palette(), _tags(tags)] if index == 0 else []
        blocks.append(_frame(chunks + [_cel(image, i) for i, image in enumerate(images)], int(round(duration))))
    body = b"".join(blocks)
    # file size, magic, frames, size, depth 32, flags (layer opacity valid), speed, transparent index 0, colours 0,
    # square pixels, no grid
    header = struct.pack("<IHHHHHIH8xB3xHBBhhHH84x", 128 + len(body), 0xA5E0, len(frames), w, h, 32, 1, 100, 0, 0, 1, 1,
                         0, 0, 16, 16)
    assert len(header) == 128
    Path(path).write_bytes(header + body)


def read_summary(path: Path) -> dict:
    """Frames, size, durations and tags read back from a written file (a check of write, not a general reader)."""
    data = Path(path).read_bytes()
    size, magic, count, w, h, depth = struct.unpack_from("<IHHHHH", data, 0)
    assert magic == 0xA5E0 and size == len(data) and depth == 32
    at, durations, tags, cels = 128, [], [], 0
    for _ in range(count):
        length, fmagic, _, duration, _, chunks = struct.unpack_from("<IHHH2sI", data, at)
        assert fmagic == 0xF1FA
        durations.append(duration)
        c = at + 16
        for _ in range(chunks):
            csize, kind = struct.unpack_from("<IH", data, c)
            if kind == 0x2005:
                cw, ch = struct.unpack_from("<HH", data, c + 6 + 16)
                assert (cw, ch) == (w, h) and len(zlib.decompress(data[c + 6 + 20:c + csize])) == w * h * 4
                cels += 1
            elif kind == 0x2018:
                (n,) = struct.unpack_from("<H", data, c + 6)
                t = c + 6 + 10
                for _ in range(n):
                    first, last = struct.unpack_from("<HH", data, t)
                    (nlen,) = struct.unpack_from("<H", data, t + 17)
                    tags.append((data[t + 19:t + 19 + nlen].decode(), first, last))
                    t += 19 + nlen
            c += csize
        assert c == at + length
        at += length
    assert at == len(data)
    return {"frames": count, "size": (w, h), "durations": durations, "tags": tags, "cels": cels}
