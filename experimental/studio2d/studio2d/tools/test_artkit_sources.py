import sys
import tempfile
import unittest
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent / "artkit"))
import sources  # noqa: E402


def sheet(width, height, boxes):
    pixels = np.zeros((height, width, 4), dtype=np.uint8)
    for x0, y0, x1, y1 in boxes:
        pixels[y0:y1, x0:x1] = (200, 120, 60, 255)
    path = Path(tempfile.mkdtemp()) / "sheet.png"
    Image.fromarray(pixels).save(path)
    return path


class SourceTests(unittest.TestCase):
    def test_bases_follow_the_lowest_pixels(self):
        png = sheet(96, 48, [(0, 0, 32, 32), (4, 32, 9, 45), (64, 0, 96, 32), (52, 40, 55, 43)])
        found = {tuple(island["rect"]): island for island in sources.describe(png, [])}
        tree, shelf, flower = found[(0, 0, 2, 3)], found[(4, 0, 2, 2)], found[(3, 2, 1, 1)]
        self.assertEqual(tree["support"], [0, 2, 1, 1], "a tree stands on its trunk cell")
        self.assertEqual(shelf["support"], [0, 1, 2, 1], "a shelf stands on its whole width")
        self.assertTrue(flower["decor"] and not tree["decor"], "a small single cell is decoration")
        self.assertEqual(tree["kind"], "prop")

    def test_an_island_placed_in_pieces_is_a_structure(self):
        png = sheet(64, 16, [(0, 8, 64, 16)])
        pieces = [("map", 0, 0, 0, 0), ("map", 7, 3, 1, 0), ("map", 9, 3, 3, 0)]
        (fence,) = sources.describe(png, pieces)
        self.assertEqual(fence["kind"], "structure")
        self.assertTrue(all(fence["solid"].values()), "rails in the bottom half block")
        (whole,) = sources.describe(png, [("map", c, 0, c, 0) for c in range(4)])
        self.assertEqual(whole["kind"], "prop", "the same island placed whole is a prop")


class MaskTests(unittest.TestCase):
    def test_masks_mark_the_opaque_quarter_blocks(self):
        png = sheet(32, 16, [(0, 0, 16, 16), (16, 12, 32, 16)])
        alpha = np.asarray(Image.open(png).convert("RGBA"))[:, :, 3] >= sources.ALPHA
        found = sources.masks(alpha)
        self.assertEqual(found["0:0"], 0xFFFF, "a full cell is opaque in every block")
        self.assertEqual(found["1:0"], 0xF000, "a strip along the bottom sets only the bottom row of blocks")
        empty = sources.masks(np.zeros((16, 16), dtype=bool))
        self.assertEqual(empty, {}, "an empty cell has no mask")


if __name__ == "__main__":
    unittest.main()
