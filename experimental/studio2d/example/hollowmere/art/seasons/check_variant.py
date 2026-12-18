#!/usr/bin/env python3
"""Compare a variant source set with its base: same files, image sizes and alpha.

  python3 check_variant.py BASE_DIR VARIANT_DIR [file ...]

Compares the named files, or every PNG and JSON file in BASE_DIR. Prints one line per file
and exits 1 when a file is missing or a page differs in size or alpha. Changed colour is
expected and only counted.
"""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image


def main(argv: list[str]) -> int:
    base, variant = Path(argv[0]), Path(argv[1])
    files = [base / n for n in argv[2:]] or [p for p in base.iterdir() if p.suffix in (".png", ".json")]
    failed = False
    for path in sorted(files):
        other = variant / path.name
        if not other.exists():
            print(f"{path.name}: MISSING")
            failed = True
            continue
        if path.suffix == ".json":
            same = path.read_bytes() == other.read_bytes()
            print(f"{path.name}: {'same bytes' if same else 'differs'}")
            continue
        a = np.array(Image.open(path).convert("RGBA"))
        b = np.array(Image.open(other).convert("RGBA"))
        if a.shape != b.shape:
            print(f"{path.name}: SIZE {a.shape[1]}x{a.shape[0]} -> {b.shape[1]}x{b.shape[0]}")
            failed = True
            continue
        alpha = int((a[..., 3] != b[..., 3]).sum())
        visible = a[..., 3] > 0
        colour = int((a[..., :3] != b[..., :3]).any(axis=2)[visible].sum())
        same = path.read_bytes() == other.read_bytes()
        print(f"{path.name}: {'same bytes' if same else 'changed'}, alpha diffs {alpha}, "
              f"recoloured {colour} of {int(visible.sum())} visible pixels")
        failed |= alpha > 0
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
