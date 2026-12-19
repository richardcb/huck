from __future__ import annotations

import hashlib
import json
import os
import secrets
import sys
from dataclasses import dataclass, field
from datetime import datetime, timezone
from enum import Enum
from pathlib import Path
from typing import Any, Literal, Mapping, Never, Sequence

from companion.milestones import (
    MilestoneState,
    StoredMilestone,
    advance_milestones,
    extract_observations,
    milestone_state_to_json,
    milestone_to_json,
    parse_milestone_state,
    parse_milestones,
)
from companion.output import atomic_write, encode_snapshot
from companion.wealth import wealth_from_snapshot

SCHEMA_VERSION = 1
SESSION_GAP_SECONDS = 30 * 60
HISTORY_FILENAME = "history.json"
UNREADABLE_SUFFIX_TRIES = 32
TELEMETRY_SCHEMA_VERSION = 1
LEDGER_SCHEMA_VERSION = 1
DISENCHANT_SCHEMA_VERSION = 1
MAX_TOKEN_LEN = 64
LEDGER_SCALAR_LEN = 200
LEDGER_SOURCES = frozenset(
    {
        "loot",
        "vendor_sale",
        "quest",
        "auction",
        "repair",
        "purchase",
        "transfer_refund",
        "flight",
        "training",
        "unknown",
    }
)
LEDGER_CONFIDENCE = frozenset({"high", "medium", "low", "unknown"})
LEDGER_FORBIDDEN_KEYS = frozenset(
    {
        "text",
        "message",
        "body",
        "sender",
        "subject",
        "player",
        "playerName",
        "name",
        "whisper",
        "guid",
        "unitGuid",
        "token",
        "account",
        "from",
        "to",
    }
)
STALE_AFTER_DAYS = 7
HASH_SLACK = 8
LOGOUT_ZERO_REASON = "logout_zero"
LOGOUT_ZERO_SESSION_IDS = frozenset({"s1-1", "s1-38"})
CAPTURE_CAP = 200

RateReason = Literal[
    "zero_duration",
    "invalid_baseline",
    "insufficient_coverage",
    "xp_not_meaningful",
]
CharacterKind = Literal["id", "fallback"]
CloseReason = Literal["open", "logout", "abandoned", "complete"]
_SEPARATORS = frozenset(" |-/:\\,;._")


@dataclass(frozen=True)
class Retention:
    samples_per_character: int = 400
    samples_global: int = 1600
    summaries_per_character: int = 30
    summaries_global: int = 120
    ledger_per_character: int = 200
    ledger_global: int = 800
    characters: int = 10
    legacy_points: int = 400


RETENTION = Retention()
MAX_POINTS = RETENTION.legacy_points
DEDUP_CAP = (
    RETENTION.samples_per_character
    + RETENTION.summaries_per_character
    + RETENTION.ledger_per_character
    + HASH_SLACK
)


def assert_never(value: Never) -> None:
    raise AssertionError(value)


@dataclass(frozen=True)
class CharacterKey:
    kind: CharacterKind
    token: str

    def storage_id(self) -> str:
        return f"{self.kind}:{self.token}"


@dataclass(frozen=True)
class RecordId:
    character: CharacterKey
    generation: int
    sequence: int


class RecordRole(Enum):
    SAMPLE = "sample"
    CHECKPOINT = "checkpoint"
    SUMMARY = "summary"
    LEDGER = "ledger"
    SNAPSHOT = "snapshot"


@dataclass(frozen=True)
class ObservationFlags:
    valid: bool
    cached: bool
    gap: bool
    xp_sequence_complete: bool
    cash_baseline_valid: bool
    coverage_sufficient: bool
    xp_meaningful: bool


@dataclass(frozen=True)
class ComponentTimes:
    money: str | None
    xp: str | None
    inventory: str | None
    prices: str | None


@dataclass(frozen=True)
class CopperPerHour:
    copper: int


@dataclass(frozen=True)
class XpPerHour:
    amount: int


@dataclass(frozen=True)
class RateUnavailable:
    reason: RateReason


GoldRate = CopperPerHour | RateUnavailable
XpRate = XpPerHour | RateUnavailable


@dataclass(frozen=True)
class XpExact:
    amount: int


@dataclass(frozen=True)
class XpIncomplete:
    pass


XpGain = XpExact | XpIncomplete


@dataclass(frozen=True)
class ProvidedRates:
    gold: GoldRate
    xp: XpRate


@dataclass(frozen=True)
class Record:
    record: RecordId
    role: RecordRole
    session_id: str
    observed_at: str | None
    session_seconds: int | None
    net_cash_copper: int | None
    xp: XpGain
    flags: ObservationFlags
    components: ComponentTimes
    provided_rates: ProvidedRates | None
    snapshot_captured_at: str | None
    snapshot_trigger: str | None
    money_copper: int | None
    level: int | None
    xp_bar: int | None
    xp_max: int | None
    zone: str | None
    close: CloseReason | None
    ledger_copper: int | None
    ledger_scalars: tuple[tuple[str, str | int | float | bool | None], ...]
    items_value: int | None = None
    net_worth_copper: int | None = None
    cash_incomplete: bool | None = None
    ledger_source: str | None = None
    ledger_confidence: str | None = None
    ledger_coalesced: bool | None = None
    ledger_evidence_count: int | None = None
    ledger_money_after: int | None = None


@dataclass(frozen=True)
class TelemetryBatch:
    schema_version: int
    records: tuple[Record, ...]


@dataclass(frozen=True)
class TelemetryRejected:
    reason: Literal["unsupported_version", "invalid"]
    message: str


@dataclass(frozen=True)
class Conflict:
    record: RecordId
    kept_hash: str
    rejected_hash: str


@dataclass(frozen=True)
class StreamState:
    generation: int
    high_sequence: int
    hashes: tuple[tuple[int, str], ...]
    conflicts: tuple[Conflict, ...]


@dataclass(frozen=True)
class StoredSample:
    record: RecordId
    session_id: str
    observed_at: str | None
    money_copper: int | None
    level: int | None
    xp_bar: int | None
    xp_max: int | None
    zone: str | None
    flags: ObservationFlags
    components: ComponentTimes
    items_value: int | None = None
    net_worth_copper: int | None = None
    cash_incomplete: bool | None = None


@dataclass(frozen=True)
class StoredSummary:
    record: RecordId
    session_id: str
    observed_at: str | None
    session_seconds: int | None
    net_cash_copper: int | None
    xp: XpGain
    gold: GoldRate
    xp_rate: XpRate
    close: CloseReason
    flags: ObservationFlags
    origin: Literal["record", "superseded"]
    quarantined: bool = False
    quarantine_reason: str | None = None


@dataclass(frozen=True)
class StoredLedger:
    record: RecordId
    session_id: str
    observed_at: str | None
    copper: int | None
    scalars: tuple[tuple[str, str | int | float | bool | None], ...]
    source: str | None = None
    confidence: str | None = None
    coalesced: bool | None = None
    evidence_count: int | None = None
    money_after_copper: int | None = None


@dataclass(frozen=True)
class ActiveCheckpoint:
    record: RecordId
    session_id: str
    observed_at: str | None
    session_seconds: int | None
    net_cash_copper: int | None
    xp: XpGain
    gold: GoldRate
    xp_rate: XpRate
    flags: ObservationFlags
    components: ComponentTimes
    close: CloseReason


@dataclass(frozen=True)
class CharacterState:
    key: CharacterKey
    streams: tuple[StreamState, ...]
    samples: tuple[StoredSample, ...]
    summaries: tuple[StoredSummary, ...]
    ledger: tuple[StoredLedger, ...]
    active: ActiveCheckpoint | None
    truncated: bool
    coverage_from_sequence: int | None
    milestones: tuple[StoredMilestone, ...] = ()
    milestone_state: MilestoneState = field(default_factory=MilestoneState)


@dataclass(frozen=True)
class OpaqueTelemetry:
    body: Mapping[str, Any]


@dataclass(frozen=True)
class CaptureAttestation:
    character: str
    captured_at: str
    trigger: str


@dataclass(frozen=True)
class HistoryDoc:
    points: tuple[Mapping[str, Any], ...]
    sessions: tuple[Mapping[str, Any], ...]
    wealth: tuple[Mapping[str, Any], ...]
    characters: tuple[CharacterState, ...]
    telemetry_error: TelemetryRejected | None
    opaque_telemetry: OpaqueTelemetry | None
    captures: tuple[CaptureAttestation, ...] = ()


@dataclass(frozen=True)
class HistoryCommit:
    body: dict[str, Any]
    changed: bool
    latest_patch: Mapping[str, Any]


@dataclass
class _WorkingStream:
    generation: int
    hashes: dict[int, str]
    conflicts: list[Conflict]


@dataclass
class _WorkingCharacter:
    key: CharacterKey
    streams: dict[int, _WorkingStream]
    samples: list[StoredSample]
    summaries: list[StoredSummary]
    ledger: list[StoredLedger]
    active: ActiveCheckpoint | None
    truncated: bool
    coverage_from_sequence: int | None
    milestones: tuple[StoredMilestone, ...] = ()
    milestone_state: MilestoneState = field(default_factory=MilestoneState)


def sanitize_token(value: str) -> str:
    cleaned: list[str] = []
    for ch in value.strip():
        if ch.isalnum():
            cleaned.append(ch)
        elif ch in _SEPARATORS:
            cleaned.append("-")
    token = "".join(cleaned).strip("-")
    if len(token) > MAX_TOKEN_LEN:
        token = token[:MAX_TOKEN_LEN].strip("-")
    return token


def _nonempty_text(value: Any) -> str | None:
    if isinstance(value, str) and value.strip() != "":
        return value
    return None


def character_realm(character: Mapping[str, Any]) -> str | None:
    for key in ("realm", "normalizedRealm", "unitRealm"):
        realm = _nonempty_text(character.get(key))
        if realm is not None:
            return realm
    return None


def character_key_from_snapshot(snapshot: Mapping[str, Any]) -> CharacterKey | None:
    character = snapshot.get("character")
    if not isinstance(character, dict):
        return None
    for key in ("guid", "foreverId"):
        raw_id = character.get(key)
        if isinstance(raw_id, str):
            token = sanitize_token(raw_id)
            if token:
                return CharacterKey("id", token)
    realm = character_realm(character)
    name = _nonempty_text(character.get("name"))
    if realm is None or name is None:
        return None
    client = snapshot.get("client")
    ruleset = ""
    if isinstance(client, dict):
        raw_ruleset = client.get("ruleset")
        if isinstance(raw_ruleset, str):
            ruleset = raw_ruleset
    token = sanitize_token(f"{realm}|{name}|{ruleset}")
    if token == "":
        return None
    return CharacterKey("fallback", token)


def attestation_from_snapshot(snapshot: Mapping[str, Any]) -> CaptureAttestation | None:
    key = character_key_from_snapshot(snapshot)
    captured_at = snapshot.get("capturedAt")
    trigger = snapshot.get("trigger")
    if key is None:
        return None
    if not isinstance(captured_at, str) or captured_at == "":
        return None
    if not isinstance(trigger, str) or trigger == "":
        return None
    return CaptureAttestation(key.storage_id(), captured_at, trigger)


def record_snapshot(path: Path, snapshot: Mapping[str, Any]) -> dict[str, Any]:
    saved = {
        "schemaVersion": SCHEMA_VERSION,
        "latest": dict(snapshot),
        "history": [],
        "lastError": None,
        "telemetry": None,
        "telemetryError": None,
        "snapshotRecords": (),
        "snapshotLedger": None,
        "snapshotPriceCoverage": None,
        "snapshotDisenchant": None,
    }
    return commit_saved(path, saved).body


def empty_history() -> HistoryDoc:
    return HistoryDoc(
        points=(),
        sessions=(),
        wealth=(),
        characters=(),
        telemetry_error=None,
        opaque_telemetry=None,
    )


def parse_history_object(data: Mapping[str, Any]) -> HistoryDoc:
    points = data.get("points")
    if not isinstance(points, list):
        points = []
    raw_sessions = data.get("sessions")
    sessions = raw_sessions if isinstance(raw_sessions, list) else []
    raw_wealth = data.get("wealth")
    wealth = raw_wealth if isinstance(raw_wealth, list) else []
    characters, telemetry_error, opaque, captures = _load_telemetry(data.get("telemetry"))
    return HistoryDoc(
        points=tuple(point for point in points if isinstance(point, dict)),
        sessions=tuple(row for row in sessions if isinstance(row, dict)),
        wealth=tuple(row for row in wealth if isinstance(row, dict)),
        characters=characters,
        telemetry_error=telemetry_error,
        opaque_telemetry=opaque,
        captures=captures,
    )


def load_history(path: Path) -> HistoryDoc:
    if _unexpected_history_path(path):
        raise OSError("history.json is not a file")
    if not path.is_file():
        return empty_history()
    try:
        text = path.read_text(encoding="utf-8")
    except UnicodeDecodeError:
        _set_aside_unreadable(path, "invalid UTF-8")
        return empty_history()
    except OSError:
        _set_aside_unreadable(path, "read failed")
        return empty_history()
    try:
        data = json.loads(text)
    except json.JSONDecodeError:
        _set_aside_unreadable(path, "malformed JSON")
        return empty_history()
    if not isinstance(data, dict):
        _set_aside_unreadable(path, "root is not an object")
        return empty_history()
    return parse_history_object(data)


def _unexpected_history_path(path: Path) -> bool:
    try:
        if path.is_symlink():
            return not path.is_file()
    except OSError:
        return True
    return path.exists() and not path.is_file()


def _set_aside_unreadable(path: Path, reason: str) -> Path:
    dest = _unique_unreadable_path(path)
    try:
        os.replace(path, dest)
    except OSError:
        try:
            dest.unlink()
        except OSError:
            pass
        raise
    print(
        f"history unreadable: {reason}; set aside as {dest.name}",
        file=sys.stderr,
        flush=True,
    )
    return dest


def _unique_unreadable_path(path: Path) -> Path:
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    parent = path.parent
    for _ in range(UNREADABLE_SUFFIX_TRIES):
        dest = parent / f"{path.name}.unreadable-{stamp}-{secrets.token_hex(3)}"
        try:
            fd = os.open(dest, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
        except FileExistsError:
            continue
        os.close(fd)
        return dest
    raise OSError("could not set aside unreadable history.json")


def prepare_saved(path: Path, saved: Mapping[str, Any]) -> tuple[HistoryCommit, str]:
    if _unexpected_history_path(path):
        current = empty_history()
    else:
        current = load_history(path)
    reduced = reduce_history(current, saved)
    body = history_body(reduced)
    payload = encode_snapshot(body)
    changed = True
    if path.is_file():
        existing_text: str | None
        try:
            existing_text = path.read_text(encoding="utf-8")
        except OSError:
            existing_text = None
        if existing_text == payload:
            changed = False
    commit = HistoryCommit(body=body, changed=changed, latest_patch=_latest_patch(saved, reduced))
    return commit, payload


def write_history(path: Path, payload: str, changed: bool) -> None:
    if not changed:
        return
    if _unexpected_history_path(path):
        raise OSError("history.json is not a file")
    path.parent.mkdir(parents=True, exist_ok=True)
    atomic_write(path, payload)


def commit_saved(path: Path, saved: Mapping[str, Any]) -> HistoryCommit:
    commit, payload = prepare_saved(path, saved)
    write_history(path, payload, commit.changed)
    return commit


def publish_rates(
    session_seconds: int | None,
    net_cash_copper: int | None,
    xp: XpGain,
    flags: ObservationFlags,
    provided: ProvidedRates | None,
) -> tuple[GoldRate, XpRate]:
    if provided is not None:
        return provided.gold, provided.xp
    return (
        _derive_gold(session_seconds, net_cash_copper, flags),
        _derive_xp(session_seconds, xp, flags),
    )


def project_rate(rate: GoldRate | XpRate, unit: Literal["copper", "xp"]) -> dict[str, Any]:
    if isinstance(rate, RateUnavailable):
        return {"unavailable": rate.reason}
    if isinstance(rate, CopperPerHour) and unit == "copper":
        return {"copperPerHour": rate.copper}
    if isinstance(rate, XpPerHour) and unit == "xp":
        return {"perHour": rate.amount}
    raise AssertionError((rate, unit))


def project_xp(xp: XpGain) -> dict[str, Any]:
    if isinstance(xp, XpExact):
        return {"exact": xp.amount}
    if isinstance(xp, XpIncomplete):
        return {"incomplete": True}
    assert_never(xp)


def published_session(active: ActiveCheckpoint) -> dict[str, Any]:
    return {
        "sessionId": active.session_id,
        "generation": active.record.generation,
        "sequence": active.record.sequence,
        "observedAt": active.observed_at,
        "sessionSeconds": active.session_seconds,
        "netCashCopper": active.net_cash_copper,
        "xp": project_xp(active.xp),
        "goldPerHour": project_rate(active.gold, "copper"),
        "xpPerHour": project_rate(active.xp_rate, "xp"),
        "close": active.close,
        "valid": active.flags.valid,
        "cached": active.flags.cached,
        "gap": active.flags.gap,
        "xpSequenceComplete": active.flags.xp_sequence_complete,
        "cashBaselineValid": active.flags.cash_baseline_valid,
        "coverageSufficient": active.flags.coverage_sufficient,
        "xpMeaningful": active.flags.xp_meaningful,
        "moneyAt": active.components.money,
        "xpAt": active.components.xp,
        "inventoryAt": active.components.inventory,
        "pricesAt": active.components.prices,
    }


def published_closed_session(summary: StoredSummary) -> dict[str, Any]:
    body: dict[str, Any] = {
        "sessionId": summary.session_id,
        "generation": summary.record.generation,
        "sequence": summary.record.sequence,
        "observedAt": summary.observed_at,
        "sessionSeconds": summary.session_seconds,
        "netCashCopper": summary.net_cash_copper,
        "xp": project_xp(summary.xp),
        "goldPerHour": project_rate(summary.gold, "copper"),
        "xpPerHour": project_rate(summary.xp_rate, "xp"),
        "close": summary.close,
        "valid": summary.flags.valid,
        "cached": summary.flags.cached,
        "gap": summary.flags.gap,
        "xpSequenceComplete": summary.flags.xp_sequence_complete,
        "cashBaselineValid": summary.flags.cash_baseline_valid,
        "coverageSufficient": summary.flags.coverage_sufficient,
        "xpMeaningful": summary.flags.xp_meaningful,
        "moneyAt": None,
        "xpAt": None,
        "inventoryAt": None,
        "pricesAt": None,
    }
    if summary.quarantined:
        body["quarantined"] = True
        if summary.quarantine_reason is not None:
            body["quarantineReason"] = summary.quarantine_reason
        body["goldPerHour"] = {"unavailable": "insufficient_coverage"}
        body.pop("netCashCopper", None)
    return body


_COVERAGE_INTS = (
    "priced",
    "unpriced",
    "stale",
    "unknownAge",
    "queried",
    "omitted",
    "cap",
    "noQuote",
    "queriedNoPrice",
    "vendorFallback",
    "capOmitted",
    "owned",
)
_COVERAGE_FLAGS = ("providerPresent",)


def price_coverage_patch(
    snapshot: Mapping[str, Any], counts: Mapping[str, Any] | None = None
) -> dict[str, Any]:
    prices = snapshot.get("prices")
    has_prices = isinstance(prices, dict)
    has_counts = isinstance(counts, Mapping)
    if not has_prices and not has_counts:
        return {}
    out: dict[str, Any] = {"staleAfterDays": STALE_AFTER_DAYS}
    if isinstance(counts, Mapping):
        for name in _COVERAGE_INTS:
            value = counts.get(name)
            if type(value) is int:
                out[name] = value
        for name in _COVERAGE_FLAGS:
            value = counts.get(name)
            if type(value) is bool:
                out[name] = value
        stale_after = counts.get("staleAfterDays")
        if type(stale_after) is int:
            out["staleAfterDays"] = stale_after
    cached_at = None
    if isinstance(prices, dict):
        cached_at = prices.get("cachedAt")
    if isinstance(counts, Mapping):
        count_captured = counts.get("capturedAt")
        if isinstance(count_captured, str) and count_captured != "":
            cached_at = count_captured
    if isinstance(cached_at, str) and cached_at != "":
        out["capturedAt"] = cached_at
        out["ageState"] = "known"
    else:
        out["ageState"] = "unknown"
    return out


def project_latest(snapshot: Mapping[str, Any], commit: HistoryCommit) -> dict[str, Any]:
    out = dict(snapshot)
    for key in ("session", "ledger", "priceCoverage", "disenchant"):
        out.pop(key, None)
        if key in commit.latest_patch:
            out[key] = commit.latest_patch[key]
    return out


def reduce_history(doc: HistoryDoc, saved: Mapping[str, Any]) -> HistoryDoc:
    def payload_hash(record: Record) -> str:
        raw = json.dumps(_record_payload(record), sort_keys=True, separators=(",", ":"), ensure_ascii=False)
        return hashlib.sha256(raw.encode("utf-8")).hexdigest()

    def legacy_points(
        saved_db: Mapping[str, Any],
        prior: HistoryDoc,
        covers: set[tuple[Any, Any, CharacterKey]],
    ) -> tuple[dict[str, Any], ...]:
        points = [dict(point) for point in prior.points if isinstance(point, dict)]
        rows: list[Mapping[str, Any]] = []
        history = saved_db.get("history") or ()
        for item in history:
            if isinstance(item, Mapping):
                rows.append(item)
        latest = saved_db.get("latest")
        if isinstance(latest, Mapping):
            if (
                rows
                and rows[-1].get("capturedAt") == latest.get("capturedAt")
                and rows[-1].get("trigger") == latest.get("trigger")
            ):
                rows[-1] = latest
            else:
                rows.append(latest)
        for snap in rows:
            key = character_key_from_snapshot(snap)
            mark = (snap.get("capturedAt"), snap.get("trigger"), key)
            if key is not None and mark in covers:
                continue
            point = point_from_snapshot(snap)
            if point not in points:
                points.append(point)
        if len(points) > RETENTION.legacy_points:
            points = points[-RETENTION.legacy_points :]
        return tuple(points)

    fate = _telemetry_fate(saved)
    apply_records = doc.opaque_telemetry is None
    incoming = _incoming_records(saved, fate) if apply_records else ()
    covers: set[tuple[Any, Any, CharacterKey]] = set()
    for record in incoming:
        if record.role is not RecordRole.SNAPSHOT:
            continue
        if record.snapshot_captured_at is None or record.snapshot_trigger is None:
            continue
        covers.add((record.snapshot_captured_at, record.snapshot_trigger, record.record.character))
    points = legacy_points(saved, doc, covers)
    if doc.opaque_telemetry is not None:
        characters = doc.characters
        telemetry_error = doc.telemetry_error
    else:
        characters = tuple(
            _freeze(character)
            for character in _fold_records(
                doc.characters, incoming, payload_hash, _snapshots_for_milestones(saved)
            )
        )
        if fate == "reject":
            telemetry_error = _rejected_from_saved(saved)
        elif fate == "apply":
            telemetry_error = None
        else:
            telemetry_error = doc.telemetry_error
    point_list = list(points)
    captures = _merge_captures(doc.captures, _attestations_from_saved(saved, incoming))
    return HistoryDoc(
        points=points,
        sessions=tuple(build_sessions(point_list)),
        wealth=tuple(build_wealth_series(point_list)),
        characters=characters,
        telemetry_error=telemetry_error,
        opaque_telemetry=doc.opaque_telemetry,
        captures=captures,
    )


def history_body(doc: HistoryDoc) -> dict[str, Any]:
    body: dict[str, Any] = {
        "schemaVersion": SCHEMA_VERSION,
        "points": [dict(point) for point in doc.points],
        "sessions": [dict(row) for row in doc.sessions],
        "wealth": [dict(row) for row in doc.wealth],
    }
    if doc.opaque_telemetry is not None:
        body["telemetry"] = dict(doc.opaque_telemetry.body)
        return body
    if not doc.characters and doc.telemetry_error is None and not doc.captures:
        return body
    characters = {
        character.key.storage_id(): _character_json(character)
        for character in sorted(doc.characters, key=lambda item: item.key.storage_id())
    }
    telemetry: dict[str, Any] = {"schemaVersion": TELEMETRY_SCHEMA_VERSION, "characters": characters}
    if doc.telemetry_error is not None:
        telemetry["error"] = {
            "reason": doc.telemetry_error.reason,
            "message": doc.telemetry_error.message,
        }
    if doc.captures:
        telemetry["captures"] = [_capture_json(row) for row in doc.captures]
    body["telemetry"] = telemetry
    return body


def _attestations_from_saved(
    saved: Mapping[str, Any], incoming: tuple[Record, ...]
) -> tuple[CaptureAttestation, ...]:
    rows: list[CaptureAttestation] = []
    for record in incoming:
        if record.role is not RecordRole.SNAPSHOT:
            continue
        if record.snapshot_captured_at is None or record.snapshot_trigger is None:
            continue
        rows.append(
            CaptureAttestation(
                record.record.character.storage_id(),
                record.snapshot_captured_at,
                record.snapshot_trigger,
            )
        )
    latest = saved.get("latest")
    if isinstance(latest, Mapping):
        attested = attestation_from_snapshot(latest)
        if attested is not None:
            rows.append(attested)
    return tuple(rows)


def _merge_captures(
    prior: tuple[CaptureAttestation, ...], incoming: tuple[CaptureAttestation, ...]
) -> tuple[CaptureAttestation, ...]:
    seen: set[tuple[str, str, str]] = set()
    out: list[CaptureAttestation] = []
    for row in (*prior, *incoming):
        mark = (row.character, row.captured_at, row.trigger)
        if mark in seen:
            continue
        seen.add(mark)
        out.append(row)
    if len(out) > CAPTURE_CAP:
        out = out[-CAPTURE_CAP:]
    return tuple(out)


def _capture_json(row: CaptureAttestation) -> dict[str, str]:
    return {
        "character": row.character,
        "capturedAt": row.captured_at,
        "trigger": row.trigger,
    }


def _load_captures(raw: Mapping[str, Any]) -> tuple[CaptureAttestation, ...]:
    rows = raw.get("captures")
    if not isinstance(rows, list):
        return ()
    loaded: list[CaptureAttestation] = []
    for item in rows:
        if not isinstance(item, dict):
            continue
        character = item.get("character")
        captured_at = item.get("capturedAt")
        trigger = item.get("trigger")
        if not isinstance(character, str) or character == "":
            continue
        if not isinstance(captured_at, str) or captured_at == "":
            continue
        if not isinstance(trigger, str) or trigger == "":
            continue
        loaded.append(CaptureAttestation(character, captured_at, trigger))
    return _merge_captures((), tuple(loaded))


def _telemetry_fate(saved: Mapping[str, Any]) -> Literal["absent", "apply", "reject"]:
    telemetry = saved.get("telemetry")
    if isinstance(telemetry, TelemetryBatch):
        return "apply"
    if _rejected_from_saved(saved) is not None:
        return "reject"
    return "absent"


def _rejected_from_saved(saved: Mapping[str, Any]) -> TelemetryRejected | None:
    error = saved.get("telemetryError")
    if isinstance(error, TelemetryRejected):
        return error
    if not isinstance(error, Mapping):
        return None
    reason = error.get("reason")
    message = error.get("message")
    if not isinstance(message, str):
        return None
    if reason == "unsupported_version":
        return TelemetryRejected("unsupported_version", message)
    if reason == "invalid":
        return TelemetryRejected("invalid", message)
    return None


def _incoming_records(saved: Mapping[str, Any], fate: Literal["absent", "apply", "reject"]) -> tuple[Record, ...]:
    rows: list[Record] = []
    snapshot_records = saved.get("snapshotRecords") or ()
    for record in snapshot_records:
        if isinstance(record, Record):
            rows.append(record)
    if fate == "apply":
        telemetry = saved.get("telemetry")
        if isinstance(telemetry, TelemetryBatch):
            rows.extend(telemetry.records)
    return tuple(rows)


def _latest_patch(saved: Mapping[str, Any], doc: HistoryDoc) -> dict[str, Any]:
    patch: dict[str, Any] = {}
    latest = saved.get("latest")
    if not isinstance(latest, Mapping):
        return patch
    counts = saved.get("snapshotPriceCoverage")
    coverage = price_coverage_patch(latest, counts if isinstance(counts, Mapping) else None)
    if coverage:
        patch["priceCoverage"] = coverage
    ledger = saved.get("snapshotLedger")
    if isinstance(ledger, dict):
        patch["ledger"] = ledger
    disenchant = saved.get("snapshotDisenchant")
    if isinstance(disenchant, dict):
        patch["disenchant"] = disenchant
    key = character_key_from_snapshot(latest)
    if key is None:
        return patch
    for character in doc.characters:
        if character.key != key:
            continue
        if character.active is not None:
            patch["session"] = published_session(character.active)
            break
        if character.summaries:
            newest = max(
                character.summaries,
                key=lambda item: (item.record.generation, item.record.sequence),
            )
            patch["session"] = published_closed_session(newest)
            break
    return patch


def _derive_gold(
    session_seconds: int | None, net_cash_copper: int | None, flags: ObservationFlags
) -> GoldRate:
    if session_seconds is None or session_seconds <= 0:
        return RateUnavailable("zero_duration")
    if not flags.cash_baseline_valid:
        return RateUnavailable("invalid_baseline")
    if not flags.coverage_sufficient or net_cash_copper is None:
        return RateUnavailable("insufficient_coverage")
    return CopperPerHour(_div_half_away(net_cash_copper * 3600, session_seconds))


def _derive_xp(session_seconds: int | None, xp: XpGain, flags: ObservationFlags) -> XpRate:
    if session_seconds is None or session_seconds <= 0:
        return RateUnavailable("zero_duration")
    if isinstance(xp, XpIncomplete):
        return RateUnavailable("insufficient_coverage")
    if not flags.xp_meaningful:
        return RateUnavailable("xp_not_meaningful")
    if not flags.coverage_sufficient:
        return RateUnavailable("insufficient_coverage")
    if isinstance(xp, XpExact):
        return XpPerHour(_div_half_away(xp.amount * 3600, session_seconds))
    assert_never(xp)


def _div_half_away(numerator: int, denominator: int) -> int:
    if denominator < 0:
        numerator = -numerator
        denominator = -denominator
    negative = numerator < 0
    quotient, remainder = divmod(abs(numerator), denominator)
    if remainder * 2 >= denominator:
        quotient += 1
    if negative:
        return -quotient
    return quotient


def _record_payload(record: Record) -> dict[str, Any]:
    provided_gold: dict[str, Any] | None = None
    provided_xp: dict[str, Any] | None = None
    if record.provided_rates is not None:
        provided_gold = project_rate(record.provided_rates.gold, "copper")
        provided_xp = project_rate(record.provided_rates.xp, "xp")
    payload = {
        "cashBaselineValid": record.flags.cash_baseline_valid,
        "cached": record.flags.cached,
        "close": record.close,
        "coverageSufficient": record.flags.coverage_sufficient,
        "gap": record.flags.gap,
        "generation": record.record.generation,
        "goldPerHour": provided_gold,
        "inventoryAt": record.components.inventory,
        "kind": record.record.character.kind,
        "ledgerCopper": record.ledger_copper,
        "ledgerScalars": [[key, value] for key, value in record.ledger_scalars],
        "level": record.level,
        "moneyAt": record.components.money,
        "moneyCopper": record.money_copper,
        "netCashCopper": record.net_cash_copper,
        "observedAt": record.observed_at,
        "pricesAt": record.components.prices,
        "role": record.role.value,
        "sequence": record.record.sequence,
        "sessionId": record.session_id,
        "sessionSeconds": record.session_seconds,
        "snapshotCapturedAt": record.snapshot_captured_at,
        "snapshotTrigger": record.snapshot_trigger,
        "token": record.record.character.token,
        "valid": record.flags.valid,
        "xp": project_xp(record.xp),
        "xpAt": record.components.xp,
        "xpBar": record.xp_bar,
        "xpMax": record.xp_max,
        "xpMeaningful": record.flags.xp_meaningful,
        "xpPerHour": provided_xp,
        "xpSequenceComplete": record.flags.xp_sequence_complete,
        "zone": record.zone,
    }
    if record.items_value is not None:
        payload["itemsValue"] = record.items_value
    if record.net_worth_copper is not None:
        payload["netWorthCopper"] = record.net_worth_copper
    if record.cash_incomplete is True:
        payload["cashIncomplete"] = True
    if record.ledger_source is not None:
        payload["ledgerSource"] = record.ledger_source
    if record.ledger_confidence is not None:
        payload["ledgerConfidence"] = record.ledger_confidence
    if record.ledger_coalesced is not None:
        payload["ledgerCoalesced"] = record.ledger_coalesced
    if record.ledger_evidence_count is not None:
        payload["ledgerEvidenceCount"] = record.ledger_evidence_count
    if record.ledger_money_after is not None:
        payload["ledgerMoneyAfter"] = record.ledger_money_after
    return payload


def _snapshots_for_milestones(saved: Mapping[str, Any]) -> tuple[Mapping[str, Any], ...]:
    rows: list[Mapping[str, Any]] = []
    history = saved.get("history") or ()
    if isinstance(history, (list, tuple)):
        for item in history:
            if isinstance(item, Mapping):
                rows.append(item)
    latest = saved.get("latest")
    if isinstance(latest, Mapping):
        if (
            rows
            and rows[-1].get("capturedAt") == latest.get("capturedAt")
            and rows[-1].get("trigger") == latest.get("trigger")
        ):
            rows[-1] = latest
        else:
            rows.append(latest)
    return tuple(rows)


def _fold_records(
    prior: tuple[CharacterState, ...],
    incoming: tuple[Record, ...],
    payload_hash: Any,
    snapshots: tuple[Mapping[str, Any], ...] = (),
) -> list[_WorkingCharacter]:
    characters = {character.key: _working_from(character) for character in prior}
    grouped: dict[RecordId, list[Record]] = {}
    for record in incoming:
        grouped.setdefault(record.record, []).append(record)
    accepted: list[Record] = []
    ordered_ids = sorted(
        grouped,
        key=lambda record_id: (record_id.character.storage_id(), record_id.generation, record_id.sequence),
    )
    for record_id in ordered_ids:
        ranked = sorted(
            ((payload_hash(record), record) for record in grouped[record_id]),
            key=lambda item: item[0],
        )
        winner_hash, winner = ranked[0]
        intra: Conflict | None = None
        rejected_hash = ranked[-1][0]
        if len(ranked) > 1 and rejected_hash != winner_hash:
            intra = Conflict(record_id, winner_hash, rejected_hash)
        character = characters.get(winner.record.character)
        if character is None:
            character = _empty_working(winner.record.character)
            characters[character.key] = character
        stream = character.streams.get(winner.record.generation)
        if stream is None:
            stream = _WorkingStream(winner.record.generation, {}, [])
            character.streams[stream.generation] = stream
        if stream.hashes and winner.record.sequence < min(stream.hashes):
            continue
        stored = stream.hashes.get(winner.record.sequence)
        if stored is None:
            stream.hashes[winner.record.sequence] = winner_hash
            _remember_conflict(stream, intra)
            accepted.append(winner)
        elif stored == winner_hash:
            _remember_conflict(stream, intra)
        else:
            _remember_conflict(stream, Conflict(record_id, stored, winner_hash))
    _trim_hashes(characters)
    accepted = [
        record
        for record in accepted
        if record.record.sequence
        in characters[record.record.character].streams[record.record.generation].hashes
    ]
    by_character: dict[CharacterKey, list[Record]] = {}
    for record in accepted:
        by_character.setdefault(record.record.character, []).append(record)
    for key, rows in by_character.items():
        _project_character(characters[key], rows)
    _apply_milestones(characters, snapshots)
    _evict(characters, {record.record.character for record in incoming})
    return sorted(characters.values(), key=lambda character: character.key.storage_id())


def _apply_milestones(
    characters: dict[CharacterKey, _WorkingCharacter], snapshots: tuple[Mapping[str, Any], ...]
) -> None:
    grouped: dict[CharacterKey, list[Mapping[str, Any]]] = {}
    for snap in snapshots:
        key = character_key_from_snapshot(snap)
        if key is None:
            continue
        grouped.setdefault(key, []).append(snap)
    for character in characters.values():
        observations = extract_observations(character, grouped.get(character.key, ()))
        milestones, milestone_state = advance_milestones(
            character.milestones, character.milestone_state, observations
        )
        character.milestones = milestones
        character.milestone_state = milestone_state


def _remember_conflict(stream: _WorkingStream, conflict: Conflict | None) -> None:
    if conflict is None or conflict in stream.conflicts:
        return
    stream.conflicts.append(conflict)


def _trim_hashes(characters: Mapping[CharacterKey, _WorkingCharacter]) -> None:
    for character in characters.values():
        for stream in character.streams.values():
            if len(stream.hashes) > DEDUP_CAP:
                keep = sorted(stream.hashes)[-DEDUP_CAP:]
                stream.hashes = {sequence: stream.hashes[sequence] for sequence in keep}
            stream.conflicts = [
                conflict for conflict in stream.conflicts if conflict.record.sequence in stream.hashes
            ]


def _project_character(character: _WorkingCharacter, rows: list[Record]) -> None:
    samples: list[StoredSample] = []
    summaries: list[StoredSummary] = []
    ledger: list[StoredLedger] = []
    checkpoints: list[Record] = []
    for record in rows:
        role = record.role
        if role is RecordRole.SAMPLE:
            samples.append(_sample_from(record))
        elif role is RecordRole.CHECKPOINT:
            checkpoints.append(record)
        elif role is RecordRole.SUMMARY:
            summaries.append(_summary_from_record(record))
        elif role is RecordRole.LEDGER:
            ledger.append(_ledger_from(record))
        elif role is RecordRole.SNAPSHOT:
            continue
        else:
            assert_never(role)
    character.samples = _merge_rows(character.samples, samples)
    character.ledger = _merge_rows(character.ledger, ledger)
    character.summaries = _merge_rows(character.summaries, summaries)
    _place_checkpoints(character, checkpoints)


def _merge_rows(existing: list[Any], incoming: list[Any]) -> list[Any]:
    by_id = {row.record: row for row in existing}
    for row in incoming:
        if row.record not in by_id:
            by_id[row.record] = row
    return list(by_id.values())


def _place_checkpoints(character: _WorkingCharacter, checkpoints: list[Record]) -> None:
    candidates: list[ActiveCheckpoint] = []
    if character.active is not None:
        candidates.append(character.active)
    candidates.extend(_checkpoint_from(record) for record in checkpoints)
    closed = {summary.session_id for summary in character.summaries}
    eligible = [item for item in candidates if item.session_id not in closed]
    winner: ActiveCheckpoint | None = None
    if eligible:
        winner = max(eligible, key=lambda item: (item.record.generation, item.record.sequence))
    best: dict[str, ActiveCheckpoint] = {}
    for item in candidates:
        if winner is not None and item.record == winner.record:
            continue
        if winner is not None and item.session_id == winner.session_id:
            continue
        if item.session_id in closed:
            continue
        current = best.get(item.session_id)
        rank = (item.record.generation, item.record.sequence)
        if current is None or rank > (current.record.generation, current.record.sequence):
            best[item.session_id] = item
    for item in best.values():
        character.summaries.append(_superseded(item))
    character.active = winner


def _evict(characters: dict[CharacterKey, _WorkingCharacter], batch_keys: set[CharacterKey]) -> None:
    values = list(characters.values())
    for character in values:
        before = len(character.samples)
        character.samples = _keep_newest(
            character.samples, RETENTION.samples_per_character, character.key.storage_id()
        )
        character.summaries = _keep_newest(
            character.summaries, RETENTION.summaries_per_character, character.key.storage_id()
        )
        character.ledger = _keep_newest(
            character.ledger, RETENTION.ledger_per_character, character.key.storage_id()
        )
        if len(character.samples) < before:
            character.truncated = True
    _evict_global(values, "samples", RETENTION.samples_global)
    _evict_global(values, "summaries", RETENTION.summaries_global)
    _evict_global(values, "ledger", RETENTION.ledger_global)
    for character in values:
        if character.truncated and character.samples:
            character.coverage_from_sequence = min(sample.record.sequence for sample in character.samples)
    while len(characters) > RETENTION.characters:
        absent = [character for character in characters.values() if character.key not in batch_keys]
        pool = absent if absent else list(characters.values())
        victim = min(pool, key=_character_recency)
        del characters[victim.key]


def _evict_global(characters: list[_WorkingCharacter], kind: Literal["samples", "summaries", "ledger"], cap: int) -> None:
    ranked: list[tuple[tuple[bool, str, int, str], _WorkingCharacter, Any]] = []
    for character in characters:
        for row in _kind_rows(character, kind):
            ranked.append((_row_age(row, character.key.storage_id()), character, row))
    if len(ranked) <= cap:
        return
    ranked.sort(key=lambda item: item[0])
    drop = {id(row) for _, _, row in ranked[: len(ranked) - cap]}
    for character in characters:
        before = len(character.samples)
        if kind == "samples":
            character.samples = [row for row in character.samples if id(row) not in drop]
            if len(character.samples) < before:
                character.truncated = True
        elif kind == "summaries":
            character.summaries = [row for row in character.summaries if id(row) not in drop]
        elif kind == "ledger":
            character.ledger = [row for row in character.ledger if id(row) not in drop]
        else:
            assert_never(kind)


def _kind_rows(
    character: _WorkingCharacter, kind: Literal["samples", "summaries", "ledger"]
) -> list[Any]:
    if kind == "samples":
        return character.samples
    if kind == "summaries":
        return character.summaries
    if kind == "ledger":
        return character.ledger
    assert_never(kind)


def _keep_newest(rows: list[Any], cap: int, storage_id: str) -> list[Any]:
    if len(rows) <= cap:
        return rows
    ranked = sorted(rows, key=lambda row: _row_age(row, storage_id))
    return ranked[len(ranked) - cap :]


def _row_age(row: Any, storage_id: str) -> tuple[bool, str, int, str]:
    observed = row.observed_at if isinstance(row.observed_at, str) else None
    return (observed is not None, observed or "", row.record.sequence, storage_id)


def _character_recency(character: _WorkingCharacter) -> tuple[bool, str, str]:
    stamps: list[str] = []
    rows: tuple[StoredSample | StoredSummary | StoredLedger, ...] = (
        *character.samples,
        *character.summaries,
        *character.ledger,
    )
    for row in rows:
        if isinstance(row.observed_at, str) and row.observed_at != "":
            stamps.append(row.observed_at)
    if character.active is not None and isinstance(character.active.observed_at, str):
        if character.active.observed_at != "":
            stamps.append(character.active.observed_at)
    latest = max(stamps) if stamps else None
    return (latest is not None, latest or "", character.key.storage_id())


def _empty_working(key: CharacterKey) -> _WorkingCharacter:
    return _WorkingCharacter(key, {}, [], [], [], None, False, None)


def _working_from(state: CharacterState) -> _WorkingCharacter:
    streams: dict[int, _WorkingStream] = {}
    for stream in state.streams:
        streams[stream.generation] = _WorkingStream(
            stream.generation,
            {sequence: digest for sequence, digest in stream.hashes},
            list(stream.conflicts),
        )
    return _WorkingCharacter(
        state.key,
        streams,
        list(state.samples),
        list(state.summaries),
        list(state.ledger),
        state.active,
        state.truncated,
        state.coverage_from_sequence,
        state.milestones,
        state.milestone_state,
    )


def _freeze(character: _WorkingCharacter) -> CharacterState:
    streams: list[StreamState] = []
    for generation in sorted(character.streams):
        stream = character.streams[generation]
        if not stream.hashes:
            continue
        hashes = tuple(sorted(stream.hashes.items()))
        conflicts = tuple(
            sorted(stream.conflicts, key=lambda item: (item.record.sequence, item.kept_hash, item.rejected_hash))
        )
        streams.append(StreamState(generation, hashes[-1][0], hashes, conflicts))
    return CharacterState(
        key=character.key,
        streams=tuple(streams),
        samples=tuple(sorted(character.samples, key=_body_order)),
        summaries=tuple(sorted(character.summaries, key=_body_order)),
        ledger=tuple(sorted(character.ledger, key=_body_order)),
        active=character.active,
        truncated=character.truncated,
        coverage_from_sequence=character.coverage_from_sequence if character.truncated else None,
        milestones=tuple(character.milestones),
        milestone_state=character.milestone_state,
    )


def _body_order(row: Any) -> tuple[int, int]:
    return (row.record.generation, row.record.sequence)


def is_logout_zero_summary(
    session_id: str,
    close: CloseReason,
    xp_meaningful: bool,
    gold: GoldRate,
) -> bool:
    if session_id not in LOGOUT_ZERO_SESSION_IDS:
        return False
    if close != "logout":
        return False
    if xp_meaningful:
        return False
    return isinstance(gold, CopperPerHour) and gold.copper < 0


def _quarantine_summary(summary: StoredSummary) -> StoredSummary:
    flagged = summary.quarantined or is_logout_zero_summary(
        summary.session_id, summary.close, summary.flags.xp_meaningful, summary.gold
    )
    if not flagged:
        return summary
    gold: GoldRate = summary.gold
    net_cash = summary.net_cash_copper
    if isinstance(gold, CopperPerHour):
        gold = RateUnavailable("insufficient_coverage")
        net_cash = None
    reason = summary.quarantine_reason or LOGOUT_ZERO_REASON
    return StoredSummary(
        record=summary.record,
        session_id=summary.session_id,
        observed_at=summary.observed_at,
        session_seconds=summary.session_seconds,
        net_cash_copper=net_cash,
        xp=summary.xp,
        gold=gold,
        xp_rate=summary.xp_rate,
        close=summary.close,
        flags=summary.flags,
        origin=summary.origin,
        quarantined=True,
        quarantine_reason=reason,
    )


def _sample_from(record: Record) -> StoredSample:
    return StoredSample(
        record=record.record,
        session_id=record.session_id,
        observed_at=record.observed_at,
        money_copper=record.money_copper,
        level=record.level,
        xp_bar=record.xp_bar,
        xp_max=record.xp_max,
        zone=record.zone,
        flags=record.flags,
        components=record.components,
        items_value=record.items_value,
        net_worth_copper=record.net_worth_copper,
        cash_incomplete=record.cash_incomplete,
    )


def _ledger_from(record: Record) -> StoredLedger:
    return StoredLedger(
        record=record.record,
        session_id=record.session_id,
        observed_at=record.observed_at,
        copper=record.ledger_copper,
        scalars=record.ledger_scalars,
        source=record.ledger_source,
        confidence=record.ledger_confidence,
        coalesced=record.ledger_coalesced,
        evidence_count=record.ledger_evidence_count,
        money_after_copper=record.ledger_money_after,
    )


def _summary_from_record(record: Record) -> StoredSummary:
    gold, xp_rate = publish_rates(
        record.session_seconds,
        record.net_cash_copper,
        record.xp,
        record.flags,
        record.provided_rates,
    )
    return _quarantine_summary(
        StoredSummary(
            record=record.record,
            session_id=record.session_id,
            observed_at=record.observed_at,
            session_seconds=record.session_seconds,
            net_cash_copper=record.net_cash_copper,
            xp=record.xp,
            gold=gold,
            xp_rate=xp_rate,
            close=_close_or(record.close, "complete"),
            flags=record.flags,
            origin="record",
        )
    )


def _checkpoint_from(record: Record) -> ActiveCheckpoint:
    gold, xp_rate = publish_rates(
        record.session_seconds,
        record.net_cash_copper,
        record.xp,
        record.flags,
        record.provided_rates,
    )
    return ActiveCheckpoint(
        record=record.record,
        session_id=record.session_id,
        observed_at=record.observed_at,
        session_seconds=record.session_seconds,
        net_cash_copper=record.net_cash_copper,
        xp=record.xp,
        gold=gold,
        xp_rate=xp_rate,
        flags=record.flags,
        components=record.components,
        close=_close_or(record.close, "open"),
    )


def _superseded(active: ActiveCheckpoint) -> StoredSummary:
    return _quarantine_summary(
        StoredSummary(
            record=active.record,
            session_id=active.session_id,
            observed_at=active.observed_at,
            session_seconds=active.session_seconds,
            net_cash_copper=active.net_cash_copper,
            xp=active.xp,
            gold=active.gold,
            xp_rate=active.xp_rate,
            close="abandoned",
            flags=active.flags,
            origin="superseded",
        )
    )


def _close_or(value: CloseReason | None, default: CloseReason) -> CloseReason:
    if value == "open" or value == "logout" or value == "abandoned" or value == "complete":
        return value
    return default


def _character_json(character: CharacterState) -> dict[str, Any]:
    return {
        "key": {"kind": character.key.kind, "token": character.key.token},
        "streams": [_stream_json(stream) for stream in character.streams],
        "samples": [_sample_json(sample) for sample in character.samples],
        "summaries": [_summary_json(summary) for summary in character.summaries],
        "ledger": [_ledger_json(row) for row in character.ledger],
        "active": None if character.active is None else published_session(character.active),
        "truncated": character.truncated,
        "coverageFromSequence": character.coverage_from_sequence,
        "milestones": [milestone_to_json(row) for row in character.milestones],
        "milestoneState": milestone_state_to_json(character.milestone_state),
    }


def _stream_json(stream: StreamState) -> dict[str, Any]:
    return {
        "generation": stream.generation,
        "highSequence": stream.high_sequence,
        "hashes": [{"sequence": sequence, "hash": digest} for sequence, digest in stream.hashes],
        "conflicts": [
            {
                "sequence": conflict.record.sequence,
                "keptHash": conflict.kept_hash,
                "rejectedHash": conflict.rejected_hash,
            }
            for conflict in stream.conflicts
        ],
    }


def _flags_json(flags: ObservationFlags) -> dict[str, bool]:
    return {
        "valid": flags.valid,
        "cached": flags.cached,
        "gap": flags.gap,
        "xpSequenceComplete": flags.xp_sequence_complete,
        "cashBaselineValid": flags.cash_baseline_valid,
        "coverageSufficient": flags.coverage_sufficient,
        "xpMeaningful": flags.xp_meaningful,
    }


def _sample_json(sample: StoredSample) -> dict[str, Any]:
    body: dict[str, Any] = {
        "generation": sample.record.generation,
        "sequence": sample.record.sequence,
        "sessionId": sample.session_id,
        "observedAt": sample.observed_at,
        "moneyCopper": sample.money_copper,
        "level": sample.level,
        "xp": sample.xp_bar,
        "xpMax": sample.xp_max,
        "zone": sample.zone,
        **_flags_json(sample.flags),
        "moneyAt": sample.components.money,
        "xpAt": sample.components.xp,
        "inventoryAt": sample.components.inventory,
        "pricesAt": sample.components.prices,
    }
    if sample.items_value is not None:
        body["itemsValue"] = sample.items_value
    if sample.net_worth_copper is not None:
        body["netWorthCopper"] = sample.net_worth_copper
    if sample.cash_incomplete is True:
        body["cashIncomplete"] = True
    return body


def _summary_json(summary: StoredSummary) -> dict[str, Any]:
    marked = _quarantine_summary(summary)
    body: dict[str, Any] = {
        "generation": marked.record.generation,
        "sequence": marked.record.sequence,
        "sessionId": marked.session_id,
        "observedAt": marked.observed_at,
        "sessionSeconds": marked.session_seconds,
        "netCashCopper": marked.net_cash_copper,
        "xp": project_xp(marked.xp),
        "goldPerHour": project_rate(marked.gold, "copper"),
        "xpPerHour": project_rate(marked.xp_rate, "xp"),
        "close": marked.close,
        "origin": marked.origin,
        **_flags_json(marked.flags),
    }
    if marked.quarantined:
        body["quarantined"] = True
        if marked.quarantine_reason is not None:
            body["quarantineReason"] = marked.quarantine_reason
        if "netCashCopper" in body and marked.net_cash_copper is None:
            body.pop("netCashCopper", None)
    return body


def _ledger_json(row: StoredLedger) -> dict[str, Any]:
    body: dict[str, Any] = {
        "generation": row.record.generation,
        "sequence": row.record.sequence,
        "sessionId": row.session_id,
        "observedAt": row.observed_at,
        "copper": row.copper,
        "scalars": [{"name": key, "value": value} for key, value in row.scalars],
    }
    if row.source is not None:
        body["source"] = row.source
    if row.confidence is not None:
        body["confidence"] = row.confidence
    if row.coalesced is not None:
        body["coalesced"] = row.coalesced
    if row.evidence_count is not None:
        body["evidenceCount"] = row.evidence_count
    if row.money_after_copper is not None:
        body["moneyAfterCopper"] = row.money_after_copper
    return body


def _load_telemetry(
    raw: Any,
) -> tuple[tuple[CharacterState, ...], TelemetryRejected | None, OpaqueTelemetry | None, tuple[CaptureAttestation, ...]]:
    if not isinstance(raw, dict):
        return (), None, None, ()
    version = raw.get("schemaVersion")
    if type(version) is int and version == TELEMETRY_SCHEMA_VERSION:
        return _load_characters(raw), _load_error(raw.get("error")), None, _load_captures(raw)
    return (), None, OpaqueTelemetry(raw), ()


def _load_error(raw: Any) -> TelemetryRejected | None:
    if not isinstance(raw, dict):
        return None
    reason = raw.get("reason")
    message = raw.get("message")
    if not isinstance(message, str):
        return None
    if reason == "unsupported_version":
        return TelemetryRejected("unsupported_version", message)
    if reason == "invalid":
        return TelemetryRejected("invalid", message)
    return None


def _load_characters(raw: Mapping[str, Any]) -> tuple[CharacterState, ...]:
    table = raw.get("characters")
    if not isinstance(table, dict):
        return ()
    characters: list[CharacterState] = []
    for storage_id, payload in table.items():
        character = _character_from_json(storage_id, payload)
        if character is not None:
            characters.append(character)
    characters.sort(key=lambda item: item.key.storage_id())
    return tuple(characters)


def _character_from_json(storage_id: Any, payload: Any) -> CharacterState | None:
    if not isinstance(payload, dict):
        return None
    key = _key_from_json(payload.get("key"), storage_id)
    if key is None:
        return None
    streams: list[StreamState] = []
    raw_streams = payload.get("streams")
    if isinstance(raw_streams, list):
        for raw_stream in raw_streams:
            stream = _stream_from_json(key, raw_stream)
            if stream is not None:
                streams.append(stream)
    streams.sort(key=lambda item: item.generation)
    samples = _rows_from_json(payload.get("samples"), key, _sample_from_json)
    summaries = _rows_from_json(payload.get("summaries"), key, _summary_from_json)
    ledger = _rows_from_json(payload.get("ledger"), key, _ledger_from_json)
    active = _active_from_json(key, payload.get("active"))
    truncated = payload.get("truncated") is True
    coverage = payload.get("coverageFromSequence")
    coverage_from = coverage if type(coverage) is int else None
    return CharacterState(
        key=key,
        streams=tuple(streams),
        samples=tuple(sorted(samples, key=_body_order)),
        summaries=tuple(sorted(summaries, key=_body_order)),
        ledger=tuple(sorted(ledger, key=_body_order)),
        active=active,
        truncated=truncated,
        coverage_from_sequence=coverage_from if truncated else None,
        milestones=parse_milestones(payload.get("milestones")),
        milestone_state=parse_milestone_state(payload.get("milestoneState")),
    )


def _rows_from_json(raw: Any, key: CharacterKey, loader: Any) -> list[Any]:
    if not isinstance(raw, list):
        return []
    rows: list[Any] = []
    for item in raw:
        row = loader(key, item)
        if row is not None:
            rows.append(row)
    return rows


def _key_from_json(raw: Any, storage_id: Any) -> CharacterKey | None:
    if isinstance(raw, dict):
        kind = raw.get("kind")
        token = raw.get("token")
        if (kind == "id" or kind == "fallback") and isinstance(token, str) and token != "":
            if kind == "id":
                return CharacterKey("id", token)
            return CharacterKey("fallback", token)
    if not isinstance(storage_id, str) or ":" not in storage_id:
        return None
    kind, token = storage_id.split(":", 1)
    if token == "":
        return None
    if kind == "id":
        return CharacterKey("id", token)
    if kind == "fallback":
        return CharacterKey("fallback", token)
    return None


def _stream_from_json(key: CharacterKey, raw: Any) -> StreamState | None:
    if not isinstance(raw, dict) or type(raw.get("generation")) is not int:
        return None
    generation = raw["generation"]
    hashes: list[tuple[int, str]] = []
    raw_hashes = raw.get("hashes")
    if isinstance(raw_hashes, list):
        for item in raw_hashes:
            if not isinstance(item, dict):
                continue
            sequence = item.get("sequence")
            digest = item.get("hash")
            if type(sequence) is int and isinstance(digest, str):
                hashes.append((sequence, digest))
    hashes.sort(key=lambda item: item[0])
    conflicts: list[Conflict] = []
    raw_conflicts = raw.get("conflicts")
    if isinstance(raw_conflicts, list):
        known = {sequence for sequence, _digest in hashes}
        for item in raw_conflicts:
            if not isinstance(item, dict):
                continue
            sequence = item.get("sequence")
            kept = item.get("keptHash")
            rejected = item.get("rejectedHash")
            if type(sequence) is not int or sequence not in known:
                continue
            if not isinstance(kept, str) or not isinstance(rejected, str):
                continue
            conflicts.append(
                Conflict(RecordId(key, generation, sequence), kept, rejected)
            )
    if not hashes:
        return None
    conflicts.sort(key=lambda item: (item.record.sequence, item.kept_hash, item.rejected_hash))
    return StreamState(generation, hashes[-1][0], tuple(hashes), tuple(conflicts))


def _sample_from_json(key: CharacterKey, raw: Any) -> StoredSample | None:
    record = _record_id_from_json(key, raw)
    if record is None or not isinstance(raw, dict):
        return None
    session_id = raw.get("sessionId")
    if not isinstance(session_id, str):
        return None
    cash_incomplete = raw.get("cashIncomplete")
    return StoredSample(
        record=record,
        session_id=session_id,
        observed_at=raw.get("observedAt") if isinstance(raw.get("observedAt"), str) else None,
        money_copper=raw.get("moneyCopper") if type(raw.get("moneyCopper")) is int else None,
        level=raw.get("level") if type(raw.get("level")) is int else None,
        xp_bar=raw.get("xp") if type(raw.get("xp")) is int else None,
        xp_max=raw.get("xpMax") if type(raw.get("xpMax")) is int else None,
        zone=raw.get("zone") if isinstance(raw.get("zone"), str) else None,
        flags=_flags_from_json(raw),
        components=_components_from_json(raw),
        items_value=raw.get("itemsValue") if type(raw.get("itemsValue")) is int else None,
        net_worth_copper=raw.get("netWorthCopper") if type(raw.get("netWorthCopper")) is int else None,
        cash_incomplete=True if cash_incomplete is True else None,
    )


def _summary_from_json(key: CharacterKey, raw: Any) -> StoredSummary | None:
    record = _record_id_from_json(key, raw)
    if record is None or not isinstance(raw, dict):
        return None
    session_id = raw.get("sessionId")
    if not isinstance(session_id, str):
        return None
    raw_origin = raw.get("origin")
    origin: Literal["record", "superseded"] = "superseded" if raw_origin == "superseded" else "record"
    reason = raw.get("quarantineReason")
    return _quarantine_summary(
        StoredSummary(
            record=record,
            session_id=session_id,
            observed_at=raw.get("observedAt") if isinstance(raw.get("observedAt"), str) else None,
            session_seconds=raw.get("sessionSeconds") if type(raw.get("sessionSeconds")) is int else None,
            net_cash_copper=raw.get("netCashCopper") if type(raw.get("netCashCopper")) is int else None,
            xp=_xp_from_json(raw.get("xp")),
            gold=_gold_from_json(raw.get("goldPerHour")),
            xp_rate=_xp_rate_from_json(raw.get("xpPerHour")),
            close=_load_close(raw.get("close"), "complete"),
            flags=_flags_from_json(raw),
            origin=origin,
            quarantined=raw.get("quarantined") is True,
            quarantine_reason=reason if isinstance(reason, str) else None,
        )
    )


def _ledger_from_json(key: CharacterKey, raw: Any) -> StoredLedger | None:
    record = _record_id_from_json(key, raw)
    if record is None or not isinstance(raw, dict):
        return None
    session_id = raw.get("sessionId")
    if not isinstance(session_id, str):
        return None
    scalars: list[tuple[str, str | int | float | bool | None]] = []
    raw_scalars = raw.get("scalars")
    if isinstance(raw_scalars, list):
        for item in raw_scalars:
            if not isinstance(item, dict) or not isinstance(item.get("name"), str):
                continue
            value = item.get("value")
            if value is None or type(value) is bool or type(value) is int or type(value) is float or isinstance(value, str):
                scalars.append((item["name"], value))
    source = raw.get("source")
    confidence = raw.get("confidence")
    coalesced = raw.get("coalesced")
    evidence_count = raw.get("evidenceCount")
    money_after = raw.get("moneyAfterCopper")
    return StoredLedger(
        record=record,
        session_id=session_id,
        observed_at=raw.get("observedAt") if isinstance(raw.get("observedAt"), str) else None,
        copper=raw.get("copper") if type(raw.get("copper")) is int else None,
        scalars=tuple(scalars),
        source=source if source in LEDGER_SOURCES else None,
        confidence=confidence if confidence in LEDGER_CONFIDENCE else None,
        coalesced=coalesced if type(coalesced) is bool else None,
        evidence_count=evidence_count if type(evidence_count) is int else None,
        money_after_copper=money_after if type(money_after) is int else None,
    )


def _active_from_json(key: CharacterKey, raw: Any) -> ActiveCheckpoint | None:
    record = _record_id_from_json(key, raw)
    if record is None or not isinstance(raw, dict):
        return None
    session_id = raw.get("sessionId")
    if not isinstance(session_id, str):
        return None
    return ActiveCheckpoint(
        record=record,
        session_id=session_id,
        observed_at=raw.get("observedAt") if isinstance(raw.get("observedAt"), str) else None,
        session_seconds=raw.get("sessionSeconds") if type(raw.get("sessionSeconds")) is int else None,
        net_cash_copper=raw.get("netCashCopper") if type(raw.get("netCashCopper")) is int else None,
        xp=_xp_from_json(raw.get("xp")),
        gold=_gold_from_json(raw.get("goldPerHour")),
        xp_rate=_xp_rate_from_json(raw.get("xpPerHour")),
        flags=_flags_from_json(raw),
        components=_components_from_json(raw),
        close=_load_close(raw.get("close"), "open"),
    )


def _record_id_from_json(key: CharacterKey, raw: Any) -> RecordId | None:
    if not isinstance(raw, dict):
        return None
    generation = raw.get("generation")
    sequence = raw.get("sequence")
    if type(generation) is not int or type(sequence) is not int:
        return None
    return RecordId(key, generation, sequence)


def _flags_from_json(raw: Mapping[str, Any]) -> ObservationFlags:
    return ObservationFlags(
        valid=raw.get("valid") is not False,
        cached=raw.get("cached") is True,
        gap=raw.get("gap") is True,
        xp_sequence_complete=raw.get("xpSequenceComplete") is True,
        cash_baseline_valid=raw.get("cashBaselineValid") is not False,
        coverage_sufficient=raw.get("coverageSufficient") is not False,
        xp_meaningful=raw.get("xpMeaningful") is not False,
    )


def _components_from_json(raw: Mapping[str, Any]) -> ComponentTimes:
    def text(name: str) -> str | None:
        value = raw.get(name)
        if isinstance(value, str):
            return value
        return None

    return ComponentTimes(
        money=text("moneyAt"),
        xp=text("xpAt"),
        inventory=text("inventoryAt"),
        prices=text("pricesAt"),
    )


def _xp_from_json(raw: Any) -> XpGain:
    if isinstance(raw, dict) and type(raw.get("exact")) is int and raw.get("incomplete") is not True:
        return XpExact(raw["exact"])
    return XpIncomplete()


def _gold_from_json(raw: Any) -> GoldRate:
    if isinstance(raw, dict) and type(raw.get("copperPerHour")) is int and "unavailable" not in raw:
        return CopperPerHour(raw["copperPerHour"])
    return RateUnavailable(_reason_from_json(raw))


def _xp_rate_from_json(raw: Any) -> XpRate:
    if isinstance(raw, dict) and type(raw.get("perHour")) is int and "unavailable" not in raw:
        return XpPerHour(raw["perHour"])
    return RateUnavailable(_reason_from_json(raw))


def _reason_from_json(raw: Any) -> RateReason:
    if isinstance(raw, dict):
        reason = raw.get("unavailable")
        if reason == "zero_duration":
            return "zero_duration"
        if reason == "invalid_baseline":
            return "invalid_baseline"
        if reason == "insufficient_coverage":
            return "insufficient_coverage"
        if reason == "xp_not_meaningful":
            return "xp_not_meaningful"
    return "insufficient_coverage"


def _load_close(value: Any, default: CloseReason) -> CloseReason:
    if value == "open":
        return "open"
    if value == "logout":
        return "logout"
    if value == "abandoned":
        return "abandoned"
    if value == "complete":
        return "complete"
    return default


def point_from_snapshot(snapshot: Mapping[str, Any]) -> dict[str, Any]:
    raw_character = snapshot.get("character")
    character = raw_character if isinstance(raw_character, dict) else {}
    raw_location = snapshot.get("location")
    location = raw_location if isinstance(raw_location, dict) else {}
    wealth = wealth_from_snapshot(snapshot)
    return {
        "capturedAt": snapshot.get("capturedAt"),
        "trigger": snapshot.get("trigger"),
        "money": character.get("money"),
        "level": character.get("level"),
        "xp": character.get("xp"),
        "xpMax": character.get("xpMax"),
        "zone": location.get("zone"),
        "gold": wealth.get("gold"),
        "itemsValue": wealth.get("itemsValue"),
        "boundValue": wealth.get("boundValue"),
        "total": wealth.get("total"),
    }


def build_sessions(points: list[Any]) -> list[dict[str, Any]]:
    sessions: list[dict[str, Any]] = []
    current: list[dict[str, Any]] = []
    for raw in points:
        if not isinstance(raw, dict):
            continue
        if not current:
            current = [raw]
            continue
        if _starts_new_session(current[-1], raw):
            sessions.append(_summarize_session(current))
            current = [raw]
        else:
            current.append(raw)
    if current:
        sessions.append(_summarize_session(current))
    return sessions


def build_wealth_series(points: list[Any]) -> list[dict[str, Any]]:
    series: list[dict[str, Any]] = []
    for raw in points:
        if not isinstance(raw, dict):
            continue
        series.append(
            {
                "capturedAt": raw.get("capturedAt"),
                "gold": raw.get("gold"),
                "itemsValue": raw.get("itemsValue"),
                "total": raw.get("total"),
            }
        )
    return series


def _starts_new_session(prev: Mapping[str, Any], curr: Mapping[str, Any]) -> bool:
    if curr.get("trigger") == "login":
        return True
    if prev.get("trigger") == "logout":
        return True
    gap = _gap_seconds(prev.get("capturedAt"), curr.get("capturedAt"))
    return gap is not None and gap > SESSION_GAP_SECONDS


def _summarize_session(points: list[dict[str, Any]]) -> dict[str, Any]:
    first = points[0]
    last = points[-1]
    session: dict[str, Any] = {
        "origin": "legacy_gap",
        "xpMethod": "skipped_level_xpmax",
        "startedAt": first.get("capturedAt"),
        "endedAt": last.get("capturedAt"),
        "triggerStart": first.get("trigger"),
        "triggerEnd": last.get("trigger"),
        "zones": _zones(points),
    }
    duration = _gap_seconds(first.get("capturedAt"), last.get("capturedAt"))
    if duration is not None:
        session["durationSeconds"] = int(duration)
    gold_delta = _delta(first.get("money"), last.get("money"))
    if gold_delta is None:
        gold_delta = _delta(first.get("gold"), last.get("gold"))
    if gold_delta is not None:
        session["goldDelta"] = gold_delta
    wealth_delta = _delta(first.get("total"), last.get("total"))
    if wealth_delta is not None:
        session["wealthDelta"] = wealth_delta
    start_level = _number(first.get("level"))
    end_level = _number(last.get("level"))
    if start_level is not None:
        session["startLevel"] = start_level
    if end_level is not None:
        session["endLevel"] = end_level
    if start_level is not None and end_level is not None:
        session["levelsGained"] = end_level - start_level
    xp_gained = _xp_gained(points)
    if xp_gained is not None:
        session["xpGained"] = xp_gained
    return session


def _zones(points: Sequence[Mapping[str, Any]]) -> list[str]:
    out: list[str] = []
    seen: set[str] = set()
    for point in points:
        zone = point.get("zone")
        if not isinstance(zone, str) or zone == "" or zone in seen:
            continue
        seen.add(zone)
        out.append(zone)
    return out


def _xp_gained(points: Sequence[Mapping[str, Any]]) -> int | float | None:
    total: int | float = 0
    any_step = False
    i = 1
    while i < len(points):
        step = _xp_step(points[i - 1], points[i])
        if step is not None:
            total += step
            any_step = True
        i += 1
    if not any_step:
        return None
    return total


def _xp_step(prev: Mapping[str, Any], curr: Mapping[str, Any]) -> int | float | None:
    prev_level = _number(prev.get("level"))
    curr_level = _number(curr.get("level"))
    prev_xp = _number(prev.get("xp"))
    curr_xp = _number(curr.get("xp"))
    prev_max = _number(prev.get("xpMax"))
    curr_max = _number(curr.get("xpMax"))
    if prev_level is None or curr_level is None:
        return None
    if curr_level == prev_level:
        if prev_xp is None or curr_xp is None:
            return None
        return max(0, curr_xp - prev_xp)
    if curr_level > prev_level:
        gained: int | float = 0
        if prev_max is not None and prev_xp is not None:
            gained += max(0, prev_max - prev_xp)
        skipped = int(curr_level - prev_level) - 1
        if skipped > 0:
            bar = curr_max if curr_max is not None else prev_max
            if bar is not None:
                gained += skipped * bar
        if curr_xp is not None:
            gained += max(0, curr_xp)
        return gained
    return 0


def _gap_seconds(start: Any, end: Any) -> float | None:
    first = _parse_iso(start)
    last = _parse_iso(end)
    if first is None or last is None:
        return None
    return (last - first).total_seconds()


def _parse_iso(value: Any) -> datetime | None:
    if not isinstance(value, str) or not value:
        return None
    text = value.strip()
    if text.endswith("Z"):
        text = text[:-1] + "+00:00"
    try:
        parsed = datetime.fromisoformat(text)
    except ValueError:
        return None
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=timezone.utc)
    return parsed


def _delta(start: Any, end: Any) -> int | float | None:
    first = _number(start)
    last = _number(end)
    if first is None or last is None:
        return None
    return last - first


def _number(value: Any) -> int | float | None:
    if type(value) in (int, float):
        return value
    return None
