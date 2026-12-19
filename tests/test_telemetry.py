from __future__ import annotations

import json
import os
import subprocess
import sys
import threading
import time
import unittest
from io import StringIO
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Any, Mapping
from unittest.mock import patch

from companion import __main__ as companion_main
from companion.history import (
    CharacterKey,
    CopperPerHour,
    ObservationFlags,
    ProvidedRates,
    RateUnavailable,
    RecordRole,
    TelemetryBatch,
    XpExact,
    XpIncomplete,
    XpPerHour,
    build_sessions,
    commit_saved,
    load_history,
    point_from_snapshot,
    price_coverage_patch,
    publish_rates,
    record_snapshot,
)
from companion.ingest import ingest_text
from companion.lua import lua_to_jsonable, parse_savedvariables
from companion.output import encode_snapshot
from companion.publish import NullPublisher
from companion.schema import SchemaError, validate_db
from companion.service import Stopper

FIXTURES = Path(__file__).parent / "fixtures"


def load_db(name: str) -> dict:
    text = (FIXTURES / name).read_text(encoding="utf-8")
    return lua_to_jsonable(parse_savedvariables(text))


class TelemetrySchemaTests(unittest.TestCase):
    def test_old_fixture_has_no_telemetry(self) -> None:
        db = validate_db(load_db("valid-v1.lua"))
        self.assertIsNone(db["telemetry"])
        self.assertIsNone(db["telemetryError"])
        self.assertEqual(db["snapshotRecords"], ())
        self.assertEqual(db["latest"]["trigger"], "logout")

    def test_lua_batch_parses_character_kinds(self) -> None:
        db = validate_db(load_db("telemetry-batch.lua"))
        self.assertIsNone(db["latest"])
        self.assertIsNone(db["telemetryError"])
        batch = db["telemetry"]
        self.assertIsInstance(batch, TelemetryBatch)
        assert isinstance(batch, TelemetryBatch)
        self.assertEqual(len(batch.records), 2)
        first = batch.records[0]
        self.assertEqual(first.record.character, CharacterKey("fallback", "Everlook-Richard-pvp"))
        self.assertEqual(first.role, RecordRole.CHECKPOINT)
        self.assertIsInstance(first.xp, XpExact)
        assert isinstance(first.xp, XpExact)
        self.assertEqual(first.xp.amount, 50)
        self.assertEqual(first.flags.xp_sequence_complete, True)
        second = batch.records[1]
        self.assertEqual(second.record.character, CharacterKey("id", "Player-1122-ABCD"))
        self.assertEqual(second.record.generation, 2)
        self.assertEqual(second.record.sequence, 4)
        self.assertIsInstance(second.xp, XpIncomplete)
        self.assertFalse(second.flags.xp_sequence_complete)
        self.assertFalse(second.flags.cash_baseline_valid)

    def test_unsupported_telemetry_version_is_skipped(self) -> None:
        db = validate_db(load_db("telemetry-unsupported.lua"))
        self.assertIsNone(db["telemetry"])
        error = db["telemetryError"]
        assert error is not None
        self.assertEqual(error["reason"], "unsupported_version")
        self.assertIn("2", error["message"])

    def test_invalid_telemetry_does_not_raise(self) -> None:
        db = validate_db(load_db("telemetry-invalid.lua"))
        self.assertIsNone(db["telemetry"])
        error = db["telemetryError"]
        assert error is not None
        self.assertEqual(error["reason"], "invalid")
        self.assertIn("sequence", error["message"])

    def test_invalid_telemetry_keeps_a_good_snapshot(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["telemetry"] = {"schemaVersion": 1, "records": [{"role": "sample"}]}
        db = validate_db(raw)
        self.assertEqual(db["latest"]["trigger"], "logout")
        self.assertIsNone(db["telemetry"])
        self.assertEqual(db["telemetryError"]["reason"], "invalid")

    def test_missing_xp_sequence_flag_is_incomplete(self) -> None:
        raw = load_db("telemetry-batch.lua")
        raw["telemetry"]["records"][0].pop("xpSequenceComplete")
        raw["telemetry"]["records"][0]["xpGained"] = 999
        db = validate_db(raw)
        batch = db["telemetry"]
        assert isinstance(batch, TelemetryBatch)
        self.assertIsInstance(batch.records[0].xp, XpIncomplete)

    def test_missing_cash_baseline_is_true_only_with_net_cash(self) -> None:
        raw = load_db("telemetry-batch.lua")
        row = raw["telemetry"]["records"][0]
        row.pop("cashBaselineValid")
        db = validate_db(raw)
        batch = db["telemetry"]
        assert isinstance(batch, TelemetryBatch)
        self.assertTrue(batch.records[0].flags.cash_baseline_valid)
        row.pop("netCashCopper")
        db = validate_db(raw)
        batch = db["telemetry"]
        assert isinstance(batch, TelemetryBatch)
        self.assertFalse(batch.records[0].flags.cash_baseline_valid)

    def test_nested_ledger_table_rejects_the_batch(self) -> None:
        raw = load_db("telemetry-batch.lua")
        raw["telemetry"]["records"][1]["role"] = "ledger"
        raw["telemetry"]["records"][1]["detail"] = {"source": "quest"}
        db = validate_db(raw)
        self.assertIsNone(db["telemetry"])
        self.assertEqual(db["telemetryError"]["reason"], "invalid")

    def test_ledger_scalars_are_kept(self) -> None:
        raw = load_db("telemetry-batch.lua")
        raw["telemetry"]["records"][1]["role"] = "ledger"
        raw["telemetry"]["records"][1]["note"] = "vendor"
        raw["telemetry"]["records"][1]["ledgerCopper"] = -40
        db = validate_db(raw)
        batch = db["telemetry"]
        assert isinstance(batch, TelemetryBatch)
        ledger = batch.records[1]
        self.assertEqual(ledger.role, RecordRole.LEDGER)
        self.assertEqual(ledger.ledger_copper, -40)
        self.assertEqual(ledger.ledger_scalars, (("note", "vendor"),))

    def test_invalid_optional_snapshot_tables_are_omitted(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["session"] = "nope"
        raw["latest"]["ledger"] = 12
        raw["latest"]["priceCoverage"] = {"priced": "many"}
        raw["latest"]["disenchant"] = 12
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertNotIn("session", latest)
        self.assertNotIn("ledger", latest)
        self.assertNotIn("priceCoverage", latest)
        self.assertEqual(db["snapshotRecords"], ())
        self.assertIsNone(db["snapshotLedger"])
        self.assertIsNone(db["snapshotPriceCoverage"])
        self.assertIsNone(db["snapshotDisenchant"])
        self.assertEqual(latest["trigger"], "logout")

    def test_snapshot_session_record_is_parsed_and_removed_from_latest(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["session"] = {
            "character": {"kind": "id", "token": "Player-9"},
            "generation": 1,
            "sequence": 3,
            "sessionId": "sess-9",
            "role": "checkpoint",
            "close": "open",
        }
        raw["latest"]["ledger"] = {"rows": 1}
        raw["latest"]["priceCoverage"] = {"priced": 4, "unknownAge": 1, "staleAfterDays": 7}
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertNotIn("session", latest)
        self.assertNotIn("ledger", latest)
        self.assertNotIn("priceCoverage", latest)
        self.assertEqual(len(db["snapshotRecords"]), 1)
        self.assertEqual(db["snapshotRecords"][0].record.character.token, "Player-9")
        self.assertIsNone(db["snapshotLedger"])
        self.assertEqual(db["snapshotPriceCoverage"]["priced"], 4)
        self.assertEqual(latest["character"]["name"], "Richard")

    def test_coverage_without_prices_is_kept(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"].pop("prices", None)
        raw["latest"]["priceCoverage"] = {
            "staleAfterDays": 7,
            "cap": 250,
            "providerPresent": False,
            "queried": 0,
            "omitted": 0,
            "priced": 0,
            "unpriced": 3,
            "stale": 0,
            "unknownAge": 0,
            "noQuote": 0,
            "queriedNoPrice": 0,
            "vendorFallback": 0,
            "capOmitted": 0,
            "owned": 3,
        }
        db = validate_db(raw)
        coverage = db["snapshotPriceCoverage"]
        assert coverage is not None
        self.assertEqual(coverage["unpriced"], 3)
        self.assertFalse(coverage["providerPresent"])
        patch = price_coverage_patch(db["latest"], coverage)
        self.assertEqual(patch["unpriced"], 3)
        self.assertEqual(patch["providerPresent"], False)
        self.assertEqual(patch["staleAfterDays"], 7)
        self.assertEqual(patch["ageState"], "unknown")
        self.assertNotIn("fresh", patch)

    def test_coverage_counts_are_copied_not_recomputed(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["prices"] = {
            "source": "Auctionator",
            "cachedAt": "2026-11-01T00:00:00Z",
            "items": [
                {"itemId": 2589, "unitPrice": 1234, "age": 20},
            ],
        }
        raw["latest"]["priceCoverage"] = {
            "priced": 1,
            "unpriced": 2,
            "stale": 0,
            "unknownAge": 1,
            "queried": 3,
            "omitted": 0,
            "cap": 250,
            "providerPresent": True,
        }
        db = validate_db(raw)
        patch = price_coverage_patch(db["latest"], db["snapshotPriceCoverage"])
        self.assertEqual(patch["stale"], 0)
        self.assertEqual(patch["unknownAge"], 1)
        self.assertEqual(patch["queried"], 3)
        self.assertEqual(patch["priced"], 1)
        self.assertTrue(patch["providerPresent"])
        self.assertEqual(patch["capturedAt"], "2026-11-01T00:00:00Z")
        self.assertEqual(patch["ageState"], "known")

    def test_empty_character_token_rejects_the_batch(self) -> None:
        raw = load_db("telemetry-batch.lua")
        raw["telemetry"]["records"][0]["character"]["token"] = "!!!"
        db = validate_db(raw)
        self.assertIsNone(db["telemetry"])
        self.assertEqual(db["telemetryError"]["reason"], "invalid")

    def test_bool_telemetry_version_is_invalid_not_a_schema_error(self) -> None:
        raw = load_db("telemetry-batch.lua")
        raw["telemetry"]["schemaVersion"] = True
        db = validate_db(raw)
        self.assertIsNone(db["telemetry"])
        self.assertEqual(db["telemetryError"]["reason"], "invalid")

    def test_root_schema_error_still_raises(self) -> None:
        raw = load_db("schema-v2.lua")
        with self.assertRaises(SchemaError):
            validate_db(raw)


def _row(sequence: int = 1, **overrides: Any) -> dict[str, Any]:
    row: dict[str, Any] = {
        "character": {"kind": "id", "token": "Player-1"},
        "generation": 1,
        "sequence": sequence,
        "sessionId": "sess-1",
        "role": "sample",
        "observedAt": f"2026-11-15T12:{sequence % 60:02d}:00Z",
        "moneyCopper": 10,
        "level": 22,
        "xp": 100,
        "xpMax": 20000,
        "zone": "Stormwind City",
    }
    row.update(overrides)
    return row


def _saved(records: list[dict[str, Any]], latest: dict[str, Any] | None = None) -> dict[str, Any]:
    db = validate_db(
        {
            "schemaVersion": 1,
            "latest": None,
            "history": [],
            "telemetry": {"schemaVersion": 1, "records": records},
        }
    )
    if latest is not None:
        db["latest"] = latest
    return db


def _flags(**overrides: bool) -> ObservationFlags:
    values = {
        "valid": True,
        "cached": False,
        "gap": False,
        "xp_sequence_complete": True,
        "cash_baseline_valid": True,
        "coverage_sufficient": True,
        "xp_meaningful": True,
    }
    values.update(overrides)
    return ObservationFlags(
        valid=values["valid"],
        cached=values["cached"],
        gap=values["gap"],
        xp_sequence_complete=values["xp_sequence_complete"],
        cash_baseline_valid=values["cash_baseline_valid"],
        coverage_sufficient=values["coverage_sufficient"],
        xp_meaningful=values["xp_meaningful"],
    )


class _Recorder:
    def __init__(self) -> None:
        self.bundles = 0

    def publish(self, bundle: Mapping[str, str]) -> None:
        self.bundles += 1

    def tick(self) -> None:
        return

    def close(self) -> None:
        return


class IngestTests(unittest.TestCase):
    def test_missing_latest_still_persists_history(self) -> None:
        text = (FIXTURES / "telemetry-batch.lua").read_text(encoding="utf-8")
        recorder = _Recorder()
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            result = ingest_text(text, out, recorder)
            self.assertEqual(result.status, "history")
            self.assertFalse(result.retry_same_file)
            self.assertFalse((out / "latest.json").exists())
            body = json.loads((out / "history.json").read_text(encoding="utf-8"))
            self.assertIn("fallback:Everlook-Richard-pvp", body["telemetry"]["characters"])
            self.assertEqual(recorder.bundles, 0)
            again = ingest_text(text, out, recorder)
            self.assertEqual(again.status, "unchanged")
            self.assertEqual(recorder.bundles, 0)

    def test_history_only_is_reported(self) -> None:
        text = (FIXTURES / "telemetry-batch.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            result = ingest_text(text, Path(tmp), NullPublisher())
        self.assertEqual(result.status, "history")
        with patch("sys.stdout", StringIO()) as stdout:
            code = companion_main._report(result, once=True)
        self.assertEqual(code, 0)
        self.assertIn("wrote history.json", stdout.getvalue())

    def test_unchanged_latest_still_persists_a_new_batch(self) -> None:
        base = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        extra = """["telemetry"] = {
["schemaVersion"] = 1,
["records"] = {
{
["character"] = { ["kind"] = "id", ["token"] = "Player-1" },
["generation"] = 1,
["sequence"] = 1,
["sessionId"] = "sess-1",
["role"] = "sample",
["moneyCopper"] = 4,
},
},
},
["lastError"] = nil,"""
        text = base.replace('["lastError"] = nil,', extra, 1)
        recorder = _Recorder()
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            first = ingest_text(base, out, recorder)
            before = (out / "latest.json").read_text(encoding="utf-8")
            second = ingest_text(text, out, recorder)
            self.assertEqual(first.status, "emitted")
            self.assertEqual(second.status, "history")
            self.assertFalse(second.retry_same_file)
            self.assertEqual((out / "latest.json").read_text(encoding="utf-8"), before)
            body = json.loads((out / "history.json").read_text(encoding="utf-8"))
            self.assertEqual(body["telemetry"]["characters"]["id:Player-1"]["samples"][0]["moneyCopper"], 4)
            self.assertEqual(recorder.bundles, 2)

    def test_derived_session_matches_on_latest_and_history(self) -> None:
        base = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        text = base.replace('["name"] = "Richard",', '["name"] = "Richard",\n["guid"] = "Player-9",', 1)
        extra = """["telemetry"] = {
["schemaVersion"] = 1,
["records"] = {
{
["character"] = { ["kind"] = "id", ["token"] = "Player-9" },
["generation"] = 1,
["sequence"] = 1,
["sessionId"] = "sess-9",
["role"] = "checkpoint",
["close"] = "open",
["sessionSeconds"] = 3600,
["netCashCopper"] = 100,
["xpSequenceComplete"] = true,
["xpGained"] = 50,
},
},
},
["lastError"] = nil,"""
        text = text.replace('["lastError"] = nil,', extra, 1)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            result = ingest_text(text, out, NullPublisher())
            self.assertEqual(result.status, "emitted")
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            history = json.loads((out / "history.json").read_text(encoding="utf-8"))
            active = history["telemetry"]["characters"]["id:Player-9"]["active"]
            self.assertEqual(latest["session"], active)
            self.assertEqual(latest["session"]["netCashCopper"], 100)
            self.assertEqual(latest["session"]["goldPerHour"], {"copperPerHour": 100})
            self.assertEqual(latest["session"]["xp"], {"exact": 50})
            self.assertEqual(latest["session"]["xpPerHour"], {"perHour": 50})

    def test_guid_backed_fallback_session_attaches_to_latest(self) -> None:
        base = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        extra = """["telemetry"] = {
["schemaVersion"] = 1,
["records"] = {
{
["character"] = { ["kind"] = "fallback", ["token"] = "Everlook-Richard-pvp" },
["generation"] = 1,
["sequence"] = 1,
["sessionId"] = "sess-fallback",
["role"] = "checkpoint",
["close"] = "open",
["sessionSeconds"] = 3600,
["netCashCopper"] = 3600,
["xpSequenceComplete"] = true,
["xpGained"] = 0,
["goldPerHourCopper"] = 3600,
["xpPerHour"] = 0,
["cashBaselineValid"] = true,
["coverageSufficient"] = true,
["xpMeaningful"] = true,
},
},
},
["lastError"] = nil,"""
        text = base.replace('["lastError"] = nil,', extra, 1)
        self.assertNotIn('["guid"]', text)
        self.assertNotIn("foreverId", text)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            result = ingest_text(text, out, NullPublisher())
            self.assertEqual(result.status, "emitted")
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            history = json.loads((out / "history.json").read_text(encoding="utf-8"))
            active = history["telemetry"]["characters"]["fallback:Everlook-Richard-pvp"]["active"]
            self.assertEqual(latest["session"], active)
            self.assertEqual(latest["session"]["goldPerHour"], {"copperPerHour": 3600})
            self.assertEqual(latest["session"]["xpPerHour"], {"perHour": 0})

    def test_logout_summary_attaches_to_latest_session(self) -> None:
        base = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        extra = """["telemetry"] = {
["schemaVersion"] = 1,
["records"] = {
{
["character"] = { ["kind"] = "fallback", ["token"] = "Everlook-Richard-pvp" },
["generation"] = 1,
["sequence"] = 36,
["sessionId"] = "s1-1",
["role"] = "summary",
["close"] = "logout",
["sessionSeconds"] = 233,
["netCashCopper"] = 22,
["xpSequenceComplete"] = true,
["xpGained"] = 210,
["goldPerHourCopper"] = 340,
["xpPerHour"] = 3249,
["cashBaselineValid"] = true,
["coverageSufficient"] = true,
["xpMeaningful"] = true,
},
},
},
["lastError"] = nil,"""
        text = base.replace('["lastError"] = nil,', extra, 1)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            result = ingest_text(text, out, NullPublisher())
            self.assertEqual(result.status, "emitted")
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            history = json.loads((out / "history.json").read_text(encoding="utf-8"))
            self.assertIsNone(history["telemetry"]["characters"]["fallback:Everlook-Richard-pvp"]["active"])
            summary = history["telemetry"]["characters"]["fallback:Everlook-Richard-pvp"]["summaries"][0]
            self.assertEqual(latest["session"]["close"], "logout")
            self.assertEqual(latest["session"]["sessionId"], "s1-1")
            self.assertEqual(latest["session"]["goldPerHour"], summary["goldPerHour"])
            self.assertEqual(latest["session"]["xpPerHour"], summary["xpPerHour"])
            self.assertEqual(latest["session"]["netCashCopper"], 22)

    def test_bad_telemetry_keeps_the_snapshot_and_does_not_retry(self) -> None:
        base = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        text = base.replace(
            '["lastError"] = nil,',
            '["telemetry"] = { ["schemaVersion"] = 2, ["records"] = {}, },\n["lastError"] = nil,',
            1,
        )
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            result = ingest_text(text, out, NullPublisher())
            self.assertEqual(result.status, "emitted")
            self.assertFalse(result.retry_same_file)
            self.assertTrue((out / "latest.json").is_file())
            body = json.loads((out / "history.json").read_text(encoding="utf-8"))
            self.assertEqual(body["telemetry"]["error"]["reason"], "unsupported_version")
            self.assertEqual(body["points"][0]["trigger"], "logout")

    def test_invalid_telemetry_without_a_snapshot_is_a_schema_error(self) -> None:
        text = (FIXTURES / "telemetry-invalid.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            result = ingest_text(text, out, NullPublisher())
            self.assertEqual(result.status, "schema_error")
            self.assertFalse(result.retry_same_file)
            self.assertFalse((out / "history.json").exists())
            self.assertFalse((out / "latest.json").exists())

    def test_empty_latest_without_telemetry_stays_empty(self) -> None:
        text = (FIXTURES / "empty-latest.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            result = ingest_text(text, out, NullPublisher())
            self.assertEqual(result.status, "empty")
            self.assertFalse(result.retry_same_file)
            self.assertFalse((out / "history.json").exists())

    def test_history_write_failure_retries_and_then_recovers(self) -> None:
        text = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            (out / "history.json").mkdir()
            failed = ingest_text(text, out, NullPublisher())
            self.assertEqual(failed.status, "emitted")
            self.assertTrue(failed.retry_same_file)
            self.assertTrue((out / "latest.json").is_file())
            self.assertFalse((out / "history.json").is_file())
            (out / "history.json").rmdir()
            recovered = ingest_text(text, out, NullPublisher())
            self.assertFalse(recovered.retry_same_file)
            self.assertEqual(recovered.status, "history")
            body = json.loads((out / "history.json").read_text(encoding="utf-8"))
            self.assertEqual(len(body["points"]), 1)

    def test_history_write_failure_still_projects_latest(self) -> None:
        text = (FIXTURES / "sparse-equipment.lua").read_text(encoding="utf-8")
        text = text.replace('["name"] = "Richard",', '["name"] = "Richard",\n["guid"] = "Player-9",', 1)
        extra = """["telemetry"] = {
["schemaVersion"] = 1,
["records"] = {
{
["character"] = { ["kind"] = "id", ["token"] = "Player-9" },
["generation"] = 1,
["sequence"] = 1,
["sessionId"] = "sess-9",
["role"] = "checkpoint",
["close"] = "open",
["sessionSeconds"] = 3600,
["netCashCopper"] = 100,
["xpSequenceComplete"] = true,
["xpGained"] = 50,
},
},
},
["lastError"] = nil,"""
        text = text.replace('["lastError"] = nil,', extra, 1)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            (out / "history.json").mkdir()
            with patch("sys.stderr", StringIO()):
                failed = ingest_text(text, out, NullPublisher())
            self.assertEqual(failed.status, "emitted")
            self.assertTrue(failed.retry_same_file)
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertEqual(latest["session"]["sessionId"], "sess-9")
            self.assertEqual(latest["session"]["netCashCopper"], 100)
            self.assertEqual(latest["session"]["goldPerHour"], {"copperPerHour": 100})
            self.assertEqual(latest["priceCoverage"]["staleAfterDays"], 7)
            self.assertFalse((out / "history.json").is_file())

    def test_latest_write_failure_retries_without_duplicating_points(self) -> None:
        text = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            with patch("companion.output.atomic_write", side_effect=OSError("full")):
                failed = ingest_text(text, out, NullPublisher())
            self.assertTrue(failed.retry_same_file)
            self.assertTrue((out / "history.json").is_file())
            self.assertFalse((out / "latest.json").exists())
            recovered = ingest_text(text, out, NullPublisher())
            self.assertEqual(recovered.status, "emitted")
            self.assertFalse(recovered.retry_same_file)
            body = json.loads((out / "history.json").read_text(encoding="utf-8"))
            self.assertEqual(len(body["points"]), 1)

    def test_latest_write_failure_is_not_reported_as_success(self) -> None:
        text = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            with patch("companion.output.atomic_write", side_effect=OSError("full")):
                first = ingest_text(text, out, NullPublisher())
            self.assertEqual(first.status, "history")
            self.assertTrue(first.retry_same_file)
            with patch("companion.output.atomic_write", side_effect=OSError("full")):
                failed = ingest_text(text, out, NullPublisher())
            self.assertEqual(failed.status, "unchanged")
            self.assertTrue(failed.retry_same_file)
            self.assertIsNotNone(failed.error)
            self.assertFalse((out / "latest.json").exists())
            with patch("sys.stdout", StringIO()) as stdout, patch("sys.stderr", StringIO()) as stderr:
                code = companion_main._report(failed, once=True)
            self.assertEqual(code, companion_main.EXIT_BAD_FILE)
            self.assertNotIn("wrote latest.json", stdout.getvalue())
            self.assertIn("latest failed:", stderr.getvalue())

    def test_publish_failure_does_not_request_a_retry(self) -> None:
        text = (FIXTURES / "telemetry-batch.lua").read_text(encoding="utf-8")

        class Boom:
            def publish(self, bundle: Mapping[str, str]) -> None:
                raise RuntimeError("publisher exploded")

            def tick(self) -> None:
                return

            def close(self) -> None:
                return

        with TemporaryDirectory() as tmp:
            with patch("sys.stderr", StringIO()):
                result = ingest_text(text, Path(tmp), Boom())
            self.assertEqual(result.status, "history")
            self.assertFalse(result.retry_same_file)

    def test_watch_retries_the_same_signature_after_history_failure(self) -> None:
        text = (FIXTURES / "telemetry-batch.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            src = root / "Huck.lua"
            out = root / "out"
            src.write_text(text, encoding="utf-8")
            out.mkdir()
            (out / "history.json").mkdir()
            stopper = Stopper()
            thread = threading.Thread(
                target=companion_main._run_watch,
                kwargs={
                    "wow_root": None,
                    "account": None,
                    "saved_variables": src,
                    "output_dir": out,
                    "publisher": NullPublisher(),
                    "debounce_seconds": 0.05,
                    "poll_seconds": 0.02,
                    "stopper": stopper,
                },
                daemon=True,
            )
            thread.start()
            time.sleep(0.35)
            history_dir = out / "history.json"
            if history_dir.is_dir():
                history_dir.rmdir()
            deadline = time.time() + 4
            while time.time() < deadline and not (out / "history.json").is_file():
                time.sleep(0.05)
            stopper.stop()
            thread.join(timeout=5)
            self.assertTrue((out / "history.json").is_file())
            body = json.loads((out / "history.json").read_text(encoding="utf-8"))
            self.assertIn("fallback:Everlook-Richard-pvp", body["telemetry"]["characters"])

    def test_price_coverage_is_added_to_latest(self) -> None:
        text = (FIXTURES / "sparse-equipment.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            result = ingest_text(text, out, NullPublisher())
            self.assertEqual(result.status, "emitted")
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertEqual(latest["priceCoverage"]["staleAfterDays"], 7)
            self.assertEqual(latest["priceCoverage"]["ageState"], "unknown")
            self.assertNotIn("fresh", latest["priceCoverage"])
            self.assertEqual(latest["prices"]["items"][0]["unitPrice"], 1234)

    def test_once_prints_history_for_a_batch_without_latest(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            src = root / "Huck.lua"
            out = root / "out"
            src.write_text((FIXTURES / "telemetry-batch.lua").read_text(encoding="utf-8"), encoding="utf-8")
            env = {key: value for key, value in os.environ.items() if key != "FOREVER_SNAPSHOTS_TOKEN"}
            env["HOME"] = str(root)
            env["USERPROFILE"] = str(root)
            proc = subprocess.run(
                [sys.executable, "-m", "companion", "--once", "--saved-variables", str(src), "--output", str(out)],
                cwd=Path(__file__).resolve().parents[1],
                check=False,
                capture_output=True,
                text=True,
                env=env,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertIn("wrote history.json", proc.stdout)
            self.assertNotIn("wrote latest.json", proc.stdout)
            self.assertFalse((out / "latest.json").exists())


class HistoryReducerTests(unittest.TestCase):
    def test_repeated_batch_is_idempotent(self) -> None:
        records = [_row(1), _row(2, observedAt="2026-11-15T12:05:00Z", moneyCopper=20)]
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            first = commit_saved(path, _saved(records))
            second = commit_saved(path, _saved(list(reversed(records))))
            self.assertTrue(first.changed)
            self.assertFalse(second.changed)
            body = json.loads(path.read_text(encoding="utf-8"))
            samples = body["telemetry"]["characters"]["id:Player-1"]["samples"]
            self.assertEqual([row["sequence"] for row in samples], [1, 2])

    def test_same_timestamp_records_both_stay(self) -> None:
        records = [
            _row(1, observedAt="2026-11-15T12:00:00Z", moneyCopper=1),
            _row(2, observedAt="2026-11-15T12:00:00Z", moneyCopper=2),
        ]
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            commit_saved(path, _saved(records))
            samples = json.loads(path.read_text(encoding="utf-8"))["telemetry"]["characters"]["id:Player-1"]["samples"]
            self.assertEqual([(row["sequence"], row["moneyCopper"]) for row in samples], [(1, 1), (2, 2)])

    def test_reordered_batches_converge(self) -> None:
        forward = [_row(1, moneyCopper=1), _row(2, moneyCopper=2), _row(3, role="ledger", ledgerCopper=5, note="mail")]
        backward = list(reversed(forward))
        with TemporaryDirectory() as tmp:
            left = Path(tmp) / "a" / "history.json"
            right = Path(tmp) / "b" / "history.json"
            commit_saved(left, _saved(forward))
            commit_saved(right, _saved(backward))
            self.assertEqual(
                json.loads(left.read_text(encoding="utf-8"))["telemetry"],
                json.loads(right.read_text(encoding="utf-8"))["telemetry"],
            )

    def test_conflict_keeps_the_stored_payload(self) -> None:
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            commit_saved(path, _saved([_row(1, moneyCopper=10)]))
            commit_saved(path, _saved([_row(1, moneyCopper=99)]))
            body = json.loads(path.read_text(encoding="utf-8"))
            character = body["telemetry"]["characters"]["id:Player-1"]
            self.assertEqual(character["samples"][0]["moneyCopper"], 10)
            conflicts = character["streams"][0]["conflicts"]
            self.assertEqual(len(conflicts), 1)
            self.assertEqual(conflicts[0]["sequence"], 1)
            self.assertNotEqual(conflicts[0]["keptHash"], conflicts[0]["rejectedHash"])
            self.assertEqual(character["streams"][0]["hashes"][0]["hash"], conflicts[0]["keptHash"])
            again = commit_saved(path, _saved([_row(1, moneyCopper=99)]))
            self.assertFalse(again.changed)

    def test_abandoned_session_keeps_the_last_checkpoint(self) -> None:
        early = _row(
            1,
            role="checkpoint",
            close="open",
            sessionId="sess-old",
            sessionSeconds=600,
            netCashCopper=10,
            xpSequenceComplete=True,
            xpGained=4,
        )
        later = _row(
            2,
            role="checkpoint",
            close="open",
            sessionId="sess-old",
            sessionSeconds=1800,
            netCashCopper=80,
            xpSequenceComplete=True,
            xpGained=40,
        )
        winner = _row(
            3,
            role="checkpoint",
            close="open",
            sessionId="sess-new",
            sessionSeconds=60,
            netCashCopper=1,
            xpSequenceComplete=True,
            xpGained=1,
        )
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            commit_saved(path, _saved([early, later, winner]))
            character = json.loads(path.read_text(encoding="utf-8"))["telemetry"]["characters"]["id:Player-1"]
            self.assertEqual(character["active"]["sessionId"], "sess-new")
            abandoned = [row for row in character["summaries"] if row["origin"] == "superseded"]
            self.assertEqual(len(abandoned), 1)
            self.assertEqual(abandoned[0]["sessionId"], "sess-old")
            self.assertEqual(abandoned[0]["sequence"], 2)
            self.assertEqual(abandoned[0]["netCashCopper"], 80)
            self.assertEqual(abandoned[0]["goldPerHour"], {"copperPerHour": 160})
            self.assertEqual(abandoned[0]["xp"], {"exact": 40})

    def test_identical_payloads_are_not_conflicts(self) -> None:
        session = {
            "character": {"kind": "id", "token": "Player-1"},
            "generation": 1,
            "sequence": 1,
            "sessionId": "sess-1",
            "role": "checkpoint",
            "close": "open",
            "sessionSeconds": 60,
            "netCashCopper": 10,
            "xpSequenceComplete": True,
            "xpGained": 1,
        }
        raw = load_db("valid-v1.lua")
        raw["latest"]["session"] = session
        raw["history"][-1]["session"] = session
        db = validate_db(raw)
        self.assertEqual(len(db["snapshotRecords"]), 2)
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            commit_saved(path, db)
            character = json.loads(path.read_text(encoding="utf-8"))["telemetry"]["characters"]["id:Player-1"]
            self.assertEqual(character["streams"][0]["conflicts"], [])
            self.assertEqual(character["active"]["sessionId"], "sess-1")

    def test_intra_batch_duplicate_is_order_independent(self) -> None:
        low = _row(1, moneyCopper=1, zone="Elwynn Forest")
        high = _row(1, moneyCopper=2, zone="Stormwind City")
        with TemporaryDirectory() as tmp:
            left = Path(tmp) / "a" / "history.json"
            right = Path(tmp) / "b" / "history.json"
            commit_saved(left, _saved([low, high]))
            commit_saved(right, _saved([high, low]))
            left_body = json.loads(left.read_text(encoding="utf-8"))["telemetry"]["characters"]["id:Player-1"]
            right_body = json.loads(right.read_text(encoding="utf-8"))["telemetry"]["characters"]["id:Player-1"]
            self.assertEqual(left_body, right_body)
            self.assertEqual(len(left_body["samples"]), 1)
            self.assertEqual(len(left_body["streams"][0]["conflicts"]), 1)
            self.assertIn(left_body["samples"][0]["moneyCopper"], (1, 2))

    def test_character_switch_keeps_separate_streams(self) -> None:
        records = [
            _row(1, moneyCopper=1),
            _row(1, character={"kind": "id", "token": "Player-2"}, moneyCopper=8, sessionId="sess-2"),
            _row(1, character={"kind": "fallback", "token": "Player-2"}, moneyCopper=9, sessionId="sess-3"),
        ]
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            commit_saved(path, _saved(records))
            characters = json.loads(path.read_text(encoding="utf-8"))["telemetry"]["characters"]
            self.assertEqual(set(characters), {"id:Player-1", "id:Player-2", "fallback:Player-2"})
            self.assertEqual(characters["id:Player-1"]["samples"][0]["moneyCopper"], 1)
            self.assertEqual(characters["id:Player-2"]["samples"][0]["moneyCopper"], 8)
            self.assertEqual(characters["fallback:Player-2"]["samples"][0]["moneyCopper"], 9)

    def test_newer_generation_does_not_erase_the_older_stream(self) -> None:
        first = _row(
            1,
            role="summary",
            close="logout",
            sessionSeconds=3600,
            netCashCopper=40,
            xpSequenceComplete=True,
            xpGained=10,
        )
        second = _row(
            1,
            generation=2,
            role="checkpoint",
            close="open",
            sessionId="sess-2",
            sessionSeconds=100,
            netCashCopper=5,
            xpSequenceComplete=True,
            xpGained=1,
        )
        older = _row(
            4,
            generation=1,
            role="checkpoint",
            close="open",
            sessionId="sess-old",
            sessionSeconds=50,
            netCashCopper=1,
            xpSequenceComplete=True,
            xpGained=1,
        )
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            commit_saved(path, _saved([first, second]))
            commit_saved(path, _saved([older]))
            character = json.loads(path.read_text(encoding="utf-8"))["telemetry"]["characters"]["id:Player-1"]
            generations = [stream["generation"] for stream in character["streams"]]
            self.assertEqual(generations, [1, 2])
            self.assertEqual(character["active"]["generation"], 2)
            self.assertEqual(character["active"]["sessionId"], "sess-2")
            origins = {(row["generation"], row["origin"], row["close"]) for row in character["summaries"]}
            self.assertIn((1, "record", "logout"), origins)
            self.assertIn((1, "superseded", "abandoned"), origins)

    def test_prune_does_not_duplicate_on_replay(self) -> None:
        records = [
            _row(i, observedAt=f"2026-11-15T{i // 60:02d}:{i % 60:02d}:00Z", moneyCopper=i)
            for i in range(1, 402)
        ]
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            commit_saved(path, _saved(records))
            first = json.loads(path.read_text(encoding="utf-8"))["telemetry"]["characters"]["id:Player-1"]
            self.assertEqual(len(first["samples"]), 400)
            self.assertTrue(first["truncated"])
            self.assertEqual(first["coverageFromSequence"], 2)
            self.assertNotIn(1, [row["sequence"] for row in first["samples"]])
            self.assertIn(401, [row["sequence"] for row in first["samples"]])
            replay = commit_saved(path, _saved(records))
            self.assertFalse(replay.changed)
            second = json.loads(path.read_text(encoding="utf-8"))["telemetry"]["characters"]["id:Player-1"]
            self.assertEqual(len(second["samples"]), 400)
            self.assertEqual([row["sequence"] for row in second["samples"]], [row["sequence"] for row in first["samples"]])

    def test_restart_reloads_history_and_appends(self) -> None:
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            commit_saved(path, _saved([_row(1, moneyCopper=3)]))
            loaded = load_history(path)
            self.assertEqual(len(loaded.characters), 1)
            self.assertEqual(loaded.characters[0].samples[0].money_copper, 3)
            commit_saved(path, _saved([_row(2, moneyCopper=4)]))
            body = json.loads(path.read_text(encoding="utf-8"))
            samples = body["telemetry"]["characters"]["id:Player-1"]["samples"]
            self.assertEqual([(row["sequence"], row["moneyCopper"]) for row in samples], [(1, 3), (2, 4)])

    def test_valuation_fields_are_copied_not_recomputed(self) -> None:
        records = [
            _row(1, moneyCopper=10, itemsValue=50, netWorthCopper=999),
            _row(2, moneyCopper=12),
            _row(3, itemsValue=40, cashIncomplete=True),
        ]
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            commit_saved(path, _saved(records))
            samples = json.loads(path.read_text(encoding="utf-8"))["telemetry"]["characters"]["id:Player-1"]["samples"]
            self.assertEqual(samples[0]["moneyCopper"], 10)
            self.assertEqual(samples[0]["itemsValue"], 50)
            self.assertEqual(samples[0]["netWorthCopper"], 999)
            self.assertNotIn("cashIncomplete", samples[0])
            self.assertEqual(samples[1]["moneyCopper"], 12)
            self.assertNotIn("netWorthCopper", samples[1])
            self.assertNotIn("itemsValue", samples[1])
            self.assertTrue(samples[2]["cashIncomplete"])
            self.assertEqual(samples[2]["itemsValue"], 40)
            self.assertNotIn("netWorthCopper", samples[2])

    def test_pre_fix_logout_summaries_are_not_published_as_losses(self) -> None:
        bogus = _row(
            36,
            role="summary",
            sessionId="s1-1",
            close="logout",
            sessionSeconds=12,
            netCashCopper=-8000000,
            goldPerHourCopper=-2400000000,
            xpSequenceComplete=True,
            xpGained=0,
            xpPerHour=0,
            xpMeaningful=False,
            cashBaselineValid=True,
            coverageSufficient=True,
        )
        latest = {
            "capturedAt": "2026-11-15T12:00:00Z",
            "trigger": "logout",
            "character": {"guid": "Player-1", "money": 0, "level": 22, "xp": 0, "xpMax": 0},
            "location": {"zone": "Stormwind City"},
        }
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            commit = commit_saved(path, _saved([bogus], latest))
            body = json.loads(path.read_text(encoding="utf-8"))
            summary = body["telemetry"]["characters"]["id:Player-1"]["summaries"][0]
            self.assertTrue(summary["quarantined"])
            self.assertEqual(summary["quarantineReason"], "logout_zero")
            self.assertEqual(summary["goldPerHour"], {"unavailable": "insufficient_coverage"})
            self.assertNotIn("netCashCopper", summary)
            self.assertNotIn("copperPerHour", summary["goldPerHour"])
            self.assertEqual(commit.latest_patch["session"]["sessionId"], "s1-1")
            self.assertTrue(commit.latest_patch["session"]["quarantined"])
            self.assertEqual(commit.latest_patch["session"]["goldPerHour"], {"unavailable": "insufficient_coverage"})
            self.assertNotIn("netCashCopper", commit.latest_patch["session"])

    def test_existing_history_logout_zero_is_quarantined_on_rewrite(self) -> None:
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            commit_saved(path, _saved([_row(1, moneyCopper=3)]))
            body = json.loads(path.read_text(encoding="utf-8"))
            character = body["telemetry"]["characters"]["id:Player-1"]
            character["summaries"] = [
                {
                    "generation": 1,
                    "sequence": 38,
                    "sessionId": "s1-38",
                    "close": "logout",
                    "origin": "record",
                    "sessionSeconds": 8,
                    "netCashCopper": -12345678,
                    "xp": {"incomplete": True},
                    "goldPerHour": {"copperPerHour": -555000000},
                    "xpPerHour": {"unavailable": "xp_not_meaningful"},
                    "valid": True,
                    "cached": False,
                    "gap": False,
                    "xpSequenceComplete": False,
                    "cashBaselineValid": True,
                    "coverageSufficient": True,
                    "xpMeaningful": False,
                }
            ]
            path.write_text(json.dumps(body), encoding="utf-8")
            commit_saved(path, _saved([_row(1, moneyCopper=3)]))
            again = json.loads(path.read_text(encoding="utf-8"))
            summary = again["telemetry"]["characters"]["id:Player-1"]["summaries"][0]
            self.assertTrue(summary["quarantined"])
            self.assertEqual(summary["quarantineReason"], "logout_zero")
            self.assertEqual(summary["goldPerHour"], {"unavailable": "insufficient_coverage"})
            self.assertNotIn("netCashCopper", summary)
            samples = again["telemetry"]["characters"]["id:Player-1"]["samples"]
            self.assertEqual(samples[0]["moneyCopper"], 3)

    def test_legacy_points_stay_unattributed_and_labeled(self) -> None:
        snapshot = {
            "capturedAt": "2026-11-13T12:00:00Z",
            "trigger": "slash",
            "character": {"name": "Richard", "realm": "Everlook", "money": 100, "level": 22, "xp": 10, "xpMax": 100},
            "location": {"zone": "Stormwind City"},
            "client": {"ruleset": "pvp"},
        }
        points = [point_from_snapshot(snapshot)]
        session = build_sessions(points)[0]
        self.assertEqual(session["origin"], "legacy_gap")
        self.assertEqual(session["xpMethod"], "skipped_level_xpmax")
        self.assertNotIn("character", points[0])
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            record_snapshot(path, snapshot)
            commit_saved(path, _saved([_row(1)]))
            body = json.loads(path.read_text(encoding="utf-8"))
            self.assertNotIn("character", body["points"][0])
            self.assertEqual(body["points"][0]["money"], 100)
            self.assertEqual(body["sessions"][0]["origin"], "legacy_gap")
            self.assertEqual(body["sessions"][0]["xpMethod"], "skipped_level_xpmax")
            self.assertIn("id:Player-1", body["telemetry"]["characters"])

    def test_snapshot_role_covers_the_same_observation_exactly(self) -> None:
        base: dict[str, Any] = {
            "capturedAt": "2026-11-13T12:00:00Z",
            "trigger": "slash",
            "character": {"name": "Richard", "realm": "Everlook", "money": 100, "level": 22, "xp": 10, "xpMax": 100},
            "location": {"zone": "Stormwind City"},
            "client": {"ruleset": "pvp"},
        }
        richer = dict(base)
        richer["character"] = dict(base["character"])
        richer["character"]["money"] = 999
        cover = _row(
            1,
            character={"kind": "fallback", "token": "Everlook|Richard|pvp"},
            role="snapshot",
            snapshotCapturedAt="2026-11-13T12:00:00Z",
            snapshotTrigger="slash",
        )
        sample = _row(
            2,
            character={"kind": "fallback", "token": "Everlook|Richard|pvp"},
            role="sample",
            observedAt="2026-11-13T12:00:00Z",
        )
        with TemporaryDirectory() as tmp:
            covered = Path(tmp) / "covered" / "history.json"
            record_snapshot(covered, base)
            commit_saved(covered, _saved([cover], richer))
            covered_body = json.loads(covered.read_text(encoding="utf-8"))
            self.assertEqual(len(covered_body["points"]), 1)
            self.assertEqual(covered_body["points"][0]["money"], 100)
            plain = Path(tmp) / "plain" / "history.json"
            record_snapshot(plain, base)
            commit_saved(plain, _saved([sample], richer))
            plain_body = json.loads(plain.read_text(encoding="utf-8"))
            self.assertEqual(len(plain_body["points"]), 2)
            self.assertEqual(plain_body["points"][1]["money"], 999)

    def test_forever_id_does_not_merge_with_fallback(self) -> None:
        latest = {
            "capturedAt": "2026-11-15T12:00:00Z",
            "trigger": "slash",
            "character": {
                "name": "Richard",
                "realm": "Everlook",
                "guid": "Player-9",
                "money": 1,
                "level": 22,
                "xp": 1,
                "xpMax": 100,
            },
            "location": {"zone": "Stormwind City"},
            "client": {"ruleset": "pvp"},
        }
        records = [
            _row(
                1,
                character={"kind": "id", "token": "Player-9"},
                role="checkpoint",
                close="open",
                sessionSeconds=3600,
                netCashCopper=10,
                xpSequenceComplete=True,
                xpGained=4,
            ),
            _row(
                1,
                character={"kind": "fallback", "token": "Everlook|Richard|pvp"},
                role="checkpoint",
                close="open",
                sessionId="sess-fallback",
                sessionSeconds=3600,
                netCashCopper=99,
                xpSequenceComplete=True,
                xpGained=4,
            ),
        ]
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            commit = commit_saved(path, _saved(records, latest))
            self.assertEqual(commit.latest_patch["session"]["netCashCopper"], 10)
            self.assertEqual(commit.latest_patch["session"]["sessionId"], "sess-1")
            characters = json.loads(path.read_text(encoding="utf-8"))["telemetry"]["characters"]
            self.assertIn("id:Player-9", characters)
            self.assertIn("fallback:Everlook-Richard-pvp", characters)

    def test_rates_copy_lua_or_derive_once(self) -> None:
        flags = _flags()
        gold, xp = publish_rates(3600, 100, XpExact(50), flags, None)
        self.assertEqual(gold, CopperPerHour(100))
        self.assertEqual(xp, XpPerHour(50))
        copied_gold, copied_xp = publish_rates(
            10,
            999,
            XpExact(1),
            flags,
            ProvidedRates(CopperPerHour(7), XpPerHour(9)),
        )
        self.assertEqual(copied_gold, CopperPerHour(7))
        self.assertEqual(copied_xp, XpPerHour(9))
        half, _xp_rate = publish_rates(7200, -1, XpIncomplete(), _flags(xp_sequence_complete=False), None)
        self.assertEqual(half, CopperPerHour(-1))
        self.assertEqual(_xp_rate, RateUnavailable("insufficient_coverage"))
        zero_gold, zero_xp = publish_rates(0, 5, XpExact(5), flags, None)
        self.assertEqual(zero_gold, RateUnavailable("zero_duration"))
        self.assertEqual(zero_xp, RateUnavailable("zero_duration"))
        baseline, _kept = publish_rates(3600, 5, XpExact(5), _flags(cash_baseline_valid=False), None)
        self.assertEqual(baseline, RateUnavailable("invalid_baseline"))
        _gold, capped = publish_rates(3600, 5, XpExact(5), _flags(xp_meaningful=False), None)
        self.assertEqual(capped, RateUnavailable("xp_not_meaningful"))
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            commit_saved(
                path,
                _saved(
                    [
                        _row(
                            1,
                            role="checkpoint",
                            close="open",
                            sessionSeconds=3600,
                            netCashCopper=100,
                            xpSequenceComplete=True,
                            xpGained=50,
                            goldPerHourCopper=7,
                            xpPerHour=9,
                        )
                    ]
                ),
            )
            active = json.loads(path.read_text(encoding="utf-8"))["telemetry"]["characters"]["id:Player-1"]["active"]
            self.assertEqual(active["goldPerHour"], {"copperPerHour": 7})
            self.assertEqual(active["xpPerHour"], {"perHour": 9})
            self.assertEqual(active["xp"], {"exact": 50})
            self.assertNotIn("unavailable", active["goldPerHour"])

    def test_incomplete_xp_has_no_invented_bar(self) -> None:
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            commit_saved(
                path,
                _saved(
                    [
                        _row(
                            1,
                            role="checkpoint",
                            close="open",
                            sessionSeconds=3600,
                            netCashCopper=10,
                            xp=19000,
                            xpMax=20000,
                            level=22,
                        )
                    ]
                ),
            )
            active = json.loads(path.read_text(encoding="utf-8"))["telemetry"]["characters"]["id:Player-1"]["active"]
            self.assertEqual(active["xp"], {"incomplete": True})
            self.assertEqual(active["xpPerHour"], {"unavailable": "insufficient_coverage"})
            self.assertNotIn("exact", active["xp"])

    def test_price_coverage_uses_capture_time_and_counts(self) -> None:
        snapshot = {"prices": {"cachedAt": "2026-11-01T00:00:00Z", "items": []}}
        patch = price_coverage_patch(snapshot, {"priced": 3, "unknownAge": 1, "stale": "nope"})
        self.assertEqual(patch["capturedAt"], "2026-11-01T00:00:00Z")
        self.assertEqual(patch["staleAfterDays"], 7)
        self.assertEqual(patch["ageState"], "known")
        self.assertEqual(patch["priced"], 3)
        self.assertEqual(patch["unknownAge"], 1)
        self.assertNotIn("stale", patch)
        self.assertNotIn("fresh", patch)
        unknown = price_coverage_patch({"prices": {"items": []}})
        self.assertEqual(unknown["ageState"], "unknown")
        self.assertNotIn("capturedAt", unknown)
        self.assertEqual(price_coverage_patch({}), {})

    def test_corrupt_history_reloads_empty_and_temp_file_is_ignored(self) -> None:
        snapshot = {
            "capturedAt": "2026-11-13T12:00:00Z",
            "trigger": "slash",
            "character": {"money": 15, "level": 1, "xp": 0, "xpMax": 10},
            "location": {"zone": "Stormwind City"},
        }
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            path.write_text("not-json", encoding="utf-8")
            with patch("sys.stderr", StringIO()):
                body = record_snapshot(path, snapshot)
            self.assertEqual(body["points"][0]["money"], 15)
            set_asides = list(path.parent.glob("history.json.unreadable-*"))
            self.assertEqual(len(set_asides), 1)
            self.assertEqual(set_asides[0].read_text(encoding="utf-8"), "not-json")
            sibling = path.with_name(".history.json.tmp")
            sibling.write_text('{"points":[{"money":1}]}', encoding="utf-8")
            again = record_snapshot(path, snapshot)
            self.assertEqual(len(again["points"]), 1)
            self.assertEqual(again["points"][0]["money"], 15)
            self.assertTrue(sibling.is_file())
            self.assertEqual(list(path.parent.glob("history.json.unreadable-*")), set_asides)

    def test_opaque_telemetry_is_not_overwritten_by_v1_records(self) -> None:
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(
                encode_snapshot(
                    {
                        "schemaVersion": 1,
                        "points": [],
                        "sessions": [],
                        "wealth": [],
                        "telemetry": {"schemaVersion": 2, "marker": "keep"},
                    }
                ),
                encoding="utf-8",
            )
            commit_saved(path, _saved([_row(1, moneyCopper=4)]))
            body = json.loads(path.read_text(encoding="utf-8"))
            self.assertEqual(body["telemetry"], {"schemaVersion": 2, "marker": "keep"})
            self.assertEqual(list(path.parent.glob("history.json.unreadable-*")), [])

    def test_valid_history_keeps_appending_without_set_aside(self) -> None:
        text = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        later = text.replace("2026-11-13T12:00:00Z", "2026-11-13T12:00:05Z")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            first = ingest_text(text, out, NullPublisher())
            second = ingest_text(later, out, NullPublisher())
            self.assertEqual(first.status, "emitted")
            self.assertEqual(second.status, "emitted")
            body = json.loads((out / "history.json").read_text(encoding="utf-8"))
            self.assertEqual(len(body["points"]), 2)
            self.assertEqual(list(out.glob("history.json.unreadable-*")), [])

    def test_character_cap_prefers_a_character_absent_from_the_batch(self) -> None:
        first = [
            _row(
                1,
                character={"kind": "id", "token": f"Player-{i}"},
                observedAt=f"2026-11-15T00:{i:02d}:00Z",
                sessionId=f"sess-{i}",
            )
            for i in range(1, 11)
        ]
        second = [
            _row(1, character={"kind": "id", "token": "Player-1"}, observedAt="2026-11-15T00:01:00Z"),
            _row(
                1,
                character={"kind": "id", "token": "Player-11"},
                observedAt="2026-11-15T00:11:00Z",
                sessionId="sess-11",
            ),
        ]
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            commit_saved(path, _saved(first))
            commit_saved(path, _saved(second))
            characters = json.loads(path.read_text(encoding="utf-8"))["telemetry"]["characters"]
            self.assertEqual(len(characters), 10)
            self.assertIn("id:Player-1", characters)
            self.assertIn("id:Player-11", characters)
            self.assertNotIn("id:Player-2", characters)

    def test_rejected_root_batch_still_applies_snapshot_records(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["telemetry"] = {"schemaVersion": 9, "records": []}
        raw["latest"]["session"] = {
            "character": {"kind": "id", "token": "Player-4"},
            "generation": 1,
            "sequence": 1,
            "sessionId": "sess-4",
            "role": "sample",
            "moneyCopper": 12,
        }
        db = validate_db(raw)
        self.assertIsNone(db["telemetry"])
        self.assertEqual(db["telemetryError"]["reason"], "unsupported_version")
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            commit_saved(path, db)
            body = json.loads(path.read_text(encoding="utf-8"))
            self.assertEqual(body["telemetry"]["error"]["reason"], "unsupported_version")
            self.assertEqual(body["telemetry"]["characters"]["id:Player-4"]["samples"][0]["moneyCopper"], 12)
            self.assertEqual(len(body["points"]), 1)


if __name__ == "__main__":
    unittest.main()
