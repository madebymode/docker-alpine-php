import json
import re
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import check_alma_patches


ROOT = Path(__file__).resolve().parents[2]
VERSIONS = ("7.2", "7.3", "7.4", "8.0", "8.1")


class AlmaPatchTests(unittest.TestCase):
    def test_all_eol_images_select_cumulative_and_security_prerequisite_patches(self):
        spec = """Patch1: php-7.4.0-httpd.patch
Patch240: php-cve-2026-7260.patch
Patch241: php-gh22643.patch
Patch242: php-from-8.2.34.patch
Patch243: php-ghsa-w8hw-w9fx-j79w-74.patch
Patch300: php-5.6.3-datetests.patch
Patch700: php-cve-2026-126714.patch
"""
        expected = ["php-cve-2026-7260.patch", "php-gh22643.patch",
                    "php-from-8.2.34.patch", "php-ghsa-w8hw-w9fx-j79w-74.patch",
                    "php-cve-2026-126714.patch"]
        for version in VERSIONS:
            for sapi in ("cli", "fpm"):
                with self.subTest(version=version, sapi=sapi):
                    dockerfile = (ROOT / sapi / version / "Dockerfile").read_text()
                    program = re.search(r"awk '([^']+)' /tmp/php.spec", dockerfile)[1]
                    result = subprocess.run(["awk", program], input=spec, text=True,
                                            capture_output=True, check=True)
                    self.assertEqual(result.stdout.splitlines(), expected)

    def test_every_eol_branch_has_a_pinned_commit_and_both_image_families(self):
        pins = json.loads((ROOT / ".github/alma-patches.json").read_text())
        self.assertEqual(set(pins), set(VERSIONS))
        self.assertEqual(set(check_alma_patches.EOL_VERSIONS), set(VERSIONS))
        for version in VERSIONS:
            self.assertRegex(pins[version]["commit"], r"^[0-9a-f]{40}$")
            for sapi in ("cli", "fpm"):
                self.assertTrue((ROOT / sapi / version / "Dockerfile").is_file())

    def test_failed_branch_check_does_not_publish_partial_updates(self):
        with tempfile.TemporaryDirectory() as directory:
            pins = Path(directory) / "pins.json"
            original = '{"existing": "unchanged"}\n'
            pins.write_text(original)
            heads = ["a" * 40, RuntimeError("upstream unavailable"), *["b" * 40] * 3]
            with patch.object(check_alma_patches, "ALMA_PATCHES_FILE", pins), \
                    patch.object(check_alma_patches, "get_branch_head", side_effect=heads):
                self.assertEqual(check_alma_patches.main(), 1)
            self.assertEqual(pins.read_text(), original)

    def test_successful_check_updates_all_branches(self):
        with tempfile.TemporaryDirectory() as directory:
            pins = Path(directory) / "pins.json"
            with patch.object(check_alma_patches, "ALMA_PATCHES_FILE", pins), \
                    patch.object(check_alma_patches, "get_branch_head", return_value="a" * 40):
                self.assertEqual(check_alma_patches.main(), 0)
            self.assertEqual(set(json.loads(pins.read_text())), set(VERSIONS))
