from __future__ import annotations

import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from companion import __main__ as companion_main
from companion.legacy import LEGACY_GLOBAL_NAME, LEGACY_SAVED_VARIABLES_NAME
from companion.lua import parse_savedvariables
from companion.migrate import migrate_saved_variables, rewrite_leading_assignment
from companion.paths import SAVED_VARIABLES_NAME
from companion.service import EXIT_CONFIG, EXIT_OK

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = Path(__file__).parent / "fixtures"
ACCOUNT = "12345678#1"
ACCOUNT_TWO = "87654321#1"


def _sv_dir(wow: Path, account: str) -> Path:
    path = wow / "_forever_" / "WTF" / "Account" / account / "SavedVariables"
    path.mkdir(parents=True, exist_ok=True)
    return path


class MigrateTests(unittest.TestCase):
    def test_rewrites_leading_assignment_only(self) -> None:
        original = (FIXTURES / "legacy-forevercompanion.lua").read_text(encoding="utf-8")
        rewritten = rewrite_leading_assignment(original)
        self.assertTrue(rewritten.startswith("HuckDB ="))
        self.assertEqual(
            rewritten.replace("HuckDB =", f"{LEGACY_GLOBAL_NAME} =", 1),
            original,
        )
        parse_savedvariables(rewritten)

    def test_migrates_marked_file_and_leaves_original(self) -> None:
        lua = (FIXTURES / "legacy-forevercompanion.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            wow = Path(tmp) / "World of Warcraft"
            saved = _sv_dir(wow, ACCOUNT)
            old = saved / LEGACY_SAVED_VARIABLES_NAME
            old.write_text(lua, encoding="utf-8")
            logs: list[str] = []
            code = migrate_saved_variables(wow, wow_running=lambda: False, log=logs.append)
            new = saved / SAVED_VARIABLES_NAME
            self.assertEqual(code, EXIT_OK)
            self.assertTrue(new.is_file())
            self.assertEqual(old.read_text(encoding="utf-8"), lua)
            self.assertEqual(
                new.read_text(encoding="utf-8").replace("HuckDB =", f"{LEGACY_GLOBAL_NAME} =", 1),
                lua,
            )
            self.assertEqual(logs, ["1 migrated"])

    def test_skips_when_huck_lua_exists(self) -> None:
        lua = (FIXTURES / "legacy-forevercompanion.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            wow = Path(tmp) / "World of Warcraft"
            saved = _sv_dir(wow, ACCOUNT)
            (saved / LEGACY_SAVED_VARIABLES_NAME).write_text(lua, encoding="utf-8")
            existing = saved / SAVED_VARIABLES_NAME
            existing.write_text("HuckDB = { already = true }\n", encoding="utf-8")
            before = existing.read_text(encoding="utf-8")
            logs: list[str] = []
            code = migrate_saved_variables(wow, wow_running=lambda: False, log=logs.append)
            self.assertEqual(code, EXIT_OK)
            self.assertEqual(existing.read_text(encoding="utf-8"), before)
            self.assertEqual(logs, ["1 skipped (Huck.lua already exists)"])

    def test_skips_other_addon_table(self) -> None:
        lua = (FIXTURES / "legacy-other-addon.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            wow = Path(tmp) / "World of Warcraft"
            saved = _sv_dir(wow, ACCOUNT)
            old = saved / LEGACY_SAVED_VARIABLES_NAME
            old.write_text(lua, encoding="utf-8")
            logs: list[str] = []
            code = migrate_saved_variables(wow, wow_running=lambda: False, log=logs.append)
            self.assertEqual(code, EXIT_OK)
            self.assertFalse((saved / SAVED_VARIABLES_NAME).exists())
            self.assertEqual(old.read_text(encoding="utf-8"), lua)
            self.assertEqual(logs, ["1 skipped (not this add-on's data)"])

    def test_refuses_when_wow_is_running(self) -> None:
        lua = (FIXTURES / "legacy-forevercompanion.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            wow = Path(tmp) / "World of Warcraft"
            saved = _sv_dir(wow, ACCOUNT)
            old = saved / LEGACY_SAVED_VARIABLES_NAME
            old.write_text(lua, encoding="utf-8")
            logs: list[str] = []
            code = migrate_saved_variables(wow, wow_running=lambda: True, log=logs.append)
            self.assertEqual(code, EXIT_CONFIG)
            self.assertFalse((saved / SAVED_VARIABLES_NAME).exists())
            self.assertEqual(old.read_text(encoding="utf-8"), lua)
            self.assertEqual(logs, ["refused: Wow.exe is running. Quit WoW and try again."])

    def test_numbers_folders_without_names(self) -> None:
        lua = (FIXTURES / "legacy-forevercompanion.lua").read_text(encoding="utf-8")
        other = (FIXTURES / "legacy-other-addon.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            wow = Path(tmp) / "World of Warcraft"
            first = _sv_dir(wow, ACCOUNT)
            second = _sv_dir(wow, ACCOUNT_TWO)
            (first / LEGACY_SAVED_VARIABLES_NAME).write_text(lua, encoding="utf-8")
            (second / LEGACY_SAVED_VARIABLES_NAME).write_text(other, encoding="utf-8")
            logs: list[str] = []
            migrate_saved_variables(wow, wow_running=lambda: False, log=logs.append)
            joined = "\n".join(logs)
            self.assertNotIn(ACCOUNT, joined)
            self.assertNotIn(ACCOUNT_TWO, joined)
            self.assertTrue(any(line.startswith("1 ") for line in logs))
            self.assertTrue(any(line.startswith("2 ") for line in logs))

    def test_migrate_cli(self) -> None:
        lua = (FIXTURES / "legacy-forevercompanion.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            wow = Path(tmp) / "World of Warcraft"
            saved = _sv_dir(wow, ACCOUNT)
            (saved / LEGACY_SAVED_VARIABLES_NAME).write_text(lua, encoding="utf-8")
            with patch("companion.migrate.wow_is_running", return_value=False):
                code = companion_main.main(["--migrate", "--wow-root", str(wow)])
            self.assertEqual(code, EXIT_OK)
            self.assertTrue((saved / SAVED_VARIABLES_NAME).is_file())


if __name__ == "__main__":
    unittest.main()
