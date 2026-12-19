from __future__ import annotations

import json
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Any

from companion import history as history_mod
from companion import journal as journal_mod
from companion import milestones as milestones_mod
from companion.history import (
    HistoryDoc,
    OpaqueTelemetry,
    history_body,
    parse_history_object,
    prepare_saved,
    reduce_history,
    write_history,
)
from companion.journal import JOURNAL_MD_BYTE_LIMIT, build_character_journal, render_journal_md

TOKEN = "GUIDSENTINEL"
OTHER = "OTHERGUID"
NAME = "SENTINELNAME"
REALM = "SENTINELREALM"
SECRET = "github_pat_SHOULDNOTAPPEAR"
MACHINE_PATH = "C:\\Wow\\WTF\\Account\\SECRET"
GOLD_AT = "2026-01-01T00:03:00Z"


def _flags(**overrides: Any) -> dict[str, Any]:
    body: dict[str, Any] = {
        "valid": True,
        "cached": False,
        "gap": False,
        "xpSequenceComplete": True,
        "cashBaselineValid": True,
        "coverageSufficient": True,
        "xpMeaningful": True,
    }
    body.update(overrides)
    return body


def _sample(sequence: int, observed: str, **overrides: Any) -> dict[str, Any]:
    body: dict[str, Any] = {
        "generation": 1,
        "sequence": sequence,
        "sessionId": "sess-honest",
        "observedAt": observed,
        **_flags(),
    }
    body.update(overrides)
    return body


def _summary(sequence: int, session_id: str, observed: str, **overrides: Any) -> dict[str, Any]:
    body: dict[str, Any] = {
        "generation": 1,
        "sequence": sequence,
        "sessionId": session_id,
        "observedAt": observed,
        "sessionSeconds": 60,
        "netCashCopper": 10,
        "close": "complete",
        "origin": "record",
        "xp": {"exact": 5},
        "goldPerHour": {"copperPerHour": 777},
        "xpPerHour": {"perHour": 4242},
        **_flags(),
    }
    body.update(overrides)
    return body


def _character(
    token: str,
    samples: list[dict[str, Any]],
    summaries: list[dict[str, Any]] | None = None,
    milestones: list[dict[str, Any]] | None = None,
    state: dict[str, Any] | None = None,
) -> dict[str, Any]:
    body: dict[str, Any] = {
        "key": {"kind": "id", "token": token},
        "samples": samples,
        "summaries": [] if summaries is None else summaries,
        "ledger": [],
        "streams": [],
    }
    if milestones is not None:
        body["milestones"] = milestones
    if state is not None:
        body["milestoneState"] = state
    return body


def _history(characters: dict[str, Any], points: list[dict[str, Any]] | None = None) -> dict[str, Any]:
    return {
        "schemaVersion": 1,
        "points": [] if points is None else points,
        "sessions": [],
        "wealth": [],
        "telemetry": {"schemaVersion": 1, "characters": characters},
    }


def _fold(data: dict[str, Any], saved: dict[str, Any] | None = None) -> HistoryDoc:
    return reduce_history(parse_history_object(data), {"history": [], "latest": None} if saved is None else saved)


def _by_token(doc: HistoryDoc, token: str) -> Any:
    storage = f"id:{token}"
    for character in doc.characters:
        if character.key.storage_id() == storage:
            return character
    raise AssertionError(storage)


def _ids(character: Any) -> list[str]:
    return [item.id for item in character.milestones]


def _one(character: Any, ident: str) -> Any:
    found = [item for item in character.milestones if item.id == ident]
    if len(found) != 1:
        raise AssertionError(ident)
    return found[0]


def _snapshot(**extra: Any) -> dict[str, Any]:
    body: dict[str, Any] = {
        "capturedAt": "2026-04-01T00:00:00Z",
        "trigger": "manual",
        "character": {"guid": TOKEN, "name": NAME, "realm": REALM},
        "machinePath": MACHINE_PATH,
    }
    body.update(extra)
    return body


def _stored(ident: str, *, value: int = 60, previous: int = 59) -> dict[str, Any]:
    return {
        "id": ident,
        "kind": "level",
        "label": "Level 60" if ident == "level-60" else "Level 10",
        "observedAt": "2026-01-01T00:00:00Z",
        "confidence": "verified",
        "source": "samples",
        "value": value,
        "previousValue": previous,
        "sessionId": None,
        "generation": 1,
        "sequence": 1,
        "major": True,
    }


class JournalDerivationTests(unittest.TestCase):
    def test_attributed_history_does_not_invent_or_borrow_milestones(self) -> None:
        zone = "Elwynn\n" + SECRET
        samples = [
            _sample(1, "2026-01-01T00:00:00Z", level=28, moneyCopper=150_000, netWorthCopper=200_000, zone=zone),
            _sample(2, "2026-01-01T00:01:00Z", level=29, moneyCopper=150_000, netWorthCopper=200_000),
            _sample(3, "2026-01-01T00:02:00Z", level=30, moneyCopper=1, valid=False),
            _sample(4, GOLD_AT, level=31, moneyCopper=600_000, netWorthCopper=200_000, gap=True),
            _sample(
                5,
                "2026-01-01T00:04:00Z",
                level=31,
                moneyCopper=100_000,
                netWorthCopper=50_000_000,
                cashIncomplete=True,
            ),
            _sample(
                6,
                "2026-01-01T00:05:00Z",
                level=32,
                moneyCopper=700_000,
                netWorthCopper=600_000,
                cached=True,
                itemsValue=50_000_000,
            ),
        ]
        summaries = [
            _summary(
                900,
                "sess-honest",
                "2026-01-02T00:00:00Z",
                sessionSeconds=10,
                netCashCopper=100,
            ),
            _summary(
                901,
                "s1-1",
                "2026-01-02T00:01:00Z",
                close="logout",
                xpMeaningful=False,
                goldPerHour={"copperPerHour": -5},
                sessionSeconds=5,
            ),
            _summary(902, "sess-zero", "2026-01-02T00:02:00Z", sessionSeconds=0, netCashCopper=0, xp={"exact": 0}),
            _summary(903, "sess-abandon", "2026-01-02T00:03:00Z", close="abandoned", sessionSeconds=40),
        ]
        data = _history(
            {
                f"id:{TOKEN}": _character(TOKEN, samples, summaries),
                f"id:{OTHER}": _character(
                    OTHER,
                    [_sample(1, "2026-01-01T00:00:00Z", level=60, sessionId="sess-other")],
                    milestones=[_stored("level-10", value=10, previous=9), _stored("level-60")],
                ),
            },
            points=[{"level": 60, "character": NAME, "realm": REALM, "guid": TOKEN}],
        )
        reduced = _fold(data)
        character = _by_token(reduced, TOKEN)
        ids = _ids(character)
        self.assertEqual(
            ids,
            ["level-29", "level-31", "gold-50g", "level-32", "net-worth-50g", "session-1"],
        )
        level_29 = _one(character, "level-29")
        self.assertEqual(level_29.confidence, "verified")
        self.assertEqual(level_29.previous_value, 28)
        self.assertTrue(level_29.major is False)
        level_31 = _one(character, "level-31")
        self.assertEqual(level_31.confidence, "likely")
        self.assertEqual(level_31.previous_value, 29)
        self.assertEqual(_one(character, "level-32").confidence, "likely")
        gold = _one(character, "gold-50g")
        self.assertEqual(gold.confidence, "likely")
        self.assertEqual(gold.value, 500_000)
        self.assertEqual(gold.previous_value, 150_000)
        self.assertEqual(gold.observed_at, GOLD_AT)
        self.assertFalse(gold.major)
        net = _one(character, "net-worth-50g")
        self.assertEqual(net.confidence, "likely")
        self.assertEqual(net.value, 500_000)
        self.assertEqual(net.previous_value, 200_000)
        self.assertEqual(net.source, "samples")
        session = _one(character, "session-1")
        self.assertEqual(session.confidence, "verified")
        self.assertTrue(session.major)
        self.assertEqual(session.previous_value, 0)
        self.assertEqual(character.milestone_state.max_gold_copper, 700_000)
        self.assertEqual(character.milestone_state.max_net_worth_copper, 600_000)
        self.assertEqual(character.milestone_state.first_observed_level, 28)
        self.assertEqual(character.milestone_state.comparable_session_count, 1)
        self.assertNotIn("level-10", ids)
        self.assertNotIn("level-60", ids)
        other = _by_token(reduced, OTHER)
        self.assertIn("level-60", _ids(other))
        self.assertIn("level-10", _ids(other))

        body = history_body(reduced)
        replay = reduce_history(parse_history_object(body), {"history": [], "latest": None})
        self.assertEqual(history_body(replay), body)
        self.assertEqual(_one(_by_token(replay, TOKEN), "gold-50g").observed_at, GOLD_AT)

        journal = build_character_journal(_snapshot(), reduced)
        self.assertTrue(journal.available)
        self.assertEqual(_ids(journal), ids)
        self.assertEqual(journal.highlights.best_gold_per_hour, ("sess-honest", 777))
        self.assertEqual(journal.highlights.best_xp_per_hour, ("sess-honest", 4242))
        self.assertEqual(journal.highlights.longest_session, ("sess-honest", 10))
        self.assertEqual(journal.highlights.best_session_net_cash, ("sess-honest", 100))
        entry_ids = [entry.session_id for entry in journal.entries]
        self.assertIn("sess-honest", entry_ids)
        self.assertIn("sess-abandon", entry_ids)
        self.assertNotIn("s1-1", entry_ids)
        self.assertNotIn("sess-zero", entry_ids)
        honest = next(entry for entry in journal.entries if entry.session_id == "sess-honest")
        self.assertIn("gold-50g", honest.milestone_ids)
        self.assertEqual(honest.zones, ("Elwynn",))
        self.assertEqual(honest.level_range, (28, 32))
        text = render_journal_md(journal, "rev")
        self.assertLess(len(text.encode("utf-8")), JOURNAL_MD_BYTE_LIMIT)
        self.assertIn("best gold per hour: 777", text)
        self.assertIn("History starts at level 28", text)
        self.assertIn("labelled likely", text)
        self.assertNotIn("Level 28", text)
        self.assertNotIn("Level 30", text)
        self.assertNotIn("Level 10", text)
        self.assertNotIn("Level 60", text)
        for secret in (NAME, REALM, TOKEN, SECRET, MACHINE_PATH, "id:" + TOKEN):
            self.assertNotIn(secret, text)

        for payload in body["telemetry"]["characters"].values():
            payload.pop("milestones", None)
            payload.pop("milestoneState", None)
        restored = parse_history_object(body)
        self.assertEqual(_by_token(restored, TOKEN).milestones, ())
        retro = build_character_journal(_snapshot(), restored)
        self.assertEqual(_ids(retro), ids)

    def test_gold_drop_does_not_retrigger_and_replay_is_idempotent(self) -> None:
        samples = [
            _sample(1, "2026-01-01T00:00:00Z", moneyCopper=150_000),
            _sample(2, GOLD_AT, moneyCopper=600_000),
            _sample(3, "2026-01-01T00:04:00Z", moneyCopper=10_000),
            _sample(4, "2026-01-01T00:05:00Z", moneyCopper=600_000),
        ]
        reduced = _fold(_history({f"id:{TOKEN}": _character(TOKEN, samples)}))
        character = _by_token(reduced, TOKEN)
        self.assertEqual(_ids(character), ["gold-50g"])
        self.assertEqual(_one(character, "gold-50g").observed_at, GOLD_AT)
        self.assertEqual(character.milestone_state.max_gold_copper, 600_000)
        body = history_body(reduced)
        replay = reduce_history(parse_history_object(body), {"history": [], "latest": None})
        self.assertEqual(history_body(replay), body)
        self.assertEqual(_one(_by_token(replay, TOKEN), "gold-50g").observed_at, GOLD_AT)

    def test_gold_and_quest_dips_do_not_emit_thresholds_already_under_the_watermark(self) -> None:
        samples = [
            _sample(1, "2026-01-01T00:00:00Z", moneyCopper=150_000),
            _sample(2, "2026-01-01T00:01:00Z", moneyCopper=50_000),
            _sample(3, "2026-01-01T00:02:00Z", moneyCopper=200_000),
            _sample(4, GOLD_AT, moneyCopper=600_000),
        ]
        reduced = _fold(_history({f"id:{TOKEN}": _character(TOKEN, samples)}))
        character = _by_token(reduced, TOKEN)
        self.assertEqual(_ids(character), ["gold-50g"])
        self.assertEqual(_one(character, "gold-50g").observed_at, GOLD_AT)
        self.assertEqual(_one(character, "gold-50g").previous_value, 200_000)
        self.assertEqual(character.milestone_state.max_gold_copper, 600_000)
        saved = {
            "history": [
                _progress_snapshot(
                    "2026-03-01T00:00:00Z",
                    "manual",
                    [],
                    None,
                    {"completedCount": 40},
                ),
                _progress_snapshot(
                    "2026-03-02T00:00:00Z",
                    "reload",
                    [],
                    None,
                    {"completedCount": 10},
                ),
                _progress_snapshot(
                    "2026-03-03T00:00:00Z",
                    "later",
                    [],
                    None,
                    {"completedCount": 80},
                ),
            ],
            "latest": None,
        }
        quests = _by_token(_fold(_history({f"id:{TOKEN}": _character(TOKEN, [])}), saved), TOKEN)
        self.assertEqual(_ids(quests), ["quests-50"])
        self.assertNotIn("quests-25", _ids(quests))
        self.assertEqual(quests.milestone_state.max_completed_quests, 80)

    def test_snapshot_net_worth_keeps_the_sample_session(self) -> None:
        samples = [
            _sample(1, "2026-01-01T00:00:00Z", netWorthCopper=80_000),
            _sample(2, GOLD_AT, netWorthCopper=600_000),
        ]
        steal = _progress_snapshot(
            GOLD_AT,
            "logout",
            [],
            None,
            None,
            wealth={"total": 600_000, "incomplete": False},
        )
        character = _by_token(
            _fold(_history({f"id:{TOKEN}": _character(TOKEN, samples)}), {"history": [steal], "latest": steal}),
            TOKEN,
        )
        net = _one(character, "net-worth-50g")
        self.assertEqual(net.session_id, "sess-honest")
        self.assertEqual(net.generation, 1)
        self.assertEqual(net.sequence, 2)
        self.assertEqual(net.source, "samples")
        baseline = _progress_snapshot(
            "2026-03-01T00:00:00Z",
            "manual",
            [],
            None,
            None,
            wealth={"total": 80_000, "incomplete": False},
            session={"sessionId": "sess-base", "generation": 3, "sequence": 1},
        )
        linked = _progress_snapshot(
            "2026-03-02T00:00:00Z",
            "reload",
            [],
            None,
            None,
            wealth={"total": 600_000, "incomplete": False},
            session={"sessionId": "sess-snap", "generation": 4, "sequence": 9},
        )
        snapshot_only = _by_token(
            _fold(
                _history({f"id:{TOKEN}": _character(TOKEN, [_sample(1, "2026-01-01T00:00:00Z", level=2)])}),
                {"history": [baseline, linked], "latest": None},
            ),
            TOKEN,
        )
        snap_net = _one(snapshot_only, "net-worth-50g")
        self.assertEqual(snap_net.session_id, "sess-snap")
        self.assertEqual(snap_net.generation, 4)
        self.assertEqual(snap_net.sequence, 9)
        self.assertEqual(snap_net.source, "snapshot")

    def test_session_count_follows_the_winning_close(self) -> None:
        summaries = [
            _summary(1, "sess-later-bad", "2026-01-01T00:00:00Z"),
            _summary(2, "sess-later-bad", "2026-01-01T00:01:00Z", coverageSufficient=False),
            _summary(3, "sess-honest", "2026-01-01T00:02:00Z"),
        ]
        doc = _fold(_history({f"id:{TOKEN}": _character(TOKEN, [], summaries)}))
        character = _by_token(doc, TOKEN)
        self.assertEqual(_ids(character), ["session-1"])
        self.assertEqual(character.milestone_state.comparable_session_count, 1)
        self.assertEqual(character.milestone_state.seen_comparable_session_ids, ("sess-honest",))
        journal = build_character_journal(_snapshot(), doc)
        self.assertEqual([entry.session_id for entry in journal.entries if entry.comparable], ["sess-honest"])
        self.assertEqual(journal.coverage.comparable_sessions, 1)

    def test_net_worth_never_uses_money_plus_items(self) -> None:
        samples = [
            _sample(1, "2026-01-01T00:00:00Z", moneyCopper=50_000, netWorthCopper=80_000, itemsValue=30_000),
            _sample(2, "2026-01-01T00:01:00Z", moneyCopper=2_000_000, netWorthCopper=90_000, itemsValue=1_910_000),
        ]
        journal = build_character_journal(
            _snapshot(wealth={"total": 90_000, "gold": 2_000_000, "itemsValue": 80_000, "incomplete": False}),
            _fold(_history({f"id:{TOKEN}": _character(TOKEN, samples)})),
        )
        self.assertFalse(any(row.kind == "net_worth" for row in journal.milestones))
        incomplete = [
            _sample(1, "2026-01-01T00:00:00Z", netWorthCopper=80_000),
            _sample(2, "2026-01-01T00:01:00Z", netWorthCopper=2_000_000, cashIncomplete=True),
        ]
        skipped = build_character_journal(
            _snapshot(),
            _fold(_history({f"id:{TOKEN}": _character(TOKEN, incomplete)})),
        )
        self.assertFalse(any(row.kind == "net_worth" for row in skipped.milestones))

    def test_eviction_keeps_watermarks_and_the_second_reduce_is_unchanged(self) -> None:
        samples = [
            _sample(
                seq,
                f"2026-01-01T{seq // 60:02d}:{seq % 60:02d}:00Z",
                level=10 if seq == 1 else 11,
                sessionId="sess-evict",
                moneyCopper=1000,
            )
            for seq in range(1, 402)
        ]
        summaries = [
            _summary(
                1000 + index,
                f"sess-{index:02d}",
                f"2026-02-01T00:{index:02d}:00Z",
                sessionSeconds=30,
                netCashCopper=5,
                goldPerHour={"copperPerHour": 10},
                xpPerHour={"perHour": 10},
            )
            for index in range(31)
        ]
        data = _history({f"id:{TOKEN}": _character(TOKEN, samples, summaries)})
        saved: dict[str, Any] = {"history": [], "latest": None}
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            path.write_text(json.dumps(data), encoding="utf-8")
            first, payload = prepare_saved(path, saved)
            self.assertTrue(first.changed)
            write_history(path, payload, True)
            character = _by_token(parse_history_object(first.body), TOKEN)
            self.assertEqual(len(character.samples), 400)
            self.assertEqual(len(character.summaries), 30)
            self.assertNotIn(1, [sample.record.sequence for sample in character.samples])
            self.assertTrue(character.truncated)
            self.assertEqual(character.coverage_from_sequence, 2)
            self.assertEqual(character.milestone_state.first_observed_level, 10)
            self.assertEqual(character.milestone_state.comparable_session_count, 31)
            self.assertIn("level-11", _ids(character))
            self.assertIn("session-1", _ids(character))
            self.assertIn("session-25", _ids(character))
            self.assertNotIn("session-50", _ids(character))
            second, _again = prepare_saved(path, saved)
            self.assertFalse(second.changed)

    def test_milestone_cap_keeps_the_first_id_and_still_advances_watermarks(self) -> None:
        low = [_faction(faction_id, 1) for faction_id in range(101, 152)]
        high = [_faction(faction_id, 8) for faction_id in range(101, 152)]
        saved = {
            "history": [
                _progress_snapshot("2026-03-01T00:00:00Z", "manual", low, None, None),
                _progress_snapshot("2026-03-02T00:00:00Z", "reload", high, None, None),
            ],
            "latest": None,
        }
        data = _history(
            {f"id:{TOKEN}": _character(TOKEN, [_sample(1, "2026-01-01T00:00:00Z", level=2, sessionId="sess-cap")])}
        )
        reduced = _fold(data, saved)
        character = _by_token(reduced, TOKEN)
        self.assertEqual(len(character.milestones), 200)
        self.assertTrue(character.milestone_state.truncated)
        self.assertEqual(character.milestones[0].id, "reputation-101-friendly")
        self.assertEqual(character.milestones[0].observed_at, "2026-03-02T00:00:00Z")
        self.assertEqual(character.milestone_state.reputations["151"], 8)
        self.assertEqual(character.milestone_state.reputations["101"], 8)
        self.assertFalse(any(item.id.startswith("reputation-151-") for item in character.milestones))
        body = history_body(reduced)
        replay = reduce_history(parse_history_object(body), saved)
        self.assertEqual(history_body(replay), body)
        self.assertEqual(len(_by_token(replay, TOKEN).milestones), 200)
        self.assertEqual(_by_token(replay, TOKEN).milestones[0].observed_at, "2026-03-02T00:00:00Z")

    def test_snapshot_crossings_use_lua_fields_and_survive_a_later_single_snapshot(self) -> None:
        profession = "Alchemy " + SECRET
        faction = "Stormwind\n" + SECRET
        zone = "Deadmines\n" + SECRET
        baseline = _progress_snapshot(
            "2026-03-01T00:00:00Z",
            "manual",
            [_faction(47, 4, faction)],
            {"primary": [{"name": profession, "skillId": 164, "rank": 50}], "secondary": []},
            {"completedCount": 10},
            wealth={"total": 200_000, "incomplete": False},
            location={"inInstance": True, "instanceType": "none", "zone": "City"},
        )
        crossed = _progress_snapshot(
            "2026-03-02T00:00:00Z",
            "reload",
            [_faction(47, 6, faction)],
            {
                "primary": [{"name": profession, "skillId": 164, "rank": 300}],
                "secondary": [{"name": "Cooking", "skillId": 186, "rank": 300, "incomplete": True}],
            },
            {"completedCount": 120},
            wealth={"total": 600_000, "incomplete": False},
            location={"inInstance": True, "instanceType": "party", "zone": zone},
            completed={"fromCache": True},
            cached=["skills"],
            items_value=50_000_000,
            money=700_000,
        )
        ignored = _progress_snapshot(
            "2026-02-01T00:00:00Z",
            "peek",
            [],
            None,
            None,
            wealth={"total": 50_000_000, "incomplete": True},
            location={"inInstance": True, "instanceType": "pvp", "zone": "Warsong"},
        )
        again = _progress_snapshot(
            "2026-03-03T00:00:00Z",
            "later",
            [_faction(47, 6, faction)],
            {"primary": [{"name": profession, "skillId": 164, "rank": 300}]},
            {"completedCount": 120},
            wealth={"total": 600_000},
            location={"inInstance": True, "instanceType": "party", "zone": zone},
        )
        saved = {"history": [ignored, baseline, crossed, again], "latest": None}
        data = _history(
            {f"id:{TOKEN}": _character(TOKEN, [_sample(1, "2026-01-01T00:00:00Z", level=2, sessionId="sess-snap")])}
        )
        reduced = _fold(data, saved)
        character = _by_token(reduced, TOKEN)
        ids = _ids(character)
        self.assertIn("profession-164-75", ids)
        self.assertIn("profession-164-300", ids)
        self.assertNotIn("profession-186-300", ids)
        self.assertIn("reputation-47-friendly", ids)
        self.assertIn("reputation-47-honored", ids)
        self.assertNotIn("reputation-47-exalted", ids)
        self.assertIn("quests-25", ids)
        self.assertIn("quests-100", ids)
        self.assertNotIn("quests-250", ids)
        self.assertIn("net-worth-50g", ids)
        self.assertNotIn("net-worth-10g", ids)
        self.assertNotIn("net-worth-1000g", ids)
        self.assertEqual(ids.count("instance-deadmines"), 1)
        self.assertNotIn("instance-warsong", ids)
        self.assertNotIn("instance-city", ids)
        skill = _one(character, "profession-164-300")
        self.assertEqual(skill.confidence, "likely")
        self.assertEqual(skill.previous_value, 50)
        self.assertTrue(skill.major)
        self.assertEqual(skill.label, "Alchemy reached 300")
        honored = _one(character, "reputation-47-honored")
        self.assertEqual(honored.confidence, "verified")
        self.assertTrue(honored.major)
        self.assertEqual(honored.previous_value, 4)
        self.assertEqual(honored.label, "Honored with Stormwind")
        quests = _one(character, "quests-100")
        self.assertEqual(quests.confidence, "likely")
        self.assertEqual(quests.previous_value, 10)
        self.assertTrue(quests.major)
        visit = _one(character, "instance-deadmines")
        self.assertEqual(visit.label, "Entered Deadmines (party)")
        self.assertEqual(visit.value, "deadmines")
        self.assertIsNone(visit.previous_value)
        self.assertEqual(visit.confidence, "verified")
        self.assertTrue(visit.major)
        for item in character.milestones:
            self.assertNotIn(SECRET, item.label)
            self.assertNotIn("\n", item.label)

        journal = build_character_journal(crossed, reduced)
        self.assertEqual(_ids(journal), ids)
        text = render_journal_md(journal, "rev")
        self.assertIn("Entered Deadmines (party)", text)
        for secret in (NAME, REALM, TOKEN, SECRET, MACHINE_PATH):
            self.assertNotIn(secret, text)
        body = history_body(reduced)
        replay = reduce_history(parse_history_object(body), {"history": [crossed], "latest": None})
        self.assertEqual(_ids(_by_token(replay, TOKEN)), ids)

    def test_a_single_high_snapshot_sets_watermarks_without_passed_thresholds(self) -> None:
        data = _history(
            {f"id:{TOKEN}": _character(TOKEN, [_sample(1, "2026-01-01T00:00:00Z", level=40, sessionId="sess-base")])}
        )
        doc = parse_history_object(data)
        high = _progress_snapshot(
            "2026-05-01T00:00:00Z",
            "manual",
            [_faction(1, 8)],
            {"primary": [{"name": "Alchemy", "skillId": 164, "rank": 300}]},
            {"completedCount": 500},
            wealth={"total": 50_000_000, "incomplete": False},
        )
        journal = build_character_journal(high, doc)
        self.assertEqual(journal.milestones, ())
        visit = build_character_journal(
            _progress_snapshot(
                "2026-05-02T00:00:00Z",
                "manual",
                [],
                None,
                None,
                location={"inInstance": True, "instanceType": "raid", "zone": "Molten Core"},
            ),
            doc,
        )
        self.assertEqual(_ids(visit), ["instance-molten-core"])
        self.assertEqual(visit.milestones[0].label, "Entered Molten Core (raid)")

    def test_opaque_telemetry_stays_opaque_and_the_journal_is_unavailable(self) -> None:
        foreign = {"schemaVersion": 9, "foreign": True}
        doc = HistoryDoc(
            points=(),
            sessions=(),
            wealth=(),
            characters=(),
            telemetry_error=None,
            opaque_telemetry=OpaqueTelemetry(foreign),
        )
        reduced = reduce_history(doc, {"history": [], "latest": None})
        body = history_body(reduced)
        self.assertEqual(body["telemetry"], foreign)
        self.assertNotIn("milestones", json.dumps(body["telemetry"]))
        journal = build_character_journal(_snapshot(), reduced)
        self.assertFalse(journal.available)
        self.assertEqual(journal.milestones, ())
        text = render_journal_md(journal, "rev")
        self.assertIn("opaque", text.lower())
        self.assertIn("Automated from history.json", text)
        self.assertNotIn(NAME, text)

    def test_malformed_rows_are_skipped_and_valid_rows_stay(self) -> None:
        valid = _stored("level-2", value=2, previous=1)
        valid["label"] = "Level 2"
        valid["major"] = False
        dirty = {
            "id": "NOT VALID",
            "kind": "level",
            "label": "Level\n9",
            "confidence": "verified",
            "source": "samples",
            "value": 9,
            "previousValue": 8,
            "major": False,
        }
        data = _history(
            {
                f"id:{TOKEN}": _character(
                    TOKEN,
                    [],
                    milestones=[dirty, valid, dict(valid)],
                    state={"maxLevel": "nope", "professions": {"164": 80, "bad": "x", "": 1}},
                )
            }
        )
        character = _by_token(parse_history_object(data), TOKEN)
        self.assertEqual(_ids(character), ["level-2"])
        self.assertIsNone(character.milestone_state.max_level)
        self.assertEqual(character.milestone_state.professions, {"164": 80})

    def test_journal_markdown_drops_oldest_lines_to_stay_under_the_byte_limit(self) -> None:
        samples: list[dict[str, Any]] = []
        summaries: list[dict[str, Any]] = []
        sequence = 1
        for index in range(25):
            session_id = f"sess-{index:02d}"
            for zone_index in range(12):
                samples.append(
                    _sample(
                        sequence,
                        f"2026-06-01T00:{index:02d}:{zone_index:02d}Z",
                        sessionId=session_id,
                        zone=f"Z{index:02d}{zone_index:02d}" + ("q" * 140),
                        level=10,
                    )
                )
                sequence += 1
            summaries.append(
                _summary(
                    2000 + index,
                    session_id,
                    f"2026-06-02T00:{index:02d}:00Z",
                    sessionSeconds=20 + index,
                )
            )
        data = _history({f"id:{TOKEN}": _character(TOKEN, samples, summaries)})
        journal = build_character_journal(_snapshot(), _fold(data))
        text = render_journal_md(journal, "rev")
        self.assertLess(len(text.encode("utf-8")), JOURNAL_MD_BYTE_LIMIT)
        self.assertIn("Older journal lines were omitted to fit the size limit.", text)
        self.assertIn("sess-24", text)
        self.assertNotIn("sess-00", text)

    def test_history_imports_milestones_not_journal(self) -> None:
        history_source = Path(history_mod.__file__).read_text(encoding="utf-8")
        journal_source = Path(journal_mod.__file__).read_text(encoding="utf-8")
        milestones_source = Path(milestones_mod.__file__).read_text(encoding="utf-8")
        self.assertIn("from companion.milestones import", history_source)
        self.assertNotIn("companion.journal", history_source)
        self.assertIn("from companion.history import", journal_source)
        self.assertIn("from companion.coach import", journal_source)
        self.assertNotIn("    from companion.", journal_source)
        self.assertNotIn("    from companion.", history_source)
        self.assertNotIn("companion.", milestones_source)


def _faction(faction_id: int, reaction: int, name: str | None = None) -> dict[str, Any]:
    return {
        "kind": "faction",
        "factionId": faction_id,
        "reaction": reaction,
        "name": f"Faction {faction_id}" if name is None else name,
    }


def _progress_snapshot(
    captured_at: str,
    trigger: str,
    factions: list[dict[str, Any]],
    professions: dict[str, Any] | None,
    quests: dict[str, Any] | None,
    *,
    wealth: dict[str, Any] | None = None,
    location: dict[str, Any] | None = None,
    completed: dict[str, Any] | None = None,
    cached: list[str] | None = None,
    items_value: int | None = None,
    money: int | None = None,
    session: dict[str, Any] | None = None,
) -> dict[str, Any]:
    character: dict[str, Any] = {"guid": TOKEN, "name": NAME, "realm": REALM}
    if money is not None:
        character["money"] = money
    body: dict[str, Any] = {
        "capturedAt": captured_at,
        "trigger": trigger,
        "character": character,
        "machinePath": MACHINE_PATH,
        "characterProgress": {},
    }
    if factions:
        body["characterProgress"]["reputations"] = {"factions": factions}
    if quests is not None:
        body["characterProgress"]["quests"] = quests
    if professions is not None:
        body["professions"] = professions
    if wealth is not None:
        body["wealth"] = wealth
    if location is not None:
        body["location"] = location
    if completed is not None:
        body["completedQuests"] = completed
    if cached is not None:
        body["cachedSections"] = cached
    if items_value is not None:
        body["itemsValue"] = items_value
    if session is not None:
        body["session"] = session
    return body


if __name__ == "__main__":
    unittest.main()
