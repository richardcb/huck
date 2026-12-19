from __future__ import annotations

import io
import subprocess
import sys
import time
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from tempfile import TemporaryDirectory

from companion.legacy import LEGACY_OUTPUT_DIR_NAME, LEGACY_SHORTCUT_NAME, LEGACY_SHORTCUT_VBS
from companion.paths import OUTPUT_DIR_NAME, ConfigError
from companion.service import (
    EXIT_CONFIG,
    EXIT_OK,
    SHORTCUT_NAME,
    SHORTCUT_VBS_NAME,
    InstanceLock,
    Stopper,
    WatcherStatus,
    hidden_arguments,
    install,
    lock_file,
    prepare_home,
    resolve_pythonw,
    shortcut_vbs,
    startup_dir,
    startup_shortcut_path,
    stop_file,
    stop_running_at,
    uninstall,
)

ROOT = Path(__file__).resolve().parents[1]


class ServiceTests(unittest.TestCase):
    def test_pythonw_uses_sibling_of_python_exe(self) -> None:
        with TemporaryDirectory() as tmp:
            python = Path(tmp) / "python.exe"
            pythonw = Path(tmp) / "pythonw.exe"
            python.write_text("", encoding="utf-8")
            pythonw.write_text("", encoding="utf-8")
            self.assertEqual(resolve_pythonw(python), pythonw)

    def test_pythonw_keeps_pythonw(self) -> None:
        self.assertEqual(resolve_pythonw(Path("C:/Python/pythonw.exe")), Path("C:/Python/pythonw.exe"))

    def test_hidden_arguments_include_extra_flags(self) -> None:
        self.assertEqual(
            hidden_arguments(["--wow-root", r"D:\Games\World of Warcraft"]),
            ["-m", "companion", "--hidden", "--wow-root", r"D:\Games\World of Warcraft"],
        )

    def test_shortcut_vbs_quotes_paths(self) -> None:
        script = shortcut_vbs(
            Path(r"C:\Users\Player\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup\Huck.lnk"),
            Path(r"C:\Python\pythonw.exe"),
            r'-m companion --hidden --wow-root "D:\Games\World of Warcraft"',
            Path(r"C:\Users\Player\Documents\huck"),
        )
        self.assertIn("pythonw.exe", script)
        self.assertIn("--hidden", script)
        self.assertIn("huck", script)
        self.assertIn("CreateShortcut", script)

    def test_install_refuses_non_windows(self) -> None:
        buf = io.StringIO()
        with redirect_stderr(buf):
            code = install([], platform="linux")
        self.assertEqual(code, EXIT_CONFIG)
        self.assertIn("Windows", buf.getvalue())

    def test_install_creates_shortcut_and_starts(self) -> None:
        with TemporaryDirectory() as tmp:
            appdata = Path(tmp) / "appdata"
            home = Path(tmp) / "home"
            created: dict[str, object] = {}
            spawned: dict[str, object] = {}

            def create(lnk: Path, target: Path, arguments: str, workdir: Path) -> None:
                created["lnk"] = lnk
                created["target"] = target
                created["arguments"] = arguments
                created["workdir"] = workdir
                lnk.parent.mkdir(parents=True, exist_ok=True)
                lnk.write_text("shortcut", encoding="utf-8")

            def spawn(pythonw: Path, extra: list[str], workdir: Path) -> None:
                spawned["pythonw"] = pythonw
                spawned["extra"] = extra
                spawned["workdir"] = workdir

            buf = io.StringIO()
            with redirect_stdout(buf):
                code = install(
                    ["--wow-root", r"D:\Games\World of Warcraft"],
                    workdir=Path("/repo"),
                    home=home,
                    appdata=str(appdata),
                    pythonw=Path("C:/Python/pythonw.exe"),
                    platform="win32",
                    create=create,
                    spawn=spawn,
                    running=lambda: False,
                )
            self.assertEqual(code, EXIT_OK, buf.getvalue())
            self.assertEqual(created["target"], Path("C:/Python/pythonw.exe"))
            self.assertIn("--hidden", str(created["arguments"]))
            self.assertIn("World of Warcraft", str(created["arguments"]))
            self.assertEqual(created["lnk"], startup_shortcut_path(str(appdata)))
            self.assertEqual(spawned["extra"], ["--wow-root", r"D:\Games\World of Warcraft"])
            self.assertIn("Installed", buf.getvalue())
            self.assertIn("running in the background", buf.getvalue())

    def test_install_skips_spawn_when_already_running(self) -> None:
        with TemporaryDirectory() as tmp:
            spawned = {"n": 0}

            def create(lnk: Path, target: Path, arguments: str, workdir: Path) -> None:
                lnk.parent.mkdir(parents=True, exist_ok=True)
                lnk.write_text("shortcut", encoding="utf-8")

            def spawn(pythonw: Path, extra: list[str], workdir: Path) -> None:
                spawned["n"] += 1

            buf = io.StringIO()
            with redirect_stdout(buf):
                code = install(
                    [],
                    workdir=Path("/repo"),
                    home=Path(tmp) / "home",
                    appdata=str(Path(tmp) / "appdata"),
                    pythonw=Path("C:/Python/pythonw.exe"),
                    platform="win32",
                    create=create,
                    spawn=spawn,
                    running=lambda: True,
                )
            self.assertEqual(code, EXIT_OK)
            self.assertEqual(spawned["n"], 0)
            self.assertIn("already running", buf.getvalue())

    def test_uninstall_removes_shortcut_and_stop_file(self) -> None:
        with TemporaryDirectory() as tmp:
            appdata = Path(tmp) / "appdata"
            home = Path(tmp) / "home"
            lnk = startup_shortcut_path(str(appdata))
            lnk.parent.mkdir(parents=True)
            lnk.write_text("x", encoding="utf-8")
            stop_file(home).parent.mkdir(parents=True)
            stop_file(home).write_text("stop\n", encoding="utf-8")
            buf = io.StringIO()
            with redirect_stdout(buf):
                code = uninstall(
                    home=home,
                    appdata=str(appdata),
                    platform="win32",
                    running=lambda: False,
                )
            self.assertEqual(code, EXIT_OK, buf.getvalue())
            self.assertFalse(lnk.exists())
            self.assertFalse(stop_file(home).exists())
            self.assertIn("Uninstalled", buf.getvalue())

    def test_uninstall_kills_pid_if_stop_is_ignored(self) -> None:
        with TemporaryDirectory() as tmp:
            appdata = Path(tmp) / "appdata"
            home = Path(tmp) / "home"
            lock = lock_file(home)
            lock.parent.mkdir(parents=True)
            lock.write_text("4242\n", encoding="ascii")
            running = {"value": True}
            killed: list[int] = []

            def is_run() -> bool:
                return running["value"]

            def kill(pid: int) -> None:
                killed.append(pid)
                running["value"] = False

            buf = io.StringIO()
            with redirect_stdout(buf):
                code = uninstall(
                    home=home,
                    appdata=str(appdata),
                    platform="win32",
                    running=is_run,
                    kill=kill,
                    wait=lambda _seconds: None,
                    timeout=0,
                )
            self.assertEqual(code, EXIT_OK, buf.getvalue())
            self.assertEqual(killed, [4242])
            self.assertIn("Stopped the watcher", buf.getvalue())

    def test_instance_lock_blocks_a_second_process(self) -> None:
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "watcher.lock"
            holder = subprocess.Popen(
                [
                    sys.executable,
                    "-c",
                    (
                        "from pathlib import Path;"
                        "from companion.service import InstanceLock;"
                        "import time;"
                        f"lock = InstanceLock(Path({str(path)!r}));"
                        "assert lock.acquire();"
                        "time.sleep(8)"
                    ),
                ],
                cwd=ROOT,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            try:
                acquired = False
                saw_lock = False
                for _ in range(50):
                    if path.is_file() and path.stat().st_size > 0:
                        saw_lock = True
                        probe = InstanceLock(path)
                        acquired = probe.acquire()
                        if acquired:
                            probe.release()
                        break
                    holder.poll()
                    if holder.returncode is not None:
                        self.fail("lock holder exited early")
                    time.sleep(0.05)
                self.assertTrue(saw_lock)
                self.assertFalse(acquired)
            finally:
                holder.terminate()
                holder.wait(timeout=5)

    def test_stopper_sees_stop_file(self) -> None:
        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            stopper = Stopper(home)
            self.assertFalse(stopper.should_stop())
            stop_file(home).parent.mkdir(parents=True)
            stop_file(home).write_text("stop\n", encoding="utf-8")
            self.assertTrue(stopper.should_stop())

    def test_status_tooltip_is_short(self) -> None:
        status = WatcherStatus()
        status.set_published("trigger=slash capturedAt=2026-11-14T12:00:00Z")
        self.assertLessEqual(len(status.tooltip()), 127)
        self.assertIn("Last published", status.tooltip())

    def test_install_removes_legacy_shortcut(self) -> None:
        with TemporaryDirectory() as tmp:
            appdata = Path(tmp) / "appdata"
            folder = startup_dir(str(appdata))
            folder.mkdir(parents=True)
            legacy_lnk = folder / LEGACY_SHORTCUT_NAME
            legacy_vbs = folder / LEGACY_SHORTCUT_VBS
            legacy_lnk.write_text("old-lnk", encoding="utf-8")
            legacy_vbs.write_text("old-vbs", encoding="utf-8")

            def create(lnk: Path, target: Path, arguments: str, workdir: Path) -> None:
                lnk.parent.mkdir(parents=True, exist_ok=True)
                lnk.write_text("shortcut", encoding="utf-8")

            buf = io.StringIO()
            with redirect_stdout(buf):
                code = install(
                    [],
                    workdir=Path("/repo"),
                    home=Path(tmp) / "home",
                    appdata=str(appdata),
                    pythonw=Path("C:/Python/pythonw.exe"),
                    platform="win32",
                    create=create,
                    spawn=lambda *_args: None,
                    running=lambda: False,
                )
            self.assertEqual(code, EXIT_OK, buf.getvalue())
            self.assertTrue((folder / SHORTCUT_NAME).is_file())
            self.assertFalse(legacy_lnk.exists())
            self.assertFalse(legacy_vbs.exists())

    def test_stop_running_at_kills_when_stop_is_ignored(self) -> None:
        with TemporaryDirectory() as tmp:
            output = Path(tmp) / LEGACY_OUTPUT_DIR_NAME
            output.mkdir()
            (output / "watcher.lock").write_text("4242\n", encoding="ascii")
            running = {"value": True}
            killed: list[int] = []

            def is_run() -> bool:
                return running["value"]

            def kill(pid: int) -> None:
                killed.append(pid)
                running["value"] = False

            stopped = stop_running_at(
                output,
                running=is_run,
                kill=kill,
                wait=lambda _seconds: None,
                timeout=0,
            )
            self.assertTrue(stopped)
            self.assertEqual(killed, [4242])
            self.assertFalse((output / "watcher.stop").exists())

    def test_prepare_home_stops_legacy_watcher_then_renames(self) -> None:
        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            old = home / LEGACY_OUTPUT_DIR_NAME
            old.mkdir()
            (old / "github.token").write_text("secret\n", encoding="utf-8")
            (old / "history.json").write_text("{}\n", encoding="utf-8")
            stopped: list[Path] = []

            def stop_at(path: Path) -> bool:
                stopped.append(path)
                return True

            logs: list[str] = []
            dest = prepare_home(home, log=logs.append, stop_at=stop_at)
            self.assertEqual(stopped, [old])
            self.assertEqual(dest, home / OUTPUT_DIR_NAME)
            self.assertFalse(old.exists())
            self.assertTrue((dest / "github.token").is_file())
            self.assertTrue((dest / "history.json").is_file())
            self.assertEqual(logs, [f"stopped the leftover {LEGACY_OUTPUT_DIR_NAME} watcher"])

    def test_install_stops_legacy_watcher_renames_and_starts(self) -> None:
        with TemporaryDirectory() as tmp:
            appdata = Path(tmp) / "appdata"
            home = Path(tmp) / "home"
            old = home / LEGACY_OUTPUT_DIR_NAME
            old.mkdir(parents=True)
            (old / "github.token").write_text("secret\n", encoding="utf-8")
            (old / "history.json").write_text("{}\n", encoding="utf-8")
            spawned = {"n": 0}
            stopped: list[Path] = []

            def create(lnk: Path, target: Path, arguments: str, workdir: Path) -> None:
                lnk.parent.mkdir(parents=True, exist_ok=True)
                lnk.write_text("shortcut", encoding="utf-8")

            def spawn(pythonw: Path, extra: list[str], workdir: Path) -> None:
                spawned["n"] += 1

            def stop_at(path: Path) -> bool:
                stopped.append(path)
                return True

            buf = io.StringIO()
            with redirect_stdout(buf):
                code = install(
                    [],
                    workdir=Path("/repo"),
                    home=home,
                    appdata=str(appdata),
                    pythonw=Path("C:/Python/pythonw.exe"),
                    platform="win32",
                    create=create,
                    spawn=spawn,
                    running=lambda: False,
                    stop_at=stop_at,
                )
            self.assertEqual(code, EXIT_OK, buf.getvalue())
            self.assertEqual(stopped, [old])
            self.assertEqual(spawned["n"], 1)
            self.assertFalse(old.exists())
            self.assertTrue((home / OUTPUT_DIR_NAME / "github.token").is_file())
            self.assertIn("running in the background", buf.getvalue())

    def test_uninstall_removes_new_and_legacy_files(self) -> None:
        with TemporaryDirectory() as tmp:
            appdata = Path(tmp) / "appdata"
            folder = startup_dir(str(appdata))
            folder.mkdir(parents=True)
            names = (SHORTCUT_NAME, SHORTCUT_VBS_NAME, LEGACY_SHORTCUT_NAME, LEGACY_SHORTCUT_VBS)
            for name in names:
                (folder / name).write_text("x", encoding="utf-8")
            buf = io.StringIO()
            with redirect_stdout(buf):
                code = uninstall(
                    home=Path(tmp) / "home",
                    appdata=str(appdata),
                    platform="win32",
                    running=lambda: False,
                )
            self.assertEqual(code, EXIT_OK, buf.getvalue())
            for name in names:
                self.assertFalse((folder / name).exists(), name)

    def test_install_restart_only_stops_running_watcher_after_shortcut_succeeds(self) -> None:
        with TemporaryDirectory() as tmp:
            appdata = Path(tmp) / "appdata"
            home = Path(tmp) / "home"
            stopped: list[Path] = []
            spawned: list[list[str]] = []

            def fail_create(lnk: Path, target: Path, arguments: str, workdir: Path) -> None:
                del lnk, target, arguments, workdir
                raise ConfigError("shortcut boom")

            def ok_create(lnk: Path, target: Path, arguments: str, workdir: Path) -> None:
                del target, arguments, workdir
                lnk.parent.mkdir(parents=True, exist_ok=True)
                lnk.write_text("shortcut", encoding="utf-8")

            def record_stop(path: Path) -> bool:
                stopped.append(path)
                return True

            def record_spawn(_pyw: Path, extra: list[str], _workdir: Path) -> None:
                spawned.append(extra)

            with redirect_stderr(io.StringIO()):
                fail_code = install(
                    ["--wow-root", r"D:\Games\WoW"],
                    home=home,
                    appdata=str(appdata),
                    pythonw=Path("C:/Python/pythonw.exe"),
                    platform="win32",
                    create=fail_create,
                    spawn=record_spawn,
                    running=lambda: True,
                    stop_at=record_stop,
                    restart=True,
                )
            self.assertEqual(fail_code, EXIT_CONFIG)
            self.assertEqual(stopped, [])
            self.assertEqual(spawned, [])

            running_states = iter([True, False])
            with redirect_stdout(io.StringIO()):
                ok_code = install(
                    ["--wow-root", r"D:\Games\WoW"],
                    home=home,
                    appdata=str(appdata),
                    pythonw=Path("C:/Python/pythonw.exe"),
                    platform="win32",
                    create=ok_create,
                    spawn=record_spawn,
                    running=lambda: next(running_states),
                    stop_at=record_stop,
                    restart=True,
                )
            self.assertEqual(ok_code, EXIT_OK)
            self.assertEqual(len(stopped), 1)
            self.assertEqual(spawned, [["--wow-root", r"D:\Games\WoW"]])

            spawned.clear()
            err = io.StringIO()
            with redirect_stdout(io.StringIO()), redirect_stderr(err):
                stuck_code = install(
                    ["--wow-root", r"D:\Games\WoW"],
                    home=home,
                    appdata=str(appdata),
                    pythonw=Path("C:/Python/pythonw.exe"),
                    platform="win32",
                    create=ok_create,
                    spawn=record_spawn,
                    running=lambda: True,
                    stop_at=record_stop,
                    restart=True,
                )
            self.assertEqual(stuck_code, EXIT_CONFIG)
            self.assertEqual(spawned, [])
            self.assertIn("Could not stop", err.getvalue())


if __name__ == "__main__":
    unittest.main()
