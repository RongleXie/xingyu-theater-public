import hashlib
import tempfile
import unittest
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tool'))
from source_fingerprint import canonical_bytes
from release_manifest import text_digest


class ReleaseManifestTests(unittest.TestCase):
    def test_lockfile_digest_is_stable_across_line_endings(self):
        with tempfile.TemporaryDirectory() as folder:
            lf = Path(folder) / 'pubspec.lock'
            crlf = Path(folder) / 'pubspec-copy.lock'
            lf.write_bytes(b'packages:\n  flutter:\n    version: \"3.0\"\n')
            crlf.write_bytes(lf.read_bytes().replace(b'\n', b'\r\n'))
            self.assertEqual(text_digest(lf), text_digest(crlf))
            self.assertEqual(canonical_bytes(lf), canonical_bytes(crlf))

    def test_source_text_is_normalized_but_binary_is_exact(self):
        with tempfile.TemporaryDirectory() as folder:
            lf = Path(folder) / 'source.dart'
            crlf = Path(folder) / 'copy.dart'
            lf.write_bytes(b'void main() {}\n')
            crlf.write_bytes(b'void main() {}\r\n')
            self.assertEqual(canonical_bytes(lf), canonical_bytes(crlf))

            png = Path(folder) / 'image.png'
            png_crlf = Path(folder) / 'copy.png'
            png.write_bytes(b'\x89PNG\x00\r\n\x1a\n')
            png_crlf.write_bytes(b'\x89PNG\x00\n\x1a\n')
            self.assertNotEqual(canonical_bytes(png), canonical_bytes(png_crlf))
            png_changed = Path(folder) / 'changed.png'
            png_changed.write_bytes(b'\x89PNG\n\x1a\n')
            self.assertNotEqual(canonical_bytes(png), canonical_bytes(png_changed))


if __name__ == '__main__':
    unittest.main()
