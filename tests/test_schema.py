from __future__ import annotations

import unittest
from pathlib import Path

from companion import ADDON_NAME
from companion.legacy import LEGACY_ADDON_NAME
from companion.lua import lua_to_jsonable, parse_savedvariables
from companion.schema import SchemaError, SchemaVersionError, validate_db, validate_snapshot

FIXTURES = Path(__file__).parent / "fixtures"


def load_db(name: str) -> dict:
    text = (FIXTURES / name).read_text(encoding="utf-8")
    return lua_to_jsonable(parse_savedvariables(text))


class SchemaTests(unittest.TestCase):
    def test_valid_v1(self) -> None:
        db = validate_db(load_db("valid-v1.lua"))
        self.assertEqual(db["schemaVersion"], 1)
        latest = db["latest"]
        assert latest is not None
        self.assertEqual(latest["schemaVersion"], 1)
        self.assertEqual(latest["addon"], ADDON_NAME)
        self.assertEqual(latest["equipment"][0]["itemId"], 11111)
        self.assertEqual(latest["bags"]["items"][0]["itemId"], 2589)
        self.assertEqual(db["history"][0]["trigger"], "logout")
        self.assertEqual(db["history"][0]["equipment"], [])
        self.assertEqual(db["history"][0]["skills"], [])

    def test_root_schema_v2_fails_loudly(self) -> None:
        raw = load_db("schema-v2.lua")
        with self.assertRaises(SchemaVersionError) as ctx:
            validate_db(raw)
        message = str(ctx.exception)
        self.assertIn("schemaVersion", message)
        self.assertIn("2", message)
        self.assertIn("v1", message)

    def test_snapshot_schema_v2_fails_loudly(self) -> None:
        raw = load_db("snapshot-v2.lua")
        with self.assertRaises(SchemaVersionError) as ctx:
            validate_db(raw)
        self.assertIn("snapshot schemaVersion 2", str(ctx.exception))

    def test_missing_schema_version_fails_loudly(self) -> None:
        raw = load_db("missing-version.lua")
        with self.assertRaises(SchemaVersionError) as ctx:
            validate_db(raw)
        self.assertIn("schemaVersion", str(ctx.exception))

    def test_empty_latest_is_allowed(self) -> None:
        db = validate_db(load_db("empty-latest.lua"))
        self.assertIsNone(db["latest"])
        self.assertEqual(db["history"], [])

    def test_bool_true_is_not_schema_v1(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["schemaVersion"] = True
        with self.assertRaises(SchemaVersionError):
            validate_db(raw)

    def test_empty_nested_arrays_become_lists(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["quests"][0]["objectives"] = {}
        raw["latest"]["talents"]["combat"]["nodes"] = {}
        raw["latest"]["talents"]["combat"]["trees"][0]["currency"] = {}
        raw["history"][0]["equipment"] = {}
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertEqual(latest["quests"][0]["objectives"], [])
        self.assertEqual(latest["talents"]["combat"]["nodes"], [])
        self.assertEqual(latest["talents"]["combat"]["trees"][0]["currency"], [])
        self.assertEqual(db["history"][0]["equipment"], [])
        self.assertIsInstance(latest["bags"]["bagSlotCounts"], dict)

    def test_cached_section_fields_are_kept(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["character"]["fromCache"] = True
        raw["latest"]["character"]["cachedAt"] = "2026-11-14T07:03:58Z"
        raw["latest"]["character"]["cachedServerTime"] = 1700000100
        raw["latest"]["bags"]["fromCache"] = True
        raw["latest"]["bags"]["cachedAt"] = "2026-11-14T07:03:58Z"
        raw["latest"]["bags"]["cachedServerTime"] = 1700000100
        raw["latest"]["talents"]["fromCache"] = True
        raw["latest"]["talents"]["cachedAt"] = "2026-11-14T07:03:58Z"
        raw["latest"]["talents"]["cachedServerTime"] = 1700000100
        raw["latest"]["cachedSections"] = [
            {
                "section": "equipment",
                "fromCache": True,
                "cachedAt": "2026-11-14T07:03:58Z",
                "cachedServerTime": 1700000100,
            },
            {
                "section": "skills",
                "fromCache": True,
                "cachedAt": "2026-11-14T07:03:58Z",
                "cachedServerTime": 1700000100,
            },
            {
                "section": "quests",
                "fromCache": True,
                "cachedAt": "2026-11-14T07:03:58Z",
                "cachedServerTime": 1700000100,
            },
        ]
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertTrue(latest["character"]["fromCache"])
        self.assertEqual(latest["character"]["cachedAt"], "2026-11-14T07:03:58Z")
        self.assertEqual(latest["character"]["cachedServerTime"], 1700000100)
        self.assertTrue(latest["bags"]["fromCache"])
        self.assertTrue(latest["talents"]["fromCache"])
        self.assertEqual(latest["equipment"][0]["itemId"], 11111)
        self.assertEqual(latest["cachedSections"][0]["section"], "equipment")
        self.assertTrue(latest["cachedSections"][0]["fromCache"])
        self.assertEqual(latest["cachedSections"][1]["section"], "skills")
        self.assertEqual(latest["cachedSections"][2]["section"], "quests")

    def test_empty_cached_sections_become_list(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["cachedSections"] = {}
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertEqual(latest["cachedSections"], [])

    def test_unknown_trigger_fails(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["trigger"] = "whisper"
        with self.assertRaises(SchemaError) as ctx:
            validate_db(raw)
        self.assertIn("trigger", str(ctx.exception))

    def test_trade_skill_trigger_is_allowed(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["trigger"] = "trade_skill"
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertEqual(latest["trigger"], "trade_skill")

    def test_optional_recipe_and_completed_quest_sections(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["recipes"] = {
            "scanned": True,
            "fromCache": False,
            "openAtScan": True,
            "items": [
                {
                    "recipeId": 7418,
                    "spellId": 7418,
                    "name": "Enchant Bracer - Minor Health",
                    "profession": "Enchanting",
                }
            ],
        }
        raw["latest"]["completedQuests"] = {
            "fromCache": False,
            "ids": [6, 7, 8],
            "count": 3,
        }
        raw["latest"]["talents"]["combat"]["breakdown"] = [
            {"name": "Sinister Strike", "rank": 2, "maxRank": 3, "spellId": 1752}
        ]
        raw["latest"]["reputations"][0]["standingLabel"] = "Exalted"
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertEqual(latest["recipes"]["items"][0]["recipeId"], 7418)
        self.assertEqual(latest["completedQuests"]["ids"], [6, 7, 8])
        self.assertEqual(latest["talents"]["combat"]["breakdown"][0]["name"], "Sinister Strike")
        self.assertEqual(latest["reputations"][0]["standingLabel"], "Exalted")

    def test_missing_recipe_sections_are_allowed(self) -> None:
        raw = load_db("valid-v1.lua")
        self.assertNotIn("recipes", raw["latest"])
        self.assertNotIn("completedQuests", raw["latest"])
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertNotIn("recipes", latest)
        self.assertNotIn("completedQuests", latest)

    def test_optional_prices_and_wealth(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["prices"] = {
            "source": "Auctionator",
            "fromCache": False,
            "items": [
                {"itemId": 2589, "unitPrice": 1234, "age": 0, "vendorPrice": 13},
            ],
        }
        raw["latest"]["wealth"] = {
            "gold": 12345,
            "itemsValue": 24680,
            "boundValue": 0,
            "total": 37025,
            "priced": 1,
            "unpriced": 2,
            "equipment": {
                "value": 150,
                "priced": 2,
                "unpriced": 0,
                "boundValue": 150,
                "boundCount": 2,
            },
        }
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertEqual(latest["prices"]["items"][0]["unitPrice"], 1234)
        self.assertEqual(latest["wealth"]["total"], 37025)
        self.assertEqual(latest["wealth"]["equipment"]["boundCount"], 2)
        self.assertIsInstance(latest["equipment"], list)

    def test_keyed_equipment_dict_is_normalized(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["equipment"] = {
            "16": {"slot": 16, "itemId": 1700},
            "1": {"slot": 1, "itemId": 11111},
        }
        raw["latest"]["wealth"] = {
            "gold": 12345,
            "itemsValue": 150,
            "total": 12495,
            "equipment": {"value": 150, "boundCount": 2, "priced": 2, "unpriced": 0, "boundValue": 150},
        }
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertEqual([row["itemId"] for row in latest["equipment"]], [11111, 1700])
        self.assertEqual(latest["wealth"]["equipment"]["boundCount"], 2)

    def test_sparse_savedvariables_reload_validates(self) -> None:
        db = validate_db(load_db("sparse-equipment.lua"))
        latest = db["latest"]
        assert latest is not None
        self.assertEqual(latest["trigger"], "reload")
        self.assertEqual(latest["schemaVersion"], 1)
        self.assertEqual([row["itemId"] for row in latest["equipment"]], [11111, 1700])
        self.assertEqual(latest["bags"]["items"][0]["itemId"], 2589)
        self.assertEqual(latest["bank"]["purchasedTabIDs"], [6, 7])
        self.assertEqual(latest["skills"][0]["name"], "Lockpicking")
        self.assertEqual(latest["prices"]["items"][3]["itemId"], 6948)
        self.assertEqual(latest["wealth"]["gold"], 12345)
        self.assertEqual(latest["wealth"]["total"], 37175)
        self.assertEqual(latest["wealth"]["equipment"]["value"], 150)
        self.assertEqual(latest["wealth"]["equipment"]["boundCount"], 2)
        self.assertEqual(db["history"][0]["wealth"]["equipment"]["boundCount"], 2)

    def test_missing_prices_and_wealth_are_allowed(self) -> None:
        raw = load_db("valid-v1.lua")
        self.assertNotIn("prices", raw["latest"])
        self.assertNotIn("wealth", raw["latest"])
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertNotIn("prices", latest)
        self.assertNotIn("wealth", latest)

    def test_optional_professions_are_copied(self) -> None:
        raw = load_db("valid-v1.lua")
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
                }
            ],
            "secondary": {},
            "recipeCount": 2,
            "otherRecipeCount": 0,
            "scanned": 1,
            "unscanned": 0,
        }
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertEqual(latest["professions"]["recipeCount"], 2)
        self.assertEqual(latest["professions"]["primary"][0]["skillId"], 333)
        self.assertEqual(latest["professions"]["secondary"], [])
        self.assertEqual(latest["skills"][0]["name"], "Lockpicking")
        self.assertNotEqual(latest["professions"]["primary"][0]["skillId"], latest["skills"][0]["skillId"])

    def test_missing_professions_are_allowed(self) -> None:
        raw = load_db("valid-v1.lua")
        self.assertNotIn("professions", raw["latest"])
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertNotIn("professions", latest)

    def test_optional_character_progress_is_copied(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["characterProgress"] = {
            "reputations": {
                "factions": {
                    "1": {
                        "kind": "faction",
                        "name": "Stormwind",
                        "standing": 3000,
                        "current": 0,
                        "span": 6000,
                        "fill": 0.0,
                        "barValid": True,
                    }
                },
                "captured": 1,
                "truncated": False,
                "cap": 400,
            },
            "quests": {
                "questLog": {
                    "1": {
                        "title": "The First Quest",
                        "have": 1,
                        "need": 1,
                        "fill": 1,
                        "barValid": True,
                        "complete": True,
                    }
                },
                "activeCount": 1,
                "completedCount": 3,
                "storedCount": 3,
                "truncated": False,
                "cap": 4000,
                "missingCompleted": False,
            },
        }
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertEqual(latest["characterProgress"]["reputations"]["factions"][0]["name"], "Stormwind")
        self.assertEqual(latest["characterProgress"]["reputations"]["factions"][0]["fill"], 0.0)
        self.assertEqual(latest["characterProgress"]["quests"]["questLog"][0]["complete"], True)
        self.assertEqual(latest["characterProgress"]["quests"]["completedCount"], 3)
        self.assertEqual(latest["characterProgress"]["quests"]["cap"], 4000)

    def test_missing_character_progress_is_allowed(self) -> None:
        raw = load_db("valid-v1.lua")
        self.assertNotIn("characterProgress", raw["latest"])
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertNotIn("characterProgress", latest)

    def test_optional_ledger_view_is_copied(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["ledgerView"] = {
            "schemaVersion": 1,
            "detailCap": 200,
            "session": {
                "filter": "session",
                "incomeCopper": 250,
                "spendCopper": -75,
                "netCopper": 175,
                "reconciled": True,
                "sources": {
                    "1": {"key": "loot", "label": "Loot", "inCopper": 250, "outCopper": 0, "netCopper": 250},
                },
                "details": {
                    "1": {"source": "loot", "copper": 250, "confidence": "high"},
                },
            },
            "retained": {
                "filter": "retained",
                "incomeCopper": 250,
                "spendCopper": -75,
                "netCopper": 175,
                "sources": {},
                "details": {},
            },
        }
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertEqual(latest["ledgerView"]["session"]["incomeCopper"], 250)
        self.assertEqual(latest["ledgerView"]["session"]["spendCopper"], -75)
        self.assertEqual(latest["ledgerView"]["session"]["netCopper"], 175)
        self.assertEqual(latest["ledgerView"]["session"]["sources"][0]["key"], "loot")
        self.assertEqual(latest["ledgerView"]["session"]["details"][0]["copper"], 250)
        self.assertEqual(latest["ledgerView"]["retained"]["sources"], [])

    def test_missing_ledger_view_is_allowed(self) -> None:
        raw = load_db("valid-v1.lua")
        self.assertNotIn("ledgerView", raw["latest"])
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertNotIn("ledgerView", latest)

    def test_item_metadata_fields_are_copied_not_recomputed(self) -> None:
        raw = load_db("valid-v1.lua")
        bag = raw["latest"]["bags"]["items"][0]
        bag["itemLevel"] = 21
        bag["requiredSkill"] = 99
        bag["classID"] = 4
        bag["subclassID"] = 1
        bag["inventoryType"] = "INVTYPE_SHOULDER"
        bag["ready"] = True
        bag["failed"] = False
        raw["latest"]["equipment"][0]["itemLevel"] = 20
        raw["latest"]["equipment"][0]["requiredSkill"] = 1
        raw["latest"]["equipment"][0]["classID"] = 4
        raw["latest"]["equipment"][0]["ready"] = True
        raw["latest"]["bank"]["items"][0]["itemLevel"] = 1
        raw["latest"]["bank"]["items"][0]["requiredSkill"] = 1
        raw["latest"]["bank"]["items"][0]["ready"] = True
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        copied = latest["bags"]["items"][0]
        self.assertEqual(copied["itemLevel"], 21)
        self.assertEqual(copied["requiredSkill"], 99)
        self.assertEqual(copied["classID"], 4)
        self.assertEqual(copied["subclassID"], 1)
        self.assertEqual(copied["inventoryType"], "INVTYPE_SHOULDER")
        self.assertTrue(copied["ready"])
        self.assertFalse(copied["failed"])
        self.assertEqual(latest["equipment"][0]["requiredSkill"], 1)
        self.assertEqual(latest["bank"]["items"][0]["requiredSkill"], 1)

    def test_optional_advice_is_copied(self) -> None:
        raw = load_db("valid-v1.lua")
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
            "items": {
                "1": {
                    "itemId": 2589,
                    "name": "Linen Cloth",
                    "verdict": "ah",
                    "followCopper": 23440,
                    "reasons": {
                        "1": "AH beats vendor and DE",
                    },
                }
            },
        }
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertEqual(latest["advice"]["totals"]["followCopper"], 23440)
        self.assertEqual(latest["advice"]["counts"]["ah"], 1)
        self.assertEqual(latest["advice"]["items"][0]["verdict"], "ah")
        self.assertEqual(
            latest["advice"]["items"][0]["reasons"][0],
                "AH beats vendor and DE",
        )

    def test_optional_advice_v2_fields_round_trip(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["advice"] = {
            "schemaVersion": 1,
            "providerPresent": True,
            "tableVersion": "1",
            "tableStatus": "unvalidated",
            "blockedReason": "yield_table_unvalidated",
            "staleAfterDays": 7,
            "listingMinCopper": 1900,
            "counts": {"all": 1, "disenchant": 0, "ah": 0, "vendor": 1, "keep": 0},
            "totals": {
                "disenchantCopper": 0,
                "ahCopper": 0,
                "vendorCopper": 82,
                "followCopper": 82,
            },
            "actionCount": 1,
            "truncated": False,
            "assumptions": "Scores are estimates.",
            "items": {
                "1": {
                    "itemId": 7005,
                    "name": "Skinning Knife",
                    "location": "bags",
                    "verdict": "vendor",
                    "followCopper": 82,
                    "effortSeconds": 8,
                    "score": 615,
                    "skillCopper": 0,
                    "skillBlocked": "missing_evidence",
                    "listingMinCopper": 1900,
                    "depositCopper": 0,
                    "ahUnavailableReason": "below_listing_min",
                    "upgradeStatus": "none",
                    "reservedCount": 0,
                    "disposableCount": 1,
                    "sweepEligible": True,
                    "sellValueState": "positive",
                    "priceAgeDays": 0.5,
                    "priceFromCache": False,
                    "reasons": {
                        "1": "Vendor value only",
                    },
                }
            },
            "sweep": {
                "1": {
                    "itemId": 7005,
                    "name": "Skinning Knife",
                    "location": "bags",
                    "verdict": "vendor",
                    "sweepEligible": True,
                    "reasons": {
                        "1": "Vendor value only",
                    },
                }
            },
        }
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        item = latest["advice"]["items"][0]
        self.assertEqual(item["effortSeconds"], 8)
        self.assertEqual(item["score"], 615)
        self.assertEqual(item["skillCopper"], 0)
        self.assertEqual(item["skillBlocked"], "missing_evidence")
        self.assertEqual(item["listingMinCopper"], 1900)
        self.assertEqual(item["depositCopper"], 0)
        self.assertEqual(item["ahUnavailableReason"], "below_listing_min")
        self.assertEqual(item["upgradeStatus"], "none")
        self.assertEqual(item["reservedCount"], 0)
        self.assertEqual(item["disposableCount"], 1)
        self.assertTrue(item["sweepEligible"])
        self.assertEqual(item["sellValueState"], "positive")
        self.assertEqual(item["reasons"][0], "Vendor value only")
        self.assertEqual(latest["advice"]["listingMinCopper"], 1900)
        sweep = latest["advice"]["sweep"]
        self.assertEqual(len(sweep), 1)
        self.assertEqual(sweep[0]["itemId"], 7005)
        self.assertTrue(sweep[0]["sweepEligible"])
        self.assertEqual(sweep[0]["reasons"][0], "Vendor value only")

    def test_missing_advice_is_allowed(self) -> None:
        raw = load_db("valid-v1.lua")
        self.assertNotIn("advice", raw["latest"])
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertNotIn("advice", latest)

    def test_validate_snapshot_accepts_huck_and_legacy_addon(self) -> None:
        raw = load_db("valid-v1.lua")["latest"]
        huck = validate_snapshot(raw)
        self.assertEqual(huck["addon"], ADDON_NAME)
        raw["addon"] = LEGACY_ADDON_NAME
        legacy = validate_snapshot(raw)
        self.assertEqual(legacy["addon"], ADDON_NAME)

    def test_legacy_coach_question_is_omitted(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["coachQuestion"] = {
            "text": "What should I farm next?",
            "askedAt": "2026-11-25T10:00:00Z",
            "askedServerTime": 1730000000,
        }
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertNotIn("coachQuestion", latest)
        self.assertEqual(latest["schemaVersion"], 1)

    def test_absent_coach_question_stays_valid(self) -> None:
        raw = load_db("valid-v1.lua")
        self.assertNotIn("coachQuestion", raw["latest"])
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertNotIn("coachQuestion", latest)
        self.assertEqual(latest["schemaVersion"], 1)

    def test_validate_snapshot_rejects_other_addon(self) -> None:
        raw = load_db("valid-v1.lua")["latest"]
        raw["addon"] = "SomeoneElse"
        with self.assertRaises(SchemaError) as ctx:
            validate_snapshot(raw)
        self.assertIn("addon", str(ctx.exception))
        self.assertIn("SomeoneElse", str(ctx.exception))

    def test_optional_advice_item_tree_normalises_lists_and_preserves_fields(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["advice"] = {
            "schemaVersion": 1,
            "providerPresent": True,
            "tableVersion": "2",
            "tableStatus": "likely",
            "staleAfterDays": 7,
            "counts": {"all": 2, "disenchant": 0, "ah": 1, "vendor": 1, "keep": 0},
            "totals": {
                "disenchantCopper": 0,
                "ahCopper": 3315,
                "vendorCopper": 250,
                "followCopper": 3565,
            },
            "actionCount": 2,
            "truncated": False,
            "items": {
                "1": {
                    "itemId": 2589,
                    "name": "Linen Cloth",
                    "location": "bags",
                    "verdict": "ah",
                    "reservedCount": 5,
                    "disposableCount": 7,
                    "reasons": {"1": "ItemTree: keep up to 5 (quests: 5)"},
                    "itemTree": {
                        "known": True,
                        "noDisenchant": False,
                        "marked": True,
                        "never": False,
                        "always": False,
                        "tool": False,
                        "finished": False,
                        "staleQuest": False,
                        "questPredicted": False,
                        "questNeeds": {},
                        "questStarts": {},
                        "tags": {},
                        "crateVerdict": "keep",
                        "crateFavour": 300,
                        "darkmoonQuest": 7881,
                        "darkmoonCount": 5,
                        "routeNeeded": True,
                        "routeNeed": 10,
                        "routeProfession": "Tailoring",
                        "upTo": 5,
                        "upToParts": {"quests": 5, "crates": 4},
                        "heldMail": 2,
                    },
                },
                "2": {
                    "itemId": 11111,
                    "name": "Test Helm",
                    "location": "bags",
                    "verdict": "vendor",
                    "deBlocked": "no_disenchant",
                    "sweepEligible": True,
                    "reasons": {"1": "Cannot be disenchanted (ItemTree)"},
                    "itemTree": {
                        "known": True,
                        "noDisenchant": True,
                        "questNeeds": {"1": 101, "2": 202},
                        "questStarts": {"1": 303},
                        "tags": {"1": "quest", "2": "crate"},
                    },
                },
            },
            "sweep": {
                "1": {
                    "itemId": 11111,
                    "name": "Test Helm",
                    "location": "bags",
                    "verdict": "vendor",
                    "deBlocked": "no_disenchant",
                    "sweepEligible": True,
                    "reasons": {"1": "Cannot be disenchanted (ItemTree)"},
                    "itemTree": {
                        "known": True,
                        "noDisenchant": True,
                        "questNeeds": {},
                        "questStarts": {},
                        "tags": {},
                    },
                }
            },
        }
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertEqual(latest["schemaVersion"], 1)
        self.assertEqual(latest["advice"]["schemaVersion"], 1)

        first = latest["advice"]["items"][0]["itemTree"]
        self.assertEqual(first["questNeeds"], [])
        self.assertEqual(first["questStarts"], [])
        self.assertEqual(first["tags"], [])
        self.assertEqual(first["upTo"], 5)
        self.assertEqual(first["upToParts"], {"quests": 5, "crates": 4})
        self.assertEqual(first["crateVerdict"], "keep")
        self.assertEqual(first["crateFavour"], 300)
        self.assertEqual(first["darkmoonQuest"], 7881)
        self.assertEqual(first["darkmoonCount"], 5)
        self.assertTrue(first["routeNeeded"])
        self.assertEqual(first["routeNeed"], 10)
        self.assertEqual(first["routeProfession"], "Tailoring")
        self.assertEqual(first["heldMail"], 2)

        second = latest["advice"]["items"][1]
        self.assertEqual(second["deBlocked"], "no_disenchant")
        self.assertEqual(second["itemTree"]["questNeeds"], [101, 202])
        self.assertEqual(second["itemTree"]["questStarts"], [303])
        self.assertEqual(second["itemTree"]["tags"], ["quest", "crate"])

        sweep_tree = latest["advice"]["sweep"][0]["itemTree"]
        self.assertEqual(sweep_tree["questNeeds"], [])
        self.assertEqual(sweep_tree["questStarts"], [])
        self.assertEqual(sweep_tree["tags"], [])

    def test_advice_item_without_item_tree_remains_backward_compatible(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["advice"] = {
            "schemaVersion": 1,
            "providerPresent": True,
            "items": {
                "1": {
                    "itemId": 2589,
                    "name": "Linen Cloth",
                    "verdict": "ah",
                    "reasons": {"1": "AH beats vendor and DE"},
                }
            },
        }
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertNotIn("itemTree", latest["advice"]["items"][0])

    def test_advice_item_invalid_item_tree_shape_raises(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["advice"] = {
            "schemaVersion": 1,
            "providerPresent": True,
            "items": {
                "1": {
                    "itemId": 2589,
                    "name": "Linen Cloth",
                    "verdict": "keep",
                    "reasons": {},
                    "itemTree": "not-a-table",
                }
            },
        }
        with self.assertRaises(SchemaError):
            validate_db(raw)

    def test_advice_item_journalator_round_trips_and_strips_extra_keys(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["advice"] = {
            "schemaVersion": 1,
            "providerPresent": True,
            "items": {
                "1": {
                    "itemId": 2589,
                    "name": "Linen Cloth",
                    "location": "bags",
                    "verdict": "ah",
                    "confidence": "high",
                    "reasons": {"1": "Journalator: mean sold 1g 20s (4/5 sold)"},
                    "journalator": {
                        "successCount": 4,
                        "failureCount": 1,
                        "sellRate": 0.8,
                        "lastSold": 11500,
                        "meanSold": 12000,
                        "minSold": 10000,
                        "maxSold": 14000,
                        "lastBought": 8000,
                        "meanBought": 8500,
                        "itemName": "should-be-stripped",
                        "guid": "Player-0000",
                    },
                },
                "2": {
                    "itemId": 11111,
                    "name": "Test Helm",
                    "location": "bags",
                    "verdict": "vendor",
                    "sweepEligible": True,
                    "reasons": {"1": "Journalator: 0/4 sold (repeated AH failures)"},
                    "journalator": {
                        "successCount": 0,
                        "failureCount": 4,
                        "sellRate": 0,
                    },
                },
            },
            "sweep": {
                "1": {
                    "itemId": 11111,
                    "name": "Test Helm",
                    "location": "bags",
                    "verdict": "vendor",
                    "sweepEligible": True,
                    "reasons": {"1": "Journalator: 0/4 sold (repeated AH failures)"},
                    "journalator": {
                        "successCount": 0,
                        "failureCount": 4,
                        "sellRate": 0,
                    },
                }
            },
        }
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertEqual(latest["schemaVersion"], 1)
        self.assertEqual(latest["advice"]["schemaVersion"], 1)

        first = latest["advice"]["items"][0]["journalator"]
        self.assertEqual(
            first,
            {
                "successCount": 4,
                "failureCount": 1,
                "sellRate": 0.8,
                "lastSold": 11500,
                "meanSold": 12000,
                "minSold": 10000,
                "maxSold": 14000,
                "lastBought": 8000,
                "meanBought": 8500,
            },
        )
        self.assertNotIn("itemName", first)
        self.assertNotIn("guid", first)

        second = latest["advice"]["items"][1]["journalator"]
        self.assertEqual(second, {"successCount": 0, "failureCount": 4, "sellRate": 0})
        sweep_jrn = latest["advice"]["sweep"][0]["journalator"]
        self.assertEqual(sweep_jrn, {"successCount": 0, "failureCount": 4, "sellRate": 0})

    def test_advice_item_without_journalator_remains_backward_compatible(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["advice"] = {
            "schemaVersion": 1,
            "providerPresent": True,
            "items": {
                "1": {
                    "itemId": 2589,
                    "name": "Linen Cloth",
                    "verdict": "ah",
                    "reasons": {"1": "AH beats vendor and DE"},
                },
                "2": {
                    "itemId": 11111,
                    "name": "Test Helm",
                    "verdict": "vendor",
                    "reasons": {"1": "Vendor value only"},
                    "journalator": None,
                },
            },
        }
        db = validate_db(raw)
        latest = db["latest"]
        assert latest is not None
        self.assertNotIn("journalator", latest["advice"]["items"][0])
        self.assertNotIn("journalator", latest["advice"]["items"][1])

    def test_advice_item_invalid_journalator_shape_raises(self) -> None:
        for bad_value in ("not-a-table", [1, 2], 42, {"successCount": "four"}, {"sellRate": True}, {"meanSold": float("nan")}):
            raw = load_db("valid-v1.lua")
            raw["latest"]["advice"] = {
                "schemaVersion": 1,
                "providerPresent": True,
                "items": {
                    "1": {
                        "itemId": 2589,
                        "name": "Linen Cloth",
                        "verdict": "ah",
                        "reasons": {},
                        "journalator": bad_value,
                    }
                },
            }
            with self.assertRaises(SchemaError):
                validate_db(raw)

    def test_ledger_accepts_flight_and_training_and_journalator_evidence(self) -> None:
        raw = load_db("valid-v1.lua")
        raw["latest"]["ledger"] = {
            "schemaVersion": 1,
            "observedDeltaCopper": -1700,
            "attributedCopper": -1700,
            "unknownCopper": 0,
            "complete": True,
            "truncated": False,
            "gap": False,
            "records": {
                "1": {
                    "sequence": 1,
                    "observedAt": "2026-12-08T10:00:00Z",
                    "copper": -500,
                    "moneyAfter": 11845,
                    "source": "flight",
                    "confidence": "medium",
                    "coalesced": True,
                    "evidenceCount": 2,
                    "evidenceKinds": {"1": "player_money", "2": "journalator_taxi"},
                },
                "2": {
                    "sequence": 2,
                    "observedAt": "2026-12-08T10:01:00Z",
                    "copper": -1200,
                    "moneyAfter": 10645,
                    "source": "training",
                    "confidence": "medium",
                    "coalesced": True,
                    "evidenceCount": 2,
                    "evidenceKinds": {"1": "player_money", "2": "journalator_training"},
                },
            },
        }
        raw["latest"]["ledgerView"] = {
            "schemaVersion": 1,
            "detailCap": 200,
            "capturedAt": "2026-12-08T10:02:00Z",
            "session": {
                "filter": "session",
                "sessionId": "s1-1",
                "incomeCopper": 0,
                "spendCopper": -1700,
                "netCopper": -1700,
                "attributedCopper": -1700,
                "unknownCopper": 0,
                "reconciled": True,
                "sources": {
                    "1": {"key": "flight", "label": "Flight", "confidence": "medium", "inCopper": 0, "outCopper": -500, "netCopper": -500},
                    "2": {"key": "training", "label": "Training", "confidence": "medium", "inCopper": 0, "outCopper": -1200, "netCopper": -1200},
                },
                "details": {},
            },
            "retained": {
                "filter": "retained",
                "incomeCopper": 0,
                "spendCopper": -1700,
                "netCopper": -1700,
                "attributedCopper": -1700,
                "unknownCopper": 0,
                "reconciled": False,
                "sources": {},
                "details": {},
            },
        }
        db = validate_db(raw)
        ledger = db["snapshotLedger"]
        assert ledger is not None
        self.assertEqual([r["source"] for r in ledger["records"]], ["flight", "training"])
        self.assertEqual(ledger["records"][0]["evidenceKinds"], ["player_money", "journalator_taxi"])
        self.assertEqual(ledger["records"][1]["evidenceKinds"], ["player_money", "journalator_training"])
        view = db["latest"]["ledgerView"]
        self.assertTrue(view["session"]["reconciled"])
        self.assertEqual([s["key"] for s in view["session"]["sources"]], ["flight", "training"])


if __name__ == "__main__":
    unittest.main()
