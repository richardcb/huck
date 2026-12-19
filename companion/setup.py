from __future__ import annotations

import argparse
import contextlib
import io
import json
import os
import shlex
import shutil
import subprocess
import sys
import tempfile
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from companion.paths import DEFAULT_OUTPUT_DIR, DEFAULT_WOW_ROOT, ConfigError
from companion.service import EXIT_CONFIG, EXIT_OK, install, repo_root

SERVER_KEY = "huck"

SUPPORTED_AGENTS: tuple[str, ...] = (
    "claude-desktop",
    "claude-code",
    "cursor",
    "codex",
    "antigravity",
    "generic",
)

JSON_APPLY_AGENTS = frozenset({"claude-desktop", "cursor", "antigravity"})

AGENT_LABELS: dict[str, str] = {
    "claude-desktop": "Claude Desktop",
    "claude-code": "Claude Code (CLI)",
    "cursor": "Cursor",
    "codex": "Codex",
    "antigravity": "Antigravity",
    "generic": "Other / Generic MCP client",
}

_WINDOWS_WOW_CANDIDATES: tuple[Path, ...] = (
    Path(r"C:\Program Files (x86)\World of Warcraft"),
    Path(r"C:\Program Files\World of Warcraft"),
    Path(r"D:\Games\World of Warcraft"),
    Path(r"D:\World of Warcraft"),
    Path(r"E:\Games\World of Warcraft"),
)

_MACOS_WOW_CANDIDATES: tuple[Path, ...] = (
    Path("/Applications/World of Warcraft"),
)


def default_wow_root_for_platform(platform: str | None = None) -> Path:
    host = sys.platform if platform is None else platform
    if host == "darwin":
        return Path("/Applications/World of Warcraft")
    return DEFAULT_WOW_ROOT


def _is_windows_abs(text: str) -> bool:
    return (
        (len(text) >= 3 and text[0].isalpha() and text[1] == ":" and text[2] in ("\\", "/"))
        or text.startswith("\\\\")
    )


def _resolve_user_path(path: Path) -> Path:
    raw = str(path)
    if _is_windows_abs(raw):
        return path
    expanded = path.expanduser()
    if expanded.is_absolute():
        return expanded
    return expanded.resolve()


@dataclass(frozen=True)
class McpServerSpec:
    command: str
    args: tuple[str, ...]
    env: dict[str, str]

    def to_mcp_entry(self) -> dict[str, Any]:
        entry: dict[str, Any] = {
            "command": self.command,
            "args": list(self.args),
        }
        if self.env:
            entry["env"] = dict(self.env)
        return entry


@dataclass(frozen=True)
class RenderedConfig:
    agent: str
    label: str
    format: str
    content: str
    config_path: Path | None
    can_apply: bool
    instructions: str


def detect_wow_roots(
    candidates: Sequence[Path] | None = None,
    *,
    platform: str | None = None,
) -> list[Path]:
    host = sys.platform if platform is None else platform
    if candidates is not None:
        pool: Sequence[Path] = candidates
    elif host == "win32":
        pool = _WINDOWS_WOW_CANDIDATES
    elif host == "darwin":
        pool = _MACOS_WOW_CANDIDATES
    else:
        pool = ()
    found: list[Path] = []
    seen: set[Path] = set()
    for root in pool:
        if root in seen:
            continue
        seen.add(root)
        try:
            if (root / "_forever_").is_dir():
                found.append(root)
        except OSError:
            continue
    return found


def find_huck_mcp_binary(*, executable: Path | None = None, platform: str | None = None) -> Path | None:
    host = sys.platform if platform is None else platform
    names = ("huck-mcp.exe", "huck-mcp") if host == "win32" else ("huck-mcp",)
    exe = Path(sys.executable if executable is None else executable)
    for name in names:
        sibling = exe.parent / name
        if sibling.is_file():
            return sibling
    for name in names:
        located = shutil.which(name)
        if located:
            return Path(located)
    return None


def build_mcp_spec(
    *,
    wow_root: Path | None = None,
    output_dir: Path | None = None,
    allow_writes: bool = False,
    executable: Path | None = None,
    huck_mcp_bin: Path | None = None,
    use_installed_binary: bool | None = None,
    workdir: Path | None = None,
    platform: str | None = None,
) -> McpServerSpec:
    host = sys.platform if platform is None else platform
    extra_args: list[str] = ["--source", "local"]
    resolved_output = _resolve_user_path(output_dir) if output_dir is not None else None
    resolved_wow = _resolve_user_path(wow_root) if wow_root is not None else None
    if resolved_output is not None and resolved_output != DEFAULT_OUTPUT_DIR:
        extra_args.extend(["--output", str(resolved_output)])
    if resolved_wow is not None and resolved_wow != DEFAULT_WOW_ROOT:
        extra_args.extend(["--wow-root", str(resolved_wow)])
    if allow_writes:
        extra_args.append("--allow-writes")

    binary = huck_mcp_bin
    if binary is None and use_installed_binary is not False:
        binary = find_huck_mcp_binary(executable=executable, platform=host)

    if binary is not None and use_installed_binary is not False:
        return McpServerSpec(
            command=str(binary),
            args=tuple(extra_args),
            env={"PYTHONIOENCODING": "utf-8"},
        )

    root = repo_root() if workdir is None else workdir
    env = {
        "PYTHONPATH": str(root),
        "PYTHONIOENCODING": "utf-8",
    }
    if host == "win32":
        return McpServerSpec(
            command="py",
            args=("-3", "-m", "companion.mcp", *extra_args),
            env=env,
        )
    py_exe = str(Path(sys.executable if executable is None else executable))
    return McpServerSpec(
        command=py_exe,
        args=("-m", "companion.mcp", *extra_args),
        env=env,
    )


def agent_config_path(
    agent: str,
    *,
    home: Path | None = None,
    appdata: str | None = None,
    localappdata: str | None = None,
    platform: str | None = None,
) -> Path | None:
    host = sys.platform if platform is None else platform
    user_home = Path.home() if home is None else home
    if agent == "claude-desktop":
        if host == "win32":
            raw_local = localappdata if localappdata is not None else os.environ.get("LOCALAPPDATA")
            local_base = Path(raw_local) if raw_local else (user_home / "AppData" / "Local")
            raw_roaming = appdata if appdata is not None else os.environ.get("APPDATA")
            roaming_base = Path(raw_roaming) if raw_roaming else (user_home / "AppData" / "Roaming")
            default_cfg = roaming_base / "Claude" / "claude_desktop_config.json"

            existing: list[tuple[float, Path]] = []
            candidates: list[Path] = [default_cfg]
            claude_data = local_base / "Claude-Data"
            try:
                if claude_data.is_dir():
                    candidates.append(claude_data / "claude_desktop_config.json")
                    candidates.extend(sorted(claude_data.glob("*/claude_desktop_config.json")))
            except OSError:
                pass
            packages = local_base / "Packages"
            try:
                if packages.is_dir():
                    for pattern in ("AnthropicPBC.Claude_*", "Claude_*"):
                        candidates.extend(
                            sorted(packages.glob(f"{pattern}/LocalCache/Roaming/Claude/claude_desktop_config.json"))
                        )
            except OSError:
                pass
            for candidate in candidates:
                try:
                    if candidate.is_file():
                        existing.append((candidate.stat().st_mtime, candidate))
                except OSError:
                    continue
            if existing:
                existing.sort(key=lambda pair: pair[0], reverse=True)
                return existing[0][1]
            return default_cfg
        if host == "darwin":
            return user_home / "Library" / "Application Support" / "Claude" / "claude_desktop_config.json"
        return user_home / ".config" / "Claude" / "claude_desktop_config.json"
    if agent == "cursor":
        return user_home / ".cursor" / "mcp.json"
    if agent == "antigravity":
        return user_home / ".gemini" / "config" / "mcp_config.json"
    if agent == "codex":
        return user_home / ".codex" / "config.toml"
    return None


def _format_cli_command(parts: Sequence[str], *, platform: str) -> str:
    if platform == "win32":
        return subprocess.list2cmdline(list(parts))
    return shlex.join(parts)


def _render_codex_toml(spec: McpServerSpec) -> str:
    lines = [
        f"[mcp_servers.{SERVER_KEY}]",
        f"command = {json.dumps(spec.command)}",
        f"args = {json.dumps(list(spec.args))}",
    ]
    if spec.env:
        lines.append("")
        lines.append(f"[mcp_servers.{SERVER_KEY}.env]")
        for key, value in spec.env.items():
            lines.append(f"{key} = {json.dumps(value)}")
    return "\n".join(lines) + "\n"


def render_agent_config(
    agent: str,
    spec: McpServerSpec,
    *,
    home: Path | None = None,
    appdata: str | None = None,
    localappdata: str | None = None,
    platform: str | None = None,
) -> RenderedConfig:
    if agent not in SUPPORTED_AGENTS:
        supported = ", ".join(SUPPORTED_AGENTS)
        raise ConfigError(f"Unsupported agent {agent!r}. Choose one of: {supported}")
    host = sys.platform if platform is None else platform
    label = AGENT_LABELS[agent]
    path = agent_config_path(agent, home=home, appdata=appdata, localappdata=localappdata, platform=host)

    if agent == "claude-code":
        cmd_parts: list[str] = ["claude", "mcp", "add", "--scope", "user", SERVER_KEY]
        for key, value in spec.env.items():
            cmd_parts.extend(["-e", f"{key}={value}"])
        cmd_parts.append("--")
        cmd_parts.append(spec.command)
        cmd_parts.extend(spec.args)
        content = _format_cli_command(cmd_parts, platform=host)
        note = (
            "Run this command in Command Prompt (not PowerShell, whose claude shim drops '--'):"
            if host == "win32"
            else "Run this command in your terminal:"
        )
        return RenderedConfig(
            agent=agent,
            label=label,
            format="cli",
            content=content,
            config_path=None,
            can_apply=False,
            instructions=note,
        )

    if agent == "codex":
        return RenderedConfig(
            agent=agent,
            label=label,
            format="toml",
            content=_render_codex_toml(spec),
            config_path=path,
            can_apply=False,
            instructions=f"Add this block to {path}:",
        )

    payload = {"mcpServers": {SERVER_KEY: spec.to_mcp_entry()}}
    content = json.dumps(payload, indent=2) + "\n"
    can_apply = agent in JSON_APPLY_AGENTS and path is not None
    if path is not None:
        instructions = f"Merge into {path} (or re-run with --apply) and restart {label}:"
    else:
        instructions = "Add this server block to your MCP client's configuration:"
    return RenderedConfig(
        agent=agent,
        label=label,
        format="json",
        content=content,
        config_path=path,
        can_apply=can_apply,
        instructions=instructions,
    )


def apply_json_mcp_config(
    config_path: Path,
    server_name: str,
    entry: Mapping[str, Any],
) -> Path | None:
    backup_path: Path | None = None
    data: dict[str, Any] = {}
    if config_path.exists():
        try:
            raw = config_path.read_text(encoding="utf-8")
        except OSError as err:
            raise ConfigError(f"Could not read {config_path}: {err}") from err
        if raw.strip():
            try:
                parsed = json.loads(raw)
            except json.JSONDecodeError as err:
                raise ConfigError(
                    f"{config_path} is not valid JSON ({err.msg} at line {err.lineno}); left untouched."
                ) from err
            if not isinstance(parsed, dict):
                raise ConfigError(f"{config_path} must contain a JSON object at top level; left untouched.")
            data = parsed
        servers = data.get("mcpServers")
        if servers is not None and not isinstance(servers, dict):
            raise ConfigError(f"{config_path} has a non-object 'mcpServers' field; left untouched.")
        backup_path = config_path.with_name(config_path.name + ".bak")
        try:
            backup_path.write_text(raw, encoding="utf-8")
        except OSError as err:
            raise ConfigError(f"Could not write backup {backup_path}: {err}") from err

    servers_map = dict(data.get("mcpServers") or {})
    servers_map[server_name] = dict(entry)
    data["mcpServers"] = servers_map
    rendered = json.dumps(data, indent=2) + "\n"

    config_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path: Path | None = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w",
            encoding="utf-8",
            dir=config_path.parent,
            prefix=f".{config_path.name}.",
            suffix=".tmp",
            delete=False,
        ) as handle:
            tmp_path = Path(handle.name)
            handle.write(rendered)
        os.replace(tmp_path, config_path)
    except OSError as err:
        if tmp_path is not None and tmp_path.exists():
            try:
                tmp_path.unlink()
            except OSError:
                pass
        raise ConfigError(f"Could not write {config_path}: {err}") from err
    return backup_path


def _parse_setup_args(argv: list[str] | None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="huck-setup",
        description="Set up the Huck Companion watcher and connect your AI agent via local MCP.",
    )
    parser.add_argument(
        "--agent",
        choices=SUPPORTED_AGENTS,
        default=None,
        help="AI agent to configure. Omit for an interactive picker.",
    )
    parser.add_argument(
        "--wow-root",
        type=Path,
        default=None,
        help=f"World of Warcraft install folder. Default: auto-detect or {DEFAULT_WOW_ROOT}",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=DEFAULT_OUTPUT_DIR,
        help=f"Folder for Huck snapshots and history. Default: {DEFAULT_OUTPUT_DIR}",
    )
    parser.add_argument(
        "--allow-writes",
        action="store_true",
        help="Include --allow-writes in the generated MCP config (off by default).",
    )
    parser.add_argument(
        "--apply",
        action="store_true",
        help="Automatically merge the Huck MCP server into the agent's JSON config file (with a .bak backup).",
    )
    parser.add_argument(
        "--no-install-watcher",
        action="store_true",
        help="Skip installing/starting the Windows background watcher.",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        help="Print a machine-readable JSON summary.",
    )
    return parser.parse_args(argv)


def _prompt_agent(
    prompt: Callable[[str], str],
    out: Callable[[str], None],
) -> str:
    out("\nChoose the AI agent you want to connect to Huck:")
    for idx, key in enumerate(SUPPORTED_AGENTS, start=1):
        out(f"  {idx}. {AGENT_LABELS[key]} ({key})")
    while True:
        choice = prompt(f"Enter 1-{len(SUPPORTED_AGENTS)} [1]: ").strip().lower()
        if not choice:
            return SUPPORTED_AGENTS[0]
        if choice.isdigit():
            num = int(choice)
            if 1 <= num <= len(SUPPORTED_AGENTS):
                return SUPPORTED_AGENTS[num - 1]
        if choice in SUPPORTED_AGENTS:
            return choice
        out(f"Please enter a number from 1 to {len(SUPPORTED_AGENTS)}.")


def run_setup(
    argv: list[str] | None = None,
    *,
    platform: str | None = None,
    home: Path | None = None,
    appdata: str | None = None,
    localappdata: str | None = None,
    wow_candidates: Sequence[Path] | None = None,
    huck_mcp_bin: Path | None = None,
    use_installed_binary: bool | None = None,
    workdir: Path | None = None,
    install_fn: Callable[[list[str]], int] | None = None,
    prompt_fn: Callable[[str], str] | None = None,
    print_fn: Callable[[str], None] = print,
    is_tty: bool | None = None,
) -> int:
    args = _parse_setup_args(argv)
    host = sys.platform if platform is None else platform
    interactive = args.agent is None and (sys.stdin.isatty() if is_tty is None else is_tty) and not args.json
    asker = input if prompt_fn is None else prompt_fn

    output_dir = _resolve_user_path(args.output)
    platform_default_wow = default_wow_root_for_platform(host)
    wow_root: Path | None = _resolve_user_path(args.wow_root) if args.wow_root is not None else None
    detected: list[Path] = []
    if wow_root is None:
        detected = detect_wow_roots(wow_candidates, platform=host)
        if len(detected) >= 1:
            wow_root = _resolve_user_path(detected[0])
            if not args.json:
                if len(detected) == 1:
                    print_fn(f"Detected WoW Forever at: {wow_root}")
                else:
                    others = ", ".join(str(p) for p in detected[1:])
                    print_fn(f"Detected WoW Forever at: {wow_root} (others: {others})")
        else:
            wow_root = platform_default_wow
            if not args.json:
                print_fn(f"WoW Forever folder not auto-detected; using default: {wow_root}")
                print_fn("  (Pass --wow-root <path> if your game is installed elsewhere.)")

    watcher_installed = False
    if host == "win32" and not args.no_install_watcher:
        extra: list[str] = []
        if wow_root != DEFAULT_WOW_ROOT:
            extra.extend(["--wow-root", str(wow_root)])
        if output_dir != DEFAULT_OUTPUT_DIR:
            extra.extend(["--output", str(output_dir)])
        installer: Callable[[list[str]], int] = (
            (lambda flags: install(flags, home=home, appdata=appdata, restart=True))
            if install_fn is None
            else install_fn
        )
        if args.json:
            with contextlib.redirect_stdout(io.StringIO()):
                code = installer(extra)
        else:
            code = installer(extra)
        if code != EXIT_OK:
            return code
        watcher_installed = True

    agent: str = args.agent or (
        _prompt_agent(asker, print_fn) if interactive else "generic"
    )

    spec = build_mcp_spec(
        wow_root=wow_root,
        output_dir=output_dir,
        allow_writes=args.allow_writes,
        huck_mcp_bin=huck_mcp_bin,
        use_installed_binary=use_installed_binary,
        workdir=workdir,
        platform=host,
    )
    rendered = render_agent_config(
        agent,
        spec,
        home=home,
        appdata=appdata,
        localappdata=localappdata,
        platform=host,
    )

    applied_path: Path | None = None
    backup_path: Path | None = None
    apply_note: str | None = None
    should_apply = bool(args.apply)
    if not should_apply and interactive and rendered.can_apply and rendered.config_path is not None:
        answer = asker(f"\nWrite this into {rendered.config_path} now? [Y/n]: ").strip().lower()
        should_apply = answer in ("", "y", "yes")

    if should_apply:
        if not rendered.can_apply or rendered.config_path is None:
            apply_note = f"--apply is not supported for {rendered.label}; copy the rendered snippet manually."
            if not args.json:
                print_fn(f"Note: {apply_note}")
        else:
            try:
                backup_path = apply_json_mcp_config(rendered.config_path, SERVER_KEY, spec.to_mcp_entry())
                applied_path = rendered.config_path
            except ConfigError as err:
                print(err, file=sys.stderr)
                return EXIT_CONFIG

    if args.json:
        summary: dict[str, Any] = {
            "agent": rendered.agent,
            "wowRoot": str(wow_root),
            "detectedWowRoots": [str(p) for p in detected],
            "watcherInstalled": watcher_installed,
            "configPath": str(rendered.config_path) if rendered.config_path is not None else None,
            "applied": applied_path is not None,
            "backupPath": str(backup_path) if backup_path is not None else None,
            "mcpServer": spec.to_mcp_entry(),
            "rendered": rendered.content,
        }
        if apply_note is not None:
            summary["applyNote"] = apply_note
        print_fn(json.dumps(summary, indent=2))
        return EXIT_OK

    if applied_path is not None:
        print_fn(f"\nConfigured {rendered.label} at: {applied_path}")
        if backup_path is not None:
            print_fn(f"Backup saved to: {backup_path}")
        print_fn(f"Restart {rendered.label} to load the 'huck' MCP server.")
    else:
        print_fn(f"\n{rendered.instructions}\n")
        print_fn(rendered.content.rstrip("\n"))

    return EXIT_OK


def main(argv: list[str] | None = None) -> int:
    return run_setup(argv)


if __name__ == "__main__":
    raise SystemExit(main())
