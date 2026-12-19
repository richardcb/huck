from __future__ import annotations

from collections.abc import Callable
from pathlib import Path

from companion.legacy import LEGACY_OUTPUT_DIR_NAME

SAVED_VARIABLES_NAME = "Huck.lua"
OUTPUT_DIR_NAME = "Huck"
ITEMTREE_DIR = "ItemTree"
ITEMTREE_DATA_DIR = "ItemTree_Data"
DEFAULT_WOW_ROOT = Path(r"C:\Program Files (x86)\World of Warcraft")
DEFAULT_OUTPUT_DIR = Path.home() / OUTPUT_DIR_NAME


class ConfigError(ValueError):
    pass


def addons_dir(wow_root: Path) -> Path:
    return wow_root / "_forever_" / "Interface" / "AddOns"


def resolve_within_addons(wow_root: Path, *parts: str) -> Path:
    root = addons_dir(wow_root).resolve()
    candidate = addons_dir(wow_root).joinpath(*parts)
    try:
        resolved = candidate.resolve()
    except OSError as err:
        raise ConfigError("path inside _forever_/Interface/AddOns could not be resolved") from err
    if resolved == root or not resolved.is_relative_to(root):
        raise ConfigError("path escapes _forever_/Interface/AddOns")
    return resolved


def itemtree_dir(wow_root: Path) -> Path:
    return resolve_within_addons(wow_root, ITEMTREE_DIR)


def itemtree_data_dir(wow_root: Path) -> Path:
    return resolve_within_addons(wow_root, ITEMTREE_DATA_DIR)


def resolve_saved_variables(
    wow_root: Path | None,
    account: str | None,
    saved_variables: Path | None,
    missing: str = "error",
) -> Path | None:
    if saved_variables is not None:
        return saved_variables
    root = wow_root if wow_root is not None else DEFAULT_WOW_ROOT
    if account:
        path = expected_saved_variables(root, account)
        if path.is_file() or missing == "wait":
            return path
        where = f"{root / '_forever_' / 'WTF' / 'Account'}"
        raise ConfigError(f"no {SAVED_VARIABLES_NAME} under account {account!r} in {where}")
    matches = find_saved_variables(root)
    if len(matches) == 1:
        return matches[0]
    if len(matches) > 1:
        names = ", ".join(_account_name(path) for path in matches)
        raise ConfigError(
            f"found {SAVED_VARIABLES_NAME} in more than one account folder ({names}). "
            "Pass --account with one of those names."
        )
    if missing == "wait":
        return None
    where = f"{root / '_forever_' / 'WTF' / 'Account'}"
    raise ConfigError(
        f"no {SAVED_VARIABLES_NAME} under {where}. "
        "Pass --saved-variables or --account after the first /reload or logout."
    )


def expected_saved_variables(wow_root: Path, account: str) -> Path:
    return wow_root / "_forever_" / "WTF" / "Account" / account / "SavedVariables" / SAVED_VARIABLES_NAME


def find_saved_variables(wow_root: Path, account: str | None = None) -> list[Path]:
    account_root = wow_root / "_forever_" / "WTF" / "Account"
    if account:
        path = account_root / account / "SavedVariables" / SAVED_VARIABLES_NAME
        return [path] if path.is_file() else []
    if not account_root.is_dir():
        return []
    matches = sorted(account_root.glob(f"*/SavedVariables/{SAVED_VARIABLES_NAME}"))
    return [path for path in matches if path.is_file()]


def _account_name(saved_variables: Path) -> str:
    return saved_variables.parent.parent.name


def migrate_output_dir(
    home: Path | None = None,
    *,
    log: Callable[[str], None] = print,
) -> Path:
    root = home if home is not None else Path.home()
    dest = root / OUTPUT_DIR_NAME
    src = root / LEGACY_OUTPUT_DIR_NAME
    if dest.exists() and src.exists():
        log(f"warning: using {OUTPUT_DIR_NAME}; leftover {LEGACY_OUTPUT_DIR_NAME} was not moved")
        return dest
    if not dest.exists() and src.exists():
        try:
            src.rename(dest)
        except OSError as err:
            raise ConfigError(
                f"could not rename {LEGACY_OUTPUT_DIR_NAME} to {OUTPUT_DIR_NAME}: {err}. "
                "Quit the leftover watcher and try again."
            ) from err
    return dest
