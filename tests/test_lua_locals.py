from __future__ import annotations

import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from tests.check_lua_locals import DEFAULT_LIMIT, FILE_LIMITS, check_repo, peak_main_locals

ROOT = Path(__file__).resolve().parents[1]


class LuaLocalsCeilingTests(unittest.TestCase):
    def test_sequential_do_blocks_reuse_local_slots(self) -> None:
        lines = ["do local x = 1 end\n"] * 210
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "seq.lua"
            path.write_text("".join(lines), encoding="utf-8")
            peak, total = peak_main_locals(path)
        self.assertEqual(total, 210)
        self.assertEqual(peak, 1)

    def test_nested_blocks_count_simultaneous_locals(self) -> None:
        code = "local a = 1\nlocal b = 2\ndo\n  local c = a + b\n  local d = c\nend\nlocal e = a\n"
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "nested.lua"
            path.write_text(code, encoding="utf-8")
            peak, total = peak_main_locals(path)
        self.assertEqual(total, 5)
        self.assertEqual(peak, 4)

    def test_check_repo_flags_ceiling_violation_and_stale_override(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            huck = root / "Huck"
            huck.mkdir(parents=True)
            (huck / "TooMany.lua").write_text(
                "".join(f"local v{i} = {i}\n" for i in range(10)),
                encoding="utf-8",
            )
            _results, violations = check_repo(
                root,
                default_limit=5,
                file_limits={"Huck/Missing.lua": 10},
            )
        self.assertTrue(any("Huck/TooMany.lua" in msg and "10 exceeds ceiling 5" in msg for msg in violations))
        self.assertTrue(any("Huck/Missing.lua" in msg and "stale" in msg for msg in violations))

    def test_repo_satisfies_ceiling_and_split_suites_stay_under_120(self) -> None:
        self.assertEqual(FILE_LIMITS, {})
        self.assertLessEqual(DEFAULT_LIMIT, 170)
        results, violations = check_repo(ROOT)
        self.assertEqual(violations, [])
        by_path = {res.path: res for res in results}
        self.assertIn("Huck/Huck.lua", by_path)
        self.assertLess(by_path["Huck/Huck.lua"].peak, 165)
        self.assertIn("tests/run.lua", by_path)
        self.assertLess(by_path["tests/run.lua"].peak, 120)
        suite_files = sorted((ROOT / "tests" / "lua").glob("*.lua"))
        self.assertGreaterEqual(len(suite_files), 9)
        for path in suite_files:
            rel = path.relative_to(ROOT).as_posix()
            self.assertIn(rel, by_path)
            self.assertLess(by_path[rel].peak, 120, f"{rel} peak locals {by_path[rel].peak} >= 120")


if __name__ == "__main__":
    unittest.main()
