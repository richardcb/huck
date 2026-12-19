from __future__ import annotations

import json
import unittest
from dataclasses import replace
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Any, Literal

from companion.coach import (
    BRIEF_BYTE_LIMIT,
    SETTINGS_FILENAME,
    CoachSettings,
    build_brief,
    build_debrief,
    encode_brief,
    load_settings,
    newest_logout,
    project_sessions,
    render_brief_json,
    render_brief_md,
    render_debrief_md,
    select_baseline,
    select_character,
    trim_brief,
    validate_brief,
)
from companion.history import (
    ActiveCheckpoint,
    CharacterKey,
    CharacterState,
    CloseReason,
    ComponentTimes,
    CopperPerHour,
    HistoryDoc,
    ObservationFlags,
    OpaqueTelemetry,
    RecordId,
    StoredSummary,
    TelemetryRejected,
    XpExact,
    XpPerHour,
    empty_history,
)
from companion.ingest import ingest_text
from companion.publish import NullPublisher

FIXTURES = Path(__file__).parent / "fixtures"
SCHEMA = Path(__file__).resolve().parents[1] / "coach" / "brief.schema.json"
KEY = CharacterKey("id", "Player-9")
ALT = CharacterKey("id", "Player-8")
FLAGS = ObservationFlags(
    valid=True,
    cached=False,
    gap=False,
    xp_sequence_complete=True,
    cash_baseline_valid=True,
    coverage_sufficient=True,
    xp_meaningful=True,
)
def _record(key: CharacterKey, generation: int, sequence: int) -> RecordId:
    return RecordId(key, generation, sequence)


def _summary(
    key: CharacterKey,
    session_id: str,
    generation: int,
    sequence: int,
    *,
    close: CloseReason = "logout",
    origin: Literal["record", "superseded"] = "record",
    quarantined: bool = False,
    seconds: int | None = 60,
    cash: int | None = 100,
    xp: int = 50,
    observed: str | None = "2026-11-13T12:00:00Z",
    flags: ObservationFlags = FLAGS,
) -> StoredSummary:
    return StoredSummary(
        record=_record(key, generation, sequence),
        session_id=session_id,
        observed_at=observed,
        session_seconds=seconds,
        net_cash_copper=cash,
        xp=XpExact(xp),
        gold=CopperPerHour(100),
        xp_rate=XpPerHour(3000),
        close=close,
        flags=flags,
        origin=origin,
        quarantined=quarantined,
    )


def _character(
    key: CharacterKey,
    summaries: tuple[StoredSummary, ...] = (),
    active: ActiveCheckpoint | None = None,
) -> CharacterState:
    return CharacterState(
        key=key,
        streams=(),
        samples=(),
        summaries=summaries,
        ledger=(),
        active=active,
        truncated=False,
        coverage_from_sequence=None,
    )


def _doc(*characters: CharacterState, points: tuple[dict[str, Any], ...] = ()) -> HistoryDoc:
    return HistoryDoc(
        points=points,
        sessions=(),
        wealth=(),
        characters=characters,
        telemetry_error=None,
        opaque_telemetry=None,
    )


def _snapshot(
    *,
    level: int | None = 22,
    guid: str = "Player-9",
    session_id: str | None = "sess-2",
    ledger_session: str | None = "sess-2",
    professions: dict[str, Any] | None = None,
    advice: dict[str, Any] | None = None,
    extra: dict[str, Any] | None = None,
) -> dict[str, Any]:
    character: dict[str, Any] = {"name": "Richard", "realm": "Everlook"}
    if level is not None:
        character["level"] = level
    if guid:
        character["guid"] = guid
    body: dict[str, Any] = {
        "schemaVersion": 1,
        "capturedAt": "2026-11-13T13:00:00Z",
        "character": character,
        "client": {"ruleset": "pvp"},
        "bank": {"items": [{"itemId": 1}]},
        "prices": {"fromCache": False, "items": []},
        "priceCoverage": {"ageState": "fresh", "stale": 0, "unpriced": 0},
    }
    if session_id is not None:
        body["session"] = {"sessionId": session_id}
    if ledger_session is not None:
        body["ledgerView"] = {
            "session": {
                "sessionId": ledger_session,
                "incomeCopper": 5200,
                "spendCopper": -5000,
                "netCopper": 200,
                "partial": True,
                "capturedAt": "2026-11-13T12:00:00Z",
            }
        }
    if professions is not None:
        body["professions"] = professions
    if advice is not None:
        body["advice"] = advice
    if extra:
        body.update(extra)
    return body


class SessionProjectionTests(unittest.TestCase):
    def test_one_session_from_duplicate_and_out_of_order_closes(self) -> None:
        character = _character(
            KEY,
            (
                _summary(KEY, "sess-1", 1, 4, observed="2026-11-13T12:10:00Z", xp=40),
                _summary(KEY, "sess-1", 1, 2, observed="2026-11-13T12:00:00Z", xp=10),
                _summary(KEY, "sess-1", 1, 9, observed="2026-11-13T12:20:00Z", xp=90),
            ),
        )
        sessions = project_sessions(character)
        self.assertEqual([row.ref.session_id for row in sessions], ["sess-1"])
        self.assertEqual(sessions[0].ref.sequence, 9)
        self.assertEqual(sessions[0].xp.amount, 90)
        again = project_sessions(character)
        self.assertEqual(sessions, again)

    def test_explicit_close_beats_checkpoint_for_the_same_id(self) -> None:
        from companion.history import ComponentTimes

        active = ActiveCheckpoint(
            record=_record(KEY, 1, 8),
            session_id="sess-1",
            observed_at="2026-11-13T12:40:00Z",
            session_seconds=80,
            net_cash_copper=8,
            xp=XpExact(8),
            gold=CopperPerHour(8),
            xp_rate=XpPerHour(8),
            flags=FLAGS,
            components=ComponentTimes(None, None, None, None),
            close="open",
        )
        character = _character(
            KEY,
            (_summary(KEY, "sess-1", 1, 3, seconds=50, cash=50, xp=50),),
            active=active,
        )
        sessions = project_sessions(character)
        self.assertEqual(len(sessions), 1)
        self.assertEqual(sessions[0].authority, "explicit")
        self.assertEqual(sessions[0].ref.sequence, 3)

    def test_reload_folds_into_the_open_session(self) -> None:
        from companion.history import ComponentTimes

        active = ActiveCheckpoint(
            record=_record(KEY, 1, 5),
            session_id="sess-1",
            observed_at="2026-11-13T12:05:00Z",
            session_seconds=300,
            net_cash_copper=20,
            xp=XpExact(15),
            gold=CopperPerHour(20),
            xp_rate=XpPerHour(180),
            flags=FLAGS,
            components=ComponentTimes(None, None, None, None),
            close="open",
        )
        character = _character(KEY, (), active=active)
        sessions = project_sessions(character)
        self.assertEqual([row.ref.session_id for row in sessions], ["sess-1"])
        self.assertEqual(sessions[0].authority, "checkpoint")
        self.assertTrue(sessions[0].incomplete)
        self.assertFalse(sessions[0].comparable)

    def test_empty_logout_artefact_is_excluded_short_session_is_kept(self) -> None:
        artefact = _summary(KEY, "sess-empty", 1, 1, seconds=0, cash=0, xp=0)
        short = _summary(KEY, "sess-short", 1, 2, seconds=12, cash=3, xp=4, observed="2026-11-13T12:01:00Z")
        character = _character(KEY, (artefact, short))
        sessions = project_sessions(character)
        self.assertEqual([row.ref.session_id for row in sessions], ["sess-short"])
        self.assertEqual(sessions[0].session_seconds, 12)

    def test_quarantined_and_other_character_do_not_merge(self) -> None:
        quarantined = _summary(KEY, "sess-q", 1, 1, quarantined=True, observed="2026-11-13T11:00:00Z")
        mine = _summary(KEY, "sess-1", 1, 2, observed="2026-11-13T12:00:00Z")
        other = _summary(ALT, "sess-1", 1, 9, observed="2026-11-13T12:05:00Z", xp=999)
        mine_character = _character(KEY, (quarantined, mine))
        alt_character = _character(ALT, (other,))
        mine_sessions = project_sessions(mine_character)
        alt_sessions = project_sessions(alt_character)
        self.assertEqual([row.ref.session_id for row in mine_sessions], ["sess-1"])
        self.assertEqual(mine_sessions[0].xp.amount, 50)
        self.assertEqual([row.ref.session_id for row in alt_sessions], ["sess-1"])
        self.assertEqual(alt_sessions[0].xp.amount, 999)

    def test_incomplete_is_not_a_baseline_and_legacy_points_are_ignored(self) -> None:
        closed = _summary(KEY, "sess-1", 1, 1, observed="2026-11-13T11:00:00Z")
        abandoned = _summary(
            KEY, "sess-2", 1, 2, close="abandoned", observed="2026-11-13T12:00:00Z"
        )
        sessions = project_sessions(_character(KEY, (closed, abandoned)))
        selected = sessions[-1]
        self.assertTrue(selected.incomplete)
        self.assertFalse(selected.comparable)
        baseline = select_baseline(sessions, selected)
        assert baseline is not None
        self.assertEqual(baseline.ref.session_id, "sess-1")
        self.assertIsNone(select_baseline(sessions, sessions[0]))
        snapshot = _snapshot(guid="")
        snapshot["character"].pop("guid", None)
        history = _doc(points=({"trigger": "logout", "gold": 1},))
        self.assertIsNone(select_character(snapshot, history))
        brief = build_brief(snapshot, history, CoachSettings({}))
        self.assertTrue(any("Legacy points" in row for row in brief.caveats))
        self.assertIsNone(brief.session)

    def test_rejected_and_opaque_telemetry_do_not_compare(self) -> None:
        history = HistoryDoc(
            points=(),
            sessions=(),
            wealth=(),
            characters=(),
            telemetry_error=TelemetryRejected("invalid", "bad"),
            opaque_telemetry=OpaqueTelemetry({"schemaVersion": 9}),
        )
        brief = build_brief(_snapshot(), history, CoachSettings({}))
        self.assertTrue(any("opaque" in row.lower() for row in brief.caveats))
        self.assertTrue(any("rejected" in row.lower() for row in brief.caveats))
        self.assertFalse(brief.changes.available)


class BriefTests(unittest.TestCase):
    def _sessions(self) -> tuple[Any, ...]:
        first = _summary(KEY, "sess-1", 1, 1, observed="2026-11-13T11:00:00Z", xp=10, cash=20)
        second = _summary(KEY, "sess-2", 1, 2, observed="2026-11-13T13:00:00Z", xp=50, cash=100)
        return project_sessions(_character(KEY, (first, second)))

    def test_matching_and_mismatched_ledger_passthrough(self) -> None:
        sessions = self._sessions()
        selected = sessions[-1]
        history = _doc(_character(KEY, (
            _summary(KEY, "sess-1", 1, 1, observed="2026-11-13T11:00:00Z", xp=10, cash=20),
            _summary(KEY, "sess-2", 1, 2, observed="2026-11-13T13:00:00Z", xp=50, cash=100),
        )))
        matched = _snapshot(ledger_session="sess-2")
        brief = build_brief(matched, history, CoachSettings({}))
        assert brief.session is not None
        self.assertEqual(brief.session.session_id, selected.ref.session_id)
        self.assertFalse(any("does not match" in row for row in brief.caveats))
        self.assertTrue(any("partial" in row.lower() or "Ledger" in row for row in brief.caveats))
        mismatched = _snapshot(ledger_session="sess-other")
        other = build_brief(mismatched, history, CoachSettings({}))
        self.assertTrue(any("does not match" in row for row in other.caveats))

    def test_life_stages_and_goals(self) -> None:
        history = _doc(_character(KEY, (_summary(KEY, "sess-2", 1, 2),)))
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / SETTINGS_FILENAME
            path.write_text(
                json.dumps(
                    {
                        "characters": {
                            "id:Player-9": {
                                "stage": "economy",
                                "goals": ["Enchanting", "  ", "x" * 90],
                            },
                            "id:Player-8": {"stage": "levelling", "goals": ["Ignore me"]},
                        }
                    }
                ),
                encoding="utf-8",
            )
            loaded = load_settings(path)
        levelling = build_brief(_snapshot(level=22), history, CoachSettings({}))
        self.assertEqual(levelling.life_stage.id, "levelling")
        self.assertEqual(levelling.life_stage.source, "automatic")
        economy = build_brief(_snapshot(level=60), history, CoachSettings({}))
        self.assertEqual(economy.life_stage.id, "economy")
        unknown = build_brief(_snapshot(level=None), history, CoachSettings({}))
        self.assertEqual(unknown.life_stage.id, "unknown")
        override = build_brief(
            _snapshot(
                level=22,
                professions={"primary": [{"name": "Enchanting", "rank": 75, "maxRank": 300}]},
            ),
            history,
            loaded,
        )
        self.assertEqual(override.life_stage.id, "economy")
        self.assertEqual(override.life_stage.source, "override")
        self.assertTrue(override.goals.available)
        self.assertEqual(override.goals.items[0].label, "Enchanting")
        self.assertEqual(override.goals.items[0].progress, "75/300")
        self.assertEqual(len(override.goals.items[1].label), 80)
        from companion.coach import CharacterSettings

        empty_goals = build_brief(
            _snapshot(),
            history,
            CoachSettings({"id:Player-9": CharacterSettings("economy", ())}),
        )
        self.assertTrue(empty_goals.goals.available)
        self.assertEqual(empty_goals.goals.items, ())
        absent = build_brief(_snapshot(), history, CoachSettings({}))
        self.assertFalse(absent.goals.available)

    def test_signal_order_cap_schema_and_byte_limits(self) -> None:
        history = _doc(
            _character(
                KEY,
                (
                    _summary(KEY, "sess-1", 1, 1, observed="2026-11-13T11:00:00Z"),
                    _summary(KEY, "sess-2", 1, 2, observed="2026-11-13T13:00:00Z"),
                ),
            )
        )
        from companion.coach import CharacterSettings

        snapshot = _snapshot(
            professions={"primary": [{"name": "Enchanting", "rank": 10, "maxRank": 300}]},
            advice={
                "items": [
                    {"name": "Linen Cloth", "verdict": "ah"},
                    {"name": "Wool", "verdict": "vendor"},
                ]
            },
            extra={"bank": {"items": []}, "priceCoverage": {"ageState": "unknown", "stale": 1, "unpriced": 2}},
        )
        settings = CoachSettings(
            {"id:Player-9": CharacterSettings(None, ("Enchanting", "Second", "Third"))}
        )
        brief = build_brief(snapshot, history, settings)
        kinds = [signal.kind for signal in brief.signals]
        self.assertEqual(kinds, ["caveat", "progression", "goal", "session", "advice"])
        self.assertLessEqual(len(brief.signals), 5)
        self.assertEqual(brief.signals[4].text, "ah Linen Cloth")
        body = render_brief_json(brief, "a" * 64)
        self.assertEqual(validate_brief(body), [])
        schema = json.loads(SCHEMA.read_text(encoding="utf-8"))
        for field in schema["required"]:
            self.assertIn(field, body)
        markdown = render_brief_md(brief, "a" * 64)
        self.assertIn("sess-2", markdown)
        self.assertIn("sess-2", json.dumps(body))
        long_text = "€" * 400
        bulky = replace(
            brief,
            changes=replace(brief.changes, summary=long_text * 2),
            goals=replace(
                brief.goals,
                items=brief.goals.items
                + tuple(replace(brief.goals.items[0], label=long_text[:80]) for _ in range(3)),
            ),
        )
        trimmed = trim_brief(bulky, "rev", BRIEF_BYTE_LIMIT)
        encoded = encode_brief(render_brief_json(trimmed, "rev")).encode("utf-8")
        md = render_brief_md(trimmed, "rev").encode("utf-8")
        self.assertLess(len(encoded), BRIEF_BYTE_LIMIT)
        self.assertLess(len(md), BRIEF_BYTE_LIMIT)
        self.assertTrue(trimmed.caveats)
        self.assertEqual(validate_brief(render_brief_json(trimmed, "rev")), [])

    def test_five_thousand_byte_brief_is_trimmed_strictly_under_the_limit(self) -> None:
        history = _doc(_character(KEY, (_summary(KEY, "sess-2", 1, 1),)))
        brief = build_brief(_snapshot(), history, CoachSettings({}))
        huge = brief
        while len(encode_brief(render_brief_json(huge, "rev")).encode("utf-8")) < BRIEF_BYTE_LIMIT:
            huge = replace(
                huge,
                changes=replace(huge.changes, summary=huge.changes.summary + "€"),
            )
        trimmed = trim_brief(huge, "rev", BRIEF_BYTE_LIMIT)
        self.assertLess(len(encode_brief(render_brief_json(trimmed, "rev")).encode("utf-8")), BRIEF_BYTE_LIMIT)
        self.assertLess(len(render_brief_md(trimmed, "rev").encode("utf-8")), BRIEF_BYTE_LIMIT)


class DebriefTests(unittest.TestCase):
    def test_eligible_logout_replays_and_character_switch(self) -> None:
        first = _summary(KEY, "sess-1", 1, 1, observed="2026-11-13T11:00:00Z")
        history = _doc(_character(KEY, (first,)))
        snapshot = _snapshot(session_id="sess-1")
        debrief = build_debrief(snapshot, history)
        self.assertTrue(debrief.available)
        self.assertEqual(debrief.session_id, "sess-1")
        self.assertEqual(debrief.net_cash_copper, 100)
        replay = build_debrief(snapshot, history)
        self.assertEqual(replay.session_id, "sess-1")
        reload_checkpoint = _character(
            KEY,
            (first,),
            active=ActiveCheckpoint(
                record=_record(KEY, 1, 4),
                session_id="sess-1",
                observed_at="2026-11-13T12:00:00Z",
                session_seconds=10,
                net_cash_copper=1,
                xp=XpExact(1),
                gold=CopperPerHour(1),
                xp_rate=XpPerHour(1),
                flags=FLAGS,
                components=ComponentTimes(None, None, None, None),
                close="open",
            ),
        )
        reloaded = build_debrief(_snapshot(session_id="sess-1"), _doc(reload_checkpoint))
        self.assertEqual(reloaded.session_id, "sess-1")
        quarantined = _doc(
            _character(KEY, (_summary(KEY, "sess-q", 1, 2, quarantined=True, observed="2026-11-13T14:00:00Z"), first))
        )
        kept = build_debrief(_snapshot(), quarantined)
        self.assertEqual(kept.session_id, "sess-1")
        abandoned = _doc(
            _character(
                KEY,
                (
                    first,
                    _summary(KEY, "sess-a", 1, 3, close="abandoned", observed="2026-11-13T15:00:00Z"),
                ),
            )
        )
        still = build_debrief(_snapshot(), abandoned)
        self.assertEqual(still.session_id, "sess-1")
        later = _summary(KEY, "sess-2", 1, 5, observed="2026-11-13T16:00:00Z", xp=80, cash=200)
        replaced = build_debrief(_snapshot(session_id="sess-2"), _doc(_character(KEY, (first, later))))
        self.assertEqual(replaced.session_id, "sess-2")
        self.assertEqual(replaced.net_cash_copper, 200)
        alt_history = _doc(_character(ALT, (_summary(ALT, "sess-alt", 1, 1, observed="2026-11-13T16:00:00Z"),)))
        switched = build_debrief(_snapshot(guid="Player-8", session_id="sess-alt"), alt_history)
        self.assertEqual(switched.session_id, "sess-alt")
        missing = build_debrief(_snapshot(), empty_history())
        self.assertFalse(missing.available)
        self.assertIn("unavailable", render_debrief_md(missing, "rev"))
        next_step = build_debrief(
            _snapshot(
                session_id="sess-other",
                advice={"items": [{"name": "Linen Cloth", "verdict": "ah"}]},
            ),
            history,
        )
        self.assertIsNone(next_step.next_step)


class IngestProjectionTests(unittest.TestCase):
    def test_suppressed_full_snapshot_logout_stays_one_session(self) -> None:
        base = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        text = base.replace('["name"] = "Richard",', '["name"] = "Richard",\n["guid"] = "Player-9",', 1)
        checkpoint = """["telemetry"] = {
["schemaVersion"] = 1,
["records"] = {
{
["character"] = { ["kind"] = "id", ["token"] = "Player-9" },
["generation"] = 1,
["sequence"] = 1,
["sessionId"] = "sess-9",
["role"] = "checkpoint",
["close"] = "open",
["observedAt"] = "2026-11-13T12:00:00Z",
["sessionSeconds"] = 3600,
["netCashCopper"] = 100,
["xpGained"] = 50,
["xpSequenceComplete"] = true,
["valid"] = true,
["coverageSufficient"] = true,
["cashBaselineValid"] = true,
["xpMeaningful"] = true,
},
{
["character"] = { ["kind"] = "id", ["token"] = "Player-9" },
["generation"] = 1,
["sequence"] = 2,
["sessionId"] = "sess-9",
["role"] = "summary",
["close"] = "logout",
["observedAt"] = "2026-11-13T13:00:00Z",
["sessionSeconds"] = 3600,
["netCashCopper"] = 100,
["xpGained"] = 50,
["xpSequenceComplete"] = true,
["valid"] = true,
["coverageSufficient"] = true,
["cashBaselineValid"] = true,
["xpMeaningful"] = true,
},
},
},
["lastError"] = nil,"""
        text = text.replace('["lastError"] = nil,', checkpoint, 1)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            first = ingest_text(text, out, NullPublisher())
            second = ingest_text(text, out, NullPublisher())
            self.assertEqual(first.status, "emitted")
            self.assertEqual(second.status, "unchanged")
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            from companion.history import load_history

            history = load_history(out / "history.json")
            character = select_character(latest, history)
            self.assertIsNotNone(character)
            assert character is not None
            sessions = project_sessions(character)
            self.assertEqual([row.ref.session_id for row in sessions], ["sess-9"])
            self.assertEqual(sessions[0].authority, "explicit")
            latest_logout = newest_logout(sessions)
            assert latest_logout is not None
            self.assertEqual(latest_logout.ref.session_id, "sess-9")
            self.assertEqual(len(history.points), 1)


class BankCaveatTests(unittest.TestCase):
    def test_scanned_or_cached_empty_bank_is_not_missing(self) -> None:
        history = _doc()
        for bank in (
            {"items": [], "scanned": True},
            {"items": [], "fromCache": True, "cachedAt": "2026-11-13T12:00:00Z"},
        ):
            brief = build_brief(_snapshot(extra={"bank": bank}), history, CoachSettings({}))
            self.assertNotIn("Bank observations are missing.", brief.caveats)
        missing = build_brief(_snapshot(extra={"bank": {"items": []}}), history, CoachSettings({}))
        self.assertIn("Bank observations are missing.", missing.caveats)


if __name__ == "__main__":
    unittest.main()
