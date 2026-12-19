from __future__ import annotations

import argparse
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Mapping, Sequence

DEFAULT_LIMIT = 170
FILE_LIMITS: dict[str, int] = {}
SCAN_DIRS = ("ForeverProbe", "Huck", "tests")
_LOCAL_ROW_RE = re.compile(r"^\s*\d+\s+\S+\s+(\d+)\s+(\d+)")


@dataclass(frozen=True)
class LocalCountResult:
    path: str
    peak: int
    total: int
    limit: int

    @property
    def ok(self) -> bool:
        return self.peak <= self.limit


def parse_luac_main_locals(listing: str) -> tuple[int, int]:
    """Return (peak_simultaneous, total_declared) locals in the main chunk of `luac5.1 -l -l -p` output."""
    in_locals = False
    spans: list[tuple[int, int]] = []
    for line in listing.splitlines():
        if line.startswith("function <"):
            break
        if line.startswith("locals ("):
            in_locals = True
            continue
        if in_locals:
            if line.startswith("upvalues (") or line == "":
                in_locals = False
                continue
            match = _LOCAL_ROW_RE.match(line)
            if match is not None:
                spans.append((int(match.group(1)), int(match.group(2))))
    if not spans:
        return 0, 0
    events: list[tuple[int, int]] = []
    for start_pc, end_pc in spans:
        events.append((start_pc, 1))
        events.append((end_pc, -1))
    # Active interval [start_pc, end_pc] is inclusive: process activations (+1) before expirations (-1).
    events.sort(key=lambda item: (item[0], -item[1]))
    current = 0
    peak = 0
    for _pc, delta in events:
        current += delta
        if current > peak:
            peak = current
    return peak, len(spans)


def peak_main_locals(path: Path) -> tuple[int, int]:
    proc = subprocess.run(
        ["luac5.1", "-l", "-l", "-p", str(path)],
        check=False,
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        detail = (proc.stderr or proc.stdout or f"exit {proc.returncode}").strip()
        raise RuntimeError(f"luac5.1 failed for {path}: {detail}")
    return parse_luac_main_locals(proc.stdout)


def discover_lua_files(root: Path) -> list[Path]:
    found: list[Path] = []
    fixtures_dir = root / "tests" / "fixtures"
    for folder in SCAN_DIRS:
        base = root / folder
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*.lua")):
            if not path.is_file():
                continue
            if path.is_relative_to(fixtures_dir):
                continue
            found.append(path)
    return found


def check_repo(
    root: Path,
    *,
    default_limit: int = DEFAULT_LIMIT,
    file_limits: Mapping[str, int] = FILE_LIMITS,
) -> tuple[list[LocalCountResult], list[str]]:
    files = discover_lua_files(root)
    seen_rel: set[str] = set()
    results: list[LocalCountResult] = []
    violations: list[str] = []

    for path in files:
        rel = path.relative_to(root).as_posix()
        seen_rel.add(rel)
        limit = file_limits.get(rel, default_limit)
        peak, total = peak_main_locals(path)
        result = LocalCountResult(path=rel, peak=peak, total=total, limit=limit)
        results.append(result)
        if not result.ok:
            violations.append(f"{rel}: peak main-chunk locals {peak} exceeds ceiling {limit} (total {total})")

    for configured in sorted(file_limits):
        if configured not in seen_rel:
            violations.append(f"{configured}: stale FILE_LIMITS override (file not found)")

    return results, violations


def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Enforce Lua 5.1 main-chunk local-count ceilings via luac5.1.")
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--limit", type=int, default=DEFAULT_LIMIT)
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args(argv)

    results, violations = check_repo(args.root, default_limit=args.limit)
    if args.verbose:
        for res in sorted(results, key=lambda item: (-item.peak, item.path)):
            status = "OK" if res.ok else "FAIL"
            print(f"{status:4s} {res.peak:3d}/{res.limit:3d} peak ({res.total:3d} total) {res.path}")

    if violations:
        for msg in violations:
            print(f"ERROR: {msg}", file=sys.stderr)
        return 1

    max_res = max(results, key=lambda item: item.peak) if results else None
    if max_res is not None:
        print(
            f"ok: {len(results)} Lua files checked; max peak {max_res.peak}/200 ({max_res.path}, limit {max_res.limit})"
        )
    else:
        print("ok: 0 Lua files checked")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
