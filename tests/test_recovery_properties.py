from __future__ import annotations

import contextlib
import json
import random
import unittest
from datetime import datetime, timedelta, timezone
from io import StringIO
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Any

from companion.bundle import MANAGED_PATHS, load_staged
from companion.history import (
    HistoryDoc,
    build_sessions,
    empty_history,
    reduce_history,
)
from companion.ingest import ingest_text
from companion.publish import INITIAL_RETRY_SECONDS, BundlePublisher, NullPublisher
from companion.service import (
    InstanceLock,
    Stopper,
    WatcherStatus,
    clear_stop,
    lock_file,
    request_stop,
)
from tests.test_publish import TOKEN, Clock, FakeGitHub, sample_bundle

FIXTURES = Path(__file__).resolve().parent / "fixtures"


def _base_valid_lua() -> str:
    return (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")


def _build_lua_snapshot(
    *,
    captured_at: str,
    trigger: str,
    money: int,
    level: int,
    xp: int,
    xp_max: int,
    generation: int,
    sequence: int,
    session_id: str,
    session_seconds: int,
) -> str:
    base = _base_valid_lua()
    base = base.replace(
        '["capturedAt"] = "2026-11-13T12:00:00Z",',
        f'["capturedAt"] = "{captured_at}",',
    )
    base = base.replace(
        '["trigger"] = "logout",',
        f'["trigger"] = "{trigger}",',
    )
    base = base.replace('["money"] = 12345,', f'["money"] = {money},')
    base = base.replace('["level"] = 22,', f'["level"] = {level},')
    base = base.replace('["xp"] = 100,', f'["xp"] = {xp},')
    base = base.replace('["xpMax"] = 20000,', f'["xpMax"] = {xp_max},')
    telemetry_block = f"""["telemetry"] = {{
["schemaVersion"] = 1,
["records"] = {{
{{
["character"] = {{ ["kind"] = "fallback", ["token"] = "Everlook|Richard|pvp" }},
["generation"] = {generation},
["sequence"] = {sequence},
["sessionId"] = "{session_id}",
["role"] = "summary",
["close"] = "{trigger}",
["observedAt"] = "{captured_at}",
["sessionSeconds"] = {session_seconds},
["netCashCopper"] = {money},
["xpGained"] = {xp},
["xpSequenceComplete"] = true,
["valid"] = true,
["coverageSufficient"] = true,
["cashBaselineValid"] = true,
["xpMeaningful"] = true,
}},
}},
}},
["lastError"] = nil,"""
    return base.replace('["lastError"] = nil,', telemetry_block, 1)


def _assert_staged_coherence(test_case: unittest.TestCase, out: Path, label: str) -> None:
    staged = load_staged(out)
    test_case.assertIsNotNone(staged, f"{label}: missing staged bundle")
    assert staged is not None
    test_case.assertEqual(set(staged.files), set(MANAGED_PATHS), f"{label}: missing managed files")
    for json_name in ("latest.json", "history.json", "brief.json"):
        parsed = json.loads(staged.files[json_name])
        test_case.assertEqual(parsed["revision"], staged.revision, f"{label}: {json_name} revision mismatch")
    for md_name in ("brief.md", "debrief.md", "journal.md"):
        test_case.assertIn(staged.revision, staged.files[md_name], f"{label}: {md_name} missing revision")


class HistoryRecoveryPropertyTests(unittest.TestCase):
    def test_seeded_ingest_and_corrupt_history_recovery_properties(self) -> None:
        rng = random.Random(20260601)
        triggers = ("login", "zone", "reload", "logout")
        corrupt_payloads = (
            b'{"schemaVersion": 1, "points": [',
            b"\xff\xfe\x00not-json-at-all",
            b"[]",
            b"123",
        )

        for trace_idx in range(40):
            with TemporaryDirectory() as tmp:
                out = Path(tmp)
                t0 = datetime(2026, 11, 20, 10, 0, 0, tzinfo=timezone.utc)
                money = 10_000 + rng.randint(0, 5_000)
                level = 20
                xp = 100
                expected_set_asides: list[bytes] = []
                last_valid_latest: str | None = None
                has_valid_save = False

                for step_idx in range(12):
                    action = 0 if step_idx == 0 else rng.randrange(4)
                    if action in (0, 1):
                        t0 += timedelta(seconds=rng.randint(15, 90))
                        money += rng.randint(1, 2000)
                        xp += rng.randint(50, 800)
                        trigger = triggers[rng.randrange(len(triggers))]
                        lua_text = _build_lua_snapshot(
                            captured_at=t0.strftime("%Y-%m-%dT%H:%M:%SZ"),
                            trigger=trigger,
                            money=money,
                            level=level,
                            xp=xp,
                            xp_max=20_000,
                            generation=1,
                            sequence=step_idx + 1,
                            session_id=f"sess-{trace_idx}",
                            session_seconds=(step_idx + 1) * 30,
                        )
                        ingest_text(lua_text, out, NullPublisher())
                        has_valid_save = True
                        last_valid_latest = (out / "latest.json").read_text(encoding="utf-8")
                        _assert_staged_coherence(self, out, f"trace={trace_idx} step={step_idx}")
                    elif action == 2:
                        # Truncated or syntactically invalid Lua save must not destroy last valid outputs
                        bad_lua = _base_valid_lua()[: rng.randint(25, 180)]
                        res = ingest_text(bad_lua, out, NullPublisher())
                        self.assertIn(
                            res.status,
                            ("parse_error", "schema_error"),
                            f"trace={trace_idx} step={step_idx}: bad lua unexpectedly returned {res.status}",
                        )
                        if has_valid_save:
                            self.assertEqual(
                                (out / "latest.json").read_text(encoding="utf-8"),
                                last_valid_latest,
                                f"trace={trace_idx} step={step_idx}: failed ingest mutated latest.json",
                            )
                            _assert_staged_coherence(self, out, f"trace={trace_idx} step={step_idx} after bad lua")
                    else:
                        # Inject corrupt history.json and verify exact set-aside + recovery on next valid save
                        corrupt_bytes = corrupt_payloads[rng.randrange(len(corrupt_payloads))] + f"-{trace_idx}-{step_idx}".encode(
                            "ascii"
                        )
                        if corrupt_bytes.startswith(b"[]") or corrupt_bytes.startswith(b"123"):
                            # Keep root non-dict JSON valid JSON of wrong root type
                            corrupt_bytes = b"[]" if corrupt_bytes.startswith(b"[]") else b"123"
                        (out / "history.json").write_bytes(corrupt_bytes)
                        expected_set_asides.append(corrupt_bytes)

                        t0 += timedelta(seconds=rng.randint(15, 90))
                        money += rng.randint(1, 500)
                        lua_text = _build_lua_snapshot(
                            captured_at=t0.strftime("%Y-%m-%dT%H:%M:%SZ"),
                            trigger="zone",
                            money=money,
                            level=level,
                            xp=xp,
                            xp_max=20_000,
                            generation=1,
                            sequence=step_idx + 1,
                            session_id=f"sess-{trace_idx}",
                            session_seconds=(step_idx + 1) * 30,
                        )
                        err_buf = StringIO()
                        with contextlib.redirect_stderr(err_buf):
                            ingest_text(lua_text, out, NullPublisher())
                        recovered = json.loads((out / "history.json").read_text(encoding="utf-8"))
                        self.assertIsInstance(recovered, dict)
                        has_valid_save = True
                        last_valid_latest = (out / "latest.json").read_text(encoding="utf-8")
                        _assert_staged_coherence(self, out, f"trace={trace_idx} step={step_idx} after corrupt history")

                set_aside_files = sorted(out.glob("history.json.unreadable-*"))
                self.assertEqual(
                    len(set_aside_files),
                    len(expected_set_asides),
                    f"trace={trace_idx}: expected {len(expected_set_asides)} set-aside files, got {len(set_aside_files)}",
                )
                actual_blobs = sorted(p.read_bytes() for p in set_aside_files)
                self.assertEqual(actual_blobs, sorted(expected_set_asides))

    def test_seeded_reload_blips_fold_without_losing_gold_or_xp_milestones(self) -> None:
        rng = random.Random(20260604)

        for seed_idx in range(50):
            session_count = rng.randint(1, 3)
            t = datetime(2026, 11, 21, 9, 0, 0, tzinfo=timezone.utc)
            money = 50_000
            level = 15
            xp = 200
            xp_max = 10_000
            points: list[dict[str, Any]] = []
            expected_sessions: list[tuple[int, int, int]] = []

            for _sess_idx in range(session_count):
                if points:
                    t += timedelta(seconds=rng.randint(1800, 3600))
                start_money = money
                start_level = level
                expected_xp = 0
                mid_count = rng.randint(2, 6)

                steps_in_sess: list[str] = ["login"]
                for _ in range(mid_count):
                    steps_in_sess.append("reload" if rng.randrange(2) == 0 else "zone")
                steps_in_sess.append("logout")

                for idx, trig in enumerate(steps_in_sess):
                    if idx > 0:
                        t += timedelta(seconds=rng.randint(10, 120))
                        money += rng.randint(50, 900)
                        gain = rng.randint(100, 4000)
                        expected_xp += gain
                        xp += gain
                        if xp >= xp_max:
                            level += 1
                            xp = xp - xp_max
                            xp_max += 2000
                    points.append(
                        {
                            "capturedAt": t.strftime("%Y-%m-%dT%H:%M:%SZ"),
                            "trigger": trig,
                            "zone": "Elwynn Forest",
                            "money": money,
                            "gold": money / 10_000,
                            "total": money,
                            "level": level,
                            "xp": xp,
                            "xpMax": xp_max,
                        }
                    )
                expected_sessions.append((money - start_money, level - start_level, expected_xp))

            folded = build_sessions(points)
            self.assertEqual(
                len(folded),
                session_count,
                f"seed={seed_idx}: reload blips inflated session count {len(folded)} != {session_count}",
            )
            for idx, (exp_gold, exp_levels, exp_xp) in enumerate(expected_sessions):
                self.assertEqual(folded[idx]["goldDelta"], exp_gold, f"seed={seed_idx} sess={idx}: goldDelta mismatch")
                self.assertEqual(folded[idx]["levelsGained"], exp_levels, f"seed={seed_idx} sess={idx}: levelsGained mismatch")
                self.assertEqual(folded[idx]["xpGained"], exp_xp, f"seed={seed_idx} sess={idx}: xpGained mismatch")

            # Also verify reduce_history across snapshots folds points & deduplicates idempotently
            doc: HistoryDoc = empty_history()
            snap_rows = [
                {
                    "schemaVersion": 1,
                    "capturedAt": p["capturedAt"],
                    "trigger": p["trigger"],
                    "character": {
                        "name": "TestHero",
                        "realm": "Test Realm",
                        "normalizedRealm": "TestRealm",
                        "money": p["money"],
                        "level": p["level"],
                        "xp": p["xp"],
                        "xpMax": p["xpMax"],
                    },
                    "client": {"version": "1.16.0", "build": "60000", "interface": 11600, "projectId": 2},
                    "location": {"zone": "Elwynn Forest", "uiMapId": 1429},
                    "wealth": {"total": p["money"]},
                }
                for p in points
            ]
            # Feed incrementally AND repeat last snapshot to assert idempotence
            for snap in snap_rows:
                doc = reduce_history(doc, {"latest": snap})
                doc_repeat = reduce_history(doc, {"latest": snap})
                self.assertEqual(len(doc_repeat.points), len(doc.points))
                self.assertEqual(doc_repeat.sessions, doc.sessions)
            self.assertEqual(len(doc.sessions), session_count)
            self.assertEqual(sum(s["goldDelta"] for s in doc.sessions), sum(x[0] for x in expected_sessions))


class PublishRecoveryPropertyTests(unittest.TestCase):
    def test_seeded_transient_outages_and_revisions_converge(self) -> None:
        rng = random.Random(20260602)

        for trace_idx in range(40):
            remote = FakeGitHub()
            remote.seed(sample_bundle("rev-0"), extra={"README.md": "keep me intact\n"})
            clock = Clock()
            logs: list[str] = []
            errors: list[str] = []
            publisher = BundlePublisher(
                TOKEN,
                owner="example-owner",
                repo="example-snapshots",
                debounce_seconds=0.0,
                transport=remote,
                log=logs.append,
                error=errors.append,
                now=clock,
            )

            latest_bundle = sample_bundle("rev-0")
            rev_num = 0
            for step in range(10):
                if step == 0 or rng.randrange(3) == 0:
                    rev_num += 1
                    latest_bundle = sample_bundle(f"rev-{trace_idx}-{rev_num}")

                fault = rng.randrange(5)
                if fault == 0:
                    remote.failures_remaining = rng.randint(1, 2)
                elif fault == 1:
                    remote.ref_status = 503 if rng.randrange(2) == 0 else 500
                elif fault == 2:
                    remote.fail_patch = True
                elif fault == 3:
                    remote.conflict_unrelated = True
                else:
                    remote.lost_ack = True

                calls_before_retry_window = len(remote.calls)
                publisher.publish(latest_bundle)

                # While still inside exponential backoff window, tick() must NOT hammer network
                if publisher._retry_at is not None:
                    self.assertGreaterEqual(publisher._retry_at, clock.value + INITIAL_RETRY_SECONDS - 1e-6)
                    clock.advance(0.1)
                    if clock.value < publisher._retry_at:
                        before_skip = len(remote.calls)
                        publisher.tick()
                        self.assertEqual(
                            len(remote.calls),
                            before_skip,
                            f"trace={trace_idx} step={step}: tick called transport before backoff elapsed",
                        )

                # Advance clock past any backoff window with faults cleared
                for _ in range(4):
                    if publisher._pending is None:
                        break
                    if publisher._retry_at is not None and publisher._retry_at > clock.value:
                        clock.value = publisher._retry_at + 0.01
                    publisher.tick()

                self.assertGreaterEqual(len(remote.calls), calls_before_retry_window)

            # Final drain without new faults must converge completely
            remote.failures_remaining = 0
            remote.ref_status = None
            remote.fail_patch = False
            remote.conflict_unrelated = False
            remote.lost_ack = False
            for _ in range(12):
                if publisher._pending is None:
                    break
                if publisher._retry_at is not None and publisher._retry_at > clock.value:
                    clock.value = publisher._retry_at + 0.01
                publisher.tick()

            self.assertIsNone(publisher._pending, f"trace={trace_idx}: pending bundle did not converge")
            head_files = remote.files_at_head()
            for name in MANAGED_PATHS:
                self.assertEqual(head_files.get(name), latest_bundle[name], f"trace={trace_idx}: {name} mismatch")
            self.assertIn(
                head_files.get("README.md"),
                ("keep me intact\n", "unrelated\n"),
                f"trace={trace_idx}: unrelated file lost or corrupted",
            )

            # Idempotence: republishing the converged bundle makes zero new commits
            commits_before = list(remote.commits_on_main())
            publisher.publish(latest_bundle)
            publisher.tick()
            self.assertEqual(remote.commits_on_main(), commits_before, f"trace={trace_idx}: idempotent republish committed")

            for msg in logs + errors:
                self.assertNotIn(TOKEN, msg, f"trace={trace_idx}: token leaked in output")


class ServiceRecoveryPropertyTests(unittest.TestCase):
    def test_seeded_lock_stopper_and_watcher_status_properties(self) -> None:
        rng = random.Random(20260603)

        for trace_idx in range(40):
            with TemporaryDirectory() as tmp:
                home = Path(tmp)
                lock_path = lock_file(home)
                holder: InstanceLock | None = None
                stop_requested_disk = False
                status = WatcherStatus()

                for step in range(15):
                    op = rng.randrange(4)
                    if op == 0:
                        candidate = InstanceLock(lock_path)
                        acquired = candidate.acquire()
                        if holder is not None:
                            self.assertFalse(acquired, f"trace={trace_idx} step={step}: lock allowed two concurrent holders")
                        else:
                            self.assertTrue(acquired, f"trace={trace_idx} step={step}: lock failed when unheld")
                            self.assertIsNotNone(candidate.pid())
                            holder = candidate
                    elif op == 1:
                        if holder is not None:
                            holder.release()
                            holder = None
                        probe = InstanceLock(lock_path)
                        self.assertTrue(probe.acquire(), f"trace={trace_idx} step={step}: released lock could not be re-acquired")
                        probe.release()
                    elif op == 2:
                        if rng.randrange(2) == 0:
                            request_stop(home)
                            stop_requested_disk = True
                        else:
                            clear_stop(home)
                            stop_requested_disk = False
                        stopper = Stopper(home)
                        self.assertEqual(stopper.should_stop(), stop_requested_disk)
                        stopper.stop()
                        self.assertTrue(stopper.should_stop())
                    else:
                        kind = rng.randrange(3)
                        label = f"s{trace_idx}-{step}"
                        if kind == 0:
                            status.set_text(label)
                            text, _wrote, _pub = status.snapshot()
                            self.assertEqual(text, label)
                        elif kind == 1:
                            status.set_wrote(label)
                            text, wrote, _pub = status.snapshot()
                            self.assertEqual(wrote, label)
                            self.assertEqual(text, "waiting for the next save")
                        else:
                            status.set_published(label)
                            text, _wrote, pub = status.snapshot()
                            self.assertEqual(pub, label)
                            self.assertEqual(text, "waiting for the next save")
                        self.assertLessEqual(len(status.tooltip()), 127)

                if holder is not None:
                    holder.release()
                clear_stop(home)
                self.assertFalse(Stopper(home).should_stop())


if __name__ == "__main__":
    unittest.main()
