from __future__ import annotations

import json
import os
import signal
import subprocess
import sys
import time
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from companion import __main__ as companion_main
from companion.legacy import LEGACY_OUTPUT_DIR_NAME
from companion.paths import OUTPUT_DIR_NAME
from companion.publish import TOKEN_ENV, NullPublisher
from companion.service import Stopper, WatcherStatus

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = Path(__file__).parent / "fixtures"
ACCOUNT = "12345678#1"


def _env(home: Path) -> dict[str, str]:
    env = os.environ.copy()
    env.pop(TOKEN_ENV, None)
    env["HOME"] = str(home)
    env["USERPROFILE"] = str(home)
    return env


def run_once(*args: str, home: Path) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, "-m", "companion", "--once", *args],
        cwd=ROOT,
        check=False,
        capture_output=True,
        text=True,
        env=_env(home),
    )


class CliTests(unittest.TestCase):
    def test_once_writes_latest_json(self) -> None:
        with TemporaryDirectory() as tmp:
            src = Path(tmp) / "Huck.lua"
            out = Path(tmp) / "out"
            src.write_text((FIXTURES / "valid-v1.lua").read_text(encoding="utf-8"), encoding="utf-8")
            proc = run_once("--saved-variables", str(src), "--output", str(out), home=Path(tmp))
            self.assertEqual(proc.returncode, 0, proc.stderr)
            latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertEqual(latest["trigger"], "logout")
            self.assertIn("wrote latest.json", proc.stdout)
            self.assertIn("publish off (no repo configured)", proc.stdout)

    def test_once_schema_v2_is_nonzero(self) -> None:
        with TemporaryDirectory() as tmp:
            src = Path(tmp) / "Huck.lua"
            out = Path(tmp) / "out"
            src.write_text((FIXTURES / "schema-v2.lua").read_text(encoding="utf-8"), encoding="utf-8")
            proc = run_once("--saved-variables", str(src), "--output", str(out), home=Path(tmp))
            self.assertEqual(proc.returncode, 2)
            self.assertIn("schemaVersion", proc.stderr)
            self.assertFalse((out / "latest.json").exists())

    def test_once_partial_write_is_nonzero(self) -> None:
        with TemporaryDirectory() as tmp:
            src = Path(tmp) / "Huck.lua"
            out = Path(tmp) / "out"
            src.write_text((FIXTURES / "partial-write.lua").read_text(encoding="utf-8"), encoding="utf-8")
            proc = run_once("--saved-variables", str(src), "--output", str(out), home=Path(tmp))
            self.assertEqual(proc.returncode, 2)
            self.assertFalse((out / "latest.json").exists())

    def test_once_discovers_wow_layout_and_omits_account(self) -> None:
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
            src.write_text((FIXTURES / "valid-v1.lua").read_text(encoding="utf-8"), encoding="utf-8")
            out = Path(tmp) / "out"
            proc = run_once("--wow-root", str(wow), "--output", str(out), home=Path(tmp))
            self.assertEqual(proc.returncode, 0, proc.stderr)
            payload = (out / "latest.json").read_text(encoding="utf-8")
            self.assertNotIn(ACCOUNT, payload)
            self.assertNotIn(str(src), payload)

    def test_watch_emits_after_debounce(self) -> None:
        with TemporaryDirectory() as tmp:
            src = Path(tmp) / "Huck.lua"
            out = Path(tmp) / "out"
            proc = subprocess.Popen(
                [
                    sys.executable,
                    "-m",
                    "companion",
                    "--saved-variables",
                    str(src),
                    "--output",
                    str(out),
                    "--debounce",
                    "0.2",
                    "--poll",
                    "0.05",
                ],
                cwd=ROOT,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                env=_env(Path(tmp)),
            )
            try:
                time.sleep(0.3)
                src.write_text((FIXTURES / "partial-write.lua").read_text(encoding="utf-8"), encoding="utf-8")
                time.sleep(0.5)
                self.assertFalse((out / "latest.json").exists())
                src.write_text((FIXTURES / "valid-v1.lua").read_text(encoding="utf-8"), encoding="utf-8")
                deadline = time.time() + 5
                while time.time() < deadline and not (out / "latest.json").is_file():
                    time.sleep(0.05)
                self.assertTrue((out / "latest.json").is_file())
            finally:
                proc.send_signal(signal.SIGINT)
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait(timeout=5)

    def test_watch_keeps_first_account_when_a_second_appears(self) -> None:
        lua = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        later = lua.replace("2026-11-13T12:00:00Z", "2026-11-13T12:00:01Z")
        with TemporaryDirectory() as tmp:
            wow = Path(tmp) / "World of Warcraft"
            first = (
                wow
                / "_forever_"
                / "WTF"
                / "Account"
                / ACCOUNT
                / "SavedVariables"
                / "Huck.lua"
            )
            second = (
                wow
                / "_forever_"
                / "WTF"
                / "Account"
                / "87654321#1"
                / "SavedVariables"
                / "Huck.lua"
            )
            first.parent.mkdir(parents=True)
            first.write_text(lua, encoding="utf-8")
            out = Path(tmp) / "out"
            proc = subprocess.Popen(
                [
                    sys.executable,
                    "-m",
                    "companion",
                    "--wow-root",
                    str(wow),
                    "--output",
                    str(out),
                    "--debounce",
                    "0.2",
                    "--poll",
                    "0.05",
                ],
                cwd=ROOT,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.PIPE,
                text=True,
                env=_env(Path(tmp)),
            )
            try:
                latest = out / "latest.json"
                deadline = time.time() + 5
                while time.time() < deadline and not latest.is_file():
                    time.sleep(0.05)
                self.assertTrue(latest.is_file())
                self.assertEqual(json.loads(latest.read_text(encoding="utf-8"))["capturedAt"], "2026-11-13T12:00:00Z")
                second.parent.mkdir(parents=True)
                second.write_text(lua, encoding="utf-8")
                time.sleep(0.4)
                status = proc.poll()
                if status is not None:
                    err_text = proc.stderr.read() if proc.stderr is not None else ""
                    self.fail(f"watcher exited with {status}: {err_text}")
                first.write_text(later, encoding="utf-8")
                deadline = time.time() + 5
                while time.time() < deadline:
                    if latest.is_file():
                        captured = json.loads(latest.read_text(encoding="utf-8")).get("capturedAt")
                        if captured == "2026-11-13T12:00:01Z":
                            break
                    time.sleep(0.05)
                status = proc.poll()
                if status is not None:
                    err_text = proc.stderr.read() if proc.stderr is not None else ""
                    self.fail(f"watcher exited with {status}: {err_text}")
                self.assertEqual(json.loads(latest.read_text(encoding="utf-8"))["capturedAt"], "2026-11-13T12:00:01Z")
            finally:
                proc.send_signal(signal.SIGINT)
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait(timeout=5)
                if proc.stderr is not None:
                    proc.stderr.close()

    def test_watch_two_accounts_at_start_exits(self) -> None:
        lua = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            wow = Path(tmp) / "World of Warcraft"
            first = (
                wow
                / "_forever_"
                / "WTF"
                / "Account"
                / ACCOUNT
                / "SavedVariables"
                / "Huck.lua"
            )
            second = (
                wow
                / "_forever_"
                / "WTF"
                / "Account"
                / "87654321#1"
                / "SavedVariables"
                / "Huck.lua"
            )
            first.parent.mkdir(parents=True)
            second.parent.mkdir(parents=True)
            first.write_text(lua, encoding="utf-8")
            second.write_text(lua, encoding="utf-8")
            proc = subprocess.run(
                [
                    sys.executable,
                    "-m",
                    "companion",
                    "--wow-root",
                    str(wow),
                    "--output",
                    str(Path(tmp) / "out"),
                    "--poll",
                    "0.05",
                ],
                cwd=ROOT,
                capture_output=True,
                text=True,
                timeout=5,
                env=_env(Path(tmp)),
            )
            self.assertEqual(proc.returncode, 1)
            self.assertIn("--account", proc.stderr)

    def test_watch_discovers_file_created_after_start(self) -> None:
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
            out = Path(tmp) / "out"
            proc = subprocess.Popen(
                [
                    sys.executable,
                    "-m",
                    "companion",
                    "--wow-root",
                    str(wow),
                    "--output",
                    str(out),
                    "--debounce",
                    "0.2",
                    "--poll",
                    "0.05",
                ],
                cwd=ROOT,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                env=_env(Path(tmp)),
            )
            try:
                time.sleep(0.3)
                self.assertFalse((out / "latest.json").exists())
                src.parent.mkdir(parents=True)
                src.write_text((FIXTURES / "valid-v1.lua").read_text(encoding="utf-8"), encoding="utf-8")
                deadline = time.time() + 5
                while time.time() < deadline and not (out / "latest.json").is_file():
                    time.sleep(0.05)
                self.assertTrue((out / "latest.json").is_file())
            finally:
                proc.send_signal(signal.SIGINT)
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait(timeout=5)


    def test_once_no_publish_flag(self) -> None:
        with TemporaryDirectory() as tmp:
            src = Path(tmp) / "Huck.lua"
            out = Path(tmp) / "out"
            src.write_text((FIXTURES / "valid-v1.lua").read_text(encoding="utf-8"), encoding="utf-8")
            proc = run_once(
                "--saved-variables",
                str(src),
                "--output",
                str(out),
                "--no-publish",
                home=Path(tmp),
            )
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertIn("publish off (--no-publish)", proc.stdout)
            self.assertTrue((out / "latest.json").is_file())

    def test_once_never_writes_into_wow_addons(self) -> None:
        lua = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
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
            (wow / "_forever_" / "Interface" / "AddOns").mkdir(parents=True)
            src.write_text(lua, encoding="utf-8")
            out = Path(tmp) / "out"
            home = Path(tmp)
            no_publish = run_once(
                "--wow-root",
                str(wow),
                "--output",
                str(out),
                "--no-publish",
                home=home,
            )
            self.assertEqual(no_publish.returncode, 0, no_publish.stderr)
            plan = wow / "_forever_" / "Interface" / "AddOns" / "Huck_Plan"
            self.assertFalse(plan.exists())
            unauth = run_once(
                "--wow-root",
                str(wow),
                "--output",
                str(out),
                home=home,
            )
            self.assertEqual(unauth.returncode, 0, unauth.stderr)
            self.assertFalse(plan.exists())
            addons = wow / "_forever_" / "Interface" / "AddOns"
            self.assertEqual(list(addons.iterdir()), [])

    def test_install_is_windows_only(self) -> None:
        if sys.platform == "win32":
            self.skipTest("install runs on Windows")
        with TemporaryDirectory() as tmp:
            proc = subprocess.run(
                [sys.executable, "-m", "companion", "--install"],
                cwd=ROOT,
                capture_output=True,
                text=True,
                env=_env(Path(tmp)),
            )
            self.assertEqual(proc.returncode, 1)
            self.assertIn("Windows", proc.stderr)

    def test_uninstall_is_windows_only(self) -> None:
        if sys.platform == "win32":
            self.skipTest("uninstall runs on Windows")
        with TemporaryDirectory() as tmp:
            proc = subprocess.run(
                [sys.executable, "-m", "companion", "--uninstall"],
                cwd=ROOT,
                capture_output=True,
                text=True,
                env=_env(Path(tmp)),
            )
            self.assertEqual(proc.returncode, 1)
            self.assertIn("Windows", proc.stderr)

    def test_watch_does_not_double_start(self) -> None:
        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            wow = home / "wow"
            first = subprocess.Popen(
                [
                    sys.executable,
                    "-m",
                    "companion",
                    "--wow-root",
                    str(wow),
                    "--output",
                    str(home / "out"),
                    "--poll",
                    "0.05",
                ],
                cwd=ROOT,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.PIPE,
                text=True,
                env=_env(home),
            )
            try:
                deadline = time.time() + 5
                lock = home / "Huck" / "watcher.lock"
                while time.time() < deadline and not lock.is_file():
                    if first.poll() is not None:
                        self.fail(f"first watcher exited: {first.stderr.read() if first.stderr else ''}")
                    time.sleep(0.05)
                self.assertTrue(lock.is_file())
                second = subprocess.run(
                    [
                        sys.executable,
                        "-m",
                        "companion",
                        "--wow-root",
                        str(wow),
                        "--output",
                        str(home / "out"),
                    ],
                    cwd=ROOT,
                    capture_output=True,
                    text=True,
                    timeout=5,
                    env=_env(home),
                )
                self.assertEqual(second.returncode, 1)
                self.assertIn("already running", second.stderr)
            finally:
                first.send_signal(signal.SIGINT)
                try:
                    first.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    first.kill()
                    first.wait(timeout=5)
                if first.stderr is not None:
                    first.stderr.close()

    def test_watch_stops_on_stop_file(self) -> None:
        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            wow = home / "wow"
            proc = subprocess.Popen(
                [
                    sys.executable,
                    "-m",
                    "companion",
                    "--wow-root",
                    str(wow),
                    "--output",
                    str(home / "out"),
                    "--poll",
                    "0.05",
                ],
                cwd=ROOT,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                env=_env(home),
            )
            try:
                deadline = time.time() + 5
                lock = home / "Huck" / "watcher.lock"
                while time.time() < deadline and not lock.is_file():
                    if proc.poll() is not None:
                        self.fail("watcher exited before the stop file")
                    time.sleep(0.05)
                self.assertTrue(lock.is_file())
                stop = home / "Huck" / "watcher.stop"
                stop.write_text("stop\n", encoding="utf-8")
                try:
                    code = proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait(timeout=5)
                    self.fail("watcher did not stop after watcher.stop")
                self.assertEqual(code, 0)
            finally:
                if proc.poll() is None:
                    proc.send_signal(signal.SIGINT)
                    try:
                        proc.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        proc.kill()
                        proc.wait(timeout=5)

    def test_hidden_tray_quits_when_watch_hits_config_error(self) -> None:
        lua = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        with TemporaryDirectory() as tmp:
            wow = Path(tmp) / "World of Warcraft"
            first = (
                wow
                / "_forever_"
                / "WTF"
                / "Account"
                / ACCOUNT
                / "SavedVariables"
                / "Huck.lua"
            )
            second = (
                wow
                / "_forever_"
                / "WTF"
                / "Account"
                / "87654321#1"
                / "SavedVariables"
                / "Huck.lua"
            )
            first.parent.mkdir(parents=True)
            second.parent.mkdir(parents=True)
            first.write_text(lua, encoding="utf-8")
            second.write_text(lua, encoding="utf-8")
            home = Path(tmp)
            stopper = Stopper(home)
            status = WatcherStatus()

            def fake_tray(_status: WatcherStatus, tray_stopper: Stopper, _log_path: Path) -> None:
                deadline = time.time() + 5
                while time.time() < deadline:
                    if tray_stopper.should_stop():
                        return
                    tray_stopper.wait(0.05)
                self.fail("tray was not stopped after the watcher exited")

            with patch.object(companion_main, "run_tray", fake_tray):
                code = companion_main._run_hidden_with_tray(
                    wow,
                    None,
                    None,
                    home / "out",
                    NullPublisher(),
                    0.2,
                    0.05,
                    stopper,
                    status,
                    home / "Huck" / "watcher.log",
                )
            self.assertEqual(code, 1)
            self.assertTrue(stopper.should_stop())
            self.assertIn("--account", status.snapshot()[0])

    def test_once_renames_legacy_output_dir(self) -> None:
        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            old = home / LEGACY_OUTPUT_DIR_NAME
            old.mkdir()
            (old / "github.token").write_text("tok\n", encoding="utf-8")
            (old / "history.json").write_text("{}\n", encoding="utf-8")
            wow = home / "wow"
            proc = run_once("--wow-root", str(wow), "--output", str(home / "out"), home=home)
            self.assertTrue((home / OUTPUT_DIR_NAME / "github.token").is_file())
            self.assertTrue((home / OUTPUT_DIR_NAME / "history.json").is_file())
            self.assertFalse(old.exists())
            self.assertNotEqual(proc.returncode, 0)


class McpCommandTests(unittest.TestCase):
    def test_mcp_flags_serve_stdio_and_do_not_start_the_watcher(self) -> None:
        payload = json.dumps(
            {
                "jsonrpc": "2.0",
                "id": 1,
                "method": "initialize",
                "params": {"protocolVersion": "2024-11-05"},
            }
        )
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            for args in (
                ["-m", "companion", "--mcp", "--source", "local", "--output", str(out)],
                ["-m", "companion.mcp", "--source", "local", "--output", str(out)],
            ):
                with self.subTest(args=args):
                    proc = subprocess.run(
                        [sys.executable, *args],
                        input=payload + "\n",
                        cwd=ROOT,
                        capture_output=True,
                        text=True,
                        timeout=15,
                        check=False,
                    )
                    combined = proc.stdout + proc.stderr
                    self.assertEqual(proc.returncode, 0, combined)
                    self.assertNotIn("waiting for Huck.lua", combined)
                    self.assertFalse((out / "latest.json").exists())
                    body = json.loads(proc.stdout)
                    self.assertEqual(body["result"]["serverInfo"]["name"], "huck-coach")
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        self.assertIn("--mcp", readme)
        self.assertIn("--allow-writes", readme)
        self.assertIn("companion.mcp", readme)


if __name__ == "__main__":
    unittest.main()
