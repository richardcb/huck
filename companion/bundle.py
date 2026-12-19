from __future__ import annotations

import hashlib
import json
import shutil
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Callable, Mapping

from companion.coach import (
    BRIEF_BYTE_LIMIT,
    SETTINGS_FILENAME,
    build_brief,
    build_debrief,
    encode_brief,
    load_settings,
    render_brief_json,
    render_brief_md,
    render_debrief_md,
    trim_brief,
    unexpected_history_entry,
    validate_brief,
)
from companion.history import SCHEMA_VERSION as HISTORY_SCHEMA_VERSION
from companion.history import (
    TELEMETRY_SCHEMA_VERSION,
    attestation_from_snapshot,
    parse_history_object,
)
from companion.journal import JOURNAL_MD_BYTE_LIMIT, build_character_journal, render_journal_md
from companion.output import atomic_write, encode_snapshot
from companion.schema import SchemaError, validate_snapshot

MANAGED_PATHS = (
    "latest.json",
    "history.json",
    "brief.json",
    "brief.md",
    "debrief.md",
    "journal.md",
    "COACH.md",
    "brief.schema.json",
)
BUNDLE_DIR = "bundle"
BUNDLE_NEXT = ".bundle.next"
BUNDLE_PREV = ".bundle.prev"
BUNDLE_PENDING = ".bundle.pending"


@dataclass(frozen=True)
class StagedBundle:
    revision: str
    files: dict[str, str]


def contract_dir() -> Path:
    repo_coach = Path(__file__).resolve().parent.parent / "coach"
    if (repo_coach / "COACH.md").is_file():
        return repo_coach
    packaged_coach = Path(__file__).resolve().parent / "_coach"
    if (packaged_coach / "COACH.md").is_file():
        return packaged_coach
    return repo_coach


def load_contract_files() -> tuple[str, str]:
    root = contract_dir()
    coach_md = (root / "COACH.md").read_text(encoding="utf-8")
    schema = (root / "brief.schema.json").read_text(encoding="utf-8")
    return coach_md, schema


def history_lists_ok(history: Mapping[str, Any]) -> bool:
    if history.get("schemaVersion") != HISTORY_SCHEMA_VERSION:
        return False
    for name in ("points", "sessions", "wealth"):
        if not isinstance(history.get(name), list):
            return False
    return True


def pair_is_coherent(latest: Mapping[str, Any], history: Mapping[str, Any]) -> bool:
    if not history_lists_ok(history):
        return False
    telemetry = history.get("telemetry")
    if not isinstance(telemetry, dict):
        return False
    if telemetry.get("schemaVersion") != TELEMETRY_SCHEMA_VERSION:
        return False
    wanted = attestation_from_snapshot(latest)
    if wanted is None:
        return False
    captures = telemetry.get("captures")
    if not isinstance(captures, list):
        return False
    for item in captures:
        if not isinstance(item, dict):
            continue
        if (
            item.get("character") == wanted.character
            and item.get("capturedAt") == wanted.captured_at
            and item.get("trigger") == wanted.trigger
        ):
            return True
    return False


def revision_for(*parts: str) -> str:
    digest = hashlib.sha256()
    for part in parts:
        data = part.encode("utf-8")
        digest.update(len(data).to_bytes(8, "big"))
        digest.update(data)
    return digest.hexdigest()


def load_json_object(path: Path) -> dict[str, Any] | None:
    if unexpected_history_entry(path) and path.name == "history.json":
        return None
    if not path.is_file():
        return None
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError):
        return None
    if not isinstance(data, dict):
        return None
    return data


def load_staged(output_dir: Path) -> StagedBundle | None:
    _recover_interrupted_rotation(output_dir)
    return _read_staged_dir(output_dir / BUNDLE_DIR)


def mark_pending_pair(output_dir: Path) -> None:
    latest_hash = _file_digest(output_dir / "latest.json")
    history_hash = _file_digest(output_dir / "history.json")
    if latest_hash is None or history_hash is None:
        return
    payload = json.dumps({"latest": latest_hash, "history": history_hash}, sort_keys=True) + "\n"
    try:
        atomic_write(output_dir / BUNDLE_PENDING, payload)
    except OSError:
        return


def pending_pair_matches(output_dir: Path) -> bool:
    pending = load_json_object(output_dir / BUNDLE_PENDING)
    if pending is None:
        return False
    latest_hash = pending.get("latest")
    history_hash = pending.get("history")
    if not isinstance(latest_hash, str) or not isinstance(history_hash, str):
        return False
    return latest_hash == _file_digest(output_dir / "latest.json") and history_hash == _file_digest(
        output_dir / "history.json"
    )


def clear_pending_pair(output_dir: Path) -> None:
    path = output_dir / BUNDLE_PENDING
    try:
        path.unlink()
    except FileNotFoundError:
        return
    except OSError:
        return


def report_bundle_skip(reason: str) -> None:
    print(f"bundle skipped: {reason}", file=sys.stderr, flush=True)


def stage_bundle(
    output_dir: Path, on_skip: Callable[[str], None] | None = None
) -> StagedBundle | None:
    report = on_skip if on_skip is not None else report_bundle_skip

    def skip(reason: str) -> StagedBundle | None:
        report(reason)
        return None

    latest_path = output_dir / "latest.json"
    history_path = output_dir / "history.json"
    if unexpected_history_entry(history_path):
        return skip("unexpected_history_entry")
    latest = load_json_object(latest_path)
    history = load_json_object(history_path)
    if latest is None:
        return skip("unreadable_latest")
    if history is None:
        return skip("unreadable_history")
    try:
        validate_snapshot(latest)
    except SchemaError:
        return skip("schema_error")
    if not pair_is_coherent(latest, history):
        return skip("pair_incoherent")
    try:
        doc = parse_history_object(history)
    except Exception:
        return skip("history_parse_error")
    settings = load_settings(output_dir / SETTINGS_FILENAME)
    coach_md, schema_text = load_contract_files()
    brief = build_brief(latest, doc, settings)
    debrief = build_debrief(latest, doc)
    journal = build_character_journal(latest, doc)
    unstamped_brief = json.dumps(render_brief_json(brief, ""), sort_keys=True, ensure_ascii=False)
    unstamped_debrief = render_debrief_md(debrief, "")
    unstamped_journal = render_journal_md(journal, "")
    revision = revision_for(
        encode_snapshot(_unstamp(latest)),
        encode_snapshot(_unstamp(history)),
        unstamped_brief,
        unstamped_debrief,
        unstamped_journal,
        coach_md,
        schema_text,
    )
    brief = trim_brief(brief, revision, BRIEF_BYTE_LIMIT)
    brief_json = render_brief_json(brief, revision)
    if validate_brief(brief_json):
        return skip("brief_invalid")
    brief_json_text = encode_brief(brief_json)
    brief_md = render_brief_md(brief, revision)
    debrief_md = render_debrief_md(debrief, revision)
    journal_md = render_journal_md(journal, revision)
    if len(brief_json_text.encode("utf-8")) >= BRIEF_BYTE_LIMIT:
        return skip("brief_too_large")
    if len(brief_md.encode("utf-8")) >= BRIEF_BYTE_LIMIT:
        return skip("brief_too_large")
    if len(journal_md.encode("utf-8")) >= JOURNAL_MD_BYTE_LIMIT:
        return skip("journal_too_large")
    stamped_latest = dict(latest)
    stamped_history = dict(history)
    stamped_latest["revision"] = revision
    stamped_history["revision"] = revision
    files = {
        "latest.json": encode_snapshot(stamped_latest),
        "history.json": encode_snapshot(stamped_history),
        "brief.json": brief_json_text,
        "brief.md": _ensure_newline(brief_md),
        "debrief.md": _ensure_newline(debrief_md),
        "journal.md": _ensure_newline(journal_md),
        "COACH.md": _ensure_newline(coach_md),
        "brief.schema.json": schema_text if schema_text.endswith("\n") else schema_text + "\n",
    }
    if not _write_bundle_dir(output_dir, files):
        return skip("bundle_write_failed")
    clear_pending_pair(output_dir)
    return StagedBundle(revision, files)


def _write_bundle_dir(output_dir: Path, files: Mapping[str, str]) -> bool:
    next_dir = output_dir / BUNDLE_NEXT
    prev_dir = output_dir / BUNDLE_PREV
    dest = output_dir / BUNDLE_DIR
    try:
        if next_dir.exists():
            shutil.rmtree(next_dir)
        next_dir.mkdir(parents=True)
        for name, payload in files.items():
            atomic_write(next_dir / name, payload)
        if dest.exists():
            if prev_dir.exists():
                shutil.rmtree(prev_dir)
            dest.rename(prev_dir)
        next_dir.rename(dest)
    except OSError:
        return False
    try:
        if prev_dir.exists():
            shutil.rmtree(prev_dir)
    except OSError:
        pass
    return True


def _read_staged_dir(root: Path) -> StagedBundle | None:
    files: dict[str, str] = {}
    for name in MANAGED_PATHS:
        path = root / name
        if not path.is_file():
            return None
        try:
            files[name] = path.read_text(encoding="utf-8")
        except OSError:
            return None
    latest = _json_object(files["latest.json"])
    history = _json_object(files["history.json"])
    brief = _json_object(files["brief.json"])
    if latest is None or history is None or brief is None:
        return None
    revision = brief.get("revision")
    if not isinstance(revision, str) or not revision:
        return None
    if latest.get("revision") != revision or history.get("revision") != revision:
        return None
    if validate_brief(brief):
        return None
    return StagedBundle(revision, files)


def _recover_interrupted_rotation(output_dir: Path) -> None:
    dest = output_dir / BUNDLE_DIR
    prev = output_dir / BUNDLE_PREV
    next_dir = output_dir / BUNDLE_NEXT
    if _read_staged_dir(dest) is not None:
        return
    if _read_staged_dir(prev) is None:
        return
    try:
        if dest.exists():
            shutil.rmtree(dest)
        prev.rename(dest)
    except OSError:
        return
    try:
        if next_dir.exists():
            shutil.rmtree(next_dir)
    except OSError:
        return


def _file_digest(path: Path) -> str | None:
    try:
        data = path.read_bytes()
    except OSError:
        return None
    return hashlib.sha256(data).hexdigest()


def _unstamp(payload: Mapping[str, Any]) -> dict[str, Any]:
    out = dict(payload)
    out.pop("revision", None)
    return out


def _json_object(text: str) -> dict[str, Any] | None:
    try:
        data = json.loads(text)
    except json.JSONDecodeError:
        return None
    return data if isinstance(data, dict) else None


def _ensure_newline(text: str) -> str:
    return text if text.endswith("\n") else text + "\n"
