from __future__ import annotations

import json
from dataclasses import dataclass, replace
from pathlib import Path
from typing import Any, Literal, Mapping

from companion.history import (
    ActiveCheckpoint,
    CharacterKey,
    CharacterState,
    CloseReason,
    CopperPerHour,
    HistoryDoc,
    ObservationFlags,
    RateUnavailable,
    StoredSummary,
    XpExact,
    XpIncomplete,
    XpPerHour,
    character_key_from_snapshot,
    project_rate,
    project_xp,
)

BRIEF_SCHEMA_VERSION = 1
BRIEF_BYTE_LIMIT = 5000
ECONOMY_LEVEL = 60
MAX_SIGNALS = 5
MAX_GOALS = 8
MAX_GOAL_LABEL = 80
MAX_CAVEATS = 12
SETTINGS_FILENAME = "coach-settings.json"
SIGNAL_KINDS = ("caveat", "progression", "goal", "session", "advice")
LifeStageId = Literal["levelling", "economy", "unknown"]
LifeStageSource = Literal["automatic", "override", "unknown"]
Authority = Literal["explicit", "checkpoint", "superseded"]
Confidence = Literal["verified", "likely", "unknown"]
_AUTHORITY_RANK = {"explicit": 0, "checkpoint": 1, "superseded": 2}


@dataclass(frozen=True)
class SessionRef:
    character: CharacterKey
    session_id: str
    generation: int
    sequence: int
    observed_at: str | None


@dataclass(frozen=True)
class CoachingSession:
    ref: SessionRef
    close: CloseReason
    authority: Authority
    session_seconds: int | None
    net_cash_copper: int | None
    xp: Any
    gold: Any
    xp_rate: Any
    flags: ObservationFlags
    incomplete: bool
    comparable: bool


@dataclass(frozen=True)
class Signal:
    kind: Literal["caveat", "progression", "goal", "session", "advice"]
    text: str
    source: str
    observed_at: str | None
    confidence: Confidence | None = None


@dataclass(frozen=True)
class GoalItem:
    label: str
    progress: str | None = None


@dataclass(frozen=True)
class Goals:
    available: bool
    items: tuple[GoalItem, ...]


@dataclass(frozen=True)
class LifeStage:
    id: LifeStageId
    source: LifeStageSource


@dataclass(frozen=True)
class Changes:
    available: bool
    baseline_observed_at: str | None = None
    observation_at: str | None = None
    summary: str = ""


@dataclass(frozen=True)
class Brief:
    schema_version: int
    captured_at: str | None
    session: SessionRef | None
    life_stage: LifeStage
    goals: Goals
    changes: Changes
    signals: tuple[Signal, ...]
    caveats: tuple[str, ...]


@dataclass(frozen=True)
class Debrief:
    available: bool
    session_id: str | None
    observed_at: str | None
    session_seconds: int | None
    net_cash_copper: int | None
    xp: Any
    gold: Any
    xp_rate: Any
    next_step: str | None
    caveats: tuple[str, ...]


@dataclass(frozen=True)
class CharacterSettings:
    stage: LifeStageId | None
    goals: tuple[str, ...] | None


@dataclass(frozen=True)
class CoachSettings:
    characters: dict[str, CharacterSettings]


def unexpected_history_entry(path: Path) -> bool:
    try:
        if path.is_symlink():
            return not path.is_file()
    except OSError:
        return True
    return path.exists() and not path.is_file()


def project_sessions(character: CharacterState) -> tuple[CoachingSession, ...]:
    ranked: dict[str, tuple[int, tuple[int, int], CoachingSession]] = {}

    def consider(session: CoachingSession, rank: int) -> None:
        stamp = (session.ref.generation, session.ref.sequence)
        current = ranked.get(session.ref.session_id)
        if current is None:
            ranked[session.ref.session_id] = (rank, stamp, session)
            return
        current_rank, current_stamp, _existing = current
        if rank < current_rank or (rank == current_rank and stamp > current_stamp):
            ranked[session.ref.session_id] = (rank, stamp, session)

    for summary in character.summaries:
        if summary.quarantined:
            continue
        session = _from_summary(character.key, summary)
        if session is None:
            continue
        consider(session, _AUTHORITY_RANK[session.authority])
    if character.active is not None:
        session = _from_checkpoint(character.key, character.active)
        if session is not None:
            consider(session, _AUTHORITY_RANK[session.authority])
    ordered = sorted(
        ranked.values(),
        key=lambda item: (
            item[2].ref.observed_at is None,
            item[2].ref.observed_at or "",
            item[2].ref.generation,
            item[2].ref.sequence,
        ),
    )
    return tuple(item[2] for item in ordered)


def select_character(snapshot: Mapping[str, Any], doc: HistoryDoc) -> CharacterState | None:
    key = character_key_from_snapshot(snapshot)
    if key is None:
        return None
    for character in doc.characters:
        if character.key == key:
            return character
    return None


def select_session(
    sessions: tuple[CoachingSession, ...], snapshot: Mapping[str, Any]
) -> CoachingSession | None:
    if not sessions:
        return None
    published = snapshot.get("session")
    session_id = published.get("sessionId") if isinstance(published, dict) else None
    if isinstance(session_id, str) and session_id:
        for session in sessions:
            if session.ref.session_id == session_id:
                return session
    return sessions[-1]


def select_baseline(
    sessions: tuple[CoachingSession, ...], selected: CoachingSession | None
) -> CoachingSession | None:
    if selected is None:
        return None
    prior: CoachingSession | None = None
    for session in sessions:
        if session.ref.session_id == selected.ref.session_id:
            return prior
        if session.comparable:
            prior = session
    return prior


def newest_logout(sessions: tuple[CoachingSession, ...]) -> CoachingSession | None:
    for session in reversed(sessions):
        if session.close == "logout" and session.authority == "explicit" and not session.incomplete:
            return session
    return None


def load_settings(path: Path) -> CoachSettings:
    if not path.is_file():
        return CoachSettings({})
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError):
        return CoachSettings({})
    if not isinstance(data, dict):
        return CoachSettings({})
    raw = data.get("characters")
    if not isinstance(raw, dict):
        return CoachSettings({})
    out: dict[str, CharacterSettings] = {}
    for key, body in raw.items():
        if not isinstance(key, str) or not isinstance(body, dict):
            continue
        stage = body.get("stage")
        stage_id: LifeStageId | None
        if stage in ("levelling", "economy"):
            stage_id = stage
        else:
            stage_id = None
        goals_raw = body.get("goals")
        goals: tuple[str, ...] | None
        if goals_raw is None and "goals" not in body:
            goals = None
        elif isinstance(goals_raw, list):
            labels: list[str] = []
            for item in goals_raw[:MAX_GOALS]:
                if isinstance(item, str):
                    label = item.strip()[:MAX_GOAL_LABEL]
                    if label:
                        labels.append(label)
            goals = tuple(labels)
        else:
            goals = None
        out[key] = CharacterSettings(stage_id, goals)
    return CoachSettings(out)


def life_stage(
    snapshot: Mapping[str, Any], settings: CoachSettings, key: CharacterKey | None
) -> LifeStage:
    if key is not None:
        configured = settings.characters.get(key.storage_id())
        if configured is not None and configured.stage is not None:
            return LifeStage(configured.stage, "override")
    character = snapshot.get("character")
    level = character.get("level") if isinstance(character, dict) else None
    if type(level) is not int:
        return LifeStage("unknown", "unknown")
    if level >= ECONOMY_LEVEL:
        return LifeStage("economy", "automatic")
    return LifeStage("levelling", "automatic")


def goal_state(
    snapshot: Mapping[str, Any], settings: CoachSettings, key: CharacterKey | None
) -> Goals:
    if key is None:
        return Goals(False, ())
    configured = settings.characters.get(key.storage_id())
    if configured is None or configured.goals is None:
        return Goals(False, ())
    items: list[GoalItem] = []
    for label in configured.goals:
        items.append(GoalItem(label, _goal_progress(snapshot, label)))
    return Goals(True, tuple(items))


def matching_ledger_slice(
    snapshot: Mapping[str, Any], selected: CoachingSession | None, key: CharacterKey | None
) -> Mapping[str, Any] | None:
    if selected is None or key is None:
        return None
    snap_key = character_key_from_snapshot(snapshot)
    if snap_key != key:
        return None
    view = snapshot.get("ledgerView")
    if not isinstance(view, dict):
        return None
    session = view.get("session")
    if not isinstance(session, dict):
        return None
    if session.get("sessionId") != selected.ref.session_id:
        return None
    return session


def build_brief(
    snapshot: Mapping[str, Any],
    doc: HistoryDoc,
    settings: CoachSettings,
) -> Brief:
    key = character_key_from_snapshot(snapshot)
    character = select_character(snapshot, doc)
    sessions = project_sessions(character) if character is not None else ()
    selected = select_session(sessions, snapshot) if character is not None else None
    baseline = select_baseline(sessions, selected)
    captured = snapshot.get("capturedAt")
    captured_at = captured if isinstance(captured, str) and captured else None
    caveats = build_caveats(snapshot, doc, selected, baseline, character, key)
    stage = life_stage(snapshot, settings, key)
    goals = goal_state(snapshot, settings, key)
    changes = _changes(selected, baseline)
    signals = _signals(snapshot, selected, goals, caveats, captured_at)
    return Brief(
        schema_version=BRIEF_SCHEMA_VERSION,
        captured_at=captured_at,
        session=None if selected is None else selected.ref,
        life_stage=stage,
        goals=goals,
        changes=changes,
        signals=signals,
        caveats=caveats,
    )


def build_debrief(
    snapshot: Mapping[str, Any],
    doc: HistoryDoc,
) -> Debrief:
    character = select_character(snapshot, doc)
    if character is None:
        return Debrief(False, None, None, None, None, None, None, None, None, ("No attributed character.",))
    sessions = project_sessions(character)
    selected = newest_logout(sessions)
    if selected is None:
        return Debrief(False, None, None, None, None, None, None, None, None, ("No eligible logout for this character.",))
    next_step = _next_step(snapshot, selected)
    caveats = []
    if selected.flags.cached:
        caveats.append("Logout observations include cached sections.")
    if not selected.flags.coverage_sufficient:
        caveats.append("Session coverage is incomplete.")
    return Debrief(
        available=True,
        session_id=selected.ref.session_id,
        observed_at=selected.ref.observed_at,
        session_seconds=selected.session_seconds,
        net_cash_copper=selected.net_cash_copper,
        xp=selected.xp,
        gold=selected.gold,
        xp_rate=selected.xp_rate,
        next_step=next_step,
        caveats=tuple(caveats),
    )


def encode_brief(body: Mapping[str, Any]) -> str:
    return json.dumps(body, sort_keys=True, ensure_ascii=False, separators=(",", ":")) + "\n"


def trim_brief(brief: Brief, revision: str, limit: int = BRIEF_BYTE_LIMIT) -> Brief:
    current = brief
    while True:
        payload = encode_brief(render_brief_json(current, revision)).encode("utf-8")
        markdown = render_brief_md(current, revision).encode("utf-8")
        if len(payload) < limit and len(markdown) < limit:
            return current
        if current.signals:
            current = replace(current, signals=current.signals[:-1])
            continue
        if current.changes.summary:
            current = replace(current, changes=replace(current.changes, summary=""))
            continue
        if current.goals.items:
            current = replace(current, goals=replace(current.goals, items=current.goals.items[:-1]))
            continue
        return current


def render_brief_json(brief: Brief, revision: str) -> dict[str, Any]:
    body: dict[str, Any] = {
        "schemaVersion": brief.schema_version,
        "revision": revision,
        "lifeStage": {"id": brief.life_stage.id, "source": brief.life_stage.source},
        "goals": {
            "available": brief.goals.available,
            "items": [
                {"label": item.label} | ({"progress": item.progress} if item.progress else {})
                for item in brief.goals.items
            ],
        },
        "changes": {
            "available": brief.changes.available,
            "baselineObservedAt": brief.changes.baseline_observed_at,
            "observationAt": brief.changes.observation_at,
            "summary": brief.changes.summary,
        },
        "signals": [
            {
                "kind": signal.kind,
                "text": signal.text,
                "source": signal.source,
                "observedAt": signal.observed_at,
                **({"confidence": signal.confidence} if signal.confidence else {}),
            }
            for signal in brief.signals
        ],
        "caveats": list(brief.caveats),
    }
    if brief.captured_at is not None:
        body["capturedAt"] = brief.captured_at
    if brief.session is not None:
        body["session"] = {
            "sessionId": brief.session.session_id,
            "generation": brief.session.generation,
            "sequence": brief.session.sequence,
            "observedAt": brief.session.observed_at,
        }
    else:
        body["session"] = None
    return body


def render_brief_md(brief: Brief, revision: str) -> str:
    lines = [
        "# Brief",
        "",
        f"revision: {revision}",
        f"life stage: {brief.life_stage.id} ({brief.life_stage.source})",
    ]
    if brief.captured_at:
        lines.append(f"captured: {brief.captured_at}")
    if brief.session is not None:
        observed = brief.session.observed_at or "unknown"
        lines.append(
            f"session: {brief.session.session_id} gen {brief.session.generation} seq {brief.session.sequence} at {observed}"
        )
    lines.append("")
    lines.append("## Goals")
    if not brief.goals.available:
        lines.append("unavailable")
    elif not brief.goals.items:
        lines.append("none configured")
    else:
        for item in brief.goals.items:
            extra = f" ({item.progress})" if item.progress else ""
            lines.append(f"- {_data(item.label)}{extra}")
    lines.append("")
    lines.append("## Changes")
    if not brief.changes.available:
        lines.append("no comparable closed session")
    else:
        lines.append(f"baseline: {brief.changes.baseline_observed_at or 'unknown'}")
        lines.append(f"observed: {brief.changes.observation_at or 'unknown'}")
        if brief.changes.summary:
            lines.append(_data(brief.changes.summary))
    lines.append("")
    lines.append("## Signals")
    if not brief.signals:
        lines.append("none")
    else:
        for signal in brief.signals:
            age = signal.observed_at or "unknown age"
            conf = f", {signal.confidence}" if signal.confidence else ""
            lines.append(f"- {signal.kind}: {_data(signal.text)} ({signal.source}, {age}{conf})")
    lines.append("")
    lines.append("## Caveats")
    if not brief.caveats:
        lines.append("none")
    else:
        for caveat in brief.caveats:
            lines.append(f"- {_data(caveat)}")
    lines.append("")
    return "\n".join(lines)


def render_debrief_md(debrief: Debrief, revision: str) -> str:
    lines = ["# Debrief", "", f"revision: {revision}"]
    if not debrief.available:
        reason = debrief.caveats[0] if debrief.caveats else "No eligible logout for this character."
        lines.extend(["", f"unavailable: {reason}", ""])
        return "\n".join(lines)
    lines.append(f"session: {debrief.session_id}")
    lines.append(f"observed: {debrief.observed_at or 'unknown'}")
    if debrief.session_seconds is None:
        lines.append("duration: unavailable")
    else:
        lines.append(f"durationSeconds: {debrief.session_seconds}")
    if debrief.net_cash_copper is None:
        lines.append("netCashCopper: unavailable")
    else:
        lines.append(f"netCashCopper: {debrief.net_cash_copper}")
    lines.append(f"xp: {_format_rate_or_xp(debrief.xp)}")
    lines.append(f"goldPerHour: {_format_gold(debrief.gold)}")
    lines.append(f"xpPerHour: {_format_xp_rate(debrief.xp_rate)}")
    if debrief.next_step:
        lines.append(f"next: {_data(debrief.next_step)}")
    if debrief.caveats:
        lines.append("")
        lines.append("## Caveats")
        for caveat in debrief.caveats:
            lines.append(f"- {_data(caveat)}")
    lines.append("")
    return "\n".join(lines)


def validate_brief(body: Mapping[str, Any]) -> list[str]:
    errors: list[str] = []
    if body.get("schemaVersion") != BRIEF_SCHEMA_VERSION:
        errors.append("schemaVersion")
    revision = body.get("revision")
    if not isinstance(revision, str) or not revision or len(revision) > 64:
        errors.append("revision")
    stage = body.get("lifeStage")
    if not isinstance(stage, dict) or stage.get("id") not in ("levelling", "economy", "unknown"):
        errors.append("lifeStage")
    goals = body.get("goals")
    if not isinstance(goals, dict) or type(goals.get("available")) is not bool:
        errors.append("goals")
    elif not isinstance(goals.get("items"), list) or len(goals["items"]) > MAX_GOALS:
        errors.append("goals.items")
    changes = body.get("changes")
    if not isinstance(changes, dict) or type(changes.get("available")) is not bool:
        errors.append("changes")
    signals = body.get("signals")
    if not isinstance(signals, list) or len(signals) > MAX_SIGNALS:
        errors.append("signals")
    else:
        for row in signals:
            if not isinstance(row, dict) or row.get("kind") not in SIGNAL_KINDS:
                errors.append("signals.kind")
                break
    caveats = body.get("caveats")
    if not isinstance(caveats, list) or len(caveats) > MAX_CAVEATS:
        errors.append("caveats")
    return errors


def _from_summary(key: CharacterKey, summary: StoredSummary) -> CoachingSession | None:
    if _is_artefact(summary.session_seconds, summary.net_cash_copper, summary.xp, summary.flags):
        return None
    if summary.origin == "record" and summary.close in ("logout", "complete"):
        authority: Authority = "explicit"
    elif summary.origin == "superseded":
        authority = "superseded"
    else:
        authority = "explicit"
    incomplete = _incomplete(summary.close, summary.flags, authority)
    comparable = (
        not incomplete
        and authority == "explicit"
        and summary.close in ("logout", "complete")
        and summary.flags.valid
        and summary.flags.coverage_sufficient
    )
    return CoachingSession(
        ref=SessionRef(
            key, summary.session_id, summary.record.generation, summary.record.sequence, summary.observed_at
        ),
        close=summary.close,
        authority=authority,
        session_seconds=summary.session_seconds,
        net_cash_copper=summary.net_cash_copper,
        xp=summary.xp,
        gold=summary.gold,
        xp_rate=summary.xp_rate,
        flags=summary.flags,
        incomplete=incomplete,
        comparable=comparable,
    )


def _from_checkpoint(key: CharacterKey, active: ActiveCheckpoint) -> CoachingSession | None:
    if _is_artefact(active.session_seconds, active.net_cash_copper, active.xp, active.flags):
        return None
    incomplete = True
    return CoachingSession(
        ref=SessionRef(key, active.session_id, active.record.generation, active.record.sequence, active.observed_at),
        close=active.close,
        authority="checkpoint",
        session_seconds=active.session_seconds,
        net_cash_copper=active.net_cash_copper,
        xp=active.xp,
        gold=active.gold,
        xp_rate=active.xp_rate,
        flags=active.flags,
        incomplete=incomplete,
        comparable=False,
    )


def _is_artefact(
    session_seconds: int | None,
    net_cash: int | None,
    xp: Any,
    flags: ObservationFlags,
) -> bool:
    if not flags.coverage_sufficient:
        return False
    if session_seconds != 0:
        return False
    xp_progress = isinstance(xp, XpExact) and xp.amount != 0
    cash_progress = net_cash not in (None, 0)
    return not xp_progress and not cash_progress


def _incomplete(close: CloseReason, flags: ObservationFlags, authority: Authority) -> bool:
    if authority != "explicit":
        return True
    if close in ("abandoned", "open"):
        return True
    if not flags.valid or not flags.coverage_sufficient:
        return True
    return False


def build_caveats(
    snapshot: Mapping[str, Any],
    doc: HistoryDoc,
    selected: CoachingSession | None,
    baseline: CoachingSession | None,
    character: CharacterState | None,
    key: CharacterKey | None,
) -> tuple[str, ...]:
    return _caveats(snapshot, doc, selected, baseline, character, key)


def _caveats(
    snapshot: Mapping[str, Any],
    doc: HistoryDoc,
    selected: CoachingSession | None,
    baseline: CoachingSession | None,
    character: CharacterState | None,
    key: CharacterKey | None,
) -> tuple[str, ...]:
    rows: list[str] = []
    if doc.opaque_telemetry is not None:
        rows.append("Telemetry is opaque and is not used for attributed coaching.")
    if doc.telemetry_error is not None:
        rows.append("Telemetry was rejected and is not used for attributed comparisons.")
    if character is None:
        rows.append("No attributed character stream. Legacy points are not a coaching baseline.")
    if selected is None:
        rows.append("No eligible coaching session.")
    elif selected.incomplete:
        rows.append("Selected session is incomplete and is not a comparison baseline.")
    if baseline is None:
        rows.append("No comparable closed session.")
    slice_ = matching_ledger_slice(snapshot, selected, key)
    if selected is not None and slice_ is None:
        view = snapshot.get("ledgerView")
        if isinstance(view, dict) and isinstance(view.get("session"), dict):
            rows.append("Ledger session slice does not match the selected session.")
        else:
            rows.append("Ledger session slice is unavailable.")
    elif isinstance(slice_, dict) and slice_.get("partial") is True:
        rows.append("Ledger session slice is partial.")
    bank = snapshot.get("bank")
    if isinstance(bank, dict) and bank.get("fromCache") is True:
        rows.append("Bank observations are cached.")
    elif not _bank_scanned(bank) and (not isinstance(bank, dict) or not bank.get("items")):
        rows.append("Bank observations are missing.")
    prices = snapshot.get("prices")
    coverage = snapshot.get("priceCoverage")
    if isinstance(prices, dict) and prices.get("fromCache") is True:
        rows.append("Auction prices are cached.")
    if isinstance(coverage, dict):
        if coverage.get("ageState") == "unknown":
            rows.append("Price age is unknown.")
        stale = coverage.get("stale")
        if type(stale) is int and stale > 0:
            rows.append("Some auction prices are stale.")
        unpriced = coverage.get("unpriced")
        if type(unpriced) is int and unpriced > 0:
            rows.append("Some owned items are unpriced.")
    if selected is not None:
        if selected.flags.cached:
            rows.append("Session observations include cached data.")
        session = snapshot.get("session")
        if isinstance(session, dict):
            for field, name in (
                ("moneyAt", "money"),
                ("xpAt", "XP"),
                ("inventoryAt", "inventory"),
                ("pricesAt", "prices"),
            ):
                value = session.get(field)
                captured = snapshot.get("capturedAt")
                if isinstance(value, str) and isinstance(captured, str) and value != captured:
                    rows.append(f"{name} observation time lags the snapshot.")
    return tuple(rows[:MAX_CAVEATS])


def _bank_scanned(bank: Any) -> bool:
    if not isinstance(bank, dict):
        return False
    if bank.get("scanned") is True:
        return True
    cached_at = bank.get("cachedAt")
    return bank.get("fromCache") is True and isinstance(cached_at, str) and cached_at.strip() != ""


def _changes(selected: CoachingSession | None, baseline: CoachingSession | None) -> Changes:
    if selected is None or baseline is None:
        return Changes(False)
    parts: list[str] = []
    if isinstance(selected.xp, XpExact) and isinstance(baseline.xp, XpExact):
        parts.append(f"xp {baseline.xp.amount} -> {selected.xp.amount}")
    if selected.net_cash_copper is not None and baseline.net_cash_copper is not None:
        parts.append(f"session net {selected.net_cash_copper}")
    if selected.session_seconds is not None:
        parts.append(f"duration {selected.session_seconds}s")
    return Changes(
        True,
        baseline.ref.observed_at,
        selected.ref.observed_at,
        "; ".join(parts),
    )


def _signals(
    snapshot: Mapping[str, Any],
    selected: CoachingSession | None,
    goals: Goals,
    caveats: tuple[str, ...],
    captured_at: str | None,
) -> tuple[Signal, ...]:
    picked: list[Signal] = []
    if caveats:
        picked.append(
            Signal("caveat", caveats[0], "brief.caveats", captured_at, "unknown")
        )
    if selected is not None and isinstance(selected.xp, XpExact):
        picked.append(
            Signal(
                "progression",
                f"XP this session {selected.xp.amount}",
                "telemetry.summary",
                selected.ref.observed_at,
                _confidence(selected.flags),
            )
        )
    if goals.available and goals.items:
        item = goals.items[0]
        text = item.label if item.progress is None else f"{item.label} {item.progress}"
        picked.append(Signal("goal", text, "coach-settings", captured_at, "likely"))
    if selected is not None and selected.session_seconds is not None:
        picked.append(
            Signal(
                "session",
                f"duration {selected.session_seconds}s",
                "telemetry.summary",
                selected.ref.observed_at,
                _confidence(selected.flags),
            )
        )
    advice = snapshot.get("advice")
    if isinstance(advice, dict):
        items = advice.get("items")
        if isinstance(items, list):
            for row in items:
                if not isinstance(row, dict):
                    continue
                if row.get("verdict") in ("disenchant", "ah", "vendor"):
                    raw_name = row.get("name")
                    name = raw_name if isinstance(raw_name, str) else "item"
                    picked.append(
                        Signal(
                            "advice",
                            f"{row.get('verdict')} {_data(name)}",
                            "advice.items",
                            captured_at,
                            "likely",
                        )
                    )
                    break
    return tuple(picked[:MAX_SIGNALS])


def _next_step(snapshot: Mapping[str, Any], selected: CoachingSession) -> str | None:
    published = snapshot.get("session")
    if not isinstance(published, dict) or published.get("sessionId") != selected.ref.session_id:
        return None
    advice = snapshot.get("advice")
    if not isinstance(advice, dict):
        return None
    items = advice.get("items")
    if not isinstance(items, list):
        return None
    for row in items:
        if isinstance(row, dict) and row.get("verdict") in ("disenchant", "ah", "vendor"):
            raw_name = row.get("name")
            name = raw_name if isinstance(raw_name, str) else "item"
            return f"{row.get('verdict')} {_data(name)}"
    return None


def _goal_progress(snapshot: Mapping[str, Any], label: str) -> str | None:
    professions = snapshot.get("professions")
    if not isinstance(professions, dict):
        return None
    wanted = label.casefold()
    for group in ("primary", "secondary"):
        rows = professions.get(group)
        if not isinstance(rows, list):
            continue
        for row in rows:
            if not isinstance(row, dict):
                continue
            name = row.get("name")
            if not isinstance(name, str) or name.casefold() != wanted:
                continue
            rank = row.get("rank")
            cap = row.get("maxRank")
            if type(rank) is int and type(cap) is int:
                return f"{rank}/{cap}"
    return None


def _confidence(flags: ObservationFlags) -> Confidence:
    if flags.valid and flags.coverage_sufficient and not flags.cached and not flags.gap:
        return "verified"
    if flags.cached or flags.gap or not flags.coverage_sufficient:
        return "likely" if flags.valid else "unknown"
    return "likely"


def _data(value: str) -> str:
    return " ".join(value.split())


def _format_gold(gold: Any) -> str:
    if isinstance(gold, CopperPerHour):
        return str(gold.copper)
    if isinstance(gold, RateUnavailable):
        return "unavailable"
    projected = project_rate(gold, "copper") if gold is not None else None
    if isinstance(projected, dict) and "copperPerHour" in projected:
        return str(projected["copperPerHour"])
    if isinstance(projected, dict) and "unavailable" in projected:
        return "unavailable"
    return "unavailable"


def _format_xp_rate(rate: Any) -> str:
    if isinstance(rate, XpPerHour):
        return str(rate.amount)
    if isinstance(rate, RateUnavailable):
        return "unavailable"
    projected = project_rate(rate, "xp") if rate is not None else None
    if isinstance(projected, dict) and "perHour" in projected:
        return str(projected["perHour"])
    return "unavailable"


def _format_rate_or_xp(xp: Any) -> str:
    if isinstance(xp, XpExact):
        return str(xp.amount)
    if isinstance(xp, XpIncomplete):
        return "unavailable"
    projected = project_xp(xp) if xp is not None else None
    if isinstance(projected, dict) and "exact" in projected:
        return str(projected["exact"])
    return "unavailable"
