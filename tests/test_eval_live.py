from __future__ import annotations

import io
import json
import tarfile
import tempfile
import unittest
from pathlib import Path
from unittest import mock

try:
    from PIL import Image
except ImportError:  # pragma: no cover - CI runs stdlib-only Python
    Image = None

from tests import eval_live

ROOT = Path(__file__).resolve().parents[1]


class TestEvalLive(unittest.TestCase):
    def test_validate_wow_dir_accepts_forever_root(self) -> None:
        p = eval_live.validate_wow_dir(r"C:\Program Files (x86)\World of Warcraft\_forever_\\")
        self.assertEqual(p, r"C:\Program Files (x86)\World of Warcraft\_forever_")
        self.assertEqual(
            eval_live.addon_dest_dir(p),
            r"C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\Huck",
        )
        self.assertEqual(
            eval_live.screenshots_dir(p),
            r"C:\Program Files (x86)\World of Warcraft\_forever_\Screenshots",
        )

    def test_validate_wow_dir_rejects_wtf_and_non_forever_paths(self) -> None:
        for bad in (
            "",
            r"C:\Program Files (x86)\World of Warcraft\_forever_\WTF",
            r"C:\Program Files (x86)\World of Warcraft\_forever_\WTF\Account",
            r"C:\Program Files (x86)\World of Warcraft\_classic_",
        ):
            with self.assertRaises(ValueError, msg=f"expected rejection for {bad!r}"):
                eval_live.validate_wow_dir(bad)

    def test_parse_iso_utc_handles_seven_digit_windows_timestamps(self) -> None:
        dt = eval_live.parse_iso_utc("2026-12-15T12:24:00.2532970Z")
        self.assertEqual(dt.year, 2026)
        self.assertEqual(dt.month, 12)
        self.assertEqual(dt.day, 15)
        self.assertEqual(dt.hour, 12)
        self.assertEqual(dt.minute, 24)
        self.assertEqual(dt.microsecond, 253297)

        dt_short = eval_live.parse_iso_utc("2026-12-15T12:24:00.5Z")
        self.assertEqual(dt_short.microsecond, 500000)

        dt_plain = eval_live.parse_iso_utc("2026-12-15T12:24:00Z")
        self.assertEqual(dt_plain.microsecond, 0)

    def test_validate_relative_addon_path_rejects_traversal_and_wtf(self) -> None:
        self.assertEqual(
            eval_live.validate_relative_addon_path(r"Media\Bronze\FloorTile.tga"),
            "Media/Bronze/FloorTile.tga",
        )
        for bad in ("", "../OtherAddon/a.lua", "/etc/passwd", r"C:\foo\bar", "WTF/Huck.lua", "SavedVariables/Huck.lua"):
            with self.assertRaises(ValueError, msg=f"expected rejection for {bad!r}"):
                eval_live.validate_relative_addon_path(bad)

    def test_build_huck_tarball_contains_only_huck_files(self) -> None:
        raw, files = eval_live.build_huck_tarball(ROOT)
        self.assertIn("Huck.toc", files)
        self.assertIn("Shots.lua", files)
        self.assertFalse(any("WTF" in f or "SavedVariables" in f for f in files))
        with tarfile.open(fileobj=io.BytesIO(raw), mode="r") as tf:
            names = tf.getnames()
            self.assertEqual(sorted(names), sorted(files))

    @unittest.skipUnless(Image is not None, "Pillow not installed")
    def test_build_live_contact_sheet_creates_crops_and_sheet(self) -> None:
        assert Image is not None
        with tempfile.TemporaryDirectory() as tmp:
            batch = Path(tmp)
            shots = []
            for idx, col in enumerate(((60, 90, 120), (120, 80, 60)), start=1):
                p = batch / f"WoWScrnShot_{idx}.png"
                Image.new("RGB", (640, 480), col).save(p)
                shots.append(p)
            info = eval_live.build_live_contact_sheet(batch, shots, labels=["bronze", "elwynn"], cols=2, thumb_width=160)
            self.assertIsNotNone(info)
            assert info is not None
            self.assertEqual(info["cropCount"], 2)
            self.assertTrue(Path(info["contactSheet"]).is_file())
            self.assertTrue((Path(info["cropsDir"]) / "bronze.png").is_file())
            self.assertTrue((Path(info["cropsDir"]) / "elwynn.png").is_file())

    def test_sync_clean_reports_unremoved_stale_files_and_guards_reparse_points(self) -> None:
        captured_scripts: list[str] = []

        def fake_ssh_ps(_host: str, script: str) -> str:
            captured_scripts.append(script)
            if "Remove-Item" in script:
                return "Media/OldA.tga\n"
            return ""

        fake_proc = mock.Mock(returncode=0, stderr=b"", stdout=b"")
        with (
            mock.patch.object(
                eval_live,
                "remote_list_huck_files",
                return_value=["Huck.toc", "Media/OldA.tga", "Media/LockedB.tga"],
            ),
            mock.patch.object(eval_live, "_ssh_ps", side_effect=fake_ssh_ps),
            mock.patch.object(eval_live.subprocess, "run", return_value=fake_proc),
        ):
            res = eval_live.sync_huck("eval-host", eval_live.DEFAULT_WOW_DIR, ROOT, clean=True)

        self.assertEqual(res["removedFiles"], ["Media/OldA.tga"])
        self.assertEqual(res["staleFiles"], ["Media/LockedB.tga"])
        clean_scripts = [s for s in captured_scripts if "Remove-Item" in s]
        self.assertEqual(len(clean_scripts), 1)
        self.assertIn("ReparsePoint", clean_scripts[0])
        self.assertIn("-ErrorAction Stop", clean_scripts[0])

    def test_sync_clean_chunks_large_stale_lists_under_cmd_limit(self) -> None:
        import base64

        stale = [f"Media/Biome{i:03d}/CornerAsset_{i:03d}.tga" for i in range(120)]
        captured_scripts: list[str] = []

        def fake_ssh_ps(_host: str, script: str) -> str:
            captured_scripts.append(script)
            return ""

        fake_proc = mock.Mock(returncode=0, stderr=b"", stdout=b"")
        with (
            mock.patch.object(eval_live, "remote_list_huck_files", return_value=["Huck.toc", *stale]),
            mock.patch.object(eval_live, "_ssh_ps", side_effect=fake_ssh_ps),
            mock.patch.object(eval_live.subprocess, "run", return_value=fake_proc),
        ):
            eval_live.sync_huck("eval-host", eval_live.DEFAULT_WOW_DIR, ROOT, clean=True)

        clean_scripts = [s for s in captured_scripts if "Remove-Item" in s]
        self.assertGreater(len(clean_scripts), 1)
        for script in clean_scripts:
            encoded = base64.b64encode(script.encode("utf-16-le")).decode("ascii")
            self.assertLess(len(encoded), 7000)

    def test_pull_still_writes_index_when_contact_sheet_raises(self) -> None:
        buf = io.BytesIO()
        with tarfile.open(fileobj=buf, mode="w") as tf:
            payload = b"not-a-valid-png"
            info = tarfile.TarInfo(name="WoWScrnShot_121526_232259.png")
            info.size = len(payload)
            tf.addfile(info, io.BytesIO(payload))
        fake_proc = mock.Mock(returncode=0, stdout=buf.getvalue(), stderr=b"")
        fake_status = {
            "recentScreenshots": [
                {
                    "name": "WoWScrnShot_121526_232259.png",
                    "size": 15,
                    "mtimeUtc": "2026-12-15T12:23:01.9994101Z",
                }
            ]
        }
        with tempfile.TemporaryDirectory() as tmp:
            with (
                mock.patch.object(eval_live, "remote_status", return_value=fake_status),
                mock.patch.object(eval_live.subprocess, "run", return_value=fake_proc),
                mock.patch.object(
                    eval_live,
                    "build_live_contact_sheet",
                    side_effect=OSError("cannot identify image file"),
                ),
            ):
                index = eval_live.pull_screenshots(
                    "eval-host",
                    eval_live.DEFAULT_WOW_DIR,
                    Path(tmp),
                    count=1,
                    contact_sheet=True,
                )
            self.assertEqual(index["count"], 1)
            self.assertIn("cannot identify image file", index.get("contactSheetError", ""))
            index_path = Path(index["batchDir"]) / "index.json"
            self.assertTrue(index_path.is_file())
            disk = json.loads(index_path.read_text(encoding="utf-8"))
            self.assertEqual(disk["count"], 1)
            self.assertIn("contactSheetError", disk)

    def test_main_requires_host_or_env(self) -> None:
        with mock.patch.dict("os.environ", {}, clear=True):
            err = io.StringIO()
            with mock.patch("sys.stderr", err):
                code = eval_live.main(["status"])
            self.assertEqual(code, 2)
            self.assertIn("HUCK_EVAL_HOST", err.getvalue())

        with (
            mock.patch.dict("os.environ", {"HUCK_EVAL_HOST": "env-eval-host"}, clear=True),
            mock.patch.object(eval_live, "remote_status", return_value={"ok": True}) as mocked,
            mock.patch("sys.stdout", io.StringIO()),
        ):
            code = eval_live.main(["status"])
            self.assertEqual(code, 0)
            mocked.assert_called_once_with("env-eval-host", eval_live.DEFAULT_WOW_DIR, count=10)


if __name__ == "__main__":
    unittest.main()
