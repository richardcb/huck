from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable, Mapping, Sequence

from companion.coach import project_sessions, select_character
from companion.history import character_key_from_snapshot, project_rate, project_xp
from companion.milestones import (
    MilestoneState,
    StoredMilestone,
    advance_milestones,
    clean_text,
    extract_observations,
)

JOURNAL_MD_BYTE_LIMIT = 32 * 1024


@dataclass(frozen=True)
class JournalCoverage:
    first_observed_at: str | None
    first_observed_level: int | None
    current_level: int | None
    comparable_sessions: int
    milestone_count: int
    history_truncated: bool
    coverage_from_sequence: int | None
    milestones_truncated: bool


@dataclass(frozen=True)
class JournalHighlights:
    longest_session: tuple[str, int] | None = None
    best_xp_per_hour: tuple[str, int] | None = None
    best_gold_per_hour: tuple[str, int] | None = None
    best_session_xp: tuple[str, int] | None = None
    best_session_net_cash: tuple[str, int] | None = None


@dataclass(frozen=True)
class JournalEntry:
    session_id: str
    observed_at: str | None
    session_seconds: int | None
    net_cash_copper: int | None
    xp: Any
    gold: Any
    xp_rate: Any
    close: str
    incomplete: bool
    comparable: bool
    confidence: str
    zones: tuple[str, ...]
    level_range: tuple[int, int] | None
    milestone_ids: tuple[str, ...]


@dataclass(frozen=True)
class CharacterJournal:
    available: bool
    character_key: str | None
    captured_at: str | None
    coverage: JournalCoverage
    highlights: JournalHighlights
    milestones: tuple[StoredMilestone, ...]
    entries: tuple[JournalEntry, ...]
    caveats: tuple[str, ...]


def build_character_journal(snapshot: Mapping[str, Any], doc: Any) -> CharacterJournal:
    captured_at = snapshot.get("capturedAt") if isinstance(snapshot.get("capturedAt"), str) else None
    if doc.opaque_telemetry is not None:
        return _unavailable(
            "Telemetry is opaque and is not used for attributed milestones.",
            captured_at,
        )
    character = select_character(snapshot, doc)
    if character is None:
        return _unavailable("No attributed character. Legacy points are not milestones.", captured_at)
    snaps: list[Mapping[str, Any]] = []
    if character_key_from_snapshot(snapshot) == character.key:
        snaps.append(snapshot)
    observations = extract_observations(character, snaps)
    milestones, state = advance_milestones(character.milestones, character.milestone_state, observations)
    sessions = project_sessions(character)
    entries = _entries(character, sessions, milestones)
    coverage = _coverage(snapshot, character, state, milestones)
    caveats = _caveats(character, state, milestones)
    return CharacterJournal(
        available=True,
        character_key=character.key.storage_id(),
        captured_at=captured_at if captured_at else None,
        coverage=coverage,
        highlights=_highlights(sessions),
        milestones=milestones,
        entries=entries,
        caveats=caveats,
    )


def render_journal_md(journal: CharacterJournal, revision: str) -> str:
    entries = list(reversed(journal.entries))
    milestones = list(reversed(journal.milestones))
    trimmed_entries = False
    trimmed_milestones = False
    while True:
        caveats = list(journal.caveats)
        if trimmed_entries or trimmed_milestones:
            note = "Older journal lines were omitted to fit the size limit."
            if note not in caveats:
                caveats.append(note)
        text = _compose(journal, revision, milestones, entries, tuple(caveats))
        if len(text.encode("utf-8")) < JOURNAL_MD_BYTE_LIMIT:
            return text
        if entries:
            entries.pop()
            trimmed_entries = True
            continue
        dropped = False
        for index in range(len(milestones) - 1, -1, -1):
            if not milestones[index].major:
                del milestones[index]
                trimmed_milestones = True
                dropped = True
                break
        if dropped:
            continue
        if milestones:
            milestones.pop()
            trimmed_milestones = True
            continue
        return text


def coverage_to_json(coverage: JournalCoverage) -> dict[str, Any]:
    return {
        "firstObservedAt": coverage.first_observed_at,
        "firstObservedLevel": coverage.first_observed_level,
        "currentLevel": coverage.current_level,
        "comparableSessions": coverage.comparable_sessions,
        "milestoneCount": coverage.milestone_count,
        "historyTruncated": coverage.history_truncated,
        "coverageFromSequence": coverage.coverage_from_sequence,
        "milestonesTruncated": coverage.milestones_truncated,
    }


def highlights_to_json(highlights: JournalHighlights) -> dict[str, Any]:
    return {
        "longestSession": _pair_json(highlights.longest_session, "sessionSeconds"),
        "bestXpPerHour": _pair_json(highlights.best_xp_per_hour, "amount"),
        "bestGoldPerHour": _pair_json(highlights.best_gold_per_hour, "copper"),
        "bestSessionXp": _pair_json(highlights.best_session_xp, "amount"),
        "bestSessionNetCash": _pair_json(highlights.best_session_net_cash, "netCashCopper"),
    }


def entry_to_json(entry: JournalEntry) -> dict[str, Any]:
    return {
        "sessionId": entry.session_id,
        "observedAt": entry.observed_at,
        "sessionSeconds": entry.session_seconds,
        "netCashCopper": entry.net_cash_copper,
        "xp": project_xp(entry.xp),
        "goldPerHour": project_rate(entry.gold, "copper"),
        "xpPerHour": project_rate(entry.xp_rate, "xp"),
        "close": entry.close,
        "incomplete": entry.incomplete,
        "comparable": entry.comparable,
        "confidence": entry.confidence,
        "zones": list(entry.zones),
        "levelRange": None if entry.level_range is None else [entry.level_range[0], entry.level_range[1]],
        "milestoneIds": list(entry.milestone_ids),
    }


def _unavailable(reason: str, captured_at: str | None) -> CharacterJournal:
    empty = JournalCoverage(None, None, None, 0, 0, False, None, False)
    return CharacterJournal(
        available=False,
        character_key=None,
        captured_at=captured_at,
        coverage=empty,
        highlights=JournalHighlights(),
        milestones=(),
        entries=(),
        caveats=(reason,),
    )


def _coverage(snapshot: Mapping[str, Any], character: Any, state: MilestoneState, milestones: tuple[StoredMilestone, ...]) -> JournalCoverage:
    block = snapshot.get("character")
    current: int | None = None
    if isinstance(block, dict) and type(block.get("level")) is int:
        current = block["level"]
    elif state.max_level is not None:
        current = state.max_level
    return JournalCoverage(
        first_observed_at=state.first_observed_at,
        first_observed_level=state.first_observed_level,
        current_level=current,
        comparable_sessions=state.comparable_session_count,
        milestone_count=len(milestones),
        history_truncated=character.truncated is True,
        coverage_from_sequence=character.coverage_from_sequence if character.truncated else None,
        milestones_truncated=state.truncated,
    )


def _caveats(character: Any, state: MilestoneState, milestones: tuple[StoredMilestone, ...]) -> tuple[str, ...]:
    rows: list[str] = []
    if character.truncated:
        if type(character.coverage_from_sequence) is int:
            rows.append(
                f"Sample history was truncated. Coverage starts at sequence {character.coverage_from_sequence}."
            )
        else:
            rows.append("Sample history was truncated.")
    if state.first_observed_level is not None and state.first_observed_level > 1:
        rows.append(
            f"History starts at level {state.first_observed_level}. Earlier level milestones are not invented."
        )
    if any(item.kind == "net_worth" for item in milestones):
        rows.append("Net worth milestones use Lua-estimated item prices and are labelled likely.")
    if state.truncated:
        rows.append("The milestone list is capped at 200. Later crossings stay in the watermarks.")
    return tuple(rows)


def _highlights(sessions: Sequence[Any]) -> JournalHighlights:
    longest: tuple[str, int] | None = None
    xp_rate: tuple[str, int] | None = None
    gold: tuple[str, int] | None = None
    xp: tuple[str, int] | None = None
    cash: tuple[str, int] | None = None
    for session in sessions:
        if not session.comparable:
            continue
        sid = session.ref.session_id
        if type(session.session_seconds) is int and (longest is None or session.session_seconds > longest[1]):
            longest = (sid, session.session_seconds)
        rate_amount = getattr(session.xp_rate, "amount", None)
        if type(rate_amount) is int and (xp_rate is None or rate_amount > xp_rate[1]):
            xp_rate = (sid, rate_amount)
        gold_copper = getattr(session.gold, "copper", None)
        if type(gold_copper) is int and (gold is None or gold_copper > gold[1]):
            gold = (sid, gold_copper)
        xp_amount = getattr(session.xp, "amount", None)
        if type(xp_amount) is int and (xp is None or xp_amount > xp[1]):
            xp = (sid, xp_amount)
        net = session.net_cash_copper
        if type(net) is int and net > 0 and session.flags.cash_baseline_valid and (cash is None or net > cash[1]):
            cash = (sid, net)
    return JournalHighlights(longest, xp_rate, gold, xp, cash)


def _entries(character: Any, sessions: Sequence[Any], milestones: tuple[StoredMilestone, ...]) -> tuple[JournalEntry, ...]:
    zones: dict[str, list[str]] = {}
    levels: dict[str, list[int]] = {}
    ordered = sorted(character.samples, key=_sample_order)
    for sample in ordered:
        sid = sample.session_id if isinstance(sample.session_id, str) else ""
        if sid == "":
            continue
        if isinstance(sample.zone, str):
            cleaned = clean_text(sample.zone)
            bucket = zones.setdefault(sid, [])
            if cleaned and cleaned not in bucket and len(bucket) < 12:
                bucket.append(cleaned)
        if sample.flags.valid is not False and type(sample.level) is int:
            levels.setdefault(sid, []).append(sample.level)
    linked: dict[str, list[str]] = {}
    for milestone in milestones:
        if isinstance(milestone.session_id, str) and milestone.session_id:
            linked.setdefault(milestone.session_id, []).append(milestone.id)
    entries: list[JournalEntry] = []
    for session in sessions:
        sid = session.ref.session_id
        span = levels.get(sid)
        level_range = None if not span else (min(span), max(span))
        entries.append(
            JournalEntry(
                session_id=sid,
                observed_at=session.ref.observed_at,
                session_seconds=session.session_seconds,
                net_cash_copper=session.net_cash_copper,
                xp=session.xp,
                gold=session.gold,
                xp_rate=session.xp_rate,
                close=session.close,
                incomplete=session.incomplete,
                comparable=session.comparable,
                confidence=_session_confidence(session.flags),
                zones=tuple(zones.get(sid, ())),
                level_range=level_range,
                milestone_ids=tuple(linked.get(sid, ())),
            )
        )
    return tuple(entries)


def _compose(
    journal: CharacterJournal,
    revision: str,
    milestones: Sequence[StoredMilestone],
    entries: Sequence[JournalEntry],
    caveats: tuple[str, ...],
) -> str:
    lines = [
        "# Journal",
        "",
        f"revision: {revision}",
        "",
        "Automated from history.json. Separate from coach memory journal.json.",
        "",
    ]
    if not journal.available:
        reason = caveats[0] if caveats else "No attributed character."
        lines.append(f"unavailable: {clean_text(reason, limit=240)}")
        lines.extend(["", "## Caveats"])
        _append_caveats(lines, caveats)
        lines.append("")
        return "\n".join(lines)
    coverage = journal.coverage
    lines.extend(
        [
            "## Overview",
            "",
            f"first observed: {coverage.first_observed_at or 'unknown'}",
            f"starting level: {_num(coverage.first_observed_level)}",
            f"current level: {_num(coverage.current_level)}",
            f"comparable sessions: {coverage.comparable_sessions}",
            f"milestones: {coverage.milestone_count}",
            "",
            "## Highlights",
            "",
            f"longest session: {_highlight_num(journal.highlights.longest_session)}",
            f"best xp per hour: {_highlight_num(journal.highlights.best_xp_per_hour)}",
            f"best gold per hour: {_highlight_num(journal.highlights.best_gold_per_hour)}",
            f"best session xp: {_highlight_num(journal.highlights.best_session_xp)}",
            f"best session net cash: {_highlight_num(journal.highlights.best_session_net_cash)}",
            "",
            "## Milestones",
            "",
        ]
    )
    if not milestones:
        lines.append("none")
    else:
        for milestone in milestones:
            stamp = milestone.observed_at or "unknown time"
            weight = "major, " if milestone.major else ""
            lines.append(f"- {stamp}: {milestone.label} ({weight}{milestone.confidence})")
    lines.extend(["", "## Sessions", ""])
    if not entries:
        lines.append("none")
    else:
        for entry in entries:
            lines.append(_session_line(entry))
    lines.extend(["", "## Caveats"])
    _append_caveats(lines, caveats)
    lines.append("")
    return "\n".join(lines)


def _append_caveats(lines: list[str], caveats: Sequence[str]) -> None:
    if not caveats:
        lines.append("none")
        return
    for caveat in caveats:
        lines.append(f"- {clean_text(caveat, limit=240)}")


def _session_line(entry: JournalEntry) -> str:
    bits = [
        clean_text(entry.session_id, limit=80) or "session",
        entry.close,
        entry.confidence,
    ]
    if entry.observed_at:
        bits.append(entry.observed_at)
    if entry.session_seconds is None:
        bits.append("duration unavailable")
    else:
        bits.append(f"duration {entry.session_seconds}s")
    if entry.net_cash_copper is None:
        bits.append("net cash unavailable")
    else:
        bits.append(f"net cash {entry.net_cash_copper}")
    bits.append(f"xp {_xp_text(entry.xp, project_xp)}")
    bits.append(f"gold per hour {_rate_text(entry.gold, project_rate, 'copper')}")
    bits.append(f"xp per hour {_rate_text(entry.xp_rate, project_rate, 'xp')}")
    if entry.level_range is not None:
        bits.append(f"levels {entry.level_range[0]}-{entry.level_range[1]}")
    if entry.zones:
        bits.append("zones " + ", ".join(entry.zones))
    if entry.milestone_ids:
        bits.append("milestones " + ", ".join(entry.milestone_ids))
    return "- " + "; ".join(bits)


def _xp_text(xp: Any, project: Callable[[Any], Any]) -> str:
    amount = getattr(xp, "amount", None)
    if type(amount) is int:
        return str(amount)
    projected = project(xp) if xp is not None else None
    if isinstance(projected, dict) and type(projected.get("exact")) is int:
        return str(projected["exact"])
    return "unavailable"


def _rate_text(rate: Any, project: Callable[..., Any], unit: str) -> str:
    amount = getattr(rate, "copper" if unit == "copper" else "amount", None)
    if type(amount) is int:
        return str(amount)
    projected = project(rate, unit) if rate is not None else None
    if not isinstance(projected, dict):
        return "unavailable"
    if unit == "copper" and type(projected.get("copperPerHour")) is int:
        return str(projected["copperPerHour"])
    if unit == "xp" and type(projected.get("perHour")) is int:
        return str(projected["perHour"])
    return "unavailable"


def _session_confidence(flags: Any) -> str:
    if flags.valid and flags.coverage_sufficient and not flags.cached and not flags.gap:
        return "verified"
    if flags.cached or flags.gap or not flags.coverage_sufficient:
        return "likely" if flags.valid else "unknown"
    return "likely"


def _sample_order(sample: Any) -> tuple[bool, str, int, int]:
    stamp = sample.observed_at if isinstance(sample.observed_at, str) else None
    return (stamp is None, stamp or "", sample.record.generation, sample.record.sequence)


def _pair_json(pair: tuple[str, int] | None, field_name: str) -> dict[str, Any] | None:
    if pair is None:
        return None
    return {"sessionId": pair[0], field_name: pair[1]}


def _highlight_num(pair: tuple[str, int] | None) -> str:
    if pair is None:
        return "unavailable"
    return str(pair[1])


def _num(value: int | None) -> str:
    if value is None:
        return "unknown"
    return str(value)
