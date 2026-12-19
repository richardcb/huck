from __future__ import annotations

import json
import shutil
import struct
import subprocess
import tempfile
import unittest
from pathlib import Path
from typing import Any

try:
    from PIL import Image
except ImportError:  # pragma: no cover - CI runs stdlib-only Python
    Image = None

ROOT = Path(__file__).resolve().parents[1]


class TestDumpUiScene(unittest.TestCase):
    @unittest.skipUnless(shutil.which("lua5.1") is not None, "lua5.1 not installed")
    def test_dump_ui_scene_outputs_valid_json(self) -> None:
        dumper = ROOT / "tests" / "dump_ui_scene.lua"
        with tempfile.TemporaryDirectory() as tmp:
            out_json = Path(tmp) / "scene.json"
            proc = subprocess.run(
                [
                    "lua5.1",
                    str(dumper),
                    "--mode",
                    "themes",
                    "--theme",
                    "ungoro",
                    "--root",
                    str(ROOT),
                    "--out",
                    str(out_json),
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr or proc.stdout)
            data = json.loads(out_json.read_text(encoding="utf-8"))
            self.assertEqual(data["sceneCount"], 3)
            ids = [s["id"] for s in data["scenes"]]
            self.assertEqual(ids, ["theme-ungoro", "theme-ungoro-settings", "theme-ungoro-collapsed"])
            for scene in data["scenes"]:
                self.assertGreater(len(scene["items"]), 20)
                self.assertIsNotNone(scene["bounds"])

    @unittest.skipUnless(shutil.which("lua5.1") is not None, "lua5.1 not installed")
    def test_dump_ui_scene_livepanel_and_scales_modes(self) -> None:
        dumper = ROOT / "tests" / "dump_ui_scene.lua"
        with tempfile.TemporaryDirectory() as tmp:
            lp_json = Path(tmp) / "lp.json"
            proc_lp = subprocess.run(
                ["lua5.1", str(dumper), "--mode", "livepanel", "--theme", "ungoro", "--root", str(ROOT), "--out", str(lp_json)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(proc_lp.returncode, 0, proc_lp.stderr or proc_lp.stdout)
            lp_data = json.loads(lp_json.read_text(encoding="utf-8"))
            self.assertEqual(lp_data["sceneCount"], 1)
            self.assertEqual(lp_data["scenes"][0]["id"], "livepanel-ungoro")
            self.assertIsNotNone(lp_data["scenes"][0]["livePanelSelfCheck"])

            sc_json = Path(tmp) / "scales.json"
            proc_sc = subprocess.run(
                ["lua5.1", str(dumper), "--mode", "scales", "--theme", "ungoro", "--root", str(ROOT), "--out", str(sc_json)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(proc_sc.returncode, 0, proc_sc.stderr or proc_sc.stdout)
            sc_data = json.loads(sc_json.read_text(encoding="utf-8"))
            self.assertEqual([s["id"] for s in sc_data["scenes"]], ["scale-ungoro-80", "scale-ungoro-100", "scale-ungoro-120"])
            widths = [s["bounds"]["r"] - s["bounds"]["l"] for s in sc_data["scenes"]]
            self.assertLess(widths[0], widths[1])
            self.assertLess(widths[1], widths[2])

    def test_all_media_tga_files_have_valid_pow2_headers(self) -> None:
        media_dir = ROOT / "Huck" / "Media"
        tga_files = sorted(media_dir.rglob("*.tga"))
        self.assertGreaterEqual(len(tga_files), 80, f"expected >= 80 TGA files, found {len(tga_files)}")
        for path in tga_files:
            data = path.read_bytes()
            self.assertGreaterEqual(len(data), 18, f"{path}: TGA shorter than 18-byte header")
            id_len, cmap_type, img_type = struct.unpack_from("<BBB", data, 0)
            w, h, bpp, desc = struct.unpack_from("<HHBB", data, 12)
            self.assertEqual((id_len, cmap_type, img_type), (0, 0, 2), f"{path}: expected uncompressed TGA type 2")
            self.assertGreater(w, 0, f"{path}: width must be positive")
            self.assertGreater(h, 0, f"{path}: height must be positive")
            self.assertEqual(w & (w - 1), 0, f"{path}: non-pow2 width {w}")
            self.assertEqual(h & (h - 1), 0, f"{path}: non-pow2 height {h}")
            self.assertLessEqual(w, 1024, f"{path}: width {w} exceeds 1024")
            self.assertLessEqual(h, 1024, f"{path}: height {h} exceeds 1024")
            self.assertIn(bpp, (24, 32), f"{path}: unsupported bpp {bpp}")
            expected_desc = 0x08 if bpp == 32 else 0x00
            self.assertEqual(desc, expected_desc, f"{path}: unexpected descriptor {desc:#x}")
            min_bytes = 18 + w * h * (bpp // 8)
            self.assertGreaterEqual(len(data), min_bytes, f"{path}: truncated pixel payload")

    @unittest.skipUnless(shutil.which("lua5.1") is not None, "lua5.1 not installed")
    def test_dump_ui_scene_all_four_modes_clean(self) -> None:
        dumper = ROOT / "tests" / "dump_ui_scene.lua"
        huck_dir = ROOT / "Huck"
        asset_map: dict[str, Path] = {}
        for disk_file in huck_dir.rglob("*"):
            if disk_file.is_file():
                rel_posix = disk_file.relative_to(huck_dir).as_posix().lower()
                asset_map[rel_posix] = disk_file
                if disk_file.suffix.lower() == ".tga":
                    asset_map[rel_posix[:-4]] = disk_file

        expected_counts = {
            "themes": 21,
            "tabs": 12,
            "livepanel": 7,
            "scales": 21,
        }
        fault_keys = ("overlap", "outside", "truncated", "straddle", "occluded")
        addon_prefix = "interface/addons/huck/"

        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            for mode, expected_count in expected_counts.items():
                out_json = tmp_dir / f"{mode}.json"
                proc = subprocess.run(
                    [
                        "lua5.1",
                        str(dumper),
                        "--mode",
                        mode,
                        "--root",
                        str(ROOT),
                        "--out",
                        str(out_json),
                    ],
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertEqual(proc.returncode, 0, f"{mode}: {proc.stderr or proc.stdout}")
                data: dict[str, Any] = json.loads(out_json.read_text(encoding="utf-8"))
                self.assertEqual(data["sceneCount"], expected_count, f"{mode}: unexpected sceneCount")
                for scene in data["scenes"]:
                    sid = scene["id"]
                    bounds = scene.get("bounds")
                    self.assertIsNotNone(bounds, f"{mode}/{sid}: missing bounds")
                    assert bounds is not None
                    self.assertGreater(bounds["r"] - bounds["l"], 0, f"{mode}/{sid}: zero width bounds")
                    self.assertGreater(bounds["t"] - bounds["b"], 0, f"{mode}/{sid}: zero height bounds")
                    self.assertGreater(len(scene.get("items", [])), 0, f"{mode}/{sid}: empty scene items")

                    for item in scene["items"]:
                        tex = item.get("texture")
                        if isinstance(tex, str):
                            norm = tex.replace("\\", "/").lower()
                            if norm.startswith(addon_prefix):
                                rel_tex = norm[len(addon_prefix):]
                                self.assertIn(rel_tex, asset_map, f"{mode}/{sid}: missing texture {tex}")

                    for check_key in ("selfCheck", "drawerSelfCheck", "livePanelSelfCheck"):
                        sc = scene.get(check_key)
                        if isinstance(sc, dict):
                            for fk in fault_keys:
                                self.assertEqual(
                                    sc.get(fk, 0),
                                    0,
                                    f"{mode}/{sid} {check_key} {fk}={sc.get(fk)} rows={sc.get('rows')}",
                                )


@unittest.skipUnless(Image is not None, "Pillow not installed")
class TestRenderUi(unittest.TestCase):
    def test_asset_resolver_case_insensitive_without_extension(self) -> None:
        from tests import render_ui

        resolver = render_ui.AssetResolver(ROOT)
        found = resolver.resolve(r"Interface\AddOns\Huck\Media\UnGoro\Banner")
        self.assertIsNotNone(found)
        assert found is not None
        self.assertTrue(found.is_file())
        self.assertEqual(found.suffix.lower(), ".tga")
        self.assertEqual(resolver.missing_addon_textures, set())

        missing = resolver.resolve(r"Interface\AddOns\Huck\Media\DoesNotExist")
        self.assertIsNone(missing)
        self.assertIn(r"Interface\AddOns\Huck\Media\DoesNotExist", resolver.missing_addon_textures)

    def test_sample_uv_texture_repeat_and_clamp(self) -> None:
        from tests import render_ui

        assert Image is not None
        src = Image.new("RGBA", (8, 8), (0, 0, 0, 255))
        src.putpixel((0, 0), (255, 0, 0, 255))
        src.putpixel((7, 7), (0, 255, 0, 255))

        tiled = render_ui._sample_uv_texture(src, 16, 16, [0.0, 2.0, 0.0, 2.0], wrap_h=True, wrap_v=True)
        self.assertEqual(tiled.size, (16, 16))
        self.assertEqual(tiled.getpixel((0, 0)), (255, 0, 0, 255))
        self.assertEqual(tiled.getpixel((8, 8)), (255, 0, 0, 255))

        clamped = render_ui._sample_uv_texture(src, 16, 16, [0.0, 2.0, 0.0, 2.0], wrap_h=False, wrap_v=False)
        self.assertEqual(clamped.size, (16, 16))

    @unittest.skipUnless(shutil.which("lua5.1") is not None, "lua5.1 not installed")
    def test_render_all_single_theme_end_to_end(self) -> None:
        from tests import render_ui

        assert Image is not None
        with tempfile.TemporaryDirectory() as tmp:
            out_dir = Path(tmp) / "renders"
            manifest = render_ui.render_all(
                repo_root=ROOT,
                out_dir=out_dir,
                mode="themes",
                theme="ungoro",
                write_contact_sheet=True,
            )
            self.assertEqual(manifest["sceneCount"], 3)
            self.assertEqual(manifest["missingAddonTextures"], [])
            self.assertEqual(manifest["contactSheet"], "contact-sheet.png")
            self.assertTrue((out_dir / "manifest.json").is_file())
            self.assertTrue((out_dir / "contact-sheet.png").is_file())

            disk_manifest = json.loads((out_dir / "manifest.json").read_text(encoding="utf-8"))
            ids = [s["id"] for s in disk_manifest["scenes"]]
            self.assertEqual(ids, ["theme-ungoro", "theme-ungoro-settings", "theme-ungoro-collapsed"])

            for entry in disk_manifest["scenes"]:
                png_path = out_dir / entry["file"]
                self.assertTrue(png_path.is_file(), f"missing {png_path}")
                with Image.open(png_path) as im:
                    self.assertGreater(im.width, 200)
                    self.assertGreater(im.height, 60)
                    extrema = im.convert("RGB").getextrema()
                    self.assertTrue(any(hi > lo for lo, hi in extrema), f"blank image {png_path}")


if __name__ == "__main__":
    unittest.main()
