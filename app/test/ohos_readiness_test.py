import tempfile
import unittest
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tool"))
from ohos_readiness import probe


class OhosReadinessTests(unittest.TestCase):
    def test_boundary_only_checkout_is_blocked(self):
        with tempfile.TemporaryDirectory() as folder:
            result = probe(Path(folder), hdc_path="missing-hdc")
        self.assertEqual(result["status"], "blocked")
        self.assertFalse(result["projectComplete"])
        self.assertIn("no real HAP artifact exists under the checkout", result["blockers"])

    def test_complete_markers_still_need_hap_and_device(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "entry/src/main").mkdir(parents=True)
            (root / "build-profile.json5").write_text("{}", encoding="utf-8")
            (root / "oh-package.json5").write_text("{}", encoding="utf-8")
            (root / "entry/src/main/module.json5").write_text("{}", encoding="utf-8")
            result = probe(root, hdc_path="missing-hdc")
        self.assertEqual(result["status"], "blocked")
        self.assertTrue(result["projectComplete"])
        self.assertIn("no real HAP artifact exists under the checkout", result["blockers"])


if __name__ == "__main__":
    unittest.main()
