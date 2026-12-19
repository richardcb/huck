from __future__ import annotations

import json
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Any

from companion.history import (
    LEDGER_SCHEMA_VERSION,
    RecordRole,
    commit_saved,
)
from companion.ingest import ingest_text
from companion.lua import lua_to_jsonable, parse_savedvariables
from companion.output import encode_snapshot
from companion.publish import NullPublisher
from companion.schema import parse_snapshot_ledger, validate_db

FIXTURES = Path(__file__).parent / "fixtures"


def load_db(name: str) -> dict:
    text = (FIXTURES / name).read_text(encoding="utf-8")
    return lua_to_jsonable(parse_savedvariables(text))


def _ledger_section(**overrides: Any) -> dict[str, Any]:
    body: dict[str, Any] = {
        "schemaVersion": LEDGER_SCHEMA_VERSION,
        "observedDeltaCopper": 150,
        "attributedCopper": 200,
        "unknownCopper": -50,
        "complete": True,
        "truncated": False,
        "gap": False,
        "records": [
            {
                "sequence": 1,
                "observedAt": "2026-11-15T12:00:01Z",
                "copper": 200,
                "moneyAfter": 12545,
                "source": "loot",
                "confidence": "high",
                "coalesced": True,
                "evidenceCount": 2,
                "evidenceKinds": ["chat_money", "player_money"],
                "windowMs": 250,
                "moneyEventCount": 1,
            },
            {
                "sequence": 2,
                "observedAt": "2026-11-15T12:00:02Z",
                "copper": -50,
                "moneyAfter": 12495,
                "source": "unknown",
                "confidence": "low",
                "coalesced": True,
                "evidenceCount": 3,
                "evidenceKinds": ["merchant_open", "quest_turned_in", "player_money"],
            },
        ],
    }
    body.update(overrides)
    return body


def _telemetry_ledger_row(**overrides: Any) -> dict[str, Any]:
    row: dict[str, Any] = {
        "character": {"kind": "fallback", "token": "Everlook-Richard-pvp"},
        "generation": 1,
        "sequence": 9,
        "sessionId": "sess-ledger",
        "role": "ledger",
        "observedAt": "2026-11-15T12:00:01Z",
        "ledgerCopper": 200,
        "source": "loot",
        "confidence": "high",
        "coalesced": True,
        "evidenceCount": 2,
        "moneyAfterCopper": 12545,
    }
    row.update(overrides)
    return row


class SnapshotLedgerContractTests(unittest.TestCase):
    def test_signed_deltas_and_lua_totals_are_copied(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["ledger"] = _ledger_section()
        db = validate_db(raw)
        ledger = db["snapshotLedger"]
        assert ledger is not None
        self.assertEqual(ledger["schemaVersion"], 1)
        self.assertEqual(ledger["observedDeltaCopper"], 150)
        self.assertEqual(ledger["attributedCopper"], 200)
        self.assertEqual(ledger["unknownCopper"], -50)
        self.assertTrue(ledger["complete"])
        self.assertEqual(ledger["records"][0]["copper"], 200)
        self.assertEqual(ledger["records"][1]["copper"], -50)
        self.assertEqual(ledger["records"][0]["source"], "loot")
        self.assertEqual(ledger["records"][1]["source"], "unknown")

    def test_watcher_does_not_recompute_complete(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["ledger"] = _ledger_section(
            observedDeltaCopper=999,
            attributedCopper=1,
            unknownCopper=1,
            complete=True,
        )
        db = validate_db(raw)
        ledger = db["snapshotLedger"]
        assert ledger is not None
        self.assertEqual(ledger["observedDeltaCopper"], 999)
        self.assertEqual(ledger["attributedCopper"], 1)
        self.assertEqual(ledger["unknownCopper"], 1)
        self.assertTrue(ledger["complete"])
        self.assertNotEqual(
            ledger["attributedCopper"] + ledger["unknownCopper"],
            ledger["observedDeltaCopper"],
        )

    def test_duplicate_and_coalesced_evidence_are_kept(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["ledger"] = _ledger_section(
            records=[
                {
                    "copper": 5,
                    "source": "loot",
                    "confidence": "high",
                    "coalesced": True,
                    "evidenceCount": 3,
                    "evidenceKinds": ["chat_money", "chat_money", "player_money"],
                    "moneyEventCount": 2,
                }
            ]
        )
        db = validate_db(raw)
        row = db["snapshotLedger"]["records"][0]
        self.assertTrue(row["coalesced"])
        self.assertEqual(row["evidenceCount"], 3)
        self.assertEqual(row["moneyEventCount"], 2)
        self.assertEqual(row["evidenceKinds"], ["chat_money", "chat_money", "player_money"])

    def test_ambiguous_source_stays_unknown(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["ledger"] = _ledger_section(
            records=[
                {
                    "copper": 100,
                    "source": "unknown",
                    "confidence": "low",
                    "evidenceKinds": ["merchant_open", "quest_turned_in", "player_money"],
                }
            ]
        )
        row = validate_db(raw)["snapshotLedger"]["records"][0]
        self.assertEqual(row["source"], "unknown")
        self.assertEqual(row["confidence"], "low")

    def test_unknown_source_string_becomes_unknown(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["ledger"] = _ledger_section(
            records=[{"copper": 4, "source": "mailbox_gossip", "confidence": "surely"}]
        )
        row = validate_db(raw)["snapshotLedger"]["records"][0]
        self.assertEqual(row["source"], "unknown")
        self.assertEqual(row["confidence"], "unknown")

    def test_forbidden_fields_and_chat_text_are_stripped(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["ledger"] = _ledger_section(
            records=[
                {
                    "copper": 8,
                    "source": "loot",
                    "confidence": "high",
                    "text": "You loot 8 Copper from Bob.",
                    "sender": "Alice",
                    "subject": "hello",
                    "body": "mail body",
                    "playerName": "Richard",
                    "guid": "Player-1-00000001",
                    "evidenceKinds": ["chat_money", "You loot 8 Copper", "player_money", "sender"],
                }
            ]
        )
        row = validate_db(raw)["snapshotLedger"]["records"][0]
        self.assertNotIn("text", row)
        self.assertNotIn("sender", row)
        self.assertNotIn("subject", row)
        self.assertNotIn("body", row)
        self.assertNotIn("playerName", row)
        self.assertNotIn("guid", row)
        self.assertEqual(row["evidenceKinds"], ["chat_money", "player_money"])

    def test_invalid_or_unsupported_ledger_is_omitted(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["ledger"] = {"rows": 1}
        self.assertIsNone(validate_db(raw)["snapshotLedger"])
        raw["latest"]["ledger"] = {"schemaVersion": 2, "records": []}
        self.assertIsNone(validate_db(raw)["snapshotLedger"])
        raw["latest"]["ledger"] = [{"copper": 1}]
        self.assertIsNone(validate_db(raw)["snapshotLedger"])
        raw["latest"]["ledger"] = 12
        self.assertIsNone(validate_db(raw)["snapshotLedger"])
        self.assertEqual(validate_db(raw)["latest"]["trigger"], "logout")

    def test_bad_row_is_skipped_without_dropping_the_section(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["ledger"] = _ledger_section(
            records=[{"copper": "nope", "source": "loot"}, {"copper": -12, "source": "repair"}]
        )
        ledger = validate_db(raw)["snapshotLedger"]
        assert ledger is not None
        self.assertEqual(len(ledger["records"]), 1)
        self.assertEqual(ledger["records"][0]["source"], "repair")
        self.assertEqual(ledger["records"][0]["copper"], -12)

    def test_lua_keyed_records_become_a_list(self) -> None:
        parsed = parse_snapshot_ledger(
            {
                "schemaVersion": 1,
                "observedDeltaCopper": 3,
                "records": {1: {"copper": 3, "source": "quest", "confidence": "high"}},
            }
        )
        assert parsed is not None
        self.assertEqual(parsed["records"][0]["source"], "quest")


class TelemetryLedgerTests(unittest.TestCase):
    def test_first_class_ledger_fields_are_kept(self) -> None:
        raw = load_db("telemetry-batch.lua")
        raw["telemetry"]["records"][1] = _telemetry_ledger_row(
            character={"kind": "id", "token": "Player-1122-ABCD"},
            generation=2,
            sequence=4,
        )
        db = validate_db(raw)
        batch = db["telemetry"]
        assert batch is not None
        row = batch.records[1]
        self.assertEqual(row.role, RecordRole.LEDGER)
        self.assertEqual(row.ledger_copper, 200)
        self.assertEqual(row.ledger_source, "loot")
        self.assertEqual(row.ledger_confidence, "high")
        self.assertTrue(row.ledger_coalesced)
        self.assertEqual(row.ledger_evidence_count, 2)
        self.assertEqual(row.ledger_money_after, 12545)

    def test_unknown_source_enum_does_not_reject_the_batch(self) -> None:
        raw = load_db("telemetry-batch.lua")
        raw["telemetry"]["records"][1] = _telemetry_ledger_row(
            character={"kind": "id", "token": "Player-1122-ABCD"},
            generation=2,
            sequence=4,
            source="mystery",
            confidence="wild",
        )
        db = validate_db(raw)
        row = db["telemetry"].records[1]
        self.assertEqual(row.ledger_source, "unknown")
        self.assertEqual(row.ledger_confidence, "unknown")

    def test_nested_evidence_table_still_rejects_the_batch(self) -> None:
        raw = load_db("telemetry-batch.lua")
        raw["telemetry"]["records"][1] = _telemetry_ledger_row(
            character={"kind": "id", "token": "Player-1122-ABCD"},
            generation=2,
            sequence=4,
            evidence={"kind": "chat_money"},
        )
        db = validate_db(raw)
        self.assertIsNone(db["telemetry"])
        self.assertEqual(db["telemetryError"]["reason"], "invalid")


class LedgerPublishTests(unittest.TestCase):
    def test_latest_and_history_publish_lua_totals_and_rows(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["ledger"] = _ledger_section()
        raw["telemetry"] = {
            "schemaVersion": 1,
            "records": [_telemetry_ledger_row()],
        }
        db = validate_db(raw)
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            commit = commit_saved(path, db)
            self.assertEqual(commit.latest_patch["ledger"]["observedDeltaCopper"], 150)
            self.assertTrue(commit.latest_patch["ledger"]["complete"])
            self.assertEqual(commit.latest_patch["ledger"]["attributedCopper"], 200)
            body = json.loads(path.read_text(encoding="utf-8"))
            rows = body["telemetry"]["characters"]["fallback:Everlook-Richard-pvp"]["ledger"]
            self.assertEqual(len(rows), 1)
            self.assertEqual(rows[0]["copper"], 200)
            self.assertEqual(rows[0]["source"], "loot")
            self.assertEqual(rows[0]["confidence"], "high")
            self.assertTrue(rows[0]["coalesced"])
            self.assertEqual(rows[0]["evidenceCount"], 2)
            self.assertEqual(rows[0]["moneyAfterCopper"], 12545)

    def test_ingest_copies_ledger_onto_latest_json(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["ledger"] = _ledger_section(
            observedDeltaCopper=40,
            attributedCopper=40,
            unknownCopper=0,
            complete=True,
            records=[{"copper": 40, "source": "quest", "confidence": "high"}],
        )
        db = validate_db(raw)
        text = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        extra = """["addonVersion"] = "1.0.0",
["ledger"] = {
["schemaVersion"] = 1,
["observedDeltaCopper"] = 40,
["attributedCopper"] = 40,
["unknownCopper"] = 0,
["complete"] = true,
["records"] = {
{
["copper"] = 40,
["source"] = "quest",
["confidence"] = "high",
},
},
},"""
        text = text.replace('["addonVersion"] = "1.0.0",', extra, 1)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            result = ingest_text(text, out, NullPublisher())
            self.assertEqual(result.status, "emitted")
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertEqual(latest["ledger"]["observedDeltaCopper"], 40)
            self.assertEqual(latest["ledger"]["attributedCopper"], 40)
            self.assertEqual(latest["ledger"]["unknownCopper"], 0)
            self.assertTrue(latest["ledger"]["complete"])
            self.assertEqual(latest["ledger"]["records"][0]["source"], "quest")
            dumped = encode_snapshot(latest)
            self.assertNotIn("Alice", dumped)
            self.assertNotIn("Player-", dumped)

        self.assertIsNotNone(db["snapshotLedger"])

    def test_pruned_lua_totals_are_copied_not_resummed(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["ledger"] = _ledger_section(
            observedDeltaCopper=201,
            attributedCopper=0,
            unknownCopper=201,
            complete=True,
            truncated=True,
            records=[{"copper": 1, "source": "unknown", "confidence": "unknown"}] * 3,
        )
        db = validate_db(raw)
        ledger = db["snapshotLedger"]
        assert ledger is not None
        self.assertEqual(ledger["observedDeltaCopper"], 201)
        self.assertTrue(ledger["truncated"])
        self.assertEqual(len(ledger["records"]), 3)
        self.assertNotEqual(sum(row["copper"] for row in ledger["records"]), 201)

    def test_repeated_ingest_of_the_same_ledger_sequence_is_stable(self) -> None:
        raw = load_db("telemetry-batch.lua")
        raw["telemetry"]["records"][1] = _telemetry_ledger_row(
            character={"kind": "id", "token": "Player-1122-ABCD"},
            generation=2,
            sequence=4,
        )
        db = validate_db(raw)
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            first = commit_saved(path, db)
            second = commit_saved(path, db)
            self.assertTrue(first.changed)
            self.assertFalse(second.changed)
            body = json.loads(path.read_text(encoding="utf-8"))
            rows = body["telemetry"]["characters"]["id:Player-1122-ABCD"]["ledger"]
            self.assertEqual(len(rows), 1)
            self.assertEqual(rows[0]["copper"], 200)
            self.assertEqual(rows[0]["source"], "loot")

    def test_flight_and_training_sources_ingest_and_preserve_lua_totals(self) -> None:
        raw_snap = load_db("valid-v1.lua")
        raw_snap["latest"]["ledger"] = _ledger_section(
            observedDeltaCopper=-1700,
            attributedCopper=-1700,
            unknownCopper=0,
            complete=True,
            records=[
                {
                    "sequence": 1,
                    "observedAt": "2026-12-08T10:00:01Z",
                    "copper": -500,
                    "moneyAfter": 12000,
                    "source": "flight",
                    "confidence": "medium",
                    "coalesced": True,
                    "evidenceCount": 2,
                    "evidenceKinds": ["player_money", "journalator_taxi"],
                    "windowMs": 250,
                    "moneyEventCount": 1,
                },
                {
                    "sequence": 2,
                    "observedAt": "2026-12-08T10:01:02Z",
                    "copper": -1200,
                    "moneyAfter": 10800,
                    "source": "training",
                    "confidence": "medium",
                    "coalesced": True,
                    "evidenceCount": 2,
                    "evidenceKinds": ["player_money", "journalator_training"],
                    "windowMs": 250,
                    "moneyEventCount": 1,
                },
            ],
        )
        db_snap = validate_db(raw_snap)
        ledger = db_snap["snapshotLedger"]
        assert ledger is not None
        self.assertEqual(ledger["observedDeltaCopper"], -1700)
        self.assertEqual(ledger["attributedCopper"], -1700)
        self.assertEqual(ledger["unknownCopper"], 0)
        self.assertTrue(ledger["complete"])
        self.assertEqual([r["source"] for r in ledger["records"]], ["flight", "training"])
        self.assertEqual(ledger["records"][0]["evidenceKinds"], ["player_money", "journalator_taxi"])
        self.assertEqual(ledger["records"][1]["evidenceKinds"], ["player_money", "journalator_training"])

        raw_tel = load_db("telemetry-batch.lua")
        raw_tel["telemetry"]["records"].append(
            _telemetry_ledger_row(
                character={"kind": "id", "token": "Player-1122-ABCD"},
                generation=2,
                sequence=10,
                ledgerCopper=-500,
                source="flight",
                confidence="medium",
                evidenceCount=2,
                moneyAfterCopper=12000,
            )
        )
        raw_tel["telemetry"]["records"].append(
            _telemetry_ledger_row(
                character={"kind": "id", "token": "Player-1122-ABCD"},
                generation=2,
                sequence=11,
                ledgerCopper=-1200,
                source="training",
                confidence="medium",
                evidenceCount=2,
                moneyAfterCopper=10800,
            )
        )
        db_tel = validate_db(raw_tel)
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            res = commit_saved(path, db_tel)
            self.assertTrue(res.changed)
            body = json.loads(path.read_text(encoding="utf-8"))
            rows = body["telemetry"]["characters"]["id:Player-1122-ABCD"]["ledger"]
            sources = [row["source"] for row in rows]
            self.assertIn("flight", sources)
            self.assertIn("training", sources)
            self.assertEqual(rows[-2]["copper"], -500)
            self.assertEqual(rows[-1]["copper"], -1200)


if __name__ == "__main__":
    unittest.main()
