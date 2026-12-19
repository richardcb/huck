from __future__ import annotations

import re
import subprocess
import sys
from collections.abc import Callable
from pathlib import Path

from companion.legacy import LEGACY_ADDON_NAME, LEGACY_GLOBAL_NAME, LEGACY_SAVED_VARIABLES_NAME
from companion.lua import GLOBAL_NAME, LuaParseError, lua_to_jsonable, parse_savedvariables
from companion.paths import SAVED_VARIABLES_NAME

EXIT_OK = 0
EXIT_CONFIG = 1

_LEADING_ASSIGNMENT = re.compile(
    r"^(\s*)" + re.escape(LEGACY_GLOBAL_NAME) + r"(\s*=)",
    re.MULTILINE,
)


def wow_is_running() -> bool:
    if sys.platform == "win32":
        creationflags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
        completed = subprocess.run(
            ["tasklist", "/FI", "IMAGENAME eq Wow.exe", "/FO", "CSV", "/NH"],
            capture_output=True,
            text=True,
            check=False,
            creationflags=creationflags,
        )
        for line in completed.stdout.splitlines():
            if line.lower().startswith('"wow.exe"'):
                return True
        return False
    try:
        completed = subprocess.run(
            ["pgrep", "-x", "Wow.exe"],
            capture_output=True,
            check=False,
        )
    except OSError:
        return False
    return completed.returncode == 0


def rewrite_leading_assignment(text: str) -> str:
    bom = ""
    body = text
    if body.startswith("\ufeff"):
        bom = "\ufeff"
        body = body[1:]
    new, count = _LEADING_ASSIGNMENT.subn(rf"\1{GLOBAL_NAME}\2", body, count=1)
    if count != 1:
        raise ValueError("leading SavedVariables assignment was not found")
    return bom + new


def is_this_addon_savedvariables(db: object) -> bool:
    if not isinstance(db, dict):
        return False
    version = db.get("schemaVersion")
    if isinstance(version, bool) or not isinstance(version, (int, float)):
        return False
    latest = db.get("latest")
    if not isinstance(latest, dict):
        return False
    return latest.get("addon") == LEGACY_ADDON_NAME


def _atomic_write(path: Path, text: str) -> None:
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(text, encoding="utf-8")
    tmp.replace(path)


def migrate_saved_variables(
    wow_root: Path,
    *,
    wow_running: Callable[[], bool] | None = None,
    log: Callable[[str], None] = print,
) -> int:
    running = wow_is_running if wow_running is None else wow_running
    if running():
        log("refused: Wow.exe is running. Quit WoW and try again.")
        return EXIT_CONFIG
    account_root = wow_root / "_forever_" / "WTF" / "Account"
    if not account_root.is_dir():
        return EXIT_OK
    index = 0
    for account_dir in sorted(path for path in account_root.iterdir() if path.is_dir()):
        saved = account_dir / "SavedVariables"
        old_path = saved / LEGACY_SAVED_VARIABLES_NAME
        if not old_path.is_file():
            continue
        index += 1
        new_path = saved / SAVED_VARIABLES_NAME
        if new_path.exists():
            log(f"{index} skipped (Huck.lua already exists)")
            continue
        try:
            text = old_path.read_text(encoding="utf-8")
            parsed = lua_to_jsonable(parse_savedvariables(text, global_name=LEGACY_GLOBAL_NAME))
        except (OSError, LuaParseError, UnicodeError):
            log(f"{index} skipped (not this add-on's data)")
            continue
        if not is_this_addon_savedvariables(parsed):
            log(f"{index} skipped (not this add-on's data)")
            continue
        try:
            rewritten = rewrite_leading_assignment(text)
        except ValueError:
            log(f"{index} skipped (not this add-on's data)")
            continue
        _atomic_write(new_path, rewritten)
        log(f"{index} migrated")
    return EXIT_OK
