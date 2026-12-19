from __future__ import annotations

import os
import shutil
import subprocess
import sys
import threading
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import BinaryIO, Callable, Protocol, TextIO

if sys.platform == "win32":
    import msvcrt

    fcntl = None
else:
    import fcntl

    msvcrt = None

from companion.legacy import LEGACY_OUTPUT_DIR_NAME, LEGACY_SHORTCUT_NAME, LEGACY_SHORTCUT_VBS
from companion.paths import OUTPUT_DIR_NAME, ConfigError, migrate_output_dir

EXIT_OK = 0
EXIT_CONFIG = 1
SHORTCUT_NAME = "Huck.lnk"
SHORTCUT_VBS_NAME = "HuckShortcut.vbs"
LOCK_NAME = "watcher.lock"
STOP_NAME = "watcher.stop"
LOG_NAME = "watcher.log"
LOG_MAX_BYTES = 1_000_000
CREATE_NO_WINDOW = 0x08000000
DETACHED_PROCESS = 0x00000008
CREATE_NEW_PROCESS_GROUP = 0x00000200


@dataclass
class WatcherStatus:
    text: str = "starting"
    last_wrote: str = "none yet"
    last_published: str = "none yet"
    log_path: Path | None = None
    _lock: threading.Lock = field(default_factory=threading.Lock, repr=False)

    def set_text(self, text: str) -> None:
        with self._lock:
            self.text = text

    def set_wrote(self, text: str) -> None:
        with self._lock:
            self.last_wrote = text
            self.text = "waiting for the next save"

    def set_published(self, text: str) -> None:
        with self._lock:
            self.last_published = text
            self.text = "waiting for the next save"

    def snapshot(self) -> tuple[str, str, str]:
        with self._lock:
            return self.text, self.last_wrote, self.last_published

    def tooltip(self) -> str:
        text, _wrote, published = self.snapshot()
        tip = f"Huck\n{text}\nLast published: {published}"
        return tip[:127]


class Stopper:
    def __init__(self, home: Path | None = None, event: threading.Event | None = None) -> None:
        self.home = home
        self.event = event if event is not None else threading.Event()

    def should_stop(self) -> bool:
        if self.event.is_set():
            return True
        return self.home is not None and stop_file(self.home).is_file()

    def wait(self, seconds: float) -> None:
        self.event.wait(seconds)

    def stop(self) -> None:
        self.event.set()


class InstanceLock:
    def __init__(self, path: Path) -> None:
        self.path = path
        self._fh: BinaryIO | None = None

    def acquire(self) -> bool:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self._fh = open(self.path, "a+b")
        try:
            self._lock()
        except OSError:
            self._fh.close()
            self._fh = None
            return False
        self._fh.seek(0)
        self._fh.truncate()
        self._fh.write(f"{os.getpid()}\n".encode("ascii"))
        self._fh.flush()
        return True

    def release(self) -> None:
        if self._fh is None:
            return
        try:
            self._unlock()
        except OSError:
            pass
        try:
            self._fh.close()
        finally:
            self._fh = None

    def pid(self) -> int | None:
        try:
            text = self.path.read_text(encoding="ascii").strip()
        except OSError:
            return None
        if not text:
            return None
        try:
            return int(text.split()[0])
        except ValueError:
            return None

    def _lock(self) -> None:
        assert self._fh is not None
        if os.name == "nt":
            assert msvcrt is not None
            self._fh.seek(0)
            msvcrt.locking(self._fh.fileno(), msvcrt.LK_NBLCK, 1)
            return
        assert fcntl is not None
        fcntl.flock(self._fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)

    def _unlock(self) -> None:
        assert self._fh is not None
        if os.name == "nt":
            assert msvcrt is not None
            self._fh.seek(0)
            msvcrt.locking(self._fh.fileno(), msvcrt.LK_UNLCK, 1)
            return
        assert fcntl is not None
        fcntl.flock(self._fh.fileno(), fcntl.LOCK_UN)


class _WritableStream(Protocol):
    def write(self, data: str) -> int: ...
    def flush(self) -> None: ...


class _Tee:
    def __init__(self, *streams: _WritableStream) -> None:
        self._streams = streams

    def write(self, data: str) -> int:
        for stream in self._streams:
            try:
                stream.write(data)
                stream.flush()
            except Exception:
                pass
        return len(data)

    def flush(self) -> None:
        for stream in self._streams:
            try:
                stream.flush()
            except Exception:
                pass

    def isatty(self) -> bool:
        return False


class _Timestamped:
    def __init__(self, stream: TextIO) -> None:
        self._stream = stream
        self._buf = ""

    def write(self, data: str) -> int:
        self._buf += data
        while "\n" in self._buf:
            line, self._buf = self._buf.split("\n", 1)
            stamp = time.strftime("%Y-%m-%d %H:%M:%S")
            try:
                self._stream.write(f"{stamp} {line}\n")
                self._stream.flush()
            except Exception:
                pass
        return len(data)

    def flush(self) -> None:
        try:
            self._stream.flush()
        except Exception:
            pass

    def isatty(self) -> bool:
        return False


def service_dir(home: Path | None = None) -> Path:
    root = home if home is not None else Path.home()
    return root / OUTPUT_DIR_NAME


def legacy_service_dir(home: Path | None = None) -> Path:
    root = home if home is not None else Path.home()
    return root / LEGACY_OUTPUT_DIR_NAME


def prepare_home(
    home: Path | None = None,
    *,
    log: Callable[[str], None] = print,
    stop_at: Callable[[Path], bool] | None = None,
) -> Path:
    legacy = legacy_service_dir(home)
    if legacy.exists():
        stopper = stop_running_at if stop_at is None else stop_at
        if stopper(legacy):
            log(f"stopped the leftover {LEGACY_OUTPUT_DIR_NAME} watcher")
    return migrate_output_dir(home, log=log)


def lock_file(home: Path | None = None) -> Path:
    return service_dir(home) / LOCK_NAME


def stop_file(home: Path | None = None) -> Path:
    return service_dir(home) / STOP_NAME


def log_file(home: Path | None = None) -> Path:
    return service_dir(home) / LOG_NAME


def repo_root() -> Path:
    return Path(__file__).resolve().parent.parent


def default_workdir(home: Path | None = None) -> Path:
    root = repo_root()
    if (root / "pyproject.toml").is_file():
        return root
    return service_dir(home)


def startup_dir(appdata: str | None = None) -> Path:
    root = appdata if appdata is not None else os.environ.get("APPDATA")
    if not root:
        raise ConfigError("APPDATA is not set")
    return Path(root) / "Microsoft" / "Windows" / "Start Menu" / "Programs" / "Startup"


def startup_shortcut_path(appdata: str | None = None) -> Path:
    return startup_dir(appdata) / SHORTCUT_NAME


def resolve_pythonw(executable: Path | None = None) -> Path:
    exe = Path(sys.executable if executable is None else executable)
    name = exe.name.lower()
    if name in {"pythonw.exe", "pyw.exe"}:
        return exe
    sibling_names = {
        "python.exe": "pythonw.exe",
        "py.exe": "pyw.exe",
    }
    sibling = sibling_names.get(name)
    if sibling is not None:
        candidate = exe.with_name(sibling)
        if candidate.is_file():
            return candidate
    which = shutil.which("pythonw") or shutil.which("pyw")
    if which is not None:
        return Path(which)
    raise ConfigError(
        "pythonw.exe was not found. Reinstall Python from python.org and tick Add python.exe to PATH."
    )


def hidden_arguments(extra_args: list[str] | None = None) -> list[str]:
    args = ["-m", "companion", "--hidden"]
    if extra_args:
        args.extend(extra_args)
    return args


def shortcut_vbs(lnk: Path, target: Path, arguments: str, workdir: Path) -> str:
    return (
        "Set s = WScript.CreateObject(\"WScript.Shell\").CreateShortcut("
        f"{_vbs_str(str(lnk))})\n"
        f"s.TargetPath = {_vbs_str(str(target))}\n"
        f"s.Arguments = {_vbs_str(arguments)}\n"
        f"s.WorkingDirectory = {_vbs_str(str(workdir))}\n"
        "s.WindowStyle = 7\n"
        "s.Save\n"
    )


def create_shortcut(lnk: Path, target: Path, arguments: str, workdir: Path) -> None:
    lnk.parent.mkdir(parents=True, exist_ok=True)
    script = lnk.parent / SHORTCUT_VBS_NAME
    script.write_bytes(shortcut_vbs(lnk, target, arguments, workdir).encode("utf-16"))
    try:
        completed = subprocess.run(
            ["cscript", "//nologo", str(script)],
            check=False,
            capture_output=True,
            text=True,
        )
    finally:
        try:
            script.unlink()
        except OSError:
            pass
    if completed.returncode != 0:
        err = (completed.stderr or completed.stdout or "cscript failed").strip()
        raise ConfigError(f"could not create startup shortcut: {err}")


def is_running(home: Path | None = None) -> bool:
    lock = InstanceLock(lock_file(home))
    if lock.acquire():
        lock.release()
        return False
    return True


def is_running_at(output_dir: Path) -> bool:
    lock_path = output_dir / LOCK_NAME
    if not lock_path.is_file():
        return False
    lock = InstanceLock(lock_path)
    if lock.acquire():
        lock.release()
        return False
    return True


def request_stop(home: Path | None = None) -> None:
    request_stop_at(service_dir(home))


def request_stop_at(output_dir: Path) -> None:
    path = output_dir / STOP_NAME
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("stop\n", encoding="utf-8")


def clear_stop(home: Path | None = None) -> None:
    clear_stop_at(service_dir(home))


def clear_stop_at(output_dir: Path) -> None:
    try:
        (output_dir / STOP_NAME).unlink()
    except FileNotFoundError:
        return


def stop_running_at(
    output_dir: Path,
    *,
    running: Callable[[], bool] | None = None,
    kill: Callable[[int], None] | None = None,
    wait: Callable[[float], None] = time.sleep,
    timeout: float = 8.0,
) -> bool:
    def currently_running() -> bool:
        if running is not None:
            return running()
        return is_running_at(output_dir)

    if not currently_running():
        return False
    request_stop_at(output_dir)
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if not currently_running():
            break
        wait(0.1)
    if currently_running():
        pid = InstanceLock(output_dir / LOCK_NAME).pid()
        if pid is not None:
            killer = _kill_pid if kill is None else kill
            killer(pid)
            kill_deadline = time.monotonic() + 2.0
            while currently_running() and time.monotonic() < kill_deadline:
                wait(0.1)
    clear_stop_at(output_dir)
    return True


def configure_watch_log(home: Path | None = None, *, hidden: bool) -> Path:
    path = log_file(home)
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.is_file() and path.stat().st_size > LOG_MAX_BYTES:
        old = path.with_suffix(".log.old")
        try:
            old.unlink()
        except FileNotFoundError:
            pass
        path.replace(old)
    handle = open(path, "a", encoding="utf-8", buffering=1)
    stamped = _Timestamped(handle)
    stdout = sys.stdout
    stderr = sys.stderr
    if hidden or stdout is None:
        sys.stdout = stamped if stdout is None else _Tee(stdout, stamped)
    else:
        sys.stdout = _Tee(stdout, stamped)
    if hidden or stderr is None:
        sys.stderr = stamped if stderr is None else _Tee(stderr, stamped)
    else:
        sys.stderr = _Tee(stderr, stamped)
    return path


def spawn_hidden(
    pythonw: Path,
    extra_args: list[str],
    workdir: Path,
) -> None:
    command = [str(pythonw), *hidden_arguments(extra_args)]
    if sys.platform == "win32":
        subprocess.Popen(
            command,
            cwd=str(workdir),
            close_fds=True,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            creationflags=DETACHED_PROCESS | CREATE_NEW_PROCESS_GROUP | CREATE_NO_WINDOW,
        )
    else:
        subprocess.Popen(
            command,
            cwd=str(workdir),
            close_fds=True,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )


def install(
    extra_args: list[str],
    *,
    workdir: Path | None = None,
    home: Path | None = None,
    appdata: str | None = None,
    pythonw: Path | None = None,
    platform: str | None = None,
    create: Callable[[Path, Path, str, Path], None] | None = None,
    spawn: Callable[[Path, list[str], Path], None] | None = None,
    running: Callable[[], bool] | None = None,
    stop_at: Callable[[Path], bool] | None = None,
    restart: bool = False,
) -> int:
    host = sys.platform if platform is None else platform
    if host != "win32":
        print("Install is only for Windows.", file=sys.stderr)
        return EXIT_CONFIG
    root = default_workdir(home) if workdir is None else workdir
    try:
        target = pythonw if pythonw is not None else resolve_pythonw()
        lnk = startup_shortcut_path(appdata)
        arguments = subprocess.list2cmdline(hidden_arguments(extra_args))
        maker = create_shortcut if create is None else create
        maker(lnk, target, arguments, root)
        _remove_startup_file(startup_dir(appdata) / LEGACY_SHORTCUT_NAME)
        _remove_startup_file(startup_dir(appdata) / LEGACY_SHORTCUT_VBS)
        prepare_home(home, stop_at=stop_at)
    except ConfigError as err:
        print(err, file=sys.stderr)
        return EXIT_CONFIG
    print(f"Installed. Starts at login: {lnk}")
    check_running = running if running is not None else (lambda: is_running(home))
    already = check_running()
    if already and restart:
        stopper = stop_running_at if stop_at is None else stop_at
        stopper(service_dir(home))
        if check_running():
            print(
                "Could not stop the running watcher. Quit Huck from the system tray and try again.",
                file=sys.stderr,
            )
            return EXIT_CONFIG
        already = False
    if already:
        print("Watcher is already running.")
    else:
        starter = spawn_hidden if spawn is None else spawn
        starter(target, extra_args, root)
        print("Watcher is running in the background.")
    print(f"Log: {log_file(home)}")
    print("Look for a Huck icon in the system tray (click ^ if it is hidden).")
    return EXIT_OK


def uninstall(
    *,
    home: Path | None = None,
    appdata: str | None = None,
    platform: str | None = None,
    running: Callable[[], bool] | None = None,
    kill: Callable[[int], None] | None = None,
    wait: Callable[[float], None] = time.sleep,
    timeout: float = 8.0,
) -> int:
    host = sys.platform if platform is None else platform
    if host != "win32":
        print("Uninstall is only for Windows.", file=sys.stderr)
        return EXIT_CONFIG
    try:
        folder = startup_dir(appdata)
    except ConfigError as err:
        print(err, file=sys.stderr)
        return EXIT_CONFIG
    removed = False
    for name in (SHORTCUT_NAME, SHORTCUT_VBS_NAME, LEGACY_SHORTCUT_NAME, LEGACY_SHORTCUT_VBS):
        path = folder / name
        if _remove_startup_file(path):
            print(f"Removed {path}")
            removed = True
    if not removed:
        print("No startup shortcut found.")
    stopped = stop_running_at(
        service_dir(home),
        running=running,
        kill=kill,
        wait=wait,
        timeout=timeout,
    )
    stopped = (
        stop_running_at(
            legacy_service_dir(home),
            kill=kill,
            wait=wait,
            timeout=timeout,
        )
        or stopped
    )
    if stopped:
        print("Stopped the watcher.")
    clear_stop(home)
    clear_stop_at(legacy_service_dir(home))
    print("Uninstalled. It will not start at login.")
    return EXIT_OK


def _kill_pid(pid: int) -> None:
    if sys.platform == "win32":
        subprocess.run(
            ["taskkill", "/PID", str(pid), "/F"],
            check=False,
            capture_output=True,
        )
        return
    os.kill(pid, 15)


def _vbs_str(value: str) -> str:
    return '"' + value.replace('"', '""') + '"'


def _remove_startup_file(path: Path) -> bool:
    if not path.is_file():
        return False
    path.unlink()
    return True
