from __future__ import annotations

import hashlib
import json
import os
import re
from pathlib import Path
from typing import Any, Mapping

KEEP = 10
SNAPSHOT_DIR = "snapshots"

_SAFE_NAME = re.compile(r"[^A-Za-z0-9._-]+")


def encode_snapshot(snapshot: Mapping[str, Any]) -> str:
    return json.dumps(snapshot, indent=2, sort_keys=True, ensure_ascii=False) + "\n"


def atomic_write(path: Path, text: str) -> None:
    tmp = path.with_name(f".{path.name}.tmp")
    try:
        tmp.write_text(text, encoding="utf-8", newline="\n")
        os.replace(tmp, path)
    finally:
        if tmp.exists():
            tmp.unlink()


def write_snapshot(output_dir: Path, snapshot: Mapping[str, Any]) -> bool:
    payload = encode_snapshot(snapshot)
    output_dir.mkdir(parents=True, exist_ok=True)
    latest = output_dir / "latest.json"
    if latest.is_file() and latest.read_text(encoding="utf-8") == payload:
        return False
    atomic_write(latest, payload)
    snap_dir = output_dir / SNAPSHOT_DIR
    snap_dir.mkdir(parents=True, exist_ok=True)
    atomic_write(snap_dir / _filename(snapshot, payload), payload)
    _prune(snap_dir, KEEP)
    return True


def _filename(snapshot: Mapping[str, Any], payload: str) -> str:
    digest = hashlib.sha256(payload.encode("utf-8")).hexdigest()[:8]
    captured = snapshot.get("capturedAt")
    if isinstance(captured, str) and captured:
        safe = _SAFE_NAME.sub("-", captured.replace(":", ""))
        return f"{safe}-{digest}.json"
    return f"snapshot-{digest}.json"


def _prune(snap_dir: Path, keep: int) -> None:
    files = [p for p in snap_dir.glob("*.json") if not p.name.startswith(".")]
    files.sort(key=lambda p: p.name)
    extra = len(files) - keep
    if extra <= 0:
        return
    for path in files[:extra]:
        path.unlink()
