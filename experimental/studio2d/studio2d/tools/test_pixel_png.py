"""Independent Pillow/zlib oracle for the plugin's shipped PNG implementation."""
from pathlib import Path
import random
import struct
import subprocess
import tempfile
import unittest
import zlib
from PIL import Image

import build

ROOT = Path(__file__).resolve().parents[2]
LUNE = build.tool("lune")


class PixelPNGTests(unittest.TestCase):
    def decodes(self, image, **options):
        with tempfile.TemporaryDirectory(prefix="studio2d-png-") as directory:
            path = Path(directory)
            image.save(path / "in.png", **options)
            expected = Image.open(path / "in.png").convert("RGBA")
            (path / "pixels.bin").write_bytes(expected.tobytes())
            result = subprocess.run(
                [LUNE, "run", "studio2d/tools/check_png.luau", str(path / "in.png"), str(path / "pixels.bin")],
                cwd=ROOT, capture_output=True, text=True, timeout=60,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertEqual(result.stdout.split()[:2], [str(expected.width), str(expected.height)])

    def test_rgba_filters_and_compression(self):
        rng = random.Random(17)
        for level in (0, 1, 6, 9):
            with self.subTest(level=level):
                image = Image.frombytes("RGBA", (73, 47), bytes(rng.randrange(256) for _ in range(73 * 47 * 4)))
                self.decodes(image, compress_level=level)

    def test_modes_and_transparency(self):
        for mode in ("RGB", "RGBA", "L", "LA"):
            with self.subTest(mode=mode):
                self.decodes(Image.new(mode, (19, 25), 73))
        self.decodes(Image.new("RGB", (19, 25), (10, 20, 30)), transparency=(10, 20, 30))
        self.decodes(Image.new("L", (19, 25), 73), transparency=73)
        for bits in (1, 2, 4, 8):
            with self.subTest(bits=bits):
                image = Image.new("P", (17, 11))
                image.putpalette([v for i in range(256) for v in (i, 255-i, i//2)])
                image.putdata([i % (2 ** bits) for i in range(17 * 11)])
                self.decodes(image, bits=bits, transparency=bytes(range(2 ** bits)))

    def test_tall_reference_and_repetition(self):
        self.decodes(Image.new("RGBA", (576, 1040), (10, 30, 80, 128)))

    def test_rejects_bad_crc_truncation_and_bombs(self):
        def chunk(kind, body):
            return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
        header = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 6, 0, 0, 0))
        end = chunk(b"IEND", b"")
        cases = [b"not png", header[:-1], header + chunk(b"IDAT", zlib.compress(b"\0" * 5000)) + end,
                 header + chunk(b"IDAT", zlib.compress(b"\0" * 5))[:-1] + b"x" + end,
                 header + chunk(b"IDAT", zlib.compress(b"\0" * 5)) + end + b"trailing"]
        with tempfile.TemporaryDirectory(prefix="studio2d-png-bad-") as directory:
            for index, contents in enumerate(cases):
                path = Path(directory) / f"bad-{index}.png"
                path.write_bytes(contents)
                result = subprocess.run([LUNE, "run", "studio2d/tools/check_png.luau", str(path), "reject"], cwd=ROOT, capture_output=True, text=True, timeout=10)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
