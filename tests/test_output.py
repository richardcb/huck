from __future__ import annotations

import json
import unittest
from io import StringIO
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Mapping
from unittest.mock import patch

from companion.ingest import ingest_text
from companion.lua import lua_to_jsonable, parse_savedvariables
from companion.output import write_snapshot
from companion.publish import NullPublisher
from companion.schema import validate_db, validate_snapshot

FIXTURES = Path(__file__).parent / "fixtures"
ACCOUNT = "12345678#1"


def snapshot_from(name: str) -> dict:
    text = (FIXTURES / name).read_text(encoding="utf-8")
    db = validate_db(lua_to_jsonable(parse_savedvariables(text)))
    assert db["latest"] is not None
    return db["latest"]


class OutputTests(unittest.TestCase):
    def test_write_latest_and_rotation(self) -> None:
        snap = snapshot_from("valid-v1.lua")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            self.assertTrue(write_snapshot(out, snap))
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertEqual(latest["character"]["name"], "Richard")
            rotated = list((out / "snapshots").glob("*.json"))
            self.assertEqual(len(rotated), 1)
            self.assertFalse(write_snapshot(out, snap))
            self.assertEqual(len(list((out / "snapshots").glob("*.json"))), 1)

    def test_captured_at_change_rotates(self) -> None:
        snap = snapshot_from("valid-v1.lua")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            write_snapshot(out, snap)
            other = dict(snap)
            other["capturedAt"] = "2026-11-13T12:05:00Z"
            self.assertTrue(write_snapshot(out, other))
            self.assertEqual(len(list((out / "snapshots").glob("*.json"))), 2)
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertEqual(latest["capturedAt"], "2026-11-13T12:05:00Z")

    def test_same_captured_at_different_content_emits(self) -> None:
        snap = snapshot_from("valid-v1.lua")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            write_snapshot(out, snap)
            other = dict(snap)
            character = dict(snap["character"])
            character["xp"] = 101
            other["character"] = character
            self.assertTrue(write_snapshot(out, other))
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertEqual(latest["character"]["xp"], 101)

    def test_keeps_ten_rotated_files(self) -> None:
        snap = snapshot_from("valid-v1.lua")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            for i in range(12):
                row = dict(snap)
                row["capturedAt"] = f"2026-11-13T12:{i:02d}:00Z"
                write_snapshot(out, row)
            self.assertEqual(len(list((out / "snapshots").glob("*.json"))), 10)
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertEqual(latest["capturedAt"], "2026-11-13T12:11:00Z")

    def test_ingest_strips_account_and_paths(self) -> None:
        text = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            wow = Path(tmp) / "World of Warcraft"
            src = (
                wow
                / "_forever_"
                / "WTF"
                / "Account"
                / ACCOUNT
                / "SavedVariables"
                / "Huck.lua"
            )
            src.parent.mkdir(parents=True)
            src.write_text(text, encoding="utf-8")
            out = Path(tmp) / "out"
            result = ingest_text(src.read_text(encoding="utf-8"), out, NullPublisher())
            self.assertEqual(result.status, "emitted")
            payload = (out / "latest.json").read_text(encoding="utf-8")
            history = json.loads((out / "history.json").read_text(encoding="utf-8"))
            self.assertEqual(history["points"][0]["gold"], 12345)
            self.assertEqual(history["wealth"][0]["total"], 12345)
            self.assertNotIn(ACCOUNT, payload)
            self.assertNotIn(str(src), payload)
            self.assertNotIn("World of Warcraft", payload)
            self.assertNotIn(str(wow), payload)
            self.assertIn('"name": "Richard"', payload)

    def test_publisher_exception_does_not_block_local_write(self) -> None:
        text = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")

        class BoomPublisher:
            def publish(self, bundle: Mapping[str, str]) -> None:
                raise RuntimeError("publisher exploded")

            def tick(self) -> None:
                return

            def close(self) -> None:
                return

        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            with patch("sys.stderr", StringIO()):
                result = ingest_text(text, out, BoomPublisher())
            self.assertEqual(result.status, "emitted")
            self.assertTrue((out / "latest.json").is_file())

    def test_publisher_runs_only_when_a_new_snapshot_is_written(self) -> None:
        text = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")

        class RecordingPublisher:
            def __init__(self) -> None:
                self.seen: list[dict[str, str]] = []

            def publish(self, bundle: Mapping[str, str]) -> None:
                self.seen.append(dict(bundle))

            def tick(self) -> None:
                return

            def close(self) -> None:
                return

        extra = """["telemetry"] = {
["schemaVersion"] = 1,
["records"] = {
{
["character"] = { ["kind"] = "fallback", ["token"] = "Everlook|Richard|pvp" },
["generation"] = 1,
["sequence"] = 1,
["sessionId"] = "sess-1",
["role"] = "summary",
["close"] = "logout",
["sessionSeconds"] = 10,
["netCashCopper"] = 1,
["xpGained"] = 1,
["coverageSufficient"] = true,
},
},
},
["lastError"] = nil,"""
        text = text.replace('["lastError"] = nil,', extra, 1)
        recorder = RecordingPublisher()
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            first = ingest_text(text, out, recorder)
            second = ingest_text(text, out, recorder)
            self.assertEqual(first.status, "emitted")
            self.assertEqual(second.status, "unchanged")
            self.assertEqual(len(recorder.seen), 1)
            latest = json.loads(recorder.seen[0]["latest.json"])
            self.assertEqual(latest["trigger"], "logout")
            self.assertEqual(set(recorder.seen[0]), {
                "latest.json",
                "history.json",
                "brief.json",
                "brief.md",
                "debrief.md",
                "journal.md",
                "COACH.md",
                "brief.schema.json",
            })

    def test_ingest_sparse_reload_writes_prices_and_wealth(self) -> None:
        text = (FIXTURES / "sparse-equipment.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            result = ingest_text(text, out, NullPublisher())
            self.assertEqual(result.status, "emitted")
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            history = json.loads((out / "history.json").read_text(encoding="utf-8"))
            self.assertEqual(latest["trigger"], "reload")
            self.assertEqual(latest["equipment"][0]["itemId"], 11111)
            self.assertEqual(latest["equipment"][1]["slot"], 16)
            self.assertEqual(latest["prices"]["items"][0]["unitPrice"], 1234)
            self.assertEqual(latest["wealth"]["gold"], 12345)
            self.assertEqual(latest["wealth"]["total"], 37175)
            self.assertEqual(latest["wealth"]["equipment"]["boundCount"], 2)
            self.assertEqual(history["points"][0]["gold"], 12345)
            self.assertEqual(history["points"][0]["total"], 37175)
            self.assertEqual(history["wealth"][0]["gold"], 12345)
            self.assertEqual(history["wealth"][0]["total"], 37175)

    def test_ingest_publishes_coverage_without_price_rows(self) -> None:
        from companion.history import prepare_saved, project_latest

        raw = lua_to_jsonable(parse_savedvariables((FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")))
        raw["latest"].pop("prices", None)
        raw["latest"]["priceCoverage"] = {
            "staleAfterDays": 7,
            "cap": 250,
            "providerPresent": False,
            "queried": 0,
            "priced": 0,
            "unpriced": 3,
            "stale": 0,
            "unknownAge": 0,
            "owned": 3,
        }
        db = validate_db(raw)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            commit, _payload = prepare_saved(out / "history.json", db)
            projected = project_latest(db["latest"], commit)
            self.assertTrue(write_snapshot(out, projected))
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertNotIn("prices", latest)
            self.assertEqual(latest["priceCoverage"]["unpriced"], 3)
            self.assertEqual(latest["priceCoverage"]["providerPresent"], False)
            self.assertEqual(latest["priceCoverage"]["staleAfterDays"], 7)
            self.assertEqual(latest["priceCoverage"]["ageState"], "unknown")

    def test_ingest_copies_lua_professions_without_regrouping(self) -> None:
        from companion.history import prepare_saved, project_latest

        raw = lua_to_jsonable(parse_savedvariables((FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")))
        raw["latest"]["professions"] = {
            "primary": [
                {
                    "name": "Enchanting",
                    "skillId": 333,
                    "group": "primary",
                    "rank": 300,
                    "maxRank": 300,
                    "recipeCount": 2,
                    "scanned": True,
                    "cachedServerTime": 1700000000,
                }
            ],
            "secondary": [],
            "recipeCount": 2,
            "otherRecipeCount": 1,
            "scanned": 1,
            "unscanned": 0,
        }
        db = validate_db(raw)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            commit, _payload = prepare_saved(out / "history.json", db)
            projected = project_latest(db["latest"], commit)
            self.assertTrue(write_snapshot(out, projected))
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertEqual(latest["professions"]["recipeCount"], 2)
            self.assertEqual(latest["professions"]["otherRecipeCount"], 1)
            self.assertEqual(latest["professions"]["primary"][0]["recipeCount"], 2)
            self.assertEqual(latest["skills"][0]["name"], "Lockpicking")
            self.assertEqual(len(latest["professions"]["primary"]), 1)
            self.assertEqual(latest["professions"]["primary"][0]["skillId"], 333)

    def test_ingest_copies_lua_character_progress_without_recomputing(self) -> None:
        from companion.history import prepare_saved, project_latest

        raw = lua_to_jsonable(parse_savedvariables((FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")))
        raw["latest"]["characterProgress"] = {
            "reputations": {
                "factions": [
                    {
                        "kind": "faction",
                        "name": "Stormwind",
                        "standing": 3000,
                        "min": 3000,
                        "max": 9000,
                        "current": 0,
                        "span": 6000,
                        "fill": 0.25,
                        "barValid": True,
                    }
                ],
                "captured": 1,
                "truncated": False,
                "cap": 400,
            },
            "quests": {
                "questLog": [
                    {
                        "title": "The First Quest",
                        "have": 7,
                        "need": 10,
                        "fill": 0.7,
                        "barValid": True,
                        "complete": False,
                    }
                ],
                "activeCount": 1,
                "completedCount": 1284,
                "storedCount": 1284,
                "truncated": False,
                "cap": 4000,
                "missingCompleted": False,
            },
        }
        db = validate_db(raw)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            commit, _payload = prepare_saved(out / "history.json", db)
            projected = project_latest(db["latest"], commit)
            self.assertTrue(write_snapshot(out, projected))
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertEqual(latest["characterProgress"]["reputations"]["factions"][0]["fill"], 0.25)
            self.assertEqual(latest["characterProgress"]["quests"]["questLog"][0]["fill"], 0.7)
            self.assertEqual(latest["characterProgress"]["quests"]["completedCount"], 1284)
            self.assertEqual(latest["characterProgress"]["reputations"]["factions"][0]["current"], 0)

    def test_ingest_copies_lua_ledger_view_without_recomputing(self) -> None:
        from companion.history import prepare_saved, project_latest

        raw = lua_to_jsonable(parse_savedvariables((FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")))
        raw["latest"]["ledgerView"] = {
            "schemaVersion": 1,
            "detailCap": 200,
            "session": {
                "filter": "session",
                "incomeCopper": 250,
                "spendCopper": -75,
                "netCopper": 175,
                "attributedCopper": 250,
                "unknownCopper": -75,
                "reconciled": True,
                "sources": [
                    {
                        "key": "loot",
                        "label": "Loot",
                        "inCopper": 250,
                        "outCopper": 0,
                        "netCopper": 250,
                    }
                ],
                "details": [{"source": "loot", "copper": 250, "confidence": "high"}],
            },
            "retained": {
                "filter": "retained",
                "incomeCopper": 250,
                "spendCopper": -75,
                "netCopper": 175,
                "sources": [],
                "details": [],
            },
        }
        db = validate_db(raw)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            commit, _payload = prepare_saved(out / "history.json", db)
            projected = project_latest(db["latest"], commit)
            self.assertTrue(write_snapshot(out, projected))
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertEqual(latest["ledgerView"]["session"]["incomeCopper"], 250)
            self.assertEqual(latest["ledgerView"]["session"]["spendCopper"], -75)
            self.assertEqual(latest["ledgerView"]["session"]["netCopper"], 175)
            self.assertEqual(latest["ledgerView"]["session"]["reconciled"], True)
            self.assertEqual(latest["ledgerView"]["session"]["sources"][0]["netCopper"], 250)
            self.assertEqual(latest["ledgerView"]["retained"]["filter"], "retained")

    def test_ingest_preserves_partial_ledger_totals_and_empty_arrays(self) -> None:
        from companion.history import prepare_saved, project_latest

        raw = lua_to_jsonable(parse_savedvariables((FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")))
        raw["latest"]["ledger"] = {
            "schemaVersion": 1,
            "observedDeltaCopper": 900,
            "attributedCopper": 900,
            "unknownCopper": 0,
            "complete": True,
            "truncated": True,
            "gap": False,
            "records": [
                {"sequence": 1, "copper": 100, "source": "loot", "confidence": "high"},
                {"sequence": 2, "copper": 50, "source": "quest", "confidence": "high"},
            ],
        }
        raw["latest"]["ledgerView"] = {
            "schemaVersion": 1,
            "detailCap": 200,
            "session": {
                "filter": "session",
                "incomeCopper": 5200,
                "spendCopper": -5000,
                "netCopper": 200,
                "attributedCopper": 0,
                "unknownCopper": 200,
                "unknownSpendCopper": -5000,
                "reconciled": False,
                "partial": True,
                "truncated": True,
                "gap": False,
                "missingBaseline": False,
                "cashEndpoint": "ok",
                "status": "partial",
                "sources": {
                    "1": {
                        "key": "unknown",
                        "label": "Unknown",
                        "inCopper": 5200,
                        "outCopper": -5000,
                        "netCopper": 200,
                    }
                },
                "details": [
                    {"source": "unknown", "copper": 1, "confidence": "unknown"},
                ],
            },
            "retained": {
                "filter": "retained",
                "incomeCopper": 5200,
                "spendCopper": -5000,
                "netCopper": 200,
                "reconciled": False,
                "partial": True,
                "status": "Retained period",
                "cashEndpoint": "retained",
                "sources": {},
                "details": {},
            },
        }
        db = validate_db(raw)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            commit, _payload = prepare_saved(out / "history.json", db)
            projected = project_latest(db["latest"], commit)
            self.assertTrue(write_snapshot(out, projected))
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            session = latest["ledgerView"]["session"]
            retained = latest["ledgerView"]["retained"]
            self.assertEqual(session["incomeCopper"], 5200)
            self.assertEqual(session["spendCopper"], -5000)
            self.assertEqual(session["netCopper"], 200)
            self.assertEqual(session["unknownSpendCopper"], -5000)
            self.assertEqual(session["reconciled"], False)
            self.assertEqual(session["partial"], True)
            self.assertEqual(session["sources"][0]["inCopper"], 5200)
            self.assertEqual(session["sources"][0]["outCopper"], -5000)
            self.assertEqual(session["details"][0]["copper"], 1)
            self.assertNotEqual(sum(row["copper"] for row in session["details"]), session["netCopper"])
            self.assertEqual(retained["incomeCopper"], 5200)
            self.assertEqual(retained["netCopper"], 200)
            self.assertEqual(retained["reconciled"], False)
            self.assertEqual(retained["status"], "Retained period")
            self.assertEqual(retained["sources"], [])
            self.assertEqual(retained["details"], [])
            self.assertIsInstance(session["sources"], list)
            self.assertIsInstance(session["details"], list)
            self.assertEqual(latest["ledger"]["observedDeltaCopper"], 900)
            self.assertEqual(latest["ledger"]["truncated"], True)
            self.assertEqual(len(latest["ledger"]["records"]), 2)

    def test_ingest_copies_lua_advice_without_recomputing(self) -> None:
        from companion.history import prepare_saved, project_latest

        raw = lua_to_jsonable(parse_savedvariables((FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")))
        raw["latest"]["advice"] = {
            "schemaVersion": 1,
            "providerPresent": True,
            "tableVersion": "1",
            "tableStatus": "unvalidated",
            "blockedReason": "yield_table_unvalidated",
            "ahCut": 5,
            "staleAfterDays": 7,
            "counts": {"all": 1, "disenchant": 0, "ah": 1, "vendor": 0, "keep": 0},
            "totals": {
                "disenchantCopper": 0,
                "ahCopper": 23440,
                "vendorCopper": 0,
                "followCopper": 23440,
            },
            "actionCount": 1,
            "truncated": False,
            "assumptions": "Assumptions: 5% AH cut, deposit ignored",
            "items": [
                {
                    "itemId": 2589,
                    "name": "Linen Cloth",
                    "verdict": "ah",
                    "ahNetCopper": 23440,
                    "followCopper": 23440,
                    "reasons": ["AH beats vendor and DE"],
                }
            ],
        }
        db = validate_db(raw)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            commit, _payload = prepare_saved(out / "history.json", db)
            projected = project_latest(db["latest"], commit)
            self.assertTrue(write_snapshot(out, projected))
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertEqual(latest["advice"]["totals"]["followCopper"], 23440)
            self.assertEqual(latest["advice"]["items"][0]["verdict"], "ah")
            self.assertEqual(latest["advice"]["items"][0]["ahNetCopper"], 23440)
            self.assertEqual(
                latest["advice"]["items"][0]["reasons"][0],
                "AH beats vendor and DE",
            )

    def test_ingest_keeps_advice_price_age_and_cache_flags(self) -> None:
        from companion.history import prepare_saved, project_latest

        raw = lua_to_jsonable(parse_savedvariables((FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")))
        raw["latest"]["advice"] = {
            "schemaVersion": 1,
            "providerPresent": True,
            "tableVersion": "1",
            "tableStatus": "unvalidated",
            "counts": {"all": 2, "disenchant": 0, "ah": 1, "vendor": 0, "keep": 1},
            "totals": {"disenchantCopper": 0, "ahCopper": 100, "vendorCopper": 0, "followCopper": 100},
            "actionCount": 1,
            "truncated": False,
            "items": [
                {
                    "itemId": 2589,
                    "name": "Linen Cloth",
                    "verdict": "ah",
                    "priceState": "fresh",
                    "priceAgeDays": 0.5,
                    "fromCache": False,
                    "priceFromCache": True,
                    "reasons": ["AH beats vendor"],
                },
                {
                    "itemId": 2592,
                    "name": "Wool Cloth",
                    "verdict": "keep",
                    "priceState": "missing",
                    "fromCache": True,
                    "reasons": ["no quote"],
                },
            ],
        }
        db = validate_db(raw)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            commit, _payload = prepare_saved(out / "history.json", db)
            projected = project_latest(db["latest"], commit)
            self.assertTrue(write_snapshot(out, projected))
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            linen = latest["advice"]["items"][0]
            wool = latest["advice"]["items"][1]
            self.assertEqual(linen["verdict"], "ah")
            self.assertEqual(linen["priceAgeDays"], 0.5)
            self.assertEqual(linen["fromCache"], False)
            self.assertEqual(linen["priceFromCache"], True)
            self.assertEqual(wool["verdict"], "keep")
            self.assertEqual(wool["fromCache"], True)
            self.assertNotIn("priceAgeDays", wool)
            self.assertNotIn("priceFromCache", wool)

    def test_old_advice_without_price_metadata_still_ingests(self) -> None:
        from companion.history import prepare_saved, project_latest

        raw = lua_to_jsonable(parse_savedvariables((FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")))
        raw["latest"]["advice"] = {
            "schemaVersion": 1,
            "items": [{"itemId": 2589, "name": "Linen Cloth", "verdict": "keep", "reasons": []}],
        }
        db = validate_db(raw)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            commit, _payload = prepare_saved(out / "history.json", db)
            projected = project_latest(db["latest"], commit)
            self.assertTrue(write_snapshot(out, projected))
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertEqual(latest["advice"]["items"][0]["verdict"], "keep")
            self.assertNotIn("priceAgeDays", latest["advice"]["items"][0])
            self.assertNotIn("priceFromCache", latest["advice"]["items"][0])

    def test_ingest_keeps_cached_section_fields(self) -> None:
        raw = lua_to_jsonable(parse_savedvariables((FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")))
        latest = raw["latest"]
        latest["character"]["fromCache"] = True
        latest["character"]["cachedAt"] = "2026-11-14T07:03:58Z"
        latest["character"]["cachedServerTime"] = 1700000100
        latest["bags"]["fromCache"] = True
        latest["talents"]["fromCache"] = True
        latest["cachedSections"] = [
            {
                "section": "equipment",
                "fromCache": True,
                "cachedAt": "2026-11-14T07:03:58Z",
                "cachedServerTime": 1700000100,
            }
        ]
        snapshot = validate_snapshot(latest)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            self.assertTrue(write_snapshot(out, snapshot))
            payload = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertTrue(payload["character"]["fromCache"])
            self.assertEqual(payload["character"]["cachedAt"], "2026-11-14T07:03:58Z")
            self.assertTrue(payload["bags"]["fromCache"])
            self.assertTrue(payload["talents"]["fromCache"])
            self.assertEqual(payload["equipment"][0]["itemId"], 11111)
            self.assertEqual(payload["cachedSections"][0]["section"], "equipment")
            self.assertTrue(payload["cachedSections"][0]["fromCache"])

    def test_ingest_copies_lua_item_metadata_without_recomputing_skill(self) -> None:
        from companion.history import prepare_saved, project_latest

        raw = lua_to_jsonable(parse_savedvariables((FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")))
        bag = raw["latest"]["bags"]["items"][0]
        bag["itemLevel"] = 21
        bag["requiredSkill"] = 99
        bag["classID"] = 4
        bag["ready"] = True
        raw["latest"]["equipment"][0]["itemLevel"] = 20
        raw["latest"]["equipment"][0]["requiredSkill"] = 1
        raw["latest"]["equipment"][0]["classID"] = 4
        raw["latest"]["equipment"][0]["ready"] = True
        db = validate_db(raw)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            commit, _payload = prepare_saved(out / "history.json", db)
            projected = project_latest(db["latest"], commit)
            self.assertTrue(write_snapshot(out, projected))
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertEqual(latest["bags"]["items"][0]["itemLevel"], 21)
            self.assertEqual(latest["bags"]["items"][0]["requiredSkill"], 99)
            self.assertEqual(latest["bags"]["items"][0]["classID"], 4)
            self.assertTrue(latest["bags"]["items"][0]["ready"])
            self.assertEqual(latest["equipment"][0]["requiredSkill"], 1)


if __name__ == "__main__":
    unittest.main()
