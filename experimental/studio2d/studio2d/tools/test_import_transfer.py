import hashlib
import tempfile
import unittest
from pathlib import Path

import import_transfer


class TransferTests(unittest.TestCase):
    def test_bounded_lossless_programs(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "art.png"
            data = bytes(range(256)) * 137
            path.write_bytes(data)
            manifest, batches, status = import_transfer.compile_batches([path], "test-transfer")
            self.assertEqual(manifest["files"][0]["hash"], hashlib.sha256(data).hexdigest())
            self.assertTrue(all(len(code.encode()) <= import_transfer.SCRIPT_BYTES for code in batches))
            self.assertGreater(len(batches), 1)
            for offset in range(0, len(data), 4096):
                self.assertIn(data[offset:offset + 4096].hex(), "".join(batches))
            self.assertIn('"requireIntent":true', batches[-1])
            self.assertIn('"summary":true', batches[-1])
            self.assertNotIn('"import_start"', "".join(batches))
            self.assertIn("test-transfer", status)
            self.assertIn("value.requestId ==", status)
            self.assertIn(f"test-transfer-batch-{len(batches)}", status)
            self.assertNotIn("requestId:sub", status)

    def test_source_identity_and_limits(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "art.png"
            path.write_bytes(b"x")
            with self.assertRaises(ValueError):
                import_transfer.compile_batches([path, path], "test")
            with self.assertRaises(ValueError):
                import_transfer.compile_batches([path], "invalid]id")
            with self.assertRaises(ValueError):
                import_transfer.compile_batches([path], "test", {"large": "x" * 24000})


if __name__ == "__main__":
    unittest.main()
