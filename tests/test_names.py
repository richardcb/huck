from __future__ import annotations

import unittest
from pathlib import Path

from companion.legacy import LEGACY_ADDON_NAME

ROOT = Path(__file__).resolve().parents[1]

ALLOWED_DIRS = (
    ROOT / "docs" / "background",
    ROOT / "docs" / "prd",
)
ALLOWED_FILES = {
    ROOT / "docs" / "client-facts.md",
    ROOT / "docs" / "roadmap.md",
    ROOT / "docs" / "snapshot-schema.md",
    ROOT / "companion" / "legacy.py",
}
ALLOWED_FIXTURE_PREFIX = "legacy-"
README = ROOT / "README.md"
README_SECTION = f"Moving from {LEGACY_ADDON_NAME}"
HINT_FILE = ROOT / "Huck" / "Huck.lua"
HINT_LINE = (
    f"Huck: no saved data yet. If you used {LEGACY_ADDON_NAME}, "
    "quit WoW and run the migration in the README."
)
# .claude holds agent worktrees and .audit holds gitignored local renders/export previews.
SKIP_DIRS = {".git", "__pycache__", ".venv", "venv", ".claude", ".audit"}


def _in_readme_section(text: str, offset: int) -> bool:
    heading = f"## {README_SECTION}"
    start = text.find(heading)
    if start < 0:
        return False
    rest = text.find("\n## ", start + len(heading))
    end = len(text) if rest < 0 else rest
    return start <= offset < end


def _allowed(path: Path, text: str, offset: int, line: str) -> bool:
    if path in ALLOWED_FILES:
        return True
    for folder in ALLOWED_DIRS:
        try:
            path.relative_to(folder)
            return True
        except ValueError:
            pass
    if path.parent == ROOT / "tests" / "fixtures" and path.name.startswith(ALLOWED_FIXTURE_PREFIX):
        return True
    if path == README and _in_readme_section(text, offset):
        return True
    if HINT_LINE in line:
        return True
    if path.name == "ForeverProbe.lua" or path.parent.name == "ForeverProbe":
        stripped = line.lstrip()
        if stripped.startswith("--"):
            return True
    return False


class NameScanTests(unittest.TestCase):
    def test_no_stray_legacy_addon_name(self) -> None:
        needle = LEGACY_ADDON_NAME
        strays: list[str] = []
        for path in ROOT.rglob("*"):
            if not path.is_file():
                continue
            if any(part in SKIP_DIRS for part in path.parts):
                continue
            if path.suffix in {".png", ".jpg", ".ico", ".exe", ".dll"}:
                continue
            try:
                text = path.read_text(encoding="utf-8")
            except UnicodeDecodeError:
                continue
            start = 0
            while True:
                found = text.find(needle, start)
                if found < 0:
                    break
                line_start = text.rfind("\n", 0, found) + 1
                line_end = text.find("\n", found)
                if line_end < 0:
                    line_end = len(text)
                line = text[line_start:line_end]
                if not _allowed(path, text, found, line):
                    rel = path.relative_to(ROOT)
                    strays.append(f"{rel}:{line.strip()}")
                start = found + len(needle)
        self.assertEqual(strays, [], "legacy name leaked outside the allowlist:\n" + "\n".join(strays))


if __name__ == "__main__":
    unittest.main()
