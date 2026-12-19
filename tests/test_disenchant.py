from __future__ import annotations

import json
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Any

from companion.history import DISENCHANT_SCHEMA_VERSION, prepare_saved, project_latest
from companion.lua import lua_to_jsonable, parse_savedvariables
from companion.output import write_snapshot
from companion.schema import parse_snapshot_disenchant, validate_db

FIXTURES = Path(__file__).parent / "fixtures"


def load_db(name: str) -> dict:
    text = (FIXTURES / name).read_text(encoding="utf-8")
    return lua_to_jsonable(parse_savedvariables(text))


def _disenchant_section(**overrides: Any) -> dict[str, Any]:
    body: dict[str, Any] = {
        "schemaVersion": DISENCHANT_SCHEMA_VERSION,
        "tableVersion": "1",
        "tableStatus": "unvalidated",
        "tableValidated": False,
        "blockedReason": "yield_table_unvalidated",
        "itemCount": 4,
        "readyCount": 3,
        "pendingCount": 1,
        "failedCount": 0,
        "candidateCount": 2,
        "blockedCount": 1,
        "coveredCount": 0,
        "enchantingSkill": 75,
        "enchantingSkillMax": 300,
        "enchantingPresent": True,
        "disenchantKnown": True,
        "client": {"buildVersion": "1.60.1", "interface": 16001},
        "ruleset": "pvp",
        "apis": [
            {"name": "GetItemInfo", "present": True, "extra": 4},
            {"name": "C_Item.RequestLoadItemDataByID", "present": True},
        ],
        "unavailable": [],
        "items": [
            {
                "itemId": 11111,
                "quality": 2,
                "itemLevel": 20,
                "classID": 4,
                "bound": True,
                "location": "equipped:HEADSLOT",
                "ready": True,
                "eligibility": "candidate",
                "reason": "no_coverage",
                "yieldStatus": "no_coverage",
            },
            {
                "itemId": 2589,
                "quality": 1,
                "itemLevel": 5,
                "classID": 7,
                "bound": False,
                "location": "bag:Backpack",
                "ready": True,
                "eligibility": "blocked",
                "reason": "ineligible_quality",
            },
        ],
    }
    body.update(overrides)
    return body


class SnapshotDisenchantContractTests(unittest.TestCase):
    def test_lua_counts_are_copied(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["disenchant"] = _disenchant_section()
        db = validate_db(raw)
        section = db["snapshotDisenchant"]
        assert section is not None
        self.assertEqual(section["schemaVersion"], 1)
        self.assertEqual(section["itemCount"], 4)
        self.assertEqual(section["readyCount"], 3)
        self.assertEqual(section["pendingCount"], 1)
        self.assertEqual(section["candidateCount"], 2)
        self.assertEqual(section["coveredCount"], 0)
        self.assertEqual(section["tableStatus"], "unvalidated")
        self.assertFalse(section["tableValidated"])
        self.assertEqual(section["items"][0]["itemId"], 11111)
        self.assertEqual(section["items"][0]["itemLevel"], 20)

    def test_watcher_does_not_recompute_counts(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["disenchant"] = _disenchant_section(
            itemCount=9,
            readyCount=1,
            pendingCount=1,
            failedCount=1,
            candidateCount=0,
            coveredCount=0,
        )
        section = validate_db(raw)["snapshotDisenchant"]
        assert section is not None
        self.assertEqual(section["itemCount"], 9)
        self.assertEqual(section["readyCount"], 1)
        self.assertNotEqual(
            section["readyCount"] + section["pendingCount"] + section["failedCount"],
            section["itemCount"],
        )

    def test_unsupported_version_is_omitted(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["disenchant"] = _disenchant_section(schemaVersion=2)
        db = validate_db(raw)
        self.assertIsNone(db["snapshotDisenchant"])
        self.assertEqual(db["latest"]["trigger"], "logout")

    def test_invalid_disenchant_is_omitted(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["disenchant"] = ["nope"]
        db = validate_db(raw)
        self.assertIsNone(db["snapshotDisenchant"])
        self.assertEqual(db["latest"]["character"]["name"], "Richard")

    def test_names_and_guids_are_stripped(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["disenchant"] = _disenchant_section(
            items=[
                {
                    "itemId": 11111,
                    "name": "Test Helm",
                    "link": "item:11111",
                    "guid": "Item-1-00000001",
                    "token": "secret-token",
                    "quality": 2,
                    "ready": True,
                }
            ]
        )
        row = validate_db(raw)["snapshotDisenchant"]["items"][0]
        self.assertEqual(row["itemId"], 11111)
        self.assertNotIn("name", row)
        self.assertNotIn("link", row)
        self.assertNotIn("guid", row)
        self.assertNotIn("token", row)

    def test_published_latest_keeps_lua_totals(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["disenchant"] = _disenchant_section()
        db = validate_db(raw)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            commit, _payload = prepare_saved(out / "history.json", db)
            projected = project_latest(db["latest"], commit)
            self.assertTrue(write_snapshot(out, projected))
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertEqual(latest["disenchant"]["itemCount"], 4)
            self.assertEqual(latest["disenchant"]["coveredCount"], 0)
            self.assertEqual(latest["disenchant"]["tableStatus"], "unvalidated")
            self.assertNotIn("name", latest["disenchant"]["items"][0])

    def test_parse_snapshot_disenchant_rejects_wrong_version(self) -> None:
        self.assertIsNone(parse_snapshot_disenchant({"schemaVersion": 2, "itemCount": 1}))
        self.assertIsNone(parse_snapshot_disenchant("nope"))
