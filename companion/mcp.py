from __future__ import annotations

import argparse
import base64
import hashlib
import json
import re
import sys
import time
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable, Mapping, TextIO

from companion.bundle import contract_dir
from companion.coach import build_caveats, project_sessions, select_baseline, select_session
from companion.gamedata import GameDataError, GameDataStore
from companion.git import GitHubGit
from companion.history import (
    CharacterKey,
    HistoryDoc,
    parse_history_object,
    project_rate,
    project_xp,
)
from companion.journal import (
    build_character_journal,
    coverage_to_json,
    entry_to_json,
    highlights_to_json,
    render_journal_md,
)
from companion.memory import (
    CATEGORIES,
    NOTE_ID_PATTERN,
    STATUSES,
    JournalDoc,
    MemoryError,
    NotesDoc,
    append_entry,
    empty_journal,
    empty_notes,
    encode_journal,
    encode_notes,
    memory_relative,
    missing_journal,
    missing_notes,
    parse_entry_body,
    parse_journal,
    parse_note_body,
    parse_notes,
    remove_note,
    resolve_note,
    upsert_note,
)
from companion.milestones import MILESTONE_KINDS, MILESTONE_SCHEMA_VERSION, milestone_to_json
from companion.paths import DEFAULT_OUTPUT_DIR, DEFAULT_WOW_ROOT, ConfigError
from companion.publish import HttpTransport, load_token, redact, resolve_github_target
from companion.screen import (
    DEFAULT_MAX_WIDTH,
    MAX_MAX_WIDTH,
    MIN_MAX_WIDTH,
    CaptureError,
    CaptureResult,
    ScreenCapturer,
    Win32WindowCapturer,
    read_latest_client_screenshot,
)
from companion.store import (
    CharacterPin,
    CharacterStore,
    GitHubStore,
    LocalStore,
    StoreError,
)

PROTOCOL_VERSION = "2024-11-05"
MESSAGE_LIMIT = 256 * 1024
SERVER_NAME = "huck-coach"
PARSE_ERROR = -32700
INVALID_REQUEST = -32600
METHOD_NOT_FOUND = -32601
INVALID_PARAMS = -32602
INTERNAL_ERROR = -32603
EVENT_LIMIT_DEFAULT = 50
EVENT_LIMIT_MAX = 200
VERDICT_LIMIT = 80
LEDGER_LIMIT = 200
JOURNAL_READ_MAX = 100
MILESTONE_LIMIT_DEFAULT = 50
MILESTONE_LIMIT_MAX = 200
JOURNAL_ENTRY_DEFAULT = 20
JOURNAL_ENTRY_MAX = 30
ROLES = ("sample", "summary", "ledger")
ROLE_FIELDS = {"sample": "samples", "summary": "summaries", "ledger": "ledger"}
PROMPT_NAME = "huck-coach-playbook"
SKILL_NAME = "huck-coach"
SKILL_URI = "skill://huck-coach/SKILL.md"
SKILLS_EXTENSION = "io.modelcontextprotocol/skills"
SKILLS_TTL_MS = 300_000
SKILLS_CACHE_SCOPE = "public"
PLAYBOOK_RELATIVE = Path("skills") / "huck-coach" / "SKILL.md"
INVENTORY_LOCATIONS = ("bags", "bank", "equipped", "all")
INVENTORY_LIMIT_DEFAULT = 100
INVENTORY_LIMIT_MAX = 300
LOOKUP_LIMIT_DEFAULT = 10
LOOKUP_LIMIT_MAX = 25
QUERY_MAX = 100
WAIT_TIMEOUT_DEFAULT = 30
WAIT_TIMEOUT_MAX = 60
WAIT_POLL_SECONDS = 0.5
WAIT_REMOTE_NOTE = "Waiting is only supported with --source local. This was one read of the published branch."
LOCATION_KEYS = ("zone", "subzone", "mapName", "uiMapId", "x", "y", "inInstance", "instanceType")
SESSION_KEYS = (
    "sessionId",
    "observedAt",
    "close",
    "sessionSeconds",
    "xp",
    "netCashCopper",
    "goldPerHour",
    "xpPerHour",
    "valid",
    "cached",
    "gap",
    "cashBaselineValid",
)
QUEST_KEYS = ("questId", "title", "level", "isComplete", "isFailed", "zone", "header")
OBJECTIVE_KEYS = ("text", "type", "have", "need", "finished")
PROFESSION_KEYS = ("name", "rank", "maxRank")

_FRONTMATTER_RE = re.compile(r"\A---\r?\n(.*?)\r?\n---\r?\n?(.*)\Z", re.DOTALL)
_LINK_NAME_RE = re.compile(r"\|h\[([^\]]+)\]\|h")


class RpcFault(Exception):
    def __init__(self, code: int, reason: str) -> None:
        self.code = code
        self.reason = reason
        super().__init__(reason)


class ToolFailure(Exception):
    def __init__(self, code: str, *, reason: str | None = None, status: int | None = None) -> None:
        self.code = code
        self.reason = reason or code
        self.status = status
        super().__init__(code)


@dataclass
class Session:
    store: CharacterStore
    allow_writes: bool
    utcnow: Callable[[], datetime]
    token: str | None = None
    skills: bool = False
    source: str = "local"
    wow_root: Path | None = None
    capturer: ScreenCapturer | None = None
    game_data: GameDataStore | None = None
    sleep: Callable[[float], None] = time.sleep
    monotonic: Callable[[], float] = time.monotonic


@dataclass(frozen=True)
class ImageToolResult:
    data: str
    mime_type: str
    metadata: dict[str, Any]


@dataclass
class Call:
    session: Session
    pin: CharacterPin | None = None

    def pinned(self) -> CharacterPin:
        if self.pin is None:
            try:
                self.pin = self.session.store.pin()
            except StoreError as err:
                raise ToolFailure(err.code, status=err.status) from err
        return self.pin


ResourceHandler = Callable[[Call], dict[str, Any]]
ToolHandler = Callable[[Call, Mapping[str, Any]], dict[str, Any] | ImageToolResult]


@dataclass(frozen=True)
class ResourceSpec:
    uri: str
    name: str
    mime: str
    read: ResourceHandler


@dataclass(frozen=True)
class ToolSpec:
    name: str
    description: str
    schema: dict[str, Any]
    handle: ToolHandler


@dataclass(frozen=True)
class PromptSpec:
    name: str
    description: str


@dataclass(frozen=True)
class Playbook:
    name: str
    description: str
    frontmatter: dict[str, str]
    body: str
    raw: str
    digest: str
    size: int


def _resources() -> tuple[ResourceSpec, ...]:
    return (
        ResourceSpec("huck://coach/rules", "Coach rules", "text/markdown", _read_rules),
        ResourceSpec("huck://character/brief", "Brief JSON", "application/json", _read_brief),
        ResourceSpec("huck://character/brief.md", "Brief", "text/markdown", _read_brief_md),
        ResourceSpec("huck://character/debrief", "Debrief", "text/markdown", _read_debrief),
        ResourceSpec("huck://character/journal.md", "Character journal", "text/markdown", _read_character_journal_md),
        ResourceSpec("huck://character/milestones", "Milestones", "application/json", _read_milestones),
        ResourceSpec("huck://character/latest", "Latest snapshot", "application/json", _read_latest),
        ResourceSpec("huck://character/memory/notes", "Notes", "application/json", _read_notes_resource),
        ResourceSpec("huck://character/memory/journal", "Journal", "application/json", _read_journal_resource),
    )


def _tools() -> tuple[ToolSpec, ...]:
    return (
        ToolSpec(
            "get_status",
            "Small status card from the latest snapshot: level, XP, rested XP, money, zone, session, "
            "professions, and how old and how cached each part is. Call this before huck://character/latest.",
            _no_argument_schema(),
            _get_status,
        ),
        ToolSpec(
            "get_location",
            "Zone, subzone, map and position from the latest snapshot, with whether the position is live or cached.",
            _no_argument_schema(),
            _get_location,
        ),
        ToolSpec(
            "get_inventory",
            "Items in bags, bank or equipped slots, with copied price rows and Advice verdicts. Each container "
            "says whether it is live, cached or not read. vendorPrice is Auctionator's merchant buy price; "
            "sellValue is the game's vendor sell value.",
            _inventory_schema(),
            _get_inventory,
        ),
        ToolSpec(
            "get_quests",
            "Quest log from the latest snapshot: titles, levels, completion and objective progress.",
            _no_argument_schema(),
            _get_quests,
        ),
        ToolSpec(
            "wait_for_update",
            "Wait until a newer local snapshot arrives (capturedAt differs from since) or timeoutSeconds passes. "
            "With --source github it reads once and returns at once.",
            _wait_schema(),
            _wait_for_update,
        ),
        ToolSpec("get_events_since", "Sequenced telemetry for the pinned character.", _events_since_schema(), _events_since),
        ToolSpec("compare_sessions", "Compare two sessions using Lua-authored figures.", _compare_schema(), _compare),
        ToolSpec("get_ledger_by_range", "Attributed ledger rows plus the verbatim ledger view.", _ledger_schema(), _ledger),
        ToolSpec("get_item_verdicts", "Advice rows and sweep copied from the snapshot.", _verdicts_schema(), _verdicts),
        ToolSpec("get_memory", "Notes or journal for the pinned character.", _memory_schema(), _memory),
        ToolSpec("get_milestones", "Durable milestones for the pinned character.", _milestones_schema(), _get_milestones),
        ToolSpec(
            "get_character_journal",
            "Chronological character journal derived from history.",
            _character_journal_schema(),
            _get_character_journal,
        ),
        ToolSpec("update_memory_note", "Upsert, resolve, or remove one note.", _update_note_schema(), _update_note),
        ToolSpec("append_journal_entry", "Append one journal entry for this character.", _append_schema(), _append),
        ToolSpec(
            "capture_live_screen",
            "Read-only screenshot of the Wow.exe window or a fresh client screenshot.",
            _capture_schema(),
            _capture_live_screen,
        ),
        ToolSpec(
            "find_item",
            "Offline read-only WoW Forever item lookup from locally installed ItemTree_Data (--source local only). "
            "Returns item metadata, Forever-vs-Era diffs, recipes, Waylaid Supplies crates, vendors, quests and "
            "optional provenance-tagged sources (mined, player, recorded, era, predicted).",
            _find_item_schema(),
            _find_item,
        ),
        ToolSpec(
            "find_npc",
            "Offline read-only WoW Forever NPC lookup from locally installed ItemTree_Data (--source local only). "
            "Returns creature details, zones, vendor inventory and Era-tagged boss loot when present.",
            _find_npc_schema(),
            _find_npc,
        ),
        ToolSpec(
            "find_quest",
            "Offline read-only WoW Forever quest lookup from locally installed ItemTree_Data (--source local only). "
            "Returns quest XP, rewards, starting items, required items (player vs predicted) and stale-level cutoffs.",
            _find_quest_schema(),
            _find_quest,
        ),
        ToolSpec(
            "find_price",
            "Read-only item price lookup from the pinned Huck snapshot (preserving Auctionator unit price, age, "
            "vendor buy price and game sell value without recomputing Advice verdicts), optionally enriched with "
            "local ItemTree_Data metadata when running with --source local.",
            _find_price_schema(),
            _find_price,
        ),
    )


def _by_uri() -> dict[str, ResourceSpec]:
    return {item.uri: item for item in _resources()}


def _by_tool() -> dict[str, ToolSpec]:
    return {item.name: item for item in _tools()}


def _prompts() -> tuple[PromptSpec, ...]:
    playbook = load_playbook()
    return (PromptSpec(PROMPT_NAME, playbook.description),)


def _by_prompt() -> dict[str, PromptSpec]:
    return {item.name: item for item in _prompts()}


def _methods(session: Session | None = None) -> dict[str, Callable[[Call, Mapping[str, Any]], Any]]:
    methods: dict[str, Callable[[Call, Mapping[str, Any]], Any]] = {
        "initialize": _initialize,
        "notifications/initialized": _initialized,
        "ping": _ping,
        "resources/list": _resources_list,
        "resources/read": _resources_read,
        "tools/list": _tools_list,
        "tools/call": _tools_call,
        "prompts/list": _prompts_list,
        "prompts/get": _prompts_get,
    }
    if session is not None and session.skills:
        methods["skills/list"] = _skills_list
        methods["skills/get"] = _skills_get
    return methods


def serve(stdin: TextIO, stdout: TextIO, stderr: TextIO, session: Session) -> int:
    while True:
        try:
            incoming = read_message(stdin)
        except RpcFault as fault:
            _diagnose(stderr, session, fault.reason)
            _emit(stdout, _fault(None, fault))
            continue
        if incoming is None:
            return 0
        if incoming == "":
            continue
        reply = handle_message(incoming, session, stderr)
        if reply is not None:
            _emit(stdout, reply)


def read_message(stream: TextIO) -> str | None:
    line = stream.readline(MESSAGE_LIMIT + 2)
    if line == "":
        return None
    if "\n" not in line:
        if len(line.encode("utf-8")) > MESSAGE_LIMIT:
            _drain_line(stream)
            raise RpcFault(INVALID_REQUEST, "oversized")
        return line
    payload = line[:-1]
    if payload.endswith("\r"):
        payload = payload[:-1]
    if len(payload.encode("utf-8")) > MESSAGE_LIMIT:
        raise RpcFault(INVALID_REQUEST, "oversized")
    return payload


def handle_message(text: str, session: Session, stderr: TextIO | None = None) -> dict[str, Any] | None:
    message_id: Any = None
    try:
        try:
            data = json.loads(text, object_pairs_hook=_pairs)
        except ValueError as err:
            if str(err) == "duplicate-key":
                raise RpcFault(INVALID_REQUEST, "duplicate-key") from err
            raise RpcFault(PARSE_ERROR, "parse") from err
        if not isinstance(data, dict) or data.get("jsonrpc") != "2.0":
            raise RpcFault(INVALID_REQUEST, "invalid")
        if "id" in data:
            message_id = data.get("id")
        method = data.get("method")
        if not isinstance(method, str):
            raise RpcFault(INVALID_REQUEST, "invalid")
        handler = _methods(session).get(method)
        if "id" not in data:
            return None
        if not _valid_id(message_id):
            raise RpcFault(INVALID_REQUEST, "invalid")
        if handler is None:
            raise RpcFault(METHOD_NOT_FOUND, "method")
        params = data.get("params", {})
        if params is None:
            params = {}
        if not isinstance(params, dict):
            raise RpcFault(INVALID_PARAMS, "params")
        result = handler(Call(session), params)
        return {"jsonrpc": "2.0", "id": message_id, "result": result}
    except RpcFault as fault:
        if stderr is not None:
            _diagnose(stderr, session, fault.reason)
        return _fault(message_id if _valid_id(message_id) else None, fault)
    except Exception:
        if stderr is not None:
            _diagnose(stderr, session, "internal")
        return _fault(message_id if _valid_id(message_id) else None, RpcFault(INTERNAL_ERROR, "internal"))


def main(argv: list[str] | None = None, **kwargs: Any) -> int:
    return run_namespace(_parse_args(argv), **kwargs)


def run_namespace(
    args: argparse.Namespace,
    *,
    stdin: TextIO | None = None,
    stdout: TextIO | None = None,
    stderr: TextIO | None = None,
    transport: HttpTransport | None = None,
    utcnow: Callable[[], datetime] | None = None,
    environ: Mapping[str, str] | None = None,
    home: Path | None = None,
) -> int:
    try:
        session = build_session(
            args,
            transport=transport,
            utcnow=utcnow,
            environ=environ,
            home=home,
        )
    except ConfigError as err:
        out = sys.stderr if stderr is None else stderr
        out.write(f"huck-mcp: {err}\n")
        out.flush()
        return 1
    return serve(
        _utf8(sys.stdin) if stdin is None else stdin,
        _utf8(sys.stdout) if stdout is None else stdout,
        sys.stderr if stderr is None else stderr,
        session,
    )


def _utf8(stream: TextIO) -> TextIO:
    """MCP messages are UTF-8. On Windows the process streams default to the locale
    code page, which garbles non-ASCII text and raises on characters it cannot encode."""
    reconfigure = getattr(stream, "reconfigure", None)
    if callable(reconfigure):
        reconfigure(encoding="utf-8")
    return stream


def build_session(
    args: argparse.Namespace,
    *,
    transport: HttpTransport | None = None,
    utcnow: Callable[[], datetime] | None = None,
    environ: Mapping[str, str] | None = None,
    home: Path | None = None,
) -> Session:
    clock = utcnow if utcnow is not None else _clock
    source = getattr(args, "source", "local")
    if source == "github":
        target = resolve_github_target(
            github_repo=getattr(args, "github_repo", None),
            github_branch=getattr(args, "github_branch", None),
            environ=environ,
        )
        if target is None:
            raise ConfigError("GitHub source requires --github-repo owner/repo or HUCK_GITHUB_REPO.")
        token = load_token(environ=environ, home=home)
        if not token:
            return Session(
                _RefusedStore(),
                bool(args.allow_writes),
                clock,
                None,
                source="github",
                wow_root=getattr(args, "wow_root", None),
            )
        owner, repo, branch = target
        git = GitHubGit(token, owner=owner, repo=repo, branch=branch, transport=transport)
        return Session(
            GitHubStore(git),
            bool(args.allow_writes),
            clock,
            token,
            source="github",
            wow_root=getattr(args, "wow_root", None),
        )
    return Session(
        LocalStore(Path(args.output)),
        bool(args.allow_writes),
        clock,
        None,
        source="local",
        wow_root=getattr(args, "wow_root", None),
    )


def _parse_args(argv: list[str] | None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(prog="huck-mcp")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT_DIR)
    parser.add_argument("--source", choices=("local", "github"), default="local")
    parser.add_argument("--github-repo", default=None)
    parser.add_argument("--github-branch", default=None)
    parser.add_argument("--allow-writes", action="store_true")
    parser.add_argument("--wow-root", type=Path, default=None)
    return parser.parse_args(argv)


def _initialize(call: Call, params: Mapping[str, Any]) -> dict[str, Any]:
    version = params.get("protocolVersion")
    if version is not None and not isinstance(version, str):
        raise RpcFault(INVALID_PARAMS, "params")
    capabilities = params.get("capabilities")
    if capabilities is not None and not isinstance(capabilities, dict):
        raise RpcFault(INVALID_PARAMS, "params")
    call.session.skills = _client_supports_skills(capabilities)
    server_capabilities: dict[str, Any] = {"resources": {}, "tools": {}, "prompts": {}}
    if call.session.skills:
        server_capabilities["extensions"] = {SKILLS_EXTENSION: {}}
    return {
        "protocolVersion": version if isinstance(version, str) and version else PROTOCOL_VERSION,
        "capabilities": server_capabilities,
        "serverInfo": {"name": SERVER_NAME, "version": "1"},
    }


def _initialized(call: Call, params: Mapping[str, Any]) -> dict[str, Any]:
    del call, params
    return {}


def _ping(call: Call, params: Mapping[str, Any]) -> dict[str, Any]:
    del call, params
    return {}


def _resources_list(call: Call, params: Mapping[str, Any]) -> dict[str, Any]:
    del call, params
    return {
        "resources": [
            {"uri": item.uri, "name": item.name, "mimeType": item.mime} for item in _resources()
        ]
    }


def _resources_read(call: Call, params: Mapping[str, Any]) -> dict[str, Any]:
    uri = params.get("uri")
    if not isinstance(uri, str):
        raise RpcFault(INVALID_PARAMS, "uri")
    if uri == SKILL_URI:
        playbook = load_playbook()
        return {
            "contents": [{"uri": uri, "mimeType": "text/markdown", "text": playbook.raw}]
        }
    spec = _by_uri().get(uri)
    if spec is None:
        raise RpcFault(INVALID_PARAMS, "unknown-uri")
    try:
        body = spec.read(call)
    except ToolFailure as err:
        body = {"text": json.dumps(_failure_body(err), sort_keys=True), "mimeType": "application/json"}
    return {"contents": [{"uri": uri, "mimeType": body["mimeType"], "text": body["text"]}]}


def _tools_list(call: Call, params: Mapping[str, Any]) -> dict[str, Any]:
    del call, params
    return {
        "tools": [
            {"name": item.name, "description": item.description, "inputSchema": item.schema}
            for item in _tools()
        ]
    }


def _tools_call(call: Call, params: Mapping[str, Any]) -> dict[str, Any]:
    name = params.get("name")
    if not isinstance(name, str):
        raise RpcFault(INVALID_PARAMS, "tool")
    spec = _by_tool().get(name)
    if spec is None:
        raise RpcFault(INVALID_PARAMS, "tool")
    arguments = params.get("arguments", {})
    if arguments is None:
        arguments = {}
    if not isinstance(arguments, dict):
        raise RpcFault(INVALID_PARAMS, "arguments")
    try:
        payload = spec.handle(call, arguments)
    except ToolFailure as err:
        return _tool_result(_failure_body(err), error=True)
    except CaptureError as err:
        return _tool_result(_failure_body(ToolFailure(err.code, reason=err.reason)), error=True)
    except GameDataError as err:
        return _tool_result(_failure_body(ToolFailure(err.code, reason=err.reason)), error=True)
    except MemoryError as err:
        return _tool_result({"code": err.code, "reason": err.code}, error=True)
    except StoreError as err:
        return _tool_result(_failure_body(ToolFailure(err.code, status=err.status)), error=True)
    if isinstance(payload, ImageToolResult):
        return _image_tool_result(payload)
    return _tool_result(payload, error=False)


def _prompts_list(call: Call, params: Mapping[str, Any]) -> dict[str, Any]:
    del call, params
    return {
        "prompts": [
            {"name": item.name, "description": item.description, "arguments": []}
            for item in _prompts()
        ]
    }


def _prompts_get(call: Call, params: Mapping[str, Any]) -> dict[str, Any]:
    del call
    name = params.get("name")
    if not isinstance(name, str):
        raise RpcFault(INVALID_PARAMS, "prompt")
    if name != PROMPT_NAME:
        raise RpcFault(INVALID_PARAMS, "unknown-prompt")
    arguments = params.get("arguments", {})
    if arguments is None:
        arguments = {}
    if not isinstance(arguments, dict):
        raise RpcFault(INVALID_PARAMS, "arguments")
    if arguments:
        raise RpcFault(INVALID_PARAMS, "arguments")
    spec = _by_prompt().get(name)
    if spec is None:
        raise RpcFault(INVALID_PARAMS, "unknown-prompt")
    playbook = load_playbook()
    return {
        "description": spec.description,
        "messages": [{"role": "user", "content": {"type": "text", "text": playbook.body}}],
    }


def _skills_list(call: Call, params: Mapping[str, Any]) -> dict[str, Any]:
    del call, params
    return {
        "resultType": "complete",
        "skills": [_skill_entry()],
        "ttlMs": SKILLS_TTL_MS,
        "cacheScope": SKILLS_CACHE_SCOPE,
    }


def _skills_get(call: Call, params: Mapping[str, Any]) -> dict[str, Any]:
    del call
    uri = params.get("uri")
    if not isinstance(uri, str):
        raise RpcFault(INVALID_PARAMS, "uri")
    if uri != SKILL_URI:
        raise RpcFault(INVALID_PARAMS, "unknown-skill")
    return {
        "resultType": "complete",
        "skill": _skill_entry(),
        "ttlMs": SKILLS_TTL_MS,
        "cacheScope": SKILLS_CACHE_SCOPE,
    }


def _events_since(call: Call, arguments: Mapping[str, Any]) -> dict[str, Any]:
    pin = call.pinned()
    limit = _bounded_int(arguments.get("limit", EVENT_LIMIT_DEFAULT), EVENT_LIMIT_MAX, EVENT_LIMIT_DEFAULT)
    role = arguments.get("role")
    if role is not None and role not in ROLES:
        raise RpcFault(INVALID_PARAMS, "role")
    cursor = _cursor(arguments)
    block = _character_block(_history(pin), pin.key)
    rows: list[tuple[str, dict[str, Any]]] = []
    if block is not None:
        for item_role in ROLES:
            if role is not None and item_role != role:
                continue
            raw_rows = block.get(ROLE_FIELDS[item_role])
            if not isinstance(raw_rows, list):
                continue
            for raw in raw_rows:
                if isinstance(raw, dict):
                    rows.append((item_role, raw))
    rows.sort(key=lambda item: (_sequence(item[1]), ROLES.index(item[0])))
    if cursor is not None:
        generation, sequence = cursor
        rows = [item for item in rows if _sequence(item[1]) > (generation, sequence)]
    truncated = len(rows) > limit
    chosen = rows[:limit]
    coverage = block.get("coverageFromSequence") if isinstance(block, dict) else None
    return {
        "revision": pin.revision,
        "events": [{"role": item_role, "record": dict(record)} for item_role, record in chosen],
        "truncated": truncated,
        "coverageFromSequence": coverage,
    }


def _compare(call: Call, arguments: Mapping[str, Any]) -> dict[str, Any]:
    pin = call.pinned()
    history = _history(pin)
    doc = _history_doc(history)
    character = _character_state(doc, pin.key)
    sessions = project_sessions(character) if character is not None else ()
    latest = _latest(pin)
    wanted = arguments.get("sessionId")
    if wanted is None:
        selected = select_session(sessions, latest)
    else:
        if not isinstance(wanted, str) or wanted == "":
            raise RpcFault(INVALID_PARAMS, "sessionId")
        selected = _session_by_id(sessions, wanted)
        if selected is None:
            raise ToolFailure("session", reason=_foreign_or_missing(doc, pin.key, wanted))
    baseline_id = arguments.get("baselineSessionId")
    if baseline_id is None:
        baseline = select_baseline(sessions, selected)
    else:
        if not isinstance(baseline_id, str) or baseline_id == "":
            raise RpcFault(INVALID_PARAMS, "baselineSessionId")
        reason = _baseline_reason(doc, pin.key, sessions, baseline_id)
        if reason != "ok":
            raise ToolFailure("baseline", reason=reason)
        baseline = _session_by_id(sessions, baseline_id)
    return {
        "revision": pin.revision,
        "selected": None if selected is None else _session_view(selected),
        "baseline": None if baseline is None else _session_view(baseline),
        "caveats": _copied_caveats(pin, latest, doc, selected, baseline, character),
    }


def _ledger(call: Call, arguments: Mapping[str, Any]) -> dict[str, Any]:
    pin = call.pinned()
    limit = _bounded_int(arguments.get("limit", LEDGER_LIMIT), LEDGER_LIMIT, LEDGER_LIMIT)
    start = _optional_time(arguments.get("fromTime"), "fromTime")
    end = _optional_time(arguments.get("toTime"), "toTime")
    if start is not None and end is not None and start > end:
        raise RpcFault(INVALID_PARAMS, "fromTime")
    source = arguments.get("source")
    if source is not None and not isinstance(source, str):
        raise RpcFault(INVALID_PARAMS, "source")
    block = _character_block(_history(pin), pin.key)
    raw_rows = block.get("ledger") if isinstance(block, dict) else None
    matched: list[dict[str, Any]] = []
    if isinstance(raw_rows, list):
        for raw in raw_rows:
            if not isinstance(raw, dict):
                continue
            if source is not None and raw.get("source") != source:
                continue
            observed = _row_time(raw.get("observedAt"))
            if start is not None or end is not None:
                if observed is None:
                    continue
                if start is not None and observed < start:
                    continue
                if end is not None and observed > end:
                    continue
            matched.append(dict(raw))
    matched.sort(key=_sequence)
    return {
        "revision": pin.revision,
        "rows": matched[:limit],
        "truncated": len(matched) > limit,
        "ledgerView": _ledger_view(_latest(pin)),
    }


def _verdicts(call: Call, arguments: Mapping[str, Any]) -> dict[str, Any]:
    pin = call.pinned()
    latest = _latest(pin)
    advice = latest.get("advice")
    advice_body = advice if isinstance(advice, dict) else {}
    items = _filter_rows(advice_body.get("items"), arguments)
    sweep = _filter_rows(advice_body.get("sweep"), arguments)
    combined = items + sweep
    truncated = len(combined) > VERDICT_LIMIT
    kept = combined[:VERDICT_LIMIT]
    split = min(len(items), len(kept))
    kept_items = kept[:split]
    kept_sweep = kept[split:]
    meta = {key: value for key, value in advice_body.items() if key not in ("items", "sweep")}
    coverage = latest.get("priceCoverage")
    return {
        "revision": pin.revision,
        "items": kept_items,
        "sweep": kept_sweep,
        "truncated": truncated,
        "advice": meta,
        "priceCoverage": coverage if isinstance(coverage, dict) else None,
    }


def _get_milestones(call: Call, arguments: Mapping[str, Any]) -> dict[str, Any]:
    kind = arguments.get("kind")
    if kind is not None and kind not in MILESTONE_KINDS:
        raise RpcFault(INVALID_PARAMS, "kind")
    major_only = arguments.get("majorOnly", False)
    if type(major_only) is not bool:
        raise RpcFault(INVALID_PARAMS, "majorOnly")
    order = arguments.get("order", "newest")
    if order not in ("newest", "oldest"):
        raise RpcFault(INVALID_PARAMS, "order")
    limit = _bounded_int(arguments.get("limit", MILESTONE_LIMIT_DEFAULT), MILESTONE_LIMIT_MAX, MILESTONE_LIMIT_DEFAULT)
    pin = call.pinned()
    journal = _derived_journal(pin)
    rows = [item for item in journal.milestones if kind is None or item.kind == kind]
    if major_only:
        rows = [item for item in rows if item.major]
    if order == "newest":
        rows.reverse()
    return {
        "revision": pin.revision,
        "characterKey": journal.character_key or pin.key.storage_id(),
        "available": journal.available,
        "coverage": coverage_to_json(journal.coverage),
        "milestones": [milestone_to_json(item) for item in rows[:limit]],
        "truncated": len(rows) > limit,
        "caveats": list(journal.caveats),
    }


def _get_character_journal(call: Call, arguments: Mapping[str, Any]) -> dict[str, Any]:
    include_memory = arguments.get("includeCoachMemory", False)
    if type(include_memory) is not bool:
        raise RpcFault(INVALID_PARAMS, "includeCoachMemory")
    limit = _bounded_int(arguments.get("limit", JOURNAL_ENTRY_DEFAULT), JOURNAL_ENTRY_MAX, JOURNAL_ENTRY_DEFAULT)
    pin = call.pinned()
    journal = _derived_journal(pin)
    entries = list(reversed(journal.entries))
    body: dict[str, Any] = {
        "revision": pin.revision,
        "characterKey": journal.character_key or pin.key.storage_id(),
        "available": journal.available,
        "capturedAt": journal.captured_at,
        "coverage": coverage_to_json(journal.coverage),
        "highlights": highlights_to_json(journal.highlights),
        "milestones": [milestone_to_json(item) for item in journal.milestones],
        "entries": [entry_to_json(item) for item in entries[:limit]],
        "entriesTruncated": len(entries) > limit,
        "caveats": list(journal.caveats),
    }
    if include_memory:
        body["coachMemory"] = _journal_view(pin, JOURNAL_READ_MAX)
    return body


def _get_status(call: Call, arguments: Mapping[str, Any]) -> dict[str, Any]:
    del arguments
    pin = call.pinned()
    latest = _latest(pin)
    body = _snapshot_envelope(call, pin, latest)
    captured = body["capturedAt"]
    character = _section(latest, "character")
    location = _section(latest, "location")
    xp = character.get("xp")
    xp_max = character.get("xpMax")
    body["character"] = {
        "name": _text(character.get("name")),
        "className": _text(character.get("className")),
        "level": _number(character.get("level")),
        "xp": _number(xp),
        "xpMax": _number(xp_max),
        "xpToNextLevel": _xp_to_next_level(xp, xp_max),
        "restedXp": _number(character.get("restedXp")),
        "money": _number(character.get("money")),
    }
    body["location"] = {"zone": _text(location.get("zone")), "subzone": _text(location.get("subzone"))}
    session = latest.get("session")
    body["session"] = _copy_keys(session, SESSION_KEYS) if isinstance(session, dict) else None
    body["professions"] = _status_professions(latest)
    body["data"] = {
        "capturedAt": captured,
        "trigger": body["trigger"],
        "ageSeconds": body["ageSeconds"],
        "character": _table_provenance(call, latest.get("character"), captured),
        "location": _table_provenance(call, latest.get("location"), captured),
        "bags": _bags_provenance(call, latest.get("bags"), captured),
        "bank": _bank_provenance(call, latest.get("bank")),
        "cachedSections": _cached_sections(latest),
    }
    return body


def _get_location(call: Call, arguments: Mapping[str, Any]) -> dict[str, Any]:
    del arguments
    pin = call.pinned()
    latest = _latest(pin)
    body = _snapshot_envelope(call, pin, latest)
    location = _section(latest, "location")
    for key in LOCATION_KEYS:
        body[key] = location.get(key)
    body["provenance"] = _table_provenance(call, latest.get("location"), body["capturedAt"])
    return body


def _get_inventory(call: Call, arguments: Mapping[str, Any]) -> dict[str, Any]:
    location = arguments.get("location")
    if location is None:
        location = "all"
    if location not in INVENTORY_LOCATIONS:
        raise RpcFault(INVALID_PARAMS, "location")
    query = arguments.get("query")
    if query is not None and (not isinstance(query, str) or not query.strip() or len(query) > QUERY_MAX):
        raise RpcFault(INVALID_PARAMS, "query")
    limit = _bounded_int(arguments.get("limit"), INVENTORY_LIMIT_MAX, INVENTORY_LIMIT_DEFAULT)
    pin = call.pinned()
    latest = _latest(pin)
    body = _snapshot_envelope(call, pin, latest)
    captured = body["capturedAt"]
    verdicts = _advice_index(latest)
    prices = _price_index(latest)
    wanted = ("bags", "bank", "equipped") if location == "all" else (location,)
    containers: dict[str, Any] = {}
    rows: list[dict[str, Any]] = []
    for name in wanted:
        raw_rows = _container_rows(latest, name)
        if name == "bags":
            provenance = _bags_provenance(call, latest.get("bags"), captured)
        elif name == "bank":
            provenance = _bank_provenance(call, latest.get("bank"))
        else:
            provenance = _list_provenance(call, latest, "equipment", captured)
        provenance["itemRows"] = len(raw_rows)
        containers[name] = provenance
        rows.extend(_inventory_row(raw, name, verdicts, prices) for raw in raw_rows)
    if query is not None:
        needle = query.strip().casefold()
        rows = [row for row in rows if isinstance(row["name"], str) and needle in row["name"].casefold()]
    body.update(
        {
            "location": location,
            "query": query,
            "containers": containers,
            "prices": _price_provenance(latest),
            "items": rows[:limit],
            "total": len(rows),
            "truncated": len(rows) > limit,
        }
    )
    return body


def _get_quests(call: Call, arguments: Mapping[str, Any]) -> dict[str, Any]:
    del arguments
    pin = call.pinned()
    latest = _latest(pin)
    body = _snapshot_envelope(call, pin, latest)
    raw = latest.get("quests")
    quests = [_quest_row(item) for item in raw if isinstance(item, dict)] if isinstance(raw, list) else None
    progress = _section(_section(latest, "characterProgress"), "quests")
    body.update(
        {
            "provenance": _list_provenance(call, latest, "quests", body["capturedAt"]),
            "quests": quests,
            "activeCount": _number(progress.get("activeCount")),
            "completedCount": _number(progress.get("completedCount")),
        }
    )
    return body


def _wait_for_update(call: Call, arguments: Mapping[str, Any]) -> dict[str, Any]:
    since = arguments.get("since")
    if since is not None and (not isinstance(since, str) or since == ""):
        raise RpcFault(INVALID_PARAMS, "since")
    timeout = _capture_int(
        arguments.get("timeoutSeconds"),
        1,
        WAIT_TIMEOUT_MAX,
        WAIT_TIMEOUT_DEFAULT,
        "timeoutSeconds",
    )
    session = call.session
    if session.source == "github":
        pin = call.pinned()
        body = _snapshot_envelope(call, pin, _latest(pin))
        body.update(
            {
                "changed": since is not None and body["capturedAt"] != since,
                "since": since,
                "waitedSeconds": 0.0,
                "note": WAIT_REMOTE_NOTE,
            }
        )
        return body
    store = session.store
    marker = getattr(store, "marker", None)
    started = session.monotonic()
    deadline = started + timeout
    unset = object()
    seen: Any = unset
    baseline = since
    baseline_revision: Any = unset
    first = True
    good: tuple[CharacterPin, dict[str, Any]] | None = None
    failure: ToolFailure | None = None
    while True:
        stamp = marker() if callable(marker) else object()
        if stamp != seen:
            seen = stamp
            try:
                pin = store.pin()
                latest = _latest(pin)
            except StoreError as err:
                failure = ToolFailure(err.code, status=err.status)
                seen = unset
            except ToolFailure as err:
                failure = err
                seen = unset
            else:
                good = (pin, latest)
                captured = _text(latest.get("capturedAt"))
                if first and since is None:
                    baseline = captured
                if captured is not None and captured != baseline:
                    return _wait_result(call, good, since, True, session.monotonic() - started)
                if baseline_revision is unset:
                    baseline_revision = pin.revision
                elif pin.revision != baseline_revision:
                    return _wait_result(call, good, since, True, session.monotonic() - started)
            first = False
        remaining = deadline - session.monotonic()
        if remaining <= 0:
            break
        session.sleep(min(WAIT_POLL_SECONDS, remaining))
    if good is None:
        raise failure if failure is not None else ToolFailure("no-character")
    return _wait_result(call, good, since, False, session.monotonic() - started)


def _wait_result(
    call: Call,
    good: tuple[CharacterPin, dict[str, Any]],
    since: str | None,
    changed: bool,
    waited: float,
) -> dict[str, Any]:
    pin, latest = good
    body = _snapshot_envelope(call, pin, latest)
    body.update({"changed": changed, "since": since, "waitedSeconds": round(max(waited, 0.0), 1)})
    return body


def _snapshot_envelope(call: Call, pin: CharacterPin, latest: Mapping[str, Any]) -> dict[str, Any]:
    captured = _text(latest.get("capturedAt"))
    return {
        "revision": pin.revision,
        "capturedAt": captured,
        "trigger": _text(latest.get("trigger")),
        "ageSeconds": _age_seconds(call, captured),
    }


def _age_seconds(call: Call, stamp: str | None) -> int | None:
    parsed = _row_time(stamp)
    if parsed is None:
        return None
    return int((_aware(call.session.utcnow()) - parsed).total_seconds())


def _provenance(call: Call, state: str, from_cache: bool, cached_at: str | None, since: str | None) -> dict[str, Any]:
    return {
        "state": state,
        "fromCache": from_cache,
        "cachedAt": cached_at,
        "ageSeconds": _age_seconds(call, since),
    }


def _table_provenance(call: Call, section: Any, captured: str | None) -> dict[str, Any]:
    if not isinstance(section, dict):
        return _provenance(call, "not_in_snapshot", False, None, None)
    cached_at = _text(section.get("cachedAt"))
    if section.get("fromCache") is True:
        return _provenance(call, "cached", True, cached_at, cached_at)
    return _provenance(call, "live", False, cached_at, captured)


def _bags_provenance(call: Call, bags: Any, captured: str | None) -> dict[str, Any]:
    if not isinstance(bags, dict):
        out = _provenance(call, "not_in_snapshot", False, None, None)
        out["enumerated"] = None
        return out
    enumerated = bags.get("enumerated")
    enumerated = enumerated if isinstance(enumerated, bool) else None
    cached_at = _text(bags.get("cachedAt"))
    if bags.get("fromCache") is True:
        out = _provenance(call, "cached", True, cached_at, cached_at)
    elif enumerated is False:
        out = _provenance(call, "not_read", False, cached_at, None)
    else:
        out = _provenance(call, "live", False, cached_at, captured)
    out["enumerated"] = enumerated
    return out


def _bank_provenance(call: Call, bank: Any) -> dict[str, Any]:
    if not isinstance(bank, dict):
        out = _provenance(call, "not_in_snapshot", False, None, None)
        out["scanned"] = None
        return out
    scanned = bank.get("scanned")
    scanned = scanned if isinstance(scanned, bool) else None
    cached_at = _text(bank.get("cachedAt"))
    if scanned is True:
        out = _provenance(call, "live", False, cached_at, cached_at)
    elif bank.get("fromCache") is True:
        out = _provenance(call, "cached", True, cached_at, cached_at)
    else:
        out = _provenance(call, "not_read", False, cached_at, None)
    out["scanned"] = scanned
    return out


def _list_provenance(call: Call, latest: Mapping[str, Any], name: str, captured: str | None) -> dict[str, Any]:
    if not isinstance(latest.get(name), list):
        return _provenance(call, "not_in_snapshot", False, None, None)
    for entry in _cached_sections(latest):
        if entry.get("section") == name:
            cached_at = _text(entry.get("cachedAt"))
            return _provenance(call, "cached", True, cached_at, cached_at)
    return _provenance(call, "live", False, None, captured)


def _cached_sections(latest: Mapping[str, Any]) -> list[dict[str, Any]]:
    raw = latest.get("cachedSections")
    if not isinstance(raw, list):
        return []
    rows = []
    for entry in raw:
        if isinstance(entry, dict) and isinstance(entry.get("section"), str):
            rows.append({"section": entry["section"], "cachedAt": _text(entry.get("cachedAt"))})
    return rows


def _container_rows(latest: Mapping[str, Any], name: str) -> list[dict[str, Any]]:
    if name == "equipped":
        raw = latest.get("equipment")
    else:
        raw = _section(latest, name).get("items")
    if not isinstance(raw, list):
        return []
    return [row for row in raw if isinstance(row, dict) and type(row.get("itemId")) is int]


def _inventory_row(
    raw: Mapping[str, Any],
    location: str,
    verdicts: Mapping[tuple[int, str], Mapping[str, Any]],
    prices: Mapping[int, Mapping[str, Any]],
) -> dict[str, Any]:
    item_id = raw["itemId"]
    verdict = verdicts.get((item_id, location))
    name = _text(verdict.get("name")) if verdict is not None else None
    if name is None:
        name = _link_name(raw.get("link"))
    row: dict[str, Any] = {"itemId": item_id, "name": name, "location": location}
    row.update(_copy_keys(raw, ("count", "quality", "bound", "itemLevel")))
    if location == "equipped" and "slotName" in raw:
        row["slotName"] = raw["slotName"]
    price = prices.get(item_id)
    if price is not None:
        row["price"] = {key: value for key, value in price.items() if key != "itemId"}
    if verdict is not None and isinstance(verdict.get("verdict"), str):
        row["verdict"] = verdict["verdict"]
    return row


def _advice_index(latest: Mapping[str, Any]) -> dict[tuple[int, str], Mapping[str, Any]]:
    index: dict[tuple[int, str], Mapping[str, Any]] = {}
    rows = _section(latest, "advice").get("items")
    if not isinstance(rows, list):
        return index
    for row in rows:
        if not isinstance(row, dict):
            continue
        item_id = row.get("itemId")
        location = row.get("location")
        if type(item_id) is int and isinstance(location, str):
            index.setdefault((item_id, location), row)
    return index


def _price_index(latest: Mapping[str, Any]) -> dict[int, Mapping[str, Any]]:
    index: dict[int, Mapping[str, Any]] = {}
    rows = _section(latest, "prices").get("items")
    if not isinstance(rows, list):
        return index
    for row in rows:
        if isinstance(row, dict) and type(row.get("itemId")) is int:
            index.setdefault(row["itemId"], row)
    return index


def _price_provenance(latest: Mapping[str, Any]) -> dict[str, Any]:
    prices = latest.get("prices")
    if not isinstance(prices, dict):
        return {"present": False, "fromCache": False, "cachedAt": None}
    return {
        "present": True,
        "fromCache": prices.get("fromCache") is True,
        "cachedAt": _text(prices.get("cachedAt")),
    }


def _quest_row(raw: Mapping[str, Any]) -> dict[str, Any]:
    row = _copy_keys(raw, QUEST_KEYS)
    objectives = raw.get("objectives")
    row["objectives"] = (
        [_copy_keys(item, OBJECTIVE_KEYS) for item in objectives if isinstance(item, dict)]
        if isinstance(objectives, list)
        else []
    )
    return row


def _status_professions(latest: Mapping[str, Any]) -> list[dict[str, Any]] | None:
    professions = latest.get("professions")
    if not isinstance(professions, dict):
        return None
    rows: list[dict[str, Any]] = []
    for group in ("primary", "secondary"):
        items = professions.get(group)
        if not isinstance(items, list):
            continue
        rows.extend(_copy_keys(item, PROFESSION_KEYS) for item in items if isinstance(item, dict))
    return rows


def _xp_to_next_level(xp: Any, xp_max: Any) -> int | None:
    if type(xp) is not int or type(xp_max) is not int or xp_max <= 0:
        return None
    return max(0, xp_max - xp)


def _link_name(link: Any) -> str | None:
    if not isinstance(link, str):
        return None
    match = _LINK_NAME_RE.search(link)
    return match.group(1) if match else None


def _section(container: Mapping[str, Any], name: str) -> Mapping[str, Any]:
    value = container.get(name)
    return value if isinstance(value, dict) else {}


def _copy_keys(source: Mapping[str, Any], keys: tuple[str, ...]) -> dict[str, Any]:
    return {key: source[key] for key in keys if key in source}


def _text(value: Any) -> str | None:
    return value if isinstance(value, str) else None


def _number(value: Any) -> int | float | None:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    return value


def _memory(call: Call, arguments: Mapping[str, Any]) -> dict[str, Any]:
    pin = call.pinned()
    kind = arguments.get("kind")
    if kind == "notes":
        return {"revision": pin.revision, "notes": _filtered_notes(pin, arguments)}
    if kind == "journal":
        limit = _bounded_int(arguments.get("limit", JOURNAL_READ_MAX), JOURNAL_READ_MAX, JOURNAL_READ_MAX)
        return {"revision": pin.revision, "journal": _journal_view(pin, limit)}
    raise RpcFault(INVALID_PARAMS, "kind")


def _update_note(call: Call, arguments: Mapping[str, Any]) -> dict[str, Any]:
    pin = call.pinned()
    _reject_foreign(arguments, pin.key)
    action = arguments.get("action")
    if action not in ("upsert", "resolve", "remove"):
        raise RpcFault(INVALID_PARAMS, "action")
    updated = _aware(call.session.utcnow())
    doc, relative, current = _load_notes(pin, updated)
    try:
        if action == "upsert":
            note = parse_note_body(_mapping(arguments.get("note"), "note"))
            doc = upsert_note(doc, note, updated)
        elif action == "resolve":
            doc = resolve_note(doc, _note_id(arguments.get("id")), updated)
        else:
            doc = remove_note(doc, _note_id(arguments.get("id")), updated)
    except MemoryError as err:
        raise ToolFailure(err.code) from err
    if action == "remove" and current is None and not doc.notes:
        encoded = encode_notes(doc)
        return {
            "dryRun": not _armed(call.session, arguments),
            "valid": True,
            "path": relative,
            "bytes": len(encoded.encode("utf-8")),
        }
    content = encode_notes(doc)
    return _maybe_write(call, arguments, relative, content, current, "coach notes")


def _append(call: Call, arguments: Mapping[str, Any]) -> dict[str, Any]:
    pin = call.pinned()
    _reject_foreign(arguments, pin.key)
    updated = _aware(call.session.utcnow())
    doc, relative, current = _load_journal(pin, updated)
    try:
        entry = parse_entry_body(_mapping(arguments.get("entry"), "entry"))
        doc = append_entry(doc, entry, updated)
        content = encode_journal(doc)
    except MemoryError as err:
        raise ToolFailure(err.code) from err
    return _maybe_write(call, arguments, relative, content, current, "coach journal")


def _capture_schema() -> dict[str, Any]:
    return _input_schema(
        {
            "maxWidth": _int_schema(minimum=MIN_MAX_WIDTH, maximum=MAX_MAX_WIDTH, default=DEFAULT_MAX_WIDTH),
            "source": {
                "type": "string",
                "enum": ["auto", "os_window", "client_screenshot"],
                "default": "auto",
            },
            "maxAgeSeconds": _int_schema(minimum=1, maximum=300, default=30),
        }
    )


def _capture_int(value: Any, minimum: int, maximum: int, default: int, name: str) -> int:
    if value is None:
        return default
    if type(value) is not int:
        raise RpcFault(INVALID_PARAMS, name)
    if value < minimum or value > maximum:
        raise RpcFault(INVALID_PARAMS, name)
    return value


def _capture_source_arg(value: Any) -> str:
    if value is None:
        return "auto"
    if value not in ("auto", "os_window", "client_screenshot"):
        raise RpcFault(INVALID_PARAMS, "source")
    return value


def _iso_utc(value: datetime) -> str:
    return _aware(value).strftime("%Y-%m-%dT%H:%M:%SZ")


def _snapshot_meta(call: Call) -> tuple[str | None, float | None]:
    try:
        pin = call.session.store.pin()
    except StoreError:
        return None, None
    text = pin.files.get("latest.json")
    if not isinstance(text, str) or text == "":
        return None, None
    try:
        latest = json.loads(text)
    except ValueError:
        return None, None
    if not isinstance(latest, dict):
        return None, None
    captured = latest.get("capturedAt")
    if not isinstance(captured, str):
        return None, None
    parsed = _row_time(captured)
    if parsed is None:
        return captured, None
    age = (_aware(call.session.utcnow()) - parsed).total_seconds()
    return captured, age


def _wow_root(call: Call) -> Path:
    if call.session.wow_root is not None:
        return call.session.wow_root
    return DEFAULT_WOW_ROOT


def _os_capturer(call: Call) -> ScreenCapturer:
    if call.session.capturer is not None:
        return call.session.capturer
    return Win32WindowCapturer()


def _image_from_capture(
    call: Call,
    result: CaptureResult,
    *,
    source: str,
    extra_warnings: tuple[str, ...] = (),
) -> ImageToolResult:
    snapshot_at, snapshot_age = _snapshot_meta(call)
    warnings = list(result.warnings)
    warnings.extend(extra_warnings)
    metadata = {
        "capturedAt": _iso_utc(result.captured_at),
        "source": source,
        "captureMethod": result.method,
        "mimeType": result.mime_type,
        "width": result.width,
        "height": result.height,
        "sourceWidth": result.source_width,
        "sourceHeight": result.source_height,
        "bytes": len(result.image),
        "ageSeconds": result.age_seconds,
        "snapshotCapturedAt": snapshot_at,
        "snapshotAgeSeconds": snapshot_age,
        "warnings": warnings,
    }
    return ImageToolResult(
        data=base64.b64encode(result.image).decode("ascii"),
        mime_type=result.mime_type,
        metadata=metadata,
    )


def _client_screenshot(call: Call, max_age_seconds: int) -> CaptureResult:
    return read_latest_client_screenshot(
        _wow_root(call),
        max_age_seconds=max_age_seconds,
        now=lambda: _aware(call.session.utcnow()),
    )


def _capture_live_screen(call: Call, arguments: Mapping[str, Any]) -> ImageToolResult:
    if call.session.source == "github":
        raise CaptureError("remote_source")
    max_width = _capture_int(
        arguments.get("maxWidth"),
        MIN_MAX_WIDTH,
        MAX_MAX_WIDTH,
        DEFAULT_MAX_WIDTH,
        "maxWidth",
    )
    source = _capture_source_arg(arguments.get("source"))
    max_age = _capture_int(arguments.get("maxAgeSeconds"), 1, 300, 30, "maxAgeSeconds")
    if source == "client_screenshot":
        result = _client_screenshot(call, max_age)
        return _image_from_capture(call, result, source="client_screenshot")
    try:
        result = _os_capturer(call).capture(max_width=max_width)
    except CaptureError as err:
        if source == "auto" and err.code == "capture_blank":
            try:
                result = _client_screenshot(call, max_age)
            except CaptureError:
                raise err from None
            return _image_from_capture(
                call,
                result,
                source="client_screenshot",
                extra_warnings=("os_capture_blank",),
            )
        raise
    return _image_from_capture(call, result, source="os_window")


def _game_data(call: Call) -> GameDataStore:
    root = _wow_root(call)
    cached = call.session.game_data
    if cached is not None and cached.wow_root == root:
        return cached
    store = GameDataStore(root)
    call.session.game_data = store
    return store


def _optional_query(value: Any, name: str) -> str | None:
    if value is None:
        return None
    if not isinstance(value, str) or not value.strip() or len(value) > QUERY_MAX:
        raise RpcFault(INVALID_PARAMS, name)
    return value


def _optional_positive_int(value: Any, name: str) -> int | None:
    if value is None:
        return None
    if type(value) is not int or value < 1:
        raise RpcFault(INVALID_PARAMS, name)
    return value


def _optional_bool(value: Any, default: bool, name: str) -> bool:
    if value is None:
        return default
    if type(value) is not bool:
        raise RpcFault(INVALID_PARAMS, name)
    return value


def _require_local_source(call: Call) -> None:
    if call.session.source == "github":
        raise ToolFailure("remote_source", reason="Local game lookups require --source local.")


def _find_item(call: Call, arguments: Mapping[str, Any]) -> dict[str, Any]:
    _require_local_source(call)
    query = _optional_query(arguments.get("query"), "query")
    item_id = _optional_positive_int(arguments.get("item_id"), "item_id")
    if query is None and item_id is None:
        raise RpcFault(INVALID_PARAMS, "query")
    limit = _bounded_int(arguments.get("limit"), LOOKUP_LIMIT_MAX, LOOKUP_LIMIT_DEFAULT)
    include_sources = _optional_bool(arguments.get("include_sources"), False, "include_sources")
    include_guesses = _optional_bool(arguments.get("include_guesses"), False, "include_guesses")
    return _game_data(call).find_item(
        query=query,
        item_id=item_id,
        limit=limit,
        include_sources=include_sources,
        include_guesses=include_guesses,
    )


def _find_npc(call: Call, arguments: Mapping[str, Any]) -> dict[str, Any]:
    _require_local_source(call)
    query = _optional_query(arguments.get("query"), "query")
    npc_id = _optional_positive_int(arguments.get("npc_id"), "npc_id")
    zone = _optional_query(arguments.get("zone"), "zone")
    if query is None and npc_id is None and zone is None:
        raise RpcFault(INVALID_PARAMS, "query")
    limit = _bounded_int(arguments.get("limit"), LOOKUP_LIMIT_MAX, LOOKUP_LIMIT_DEFAULT)
    return _game_data(call).find_npc(query=query, npc_id=npc_id, zone=zone, limit=limit)


def _find_quest(call: Call, arguments: Mapping[str, Any]) -> dict[str, Any]:
    _require_local_source(call)
    query = _optional_query(arguments.get("query"), "query")
    quest_id = _optional_positive_int(arguments.get("quest_id"), "quest_id")
    item_id = _optional_positive_int(arguments.get("item_id"), "item_id")
    if query is None and quest_id is None and item_id is None:
        raise RpcFault(INVALID_PARAMS, "query")
    limit = _bounded_int(arguments.get("limit"), LOOKUP_LIMIT_MAX, LOOKUP_LIMIT_DEFAULT)
    return _game_data(call).find_quest(query=query, quest_id=quest_id, item_id=item_id, limit=limit)


def _snapshot_item_names(latest: Mapping[str, Any]) -> dict[int, str]:
    names: dict[int, str] = {}
    advice_items = _section(latest, "advice").get("items")
    if isinstance(advice_items, list):
        for row in advice_items:
            if isinstance(row, dict) and type(row.get("itemId")) is int and isinstance(row.get("name"), str):
                names.setdefault(row["itemId"], row["name"])
    for container in ("bags", "bank", "equipped"):
        for row in _container_rows(latest, container):
            iid = row["itemId"]
            if iid not in names:
                extracted = _link_name(row.get("link"))
                if extracted:
                    names[iid] = extracted
    return names


def _price_age_hours(row: Mapping[str, Any]) -> int | float | None:
    explicit = _number(row.get("priceAgeHours"))
    if explicit is not None and explicit >= 0:
        return explicit
    age_days = _number(row.get("age"))
    if age_days is not None and age_days >= 0:
        return age_days * 24
    return None


def _price_row_view(
    item_id: int,
    row: Mapping[str, Any] | None,
    name: str | None,
    enrichment: dict[str, Any] | None,
) -> dict[str, Any]:
    if row is None:
        out: dict[str, Any] = {
            "itemId": item_id,
            "name": name,
            "inSnapshot": False,
            "auctionPrice": None,
            "priceAgeDays": None,
            "priceAgeHours": None,
            "vendorPrice": None,
            "sellValue": None,
            "sellValueState": "missing",
            "provenance": "mined" if enrichment is not None else "unknown",
        }
    else:
        auction = _number(row.get("auctionPrice"))
        if auction is None:
            auction = _number(row.get("unitPrice"))
        out = {
            "itemId": item_id,
            "name": name,
            "inSnapshot": True,
            "auctionPrice": auction,
            "priceAgeDays": _number(row.get("age")),
            "priceAgeHours": _price_age_hours(row),
            "vendorPrice": _number(row.get("vendorPrice")),
            "sellValue": _number(row.get("sellValue")),
            "sellValueState": _text(row.get("sellValueState")),
            "provenance": "snapshot",
        }
    if enrichment is not None:
        out["itemTree"] = enrichment
    return out


def _find_price(call: Call, arguments: Mapping[str, Any]) -> dict[str, Any]:
    query = _optional_query(arguments.get("query"), "query")
    item_id = _optional_positive_int(arguments.get("item_id"), "item_id")
    character = _optional_query(arguments.get("character"), "character")
    limit = _bounded_int(arguments.get("limit"), LOOKUP_LIMIT_MAX, LOOKUP_LIMIT_DEFAULT)

    pin = call.pinned()
    latest = _latest(pin)
    if character is not None:
        char_name = _text(_section(latest, "character").get("name"))
        if character != pin.key.storage_id() and (char_name is None or character.casefold() != char_name.casefold()):
            raise ToolFailure("character", reason="Requested character does not match the pinned snapshot.")

    body = _snapshot_envelope(call, pin, latest)
    price_map = _price_index(latest)
    snap_names = _snapshot_item_names(latest)

    local_store: GameDataStore | None = None
    meta: dict[str, Any] | None = None
    if call.session.source == "github":
        local_status = "remote_source"
    else:
        candidate = _game_data(call)
        try:
            candidate.check_installed()
        except GameDataError as err:
            local_status = err.code
        else:
            local_store = candidate
            local_status = "available"
            meta = candidate.meta()

    matched_ids: list[int] = []
    if item_id is not None:
        if item_id in price_map:
            matched_ids = [item_id]
        elif local_store is not None and local_store.price_enrichment(item_id) is not None:
            matched_ids = [item_id]
    elif query is not None:
        needle = query.strip().casefold()
        for iid in sorted(price_map):
            name = snap_names.get(iid)
            if name is None and local_store is not None:
                name = local_store.item_name(iid)
            if isinstance(name, str) and needle in name.casefold():
                matched_ids.append(iid)
    else:
        matched_ids = sorted(price_map)

    total = len(matched_ids)
    rows: list[dict[str, Any]] = []
    for iid in matched_ids[:limit]:
        enrichment = local_store.price_enrichment(iid) if local_store is not None else None
        name = snap_names.get(iid) or (enrichment["name"] if enrichment is not None else None)
        rows.append(_price_row_view(iid, price_map.get(iid), name, enrichment))

    coverage = latest.get("priceCoverage")
    body.update(
        {
            "characterKey": pin.key.storage_id(),
            "query": query,
            "itemId": item_id,
            "prices": _price_provenance(latest),
            "priceCoverage": coverage if isinstance(coverage, dict) else None,
            "localGameData": local_status,
            "meta": meta,
            "items": rows,
            "total": total,
            "truncated": total > limit,
        }
    )
    return body


def _read_rules(call: Call) -> dict[str, str]:
    return _text_file(call, "COACH.md", "text/markdown", required=True)


def _read_brief(call: Call) -> dict[str, str]:
    return _text_file(call, "brief.json", "application/json", required=True)


def _read_brief_md(call: Call) -> dict[str, str]:
    return _text_file(call, "brief.md", "text/markdown", required=True)


def _read_debrief(call: Call) -> dict[str, str]:
    return _text_file(call, "debrief.md", "text/markdown", required=True)


def _read_character_journal_md(call: Call) -> dict[str, str]:
    text = _optional_file(call, "journal.md")
    if text is None:
        pin = call.pinned()
        text = render_journal_md(_derived_journal(pin), pin.revision)
    return {"text": text, "mimeType": "text/markdown"}


def _read_milestones(call: Call) -> dict[str, str]:
    pin = call.pinned()
    journal = _derived_journal(pin)
    body = {
        "schemaVersion": MILESTONE_SCHEMA_VERSION,
        "revision": pin.revision,
        "characterKey": journal.character_key or pin.key.storage_id(),
        "available": journal.available,
        "coverage": coverage_to_json(journal.coverage),
        "milestones": [milestone_to_json(item) for item in journal.milestones],
        "caveats": list(journal.caveats),
    }
    return {"text": json.dumps(body, sort_keys=True), "mimeType": "application/json"}


def _derived_journal(pin: CharacterPin) -> Any:
    return build_character_journal(_latest(pin), _history_doc(_history(pin)))


def _read_latest(call: Call) -> dict[str, str]:
    return _text_file(call, "latest.json", "application/json", required=True)


def _read_notes_resource(call: Call) -> dict[str, str]:
    pin = call.pinned()
    relative = memory_relative(pin.key, "notes.json")
    text = _optional_file(call, relative)
    if text is None:
        return {"text": json.dumps(missing_notes(pin.key), sort_keys=True), "mimeType": "application/json"}
    return {"text": text, "mimeType": "application/json"}


def _read_journal_resource(call: Call) -> dict[str, str]:
    pin = call.pinned()
    relative = memory_relative(pin.key, "journal.json")
    text = _optional_file(call, relative)
    if text is None:
        return {"text": json.dumps(missing_journal(pin.key), sort_keys=True), "mimeType": "application/json"}
    return {"text": text, "mimeType": "application/json"}


def _text_file(call: Call, path: str, mime: str, *, required: bool) -> dict[str, str]:
    text = _optional_file(call, path)
    if text is None:
        if required:
            raise ToolFailure("unavailable")
        return {"text": "", "mimeType": mime}
    return {"text": text, "mimeType": mime}


def _optional_file(call: Call, path: str) -> str | None:
    pin = call.pinned()
    text = pin.files.get(path)
    if text is None:
        return None
    return text


def _maybe_write(
    call: Call,
    arguments: Mapping[str, Any],
    path: str,
    content: str,
    current: str | None,
    message: str,
) -> dict[str, Any]:
    payload = {"dryRun": True, "valid": True, "path": path, "bytes": len(content.encode("utf-8"))}
    if not _armed(call.session, arguments):
        return payload
    if current != content:
        _write(call, path, content, message)
    return {"dryRun": False, "valid": True, "path": path, "bytes": payload["bytes"]}


def _write(call: Call, path: str, content: str, message: str) -> None:
    pin = call.pinned()
    try:
        call.session.store.write(path, content, message, expected_commit=pin.commit)
    except StoreError as err:
        raise ToolFailure(err.code, status=err.status) from err


def _load_notes(pin: CharacterPin, updated: datetime) -> tuple[NotesDoc, str, str | None]:
    relative = memory_relative(pin.key, "notes.json")
    current = pin.files.get(relative)
    if current is None:
        return empty_notes(pin.key, updated), relative, None
    return parse_notes(current.encode("utf-8"), character=pin.key), relative, current


def _load_journal(pin: CharacterPin, updated: datetime) -> tuple[JournalDoc, str, str | None]:
    relative = memory_relative(pin.key, "journal.json")
    current = pin.files.get(relative)
    if current is None:
        return empty_journal(pin.key, updated), relative, None
    return parse_journal(current.encode("utf-8"), character=pin.key), relative, current


def _filtered_notes(pin: CharacterPin, arguments: Mapping[str, Any]) -> dict[str, Any]:
    category = arguments.get("category")
    status = arguments.get("status")
    if category is not None and not isinstance(category, str):
        raise RpcFault(INVALID_PARAMS, "category")
    if status is not None and not isinstance(status, str):
        raise RpcFault(INVALID_PARAMS, "status")
    relative = memory_relative(pin.key, "notes.json")
    current = pin.files.get(relative)
    if current is None:
        body = missing_notes(pin.key)
        body["notes"] = []
        return body
    doc = parse_notes(current.encode("utf-8"), character=pin.key)
    notes = []
    for note in doc.notes:
        if category is not None and note.category != category:
            continue
        if status is not None and note.status != status:
            continue
        row = {
            "id": note.id,
            "category": note.category,
            "text": note.text,
            "recordedAt": note.recorded_at.strftime("%Y-%m-%dT%H:%M:%SZ"),
            "status": note.status,
        }
        if note.based_on_revision is not None:
            row["basedOnRevision"] = note.based_on_revision
        notes.append(row)
    return {
        "schemaVersion": doc.schema_version,
        "characterKey": pin.key.storage_id(),
        "updatedAt": doc.updated_at.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "notes": notes,
        "missing": False,
    }


def _journal_view(pin: CharacterPin, limit: int) -> dict[str, Any]:
    relative = memory_relative(pin.key, "journal.json")
    current = pin.files.get(relative)
    if current is None:
        return missing_journal(pin.key)
    doc = parse_journal(current.encode("utf-8"), character=pin.key)
    chosen = list(doc.entries)[-limit:]
    entries = []
    for entry in reversed(chosen):
        row: dict[str, Any] = {
            "id": entry.id,
            "recordedAt": entry.recorded_at.strftime("%Y-%m-%dT%H:%M:%SZ"),
            "summary": entry.summary,
            "adviceGiven": list(entry.advice_given),
        }
        if entry.session_id is not None:
            row["sessionId"] = entry.session_id
        if entry.based_on_revision is not None:
            row["basedOnRevision"] = entry.based_on_revision
        if entry.follow_up is not None:
            row["followUp"] = entry.follow_up
        entries.append(row)
    return {
        "schemaVersion": doc.schema_version,
        "characterKey": pin.key.storage_id(),
        "updatedAt": doc.updated_at.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "truncated": doc.truncated,
        "entries": entries,
        "missing": False,
    }


def _history(pin: CharacterPin) -> dict[str, Any]:
    text = pin.files.get("history.json")
    if not isinstance(text, str):
        raise ToolFailure("unavailable")
    try:
        data = json.loads(text)
    except json.JSONDecodeError as err:
        raise ToolFailure("unavailable") from err
    if not isinstance(data, dict):
        raise ToolFailure("unavailable")
    return data


def _latest(pin: CharacterPin) -> dict[str, Any]:
    text = pin.files.get("latest.json")
    if not isinstance(text, str):
        raise ToolFailure("unavailable")
    try:
        data = json.loads(text)
    except json.JSONDecodeError as err:
        raise ToolFailure("unavailable") from err
    if not isinstance(data, dict):
        raise ToolFailure("unavailable")
    return data


def _history_doc(raw: Mapping[str, Any]) -> HistoryDoc:
    try:
        return parse_history_object(raw)
    except Exception as err:
        raise ToolFailure("unavailable") from err


def _character_state(doc: HistoryDoc, key: CharacterKey) -> Any:
    for character in doc.characters:
        if character.key == key:
            return character
    return None


def _character_block(history: Mapping[str, Any], key: CharacterKey) -> dict[str, Any] | None:
    telemetry = history.get("telemetry")
    if not isinstance(telemetry, dict):
        return None
    characters = telemetry.get("characters")
    if not isinstance(characters, dict):
        return None
    block = characters.get(key.storage_id())
    if not isinstance(block, dict):
        return None
    return block


def _session_by_id(sessions: tuple[Any, ...], session_id: str) -> Any:
    for session in sessions:
        if session.ref.session_id == session_id:
            return session
    return None


def _session_view(session: Any) -> dict[str, Any]:
    flags = session.flags
    return {
        "sessionId": session.ref.session_id,
        "generation": session.ref.generation,
        "sequence": session.ref.sequence,
        "observedAt": session.ref.observed_at,
        "sessionSeconds": session.session_seconds,
        "netCashCopper": session.net_cash_copper,
        "xp": project_xp(session.xp),
        "goldPerHour": project_rate(session.gold, "copper"),
        "xpPerHour": project_rate(session.xp_rate, "xp"),
        "close": session.close,
        "incomplete": session.incomplete,
        "comparable": session.comparable,
        "flags": {
            "valid": flags.valid,
            "cached": flags.cached,
            "gap": flags.gap,
            "xpSequenceComplete": flags.xp_sequence_complete,
            "cashBaselineValid": flags.cash_baseline_valid,
            "coverageSufficient": flags.coverage_sufficient,
            "xpMeaningful": flags.xp_meaningful,
        },
    }


def _copied_caveats(
    pin: CharacterPin,
    latest: Mapping[str, Any],
    doc: HistoryDoc,
    selected: Any,
    baseline: Any,
    character: Any,
) -> list[Any]:
    text = pin.files.get("brief.json")
    if isinstance(text, str):
        try:
            data = json.loads(text)
        except json.JSONDecodeError:
            data = None
        if isinstance(data, dict):
            caveats = data.get("caveats")
            if isinstance(caveats, list):
                return list(caveats)
            return []
    return list(build_caveats(latest, doc, selected, baseline, character, pin.key))


def _baseline_reason(doc: HistoryDoc, key: CharacterKey, sessions: tuple[Any, ...], session_id: str) -> str:
    foreign = _foreign_or_missing(doc, key, session_id)
    if foreign == "character":
        return "character"
    character = _character_state(doc, key)
    if character is not None:
        for summary in character.summaries:
            if summary.session_id == session_id and summary.quarantined:
                return "quarantined"
    found = _session_by_id(sessions, session_id)
    if found is None:
        return "legacy"
    if found.incomplete or not found.comparable:
        return "incomplete"
    return "ok"


def _foreign_or_missing(doc: HistoryDoc, key: CharacterKey, session_id: str) -> str:
    for character in doc.characters:
        if character.key == key:
            continue
        for summary in character.summaries:
            if summary.session_id == session_id:
                return "character"
        if character.active is not None and character.active.session_id == session_id:
            return "character"
    return "missing"


def _ledger_view(latest: Mapping[str, Any]) -> dict[str, Any]:
    view = latest.get("ledgerView")
    out: dict[str, Any] = {"session": None, "retained": None}
    if not isinstance(view, dict):
        return out
    for name in ("schemaVersion", "detailCap", "capturedAt"):
        if name in view:
            out[name] = view[name]
    for name in ("session", "retained"):
        slice_ = view.get(name)
        out[name] = dict(slice_) if isinstance(slice_, dict) else None
    return out


def _filter_rows(raw: Any, arguments: Mapping[str, Any]) -> list[dict[str, Any]]:
    if not isinstance(raw, list):
        return []
    verdict = arguments.get("verdict")
    location = arguments.get("location")
    item_id = arguments.get("itemId")
    if verdict is not None and not isinstance(verdict, str):
        raise RpcFault(INVALID_PARAMS, "verdict")
    if location is not None and not isinstance(location, str):
        raise RpcFault(INVALID_PARAMS, "location")
    if item_id is not None and type(item_id) is not int:
        raise RpcFault(INVALID_PARAMS, "itemId")
    rows: list[dict[str, Any]] = []
    for item in raw:
        if not isinstance(item, dict):
            continue
        if verdict is not None and item.get("verdict") != verdict:
            continue
        if location is not None and item.get("location") != location:
            continue
        if item_id is not None and item.get("itemId") != item_id:
            continue
        rows.append(dict(item))
    return rows


def _cursor(arguments: Mapping[str, Any]) -> tuple[int, int] | None:
    if "generation" not in arguments and "afterSequence" not in arguments:
        return None
    generation = arguments.get("generation")
    sequence = arguments.get("afterSequence")
    if type(generation) is not int or type(sequence) is not int:
        raise RpcFault(INVALID_PARAMS, "afterSequence")
    return generation, sequence


def _sequence(row: Mapping[str, Any]) -> tuple[int, int]:
    generation = row.get("generation")
    sequence = row.get("sequence")
    if type(generation) is not int:
        generation = 0
    if type(sequence) is not int:
        sequence = 0
    return generation, sequence


def _row_time(value: Any) -> datetime | None:
    if not isinstance(value, str):
        return None
    try:
        return datetime.strptime(value, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
    except ValueError:
        return None


def _optional_time(value: Any, name: str) -> datetime | None:
    if value is None:
        return None
    parsed = _row_time(value)
    if parsed is None:
        raise RpcFault(INVALID_PARAMS, name)
    return parsed


def _bounded_int(value: Any, maximum: int, default: int) -> int:
    if value is None:
        return default
    if type(value) is not int:
        raise RpcFault(INVALID_PARAMS, "limit")
    if value < 1 or value > maximum:
        raise RpcFault(INVALID_PARAMS, "limit")
    return value


def _reject_foreign(arguments: Mapping[str, Any], key: CharacterKey) -> None:
    supplied = arguments.get("characterKey")
    if supplied is None:
        return
    if supplied != key.storage_id():
        raise ToolFailure("character")


def _note_id(value: Any) -> str:
    if not isinstance(value, str) or value == "":
        raise RpcFault(INVALID_PARAMS, "id")
    return value


def _mapping(value: Any, name: str) -> Mapping[str, Any]:
    if not isinstance(value, dict):
        raise RpcFault(INVALID_PARAMS, name)
    return value


def _armed(session: Session, arguments: Mapping[str, Any]) -> bool:
    return session.allow_writes and arguments.get("confirm") is True


def _aware(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc)


def _tool_result(payload: Mapping[str, Any], *, error: bool) -> dict[str, Any]:
    return {
        "content": [{"type": "text", "text": json.dumps(payload, ensure_ascii=False, sort_keys=True)}],
        "isError": error,
        "structuredContent": dict(payload),
    }


def _image_tool_result(result: ImageToolResult) -> dict[str, Any]:
    return {
        "content": [
            {"type": "image", "data": result.data, "mimeType": result.mime_type},
            {"type": "text", "text": json.dumps(result.metadata, ensure_ascii=False, sort_keys=True)},
        ],
        "isError": False,
        "structuredContent": dict(result.metadata),
    }


def _failure_body(err: ToolFailure) -> dict[str, Any]:
    body: dict[str, Any] = {"code": err.code, "reason": err.reason}
    if err.status is not None:
        body["status"] = err.status
    return body


def _fault(message_id: Any, fault: RpcFault) -> dict[str, Any]:
    return {
        "jsonrpc": "2.0",
        "id": message_id,
        "error": {"code": fault.code, "message": fault.reason, "data": {"reason": fault.reason}},
    }


def _pairs(pairs: list[tuple[Any, Any]]) -> dict[str, Any]:
    out: dict[str, Any] = {}
    for key, value in pairs:
        if key in out:
            raise ValueError("duplicate-key")
        out[key] = value
    return out


def _valid_id(value: Any) -> bool:
    if isinstance(value, str):
        return True
    return type(value) is int


def _emit(stdout: TextIO, payload: Mapping[str, Any]) -> None:
    stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
    stdout.flush()


def _diagnose(stderr: TextIO, session: Session, reason: str) -> None:
    print(redact(reason, session.token), file=stderr, flush=True)


def _clock() -> datetime:
    return datetime.now(timezone.utc)


def playbook_path() -> Path:
    return contract_dir() / PLAYBOOK_RELATIVE


def load_playbook() -> Playbook:
    path = playbook_path()
    try:
        raw_bytes = path.read_bytes()
        text = raw_bytes.decode("utf-8")
    except (OSError, UnicodeDecodeError) as err:
        raise RpcFault(INTERNAL_ERROR, "playbook-unavailable") from err
    match = _FRONTMATTER_RE.match(text)
    if match is None:
        raise RpcFault(INTERNAL_ERROR, "playbook-unavailable")
    frontmatter = _parse_frontmatter(match.group(1))
    name = frontmatter.get("name")
    description = frontmatter.get("description")
    body = match.group(2)
    if body.startswith("\r\n"):
        body = body[2:]
    elif body.startswith("\n"):
        body = body[1:]
    if name != SKILL_NAME or not description or not body.strip():
        raise RpcFault(INTERNAL_ERROR, "playbook-unavailable")
    return Playbook(
        name=name,
        description=description,
        frontmatter=frontmatter,
        body=body,
        raw=text,
        digest="sha256:" + hashlib.sha256(raw_bytes).hexdigest(),
        size=len(raw_bytes),
    )


def _parse_frontmatter(raw: str) -> dict[str, str]:
    fields: dict[str, str] = {}
    for line in raw.splitlines():
        if not line.strip():
            continue
        key, separator, value = line.partition(":")
        key = key.strip()
        if separator == "" or not key:
            raise RpcFault(INTERNAL_ERROR, "playbook-unavailable")
        text = value.strip()
        if len(text) >= 2 and text[0] in {'"', "'"} and text[-1] == text[0]:
            text = text[1:-1]
        if not text:
            raise RpcFault(INTERNAL_ERROR, "playbook-unavailable")
        fields[key] = text
    return fields


def _client_supports_skills(capabilities: Mapping[str, Any] | None) -> bool:
    if not isinstance(capabilities, dict):
        return False
    extensions = capabilities.get("extensions")
    if not isinstance(extensions, dict):
        return False
    return isinstance(extensions.get(SKILLS_EXTENSION), dict)


def _skill_entry() -> dict[str, Any]:
    playbook = load_playbook()
    return {
        "uri": SKILL_URI,
        "frontmatter": dict(playbook.frontmatter),
        "resources": [
            {
                "uri": SKILL_URI,
                "digest": playbook.digest,
                "size": playbook.size,
            }
        ],
    }


class _RefusedStore:
    def pin(self) -> CharacterPin:
        raise StoreError("unavailable")

    def write(self, path: str, content: str, message: str, *, expected_commit: str | None) -> None:
        del path, content, message, expected_commit
        raise StoreError("unavailable")


def _drain_line(stream: TextIO) -> None:
    while True:
        extra = stream.readline(8192)
        if extra == "" or "\n" in extra:
            return


def _input_schema(properties: dict[str, Any], required: list[str] | None = None) -> dict[str, Any]:
    schema: dict[str, Any] = {
        "type": "object",
        "additionalProperties": False,
        "properties": properties,
    }
    if required:
        schema["required"] = required
    return schema


def _int_schema(*, minimum: int, maximum: int, default: int | None = None) -> dict[str, Any]:
    schema: dict[str, Any] = {"type": "integer", "minimum": minimum, "maximum": maximum}
    if default is not None:
        schema["default"] = default
    return schema


def _no_argument_schema() -> dict[str, Any]:
    return _input_schema({})


def _inventory_schema() -> dict[str, Any]:
    return _input_schema(
        {
            "location": {"type": "string", "enum": list(INVENTORY_LOCATIONS), "default": "all"},
            "query": {"type": "string", "minLength": 1, "maxLength": QUERY_MAX},
            "limit": _int_schema(minimum=1, maximum=INVENTORY_LIMIT_MAX, default=INVENTORY_LIMIT_DEFAULT),
        }
    )


def _wait_schema() -> dict[str, Any]:
    return _input_schema(
        {
            "since": {"type": "string", "minLength": 1},
            "timeoutSeconds": _int_schema(minimum=1, maximum=WAIT_TIMEOUT_MAX, default=WAIT_TIMEOUT_DEFAULT),
        }
    )


def _events_since_schema() -> dict[str, Any]:
    return _input_schema(
        {
            "generation": {"type": "integer"},
            "afterSequence": {"type": "integer"},
            "role": {"type": "string", "enum": list(ROLES)},
            "limit": _int_schema(minimum=1, maximum=EVENT_LIMIT_MAX, default=EVENT_LIMIT_DEFAULT),
        }
    )


def _compare_schema() -> dict[str, Any]:
    return _input_schema(
        {
            "sessionId": {"type": "string", "minLength": 1},
            "baselineSessionId": {"type": "string", "minLength": 1},
        }
    )


def _ledger_schema() -> dict[str, Any]:
    return _input_schema(
        {
            "fromTime": {"type": "string", "format": "date-time"},
            "toTime": {"type": "string", "format": "date-time"},
            "source": {"type": "string"},
            "limit": _int_schema(minimum=1, maximum=LEDGER_LIMIT, default=LEDGER_LIMIT),
        }
    )


def _verdicts_schema() -> dict[str, Any]:
    return _input_schema(
        {
            "verdict": {"type": "string"},
            "location": {"type": "string"},
            "itemId": {"type": "integer"},
        }
    )


def _milestones_schema() -> dict[str, Any]:
    return _input_schema(
        {
            "kind": {"type": "string", "enum": list(MILESTONE_KINDS)},
            "majorOnly": {"type": "boolean", "default": False},
            "order": {"type": "string", "enum": ["newest", "oldest"], "default": "newest"},
            "limit": _int_schema(minimum=1, maximum=MILESTONE_LIMIT_MAX, default=MILESTONE_LIMIT_DEFAULT),
        }
    )


def _character_journal_schema() -> dict[str, Any]:
    return _input_schema(
        {
            "limit": _int_schema(minimum=1, maximum=JOURNAL_ENTRY_MAX, default=JOURNAL_ENTRY_DEFAULT),
            "includeCoachMemory": {"type": "boolean", "default": False},
        }
    )


def _memory_schema() -> dict[str, Any]:
    return _input_schema(
        {
            "kind": {"type": "string", "enum": ["notes", "journal"]},
            "category": {"type": "string", "enum": list(CATEGORIES)},
            "status": {"type": "string", "enum": list(STATUSES)},
            "limit": _int_schema(minimum=1, maximum=JOURNAL_READ_MAX, default=JOURNAL_READ_MAX),
        },
        ["kind"],
    )


def _confirm_fields() -> dict[str, Any]:
    return {
        "confirm": {"type": "boolean", "default": False},
        "characterKey": {"type": "string"},
    }


def _update_note_schema() -> dict[str, Any]:
    properties = {
        "action": {"type": "string", "enum": ["upsert", "resolve", "remove"]},
        "note": _note_body_schema(),
        "id": {"type": "string", "pattern": NOTE_ID_PATTERN},
    }
    properties.update(_confirm_fields())
    return _input_schema(properties, ["action"])


def _append_schema() -> dict[str, Any]:
    properties = {"entry": _entry_body_schema()}
    properties.update(_confirm_fields())
    return _input_schema(properties, ["entry"])


def _note_body_schema() -> dict[str, Any]:
    return {
        "type": "object",
        "additionalProperties": False,
        "required": ["id", "category", "text", "recordedAt", "status"],
        "properties": {
            "id": {"type": "string", "pattern": NOTE_ID_PATTERN},
            "category": {"type": "string", "enum": list(CATEGORIES)},
            "text": {"type": "string", "minLength": 1, "maxLength": 280},
            "recordedAt": {"type": "string", "format": "date-time"},
            "status": {"type": "string", "enum": list(STATUSES)},
            "basedOnRevision": {
                "anyOf": [
                    {"type": "null"},
                    {"type": "string", "pattern": "^[0-9a-f]{64}$"},
                ]
            },
        },
    }


def _entry_body_schema() -> dict[str, Any]:
    return {
        "type": "object",
        "additionalProperties": False,
        "required": ["id", "recordedAt", "summary", "adviceGiven"],
        "properties": {
            "id": {"type": "string", "pattern": NOTE_ID_PATTERN},
            "recordedAt": {"type": "string", "format": "date-time"},
            "summary": {"type": "string", "minLength": 1, "maxLength": 400},
            "adviceGiven": {
                "type": "array",
                "maxItems": 5,
                "items": {"type": "string", "minLength": 1, "maxLength": 160},
            },
            "sessionId": {
                "anyOf": [
                    {"type": "null"},
                    {"type": "string", "minLength": 1, "maxLength": 64},
                ]
            },
            "basedOnRevision": {
                "anyOf": [
                    {"type": "null"},
                    {"type": "string", "pattern": "^[0-9a-f]{64}$"},
                ]
            },
            "followUp": {
                "anyOf": [
                    {"type": "null"},
                    {"type": "string", "minLength": 1, "maxLength": 200},
                ]
            },
        },
    }


def _find_item_schema() -> dict[str, Any]:
    return _input_schema(
        {
            "query": {"type": "string", "minLength": 1, "maxLength": QUERY_MAX},
            "item_id": {"type": "integer", "minimum": 1},
            "limit": _int_schema(minimum=1, maximum=LOOKUP_LIMIT_MAX, default=LOOKUP_LIMIT_DEFAULT),
            "include_sources": {"type": "boolean", "default": False},
            "include_guesses": {"type": "boolean", "default": False},
        }
    )


def _find_npc_schema() -> dict[str, Any]:
    return _input_schema(
        {
            "query": {"type": "string", "minLength": 1, "maxLength": QUERY_MAX},
            "npc_id": {"type": "integer", "minimum": 1},
            "zone": {"type": "string", "minLength": 1, "maxLength": QUERY_MAX},
            "limit": _int_schema(minimum=1, maximum=LOOKUP_LIMIT_MAX, default=LOOKUP_LIMIT_DEFAULT),
        }
    )


def _find_quest_schema() -> dict[str, Any]:
    return _input_schema(
        {
            "query": {"type": "string", "minLength": 1, "maxLength": QUERY_MAX},
            "quest_id": {"type": "integer", "minimum": 1},
            "item_id": {"type": "integer", "minimum": 1},
            "limit": _int_schema(minimum=1, maximum=LOOKUP_LIMIT_MAX, default=LOOKUP_LIMIT_DEFAULT),
        }
    )


def _find_price_schema() -> dict[str, Any]:
    return _input_schema(
        {
            "query": {"type": "string", "minLength": 1, "maxLength": QUERY_MAX},
            "item_id": {"type": "integer", "minimum": 1},
            "character": {"type": "string", "minLength": 1, "maxLength": QUERY_MAX},
            "limit": _int_schema(minimum=1, maximum=LOOKUP_LIMIT_MAX, default=LOOKUP_LIMIT_DEFAULT),
        }
    )


if __name__ == "__main__":
    sys.exit(main())
