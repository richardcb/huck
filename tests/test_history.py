from __future__ import annotations

import json
import os
import unittest
from io import StringIO
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Any, Mapping
from unittest.mock import patch

from companion.history import (
    MAX_POINTS,
    SESSION_GAP_SECONDS,
    CharacterKey,
    build_sessions,
    character_key_from_snapshot,
    character_realm,
    point_from_snapshot,
    record_snapshot,
)
from companion.ingest import ingest_text
from companion.lua import lua_to_jsonable, parse_savedvariables
from companion.publish import NullPublisher
from companion.schema import validate_db
from companion.wealth import compute_wealth, wealth_from_snapshot

FIXTURES = Path(__file__).parent / "fixtures"


def snapshot_from(name: str) -> dict[str, Any]:
    text = (FIXTURES / name).read_text(encoding="utf-8")
    db = validate_db(lua_to_jsonable(parse_savedvariables(text)))
    assert db["latest"] is not None
    return db["latest"]


def make_snapshot(
    *,
    captured_at: str,
    trigger: str = "slash",
    money: int = 100,
    level: int = 22,
    xp: int = 10,
    xp_max: int = 100,
    zone: str = "Stormwind City",
    items_value: int = 0,
    bound_value: int = 0,
) -> dict[str, Any]:
    return {
        "schemaVersion": 1,
        "addon": "Huck",
        "addonVersion": "1.0.0",
        "capturedAt": captured_at,
        "trigger": trigger,
        "character": {
            "name": "Richard",
            "realm": "Everlook",
            "money": money,
            "level": level,
            "xp": xp,
            "xpMax": xp_max,
        },
        "location": {"zone": zone},
        "wealth": {
            "gold": money,
            "itemsValue": items_value,
            "boundValue": bound_value,
            "total": money + items_value,
            "priced": 1 if items_value else 0,
            "unpriced": 0 if items_value else 1,
        },
    }


class WealthTests(unittest.TestCase):
    def test_computes_bag_bank_and_bound_equipment(self) -> None:
        snap = snapshot_from("valid-v1.lua")
        snap["prices"] = {
            "source": "Auctionator",
            "items": [
                {"itemId": 2589, "unitPrice": 1234, "vendorPrice": 13},
                {"itemId": 11111, "unitPrice": 50000, "vendorPrice": 100},
                {"itemId": 1700, "unitPrice": 8000, "vendorPrice": 50},
                {"itemId": 6948, "vendorPrice": 0},
            ],
        }
        wealth = compute_wealth(snap)
        self.assertEqual(wealth["gold"], 12345)
        self.assertEqual(wealth["bags"]["value"], 24680)
        self.assertEqual(wealth["equipment"]["value"], 150)
        self.assertEqual(wealth["equipment"]["boundValue"], 150)
        self.assertEqual(wealth["bank"]["fromCache"], True)
        self.assertEqual(wealth["bank"]["boundCount"], 1)
        self.assertEqual(wealth["itemsValue"], 24830)
        self.assertEqual(wealth["total"], 37175)
        self.assertNotIn("incomplete", wealth)

    def test_missing_gold_marks_wealth_incomplete(self) -> None:
        snap = snapshot_from("valid-v1.lua")
        snap["character"] = dict(snap["character"])
        snap["character"].pop("money", None)
        wealth = compute_wealth(snap)
        self.assertNotIn("gold", wealth)
        self.assertTrue(wealth["incomplete"])
        self.assertEqual(wealth["total"], wealth["itemsValue"])

    def test_prefers_snapshot_wealth_when_present(self) -> None:
        snap = snapshot_from("valid-v1.lua")
        snap["wealth"] = {"gold": 1, "itemsValue": 2, "total": 3, "boundValue": 0}
        point = point_from_snapshot(snap)
        self.assertEqual(point["gold"], 1)
        self.assertEqual(point["itemsValue"], 2)
        self.assertEqual(point["total"], 3)

    def test_copies_lua_incomplete_without_revaluing(self) -> None:
        snap = snapshot_from("valid-v1.lua")
        snap["character"] = dict(snap["character"])
        snap["character"].pop("money", None)
        snap["wealth"] = {"itemsValue": 9, "total": 9, "boundValue": 1, "incomplete": True}
        wealth = wealth_from_snapshot(snap)
        self.assertEqual(wealth["itemsValue"], 9)
        self.assertEqual(wealth["total"], 9)
        self.assertTrue(wealth["incomplete"])
        self.assertNotIn("gold", wealth)


class RecordingPublisher:
    def __init__(self) -> None:
        self.bundles: list[dict[str, str]] = []

    def publish(self, bundle: Mapping[str, str]) -> None:
        self.bundles.append(dict(bundle))

    def tick(self) -> None:
        return

    def close(self) -> None:
        return


def _set_asides(out: Path) -> list[Path]:
    return sorted(out.glob("history.json.unreadable-*"))


class HistoryTests(unittest.TestCase):
    def test_login_to_logout_is_one_session(self) -> None:
        points = [
            point_from_snapshot(make_snapshot(captured_at="2026-11-13T12:00:00Z", trigger="login", money=100, xp=10, zone="Stormwind City")),
            point_from_snapshot(make_snapshot(captured_at="2026-11-13T12:10:00Z", trigger="zone", money=150, xp=40, zone="Elwynn Forest")),
            point_from_snapshot(make_snapshot(captured_at="2026-11-13T12:20:00Z", trigger="logout", money=180, xp=80, zone="Elwynn Forest")),
        ]
        sessions = build_sessions(points)
        self.assertEqual(len(sessions), 1)
        session = sessions[0]
        self.assertEqual(session["startedAt"], "2026-11-13T12:00:00Z")
        self.assertEqual(session["endedAt"], "2026-11-13T12:20:00Z")
        self.assertEqual(session["durationSeconds"], 20 * 60)
        self.assertEqual(session["goldDelta"], 80)
        self.assertEqual(session["wealthDelta"], 80)
        self.assertEqual(session["xpGained"], 70)
        self.assertEqual(session["levelsGained"], 0)
        self.assertEqual(session["zones"], ["Stormwind City", "Elwynn Forest"])
        self.assertEqual(session["triggerStart"], "login")
        self.assertEqual(session["triggerEnd"], "logout")

    def test_gap_and_login_split_sessions(self) -> None:
        points = [
            point_from_snapshot(make_snapshot(captured_at="2026-11-13T12:00:00Z", trigger="slash", money=10)),
            point_from_snapshot(
                make_snapshot(
                    captured_at="2026-11-13T12:40:00Z",
                    trigger="slash",
                    money=20,
                )
            ),
            point_from_snapshot(make_snapshot(captured_at="2026-11-13T12:41:00Z", trigger="logout", money=25)),
            point_from_snapshot(make_snapshot(captured_at="2026-11-13T13:00:00Z", trigger="login", money=25)),
            point_from_snapshot(make_snapshot(captured_at="2026-11-13T13:05:00Z", trigger="slash", money=40)),
        ]
        sessions = build_sessions(points)
        self.assertEqual(len(sessions), 3)
        self.assertEqual(sessions[0]["endedAt"], "2026-11-13T12:00:00Z")
        self.assertEqual(sessions[1]["triggerEnd"], "logout")
        self.assertEqual(sessions[2]["triggerStart"], "login")
        self.assertEqual(sessions[2]["goldDelta"], 15)
        self.assertGreater(SESSION_GAP_SECONDS, 0)

    def test_xp_across_a_level(self) -> None:
        points = [
            point_from_snapshot(
                make_snapshot(captured_at="2026-11-13T12:00:00Z", trigger="login", level=22, xp=19900, xp_max=20000)
            ),
            point_from_snapshot(
                make_snapshot(captured_at="2026-11-13T12:05:00Z", trigger="slash", level=23, xp=50, xp_max=25000)
            ),
        ]
        session = build_sessions(points)[0]
        self.assertEqual(session["xpGained"], 150)
        self.assertEqual(session["levelsGained"], 1)

    def test_xp_across_multiple_levels(self) -> None:
        points = [
            point_from_snapshot(
                make_snapshot(captured_at="2026-11-13T12:00:00Z", trigger="login", level=22, xp=19900, xp_max=20000)
            ),
            point_from_snapshot(
                make_snapshot(captured_at="2026-11-13T12:05:00Z", trigger="slash", level=24, xp=50, xp_max=30000)
            ),
        ]
        session = build_sessions(points)[0]
        self.assertEqual(session["xpGained"], 30150)
        self.assertEqual(session["levelsGained"], 2)

    def test_record_snapshot_writes_bounded_history(self) -> None:
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            for i in range(3):
                record_snapshot(
                    path,
                    make_snapshot(
                        captured_at=f"2026-11-13T12:0{i}:00Z",
                        trigger="login" if i == 0 else "slash",
                        money=100 + i,
                        items_value=50,
                    ),
                )
            doc = json.loads(path.read_text(encoding="utf-8"))
            self.assertEqual(doc["schemaVersion"], 1)
            self.assertEqual(len(doc["points"]), 3)
            self.assertEqual(len(doc["sessions"]), 1)
            self.assertEqual(len(doc["wealth"]), 3)
            self.assertEqual(doc["wealth"][0]["gold"], 100)
            self.assertEqual(doc["wealth"][2]["itemsValue"], 50)
            self.assertEqual(doc["wealth"][2]["total"], 152)
            self.assertEqual(doc["sessions"][0]["goldDelta"], 2)
            self.assertEqual(doc["sessions"][0]["wealthDelta"], 2)

    def test_history_is_capped(self) -> None:
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "history.json"
            for i in range(MAX_POINTS + 5):
                record_snapshot(
                    path,
                    make_snapshot(captured_at=f"2026-01-01T{i // 60:02d}:{i % 60:02d}:00Z"),
                )
            doc = json.loads(path.read_text(encoding="utf-8"))
            self.assertEqual(len(doc["points"]), MAX_POINTS)
            self.assertEqual(len(doc["wealth"]), MAX_POINTS)

    def test_ingest_writes_history_json(self) -> None:
        text = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            result = ingest_text(text, out, NullPublisher())
            self.assertEqual(result.status, "emitted")
            history = json.loads((out / "history.json").read_text(encoding="utf-8"))
            self.assertEqual(history["points"][0]["trigger"], "logout")
            self.assertEqual(history["points"][0]["gold"], 12345)
            self.assertEqual(history["wealth"][0]["total"], 12345)
            self.assertEqual(history["sessions"][0]["goldDelta"], 0)

    def test_ingest_history_failure_does_not_block_latest(self) -> None:
        text = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            (out / "history.json").mkdir()
            result = ingest_text(text, out, NullPublisher())
            self.assertEqual(result.status, "emitted")
            self.assertTrue((out / "latest.json").is_file())

    def test_missing_history_is_a_first_run(self) -> None:
        text = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            result = ingest_text(text, out, NullPublisher())
            self.assertEqual(result.status, "emitted")
            self.assertEqual(_set_asides(out), [])
            self.assertTrue((out / "history.json").is_file())

    def test_unreadable_history_is_set_aside_and_rebuilt(self) -> None:
        text = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        cases: list[tuple[str | bytes, str]] = [
            ("not-json", "malformed JSON"),
            (b"\xff\xfe not utf-8", "invalid UTF-8"),
            ("[1, 2]", "root is not an object"),
        ]
        for raw, reason in cases:
            with self.subTest(reason=reason):
                with TemporaryDirectory() as tmp:
                    out = Path(tmp)
                    previous = out / "history.json.unreadable-20000101T000000Z-aaaaaa"
                    previous.write_bytes(b"keep-me")
                    path = out / "history.json"
                    if isinstance(raw, bytes):
                        path.write_bytes(raw)
                    else:
                        path.write_text(raw, encoding="utf-8")
                    original = path.read_bytes()
                    recorder = RecordingPublisher()
                    with patch("sys.stderr", StringIO()) as stderr:
                        result = ingest_text(text, out, recorder)
                    self.assertEqual(result.status, "emitted")
                    set_asides = _set_asides(out)
                    self.assertEqual(len(set_asides), 2)
                    self.assertEqual(previous.read_bytes(), b"keep-me")
                    moved = [item for item in set_asides if item != previous]
                    self.assertEqual(len(moved), 1)
                    self.assertEqual(moved[0].read_bytes(), original)
                    rebuilt = json.loads((out / "history.json").read_text(encoding="utf-8"))
                    self.assertEqual(rebuilt["points"][0]["trigger"], "logout")
                    self.assertEqual(len(recorder.bundles), 1)
                    self.assertNotIn(previous.name, recorder.bundles[0])
                    self.assertNotIn(moved[0].name, recorder.bundles[0])
                    self.assertIn(reason, stderr.getvalue())
                    self.assertIn(moved[0].name, stderr.getvalue())
                    self.assertNotIn(str(out), stderr.getvalue())
                    second = ingest_text(text, out, recorder)
                    self.assertEqual(second.status, "unchanged")
                    self.assertEqual(_set_asides(out), set_asides)
                    self.assertEqual(len(recorder.bundles), 1)

    def test_read_error_on_existing_file_is_set_aside(self) -> None:
        text = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            path = out / "history.json"
            path.write_bytes(b"not-json")
            original = path.read_bytes()
            real_read_text = Path.read_text

            def wrapped(self: Path, *args: Any, **kwargs: Any) -> str:
                if self == path:
                    raise OSError("busy")
                return real_read_text(self, *args, **kwargs)

            recorder = RecordingPublisher()
            with patch.object(Path, "read_text", wrapped), patch("sys.stderr", StringIO()) as stderr:
                result = ingest_text(text, out, recorder)
            self.assertEqual(result.status, "emitted")
            set_asides = _set_asides(out)
            self.assertEqual(len(set_asides), 1)
            self.assertEqual(set_asides[0].read_bytes(), original)
            self.assertIn("read failed", stderr.getvalue())
            self.assertEqual(recorder.bundles, [])
            self.assertTrue((out / "latest.json").is_file())

    def test_set_aside_failure_leaves_original_and_retries(self) -> None:
        text = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            path = out / "history.json"
            path.write_text("not-json", encoding="utf-8")
            original = path.read_bytes()
            recorder = RecordingPublisher()
            with patch("companion.history._set_aside_unreadable", side_effect=OSError("cannot move")):
                with patch("sys.stderr", StringIO()):
                    result = ingest_text(text, out, recorder)
            self.assertTrue(result.retry_same_file)
            self.assertEqual(path.read_bytes(), original)
            self.assertEqual(_set_asides(out), [])
            self.assertEqual(recorder.bundles, [])
            self.assertTrue((out / "latest.json").is_file())

    def test_non_file_history_is_left_in_place(self) -> None:
        text = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            (out / "history.json").mkdir()
            recorder = RecordingPublisher()
            result = ingest_text(text, out, recorder)
            self.assertEqual(result.status, "emitted")
            self.assertTrue(result.retry_same_file)
            self.assertTrue((out / "history.json").is_dir())
            self.assertEqual(recorder.bundles, [])
            self.assertTrue((out / "latest.json").is_file())

    def test_latest_write_failure_still_queues_written_history(self) -> None:
        text = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            recorder = RecordingPublisher()
            with patch("companion.output.atomic_write", side_effect=OSError("full")):
                result = ingest_text(text, out, recorder)
            self.assertEqual(result.status, "history")
            self.assertTrue(result.retry_same_file)
            self.assertTrue((out / "history.json").is_file())
            self.assertEqual(recorder.bundles, [])

    def test_dangling_symlink_is_left_in_place_and_retries(self) -> None:
        text = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            (out / "history.json").symlink_to(out / "missing-history")
            recorder = RecordingPublisher()
            result = ingest_text(text, out, recorder)
            self.assertEqual(result.status, "emitted")
            self.assertTrue(result.retry_same_file)
            self.assertTrue((out / "history.json").is_symlink())
            self.assertFalse(os.path.isfile(out / "history.json"))
            self.assertEqual(recorder.bundles, [])
            self.assertTrue((out / "latest.json").is_file())


class CharacterKeyTests(unittest.TestCase):
    def _snapshot(self, **character: Any) -> dict[str, Any]:
        body: dict[str, Any] = {
            "character": {
                "name": "Richard",
                "realm": "Everlook",
                "normalizedRealm": "Everlook",
                "unitRealm": "Everlook",
            },
            "client": {"ruleset": "pvp"},
        }
        body["character"].update(character)
        return body

    def test_falls_back_to_unit_realm_when_realm_fields_are_empty(self) -> None:
        snap = self._snapshot(realm="", normalizedRealm="")
        self.assertEqual(character_realm(snap["character"]), "Everlook")
        self.assertEqual(
            character_key_from_snapshot(snap),
            CharacterKey("fallback", "Everlook-Richard-pvp"),
        )

    def test_falls_back_to_unit_realm_when_realm_fields_are_missing(self) -> None:
        snap = self._snapshot()
        snap["character"].pop("realm")
        snap["character"].pop("normalizedRealm")
        self.assertEqual(
            character_key_from_snapshot(snap),
            CharacterKey("fallback", "Everlook-Richard-pvp"),
        )

    def test_whitespace_realm_fields_fall_through_to_unit_realm(self) -> None:
        snap = self._snapshot(realm="  ", normalizedRealm="\t")
        self.assertEqual(
            character_key_from_snapshot(snap),
            CharacterKey("fallback", "Everlook-Richard-pvp"),
        )

    def test_prefers_realm_then_normalized_realm_over_unit_realm(self) -> None:
        realm_first = self._snapshot(realm="Everlook", normalizedRealm="Other", unitRealm="Unit")
        self.assertEqual(character_realm(realm_first["character"]), "Everlook")
        self.assertEqual(
            character_key_from_snapshot(realm_first),
            CharacterKey("fallback", "Everlook-Richard-pvp"),
        )
        normalized = self._snapshot(realm="", normalizedRealm="Everlook", unitRealm="Unit")
        self.assertEqual(character_realm(normalized["character"]), "Everlook")
        self.assertEqual(
            character_key_from_snapshot(normalized),
            CharacterKey("fallback", "Everlook-Richard-pvp"),
        )

    def test_guid_still_wins_over_unit_realm_fallback(self) -> None:
        snap = self._snapshot(guid="Player-1122-ABCD", realm="", normalizedRealm="")
        self.assertEqual(
            character_key_from_snapshot(snap),
            CharacterKey("id", "Player-1122-ABCD"),
        )

    def test_empty_unit_realm_is_not_a_key(self) -> None:
        snap = self._snapshot(realm="", normalizedRealm="", unitRealm="")
        self.assertIsNone(character_realm(snap["character"]))
        self.assertIsNone(character_key_from_snapshot(snap))
        snap["character"].pop("unitRealm")
        self.assertIsNone(character_key_from_snapshot(snap))


if __name__ == "__main__":
    unittest.main()
