from __future__ import annotations

import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from companion.legacy import LEGACY_OUTPUT_DIR_NAME
from companion.paths import (
    ITEMTREE_DATA_DIR,
    ITEMTREE_DIR,
    OUTPUT_DIR_NAME,
    ConfigError,
    addons_dir,
    find_saved_variables,
    itemtree_data_dir,
    itemtree_dir,
    migrate_output_dir,
    resolve_saved_variables,
    resolve_within_addons,
)


def write_sv(root: Path, account: str) -> Path:
    path = root / "_forever_" / "WTF" / "Account" / account / "SavedVariables" / "Huck.lua"
    path.parent.mkdir(parents=True)
    path.write_text("HuckDB = { [\"schemaVersion\"] = 1 }\n", encoding="utf-8")
    return path


class PathTests(unittest.TestCase):
    def test_itemtree_dirs_stay_contained_inside_addons(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            addons = addons_dir(root)
            (addons / ITEMTREE_DIR).mkdir(parents=True)
            (addons / ITEMTREE_DATA_DIR).mkdir(parents=True)
            self.assertEqual(itemtree_dir(root), (addons / ITEMTREE_DIR).resolve())
            self.assertEqual(itemtree_data_dir(root), (addons / ITEMTREE_DATA_DIR).resolve())
            with self.assertRaises(ConfigError) as ctx:
                resolve_within_addons(root, "..", "WTF")
            self.assertNotIn(str(root), str(ctx.exception))

    def test_itemtree_dir_rejects_symlink_escape(self) -> None:
        with TemporaryDirectory() as tmp:
            base = Path(tmp)
            root = base / "wow"
            outside = base / "outside"
            outside.mkdir()
            addons = addons_dir(root)
            addons.mkdir(parents=True)
            (addons / ITEMTREE_DATA_DIR).symlink_to(outside, target_is_directory=True)
            with self.assertRaises(ConfigError) as ctx:
                itemtree_data_dir(root)
            self.assertNotIn(str(base), str(ctx.exception))

    def test_discovers_single_account(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            expected = write_sv(root, "SYNTHETIC#1")
            self.assertEqual(resolve_saved_variables(root, None, None), expected)

    def test_account_flag_selects_one_of_many(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_sv(root, "SYNTHETIC#1")
            second = write_sv(root, "SYNTHETIC#2")
            self.assertEqual(resolve_saved_variables(root, "SYNTHETIC#2", None), second)

    def test_multiple_accounts_require_flag(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_sv(root, "SYNTHETIC#1")
            write_sv(root, "SYNTHETIC#2")
            with self.assertRaises(ConfigError) as ctx:
                resolve_saved_variables(root, None, None)
            message = str(ctx.exception)
            self.assertIn("--account", message)
            self.assertIn("SYNTHETIC#1", message)

    def test_saved_variables_overrides_discovery(self) -> None:
        with TemporaryDirectory() as tmp:
            explicit = Path(tmp) / "Huck.lua"
            explicit.write_text("HuckDB = {}\n", encoding="utf-8")
            self.assertEqual(
                resolve_saved_variables(Path(tmp) / "missing", None, explicit),
                explicit,
            )

    def test_missing_file_lists_nothing(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            self.assertEqual(find_saved_variables(root), [])
            with self.assertRaises(ConfigError):
                resolve_saved_variables(root, None, None)

    def test_wait_mode_returns_none_until_a_file_appears(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            self.assertIsNone(resolve_saved_variables(root, None, None, missing="wait"))
            expected = write_sv(root, "SYNTHETIC#1")
            self.assertEqual(resolve_saved_variables(root, None, None, missing="wait"), expected)

    def test_wait_mode_keeps_account_path_before_the_file_exists(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            path = (
                root
                / "_forever_"
                / "WTF"
                / "Account"
                / "SYNTHETIC#1"
                / "SavedVariables"
                / "Huck.lua"
            )
            self.assertEqual(
                resolve_saved_variables(root, "SYNTHETIC#1", None, missing="wait"),
                path,
            )
            self.assertFalse(path.exists())

    def test_renames_legacy_output_dir_without_reading_token(self) -> None:
        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            old = home / LEGACY_OUTPUT_DIR_NAME
            old.mkdir()
            token = old / "github.token"
            token.write_text("secret\n", encoding="utf-8")
            (old / "history.json").write_text("{}\n", encoding="utf-8")
            reads: list[Path] = []
            real_read = Path.read_bytes

            def wrapped(self: Path) -> bytes:
                reads.append(Path(self))
                return real_read(self)

            with patch.object(Path, "read_bytes", wrapped):
                dest = migrate_output_dir(home)
            self.assertEqual(dest, home / OUTPUT_DIR_NAME)
            self.assertTrue((home / OUTPUT_DIR_NAME / "github.token").is_file())
            self.assertTrue((home / OUTPUT_DIR_NAME / "history.json").is_file())
            self.assertFalse(old.exists())
            self.assertFalse(any(path.name == "github.token" for path in reads))

    def test_keeps_huck_when_both_output_dirs_exist(self) -> None:
        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            new = home / OUTPUT_DIR_NAME
            old = home / LEGACY_OUTPUT_DIR_NAME
            new.mkdir()
            old.mkdir()
            (new / "latest.json").write_text("{}\n", encoding="utf-8")
            (old / "history.json").write_text("{}\n", encoding="utf-8")
            logs: list[str] = []
            dest = migrate_output_dir(home, log=logs.append)
            self.assertEqual(dest, new)
            self.assertTrue(old.is_dir())
            self.assertEqual(len(logs), 1)
            self.assertIn(LEGACY_OUTPUT_DIR_NAME, logs[0])

    def test_rename_failure_is_config_error(self) -> None:
        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            old = home / LEGACY_OUTPUT_DIR_NAME
            old.mkdir()
            (old / "history.json").write_text("{}\n", encoding="utf-8")
            with patch.object(Path, "rename", side_effect=OSError(32, "in use")):
                with self.assertRaises(ConfigError) as ctx:
                    migrate_output_dir(home)
            message = str(ctx.exception)
            self.assertIn(LEGACY_OUTPUT_DIR_NAME, message)
            self.assertIn(OUTPUT_DIR_NAME, message)
            self.assertTrue(old.is_dir())


if __name__ == "__main__":
    unittest.main()
