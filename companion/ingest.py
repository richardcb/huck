from __future__ import annotations

import json
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Literal

from companion.bundle import (
    StagedBundle,
    load_staged,
    mark_pending_pair,
    pending_pair_matches,
    report_bundle_skip,
    stage_bundle,
)
from companion.history import SCHEMA_VERSION as HISTORY_SCHEMA_VERSION
from companion.history import (
    HistoryCommit,
    TelemetryBatch,
    TelemetryRejected,
    assert_never,
    prepare_saved,
    project_latest,
    write_history,
)
from companion.lua import LuaParseError, lua_to_jsonable, parse_savedvariables
from companion.output import write_snapshot
from companion.publish import Publisher, redact
from companion.schema import SchemaError, validate_db, validate_snapshot

Status = Literal["emitted", "unchanged", "empty", "parse_error", "schema_error", "history"]


@dataclass(frozen=True)
class IngestResult:
    status: Status
    snapshot: dict[str, Any] | None = None
    error: str | None = None
    retry_same_file: bool = False


def ingest_text(text: str, output_dir: Path, publisher: Publisher) -> IngestResult:
    try:
        parsed = lua_to_jsonable(parse_savedvariables(text))
        db = validate_db(parsed)
    except LuaParseError as err:
        return IngestResult("parse_error", error=str(err))
    except SchemaError as err:
        return IngestResult("schema_error", error=str(err))

    latest = db.get("latest")
    history_rows = db.get("history") or []
    telemetry = _telemetry_value(db)
    kind = _telemetry_kind(telemetry)
    if latest is None and not history_rows and kind == "absent":
        return IngestResult("empty")
    if latest is None and not history_rows and kind == "reject":
        message = telemetry.message if isinstance(telemetry, TelemetryRejected) else "schema_error"
        return IngestResult("schema_error", error=message)

    history_path = output_dir / "history.json"
    commit: HistoryCommit | None = None
    try:
        commit, payload = prepare_saved(history_path, db)
        write_history(history_path, payload, commit.changed)
    except OSError as err:
        return _history_write_failed(latest, output_dir, publisher, err, commit)

    projected: dict[str, Any] | None = None
    wrote_latest = False
    if isinstance(latest, dict):
        projected = project_latest(latest, commit)
        try:
            wrote_latest = write_snapshot(output_dir, projected)
        except OSError as err:
            return IngestResult(
                "history" if commit.changed else "unchanged",
                snapshot=projected,
                error=str(err),
                retry_same_file=True,
            )
    if commit.changed or wrote_latest:
        mark_pending_pair(output_dir)
        _queue_bundle(output_dir, publisher)
    elif pending_pair_matches(output_dir):
        _queue_bundle(output_dir, publisher)
    retry = pending_pair_matches(output_dir)
    if wrote_latest:
        return IngestResult("emitted", snapshot=projected, retry_same_file=retry)
    if commit.changed:
        return IngestResult("history", snapshot=projected, retry_same_file=retry)
    return IngestResult("unchanged", snapshot=projected, retry_same_file=retry)


def reconcile_output(output_dir: Path, publisher: Publisher) -> None:
    if pending_pair_matches(output_dir):
        staged = _stage_bundle(output_dir)
        if staged is None:
            staged = load_staged(output_dir)
    else:
        staged = load_staged(output_dir)
        if staged is None:
            if not _pair_ready(output_dir):
                return
            staged = _stage_bundle(output_dir)
    if staged is not None:
        _publish_bundle(publisher, staged.files)


def ingest_file(path: Path, output_dir: Path, publisher: Publisher) -> IngestResult:
    try:
        text = path.read_text(encoding="utf-8-sig")
    except OSError as err:
        return IngestResult("parse_error", error=str(err))
    return ingest_text(text, output_dir, publisher)


def _pair_ready(output_dir: Path) -> bool:
    latest_path = output_dir / "latest.json"
    history_path = output_dir / "history.json"
    latest = _load_output_object(latest_path, "latest.json")
    history = _load_output_object(history_path, "history.json")
    if latest is None or history is None:
        return False
    try:
        validate_snapshot(latest)
    except SchemaError as err:
        _report_output_skip("latest.json", str(err))
        return False
    version = history.get("schemaVersion")
    if type(version) is not int or version != HISTORY_SCHEMA_VERSION:
        _report_output_skip("history.json", "unsupported schemaVersion")
        return False
    return True


def _load_output_object(path: Path, label: str) -> dict[str, Any] | None:
    if not path.exists():
        return None
    if not path.is_file():
        _report_output_skip(label, "not a file")
        return None
    try:
        text = path.read_text(encoding="utf-8")
    except UnicodeDecodeError:
        _report_output_skip(label, "invalid UTF-8")
        return None
    except OSError:
        _report_output_skip(label, "read failed")
        return None
    try:
        data = json.loads(text)
    except json.JSONDecodeError:
        _report_output_skip(label, "malformed JSON")
        return None
    if not isinstance(data, dict):
        _report_output_skip(label, "root is not an object")
        return None
    return data


def _report_output_skip(label: str, reason: str) -> None:
    print(f"{label} skipped: {redact(reason, None)}", file=sys.stderr, flush=True)


def _telemetry_kind(
    telemetry: TelemetryBatch | TelemetryRejected | None,
) -> Literal["absent", "apply", "reject"]:
    if telemetry is None:
        return "absent"
    if isinstance(telemetry, TelemetryRejected):
        return "reject"
    if isinstance(telemetry, TelemetryBatch):
        return "apply"
    assert_never(telemetry)


def _telemetry_value(db: dict[str, Any]) -> TelemetryBatch | TelemetryRejected | None:
    telemetry = db.get("telemetry")
    if isinstance(telemetry, TelemetryBatch):
        return telemetry
    error = db.get("telemetryError")
    if isinstance(error, dict):
        reason = error.get("reason")
        message = error.get("message")
        if isinstance(message, str) and (reason == "unsupported_version" or reason == "invalid"):
            if reason == "unsupported_version":
                return TelemetryRejected("unsupported_version", message)
            return TelemetryRejected("invalid", message)
    return None


def _history_write_failed(
    latest: Any,
    output_dir: Path,
    publisher: Publisher,
    err: OSError,
    commit: HistoryCommit | None,
) -> IngestResult:
    print(f"history failed: {redact(str(err), None)}", file=sys.stderr, flush=True)
    snapshot = latest if isinstance(latest, dict) else None
    if snapshot is not None and commit is not None:
        snapshot = project_latest(snapshot, commit)
    wrote = False
    if snapshot is not None:
        try:
            wrote = write_snapshot(output_dir, snapshot)
        except OSError as write_err:
            return IngestResult("history", snapshot=snapshot, error=str(write_err), retry_same_file=True)
    if wrote:
        return IngestResult("emitted", snapshot=snapshot, retry_same_file=True)
    return IngestResult("history", snapshot=snapshot, retry_same_file=True)


def _report_bundle_skip(reason: str) -> None:
    report_bundle_skip(redact(reason, None))


def _stage_bundle(output_dir: Path) -> StagedBundle | None:
    return stage_bundle(output_dir, on_skip=_report_bundle_skip)


def _queue_bundle(output_dir: Path, publisher: Publisher) -> None:
    staged = _stage_bundle(output_dir)
    if staged is None:
        return
    _publish_bundle(publisher, staged.files)


def _publish_bundle(publisher: Publisher, files: dict[str, str]) -> None:
    try:
        publisher.publish(files)
    except Exception as err:
        print(f"publish failed: {redact(str(err), None)}", file=sys.stderr, flush=True)
