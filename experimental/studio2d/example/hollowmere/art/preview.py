"""Contact sheets and composites for checking art before import."""
from __future__ import annotations

import random

import numpy as np
from PIL import Image

T = 16


def checker(w, h, a=(58, 52, 64), b=(70, 64, 78), size=8):
    yy, xx = np.mgrid[0:h, 0:w]
    m = ((xx // size + yy // size) % 2).astype(bool)
    img = np.zeros((h, w, 4), np.uint8)
    img[..., 3] = 255
    img[m, :3] = a
    img[~m, :3] = b
    return Image.fromarray(img, "RGBA")


def contact(canvas, path, scale=4):
    im = canvas.image(scale)
    bg = checker(im.width, im.height, size=8 * scale // 2)
    bg.alpha_composite(im)
    bg.convert("RGB").save(path)
    return path


def config_at(mask, u, v):
    return (mask[v][u] << 0) | (mask[v][u + 1] << 1) | (mask[v + 1][u + 1] << 2) | (mask[v + 1][u] << 3)


def tile(page, col, row):
    return page.a[row * T:(row + 1) * T, col * T:(col + 1) * T]


def blob_mask(w, h, seed, blobs=4):
    r = random.Random(seed)
    m = [[0] * (w + 1) for _ in range(h + 1)]
    for _ in range(blobs):
        cx, cy, rad = r.uniform(2, w - 2), r.uniform(2, h - 2), r.uniform(1.5, 3.5)
        for v in range(h + 1):
            for u in range(w + 1):
                if (u - cx) ** 2 + (v - cy) ** 2 <= rad * rad:
                    m[v][u] = 1
    return m


def composite(page, index, base_key, layers, w, h, path, frame=0):
    out = np.zeros((h * T, w * T, 4), np.uint8)

    def over(dst, src):
        a = src[..., 3:4] / 255.0
        dst[..., :3] = (src[..., :3] * a + dst[..., :3] * (1 - a)).astype(np.uint8)
        dst[..., 3] = np.maximum(dst[..., 3], src[..., 3])

    r = random.Random(1)
    for v in range(h):
        for u in range(w):
            col, row = r.choice(index[base_key])
            out[v * T:(v + 1) * T, u * T:(u + 1) * T] = tile(page, col, row)
    for kind, mask in layers:
        for v in range(h):
            for u in range(w):
                cfg = config_at(mask, u, v)
                if cfg == 0:
                    continue
                entry = index[kind]
                col, row = (r.choice(entry["full"]) if cfg == 15 else entry["configs"][cfg])
                if kind == "water":
                    row += frame
                over(out[v * T:(v + 1) * T, u * T:(u + 1) * T], tile(page, col, row))
    im = Image.fromarray(out, "RGBA").resize((w * T * 3, h * T * 3), Image.NEAREST)
    im.convert("RGB").save(path)
    return path
