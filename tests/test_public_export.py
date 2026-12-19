from __future__ import annotations

import hashlib
import unittest
import zipfile
from pathlib import Path
from tempfile import TemporaryDirectory

from scripts.export_public import (
    ROOT,
    build_addon_zip,
    build_companion_zip,
    export_public_tree,
    read_addon_version,
    scan_tree_for_private_markers,
    write_sha256sums,
)


class PublicExportTests(unittest.TestCase):
    def test_export_public_tree_excludes_private_dev_files_and_passes_scan(self) -> None:
        with TemporaryDirectory() as tmp:
            dest = Path(tmp) / "huck-public"
            copied = export_public_tree(ROOT, dest)
            self.assertGreater(len(copied), 50)
            self.assertTrue((dest / "Huck" / "Huck.toc").is_file())
            self.assertTrue((dest / "LICENSE").is_file())
            self.assertTrue((dest / "README.md").is_file())
            self.assertTrue((dest / "docs" / "curseforge" / "description.md").is_file())
            self.assertTrue((dest / "docs" / "curseforge" / "media" / "hero-overview.png").is_file())

            for forbidden in ("docs/prd", "docs/background", "AGENTS.md", ".cursor", "ForeverProbe", ".audit"):
                self.assertFalse((dest / forbidden).exists(), f"{forbidden} should not be exported")

            findings = scan_tree_for_private_markers(dest)
            self.assertEqual(findings, [])

    def test_scan_catches_private_markers(self) -> None:
        with TemporaryDirectory() as tmp:
            base = Path(tmp)
            (base / "leak.txt").write_text("ssh pudding-pop and C:\\Users\\Richard\n", encoding="utf-8")
            findings = scan_tree_for_private_markers(base)
            self.assertEqual(len(findings), 2)

    def test_release_zips_and_sha256sums(self) -> None:
        version = read_addon_version(ROOT)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            addon_zip = build_addon_zip(ROOT, out, version)
            comp_zip = build_companion_zip(ROOT, out, version)
            sums = write_sha256sums(out, [addon_zip, comp_zip])

            with zipfile.ZipFile(addon_zip) as zf:
                names = zf.namelist()
                self.assertIn("Huck/Huck.toc", names)
                self.assertIn("Huck/Huck_Forever.toc", names)
                self.assertTrue(all(name.startswith("Huck/") for name in names))
                self.assertFalse(any(name.endswith((".py", ".bat")) for name in names))

            with zipfile.ZipFile(comp_zip) as zf:
                names = zf.namelist()
                prefix = f"Huck-Companion-{version}/"
                self.assertIn(f"{prefix}install.bat", names)
                self.assertIn(f"{prefix}pyproject.toml", names)
                self.assertIn(f"{prefix}LICENSE", names)
                self.assertIn(f"{prefix}companion/setup.py", names)
                self.assertIn(f"{prefix}coach/COACH.md", names)
                self.assertFalse(any("__pycache__" in name or name.endswith(".pyc") for name in names))

            lines = [line.strip() for line in sums.read_text(encoding="utf-8").splitlines() if line.strip()]
            self.assertEqual(len(lines), 2)
            for line in lines:
                digest, fname = line.split("  ", 1)
                expected = hashlib.sha256((out / fname).read_bytes()).hexdigest()
                self.assertEqual(digest, expected)


if __name__ == "__main__":
    unittest.main()
