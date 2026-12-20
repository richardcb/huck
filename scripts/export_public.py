"""Export a clean, player-focused public tree for richardcb/huck and build release archives."""

from __future__ import annotations

import argparse
import hashlib
import re
import shutil
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

PUBLIC_ROOT_FILES: tuple[str, ...] = (
    ".gitignore",
    ".luacheckrc",
    ".pkgmeta",
    "CONTRIBUTING.md",
    "LICENSE",
    "README.md",
    "SECURITY.md",
    "companion.bat",
    "install.bat",
    "pyproject.toml",
    "uninstall.bat",
)

PUBLIC_DIRS: tuple[str, ...] = (
    ".github/ISSUE_TEMPLATE",
    ".github/workflows",
    "Huck",
    "coach",
    "companion",
    "docs/assets",
    "docs/curseforge",
    "scripts",
    "tests",
)

PUBLIC_EXTRA_FILES: tuple[str, ...] = (
    "docs/snapshot-schema.md",
)

COMPANION_ZIP_ROOT_FILES: tuple[str, ...] = (
    "LICENSE",
    "README.md",
    "companion.bat",
    "install.bat",
    "pyproject.toml",
    "uninstall.bat",
)

COMPANION_ZIP_DIRS: tuple[str, ...] = (
    "coach",
    "companion",
)

SKIP_DIR_NAMES = frozenset({"__pycache__", ".git", ".mypy_cache", ".ruff_cache", ".audit", ".venv", "venv"})
SKIP_FILE_NAMES = frozenset({".DS_Store", "Thumbs.db"})
BINARY_SUFFIXES = frozenset({".png", ".jpg", ".jpeg", ".gif", ".tga", ".blp", ".ico", ".zip", ".whl", ".pyc"})

PRIVATE_MARKERS: tuple[tuple[str, re.Pattern[str]], ...] = (
    ("personal ssh host", re.compile(r"\bpudding-pop\b", re.IGNORECASE)),
    ("personal windows user path", re.compile(r"C:\\Users\\Richard\b", re.IGNORECASE)),
    ("private snapshots repo", re.compile(r"richardcb/forever-snapshots", re.IGNORECASE)),
    ("personal macOS username", re.compile(r"/Users/richardberry\b", re.IGNORECASE)),
    ("institutional email domain", re.compile(r"newcastle\.edu\.au", re.IGNORECASE)),
    ("personal email", re.compile(r"richard(?:berry41@hotmail|\\.berryc@gmail)\.com", re.IGNORECASE)),
)


def read_addon_version(repo_root: Path) -> str:
    toc = (repo_root / "Huck" / "Huck.toc").read_text(encoding="utf-8")
    for line in toc.splitlines():
        if line.startswith("## Version:"):
            version = line.split(":", 1)[1].strip()
            if version:
                return version
    raise ValueError("Could not find '## Version:' in Huck/Huck.toc")


def _iter_clean_files(base: Path) -> list[Path]:
    files: list[Path] = []
    for path in sorted(base.rglob("*")):
        if not path.is_file():
            continue
        rel = path.relative_to(base)
        if any(part in SKIP_DIR_NAMES for part in rel.parts):
            continue
        if path.name in SKIP_FILE_NAMES or path.suffix == ".pyc":
            continue
        files.append(path)
    return files


def export_public_tree(repo_root: Path, dest: Path, *, clean: bool = False) -> list[Path]:
    if clean and dest.exists():
        shutil.rmtree(dest)
    dest.mkdir(parents=True, exist_ok=True)
    copied: list[Path] = []

    for rel_file in (*PUBLIC_ROOT_FILES, *PUBLIC_EXTRA_FILES):
        src = repo_root / rel_file
        if not src.is_file():
            raise FileNotFoundError(f"Expected public file missing: {src}")
        target = dest / rel_file
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, target)
        copied.append(target)

    for rel_dir in PUBLIC_DIRS:
        src_dir = repo_root / rel_dir
        if not src_dir.is_dir():
            raise FileNotFoundError(f"Expected public directory missing: {src_dir}")
        for src in _iter_clean_files(src_dir):
            rel = src.relative_to(repo_root)
            target = dest / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, target)
            copied.append(target)

    return copied


def scan_tree_for_private_markers(root: Path) -> list[str]:
    findings: list[str] = []
    for path in _iter_clean_files(root):
        if path.suffix.lower() in BINARY_SUFFIXES:
            continue
        rel = path.relative_to(root).as_posix()
        if rel in {"scripts/export_public.py", "tests/test_public_export.py"}:
            continue
        try:
            text = path.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue
        for label, pattern in PRIVATE_MARKERS:
            if pattern.search(text):
                findings.append(f"{rel}: matched {label}")
    return findings


def build_addon_zip(repo_root: Path, out_dir: Path, version: str) -> Path:
    out_dir.mkdir(parents=True, exist_ok=True)
    zip_path = out_dir / f"Huck-{version}.zip"
    huck_dir = repo_root / "Huck"
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for path in _iter_clean_files(huck_dir):
            arcname = path.relative_to(repo_root).as_posix()
            zf.write(path, arcname)
    return zip_path


def build_companion_zip(repo_root: Path, out_dir: Path, version: str) -> Path:
    out_dir.mkdir(parents=True, exist_ok=True)
    zip_path = out_dir / f"Huck-Companion-{version}.zip"
    prefix = f"Huck-Companion-{version}"
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for rel_file in COMPANION_ZIP_ROOT_FILES:
            src = repo_root / rel_file
            zf.write(src, f"{prefix}/{rel_file}")
        for rel_dir in COMPANION_ZIP_DIRS:
            for src in _iter_clean_files(repo_root / rel_dir):
                rel = src.relative_to(repo_root).as_posix()
                zf.write(src, f"{prefix}/{rel}")
    return zip_path


def write_sha256sums(out_dir: Path, files: list[Path]) -> Path:
    lines: list[str] = []
    for path in sorted(files, key=lambda p: p.name):
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        lines.append(f"{digest}  {path.name}")
    sums_path = out_dir / "SHA256SUMS"
    sums_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return sums_path


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Export clean public tree and build Huck release zips.")
    parser.add_argument("--repo-root", type=Path, default=ROOT)
    parser.add_argument("--dest", type=Path, default=None, help="Target folder for clean public repo export.")
    parser.add_argument("--clean", action="store_true", help="Remove existing --dest before exporting.")
    parser.add_argument("--build-archives", action="store_true", help="Also build add-on and companion release zips.")
    parser.add_argument("--archives-only", action="store_true", help="Build release zips without exporting a repo tree.")
    parser.add_argument("--addon-only", action="store_true", help="Build only Huck-<version>.zip.")
    parser.add_argument("--companion-only", action="store_true", help="Build only Huck-Companion-<version>.zip.")
    parser.add_argument("--out-dir", type=Path, default=None, help="Output folder for release zips and SHA256SUMS.")
    parser.add_argument("--version", default=None, help="Release version (default: read from Huck/Huck.toc).")
    args = parser.parse_args(argv)

    repo_root: Path = args.repo_root.resolve()
    version: str = args.version or read_addon_version(repo_root)

    if not args.archives_only:
        if args.dest is None:
            print("error: --dest is required unless --archives-only is set", file=sys.stderr)
            return 2
        dest = args.dest.resolve()
        copied = export_public_tree(repo_root, dest, clean=args.clean)
        findings = scan_tree_for_private_markers(dest)
        if findings:
            print("Private markers detected in exported tree:", file=sys.stderr)
            for item in findings:
                print(f"  - {item}", file=sys.stderr)
            return 1
        print(f"Exported {len(copied)} files cleanly to {dest} (0 private markers).")

    if args.build_archives or args.archives_only:
        out_dir = (args.out_dir or (args.dest / "dist" if args.dest else repo_root / "dist")).resolve()
        built: list[Path] = []
        if not args.companion_only:
            built.append(build_addon_zip(repo_root, out_dir, version))
        if not args.addon_only:
            built.append(build_companion_zip(repo_root, out_dir, version))
        sums = write_sha256sums(out_dir, built)
        for path in built:
            print(f"Built {path} ({path.stat().st_size} bytes)")
        print(f"Wrote {sums}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
