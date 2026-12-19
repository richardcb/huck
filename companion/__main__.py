from __future__ import annotations

import argparse
import sys
import threading
import time
from pathlib import Path

from companion.history import assert_never
from companion.ingest import IngestResult, ingest_file, reconcile_output
from companion.legacy import LEGACY_SAVED_VARIABLES_NAME
from companion.mcp import run_namespace
from companion.migrate import migrate_saved_variables
from companion.paths import (
    DEFAULT_OUTPUT_DIR,
    DEFAULT_WOW_ROOT,
    SAVED_VARIABLES_NAME,
    ConfigError,
    resolve_saved_variables,
)
from companion.publish import (
    DEFAULT_PUBLISH_DEBOUNCE,
    Publisher,
    build_publisher,
    parse_github_branch,
    parse_github_repo,
    redact,
)
from companion.service import (
    EXIT_CONFIG,
    EXIT_OK,
    InstanceLock,
    Stopper,
    WatcherStatus,
    clear_stop,
    configure_watch_log,
    install,
    lock_file,
    log_file,
    prepare_home,
    uninstall,
)
from companion.setup import SUPPORTED_AGENTS, run_setup
from companion.tray import run_tray, tray_supported

EXIT_BAD_FILE = 2
EXIT_MISSING = 3


def extra_watch_args_from_namespace(args: argparse.Namespace) -> list[str]:
    flags: list[str] = []
    if args.wow_root is not None:
        flags.extend(["--wow-root", str(args.wow_root)])
    if args.account:
        flags.extend(["--account", args.account])
    if args.saved_variables is not None:
        flags.extend(["--saved-variables", str(args.saved_variables)])
    if args.output != DEFAULT_OUTPUT_DIR:
        flags.extend(["--output", str(args.output)])
    if args.no_publish:
        flags.append("--no-publish")
    if getattr(args, "github_repo", None):
        flags.extend(["--github-repo", args.github_repo])
    if getattr(args, "github_branch", None):
        flags.extend(["--github-branch", args.github_branch])
    return flags


def main(argv: list[str] | None = None) -> int:
    args = _parse_args(argv)
    if args.setup:
        setup_argv: list[str] = []
        if args.agent is not None:
            setup_argv.extend(["--agent", args.agent])
        if args.wow_root is not None:
            setup_argv.extend(["--wow-root", str(args.wow_root)])
        if args.output != DEFAULT_OUTPUT_DIR:
            setup_argv.extend(["--output", str(args.output)])
        if args.allow_writes:
            setup_argv.append("--allow-writes")
        if args.apply:
            setup_argv.append("--apply")
        if args.no_install_watcher:
            setup_argv.append("--no-install-watcher")
        if args.json:
            setup_argv.append("--json")
        return run_setup(setup_argv)
    if args.mcp:
        return run_namespace(args)
    if args.install and args.uninstall:
        print("Use either --install or --uninstall.", file=sys.stderr)
        return EXIT_CONFIG
    extra = extra_watch_args_from_namespace(args)
    if args.migrate:
        if args.install or args.uninstall:
            print("Use --migrate on its own.", file=sys.stderr)
            return EXIT_CONFIG
        wow_root = args.wow_root if args.wow_root is not None else DEFAULT_WOW_ROOT
        return migrate_saved_variables(wow_root)
    if args.install:
        try:
            if args.github_repo is not None:
                parse_github_repo(args.github_repo)
            if args.github_branch is not None:
                parse_github_branch(args.github_branch)
        except ConfigError as err:
            print(err, file=sys.stderr)
            return EXIT_CONFIG
        return install(extra)
    if args.uninstall:
        return uninstall()
    try:
        prepare_home()
    except ConfigError as err:
        print(err, file=sys.stderr)
        return EXIT_CONFIG
    output_dir: Path = args.output
    status = WatcherStatus(log_path=log_file())
    try:
        publisher, publish_status = build_publisher(
            enabled=not args.no_publish,
            github_repo=args.github_repo,
            github_branch=args.github_branch,
            debounce_seconds=0 if args.once else args.publish_debounce,
            log=lambda message: _on_log(message, status),
            error=lambda message: _on_error(message, status),
        )
    except ConfigError as err:
        print(err, file=sys.stderr)
        return EXIT_CONFIG
    status.set_text(publish_status)
    if args.once:
        print(publish_status, flush=True)
        try:
            saved_variables = resolve_saved_variables(
                args.wow_root, args.account, args.saved_variables
            )
        except ConfigError as err:
            print(err, file=sys.stderr)
            return EXIT_CONFIG
        if saved_variables is None:
            print("SavedVariables file not found", file=sys.stderr)
            return EXIT_MISSING
        return _run_once(saved_variables, output_dir, publisher)
    return _run_service(
        args.wow_root,
        args.account,
        args.saved_variables,
        output_dir,
        publisher,
        debounce_seconds=args.debounce,
        poll_seconds=args.poll,
        hidden=args.hidden,
        status=status,
        publish_status=publish_status,
    )


def _parse_args(argv: list[str] | None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="python -m companion",
        description="Watch Huck SavedVariables, write local JSON, and publish the coach bundle to GitHub.",
    )
    parser.add_argument(
        "--wow-root",
        type=Path,
        default=None,
        help=f"World of Warcraft install folder. Default: {DEFAULT_WOW_ROOT}",
    )
    parser.add_argument(
        "--account",
        default=None,
        help="WTF Account folder name. Needed when more than one account has a snapshot file.",
    )
    parser.add_argument(
        "--saved-variables",
        type=Path,
        default=None,
        help="Full path to Huck.lua. Overrides --wow-root and --account.",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=DEFAULT_OUTPUT_DIR,
        help=f"Folder for latest.json, history.json, and snapshots/. Default: {DEFAULT_OUTPUT_DIR}",
    )
    parser.add_argument(
        "--once",
        action="store_true",
        help="Read the file once and exit. Default is to keep watching.",
    )
    parser.add_argument(
        "--debounce",
        type=float,
        default=1.0,
        help="Seconds to wait after the last write before parsing. Default: 1.0",
    )
    parser.add_argument(
        "--poll",
        type=float,
        default=0.25,
        help=argparse.SUPPRESS,
    )
    parser.add_argument(
        "--no-publish",
        action="store_true",
        help="Write local JSON only. Do not talk to GitHub.",
    )
    parser.add_argument(
        "--github-repo",
        default=None,
        help="Optional GitHub repository (owner/repo) for publishing snapshots. Also configurable via HUCK_GITHUB_REPO.",
    )
    parser.add_argument(
        "--github-branch",
        default=None,
        help="Optional GitHub branch for snapshots (default: main). Also configurable via HUCK_GITHUB_BRANCH.",
    )
    parser.add_argument(
        "--publish-debounce",
        type=float,
        default=DEFAULT_PUBLISH_DEBOUNCE,
        help=f"Seconds to wait after the last new snapshot before committing to GitHub. Default: {DEFAULT_PUBLISH_DEBOUNCE}",
    )
    parser.add_argument(
        "--hidden",
        action="store_true",
        help="Run without a console. Log to a file and show a tray icon on Windows. Used by install.bat.",
    )
    parser.add_argument(
        "--install",
        action="store_true",
        help="Register the watcher to start silently at Windows login for this user, then start it.",
    )
    parser.add_argument(
        "--uninstall",
        action="store_true",
        help="Stop the watcher and remove the Windows login shortcut.",
    )
    parser.add_argument(
        "--mcp",
        action="store_true",
        help="Serve the local coach MCP endpoint on stdio and do not start the watcher.",
    )
    parser.add_argument(
        "--source",
        choices=("local", "github"),
        default="local",
        help="Where the MCP server reads the pinned character. Default: local. Ignored by the watcher.",
    )
    parser.add_argument(
        "--allow-writes",
        action="store_true",
        help="Let MCP write tools commit when the caller also sends confirm. Default is read-only.",
    )
    parser.add_argument(
        "--setup",
        action="store_true",
        help="Run guided one-step setup for the watcher and your AI agent MCP connection.",
    )
    parser.add_argument(
        "--agent",
        choices=SUPPORTED_AGENTS,
        default=None,
        help="Target AI agent when used with --setup.",
    )
    parser.add_argument(
        "--apply",
        action="store_true",
        help="Merge Huck MCP config into the chosen agent's JSON config when used with --setup.",
    )
    parser.add_argument(
        "--no-install-watcher",
        action="store_true",
        help="Skip installing the Windows background watcher when used with --setup.",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        help="Print a machine-readable JSON summary when used with --setup.",
    )
    parser.add_argument(
        "--migrate",
        action="store_true",
        help=(
            f"Copy {LEGACY_SAVED_VARIABLES_NAME} to {SAVED_VARIABLES_NAME} "
            "while WoW is closed. Leaves the old file in place."
        ),
    )
    return parser.parse_args(argv)


def _run_once(
    path: Path,
    output_dir: Path,
    publisher: Publisher,
) -> int:
    if not path.is_file():
        print(f"SavedVariables file not found: {path}", file=sys.stderr)
        return EXIT_MISSING
    result = ingest_file(path, output_dir, publisher)
    code = _report(result, once=True)
    if code == EXIT_OK:
        reconcile_output(output_dir, publisher)
    _publisher_close(publisher)
    return code


def _run_service(
    wow_root: Path | None,
    account: str | None,
    saved_variables: Path | None,
    output_dir: Path,
    publisher: Publisher,
    debounce_seconds: float,
    poll_seconds: float,
    hidden: bool,
    status: WatcherStatus,
    publish_status: str,
) -> int:
    home = Path.home()
    log_path = configure_watch_log(home, hidden=hidden)
    status.log_path = log_path
    print(publish_status, flush=True)
    print(f"log {log_path}", flush=True)
    lock = InstanceLock(lock_file(home))
    if not lock.acquire():
        message = "already running"
        print(message, file=sys.stderr if not hidden else sys.stdout, flush=True)
        return EXIT_OK if hidden else EXIT_CONFIG
    stopper = Stopper(home)
    try:
        if hidden and tray_supported():
            return _run_hidden_with_tray(
                wow_root,
                account,
                saved_variables,
                output_dir,
                publisher,
                debounce_seconds,
                poll_seconds,
                stopper,
                status,
                log_path,
            )
        return _run_watch(
            wow_root,
            account,
            saved_variables,
            output_dir,
            publisher,
            debounce_seconds=debounce_seconds,
            poll_seconds=poll_seconds,
            stopper=stopper,
            status=status,
        )
    finally:
        lock.release()
        clear_stop(home)


def _run_hidden_with_tray(
    wow_root: Path | None,
    account: str | None,
    saved_variables: Path | None,
    output_dir: Path,
    publisher: Publisher,
    debounce_seconds: float,
    poll_seconds: float,
    stopper: Stopper,
    status: WatcherStatus,
    log_path: Path,
) -> int:
    result: list[int] = [EXIT_OK]

    def watch() -> None:
        try:
            result[0] = _run_watch(
                wow_root,
                account,
                saved_variables,
                output_dir,
                publisher,
                debounce_seconds=debounce_seconds,
                poll_seconds=poll_seconds,
                stopper=stopper,
                status=status,
            )
        except Exception as err:
            print(f"watcher failed: {err}", file=sys.stderr, flush=True)
            result[0] = EXIT_CONFIG
            status.set_text(f"watcher failed: {err}")
        finally:
            stopper.stop()

    thread = threading.Thread(target=watch, name="forever-companion-watch", daemon=True)
    thread.start()
    try:
        run_tray(status, stopper, log_path)
    except Exception as err:
        print(f"tray unavailable: {err}", flush=True)
        print(f"running in the background. Log: {log_path}", flush=True)
        while thread.is_alive() and not stopper.should_stop():
            stopper.wait(0.5)
    stopper.stop()
    thread.join(timeout=8)
    return result[0]


def _run_watch(
    wow_root: Path | None,
    account: str | None,
    saved_variables: Path | None,
    output_dir: Path,
    publisher: Publisher,
    debounce_seconds: float,
    poll_seconds: float,
    stopper: Stopper | None = None,
    status: WatcherStatus | None = None,
) -> int:
    print(f"output {output_dir}", flush=True)
    reconcile_output(output_dir, publisher)
    path: Path | None = None
    last_sig: tuple[int, int] | None = None
    last_ingest_sig: tuple[int, int] | None = None
    quiet_since: float | None = None
    missing_logged = False
    watching_logged = False
    try:
        while True:
            if stopper is not None and stopper.should_stop():
                break
            if path is None:
                try:
                    resolved = resolve_saved_variables(
                        wow_root, account, saved_variables, missing="wait"
                    )
                except ConfigError as err:
                    print(err, file=sys.stderr)
                    if status is not None:
                        status.set_text(str(err))
                    return EXIT_CONFIG
                if resolved is not None:
                    path = resolved
                    last_sig = None
                    last_ingest_sig = None
                    quiet_since = None
                    watching_logged = False
            if path is None or _signature(path) is None:
                if not missing_logged:
                    print("waiting for Huck.lua", flush=True)
                    missing_logged = True
                    if status is not None:
                        status.set_text("waiting for Huck.lua")
                _idle(publisher, poll_seconds, stopper)
                continue
            if not watching_logged:
                print(f"watching {path}", flush=True)
                watching_logged = True
                if status is not None:
                    status.set_text("watching (WoW can be closed)")
            missing_logged = False
            sig = _signature(path)
            now = time.monotonic()
            if sig is None:
                _idle(publisher, poll_seconds, stopper)
                continue
            if sig != last_sig:
                last_sig = sig
                quiet_since = now
                _idle(publisher, poll_seconds, stopper)
                continue
            if quiet_since is None or (now - quiet_since) < debounce_seconds:
                _idle(publisher, poll_seconds, stopper)
                continue
            if sig == last_ingest_sig:
                _idle(publisher, poll_seconds, stopper)
                continue
            result = ingest_file(path, output_dir, publisher)
            if not result.retry_same_file:
                last_ingest_sig = sig
            _report(result, once=False, status=status)
            _idle(publisher, poll_seconds, stopper)
    except KeyboardInterrupt:
        pass
    _publisher_close(publisher)
    print("stopped", flush=True)
    return EXIT_OK


def _idle(
    publisher: Publisher,
    poll_seconds: float,
    stopper: Stopper | None = None,
) -> None:
    _publisher_tick(publisher)
    if stopper is None:
        time.sleep(poll_seconds)
        return
    if stopper.should_stop():
        return
    stopper.wait(poll_seconds)


def _publisher_tick(publisher: Publisher) -> None:
    try:
        publisher.tick()
    except Exception as err:
        print(f"publish failed: {redact(str(err), None)}", file=sys.stderr, flush=True)


def _publisher_close(publisher: Publisher) -> None:
    try:
        publisher.close()
    except KeyboardInterrupt:
        return
    except Exception as err:
        print(f"publish failed: {redact(str(err), None)}", file=sys.stderr, flush=True)


def _signature(path: Path) -> tuple[int, int] | None:
    try:
        st = path.stat()
    except OSError:
        return None
    return (st.st_mtime_ns, st.st_size)


def _report(result: IngestResult, once: bool, status: WatcherStatus | None = None) -> int:
    if result.error:
        print(f"latest failed: {redact(result.error, None)}", file=sys.stderr, flush=True)
        if status is not None:
            status.set_text(result.error)
        if result.retry_same_file:
            return EXIT_OK if not once else EXIT_BAD_FILE
    outcome = result.status
    if outcome == "emitted" and result.snapshot is not None:
        trigger = result.snapshot.get("trigger")
        captured = result.snapshot.get("capturedAt")
        print(f"wrote latest.json trigger={trigger} capturedAt={captured}", flush=True)
        if status is not None:
            status.set_wrote(f"{trigger} {captured}")
        return EXIT_OK
    if outcome == "emitted":
        print("wrote latest.json", flush=True)
        return EXIT_OK
    if outcome == "history":
        if not result.retry_same_file:
            print("wrote history.json", flush=True)
            if status is not None:
                status.set_text("wrote history.json")
        return EXIT_OK
    if outcome == "unchanged":
        if once:
            print("unchanged", flush=True)
        return EXIT_OK
    if outcome == "empty":
        print("no latest snapshot yet", flush=True)
        return EXIT_OK
    if outcome == "parse_error":
        print(result.error or outcome, file=sys.stderr)
        if status is not None:
            status.set_text(result.error or outcome)
        return EXIT_BAD_FILE
    if outcome == "schema_error":
        print(result.error or outcome, file=sys.stderr)
        if status is not None:
            status.set_text(result.error or outcome)
        return EXIT_BAD_FILE
    assert_never(outcome)


def _on_log(message: str, status: WatcherStatus) -> None:
    print(message, flush=True)
    if message.startswith("published bundle"):
        status.set_published(message.removeprefix("published bundle").strip() or message)


def _on_error(message: str, status: WatcherStatus) -> None:
    print(message, file=sys.stderr, flush=True)
    status.set_text(message)


if __name__ == "__main__":
    sys.exit(main())
