from __future__ import annotations

import json
import os
import shutil
import unittest
from io import StringIO
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Any
from unittest.mock import patch

from companion.bundle import (
    BUNDLE_PENDING,
    MANAGED_PATHS,
    load_staged,
    pair_is_coherent,
    pending_pair_matches,
    revision_for,
    stage_bundle,
)
from companion.coach import BRIEF_BYTE_LIMIT, SETTINGS_FILENAME
from companion.history import CharacterKey, character_key_from_snapshot
from companion.ingest import ingest_text, reconcile_output
from companion.publish import NullPublisher

FIXTURES = Path(__file__).parent / "fixtures"


def matching_lua() -> str:
    base = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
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
},
},
["lastError"] = nil,"""
    return base.replace('["lastError"] = nil,', extra, 1)


class BundleTests(unittest.TestCase):
    def test_revision_is_deterministic_and_ignores_stamp(self) -> None:
        self.assertEqual(revision_for("a", "b"), revision_for("a", "b"))
        self.assertNotEqual(revision_for("a", "b"), revision_for("a", "c"))
        self.assertEqual(len(revision_for("a")), 64)

    def test_legacy_pair_is_not_coherent_without_capture_evidence(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            first = load_staged(out)
            self.assertIsNotNone(first)
            shutil.rmtree(out / "bundle")
            history = json.loads((out / "history.json").read_text(encoding="utf-8"))
            history["telemetry"].pop("captures", None)
            (out / "history.json").write_text(json.dumps(history, indent=2) + "\n", encoding="utf-8")
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertTrue(history["telemetry"]["characters"])
            self.assertFalse(pair_is_coherent(latest, history))
            self.assertIsNone(stage_bundle(out))
            self.assertIsNone(load_staged(out))

    def test_matching_telemetry_stages_eight_files_with_one_revision(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            staged = load_staged(out)
            self.assertIsNotNone(staged)
            assert staged is not None
            self.assertEqual(set(staged.files), set(MANAGED_PATHS))
            self.assertNotIn("question.json", staged.files)
            latest = json.loads(staged.files["latest.json"])
            history = json.loads(staged.files["history.json"])
            brief = json.loads(staged.files["brief.json"])
            self.assertEqual(latest["revision"], staged.revision)
            self.assertEqual(history["revision"], staged.revision)
            self.assertEqual(brief["revision"], staged.revision)
            self.assertIn(staged.revision, staged.files["brief.md"])
            self.assertIn(staged.revision, staged.files["debrief.md"])
            self.assertIn(staged.revision, staged.files["journal.md"])
            self.assertIn("history.json", staged.files["journal.md"])
            self.assertIn("journal.json", staged.files["journal.md"])
            self.assertLess(len(staged.files["journal.md"].encode("utf-8")), 32 * 1024)
            character = latest["character"]
            for secret in (character.get("name"), character.get("realm"), character.get("guid")):
                if isinstance(secret, str) and secret:
                    self.assertNotIn(secret, staged.files["journal.md"])
            self.assertIn("Pin every later file read", staged.files["COACH.md"])
            self.assertIn("schemaVersion", staged.files["brief.schema.json"])
            self.assertLess(len(staged.files["brief.json"].encode("utf-8")), BRIEF_BYTE_LIMIT)
            self.assertLess(len(staged.files["brief.md"].encode("utf-8")), BRIEF_BYTE_LIMIT)
            working_latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertNotIn("revision", working_latest)

    def test_legacy_question_json_is_tolerated_when_reading_staged_bundle(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            staged = load_staged(out)
            assert staged is not None
            (out / "bundle" / "question.json").write_text(
                json.dumps({"askedAt": None, "text": None, "revision": staged.revision}) + "\n",
                encoding="utf-8",
            )
            loaded = load_staged(out)
            self.assertIsNotNone(loaded)
            assert loaded is not None
            self.assertEqual(loaded.revision, staged.revision)
            self.assertEqual(set(loaded.files), set(MANAGED_PATHS))

    def test_mismatched_capture_evidence_is_not_coherent(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            first = load_staged(out)
            self.assertIsNotNone(first)
            history = json.loads((out / "history.json").read_text(encoding="utf-8"))
            history["telemetry"]["captures"] = [
                {
                    "character": "id:Player-1",
                    "capturedAt": "2026-11-13T12:00:00Z",
                    "trigger": "logout",
                }
            ]
            (out / "history.json").write_text(json.dumps(history, indent=2) + "\n", encoding="utf-8")
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertFalse(pair_is_coherent(latest, history))
            self.assertIsNone(stage_bundle(out))
            second = load_staged(out)
            self.assertIsNotNone(second)
            assert first is not None and second is not None
            self.assertEqual(first.revision, second.revision)

    def test_newer_capture_with_older_history_is_not_coherent(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            first = load_staged(out)
            self.assertIsNotNone(first)
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            latest["capturedAt"] = "2026-11-13T12:00:05Z"
            (out / "latest.json").write_text(json.dumps(latest, indent=2) + "\n", encoding="utf-8")
            history = json.loads((out / "history.json").read_text(encoding="utf-8"))
            self.assertFalse(pair_is_coherent(latest, history))
            self.assertIsNone(stage_bundle(out))
            second = load_staged(out)
            self.assertIsNotNone(second)
            assert first is not None and second is not None
            self.assertEqual(first.revision, second.revision)
            working_latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertEqual(working_latest["capturedAt"], "2026-11-13T12:00:05Z")

    def test_ingest_attests_the_snapshot_without_telemetry_records(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text((FIXTURES / "valid-v1.lua").read_text(encoding="utf-8"), out, NullPublisher())
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            history = json.loads((out / "history.json").read_text(encoding="utf-8"))
            self.assertTrue(pair_is_coherent(latest, history))
            staged = load_staged(out)
            self.assertIsNotNone(staged)

    def test_malformed_history_list_is_not_staged(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            history = json.loads((out / "history.json").read_text(encoding="utf-8"))
            history["points"] = {"not": "a list"}
            (out / "history.json").write_text(json.dumps(history), encoding="utf-8")
            self.assertIsNone(stage_bundle(out))

    def test_set_asides_and_settings_stay_local(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            aside = out / "history.json.unreadable-20000101T000000Z-aaaaaa"
            aside.write_text("keep-me", encoding="utf-8")
            (out / SETTINGS_FILENAME).write_text(
                json.dumps({"characters": {"fallback:Everlook-Richard-pvp": {"goals": ["Stay local"]}}}),
                encoding="utf-8",
            )
            staged = stage_bundle(out)
            self.assertIsNotNone(staged)
            assert staged is not None
            self.assertNotIn(aside.name, staged.files)
            self.assertNotIn(SETTINGS_FILENAME, staged.files)
            self.assertTrue(aside.is_file())
            brief = json.loads(staged.files["brief.json"])
            labels = [item["label"] for item in brief["goals"]["items"]]
            self.assertEqual(labels, ["Stay local"])

    def test_dangling_symlink_does_not_stage(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            target = out / "missing-history"
            os.replace(out / "history.json", target)
            (out / "history.json").symlink_to(out / "gone")
            self.assertIsNone(stage_bundle(out))
            self.assertTrue((out / "history.json").is_symlink())

    def test_previous_complete_bundle_survives_incomplete_generation(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            first = load_staged(out)
            self.assertIsNotNone(first)
            (out / "latest.json").write_text("not-json", encoding="utf-8")
            self.assertIsNone(stage_bundle(out))
            second = load_staged(out)
            self.assertIsNotNone(second)
            assert first is not None and second is not None
            self.assertEqual(first.revision, second.revision)

    def test_prev_cleanup_failure_still_stages(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            first = load_staged(out)
            self.assertIsNotNone(first)
            later = matching_lua().replace("2026-11-13T12:00:00Z", "2026-11-13T12:00:05Z")
            real_rmtree = shutil.rmtree

            def wrapped(path: str | Path, *args: Any, **kwargs: Any) -> None:
                target = Path(path)
                if (
                    target.name == ".bundle.prev"
                    and (out / "bundle").is_dir()
                    and not (out / ".bundle.next").exists()
                ):
                    raise OSError("busy")
                real_rmtree(path, *args, **kwargs)

            with patch("companion.bundle.shutil.rmtree", wrapped):
                ingest_text(later, out, NullPublisher())
            staged = load_staged(out)
            self.assertIsNotNone(staged)
            assert first is not None and staged is not None
            self.assertNotEqual(first.revision, staged.revision)
            latest = json.loads(staged.files["latest.json"])
            self.assertEqual(latest["capturedAt"], "2026-11-13T12:00:05Z")

    def test_interrupted_rotation_restores_previous_complete_bundle(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            first = load_staged(out)
            self.assertIsNotNone(first)
            later = matching_lua().replace("2026-11-13T12:00:00Z", "2026-11-13T12:00:05Z")
            real_rename = Path.rename

            def wrapped(self: Path, target: str | Path) -> Path:
                dest = Path(target)
                if self.name == ".bundle.next" and dest.name == "bundle":
                    raise OSError("stopped")
                return real_rename(self, dest)

            with patch.object(Path, "rename", wrapped):
                ingest_text(later, out, NullPublisher())
            self.assertTrue((out / ".bundle.prev").is_dir())
            self.assertTrue((out / ".bundle.next").is_dir())
            recovered = load_staged(out)
            self.assertIsNotNone(recovered)
            assert first is not None and recovered is not None
            self.assertEqual(first.revision, recovered.revision)
            self.assertFalse((out / ".bundle.next").exists())
            self.assertTrue(pending_pair_matches(out))
            retried = stage_bundle(out)
            self.assertIsNotNone(retried)
            assert retried is not None
            self.assertNotEqual(first.revision, retried.revision)
            latest = json.loads(retried.files["latest.json"])
            self.assertEqual(latest["capturedAt"], "2026-11-13T12:00:05Z")

    def test_failed_stage_retries_without_a_new_save(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            with patch("companion.bundle._write_bundle_dir", return_value=False):
                failed = ingest_text(matching_lua(), out, NullPublisher())
            self.assertTrue(failed.retry_same_file)
            self.assertTrue((out / BUNDLE_PENDING).is_file())
            self.assertIsNone(load_staged(out))
            self.assertTrue(pending_pair_matches(out))
            latest_mtime = (out / "latest.json").stat().st_mtime_ns
            history_mtime = (out / "history.json").stat().st_mtime_ns
            result = ingest_text(matching_lua(), out, NullPublisher())
            self.assertEqual(result.status, "unchanged")
            self.assertFalse(result.retry_same_file)
            self.assertEqual((out / "latest.json").stat().st_mtime_ns, latest_mtime)
            self.assertEqual((out / "history.json").stat().st_mtime_ns, history_mtime)
            staged = load_staged(out)
            self.assertIsNotNone(staged)
            self.assertFalse((out / BUNDLE_PENDING).exists())

    def test_malformed_working_pair_does_not_stage_from_stale_pending(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            with patch("companion.bundle._write_bundle_dir", return_value=False):
                ingest_text(matching_lua(), out, NullPublisher())
            history = json.loads((out / "history.json").read_text(encoding="utf-8"))
            history["points"] = {"not": "a list"}
            (out / "history.json").write_text(json.dumps(history), encoding="utf-8")
            self.assertFalse(pending_pair_matches(out))
            self.assertIsNone(stage_bundle(out))
            self.assertIsNone(load_staged(out))


def unit_realm_only_lua() -> str:
    text = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
    return text.replace('["realm"] = "Everlook"', '["realm"] = ""').replace(
        '["normalizedRealm"] = "Everlook"', '["normalizedRealm"] = ""'
    )


def _skip_log_is_private(log: str) -> None:
    for needle in ("Richard", "Everlook", "Stormwind", "Player-"):
        if needle in log:
            raise AssertionError(f"skip log leaked {needle!r}: {log!r}")


class BundleSkipLogTests(unittest.TestCase):
    def _assert_skip(self, out: Path, reason: str) -> None:
        with patch("sys.stderr", StringIO()) as stderr:
            self.assertIsNone(stage_bundle(out))
        log = stderr.getvalue()
        self.assertIn(f"bundle skipped: {reason}", log)
        self.assertNotIn("bogus", log)
        self.assertNotIn("parse boom", log)
        _skip_log_is_private(log)

    def test_unit_realm_only_snapshot_is_coherent_and_stages(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(unit_realm_only_lua(), out, NullPublisher())
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            history = json.loads((out / "history.json").read_text(encoding="utf-8"))
            self.assertEqual(latest["character"]["realm"], "")
            self.assertEqual(latest["character"]["normalizedRealm"], "")
            self.assertEqual(
                character_key_from_snapshot(latest),
                CharacterKey("fallback", "Everlook-Richard-pvp"),
            )
            self.assertTrue(pair_is_coherent(latest, history))
            with patch("sys.stderr", StringIO()) as stderr:
                staged = stage_bundle(out)
            self.assertIsNotNone(staged)
            self.assertNotIn("bundle skipped:", stderr.getvalue())

    def test_ingest_logs_skip_reason_and_keeps_pending(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            with patch("companion.bundle.pair_is_coherent", return_value=False):
                with patch("sys.stderr", StringIO()) as stderr:
                    ingest_text(matching_lua(), out, NullPublisher())
            self.assertTrue((out / BUNDLE_PENDING).is_file())
            self.assertIsNone(load_staged(out))
            log = stderr.getvalue()
            self.assertIn("bundle skipped: pair_incoherent", log)
            _skip_log_is_private(log)

    def test_stage_bundle_logs_named_skip_reasons(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            shutil.rmtree(out / "bundle")

            history = json.loads((out / "history.json").read_text(encoding="utf-8"))
            history["telemetry"].pop("captures", None)
            (out / "history.json").write_text(json.dumps(history, indent=2) + "\n", encoding="utf-8")
            self._assert_skip(out, "pair_incoherent")

        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            shutil.rmtree(out / "bundle")
            (out / "latest.json").write_text("not-json", encoding="utf-8")
            self._assert_skip(out, "unreadable_latest")

        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            shutil.rmtree(out / "bundle")
            (out / "history.json").write_text("not-json", encoding="utf-8")
            self._assert_skip(out, "unreadable_history")

        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            shutil.rmtree(out / "bundle")
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            latest["trigger"] = "bogus"
            (out / "latest.json").write_text(json.dumps(latest), encoding="utf-8")
            self._assert_skip(out, "schema_error")

        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            target = out / "missing-history"
            os.replace(out / "history.json", target)
            (out / "history.json").symlink_to(out / "gone")
            self._assert_skip(out, "unexpected_history_entry")

        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            shutil.rmtree(out / "bundle")
            with patch("companion.bundle.parse_history_object", side_effect=RuntimeError("parse boom")):
                self._assert_skip(out, "history_parse_error")

        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            shutil.rmtree(out / "bundle")
            with patch("companion.bundle.validate_brief", return_value=["revision"]):
                self._assert_skip(out, "brief_invalid")

        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            shutil.rmtree(out / "bundle")
            with patch("companion.bundle.BRIEF_BYTE_LIMIT", 1):
                self._assert_skip(out, "brief_too_large")

        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            shutil.rmtree(out / "bundle")
            with patch("companion.bundle.JOURNAL_MD_BYTE_LIMIT", 1):
                self._assert_skip(out, "journal_too_large")

        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            shutil.rmtree(out / "bundle")
            with patch("companion.bundle._write_bundle_dir", return_value=False):
                self._assert_skip(out, "bundle_write_failed")


class ReconcileTests(unittest.TestCase):
    def test_seven_file_bundle_is_restaged_with_journal(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            journal = out / "bundle" / "journal.md"
            self.assertTrue(journal.is_file())
            journal.unlink()
            self.assertIsNone(load_staged(out))
            reconcile_output(out, NullPublisher())
            staged = load_staged(out)
            self.assertIsNotNone(staged)
            assert staged is not None
            self.assertEqual(set(staged.files), set(MANAGED_PATHS))
            self.assertIn(staged.revision, staged.files["journal.md"])
            self.assertLess(len(staged.files["journal.md"].encode("utf-8")), 32 * 1024)
            plan = out / "plan.json"
            memory = out / "memory" / "fallback" / "Everlook-Richard-pvp" / "notes.json"
            plan.write_text("coach-plan\n", encoding="utf-8")
            memory.parent.mkdir(parents=True)
            memory.write_text('{"notes":[]}\n', encoding="utf-8")
            reconcile_output(out, NullPublisher())
            self.assertEqual(plan.read_text(encoding="utf-8"), "coach-plan\n")
            self.assertEqual(memory.read_text(encoding="utf-8"), '{"notes":[]}\n')

    def test_pending_pair_is_staged_ahead_of_an_older_bundle(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            older = load_staged(out)
            assert older is not None
            later = matching_lua().replace("2026-11-13T12:00:00Z", "2026-11-13T12:00:05Z")
            with patch("companion.bundle._write_bundle_dir", return_value=False):
                ingest_text(later, out, NullPublisher())
            self.assertTrue(pending_pair_matches(out))
            before_reconcile = load_staged(out)
            assert before_reconcile is not None
            self.assertEqual(before_reconcile.revision, older.revision)
            reconcile_output(out, NullPublisher())
            staged = load_staged(out)
            assert staged is not None
            self.assertNotEqual(staged.revision, older.revision)
            self.assertIn("2026-11-13T12:00:05Z", staged.files["latest.json"])

    def test_failed_stage_keeps_the_older_bundle(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            older = load_staged(out)
            assert older is not None
            later = matching_lua().replace("2026-11-13T12:00:00Z", "2026-11-13T12:00:05Z")
            with patch("companion.bundle._write_bundle_dir", return_value=False):
                ingest_text(later, out, NullPublisher())
            with patch("companion.ingest.stage_bundle", return_value=None):
                reconcile_output(out, NullPublisher())
            staged = load_staged(out)
            assert staged is not None
            self.assertEqual(staged.revision, older.revision)
            self.assertNotIn("2026-11-13T12:00:05Z", staged.files["latest.json"])
