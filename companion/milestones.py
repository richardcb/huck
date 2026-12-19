from __future__ import annotations

import re
from dataclasses import dataclass, field, replace
from typing import Any, Callable, Mapping, Sequence

MILESTONE_SCHEMA_VERSION = 1
_SECRET_RE = re.compile(r"(?:github_pat_|ghp_|gho_|ghu_|ghs_|ghr_)[A-Za-z0-9_]+")
MAX_MILESTONES_PER_CHARACTER = 200
MILESTONE_KINDS = ("level", "gold", "net_worth", "session", "profession", "reputation", "quests", "instance")
GOLD_THRESHOLDS_COPPER = (10_000, 100_000, 500_000, 1_000_000, 5_000_000, 10_000_000)
NET_WORTH_THRESHOLDS_COPPER = (100_000, 500_000, 1_000_000, 5_000_000, 10_000_000, 50_000_000)
SESSION_COUNT_THRESHOLDS = (1, 5, 10, 25, 50, 100)
PROFESSION_TIER_THRESHOLDS = (75, 150, 225, 300)
REPUTATION_REACTIONS = {5: "Friendly", 6: "Honored", 7: "Revered", 8: "Exalted"}
COMPLETED_QUEST_THRESHOLDS = (25, 50, 100, 250, 500, 1000)
LEVEL_MAJOR = frozenset({10, 20, 30, 40, 50, 60})
SESSION_MAJOR = frozenset({1, 10, 50, 100})
SEEN_SESSION_CAP = 100
PROFESSION_CAP = 16
REPUTATION_CAP = 400
INSTANCE_CAP = 100
_ID_RE = re.compile(r"^[a-z0-9][a-z0-9_-]{0,79}$")
_SLUG_RE = re.compile(r"^[a-z0-9]+(?:-[a-z0-9]+)*$")
_CONFIDENCE = frozenset({"verified", "likely", "unknown"})
_SOURCES = frozenset({"samples", "summaries", "snapshot"})
_TEXT_LIMIT = 160
_AUTHORITY_RANK = {"explicit": 0, "checkpoint": 1, "superseded": 2}


@dataclass(frozen=True)
class StoredMilestone:
    id: str
    kind: str
    label: str
    observed_at: str | None
    confidence: str
    source: str
    value: int | str
    previous_value: int | None
    session_id: str | None
    generation: int | None
    sequence: int | None
    major: bool


@dataclass(frozen=True)
class MilestoneState:
    first_observed_at: str | None = None
    first_observed_level: int | None = None
    max_level: int | None = None
    max_gold_copper: int | None = None
    max_net_worth_copper: int | None = None
    comparable_session_count: int = 0
    seen_comparable_session_ids: tuple[str, ...] = ()
    professions: dict[str, int] = field(default_factory=dict)
    reputations: dict[str, int] = field(default_factory=dict)
    max_completed_quests: int | None = None
    visited_instances: tuple[str, ...] = ()
    truncated: bool = False


@dataclass(frozen=True)
class Observation:
    kind: str
    observed_at: str | None
    source: str
    value: int
    cached: bool = False
    gap: bool = False
    valid: bool = True
    session_id: str | None = None
    generation: int | None = None
    sequence: int | None = None
    name: str | None = None
    key: str | None = None
    extra: str | None = None
    skills_cached: bool = False
    from_cache: bool = False


def clean_text(value: str, limit: int = _TEXT_LIMIT) -> str:
    stripped = _SECRET_RE.sub(" ", value)
    chars: list[str] = []
    for ch in stripped:
        code = ord(ch)
        if code <= 0x1F or code == 0x7F or 0xD800 <= code <= 0xDFFF:
            chars.append(" ")
            continue
        chars.append(ch)
    text = " ".join("".join(chars).split())
    if len(text) > limit:
        text = text[:limit].rstrip()
    return text


def slugify(value: str, limit: int = 48) -> str | None:
    text = clean_text(value, limit=limit * 4).lower()
    out: list[str] = []
    dash = False
    for ch in text:
        if "a" <= ch <= "z" or "0" <= ch <= "9":
            out.append(ch)
            dash = False
        elif out and not dash:
            out.append("-")
            dash = True
    slug = "".join(out).strip("-")[:limit].strip("-")
    if not slug or _SLUG_RE.fullmatch(slug) is None:
        return None
    return slug


def milestone_to_json(milestone: StoredMilestone) -> dict[str, Any]:
    return {
        "id": milestone.id,
        "kind": milestone.kind,
        "label": milestone.label,
        "observedAt": milestone.observed_at,
        "confidence": milestone.confidence,
        "source": milestone.source,
        "value": milestone.value,
        "previousValue": milestone.previous_value,
        "sessionId": milestone.session_id,
        "generation": milestone.generation,
        "sequence": milestone.sequence,
        "major": milestone.major,
    }


def milestone_state_to_json(state: MilestoneState) -> dict[str, Any]:
    return {
        "firstObservedAt": state.first_observed_at,
        "firstObservedLevel": state.first_observed_level,
        "maxLevel": state.max_level,
        "maxGoldCopper": state.max_gold_copper,
        "maxNetWorthCopper": state.max_net_worth_copper,
        "comparableSessionCount": state.comparable_session_count,
        "seenComparableSessionIds": list(state.seen_comparable_session_ids),
        "professions": {key: state.professions[key] for key in sorted(state.professions)},
        "reputations": {key: state.reputations[key] for key in sorted(state.reputations)},
        "maxCompletedQuests": state.max_completed_quests,
        "visitedInstances": list(state.visited_instances),
        "truncated": state.truncated,
    }


def parse_milestones(raw: Any) -> tuple[StoredMilestone, ...]:
    if not isinstance(raw, list):
        return ()
    rows: list[StoredMilestone] = []
    seen: set[str] = set()
    for item in raw:
        milestone = _milestone_from_json(item)
        if milestone is None or milestone.id in seen:
            continue
        seen.add(milestone.id)
        rows.append(milestone)
        if len(rows) >= MAX_MILESTONES_PER_CHARACTER:
            break
    return tuple(rows)


def parse_milestone_state(raw: Any) -> MilestoneState:
    if not isinstance(raw, dict):
        return MilestoneState()
    professions = _int_map(raw.get("professions"), PROFESSION_CAP)
    reputations = _int_map(raw.get("reputations"), REPUTATION_CAP)
    return MilestoneState(
        first_observed_at=_optional_str(raw.get("firstObservedAt")),
        first_observed_level=_optional_int(raw.get("firstObservedLevel")),
        max_level=_optional_int(raw.get("maxLevel")),
        max_gold_copper=_optional_int(raw.get("maxGoldCopper")),
        max_net_worth_copper=_optional_int(raw.get("maxNetWorthCopper")),
        comparable_session_count=_optional_int(raw.get("comparableSessionCount")) or 0,
        seen_comparable_session_ids=_str_tuple(raw.get("seenComparableSessionIds"), SEEN_SESSION_CAP),
        professions=professions,
        reputations=reputations,
        max_completed_quests=_optional_int(raw.get("maxCompletedQuests")),
        visited_instances=_str_tuple(raw.get("visitedInstances"), INSTANCE_CAP),
        truncated=raw.get("truncated") is True,
    )


def extract_observations(character: Any, snapshots: Sequence[Mapping[str, Any]]) -> tuple[Observation, ...]:
    rows: list[Observation] = []
    for sample in character.samples:
        if sample.flags.valid is False:
            continue
        common = {
            "observed_at": sample.observed_at if isinstance(sample.observed_at, str) else None,
            "source": "samples",
            "cached": sample.flags.cached is True,
            "gap": sample.flags.gap is True,
            "valid": True,
            "session_id": sample.session_id if isinstance(sample.session_id, str) else None,
            "generation": sample.record.generation,
            "sequence": sample.record.sequence,
        }
        if type(sample.level) is int:
            rows.append(Observation(kind="level", value=sample.level, **common))
        if type(sample.money_copper) is int:
            rows.append(Observation(kind="gold", value=sample.money_copper, **common))
        if type(sample.net_worth_copper) is int and sample.cash_incomplete is not True:
            rows.append(Observation(kind="net_worth", value=sample.net_worth_copper, **common))
    rows.extend(_session_observations(character))
    matching = list(snapshots)
    matching.sort(key=_snapshot_order)
    for snap in matching:
        rows.extend(_snapshot_observations(snap))
    rows.sort(key=_observation_order)
    return tuple(rows)


def advance_milestones(
    milestones: tuple[StoredMilestone, ...],
    state: MilestoneState,
    observations: Sequence[Observation],
) -> tuple[tuple[StoredMilestone, ...], MilestoneState]:
    found = {item.id for item in milestones}
    current = tuple(milestones)
    truncated = state.truncated
    if state.first_observed_at is None:
        for obs in observations:
            if isinstance(obs.observed_at, str) and obs.observed_at:
                state = replace(state, first_observed_at=obs.observed_at)
                break

    def add(milestone: StoredMilestone) -> None:
        nonlocal current, truncated
        if milestone.id in found or _ID_RE.fullmatch(milestone.id) is None or milestone.label == "":
            return
        if len(current) >= MAX_MILESTONES_PER_CHARACTER:
            truncated = True
            return
        found.add(milestone.id)
        current = current + (milestone,)

    level_cursor: dict[str, Any] = {"prev": None, "obs": None}
    gold_cursor: dict[str, Any] = {"prev": None, "obs": None}
    net_cursor: dict[str, Any] = {"prev": None, "obs": None}
    quest_cursor: dict[str, Any] = {"prev": None}
    for obs in observations:
        if obs.kind == "level":
            state = _advance_levels(state, (obs,), add, level_cursor)
        elif obs.kind == "gold":
            state = _advance_copper(
                state,
                (obs,),
                add,
                kind="gold",
                thresholds=GOLD_THRESHOLDS_COPPER,
                watermark="max_gold_copper",
                ident=lambda threshold: f"gold-{threshold // 10_000}g",
                label=lambda threshold: f"Liquid gold reached {threshold // 10_000}g",
                major=lambda threshold: threshold >= 1_000_000,
                confidence=_pair_confidence,
                cursor=gold_cursor,
            )
        elif obs.kind == "net_worth":
            state = _advance_copper(
                state,
                (obs,),
                add,
                kind="net_worth",
                thresholds=NET_WORTH_THRESHOLDS_COPPER,
                watermark="max_net_worth_copper",
                ident=lambda threshold: f"net-worth-{threshold // 10_000}g",
                label=lambda threshold: f"Net worth reached {threshold // 10_000}g",
                major=lambda threshold: threshold >= 1_000_000,
                confidence=lambda _prev, _curr: "likely",
                cursor=net_cursor,
            )
        elif obs.kind == "session":
            state = _advance_sessions(state, (obs,), add)
        elif obs.kind == "profession":
            state = _advance_professions(state, (obs,), add)
        elif obs.kind == "reputation":
            state = _advance_reputations(state, (obs,), add)
        elif obs.kind == "quests":
            state = _advance_quests(state, (obs,), add, quest_cursor)
        elif obs.kind == "instance":
            state = _advance_instances(state, (obs,), add)
    if truncated and not state.truncated:
        state = replace(state, truncated=True)
    return current, state


def _advance_levels(
    state: MilestoneState,
    observations: Sequence[Observation],
    add: Callable[[StoredMilestone], None],
    cursor: dict[str, Any] | None = None,
) -> MilestoneState:
    if cursor is None:
        cursor = {"prev": None, "obs": None}
    prev_level: int | None = cursor["prev"]
    prev_obs: Observation | None = cursor["obs"]
    for obs in observations:
        curr = obs.value
        if state.first_observed_level is None:
            state = replace(state, first_observed_level=curr, max_level=curr)
            if state.first_observed_at is None and obs.observed_at:
                state = replace(state, first_observed_at=obs.observed_at)
            prev_level = curr
            prev_obs = obs
            continue
        if prev_level is None:
            if state.max_level is not None and curr <= state.max_level:
                prev_level = curr
                prev_obs = obs
                continue
            prev_level = state.max_level
            prev_obs = None
        if prev_level is not None and curr > prev_level and curr >= 2:
            add(
                _milestone(
                    f"level-{curr}",
                    "level",
                    f"Level {curr}",
                    obs,
                    value=curr,
                    previous=prev_level,
                    confidence=_level_confidence(prev_obs, obs, prev_level, curr),
                    major=curr in LEVEL_MAJOR,
                )
            )
        if state.max_level is None or curr > state.max_level:
            state = replace(state, max_level=curr)
        prev_level = curr
        prev_obs = obs
    cursor["prev"] = prev_level
    cursor["obs"] = prev_obs
    return state


def _set_watermark(state: MilestoneState, watermark: str, value: int) -> MilestoneState:
    if watermark == "max_gold_copper":
        return replace(state, max_gold_copper=value)
    if watermark == "max_net_worth_copper":
        return replace(state, max_net_worth_copper=value)
    raise ValueError(f"unknown milestone watermark: {watermark}")


def _advance_copper(
    state: MilestoneState,
    observations: Sequence[Observation],
    add: Callable[[StoredMilestone], None],
    *,
    kind: str,
    thresholds: tuple[int, ...],
    watermark: str,
    ident: Callable[[int], str],
    label: Callable[[int], str],
    major: Callable[[int], bool],
    confidence: Callable[[Observation | None, Observation], str],
    cursor: dict[str, Any] | None = None,
) -> MilestoneState:
    if cursor is None:
        cursor = {"prev": None, "obs": None}
    prev_value: int | None = cursor["prev"]
    prev_obs: Observation | None = cursor["obs"]
    for obs in observations:
        value = obs.value
        ceiling = getattr(state, watermark)
        if ceiling is None:
            state = _set_watermark(state, watermark, value)
            prev_value = value
            prev_obs = obs
            continue
        if prev_value is None:
            if value <= ceiling:
                prev_value = value
                prev_obs = obs
                continue
            prev_value = ceiling
            prev_obs = None
        if value > ceiling and prev_value is not None:
            for threshold in thresholds:
                if ceiling < threshold <= value:
                    add(
                        _milestone(
                            ident(threshold),
                            kind,
                            label(threshold),
                            obs,
                            value=threshold,
                            previous=prev_value,
                            confidence=confidence(prev_obs, obs),
                            major=major(threshold),
                        )
                    )
            state = _set_watermark(state, watermark, value)
        prev_value = value
        prev_obs = obs
    cursor["prev"] = prev_value
    cursor["obs"] = prev_obs
    return state


def _advance_sessions(
    state: MilestoneState,
    observations: Sequence[Observation],
    add: Callable[[StoredMilestone], None],
) -> MilestoneState:
    seen = list(state.seen_comparable_session_ids)
    known = set(seen)
    count = state.comparable_session_count
    for obs in observations:
        sid = obs.session_id
        if not isinstance(sid, str) or sid == "" or sid in known:
            continue
        known.add(sid)
        seen.append(sid)
        count += 1
        if count in SESSION_COUNT_THRESHOLDS:
            add(
                _milestone(
                    f"session-{count}",
                    "session",
                    f"{count} comparable sessions",
                    obs,
                    value=count,
                    previous=count - 1,
                    confidence="likely" if obs.cached else "verified",
                    major=count in SESSION_MAJOR,
                )
            )
    if len(seen) > SEEN_SESSION_CAP:
        seen = seen[-SEEN_SESSION_CAP:]
    state = replace(state, comparable_session_count=count, seen_comparable_session_ids=tuple(seen))
    return state


def _advance_professions(
    state: MilestoneState,
    observations: Sequence[Observation],
    add: Callable[[StoredMilestone], None],
) -> MilestoneState:
    current = dict(state.professions)
    for obs in observations:
        key = obs.key
        rank = obs.value
        if not isinstance(key, str) or key == "":
            continue
        prev = current.get(key)
        if prev is None:
            if len(current) < PROFESSION_CAP:
                current[key] = rank
            continue
        if rank <= prev:
            continue
        name = obs.name or f"skill {key}"
        for tier in PROFESSION_TIER_THRESHOLDS:
            if prev < tier <= rank:
                add(
                    _milestone(
                        f"profession-{key}-{tier}",
                        "profession",
                        f"{name} reached {tier}",
                        obs,
                        value=tier,
                        previous=prev,
                        confidence="likely" if obs.skills_cached else "verified",
                        major=tier == 300,
                    )
                )
        current[key] = rank
    state = replace(state, professions=current)
    return state


def _advance_reputations(
    state: MilestoneState,
    observations: Sequence[Observation],
    add: Callable[[StoredMilestone], None],
) -> MilestoneState:
    current = dict(state.reputations)
    for obs in observations:
        key = obs.key
        reaction = obs.value
        if not isinstance(key, str) or key == "":
            continue
        prev = current.get(key)
        if prev is None:
            if len(current) < REPUTATION_CAP:
                current[key] = reaction
            continue
        if reaction <= prev:
            continue
        name = obs.name or f"faction {key}"
        for standing, label in REPUTATION_REACTIONS.items():
            if prev < standing <= reaction:
                add(
                    _milestone(
                        f"reputation-{key}-{label.lower()}",
                        "reputation",
                        f"{label} with {name}",
                        obs,
                        value=standing,
                        previous=prev,
                        confidence="verified",
                        major=standing >= 6,
                    )
                )
        current[key] = reaction
    state = replace(state, reputations=current)
    return state


def _advance_quests(
    state: MilestoneState,
    observations: Sequence[Observation],
    add: Callable[[StoredMilestone], None],
    cursor: dict[str, Any] | None = None,
) -> MilestoneState:
    if cursor is None:
        cursor = {"prev": None}
    prev_value: int | None = cursor["prev"]
    for obs in observations:
        value = obs.value
        ceiling = state.max_completed_quests
        if ceiling is None:
            state = replace(state, max_completed_quests=value)
            prev_value = value
            continue
        if prev_value is None:
            if value <= ceiling:
                prev_value = value
                continue
            prev_value = ceiling
        if value > ceiling and prev_value is not None:
            for threshold in COMPLETED_QUEST_THRESHOLDS:
                if ceiling < threshold <= value:
                    add(
                        _milestone(
                            f"quests-{threshold}",
                            "quests",
                            f"{threshold} completed quests",
                            obs,
                            value=threshold,
                            previous=prev_value,
                            confidence="likely" if obs.from_cache else "verified",
                            major=threshold >= 100,
                        )
                    )
            state = replace(state, max_completed_quests=value)
        prev_value = value
    cursor["prev"] = prev_value
    return state


def _advance_instances(
    state: MilestoneState,
    observations: Sequence[Observation],
    add: Callable[[StoredMilestone], None],
) -> MilestoneState:
    visited = list(state.visited_instances)
    known = set(visited)
    for obs in observations:
        slug = obs.key
        if not isinstance(slug, str) or slug == "" or slug in known:
            continue
        if len(visited) >= INSTANCE_CAP:
            continue
        zone = obs.name or slug
        instance_type = obs.extra if obs.extra in ("party", "raid") else None
        if instance_type is None:
            continue
        visited.append(slug)
        known.add(slug)
        add(
            _milestone(
                f"instance-{slug}",
                "instance",
                f"Entered {zone} ({instance_type})",
                obs,
                value=slug,
                previous=None,
                confidence="verified",
                major=True,
            )
        )
    state = replace(state, visited_instances=tuple(visited))
    return state


def _milestone(
    ident: str,
    kind: str,
    label: str,
    obs: Observation,
    *,
    value: int | str,
    previous: int | None,
    confidence: str,
    major: bool,
) -> StoredMilestone:
    return StoredMilestone(
        id=ident,
        kind=kind,
        label=clean_text(label, limit=200),
        observed_at=obs.observed_at,
        confidence=confidence,
        source=obs.source if obs.source in _SOURCES else "snapshot",
        value=value,
        previous_value=previous,
        session_id=obs.session_id,
        generation=obs.generation,
        sequence=obs.sequence,
        major=major,
    )


def _level_confidence(prev_obs: Observation | None, curr: Observation, prev_level: int, curr_level: int) -> str:
    if curr_level != prev_level + 1 or prev_obs is None:
        return "likely"
    if prev_obs.cached or curr.cached or curr.gap:
        return "likely"
    return "verified"


def _pair_confidence(prev_obs: Observation | None, curr: Observation) -> str:
    if prev_obs is None:
        return "likely"
    if prev_obs.cached or curr.cached or prev_obs.gap or curr.gap:
        return "likely"
    if not prev_obs.valid or not curr.valid:
        return "likely"
    return "verified"


def _session_observations(character: Any) -> list[Observation]:
    ranked: dict[str, tuple[int, tuple[int, int], Observation, bool]] = {}
    for summary in character.summaries:
        if summary.quarantined:
            continue
        row = _summary_session_row(summary)
        if row is not None:
            _consider_session(ranked, row)
    if character.active is not None:
        row = _checkpoint_session_row(character.active)
        if row is not None:
            _consider_session(ranked, row)
    ordered = sorted(
        ranked.values(),
        key=lambda item: (
            item[2].observed_at is None,
            item[2].observed_at or "",
            item[1][0],
            item[1][1],
        ),
    )
    return [item[2] for item in ordered if item[3]]


def _consider_session(
    ranked: dict[str, tuple[int, tuple[int, int], Observation, bool]],
    row: tuple[Observation, int, bool],
) -> None:
    obs, rank, comparable = row
    sid = obs.session_id
    if sid is None:
        return
    stamp = (
        obs.generation if type(obs.generation) is int else -1,
        obs.sequence if type(obs.sequence) is int else -1,
    )
    current = ranked.get(sid)
    if current is None or rank < current[0] or (rank == current[0] and stamp > current[1]):
        ranked[sid] = (rank, stamp, obs, comparable)


def _summary_session_row(summary: Any) -> tuple[Observation, int, bool] | None:
    if _summary_artefact(summary):
        return None
    obs = _close_observation(summary)
    if obs is None:
        return None
    authority = _summary_authority(summary)
    flags = summary.flags
    comparable = (
        authority == "explicit"
        and summary.close in ("logout", "complete")
        and flags.valid is True
        and flags.coverage_sufficient is True
    )
    return obs, _AUTHORITY_RANK[authority], comparable


def _checkpoint_session_row(active: Any) -> tuple[Observation, int, bool] | None:
    if _summary_artefact(active):
        return None
    obs = _close_observation(active)
    if obs is None:
        return None
    return obs, _AUTHORITY_RANK["checkpoint"], False


def _close_observation(row: Any) -> Observation | None:
    sid = row.session_id if isinstance(row.session_id, str) else None
    if not sid:
        return None
    flags = row.flags
    return Observation(
        kind="session",
        observed_at=row.observed_at if isinstance(row.observed_at, str) else None,
        source="summaries",
        value=0,
        cached=flags.cached is True,
        gap=flags.gap is True,
        valid=flags.valid is not False,
        session_id=sid,
        generation=row.record.generation,
        sequence=row.record.sequence,
    )


def _summary_authority(summary: Any) -> str:
    if summary.origin == "record" and summary.close in ("logout", "complete"):
        return "explicit"
    if summary.origin == "superseded":
        return "superseded"
    return "explicit"


def _summary_artefact(summary: Any) -> bool:
    flags = summary.flags
    if not flags.coverage_sufficient:
        return False
    if summary.session_seconds != 0:
        return False
    xp = summary.xp
    xp_progress = type(getattr(xp, "amount", None)) is int and xp.amount != 0
    cash_progress = summary.net_cash_copper not in (None, 0)
    return not xp_progress and not cash_progress


def _snapshot_observations(snapshot: Mapping[str, Any]) -> list[Observation]:
    observed = snapshot.get("capturedAt") if isinstance(snapshot.get("capturedAt"), str) else None
    skills_cached = _section_cached(snapshot, "skills")
    link = _snapshot_link(snapshot)
    rows: list[Observation] = []
    wealth = snapshot.get("wealth")
    if isinstance(wealth, dict) and wealth.get("incomplete") is not True and type(wealth.get("total")) is int:
        rows.append(
            _with_link(
                Observation(
                    kind="net_worth",
                    observed_at=observed,
                    source="snapshot",
                    value=wealth["total"],
                    name=None,
                ),
                link,
            )
        )
    professions = snapshot.get("professions")
    if isinstance(professions, dict):
        for group in ("primary", "secondary"):
            table = professions.get(group)
            if not isinstance(table, list):
                continue
            for row in table:
                obs = _profession_observation(row, observed, skills_cached)
                if obs is not None:
                    rows.append(_with_link(obs, link))
    progress = snapshot.get("characterProgress")
    if isinstance(progress, dict):
        for obs in _reputation_observations(progress.get("reputations"), observed):
            rows.append(_with_link(obs, link))
        quests = _quest_observation(progress.get("quests"), snapshot.get("completedQuests"), observed)
        if quests is not None:
            rows.append(_with_link(quests, link))
    location = snapshot.get("location")
    instance = _instance_observation(location, observed)
    if instance is not None:
        rows.append(_with_link(instance, link))
    return rows


def _snapshot_link(snapshot: Mapping[str, Any]) -> dict[str, Any]:
    session = snapshot.get("session")
    if not isinstance(session, dict):
        return {}
    link: dict[str, Any] = {}
    sid = session.get("sessionId")
    if isinstance(sid, str) and sid:
        link["session_id"] = sid
    generation = session.get("generation")
    if type(generation) is int:
        link["generation"] = generation
    sequence = session.get("sequence")
    if type(sequence) is int:
        link["sequence"] = sequence
    return link


def _with_link(obs: Observation, link: Mapping[str, Any]) -> Observation:
    if not link:
        return obs
    return replace(obs, **link)


def _profession_observation(row: Any, observed: str | None, skills_cached: bool) -> Observation | None:
    if not isinstance(row, dict) or row.get("incomplete") is True:
        return None
    rank = row.get("rank")
    if type(rank) is not int:
        return None
    key = _profession_key(row)
    if key is None:
        return None
    name = clean_text(row["name"]) if isinstance(row.get("name"), str) else ""
    return Observation(
        kind="profession",
        observed_at=observed,
        source="snapshot",
        value=rank,
        key=key,
        name=name or None,
        skills_cached=skills_cached,
    )


def _profession_key(row: Mapping[str, Any]) -> str | None:
    skill_id = row.get("skillId")
    if type(skill_id) is int and skill_id >= 0:
        return str(skill_id)
    name = row.get("name")
    if isinstance(name, str):
        return slugify(name)
    return None


def _reputation_observations(raw: Any, observed: str | None) -> list[Observation]:
    if not isinstance(raw, dict):
        return []
    factions = raw.get("factions")
    if not isinstance(factions, list):
        return []
    rows: list[Observation] = []
    for row in factions:
        if not isinstance(row, dict) or row.get("kind") != "faction":
            continue
        faction_id = row.get("factionId")
        reaction = row.get("reaction")
        name = row.get("name")
        if type(faction_id) is not int or faction_id < 0:
            continue
        if type(reaction) is not int or reaction < 1 or reaction > 8:
            continue
        if not isinstance(name, str) or clean_text(name) == "":
            continue
        rows.append(
            Observation(
                kind="reputation",
                observed_at=observed,
                source="snapshot",
                value=reaction,
                key=str(faction_id),
                name=clean_text(name),
            )
        )
    return rows


def _quest_observation(raw: Any, completed: Any, observed: str | None) -> Observation | None:
    if not isinstance(raw, dict) or raw.get("missingCompleted") is True:
        return None
    count = raw.get("completedCount")
    if type(count) is not int or count < 0:
        return None
    from_cache = isinstance(completed, dict) and completed.get("fromCache") is True
    return Observation(
        kind="quests",
        observed_at=observed,
        source="snapshot",
        value=count,
        from_cache=from_cache,
    )


def _instance_observation(raw: Any, observed: str | None) -> Observation | None:
    if not isinstance(raw, dict) or raw.get("inInstance") is not True:
        return None
    instance_type = raw.get("instanceType")
    if instance_type not in ("party", "raid"):
        return None
    zone = raw.get("zone")
    if not isinstance(zone, str):
        return None
    cleaned = clean_text(zone)
    slug = slugify(zone)
    if cleaned == "" or slug is None:
        return None
    return Observation(
        kind="instance",
        observed_at=observed,
        source="snapshot",
        value=0,
        key=slug,
        name=cleaned,
        extra=instance_type,
    )


def _section_cached(snapshot: Mapping[str, Any], section: str) -> bool:
    raw = snapshot.get("cachedSections")
    if not isinstance(raw, list):
        return False
    for item in raw:
        if item == section:
            return True
        if isinstance(item, dict) and item.get("section") == section:
            return True
    return False


def _snapshot_order(snapshot: Mapping[str, Any]) -> tuple[bool, str]:
    stamp = snapshot.get("capturedAt")
    if isinstance(stamp, str) and stamp:
        return (False, stamp)
    return (True, "")


def _observation_order(obs: Observation) -> tuple[bool, str, bool, int, bool, int, int, str]:
    kind_index = MILESTONE_KINDS.index(obs.kind) if obs.kind in MILESTONE_KINDS else len(MILESTONE_KINDS)
    return (
        obs.observed_at is None,
        obs.observed_at or "",
        type(obs.generation) is not int,
        obs.generation if type(obs.generation) is int else 0,
        type(obs.sequence) is not int,
        obs.sequence if type(obs.sequence) is int else 0,
        kind_index,
        obs.key or "",
    )


def _milestone_from_json(raw: Any) -> StoredMilestone | None:
    if not isinstance(raw, dict):
        return None
    ident = raw.get("id")
    kind = raw.get("kind")
    label = raw.get("label")
    confidence = raw.get("confidence")
    source = raw.get("source")
    if not isinstance(ident, str) or _ID_RE.fullmatch(ident) is None:
        return None
    if kind not in MILESTONE_KINDS or confidence not in _CONFIDENCE or source not in _SOURCES:
        return None
    if not isinstance(label, str) or clean_text(label, limit=200) != label or label == "":
        return None
    value = _parse_value(raw.get("value"))
    if value is None:
        return None
    if "previousValue" not in raw or "major" not in raw:
        return None
    previous = raw.get("previousValue")
    if previous is not None and type(previous) is not int:
        return None
    session_id = raw.get("sessionId")
    if session_id is not None and not isinstance(session_id, str):
        return None
    generation = raw.get("generation")
    sequence = raw.get("sequence")
    if generation is not None and type(generation) is not int:
        return None
    if sequence is not None and type(sequence) is not int:
        return None
    observed = raw.get("observedAt")
    if observed is not None and not isinstance(observed, str):
        return None
    if type(raw.get("major")) is not bool:
        return None
    return StoredMilestone(
        id=ident,
        kind=kind,
        label=label,
        observed_at=observed,
        confidence=confidence,
        source=source,
        value=value,
        previous_value=previous,
        session_id=session_id,
        generation=generation,
        sequence=sequence,
        major=raw["major"],
    )


def _parse_value(raw: Any) -> int | str | None:
    if type(raw) is int:
        return raw
    if isinstance(raw, str) and raw != "" and clean_text(raw) == raw:
        return raw
    return None


def _optional_str(raw: Any) -> str | None:
    if isinstance(raw, str) and raw != "":
        return raw
    return None


def _optional_int(raw: Any) -> int | None:
    if type(raw) is int:
        return raw
    return None


def _int_map(raw: Any, cap: int) -> dict[str, int]:
    if not isinstance(raw, dict):
        return {}
    out: dict[str, int] = {}
    for key in sorted(raw):
        if not isinstance(key, str) or key == "" or type(raw[key]) is not int:
            continue
        out[key] = raw[key]
        if len(out) >= cap:
            break
    return out


def _str_tuple(raw: Any, cap: int) -> tuple[str, ...]:
    if not isinstance(raw, list):
        return ()
    rows: list[str] = []
    for item in raw:
        if isinstance(item, str) and item != "":
            rows.append(item)
        if len(rows) >= cap:
            break
    return tuple(rows)
