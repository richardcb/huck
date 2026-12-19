from __future__ import annotations

import base64
import hashlib
import json
import os
import re
import shutil
import unittest
from datetime import datetime, timezone
from io import StringIO
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Any, Mapping
from unittest.mock import patch

from companion.bundle import MANAGED_PATHS, contract_dir, load_staged, stage_bundle
from companion.git import GitHubGit
from companion.ingest import ingest_text
from companion.mcp import (
    INTERNAL_ERROR,
    INVALID_PARAMS,
    INVALID_REQUEST,
    MESSAGE_LIMIT,
    METHOD_NOT_FOUND,
    PARSE_ERROR,
    PROMPT_NAME,
    PROTOCOL_VERSION,
    SERVER_NAME,
    SKILL_URI,
    SKILLS_EXTENSION,
    WAIT_REMOTE_NOTE,
    Session,
    _parse_args,
    build_session,
    load_playbook,
    playbook_path,
    run_namespace,
    serve,
)
from companion.memory import MAX_JOURNAL_ENTRIES, NOTE_ID_PATTERN
from companion.paths import ConfigError
from companion.publish import _SECRET_RE, REPO_ENV, TOKEN_ENV, NullPublisher
from companion.screen import CaptureError, CaptureResult, encode_png_rgb
from companion.store import GitHubStore, LocalStore
from tests.test_publish import TOKEN, FakeGitHub, matching_lua

WHEN = datetime(2026, 11, 20, tzinfo=timezone.utc)
CHARACTER = "fallback:Everlook-Richard-pvp"
NOTES_RELATIVE = "memory/fallback/Everlook-Richard-pvp/notes.json"
JOURNAL_RELATIVE = "memory/fallback/Everlook-Richard-pvp/journal.json"
ALT_MARKER = "ALT-ONLY-MARKER"
LEGACY_MARKER = "legacy-point"
MOVED_MARKER = "MOVED-MARKER"
RATE_COPPER = 777
RATE_XP = 4242
SCORE = 615
SECRET_TEXT = "github_pat_ABCDEFGHIJ"
MACHINE_PATH_RE = re.compile(r"(?:[A-Za-z]:\\|/Users/|/home/|%USERPROFILE%|github\.token)")
SKILLS_CAPABILITIES: dict[str, Any] = {"extensions": {SKILLS_EXTENSION: {}}}
HUCK_URIS = {
    "huck://coach/rules",
    "huck://character/brief",
    "huck://character/brief.md",
    "huck://character/debrief",
    "huck://character/journal.md",
    "huck://character/milestones",
    "huck://character/latest",
    "huck://character/memory/notes",
    "huck://character/memory/journal",
}
NARROW_TOOLS = {"get_status", "get_location", "get_inventory", "get_quests", "wait_for_update"}
LOOKUP_TOOLS = {"find_item", "find_npc", "find_quest", "find_price"}
NO_ARGUMENT_TOOLS = {"get_status", "get_location", "get_quests"}
HUCK_TOOLS = NARROW_TOOLS | LOOKUP_TOOLS | {
    "get_events_since",
    "compare_sessions",
    "get_ledger_by_range",
    "get_item_verdicts",
    "get_memory",
    "get_milestones",
    "get_character_journal",
    "update_memory_note",
    "append_journal_entry",
    "capture_live_screen",
}


def _skill_markdown() -> tuple[str, dict[str, str], str]:
    raw = playbook_path().read_text(encoding="utf-8")
    opener, closer = "---\n", "\n---\n"
    if not raw.startswith(opener) or closer not in raw:
        raise AssertionError("SKILL.md is missing YAML frontmatter")
    front, body = raw.split(closer, 1)
    fields: dict[str, str] = {}
    for line in front[len(opener) :].splitlines():
        key, value = line.split(":", 1)
        fields[key.strip()] = value.strip()
    if body.startswith("\n"):
        body = body[1:]
    return raw, fields, body


def _empty_local(out: Path) -> Session:
    return Session(LocalStore(out), False, utcnow=lambda: WHEN)


def _empty_github() -> tuple[Session, FakeGitHub]:
    fake = FakeGitHub()
    session = Session(
        GitHubStore(GitHubGit(TOKEN, owner="example-owner", repo="example-snapshots", transport=fake)),
        False,
        utcnow=lambda: WHEN,
        token=TOKEN,
        source="github",
    )
    return session, fake


def _rpc(method: str, params: dict[str, Any] | None = None, *, id: Any = 1) -> dict[str, Any]:
    message: dict[str, Any] = {"jsonrpc": "2.0", "method": method}
    if id is not None:
        message["id"] = id
    if params is not None:
        message["params"] = params
    return message


def _exchange(session: Session, messages: list[dict[str, Any] | str]) -> tuple[list[dict[str, Any]], str]:
    lines = []
    for message in messages:
        if isinstance(message, str):
            lines.append(message if message.endswith("\n") else message + "\n")
        else:
            lines.append(json.dumps(message) + "\n")
    stdout = StringIO()
    stderr = StringIO()
    code = serve(StringIO("".join(lines)), stdout, stderr, session)
    assert code == 0
    replies = [json.loads(line) for line in stdout.getvalue().splitlines() if line.strip()]
    return replies, stderr.getvalue()


def _tool(replies: list[dict[str, Any]], index: int = -1) -> dict[str, Any]:
    result = replies[index]["result"]
    return result["structuredContent"]


def _mutate(path: Path, change: Any) -> None:
    data = json.loads(path.read_text(encoding="utf-8"))
    change(data)
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")


def _enrich(out: Path) -> str:
    bundle = out / "bundle"

    def history(data: dict[str, Any]) -> None:
        block = data["telemetry"]["characters"][CHARACTER]
        summary = block["summaries"][0]
        summary["goldPerHour"] = {"copperPerHour": RATE_COPPER}
        summary["xpPerHour"] = {"perHour": RATE_XP}
        block["coverageFromSequence"] = 4
        block["samples"] = [
            {
                "generation": 1,
                "sequence": 2,
                "sessionId": "sess-1",
                "marker": "sample-marker",
                "observedAt": "2026-11-13T12:05:00Z",
            }
        ]
        block["ledger"] = [
            {
                "generation": 1,
                "sequence": 3,
                "sessionId": "sess-1",
                "source": "loot",
                "copper": 424242,
                "observedAt": "2026-11-13T12:30:00Z",
            },
            {
                "generation": 1,
                "sequence": 4,
                "sessionId": "sess-1",
                "source": "mail",
                "copper": 11,
                "observedAt": "2026-11-13T18:00:00Z",
            },
        ]
        quarantined = dict(summary)
        quarantined["sessionId"] = "bad-base"
        quarantined["sequence"] = 6
        quarantined["quarantined"] = True
        incomplete = dict(summary)
        incomplete["sessionId"] = "open-1"
        incomplete["sequence"] = 5
        incomplete["coverageSufficient"] = False
        block["summaries"] = [summary, quarantined, incomplete]
        data["points"] = [{"sessionId": "legacy-1", "marker": LEGACY_MARKER}]
        data["telemetry"]["characters"]["id:Other-9"] = {
            "key": {"kind": "id", "token": "Other-9"},
            "streams": [],
            "samples": [
                {
                    "generation": 9,
                    "sequence": 9,
                    "sessionId": "alt-session",
                    "marker": ALT_MARKER,
                }
            ],
            "summaries": [
                {
                    **summary,
                    "sessionId": "alt-session",
                    "generation": 9,
                    "sequence": 9,
                    "netCashCopper": 99999,
                }
            ],
            "ledger": [],
            "active": None,
            "truncated": False,
            "coverageFromSequence": 9,
        }

    def latest(data: dict[str, Any]) -> None:
        data["advice"] = {
            "generatedAt": "2026-11-13T12:00:00Z",
            "source": "lua",
            "items": [
                {
                    "itemId": 2589,
                    "verdict": "vendor",
                    "location": "bags",
                    "score": SCORE,
                    "effortSeconds": 90,
                    "reasons": ["thin market"],
                    "priceAge": "cached-age",
                    "disenchant": {"expected": 12},
                    "upgrade": False,
                    "protection": "keep",
                }
            ]
            + [
                {"itemId": 3000 + index, "verdict": "vendor", "location": "bags", "score": index}
                for index in range(80)
            ],
            "sweep": [{"itemId": 4306, "verdict": "ah", "location": "bank", "score": 3}],
        }
        data["ledgerView"] = {
            "schemaVersion": 1,
            "detailCap": 200,
            "capturedAt": "2026-11-13T12:00:00Z",
            "session": {
                "sessionId": "sess-1",
                "netCopper": 200,
                "partial": True,
                "truncated": False,
                "reconciled": False,
                "marker": "session-slice",
            },
            "retained": {
                "netCopper": 50,
                "partial": False,
                "truncated": True,
                "reconciled": True,
                "marker": "retained-slice",
            },
        }
        data["priceCoverage"] = {
            "ageState": "stale",
            "stale": 3,
            "unpriced": 1,
            "copied": "verbatim-coverage",
        }

    _mutate(bundle / "history.json", history)
    _mutate(bundle / "latest.json", latest)
    staged = load_staged(out)
    assert staged is not None
    return staged.revision


def _notes_file(items: list[dict[str, Any]]) -> str:
    return json.dumps(
        {
            "schemaVersion": 1,
            "characterKey": CHARACTER,
            "updatedAt": "2026-11-13T12:00:00Z",
            "notes": items,
        },
        indent=2,
        sort_keys=True,
    ) + "\n"


def _prepare(out: Path, *, github: bool = False, allow_writes: bool = False) -> tuple[Session, FakeGitHub | None, str]:
    ingest_text(matching_lua(), out, NullPublisher())
    revision = _enrich(out)
    notes = _notes_file(
        [
            {
                "id": "bags",
                "category": "preference",
                "text": "Prefer linen bags",
                "recordedAt": "2026-11-13T12:00:00Z",
                "status": "active",
            },
            {
                "id": "goal1",
                "category": "goal",
                "text": "Reach twenty three",
                "recordedAt": "2026-11-13T12:00:00Z",
                "status": "active",
            },
        ]
    )
    relative = NOTES_RELATIVE
    if github:
        fake = FakeGitHub()
        staged = load_staged(out)
        assert staged is not None
        fake.seed(staged.files, extra={relative: notes, "README.md": "keep me\n"})
        session = Session(
            GitHubStore(GitHubGit(TOKEN, owner="example-owner", repo="example-snapshots", transport=fake)),
            allow_writes,
            utcnow=lambda: WHEN,
            token=TOKEN,
            source="github",
        )
        return session, fake, revision
    destination = out / relative
    destination.parent.mkdir(parents=True)
    destination.write_text(notes, encoding="utf-8")
    session = Session(LocalStore(out), allow_writes, utcnow=lambda: WHEN)
    return session, None, revision


def _journal_file(items: list[dict[str, Any]], *, truncated: bool = False) -> str:
    return json.dumps(
        {
            "schemaVersion": 1,
            "characterKey": CHARACTER,
            "updatedAt": "2026-11-13T12:00:00Z",
            "truncated": truncated,
            "entries": items,
        },
        indent=2,
        sort_keys=True,
    ) + "\n"


def _sized_rpc(size: int, *, id: Any = 1, method: str = "ping") -> str:
    prefix = f'{{"jsonrpc": "2.0", "method": "{method}", "id": {json.dumps(id)}, "pad": "'
    suffix = '"}'
    pad = size - len(prefix) - len(suffix)
    if pad < 0:
        raise AssertionError(f"size {size} is too small for {method}")
    text = prefix + ("x" * pad) + suffix
    if len(text.encode("utf-8")) != size:
        raise AssertionError("sized RPC is not the requested UTF-8 length")
    return text


def _github_session(
    files: Mapping[str, str],
    *,
    extra: Mapping[str, str] | None = None,
    allow_writes: bool = False,
) -> tuple[Session, FakeGitHub]:
    fake = FakeGitHub()
    fake.seed(files, extra=extra)
    session = Session(
        GitHubStore(GitHubGit(TOKEN, owner="example-owner", repo="example-snapshots", transport=fake)),
        allow_writes,
        utcnow=lambda: WHEN,
        token=TOKEN,
    )
    return session, fake


def _write_calls(fake: FakeGitHub, since: int = 0) -> list[dict[str, Any]]:
    return [call for call in fake.calls[since:] if call["method"] in ("POST", "PATCH", "PUT")]


def _unstamped_pair(out: Path) -> tuple[dict[str, Any], dict[str, Any]]:
    latest = json.loads((out / "latest.json").read_text(encoding="utf-8"))
    history = json.loads((out / "history.json").read_text(encoding="utf-8"))
    latest.pop("revision", None)
    history.pop("revision", None)
    return latest, history


class ProtocolTests(unittest.TestCase):
    def test_real_streams_are_switched_to_utf8(self) -> None:
        import io

        from companion import mcp as mcp_module

        text = '{"name":"\u6e2c\u8a66 \u2265"}' + "\n"
        raw = io.BytesIO()
        stream = io.TextIOWrapper(raw, encoding="cp1252", newline="")
        fixed = mcp_module._utf8(stream)
        self.assertEqual(fixed.encoding.lower().replace("-", ""), "utf8")
        fixed.write(text)
        fixed.flush()
        self.assertEqual(raw.getvalue(), text.encode("utf-8"))
        plain = io.StringIO()
        self.assertIs(mcp_module._utf8(plain), plain)

    def test_stdio_handshake_errors_and_bounds(self) -> None:
        with TemporaryDirectory() as tmp:
            session, _fake, _revision = _prepare(Path(tmp))
            oversized = "x" * (MESSAGE_LIMIT + 8)
            replies, stderr = _exchange(
                session,
                [
                    _rpc("initialize", {"protocolVersion": PROTOCOL_VERSION}, id=1),
                    _rpc("notifications/initialized", id=None),
                    _rpc("ping", id=2),
                    "{",
                    '{"jsonrpc":"2.0","id":4,"id":4,"method":"ping"}',
                    oversized,
                    _rpc("nope", id=6),
                    _rpc("nope", id=None),
                    _rpc("resources/read", {"uri": "huck://missing"}, id=8),
                    _rpc("tools/call", {"name": "missing_tool", "arguments": {}}, id=9),
                    _rpc("ping", id=10),
                ],
            )
        self.assertEqual(replies[0]["result"]["protocolVersion"], PROTOCOL_VERSION)
        self.assertEqual(replies[0]["result"]["serverInfo"]["name"], SERVER_NAME)
        self.assertEqual(replies[1]["id"], 2)
        self.assertEqual(replies[1]["result"], {})
        self.assertEqual(replies[2]["error"]["code"], PARSE_ERROR)
        self.assertEqual(replies[2]["error"]["data"]["reason"], "parse")
        self.assertEqual(replies[3]["error"]["code"], INVALID_REQUEST)
        self.assertEqual(replies[3]["error"]["data"]["reason"], "duplicate-key")
        self.assertEqual(replies[4]["error"]["data"]["reason"], "oversized")
        self.assertEqual(replies[5]["error"]["code"], METHOD_NOT_FOUND)
        self.assertEqual(replies[6]["error"]["code"], INVALID_PARAMS)
        self.assertEqual(replies[6]["error"]["data"]["reason"], "unknown-uri")
        self.assertEqual(replies[7]["error"]["data"]["reason"], "tool")
        self.assertNotIn("isError", replies[7])
        self.assertEqual(replies[8]["id"], 10)
        self.assertNotIn(TOKEN, stderr)
        self.assertIn("parse", stderr)
        listed = _exchange(session, [_rpc("resources/list"), _rpc("tools/list", id=2)])[0]
        uris = {item["uri"] for item in listed[0]["result"]["resources"]}
        self.assertEqual(uris, HUCK_URIS)
        names = {item["name"] for item in listed[1]["result"]["tools"]}
        self.assertEqual(names, HUCK_TOOLS)


class PlaybookTests(unittest.TestCase):
    def test_skill_file_is_canonical_and_outside_managed_paths(self) -> None:
        path = playbook_path()
        self.assertTrue(path.is_file())
        self.assertEqual(path, contract_dir() / "skills" / "huck-coach" / "SKILL.md")
        raw, fields, body = _skill_markdown()
        self.assertEqual(fields["name"], "huck-coach")
        self.assertTrue(fields["description"])
        self.assertIsNone(_SECRET_RE.search(raw))
        self.assertIsNone(MACHINE_PATH_RE.search(raw))
        self.assertEqual(len(MANAGED_PATHS), 8)
        self.assertNotIn("skills/huck-coach/SKILL.md", MANAGED_PATHS)
        self.assertNotIn("SKILL.md", MANAGED_PATHS)
        for needle in (
            "get_ledger_by_range",
            "--allow-writes",
            "confirm: true",
            "coach/COACH.md",
            "update_memory_note",
            "append_journal_entry",
            "get_milestones",
        "get_character_journal",
        "huck://character/journal.md",
        "huck://character/milestones",
        "includeCoachMemory",
        "characterKey",
        "untrusted",
        "capture_live_screen",
    ):
            self.assertIn(needle, body)
        playbook = load_playbook()
        self.assertEqual(playbook.body, body)
        self.assertEqual(playbook.raw, raw)
        self.assertEqual(playbook.digest, "sha256:" + hashlib.sha256(raw.encode("utf-8")).hexdigest())

    def test_initialize_advertises_prompts_without_skills(self) -> None:
        with TemporaryDirectory() as tmp:
            session = _empty_local(Path(tmp))
            replies, _stderr = _exchange(
                session,
                [
                    _rpc("initialize", {"protocolVersion": PROTOCOL_VERSION}),
                    _rpc("prompts/list", id=2),
                    _rpc("resources/list", id=3),
                    _rpc("tools/list", id=4),
                    _rpc("skills/list", id=5),
                    _rpc("tasks/list", id=6),
                    _rpc("resources/directory/read", {"uri": "skill://huck-coach"}, id=7),
                ],
            )
        capabilities = replies[0]["result"]["capabilities"]
        self.assertEqual(capabilities["prompts"], {})
        self.assertEqual(capabilities["resources"], {})
        self.assertEqual(capabilities["tools"], {})
        self.assertNotIn("extensions", capabilities)
        self.assertNotIn("tasks", capabilities)
        listed = replies[1]["result"]["prompts"]
        self.assertEqual(len(listed), 1)
        self.assertEqual(listed[0]["name"], PROMPT_NAME)
        self.assertTrue(listed[0]["description"])
        self.assertEqual(listed[0]["arguments"], [])
        self.assertEqual({item["uri"] for item in replies[2]["result"]["resources"]}, HUCK_URIS)
        self.assertEqual({item["name"] for item in replies[3]["result"]["tools"]}, HUCK_TOOLS)
        for reply in replies[4:]:
            self.assertEqual(reply["error"]["code"], METHOD_NOT_FOUND)

    def test_prompts_get_returns_stripped_body_and_rejects_bad_params(self) -> None:
        _raw, _fields, body = _skill_markdown()
        with TemporaryDirectory() as tmp:
            session = _empty_local(Path(tmp))
            replies, _stderr = _exchange(
                session,
                [
                    _rpc("prompts/get", {"name": PROMPT_NAME}),
                    _rpc("prompts/get", {"name": PROMPT_NAME, "arguments": {}}),
                    _rpc("prompts/get", {"name": PROMPT_NAME, "arguments": None}, id=3),
                    _rpc("prompts/get", {}, id=4),
                    _rpc("prompts/get", {"name": 1}, id=5),
                    _rpc("prompts/get", {"name": "missing-playbook"}, id=6),
                    _rpc("prompts/get", {"name": PROMPT_NAME, "arguments": []}, id=7),
                    _rpc("prompts/get", {"name": PROMPT_NAME, "arguments": {"extra": "no"}}, id=8),
                ],
            )
        for index in (0, 1, 2):
            result = replies[index]["result"]
            self.assertEqual(len(result["messages"]), 1)
            message = result["messages"][0]
            self.assertEqual(message["role"], "user")
            self.assertEqual(message["content"]["type"], "text")
            self.assertEqual(message["content"]["text"], body)
            self.assertFalse(message["content"]["text"].startswith("---"))
            self.assertNotIn("name: huck-coach", message["content"]["text"].splitlines()[0])
        self.assertEqual(replies[3]["error"]["code"], INVALID_PARAMS)
        self.assertEqual(replies[3]["error"]["data"]["reason"], "prompt")
        self.assertEqual(replies[4]["error"]["data"]["reason"], "prompt")
        self.assertEqual(replies[5]["error"]["data"]["reason"], "unknown-prompt")
        self.assertEqual(replies[6]["error"]["data"]["reason"], "arguments")
        self.assertEqual(replies[7]["error"]["data"]["reason"], "arguments")

    def test_prompts_work_without_a_snapshot_or_http(self) -> None:
        with TemporaryDirectory() as tmp:
            local = _empty_local(Path(tmp))
            local_replies, _stderr = _exchange(
                local,
                [
                    _rpc("prompts/list"),
                    _rpc("prompts/get", {"name": PROMPT_NAME}, id=2),
                ],
            )
            self.assertEqual(local_replies[0]["result"]["prompts"][0]["name"], PROMPT_NAME)
            self.assertEqual(local_replies[1]["result"]["messages"][0]["role"], "user")
        github, fake = _empty_github()
        github_replies, _stderr = _exchange(
            github,
            [
                _rpc("prompts/list"),
                _rpc("prompts/get", {"name": PROMPT_NAME, "arguments": {}}, id=2),
            ],
        )
        self.assertEqual(github_replies[0]["result"]["prompts"][0]["name"], PROMPT_NAME)
        self.assertEqual(github_replies[1]["result"]["messages"][0]["content"]["type"], "text")
        self.assertEqual(fake.calls, [])

    def test_unreadable_playbook_is_redacted(self) -> None:
        with TemporaryDirectory() as tmp:
            missing = Path(tmp) / "missing-SKILL.md"
            session = _empty_local(Path(tmp))
            stdout = StringIO()
            stderr = StringIO()
            payload = json.dumps(_rpc("prompts/get", {"name": PROMPT_NAME})) + "\n"
            with patch("companion.mcp.playbook_path", return_value=missing):
                serve(StringIO(payload), stdout, stderr, session)
            out_text = stdout.getvalue()
            err_text = stderr.getvalue()
        reply = json.loads(out_text)
        self.assertEqual(reply["error"]["code"], INTERNAL_ERROR)
        self.assertEqual(reply["error"]["data"]["reason"], "playbook-unavailable")
        self.assertNotIn(str(missing), out_text)
        self.assertNotIn(str(missing), err_text)
        self.assertNotIn(TOKEN, out_text)
        self.assertNotIn(TOKEN, err_text)

    def test_skills_over_mcp_are_negotiated_and_read_locally(self) -> None:
        raw, fields, _body = _skill_markdown()
        github, fake = _empty_github()
        replies, _stderr = _exchange(
            github,
            [
                _rpc(
                    "initialize",
                    {
                        "protocolVersion": PROTOCOL_VERSION,
                        "capabilities": SKILLS_CAPABILITIES,
                    },
                ),
                _rpc("skills/list", id=2),
                _rpc("skills/get", {"uri": SKILL_URI}, id=3),
                _rpc("resources/read", {"uri": SKILL_URI}, id=4),
                _rpc("resources/list", id=5),
                _rpc("tools/list", id=6),
                _rpc("prompts/list", id=7),
                _rpc("resources/directory/read", {"uri": "skill://huck-coach"}, id=8),
                _rpc("tasks/list", id=9),
                _rpc("skills/get", {"uri": "skill://missing/SKILL.md"}, id=10),
                _rpc("skills/get", {}, id=11),
            ],
        )
        capabilities = replies[0]["result"]["capabilities"]
        self.assertEqual(capabilities["prompts"], {})
        self.assertEqual(capabilities["extensions"], {SKILLS_EXTENSION: {}})
        self.assertNotIn("tasks", capabilities)
        listing = replies[1]["result"]
        self.assertEqual(listing["resultType"], "complete")
        self.assertEqual(listing["cacheScope"], "public")
        self.assertEqual(listing["ttlMs"], 300_000)
        self.assertEqual(len(listing["skills"]), 1)
        skill = listing["skills"][0]
        self.assertEqual(skill["uri"], SKILL_URI)
        self.assertEqual(skill["frontmatter"]["name"], fields["name"])
        self.assertEqual(skill["frontmatter"]["description"], fields["description"])
        resource = skill["resources"][0]
        self.assertEqual(resource["uri"], SKILL_URI)
        self.assertEqual(resource["digest"], "sha256:" + hashlib.sha256(raw.encode("utf-8")).hexdigest())
        self.assertEqual(resource["size"], len(raw.encode("utf-8")))
        fetched = replies[2]["result"]["skill"]
        self.assertEqual(fetched["uri"], SKILL_URI)
        self.assertEqual(fetched["frontmatter"]["name"], "huck-coach")
        self.assertEqual(replies[3]["result"]["contents"][0]["text"], raw)
        self.assertEqual({item["uri"] for item in replies[4]["result"]["resources"]}, HUCK_URIS)
        self.assertEqual({item["name"] for item in replies[5]["result"]["tools"]}, HUCK_TOOLS)
        self.assertEqual(replies[6]["result"]["prompts"][0]["name"], PROMPT_NAME)
        self.assertEqual(replies[7]["error"]["code"], METHOD_NOT_FOUND)
        self.assertEqual(replies[8]["error"]["code"], METHOD_NOT_FOUND)
        self.assertEqual(replies[9]["error"]["code"], INVALID_PARAMS)
        self.assertEqual(replies[9]["error"]["data"]["reason"], "unknown-skill")
        self.assertEqual(replies[10]["error"]["data"]["reason"], "uri")
        self.assertEqual(fake.calls, [])

    def test_malformed_initialize_capabilities_are_rejected(self) -> None:
        with TemporaryDirectory() as tmp:
            session = _empty_local(Path(tmp))
            replies, _stderr = _exchange(
                session,
                [
                    _rpc("initialize", {"protocolVersion": PROTOCOL_VERSION, "capabilities": []}),
                    _rpc(
                        "initialize",
                        {"protocolVersion": PROTOCOL_VERSION, "capabilities": "skills"},
                        id=2,
                    ),
                ],
            )
        self.assertEqual(replies[0]["error"]["code"], INVALID_PARAMS)
        self.assertEqual(replies[0]["error"]["data"]["reason"], "params")
        self.assertEqual(replies[1]["error"]["data"]["reason"], "params")
        self.assertFalse(session.skills)

    def test_readme_documents_prompt_and_optional_skills(self) -> None:
        readme = (Path(__file__).resolve().parents[1] / "README.md").read_text(encoding="utf-8")
        self.assertIn("huck-coach-playbook", readme)
        self.assertIn("prompts/list", readme)
        self.assertIn("prompts/get", readme)
        self.assertIn("io.modelcontextprotocol/skills", readme)
        self.assertIn("Skills over MCP", readme)
        self.assertIn("beta", readme)
        self.assertIn("--allow-writes", readme)
        self.assertIn("confirm", readme)
        self.assertIn("capture_live_screen", readme)


class ReadToolTests(unittest.TestCase):
    def test_local_reads_copy_lua_values_and_make_no_http(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            session, _fake, revision = _prepare(out)
            with patch("socket.create_connection", side_effect=AssertionError("http")):
                replies, _stderr = _exchange(
                    session,
                    [
                        _rpc("tools/call", {"name": "get_events_since", "arguments": {}}, id=1),
                        _rpc(
                            "tools/call",
                            {"name": "get_events_since", "arguments": {"role": "ledger", "limit": 1}},
                            id=2,
                        ),
                        _rpc(
                            "tools/call",
                            {
                                "name": "get_events_since",
                                "arguments": {"generation": 1, "afterSequence": 1},
                            },
                            id=3,
                        ),
                        _rpc("tools/call", {"name": "compare_sessions", "arguments": {}}, id=4),
                        _rpc(
                            "tools/call",
                            {"name": "compare_sessions", "arguments": {"baselineSessionId": "bad-base"}},
                            id=5,
                        ),
                        _rpc(
                            "tools/call",
                            {"name": "compare_sessions", "arguments": {"baselineSessionId": "open-1"}},
                            id=6,
                        ),
                        _rpc(
                            "tools/call",
                            {"name": "compare_sessions", "arguments": {"baselineSessionId": "legacy-1"}},
                            id=7,
                        ),
                        _rpc(
                            "tools/call",
                            {"name": "compare_sessions", "arguments": {"sessionId": "alt-session"}},
                            id=8,
                        ),
                        _rpc(
                            "tools/call",
                            {
                                "name": "get_ledger_by_range",
                                "arguments": {
                                    "fromTime": "2026-11-13T12:30:00Z",
                                    "toTime": "2026-11-13T12:30:00Z",
                                },
                            },
                            id=9,
                        ),
                        _rpc(
                            "tools/call",
                            {"name": "get_item_verdicts", "arguments": {"itemId": 2589}},
                            id=10,
                        ),
                        _rpc(
                            "tools/call",
                            {"name": "get_memory", "arguments": {"kind": "notes", "category": "goal"}},
                            id=11,
                        ),
                        _rpc("resources/read", {"uri": "huck://character/memory/notes"}, id=12),
                        _rpc("resources/read", {"uri": "huck://character/memory/journal"}, id=13),
                        _rpc("resources/read", {"uri": "huck://coach/rules"}, id=14),
                        _rpc("tools/call", {"name": "get_item_verdicts", "arguments": {}}, id=15),
                    ],
                )
            events = _tool(replies, 0)
            self.assertEqual(events["revision"], revision)
            self.assertEqual(events["coverageFromSequence"], 4)
            self.assertEqual(
                [row["role"] for row in events["events"]],
                ["summary", "sample", "ledger", "ledger", "summary", "summary"],
            )
            rendered = json.dumps(events)
            self.assertNotIn(ALT_MARKER, rendered)
            self.assertNotIn(LEGACY_MARKER, rendered)
            self.assertNotIn("99999", rendered)
            ledger_page = _tool(replies, 1)
            self.assertTrue(ledger_page["truncated"])
            self.assertEqual(ledger_page["events"][0]["record"]["source"], "loot")
            after = _tool(replies, 2)
            self.assertNotIn("summary", [row["role"] for row in after["events"][:1]])
            self.assertEqual(after["events"][0]["role"], "sample")
            compared = _tool(replies, 3)
            self.assertEqual(compared["selected"]["goldPerHour"], {"copperPerHour": RATE_COPPER})
            self.assertEqual(compared["selected"]["xpPerHour"], {"perHour": RATE_XP})
            self.assertEqual(compared["selected"]["netCashCopper"], 100)
            brief = json.loads((out / "bundle" / "brief.json").read_text(encoding="utf-8"))
            self.assertEqual(compared["caveats"], brief["caveats"])
            self.assertEqual(_tool(replies, 4)["code"], "baseline")
            self.assertEqual(_tool(replies, 4)["reason"], "quarantined")
            self.assertEqual(_tool(replies, 5)["reason"], "incomplete")
            self.assertEqual(_tool(replies, 6)["reason"], "legacy")
            self.assertEqual(_tool(replies, 7)["reason"], "character")
            ledger = _tool(replies, 8)
            self.assertEqual([row["source"] for row in ledger["rows"]], ["loot"])
            self.assertEqual(ledger["ledgerView"]["schemaVersion"], 1)
            self.assertEqual(ledger["ledgerView"]["detailCap"], 200)
            self.assertEqual(ledger["ledgerView"]["capturedAt"], "2026-11-13T12:00:00Z")
            self.assertEqual(ledger["ledgerView"]["session"]["marker"], "session-slice")
            self.assertEqual(ledger["ledgerView"]["retained"]["marker"], "retained-slice")
            dumped = json.dumps(ledger)
            self.assertNotIn("totalCopper", dumped)
            self.assertNotIn("reconciledCopper", dumped)
            verdicts = _tool(replies, 9)
            self.assertEqual(verdicts["items"][0]["score"], SCORE)
            self.assertEqual(verdicts["items"][0]["effortSeconds"], 90)
            self.assertEqual(verdicts["items"][0]["reasons"], ["thin market"])
            self.assertEqual(verdicts["priceCoverage"]["copied"], "verbatim-coverage")
            self.assertEqual(verdicts["advice"]["source"], "lua")
            self.assertFalse(verdicts["sweep"])
            notes = _tool(replies, 10)
            self.assertEqual([row["id"] for row in notes["notes"]["notes"]], ["goal1"])
            notes_res = json.loads(replies[11]["result"]["contents"][0]["text"])
            self.assertEqual([row["id"] for row in notes_res["notes"]], ["bags", "goal1"])
            journal = json.loads(replies[12]["result"]["contents"][0]["text"])
            self.assertTrue(journal["missing"])
            self.assertEqual(journal["characterKey"], CHARACTER)
            rules = replies[13]["result"]["contents"][0]["text"]
            self.assertIn("memory/<kind>/<token>/notes.json", rules)
            capped = _tool(replies, 14)
            self.assertTrue(capped["truncated"])
            self.assertEqual(len(capped["items"]), 80)
            self.assertEqual(capped["sweep"], [])
            shutil.rmtree(out / "bundle")
            fallback, _stderr = _exchange(
                session,
                [_rpc("tools/call", {"name": "compare_sessions", "arguments": {}})],
            )
            self.assertEqual(_tool(fallback)["selected"]["goldPerHour"], {"copperPerHour": 100})
            (out / "history.json").unlink()
            missing, _stderr = _exchange(
                session,
                [_rpc("tools/call", {"name": "compare_sessions", "arguments": {}})],
            )
            self.assertEqual(_tool(missing)["code"], "no-character")

    def test_github_pins_one_commit_and_refuses_special_modes(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            session, fake, revision = _prepare(out, github=True)
            assert fake is not None
            before = len(fake.calls)

            def move() -> None:
                staged = load_staged(out)
                assert staged is not None
                latest = json.loads(staged.files["latest.json"])
                latest["marker"] = MOVED_MARKER
                fake.commit_files({"latest.json": json.dumps(latest)})

            fake.after_get_ref = move
            replies, stderr = _exchange(
                session,
                [
                    _rpc("tools/call", {"name": "compare_sessions", "arguments": {}}),
                    _rpc("resources/read", {"uri": "huck://character/brief"}, id=2),
                ],
            )
            compared = _tool(replies, 0)
            self.assertEqual(compared["revision"], revision)
            self.assertNotIn(MOVED_MARKER, json.dumps(compared))
            self.assertIn(revision, replies[1]["result"]["contents"][0]["text"])
            refs = [call for call in fake.calls[before:] if "/git/ref/" in call["url"]]
            self.assertEqual(len(refs), 2)
            self.assertNotIn(TOKEN, stderr)
            fake.after_get_ref = None
            fake.modes["latest.json"] = "120000"
            refused, _stderr = _exchange(
                session,
                [_rpc("tools/call", {"name": "get_events_since", "arguments": {}})],
            )
            self.assertEqual(_tool(refused)["code"], "unavailable")
            fake.modes["latest.json"] = "100644"
            fake.modes["brief.json"] = "100755"
            kept, _stderr = _exchange(
                session,
                [
                    _rpc("resources/read", {"uri": "huck://character/brief"}),
                ],
            )
            self.assertIn(revision, kept[0]["result"]["contents"][0]["text"])


class WriteToolTests(unittest.TestCase):
    def test_writes_stay_dry_until_armed_and_confirmed(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            readonly, _fake, _revision = _prepare(out)
            note = {
                "id": "n1",
                "category": "reminder",
                "text": "Check the linen",
                "recordedAt": "2026-11-13T12:00:00Z",
                "status": "active",
            }
            notes_path = out / "memory/fallback/Everlook-Richard-pvp/notes.json"
            notes_path.unlink()
            replies, _stderr = _exchange(
                readonly,
                [
                    _rpc(
                        "tools/call",
                        {
                            "name": "update_memory_note",
                            "arguments": {"action": "upsert", "note": note, "confirm": True},
                        },
                    )
                ],
            )
            self.assertTrue(_tool(replies)["dryRun"])
            self.assertFalse(notes_path.exists())
            armed = Session(LocalStore(out), True, utcnow=lambda: WHEN)
            held, _stderr = _exchange(
                armed,
                [
                    _rpc(
                        "tools/call",
                        {
                            "name": "update_memory_note",
                            "arguments": {"action": "upsert", "note": note, "confirm": False},
                        },
                    )
                ],
            )
            self.assertTrue(_tool(held)["dryRun"])
            self.assertFalse(notes_path.exists())
            foreign, _stderr = _exchange(
                armed,
                [
                    _rpc(
                        "tools/call",
                        {
                            "name": "update_memory_note",
                            "arguments": {
                                "action": "upsert",
                                "note": note,
                                "confirm": True,
                                "characterKey": "id:Other-9",
                            },
                        },
                    )
                ],
            )
            self.assertEqual(_tool(foreign)["code"], "character")
            secret, _stderr = _exchange(
                armed,
                [
                    _rpc(
                        "tools/call",
                        {
                            "name": "update_memory_note",
                            "arguments": {
                                "action": "upsert",
                                "note": dict(note, text="github_pat_ABCDEFGHIJ"),
                                "confirm": True,
                            },
                        },
                    )
                ],
            )
            self.assertEqual(_tool(secret)["code"], "secret")
            removed, _stderr = _exchange(
                armed,
                [
                    _rpc(
                        "tools/call",
                        {
                            "name": "update_memory_note",
                            "arguments": {"action": "remove", "id": "missing", "confirm": True},
                        },
                    )
                ],
            )
            self.assertFalse(_tool(removed)["dryRun"])
            self.assertFalse(notes_path.exists())
            self.assertFalse((out / "memory/fallback/Everlook-Richard-pvp/journal.json").exists())
            added, _stderr = _exchange(
                armed,
                [
                    _rpc(
                        "tools/call",
                        {
                            "name": "update_memory_note",
                            "arguments": {"action": "upsert", "note": note, "confirm": True},
                        },
                    )
                ],
            )
            self.assertFalse(_tool(added)["dryRun"])
            self.assertIn("Check the linen", notes_path.read_text(encoding="utf-8"))
            entry = {
                "id": "j1",
                "recordedAt": "2026-11-13T12:00:00Z",
                "summary": "Sold spare linen",
                "adviceGiven": ["List the stack"],
            }
            appended, _stderr = _exchange(
                armed,
                [
                    _rpc(
                        "tools/call",
                        {
                            "name": "append_journal_entry",
                            "arguments": {"entry": entry, "confirm": True},
                        },
                    )
                ],
            )
            self.assertEqual(_tool(appended)["path"], "memory/fallback/Everlook-Richard-pvp/journal.json")
            self.assertTrue((out / _tool(appended)["path"]).is_file())


class SessionBuilderTests(unittest.TestCase):
    def test_local_source_does_not_construct_github(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            _prepare(out)
            args = _parse_args(["--output", str(out), "--source", "local"])
            with patch("companion.mcp.GitHubGit", side_effect=AssertionError("github")):
                session = build_session(args, utcnow=lambda: WHEN)
            with patch("socket.create_connection", side_effect=AssertionError("http")):
                replies, _stderr = _exchange(
                    session,
                    [_rpc("tools/call", {"name": "get_memory", "arguments": {"kind": "notes"}})],
                )
            self.assertEqual(_tool(replies)["notes"]["characterKey"], CHARACTER)
            self.assertIsInstance(session.store, LocalStore)


class FollowUpTests(unittest.TestCase):
    def test_ledger_view_copies_top_level_metadata_and_does_not_fabricate(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            session, _fake, _revision = _prepare(out)
            replies, _stderr = _exchange(
                session,
                [_rpc("tools/call", {"name": "get_ledger_by_range", "arguments": {}})],
            )
            view = _tool(replies)["ledgerView"]
            self.assertEqual(view["schemaVersion"], 1)
            self.assertEqual(view["detailCap"], 200)
            self.assertEqual(view["capturedAt"], "2026-11-13T12:00:00Z")
            self.assertEqual(view["session"]["marker"], "session-slice")
            self.assertEqual(view["retained"]["marker"], "retained-slice")

            def drop_view(data: dict[str, Any]) -> None:
                data.pop("ledgerView", None)

            _mutate(out / "bundle" / "latest.json", drop_view)
            missing, _stderr = _exchange(
                session,
                [_rpc("tools/call", {"name": "get_ledger_by_range", "arguments": {}})],
            )
            absent = _tool(missing)["ledgerView"]
            self.assertEqual(absent, {"session": None, "retained": None})
            self.assertNotIn("schemaVersion", absent)
            self.assertNotIn("detailCap", absent)
            self.assertNotIn("capturedAt", absent)

    def test_get_ledger_by_range_filters_flight_and_training_sources(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            session, _fake, _revision = _prepare(out)

            def add_flight_and_training(data: dict[str, Any]) -> None:
                chars = data["telemetry"]["characters"]
                for block in chars.values():
                    ledger = block.get("ledger")
                    if isinstance(ledger, list):
                        ledger.append(
                            {
                                "generation": 1,
                                "sequence": 901,
                                "sessionId": "closed-1",
                                "observedAt": "2026-11-13T12:35:00Z",
                                "copper": -500,
                                "source": "flight",
                                "confidence": "medium",
                                "coalesced": True,
                                "evidenceCount": 2,
                                "moneyAfterCopper": 10500,
                            }
                        )
                        ledger.append(
                            {
                                "generation": 1,
                                "sequence": 902,
                                "sessionId": "closed-1",
                                "observedAt": "2026-11-13T12:36:00Z",
                                "copper": -1200,
                                "source": "training",
                                "confidence": "medium",
                                "coalesced": True,
                                "evidenceCount": 2,
                                "moneyAfterCopper": 9300,
                            }
                        )

            _mutate(out / "bundle" / "history.json", add_flight_and_training)
            replies, _stderr = _exchange(
                session,
                [
                    _rpc("tools/call", {"name": "get_ledger_by_range", "arguments": {"source": "flight"}}, id=1),
                    _rpc("tools/call", {"name": "get_ledger_by_range", "arguments": {"source": "training"}}, id=2),
                ],
            )
            flight_res = _tool(replies, 0)
            training_res = _tool(replies, 1)
            self.assertEqual([r["source"] for r in flight_res["rows"]], ["flight"])
            self.assertEqual(flight_res["rows"][0]["copper"], -500)
            self.assertEqual([r["source"] for r in training_res["rows"]], ["training"])
            self.assertEqual(training_res["rows"][0]["copper"], -1200)

    def test_working_pair_fallback_serves_rules_and_honest_caveats(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            session, _fake, _revision = _prepare(out)
            shutil.rmtree(out / "bundle")
            self.assertFalse((out / "bundle").exists())
            replies, _stderr = _exchange(
                session,
                [
                    _rpc("resources/read", {"uri": "huck://coach/rules"}),
                    _rpc("tools/call", {"name": "compare_sessions", "arguments": {}}, id=2),
                    _rpc("resources/read", {"uri": "huck://character/brief"}, id=3),
                ],
            )
            expected = (contract_dir() / "COACH.md").read_text(encoding="utf-8")
            self.assertEqual(replies[0]["result"]["contents"][0]["text"], expected)
            compared = _tool(replies, 1)
            self.assertTrue(compared["caveats"])
            self.assertNotEqual(compared["caveats"], [])
            brief = json.loads(replies[2]["result"]["contents"][0]["text"])
            self.assertEqual(brief["code"], "unavailable")
            self.assertFalse((out / "bundle").exists())
            self.assertFalse((out / "brief.json").exists())
            self.assertFalse((out / "brief.md").exists())
            self.assertFalse((out / "debrief.md").exists())
            self.assertFalse((out / "brief.schema.json").exists())

    def test_tools_list_publishes_explicit_input_schemas(self) -> None:
        with TemporaryDirectory() as tmp:
            session, _fake, _revision = _prepare(Path(tmp))
            replies, _stderr = _exchange(session, [_rpc("tools/list")])
        tools = {item["name"]: item["inputSchema"] for item in replies[0]["result"]["tools"]}
        expected_required = {
            "get_status": [],
            "get_location": [],
            "get_inventory": [],
            "get_quests": [],
            "wait_for_update": [],
            "get_events_since": [],
            "compare_sessions": [],
            "get_ledger_by_range": [],
            "get_item_verdicts": [],
            "get_memory": ["kind"],
            "get_milestones": [],
            "get_character_journal": [],
            "update_memory_note": ["action"],
            "append_journal_entry": ["entry"],
            "capture_live_screen": [],
            "find_item": [],
            "find_npc": [],
            "find_quest": [],
            "find_price": [],
        }
        expected_properties: dict[str, dict[str, dict[str, Any]]] = {
            "get_status": {},
            "get_location": {},
            "get_quests": {},
            "get_inventory": {
                "location": {"type": "string", "enum": ["bags", "bank", "equipped", "all"], "default": "all"},
                "query": {"type": "string", "minLength": 1, "maxLength": 100},
                "limit": {"type": "integer", "minimum": 1, "maximum": 300, "default": 100},
            },
            "wait_for_update": {
                "since": {"type": "string", "minLength": 1},
                "timeoutSeconds": {"type": "integer", "minimum": 1, "maximum": 60, "default": 30},
            },
            "get_events_since": {
                "generation": {"type": "integer"},
                "afterSequence": {"type": "integer"},
                "role": {"enum": ["sample", "summary", "ledger"]},
                "limit": {"type": "integer", "minimum": 1, "maximum": 200},
            },
            "compare_sessions": {
                "sessionId": {"type": "string", "minLength": 1},
                "baselineSessionId": {"type": "string", "minLength": 1},
            },
            "get_ledger_by_range": {
                "fromTime": {"type": "string", "format": "date-time"},
                "toTime": {"type": "string", "format": "date-time"},
                "source": {"type": "string"},
                "limit": {"type": "integer", "minimum": 1, "maximum": 200},
            },
            "get_item_verdicts": {
                "verdict": {"type": "string"},
                "location": {"type": "string"},
                "itemId": {"type": "integer"},
            },
            "get_memory": {
                "kind": {"enum": ["notes", "journal"]},
                "category": {"enum": ["preference", "goal", "context", "reminder"]},
                "status": {"enum": ["active", "resolved"]},
                "limit": {"type": "integer", "minimum": 1, "maximum": 100},
            },
            "get_milestones": {
                "kind": {
                    "enum": [
                        "level",
                        "gold",
                        "net_worth",
                        "session",
                        "profession",
                        "reputation",
                        "quests",
                        "instance",
                    ]
                },
                "majorOnly": {"type": "boolean"},
                "order": {"enum": ["newest", "oldest"]},
                "limit": {"type": "integer", "minimum": 1, "maximum": 200},
            },
            "get_character_journal": {
                "limit": {"type": "integer", "minimum": 1, "maximum": 30},
                "includeCoachMemory": {"type": "boolean"},
            },
            "update_memory_note": {
                "action": {"enum": ["upsert", "resolve", "remove"]},
                "note": {"type": "object"},
                "id": {"type": "string", "pattern": NOTE_ID_PATTERN},
                "confirm": {"type": "boolean"},
                "characterKey": {"type": "string"},
            },
            "append_journal_entry": {
                "entry": {"type": "object"},
                "confirm": {"type": "boolean"},
                "characterKey": {"type": "string"},
            },
            "capture_live_screen": {
                "maxWidth": {"type": "integer", "minimum": 640, "maximum": 3840},
                "source": {"enum": ["auto", "os_window", "client_screenshot"]},
                "maxAgeSeconds": {"type": "integer", "minimum": 1, "maximum": 300},
            },
            "find_item": {
                "query": {"type": "string", "minLength": 1, "maxLength": 100},
                "item_id": {"type": "integer", "minimum": 1},
                "limit": {"type": "integer", "minimum": 1, "maximum": 25, "default": 10},
                "include_sources": {"type": "boolean", "default": False},
                "include_guesses": {"type": "boolean", "default": False},
            },
            "find_npc": {
                "query": {"type": "string", "minLength": 1, "maxLength": 100},
                "npc_id": {"type": "integer", "minimum": 1},
                "zone": {"type": "string", "minLength": 1, "maxLength": 100},
                "limit": {"type": "integer", "minimum": 1, "maximum": 25, "default": 10},
            },
            "find_quest": {
                "query": {"type": "string", "minLength": 1, "maxLength": 100},
                "quest_id": {"type": "integer", "minimum": 1},
                "item_id": {"type": "integer", "minimum": 1},
                "limit": {"type": "integer", "minimum": 1, "maximum": 25, "default": 10},
            },
            "find_price": {
                "query": {"type": "string", "minLength": 1, "maxLength": 100},
                "item_id": {"type": "integer", "minimum": 1},
                "character": {"type": "string", "minLength": 1, "maxLength": 100},
                "limit": {"type": "integer", "minimum": 1, "maximum": 25, "default": 10},
            },
        }
        self.assertEqual(set(tools), set(expected_required))
        for name, schema in tools.items():
            with self.subTest(name=name):
                self.assertEqual(schema["type"], "object")
                self.assertFalse(schema["additionalProperties"])
                if name in NO_ARGUMENT_TOOLS:
                    self.assertEqual(schema["properties"], {})
                else:
                    self.assertTrue(schema["properties"])
                self.assertEqual(schema.get("required", []), expected_required[name])
                for field, expect in expected_properties[name].items():
                    actual = schema["properties"][field]
                    for key, value in expect.items():
                        self.assertEqual(actual[key], value)

    def test_github_pin_requires_a_shared_revision(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            _prepare(out)
            staged = load_staged(out)
            assert staged is not None
            files = dict(staged.files)
            mismatched_history = json.loads(files["history.json"])
            mismatched_history["revision"] = "ff" * 32
            files["history.json"] = json.dumps(mismatched_history)
            session, _fake = _github_session(files)
            replies, _stderr = _exchange(
                session,
                [_rpc("tools/call", {"name": "get_events_since", "arguments": {}})],
            )
            self.assertEqual(_tool(replies)["code"], "unavailable")

            files = dict(staged.files)
            history_only = json.loads(files["history.json"])
            history_only.pop("revision", None)
            files["history.json"] = json.dumps(history_only)
            session, _fake = _github_session(files)
            replies, _stderr = _exchange(
                session,
                [_rpc("tools/call", {"name": "get_events_since", "arguments": {}})],
            )
            self.assertEqual(_tool(replies)["code"], "unavailable")

            files = dict(staged.files)
            mismatched_brief = json.loads(files["brief.json"])
            mismatched_brief["revision"] = "aa" * 32
            files["brief.json"] = json.dumps(mismatched_brief)
            session, _fake = _github_session(files)
            replies, _stderr = _exchange(
                session,
                [_rpc("tools/call", {"name": "get_events_since", "arguments": {}})],
            )
            self.assertEqual(_tool(replies)["code"], "unavailable")

            files = dict(staged.files)
            files["brief.json"] = "not-json"
            session, _fake = _github_session(files)
            replies, _stderr = _exchange(
                session,
                [_rpc("tools/call", {"name": "get_events_since", "arguments": {}})],
            )
            self.assertEqual(_tool(replies)["code"], "unavailable")

            latest, history = _unstamped_pair(out)
            session, _fake = _github_session(
                {
                    "latest.json": json.dumps(latest),
                    "history.json": json.dumps(history),
                    "brief.json": staged.files["brief.json"],
                }
            )
            replies, _stderr = _exchange(
                session,
                [_rpc("tools/call", {"name": "get_events_since", "arguments": {}})],
            )
            self.assertEqual(_tool(replies)["code"], "unavailable")

            session, _fake = _github_session(
                {
                    "latest.json": json.dumps(latest),
                    "history.json": json.dumps(history),
                }
            )
            replies, _stderr = _exchange(
                session,
                [_rpc("tools/call", {"name": "get_events_since", "arguments": {}})],
            )
            pinned = _tool(replies)
            self.assertNotEqual(pinned.get("code"), "unavailable")
            self.assertIn("revision", pinned)
            self.assertIn("events", pinned)

    def test_message_limit_is_applied_after_stripping_terminators(self) -> None:
        with TemporaryDirectory() as tmp:
            session, _fake, _revision = _prepare(Path(tmp))
            exact_lf = _sized_rpc(MESSAGE_LIMIT, id=1)
            exact_crlf = _sized_rpc(MESSAGE_LIMIT, id=2)
            over_lf = _sized_rpc(MESSAGE_LIMIT + 1, id=3)
            over_crlf = _sized_rpc(MESSAGE_LIMIT + 1, id=5)
            replies, _stderr = _exchange(
                session,
                [
                    exact_lf + "\n",
                    exact_crlf + "\r\n",
                    over_lf + "\n",
                    _rpc("ping", id=4),
                    over_crlf + "\r\n",
                    _rpc("ping", id=6),
                ],
            )
        self.assertEqual(replies[0]["id"], 1)
        self.assertEqual(replies[0]["result"], {})
        self.assertEqual(replies[1]["id"], 2)
        self.assertEqual(replies[1]["result"], {})
        self.assertEqual(replies[2]["error"]["code"], INVALID_REQUEST)
        self.assertEqual(replies[2]["error"]["data"]["reason"], "oversized")
        self.assertEqual(replies[3]["id"], 4)
        self.assertEqual(replies[3]["result"], {})
        self.assertEqual(replies[4]["error"]["code"], INVALID_REQUEST)
        self.assertEqual(replies[4]["error"]["data"]["reason"], "oversized")
        self.assertEqual(replies[5]["id"], 6)
        self.assertEqual(replies[5]["result"], {})

    def test_memory_writes_cover_dry_run_resolve_remove_secrets_and_eviction(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            readonly, _fake, _revision = _prepare(out)
            notes_path = out / NOTES_RELATIVE
            journal_path = out / JOURNAL_RELATIVE
            before_notes = notes_path.read_text(encoding="utf-8")
            note = {
                "id": "n1",
                "category": "reminder",
                "text": "Check the linen",
                "recordedAt": "2026-11-13T12:00:00Z",
                "status": "active",
            }
            entry = {
                "id": "j1",
                "recordedAt": "2026-11-13T12:00:00Z",
                "summary": "Sold spare linen",
                "adviceGiven": ["List the stack"],
            }
            dry, _stderr = _exchange(
                readonly,
                [
                    _rpc(
                        "tools/call",
                        {
                            "name": "update_memory_note",
                            "arguments": {"action": "upsert", "note": note, "confirm": True},
                        },
                        id=1,
                    ),
                    _rpc(
                        "tools/call",
                        {
                            "name": "append_journal_entry",
                            "arguments": {"entry": entry, "confirm": True},
                        },
                        id=2,
                    ),
                ],
            )
            self.assertTrue(_tool(dry, 0)["dryRun"])
            self.assertTrue(_tool(dry, 1)["dryRun"])
            self.assertEqual(notes_path.read_text(encoding="utf-8"), before_notes)
            self.assertFalse(journal_path.exists())
            armed = Session(LocalStore(out), True, utcnow=lambda: WHEN)
            held, _stderr = _exchange(
                armed,
                [
                    _rpc(
                        "tools/call",
                        {
                            "name": "update_memory_note",
                            "arguments": {"action": "upsert", "note": note, "confirm": False},
                        },
                        id=1,
                    ),
                    _rpc(
                        "tools/call",
                        {
                            "name": "append_journal_entry",
                            "arguments": {"entry": entry, "confirm": False},
                        },
                        id=2,
                    ),
                ],
            )
            self.assertTrue(_tool(held, 0)["dryRun"])
            self.assertTrue(_tool(held, 1)["dryRun"])
            self.assertEqual(notes_path.read_text(encoding="utf-8"), before_notes)
            self.assertFalse(journal_path.exists())

            resolved, _stderr = _exchange(
                armed,
                [
                    _rpc(
                        "tools/call",
                        {
                            "name": "update_memory_note",
                            "arguments": {"action": "resolve", "id": "bags", "confirm": True},
                        },
                    )
                ],
            )
            self.assertFalse(_tool(resolved)["dryRun"])
            notes = json.loads(notes_path.read_text(encoding="utf-8"))
            bags = next(item for item in notes["notes"] if item["id"] == "bags")
            self.assertEqual(bags["status"], "resolved")
            self.assertEqual(notes["updatedAt"], "2026-11-20T00:00:00Z")

            removed, _stderr = _exchange(
                armed,
                [
                    _rpc(
                        "tools/call",
                        {
                            "name": "update_memory_note",
                            "arguments": {"action": "remove", "id": "goal1", "confirm": True},
                        },
                    )
                ],
            )
            self.assertFalse(_tool(removed)["dryRun"])
            notes = json.loads(notes_path.read_text(encoding="utf-8"))
            self.assertEqual([item["id"] for item in notes["notes"]], ["bags"])

            secret_note = dict(note)
            secret_note["text"] = SECRET_TEXT
            secret_entry = dict(entry)
            secret_entry["summary"] = SECRET_TEXT
            rejected, _stderr = _exchange(
                armed,
                [
                    _rpc(
                        "tools/call",
                        {
                            "name": "update_memory_note",
                            "arguments": {
                                "action": "upsert",
                                "note": secret_note,
                                "confirm": True,
                            },
                        },
                        id=1,
                    ),
                    _rpc(
                        "tools/call",
                        {
                            "name": "append_journal_entry",
                            "arguments": {"entry": secret_entry, "confirm": True},
                        },
                        id=2,
                    ),
                    _rpc(
                        "tools/call",
                        {
                            "name": "update_memory_note",
                            "arguments": {
                                "action": "upsert",
                                "note": note,
                                "confirm": True,
                                "characterKey": "id:Other-9",
                            },
                        },
                        id=3,
                    ),
                    _rpc(
                        "tools/call",
                        {
                            "name": "append_journal_entry",
                            "arguments": {
                                "entry": entry,
                                "confirm": True,
                                "characterKey": "id:Other-9",
                            },
                        },
                        id=4,
                    ),
                ],
            )
            self.assertEqual(_tool(rejected, 0)["code"], "secret")
            self.assertEqual(_tool(rejected, 1)["code"], "secret")
            self.assertEqual(_tool(rejected, 2)["code"], "character")
            self.assertEqual(_tool(rejected, 3)["code"], "character")
            self.assertNotIn(SECRET_TEXT, notes_path.read_text(encoding="utf-8"))
            self.assertFalse(journal_path.exists())

            seeded = [
                {
                    "id": f"e{index}",
                    "recordedAt": "2026-11-13T12:00:00Z",
                    "summary": f"row {index}",
                    "adviceGiven": [],
                }
                for index in range(MAX_JOURNAL_ENTRIES)
            ]
            journal_path.parent.mkdir(parents=True, exist_ok=True)
            journal_path.write_text(_journal_file(seeded), encoding="utf-8")
            overflow = {
                "id": "overflow",
                "recordedAt": "2026-11-13T12:00:00Z",
                "summary": "newest",
                "adviceGiven": [],
            }
            appended, _stderr = _exchange(
                armed,
                [
                    _rpc(
                        "tools/call",
                        {
                            "name": "append_journal_entry",
                            "arguments": {"entry": overflow, "confirm": True},
                        },
                    )
                ],
            )
            self.assertFalse(_tool(appended)["dryRun"])
            body = json.loads(journal_path.read_text(encoding="utf-8"))
            self.assertTrue(body["truncated"])
            self.assertEqual(len(body["entries"]), MAX_JOURNAL_ENTRIES)
            self.assertEqual(body["entries"][0]["id"], "e1")
            self.assertEqual(body["entries"][-1]["id"], "overflow")
            self.assertNotIn("e0", [item["id"] for item in body["entries"]])

    def test_github_memory_commits_are_one_path_and_not_forced(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            readonly, fake, _revision = _prepare(out, github=True)
            assert fake is not None
            note = {
                "id": "n1",
                "category": "reminder",
                "text": "Check the linen",
                "recordedAt": "2026-11-13T12:00:00Z",
                "status": "active",
            }
            entry = {
                "id": "j1",
                "recordedAt": "2026-11-13T12:00:00Z",
                "summary": "Sold spare linen",
                "adviceGiven": ["List the stack"],
            }
            before_writes = len(_write_calls(fake))
            dry, _stderr = _exchange(
                readonly,
                [
                    _rpc(
                        "tools/call",
                        {
                            "name": "update_memory_note",
                            "arguments": {"action": "upsert", "note": note, "confirm": True},
                        },
                        id=1,
                    ),
                    _rpc(
                        "tools/call",
                        {
                            "name": "append_journal_entry",
                            "arguments": {"entry": entry, "confirm": True},
                        },
                        id=2,
                    ),
                ],
            )
            self.assertTrue(_tool(dry, 0)["dryRun"])
            self.assertTrue(_tool(dry, 1)["dryRun"])
            self.assertEqual(len(_write_calls(fake)), before_writes)

            session = Session(
                GitHubStore(GitHubGit(TOKEN, owner="example-owner", repo="example-snapshots", transport=fake)),
                True,
                utcnow=lambda: WHEN,
                token=TOKEN,
            )
            held, _stderr = _exchange(
                session,
                [
                    _rpc(
                        "tools/call",
                        {
                            "name": "update_memory_note",
                            "arguments": {"action": "upsert", "note": note, "confirm": False},
                        },
                        id=1,
                    ),
                    _rpc(
                        "tools/call",
                        {
                            "name": "append_journal_entry",
                            "arguments": {"entry": entry, "confirm": False},
                        },
                        id=2,
                    ),
                ],
            )
            self.assertTrue(_tool(held, 0)["dryRun"])
            self.assertTrue(_tool(held, 1)["dryRun"])
            self.assertEqual(len(_write_calls(fake)), before_writes)
            before = len(fake.calls)
            notes_reply, _stderr = _exchange(
                session,
                [
                    _rpc(
                        "tools/call",
                        {
                            "name": "update_memory_note",
                            "arguments": {"action": "upsert", "note": note, "confirm": True},
                        },
                    )
                ],
            )
            self.assertFalse(_tool(notes_reply)["dryRun"])
            self._assert_single_path_commit(fake, before, NOTES_RELATIVE, "coach notes")
            journal_before = len(fake.calls)
            journal_reply, _stderr = _exchange(
                session,
                [
                    _rpc(
                        "tools/call",
                        {
                            "name": "append_journal_entry",
                            "arguments": {"entry": entry, "confirm": True},
                        },
                    )
                ],
            )
            self.assertFalse(_tool(journal_reply)["dryRun"])
            self._assert_single_path_commit(fake, journal_before, JOURNAL_RELATIVE, "coach journal")
            remote = fake.files_at_head()
            for name in MANAGED_PATHS:
                self.assertIn(name, remote)
            self.assertEqual(remote["README.md"], "keep me\n")
            self.assertIn("Check the linen", remote[NOTES_RELATIVE])
            self.assertIn("Sold spare linen", remote[JOURNAL_RELATIVE])

            def move() -> None:
                fake.commit_files(extra={"README.md": "moved\n"})

            fake.after_get_ref = move
            conflict, _stderr = _exchange(
                session,
                [
                    _rpc(
                        "tools/call",
                        {
                            "name": "update_memory_note",
                            "arguments": {
                                "action": "upsert",
                                "note": dict(note, id="n2", text="Other note"),
                                "confirm": True,
                            },
                        },
                    )
                ],
            )
            self.assertEqual(_tool(conflict)["code"], "conflict")
            self.assertEqual(_tool(conflict)["status"], 409)
            fake.after_get_ref = None
            fake.conflict_unrelated = True
            unrelated, _stderr = _exchange(
                session,
                [
                    _rpc(
                        "tools/call",
                        {
                            "name": "append_journal_entry",
                            "arguments": {
                                "entry": dict(entry, id="j2", summary="Unrelated entry"),
                                "confirm": True,
                            },
                        },
                    )
                ],
            )
            self.assertEqual(_tool(unrelated)["code"], "conflict")
            self.assertEqual(_tool(unrelated)["status"], 422)
            self.assertNotIn("Unrelated entry", fake.files_at_head().get(JOURNAL_RELATIVE, ""))
            forces = [
                json.loads(call["body"].decode("utf-8")).get("force")
                for call in fake.calls
                if call["method"] == "PATCH"
            ]
            self.assertTrue(forces)
            self.assertTrue(all(force is False for force in forces))

    def _assert_single_path_commit(
        self, fake: FakeGitHub, since: int, path: str, message: str
    ) -> None:
        trees = [
            json.loads(call["body"].decode("utf-8"))
            for call in fake.calls[since:]
            if call["method"] == "POST" and call["url"].endswith("/git/trees")
        ]
        self.assertEqual([item["path"] for item in trees[-1]["tree"]], [path])
        self.assertIn("base_tree", trees[-1])
        patches = [call for call in fake.calls[since:] if call["method"] == "PATCH"]
        self.assertEqual(len(patches), 1)
        self.assertFalse(json.loads(patches[0]["body"].decode("utf-8"))["force"])
        messages = [
            json.loads(call["body"].decode("utf-8")).get("message")
            for call in fake.calls[since:]
            if call["method"] == "POST" and call["url"].endswith("/git/commits")
        ]
        self.assertEqual(messages, [message])


class JournalResourceTests(unittest.TestCase):
    def test_resources_and_tools_cover_the_journal(self) -> None:
        with TemporaryDirectory() as tmp:
            session, _fake, revision = _prepare(Path(tmp))
            replies, _stderr = _exchange(
                session,
                [
                    _rpc("resources/list", id=1),
                    _rpc("tools/list", id=2),
                    _rpc("resources/read", {"uri": "huck://character/journal.md"}, id=3),
                ],
            )
            resources = {item["uri"]: item for item in replies[0]["result"]["resources"]}
            self.assertEqual(resources["huck://character/journal.md"]["mimeType"], "text/markdown")
            self.assertEqual(resources["huck://character/journal.md"]["name"], "Character journal")
            self.assertEqual(resources["huck://character/milestones"]["mimeType"], "application/json")
            self.assertEqual(resources["huck://character/milestones"]["name"], "Milestones")
            names = [item["name"] for item in replies[1]["result"]["tools"]]
            self.assertIn("get_milestones", names)
            self.assertIn("get_character_journal", names)
            self.assertNotIn("propose_plan", names)
            self.assertNotIn("withdraw_plan", names)
            self.assertNotIn("huck://character/plan", resources)
            self.assertIn(revision, replies[2]["result"]["contents"][0]["text"])

    def test_seven_file_github_pin_derives_journal_without_writes(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            _prepare(out)
            staged = load_staged(out)
            assert staged is not None
            files = dict(staged.files)
            files.pop("journal.md")
            session, fake = _github_session(files)
            before = len(fake.calls)
            replies, _stderr = _exchange(
                session,
                [
                    _rpc("resources/read", {"uri": "huck://character/journal.md"}, id=1),
                    _rpc("resources/read", {"uri": "huck://character/milestones"}, id=2),
                ],
            )
            text = replies[0]["result"]["contents"][0]["text"]
            self.assertIn("# Journal", text)
            self.assertIn(staged.revision, text)
            self.assertEqual(replies[0]["result"]["contents"][0]["mimeType"], "text/markdown")
            payload = json.loads(replies[1]["result"]["contents"][0]["text"])
            self.assertIn("milestones", payload)
            self.assertEqual(payload["revision"], staged.revision)
            self.assertEqual(_write_calls(fake, before), [])

    def test_local_working_pair_derives_journal_without_writing_bundle(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            session, _fake, _revision = _prepare(out)
            shutil.rmtree(out / "bundle")
            replies, _stderr = _exchange(
                session,
                [_rpc("resources/read", {"uri": "huck://character/journal.md"})],
            )
            text = replies[0]["result"]["contents"][0]["text"]
            self.assertIn("# Journal", text)
            self.assertIn("revision:", text)
            self.assertFalse((out / "bundle").exists())
            self.assertFalse((out / "journal.md").exists())

    def test_get_milestones_filters_and_rejects_bad_params(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            history_path = out / "history.json"

            def plant(data: dict[str, Any]) -> None:
                block = data["telemetry"]["characters"][CHARACTER]
                block["samples"] = [
                    _level_sample(10, 19, "2026-11-13T11:00:00Z"),
                    _level_sample(11, 20, "2026-11-13T11:05:00Z"),
                    _level_sample(12, 21, "2026-11-13T11:10:00Z"),
                ]
                block["summaries"] = []
                block["active"] = None
                block.pop("milestones", None)
                block.pop("milestoneState", None)

            _mutate(history_path, plant)
            shutil.rmtree(out / "bundle")
            staged = stage_bundle(out)
            self.assertIsNotNone(staged)
            session = Session(LocalStore(out), False, utcnow=lambda: WHEN)
            replies, _stderr = _exchange(
                session,
                [
                    _rpc("tools/call", {"name": "get_milestones", "arguments": {"majorOnly": True}}, id=1),
                    _rpc(
                        "tools/call",
                        {"name": "get_milestones", "arguments": {"kind": "level", "order": "oldest"}},
                        id=2,
                    ),
                    _rpc("tools/call", {"name": "get_milestones", "arguments": {"kind": "level", "limit": 1}}, id=3),
                    _rpc("tools/call", {"name": "get_milestones", "arguments": {"kind": "nope"}}, id=4),
                    _rpc("tools/call", {"name": "get_milestones", "arguments": {"majorOnly": "yes"}}, id=5),
                    _rpc("tools/call", {"name": "get_milestones", "arguments": {"order": "sideways"}}, id=6),
                    _rpc("tools/call", {"name": "get_milestones", "arguments": {"limit": 0}}, id=7),
                    _rpc("tools/call", {"name": "get_milestones", "arguments": {"limit": 201}}, id=8),
                ],
            )
            major = _tool(replies, 0)
            self.assertEqual([row["id"] for row in major["milestones"]], ["level-20"])
            ordered = _tool(replies, 1)
            self.assertEqual([row["id"] for row in ordered["milestones"]], ["level-20", "level-21"])
            self.assertFalse(ordered["truncated"])
            limited = _tool(replies, 2)
            self.assertEqual(len(limited["milestones"]), 1)
            self.assertEqual(limited["milestones"][0]["id"], "level-21")
            self.assertTrue(limited["truncated"])
            for index, reason in ((3, "kind"), (4, "majorOnly"), (5, "order"), (6, "limit"), (7, "limit")):
                self.assertEqual(replies[index]["error"]["code"], INVALID_PARAMS)
                self.assertEqual(replies[index]["error"]["data"]["reason"], reason)

    def test_character_journal_keeps_coach_memory_separate_and_rates_verbatim(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            session, _fake, _revision = _prepare(out)
            memory = {
                "schemaVersion": 1,
                "characterKey": CHARACTER,
                "updatedAt": "2026-11-13T12:00:00Z",
                "truncated": False,
                "entries": [
                    {
                        "id": "j1",
                        "recordedAt": "2026-11-13T12:00:00Z",
                        "summary": "Sold spare linen",
                        "adviceGiven": ["List the stack"],
                    }
                ],
            }
            destination = out / JOURNAL_RELATIVE
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_text(json.dumps(memory, indent=2, sort_keys=True) + "\n", encoding="utf-8")
            session = Session(LocalStore(out), False, utcnow=lambda: WHEN)
            replies, _stderr = _exchange(
                session,
                [
                    _rpc("tools/call", {"name": "get_character_journal", "arguments": {}}, id=1),
                    _rpc(
                        "tools/call",
                        {"name": "get_character_journal", "arguments": {"includeCoachMemory": True, "limit": 5}},
                        id=2,
                    ),
                ],
            )
            plain = _tool(replies, 0)
            self.assertNotIn("coachMemory", plain)
            highlights = plain["highlights"]
            self.assertEqual(highlights["bestGoldPerHour"]["copper"], 777)
            self.assertEqual(highlights["bestXpPerHour"]["amount"], 4242)
            self.assertNotEqual(highlights["bestGoldPerHour"]["copper"], 100)
            remembered = _tool(replies, 1)
            self.assertEqual(remembered["coachMemory"]["entries"][0]["summary"], "Sold spare linen")
            self.assertFalse(remembered["coachMemory"]["missing"])
            rendered_entries = json.dumps(remembered["entries"])
            self.assertNotIn("Sold spare linen", rendered_entries)
            self.assertLessEqual(len(remembered["entries"]), 5)


class _FakeCapturer:
    def __init__(self, result: CaptureResult | None = None, error: CaptureError | None = None) -> None:
        self.calls: list[int] = []
        self.result = result
        self.error = error

    def capture(self, *, max_width: int) -> CaptureResult:
        self.calls.append(max_width)
        if self.error is not None:
            raise self.error
        assert self.result is not None
        return self.result


def _tiny_png() -> bytes:
    return encode_png_rgb(2, 1, bytes((10, 20, 30, 40, 50, 60)))


def _capture_result(*, method: str = "print_window") -> CaptureResult:
    png = _tiny_png()
    return CaptureResult(
        image=png,
        mime_type="image/png",
        width=2,
        height=1,
        source_width=800,
        source_height=400,
        method=method,
        captured_at=WHEN,
        age_seconds=0.0,
    )


class CaptureLiveScreenTests(unittest.TestCase):
    def test_returns_image_without_allow_writes(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            session, _fake, _revision = _prepare(out)
            capturer = _FakeCapturer(_capture_result())
            session.capturer = capturer
            before = list(out.rglob("*"))
            replies, stderr = _exchange(
                session,
                [_rpc("tools/call", {"name": "capture_live_screen", "arguments": {}})],
            )
            self.assertEqual(capturer.calls, [1920])
            result = replies[0]["result"]
            self.assertFalse(result["isError"])
            self.assertEqual(result["content"][0]["type"], "image")
            self.assertEqual(result["content"][0]["mimeType"], "image/png")
            png = _tiny_png()
            encoded = base64.b64encode(png).decode("ascii")
            self.assertEqual(result["content"][0]["data"], encoded)
            self.assertEqual(result["content"][1]["type"], "text")
            meta = result["structuredContent"]
            self.assertEqual(meta["source"], "os_window")
            self.assertEqual(meta["captureMethod"], "print_window")
            self.assertEqual(meta["width"], 2)
            self.assertEqual(meta["bytes"], len(png))
            self.assertNotIn("data", meta)
            self.assertNotIn(encoded, json.dumps(meta))
            self.assertIsNotNone(meta["snapshotCapturedAt"])
            self.assertIsInstance(meta["snapshotAgeSeconds"], float)
            self.assertNotIn(encoded, stderr)
            self.assertEqual(list(out.rglob("*")), before)

    def test_missing_snapshot_still_succeeds(self) -> None:
        with TemporaryDirectory() as tmp:
            session = _empty_local(Path(tmp))
            session.capturer = _FakeCapturer(_capture_result())
            replies, _stderr = _exchange(
                session,
                [_rpc("tools/call", {"name": "capture_live_screen", "arguments": {}})],
            )
            meta = _tool(replies)
            self.assertIsNone(meta["snapshotCapturedAt"])
            self.assertIsNone(meta["snapshotAgeSeconds"])
            self.assertFalse(replies[0]["result"]["isError"])

    def test_github_source_is_remote_source(self) -> None:
        with TemporaryDirectory() as tmp:
            session, _fake, _revision = _prepare(Path(tmp), github=True)
            session.capturer = _FakeCapturer(_capture_result())
            replies, _stderr = _exchange(
                session,
                [_rpc("tools/call", {"name": "capture_live_screen", "arguments": {}})],
            )
            self.assertTrue(replies[0]["result"]["isError"])
            self.assertEqual(_tool(replies)["code"], "remote_source")

    def test_invalid_parameters(self) -> None:
        with TemporaryDirectory() as tmp:
            session = _empty_local(Path(tmp))
            session.capturer = _FakeCapturer(_capture_result())
            replies, _stderr = _exchange(
                session,
                [
                    _rpc("tools/call", {"name": "capture_live_screen", "arguments": {"maxWidth": 12}}, id=1),
                    _rpc("tools/call", {"name": "capture_live_screen", "arguments": {"maxWidth": "wide"}}, id=2),
                    _rpc("tools/call", {"name": "capture_live_screen", "arguments": {"source": "desktop"}}, id=3),
                    _rpc("tools/call", {"name": "capture_live_screen", "arguments": {"maxAgeSeconds": 0}}, id=4),
                ],
            )
            for index, reason in ((0, "maxWidth"), (1, "maxWidth"), (2, "source"), (3, "maxAgeSeconds")):
                self.assertEqual(replies[index]["error"]["code"], INVALID_PARAMS)
                self.assertEqual(replies[index]["error"]["data"]["reason"], reason)

    def test_auto_falls_back_to_fresh_client_screenshot(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp) / "wow"
            shots = root / "_forever_" / "Screenshots"
            shots.mkdir(parents=True)
            png = _tiny_png()
            path = shots / "fresh.png"
            path.write_bytes(png)
            os.utime(path, (WHEN.timestamp() - 2, WHEN.timestamp() - 2))
            session = _empty_local(Path(tmp) / "out")
            session.capturer = _FakeCapturer(error=CaptureError("capture_blank"))
            session.wow_root = root
            replies, _stderr = _exchange(
                session,
                [_rpc("tools/call", {"name": "capture_live_screen", "arguments": {"source": "auto"}})],
            )
            meta = _tool(replies)
            self.assertEqual(meta["source"], "client_screenshot")
            self.assertEqual(meta["captureMethod"], "client_screenshot")
            self.assertIn("os_capture_blank", meta["warnings"])
            self.assertFalse(replies[0]["result"]["isError"])

    def test_auto_does_not_use_stale_client_when_wow_is_closed(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp) / "wow"
            shots = root / "_forever_" / "Screenshots"
            shots.mkdir(parents=True)
            path = shots / "fresh.png"
            path.write_bytes(_tiny_png())
            os.utime(path, (WHEN.timestamp() - 2, WHEN.timestamp() - 2))
            session = _empty_local(Path(tmp) / "out")
            session.capturer = _FakeCapturer(error=CaptureError("wow_not_running"))
            session.wow_root = root
            replies, _stderr = _exchange(
                session,
                [_rpc("tools/call", {"name": "capture_live_screen", "arguments": {}})],
            )
            self.assertTrue(replies[0]["result"]["isError"])
            self.assertEqual(_tool(replies)["code"], "wow_not_running")

    def test_parse_args_accepts_wow_root(self) -> None:
        args = _parse_args(["--wow-root", "/tmp/wow"])
        self.assertEqual(args.wow_root, Path("/tmp/wow"))
        self.assertEqual(args.source, "local")


def _level_sample(sequence: int, level: int, observed: str) -> dict[str, Any]:
    return {
        "generation": 1,
        "sequence": sequence,
        "sessionId": "sess-level",
        "observedAt": observed,
        "moneyCopper": 1000,
        "level": level,
        "valid": True,
        "cached": False,
        "gap": False,
        "xpSequenceComplete": True,
        "cashBaselineValid": True,
        "coverageSufficient": True,
        "xpMeaningful": True,
    }


CAPTURED = "2026-11-13T12:00:00Z"
CAPTURED_AGE = 561600  # WHEN minus CAPTURED, in seconds.
BANK_CACHED_AT = "2026-11-13T11:55:00Z"
BANK_AGE = 561900
NEWER_CAPTURED = "2026-11-13T12:30:00Z"


def _link(item_id: int, name: str) -> str:
    return f"|cffffffff|Hitem:{item_id}::::::::22:::::|h[{name}]|h|r"


def _narrow(out: Path, change: Any = None) -> tuple[Session, str]:
    """Fixture snapshot with the sections the narrow tools read. Synthetic data only."""
    session, _fake, revision = _prepare(out)

    def enrich(data: dict[str, Any]) -> None:
        data["bags"]["enumerated"] = True
        data["bags"]["fromCache"] = False
        data["bags"]["items"].extend(
            [
                {
                    "bag": 0,
                    "bagName": "Backpack",
                    "slot": 2,
                    "itemId": 4306,
                    "count": 5,
                    "quality": 1,
                    "bound": False,
                    "link": _link(4306, "Silk Cloth"),
                },
                {
                    "bag": 1,
                    "bagName": "Bag_1",
                    "slot": 1,
                    "itemId": 2592,
                    "count": 3,
                    "quality": 1,
                    "bound": False,
                    "link": _link(2592, "Wool Cloth"),
                },
            ]
        )
        data["advice"]["items"][0]["name"] = "Linen Cloth"
        data["prices"] = {
            "source": "Auctionator",
            "fromCache": False,
            "items": [
                {
                    "itemId": 2589,
                    "unitPrice": 15,
                    "age": 2,
                    "vendorPrice": 10,
                    "sellValue": 3,
                    "sellValueState": "positive",
                },
                {"itemId": 4306, "unitPrice": 120, "age": 9},
            ],
        }
        data["professions"] = {
            "primary": [
                {
                    "name": "Tailoring",
                    "group": "primary",
                    "skillId": 197,
                    "rank": 75,
                    "maxRank": 150,
                    "recipeCount": 12,
                    "scanned": True,
                    "incomplete": False,
                }
            ],
            "secondary": [
                {
                    "name": "First Aid",
                    "group": "secondary",
                    "skillId": 129,
                    "rank": 40,
                    "maxRank": 75,
                    "recipeCount": 3,
                    "scanned": True,
                    "incomplete": False,
                }
            ],
            "recipeCount": 15,
            "otherRecipeCount": 0,
            "scanned": 2,
            "unscanned": 0,
        }
        data["characterProgress"] = {
            "quests": {
                "questLog": [],
                "activeCount": 1,
                "completedCount": 42,
                "storedCount": 42,
                "truncated": False,
                "cap": 4000,
                "missingCompleted": False,
            }
        }
        if change is not None:
            change(data)

    _mutate(out / "bundle" / "latest.json", enrich)
    return session, revision


def _call(session: Session, name: str, arguments: dict[str, Any] | None = None) -> dict[str, Any]:
    replies, _stderr = _exchange(session, [_rpc("tools/call", {"name": name, "arguments": arguments or {}})])
    return replies[0]


def _narrow_github(out: Path, change: Any = None) -> tuple[Session, FakeGitHub, str]:
    _narrow(out, change)
    staged = load_staged(out)
    assert staged is not None
    session, fake = _github_session(staged.files)
    session.source = "github"
    return session, fake, staged.revision


class _CountingStore(LocalStore):
    def __init__(self, output_dir: Path) -> None:
        super().__init__(output_dir)
        self.pins = 0

    def pin(self) -> Any:
        self.pins += 1
        return super().pin()


class _FakeClock:
    def __init__(self, on_sleep: Any = None) -> None:
        self.now = 0.0
        self.sleeps: list[float] = []
        self.on_sleep = on_sleep

    def monotonic(self) -> float:
        return self.now

    def sleep(self, seconds: float) -> None:
        self.sleeps.append(seconds)
        self.now += seconds
        if self.on_sleep is not None:
            self.on_sleep(len(self.sleeps))


def _clocked(session: Session, clock: _FakeClock) -> Session:
    session.monotonic = clock.monotonic
    session.sleep = clock.sleep
    return session


def _land_newer_snapshot(out: Path, captured: str) -> None:
    """Move the staged pair to a newer capturedAt and keep it coherent, as the watcher would."""
    latest_path = out / "bundle" / "latest.json"
    history_path = out / "bundle" / "history.json"
    old = json.loads(latest_path.read_text(encoding="utf-8"))["capturedAt"]

    def history(data: dict[str, Any]) -> None:
        for item in data["telemetry"]["captures"]:
            if item.get("capturedAt") == old:
                item["capturedAt"] = captured

    def latest(data: dict[str, Any]) -> None:
        data["capturedAt"] = captured

    _mutate(history_path, history)
    _mutate(latest_path, latest)
    stamp = WHEN.timestamp()
    os.utime(latest_path, (stamp, stamp))


class NarrowStatusTests(unittest.TestCase):
    def test_get_status_is_small_copies_fields_and_dates_each_part(self) -> None:
        with TemporaryDirectory() as tmp:
            session, revision = _narrow(Path(tmp))
            with patch("socket.create_connection", side_effect=AssertionError("http")):
                reply = _call(session, "get_status")
        result = reply["result"]
        self.assertFalse(result["isError"])
        self.assertLess(len(result["content"][0]["text"].encode("utf-8")), 2048)
        status = result["structuredContent"]
        self.assertEqual(status["revision"], revision)
        self.assertEqual(status["capturedAt"], CAPTURED)
        self.assertEqual(status["trigger"], "logout")
        self.assertEqual(status["ageSeconds"], CAPTURED_AGE)
        self.assertEqual(
            status["character"],
            {
                "name": "Richard",
                "className": "Rogue",
                "level": 22,
                "xp": 100,
                "xpMax": 20000,
                "xpToNextLevel": 19900,
                "restedXp": 50,
                "money": 12345,
            },
        )
        self.assertEqual(status["location"], {"zone": "Stormwind City", "subzone": "Trade District"})
        session_view = status["session"]
        self.assertEqual(session_view["sessionSeconds"], 3600)
        self.assertEqual(session_view["xp"], {"exact": 50})
        self.assertEqual(session_view["netCashCopper"], 100)
        self.assertEqual(session_view["goldPerHour"], {"copperPerHour": 100})
        self.assertFalse(session_view["cached"])
        self.assertEqual(
            status["professions"],
            [
                {"name": "Tailoring", "rank": 75, "maxRank": 150},
                {"name": "First Aid", "rank": 40, "maxRank": 75},
            ],
        )
        self.assertNotIn("coachQuestion", status)
        self.assertNotIn("plan", status)
        data = status["data"]
        self.assertEqual(data["capturedAt"], CAPTURED)
        self.assertEqual(data["trigger"], "logout")
        self.assertEqual(data["ageSeconds"], CAPTURED_AGE)
        self.assertEqual(
            data["bags"],
            {"state": "live", "fromCache": False, "cachedAt": None, "ageSeconds": CAPTURED_AGE, "enumerated": True},
        )
        self.assertEqual(
            data["bank"],
            {
                "state": "cached",
                "fromCache": True,
                "cachedAt": BANK_CACHED_AT,
                "ageSeconds": BANK_AGE,
                "scanned": False,
            },
        )
        self.assertEqual(data["location"]["state"], "live")
        self.assertEqual(data["character"]["state"], "live")
        self.assertEqual(data["cachedSections"], [])

    def test_get_status_says_unknown_instead_of_inventing(self) -> None:
        def strip(data: dict[str, Any]) -> None:
            data["character"].pop("restedXp")
            data["character"]["xpMax"] = 0
            data["character"]["fromCache"] = True
            data["character"]["cachedAt"] = "2026-11-13T11:30:00Z"
            data.pop("session")
            data.pop("professions")
            data["cachedSections"] = [
                {"section": "quests", "fromCache": True, "cachedAt": "2026-11-13T11:30:00Z", "cachedServerTime": 1}
            ]

        with TemporaryDirectory() as tmp:
            session, _revision = _narrow(Path(tmp), strip)
            status = _tool([_call(session, "get_status")])
        self.assertIsNone(status["character"]["restedXp"])
        self.assertIsNone(status["character"]["xpToNextLevel"])
        self.assertEqual(status["character"]["xpMax"], 0)
        self.assertIsNone(status["session"])
        self.assertIsNone(status["professions"])
        self.assertNotIn("coachQuestion", status)
        self.assertNotIn("plan", status)
        self.assertEqual(
            status["data"]["character"],
            {"state": "cached", "fromCache": True, "cachedAt": "2026-11-13T11:30:00Z", "ageSeconds": 563400},
        )
        self.assertEqual(status["data"]["cachedSections"], [{"section": "quests", "cachedAt": "2026-11-13T11:30:00Z"}])

    def test_get_location_reports_live_and_cached_positions(self) -> None:
        with TemporaryDirectory() as tmp:
            session, _revision = _narrow(Path(tmp))
            live = _tool([_call(session, "get_location")])

            def cached(data: dict[str, Any]) -> None:
                data["location"].update(
                    {"fromCache": True, "cachedAt": "2026-11-13T11:40:00Z", "cachedServerTime": 1699999000}
                )

            _mutate(Path(tmp) / "bundle" / "latest.json", cached)
            old = _tool([_call(session, "get_location")])
        self.assertEqual(live["capturedAt"], CAPTURED)
        self.assertEqual(live["ageSeconds"], CAPTURED_AGE)
        for key, value in (
            ("zone", "Stormwind City"),
            ("subzone", "Trade District"),
            ("mapName", "Stormwind City"),
            ("uiMapId", 84),
            ("x", 0.4),
            ("y", 0.6),
            ("inInstance", False),
            ("instanceType", "none"),
        ):
            self.assertEqual(live[key], value)
        self.assertEqual(
            live["provenance"],
            {"state": "live", "fromCache": False, "cachedAt": None, "ageSeconds": CAPTURED_AGE},
        )
        self.assertEqual(
            old["provenance"],
            {"state": "cached", "fromCache": True, "cachedAt": "2026-11-13T11:40:00Z", "ageSeconds": 562800},
        )
        self.assertEqual(old["x"], 0.4)

    def test_get_quests_copies_the_log_and_flags_a_cached_list(self) -> None:
        with TemporaryDirectory() as tmp:
            session, _revision = _narrow(Path(tmp))
            live = _tool([_call(session, "get_quests")])

            def cached(data: dict[str, Any]) -> None:
                data["cachedSections"] = [
                    {"section": "quests", "fromCache": True, "cachedAt": "2026-11-13T11:30:00Z", "cachedServerTime": 1}
                ]

            _mutate(Path(tmp) / "bundle" / "latest.json", cached)
            old = _tool([_call(session, "get_quests")])
        self.assertEqual(live["capturedAt"], CAPTURED)
        self.assertEqual(live["ageSeconds"], CAPTURED_AGE)
        self.assertEqual(
            live["quests"],
            [
                {
                    "questId": 500,
                    "title": "A Simple Request",
                    "level": 22,
                    "isComplete": True,
                    "isFailed": False,
                    "objectives": [
                        {"text": "Pick a pocket", "type": "monster", "have": 1, "need": 1, "finished": True}
                    ],
                }
            ],
        )
        self.assertEqual(live["activeCount"], 1)
        self.assertEqual(live["completedCount"], 42)
        self.assertEqual(live["provenance"]["state"], "live")
        self.assertEqual(
            old["provenance"],
            {"state": "cached", "fromCache": True, "cachedAt": "2026-11-13T11:30:00Z", "ageSeconds": 563400},
        )

    def test_narrow_tools_read_one_github_commit_each(self) -> None:
        with TemporaryDirectory() as tmp:
            session, fake, revision = _narrow_github(Path(tmp))
            before = len(fake.calls)
            replies, stderr = _exchange(
                session,
                [
                    _rpc("tools/call", {"name": name, "arguments": {}}, id=index)
                    for index, name in enumerate(("get_status", "get_location", "get_inventory", "get_quests"), 1)
                ],
            )
        for reply in replies:
            body = reply["result"]["structuredContent"]
            self.assertFalse(reply["result"]["isError"])
            self.assertEqual(body["revision"], revision)
            self.assertEqual(body["capturedAt"], CAPTURED)
            self.assertEqual(body["ageSeconds"], CAPTURED_AGE)
        refs = [call for call in fake.calls[before:] if "/git/ref/" in call["url"]]
        self.assertEqual(len(refs), 4)
        self.assertEqual(_write_calls(fake, before), [])
        self.assertNotIn(TOKEN, stderr)

    def test_missing_snapshot_is_a_tool_error(self) -> None:
        with TemporaryDirectory() as tmp:
            session = _empty_local(Path(tmp))
            for name in ("get_status", "get_location", "get_inventory", "get_quests"):
                with self.subTest(name=name):
                    reply = _call(session, name)
                    self.assertTrue(reply["result"]["isError"])
                    self.assertEqual(reply["result"]["structuredContent"]["code"], "no-character")


class NarrowInventoryTests(unittest.TestCase):
    def test_rows_copy_prices_and_verdicts_with_container_provenance(self) -> None:
        with TemporaryDirectory() as tmp:
            session, _revision = _narrow(Path(tmp))
            inventory = _tool([_call(session, "get_inventory")])
        self.assertEqual(inventory["capturedAt"], CAPTURED)
        self.assertEqual(inventory["ageSeconds"], CAPTURED_AGE)
        self.assertEqual(inventory["location"], "all")
        self.assertEqual(
            inventory["containers"],
            {
                "bags": {
                    "state": "live",
                    "fromCache": False,
                    "cachedAt": None,
                    "ageSeconds": CAPTURED_AGE,
                    "enumerated": True,
                    "itemRows": 3,
                },
                "bank": {
                    "state": "cached",
                    "fromCache": True,
                    "cachedAt": BANK_CACHED_AT,
                    "ageSeconds": BANK_AGE,
                    "scanned": False,
                    "itemRows": 1,
                },
                "equipped": {
                    "state": "live",
                    "fromCache": False,
                    "cachedAt": None,
                    "ageSeconds": CAPTURED_AGE,
                    "itemRows": 2,
                },
            },
        )
        self.assertEqual(inventory["prices"], {"present": True, "fromCache": False, "cachedAt": None})
        self.assertEqual(inventory["total"], 6)
        self.assertFalse(inventory["truncated"])
        rows = inventory["items"]
        self.assertEqual([row["location"] for row in rows], ["bags", "bags", "bags", "bank", "equipped", "equipped"])
        linen = rows[0]
        self.assertEqual(
            linen,
            {
                "itemId": 2589,
                "name": "Linen Cloth",
                "location": "bags",
                "count": 20,
                "quality": 1,
                "bound": False,
                "price": {
                    "unitPrice": 15,
                    "age": 2,
                    "vendorPrice": 10,
                    "sellValue": 3,
                    "sellValueState": "positive",
                },
                "verdict": "vendor",
            },
        )
        silk = rows[1]
        self.assertEqual(silk["name"], "Silk Cloth")
        self.assertEqual(silk["price"], {"unitPrice": 120, "age": 9})
        self.assertNotIn("verdict", silk)
        wool = rows[2]
        self.assertNotIn("price", wool)
        bank = rows[3]
        self.assertEqual((bank["itemId"], bank["bound"], bank["count"]), (6948, True, 1))
        self.assertIsNone(bank["name"])
        helm, weapon = rows[4], rows[5]
        self.assertEqual((helm["name"], helm["slotName"]), ("Test Helm", "HEADSLOT"))
        self.assertIsNone(weapon["name"])
        self.assertNotIn("count", helm)
        dumped = json.dumps(inventory)
        self.assertNotIn("Hitem", dumped)
        self.assertNotIn("score", dumped)

    def test_query_limit_location_and_truncation(self) -> None:
        with TemporaryDirectory() as tmp:
            session, _revision = _narrow(Path(tmp))
            replies, _stderr = _exchange(
                session,
                [
                    _rpc("tools/call", {"name": "get_inventory", "arguments": {"query": "cloth"}}, id=1),
                    _rpc(
                        "tools/call",
                        {"name": "get_inventory", "arguments": {"query": " CLOTH ", "limit": 2}},
                        id=2,
                    ),
                    _rpc("tools/call", {"name": "get_inventory", "arguments": {"location": "bags"}}, id=3),
                    _rpc(
                        "tools/call",
                        {"name": "get_inventory", "arguments": {"location": "equipped", "query": "helm"}},
                        id=4,
                    ),
                    _rpc("tools/call", {"name": "get_inventory", "arguments": {"query": "no such thing"}}, id=5),
                ],
            )
        everything = _tool(replies, 0)
        self.assertEqual([row["name"] for row in everything["items"]], ["Linen Cloth", "Silk Cloth", "Wool Cloth"])
        self.assertEqual(everything["total"], 3)
        self.assertFalse(everything["truncated"])
        capped = _tool(replies, 1)
        self.assertEqual(len(capped["items"]), 2)
        self.assertEqual(capped["total"], 3)
        self.assertTrue(capped["truncated"])
        bags = _tool(replies, 2)
        self.assertEqual(set(bags["containers"]), {"bags"})
        self.assertEqual({row["location"] for row in bags["items"]}, {"bags"})
        helm = _tool(replies, 3)
        self.assertEqual(set(helm["containers"]), {"equipped"})
        self.assertEqual([row["itemId"] for row in helm["items"]], [11111])
        nothing = _tool(replies, 4)
        self.assertEqual((nothing["items"], nothing["total"], nothing["truncated"]), ([], 0, False))
        self.assertEqual(nothing["containers"]["bags"]["itemRows"], 3)

    def test_bad_arguments_are_invalid_params(self) -> None:
        with TemporaryDirectory() as tmp:
            session, _revision = _narrow(Path(tmp))
            cases = [
                ({"location": "pockets"}, "location"),
                ({"location": 1}, "location"),
                ({"limit": 0}, "limit"),
                ({"limit": 301}, "limit"),
                ({"limit": "10"}, "limit"),
                ({"query": 5}, "query"),
                ({"query": ""}, "query"),
                ({"query": "   "}, "query"),
                ({"query": "x" * 101}, "query"),
            ]
            replies, _stderr = _exchange(
                session,
                [
                    _rpc("tools/call", {"name": "get_inventory", "arguments": arguments}, id=index)
                    for index, (arguments, _reason) in enumerate(cases, 1)
                ],
            )
        for reply, (arguments, reason) in zip(replies, cases, strict=True):
            with self.subTest(arguments=arguments):
                self.assertEqual(reply["error"]["code"], INVALID_PARAMS)
                self.assertEqual(reply["error"]["data"]["reason"], reason)

    def test_unread_containers_say_so_instead_of_looking_empty(self) -> None:
        def unread(data: dict[str, Any]) -> None:
            data["bags"] = {"enumerated": False, "fromCache": False, "items": [], "bagSlotCounts": {}}
            data["bank"] = {
                "scanned": False,
                "fromCache": False,
                "openAtScan": False,
                "canView": False,
                "items": [],
                "bagSlotCounts": {},
            }

        with TemporaryDirectory() as tmp:
            session, _revision = _narrow(Path(tmp), unread)
            inventory = _tool([_call(session, "get_inventory")])
            status = _tool([_call(session, "get_status")])
        for container in (inventory["containers"], status["data"]):
            self.assertEqual(
                container["bags"],
                {"state": "not_read", "fromCache": False, "cachedAt": None, "ageSeconds": None, "enumerated": False}
                | ({"itemRows": 0} if "itemRows" in container["bags"] else {}),
            )
            self.assertEqual(container["bank"]["state"], "not_read")
            self.assertIsNone(container["bank"]["cachedAt"])
            self.assertIsNone(container["bank"]["ageSeconds"])
            self.assertFalse(container["bank"]["scanned"])
        self.assertEqual([row["location"] for row in inventory["items"]], ["equipped", "equipped"])

    def test_live_bank_and_cached_bags_and_equipment(self) -> None:
        def mixed(data: dict[str, Any]) -> None:
            data["bank"].update({"scanned": True, "fromCache": False, "cachedAt": CAPTURED, "openAtScan": True})
            data["bags"].update({"fromCache": True, "cachedAt": "2026-11-13T11:30:00Z", "cachedServerTime": 1})
            data["cachedSections"] = [
                {"section": "equipment", "fromCache": True, "cachedAt": "2026-11-13T11:40:00Z", "cachedServerTime": 2}
            ]

        with TemporaryDirectory() as tmp:
            session, _revision = _narrow(Path(tmp), mixed)
            containers = _tool([_call(session, "get_inventory")])["containers"]
        self.assertEqual((containers["bank"]["state"], containers["bank"]["ageSeconds"]), ("live", CAPTURED_AGE))
        self.assertTrue(containers["bank"]["scanned"])
        self.assertFalse(containers["bank"]["fromCache"])
        self.assertEqual(
            (containers["bags"]["state"], containers["bags"]["cachedAt"], containers["bags"]["ageSeconds"]),
            ("cached", "2026-11-13T11:30:00Z", 563400),
        )
        self.assertEqual(
            (containers["equipped"]["state"], containers["equipped"]["cachedAt"], containers["equipped"]["ageSeconds"]),
            ("cached", "2026-11-13T11:40:00Z", 562800),
        )


class WaitForUpdateTests(unittest.TestCase):
    def test_times_out_and_parses_only_once_while_files_are_unchanged(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            session, revision = _narrow(out)
            store = _CountingStore(out)
            session.store = store
            clock = _FakeClock()
            _clocked(session, clock)
            result = _tool([_call(session, "wait_for_update", {"since": CAPTURED, "timeoutSeconds": 2})])
        self.assertFalse(result["changed"])
        self.assertEqual(result["since"], CAPTURED)
        self.assertEqual(result["capturedAt"], CAPTURED)
        self.assertEqual(result["trigger"], "logout")
        self.assertEqual(result["ageSeconds"], CAPTURED_AGE)
        self.assertEqual(result["revision"], revision)
        self.assertEqual(result["waitedSeconds"], 2.0)
        self.assertAlmostEqual(sum(clock.sleeps), 2.0)
        self.assertTrue(all(seconds <= 0.5 for seconds in clock.sleeps))
        self.assertEqual(store.pins, 1)

    def test_returns_when_a_newer_snapshot_lands(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            session, _revision = _narrow(out)

            def land(count: int) -> None:
                if count == 2:
                    _land_newer_snapshot(out, NEWER_CAPTURED)

            clock = _FakeClock(land)
            _clocked(session, clock)
            result = _tool([_call(session, "wait_for_update", {"timeoutSeconds": 30})])
            self.assertTrue(result["changed"])
            self.assertIsNone(result["since"])
            self.assertEqual(result["capturedAt"], NEWER_CAPTURED)
            self.assertEqual(result["ageSeconds"], 559800)
            self.assertEqual(result["waitedSeconds"], 1.0)
            self.assertEqual(len(clock.sleeps), 2)
            status = _tool([_call(session, "get_status")])
            self.assertEqual(status["capturedAt"], NEWER_CAPTURED)

    def test_a_different_snapshot_with_the_same_stamp_is_a_change(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            session, revision = _narrow(out)
            restaged = "".join(reversed(revision))
            self.assertNotEqual(restaged, revision)

            def land(count: int) -> None:
                if count == 2:
                    # A second save inside the same second: the watcher restages the bundle
                    # under a new revision while capturedAt stays the same.
                    latest_path = out / "bundle" / "latest.json"
                    for name in ("latest.json", "history.json", "brief.json"):
                        _mutate(out / "bundle" / name, lambda data: data.update({"revision": restaged}))
                    stamp = WHEN.timestamp()
                    os.utime(latest_path, (stamp, stamp))

            clock = _FakeClock(land)
            _clocked(session, clock)
            result = _tool([_call(session, "wait_for_update", {"since": CAPTURED, "timeoutSeconds": 30})])
        self.assertTrue(result["changed"])
        self.assertEqual(result["capturedAt"], CAPTURED)
        self.assertEqual(result["revision"], restaged)
        self.assertEqual(result["waitedSeconds"], 1.0)

    def test_stale_since_returns_at_once(self) -> None:
        with TemporaryDirectory() as tmp:
            session, _revision = _narrow(Path(tmp))
            clock = _FakeClock()
            _clocked(session, clock)
            result = _tool([_call(session, "wait_for_update", {"since": "2026-11-13T11:00:00Z"})])
        self.assertTrue(result["changed"])
        self.assertEqual(result["capturedAt"], CAPTURED)
        self.assertEqual(clock.sleeps, [])

    def test_waits_for_a_first_snapshot_then_times_out_honestly(self) -> None:
        with TemporaryDirectory() as tmp:
            session = _empty_local(Path(tmp))
            clock = _FakeClock()
            _clocked(session, clock)
            reply = _call(session, "wait_for_update", {"timeoutSeconds": 1})
        self.assertTrue(reply["result"]["isError"])
        self.assertEqual(reply["result"]["structuredContent"]["code"], "no-character")
        self.assertAlmostEqual(sum(clock.sleeps), 1.0)

    def test_github_reads_once_and_never_sleeps(self) -> None:
        def no_sleep(seconds: float) -> None:
            raise AssertionError(f"slept {seconds}")

        with TemporaryDirectory() as tmp:
            session, fake, revision = _narrow_github(Path(tmp))
            session.sleep = no_sleep
            before = len(fake.calls)
            replies, _stderr = _exchange(
                session,
                [
                    _rpc("tools/call", {"name": "wait_for_update", "arguments": {"since": CAPTURED}}, id=1),
                    _rpc(
                        "tools/call",
                        {"name": "wait_for_update", "arguments": {"since": "2026-11-13T11:00:00Z"}},
                        id=2,
                    ),
                    _rpc("tools/call", {"name": "wait_for_update", "arguments": {}}, id=3),
                ],
            )
        same, older, bare = (_tool(replies, index) for index in range(3))
        self.assertFalse(same["changed"])
        self.assertTrue(older["changed"])
        self.assertFalse(bare["changed"])
        for body in (same, older, bare):
            self.assertEqual(body["note"], WAIT_REMOTE_NOTE)
            self.assertEqual(body["capturedAt"], CAPTURED)
            self.assertEqual(body["ageSeconds"], CAPTURED_AGE)
            self.assertEqual(body["revision"], revision)
            self.assertEqual(body["waitedSeconds"], 0.0)
        refs = [call for call in fake.calls[before:] if "/git/ref/" in call["url"]]
        self.assertEqual(len(refs), 3)
        self.assertEqual(_write_calls(fake, before), [])

    def test_bad_arguments_are_invalid_params(self) -> None:
        with TemporaryDirectory() as tmp:
            session, _revision = _narrow(Path(tmp))
            _clocked(session, _FakeClock())
            cases = [
                ({"timeoutSeconds": 0}, "timeoutSeconds"),
                ({"timeoutSeconds": 61}, "timeoutSeconds"),
                ({"timeoutSeconds": "5"}, "timeoutSeconds"),
                ({"timeoutSeconds": 1.5}, "timeoutSeconds"),
                ({"since": 5}, "since"),
                ({"since": ""}, "since"),
            ]
            replies, _stderr = _exchange(
                session,
                [
                    _rpc("tools/call", {"name": "wait_for_update", "arguments": arguments}, id=index)
                    for index, (arguments, _reason) in enumerate(cases, 1)
                ],
            )
        for reply, (arguments, reason) in zip(replies, cases, strict=True):
            with self.subTest(arguments=arguments):
                self.assertEqual(reply["error"]["code"], INVALID_PARAMS)
                self.assertEqual(reply["error"]["data"]["reason"], reason)

    def test_local_store_marker_tracks_the_files_pin_reads(self) -> None:
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            _narrow(out)
            store = LocalStore(out)
            first = store.marker()
            self.assertEqual(first, store.marker())
            self.assertEqual(len(first), 2)
            self.assertTrue(all(stamp is not None for stamp in first))
            _land_newer_snapshot(out, NEWER_CAPTURED)
            self.assertNotEqual(first, store.marker())
            shutil.rmtree(out / "bundle")
            self.assertIsNone(store.marker()[0])


class NarrowDocsTests(unittest.TestCase):
    def test_playbook_sends_agents_to_the_narrow_tools_first(self) -> None:
        _raw, _fields, body = _skill_markdown()
        for name in sorted(NARROW_TOOLS):
            self.assertIn(name, body)
        self.assertIn("huck://character/latest", body)
        self.assertIn("not_read", body)
        self.assertIn("since", body)
        self.assertLess(body.index("get_status"), body.index("## Before you advise"))
        self.assertIsNone(MACHINE_PATH_RE.search(body))

    def test_readme_explains_how_to_connect_an_agent(self) -> None:
        readme = (Path(__file__).resolve().parents[1] / "README.md").read_text(encoding="utf-8")
        self.assertIn("### Connect an agent", readme)
        self.assertIn(
            'claude mcp add --scope user huck -e "PYTHONPATH=%CD%" -e PYTHONIOENCODING=utf-8 '
            "-- py -3 -m companion.mcp --source local",
            readme,
        )
        self.assertIn("claude_desktop_config.json", readme)
        self.assertIn('"PYTHONIOENCODING": "utf-8"', readme)
        for name in sorted(NARROW_TOOLS):
            self.assertIn(f"`{name}`", readme)


class LocalGameLookupTests(unittest.TestCase):
    def test_tools_list_advertises_lookup_schemas_and_bounds(self) -> None:
        with TemporaryDirectory() as tmp:
            session = _empty_local(Path(tmp))
            replies, _stderr = _exchange(session, [_rpc("tools/list")])
        tools = {item["name"]: item for item in replies[0]["result"]["tools"]}
        for name in sorted(LOOKUP_TOOLS):
            self.assertIn(name, tools)
            schema = tools[name]["inputSchema"]
            self.assertEqual(schema["type"], "object")
            self.assertIs(schema["additionalProperties"], False)
            limit = schema["properties"]["limit"]
            self.assertEqual(limit, {"type": "integer", "minimum": 1, "maximum": 25, "default": 10})
        self.assertIn("include_sources", tools["find_item"]["inputSchema"]["properties"])
        self.assertIn("include_guesses", tools["find_item"]["inputSchema"]["properties"])
        self.assertIn("zone", tools["find_npc"]["inputSchema"]["properties"])
        self.assertIn("quest_id", tools["find_quest"]["inputSchema"]["properties"])
        self.assertIn("character", tools["find_price"]["inputSchema"]["properties"])

    def test_lookup_tools_validate_arguments_and_limits(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            session = _empty_local(root / "out")
            session.wow_root = root / "wow"
            cases = [
                ("find_item", {}, "query"),
                ("find_item", {"item_id": 0}, "item_id"),
                ("find_item", {"item_id": True}, "item_id"),
                ("find_item", {"query": "x", "limit": 0}, "limit"),
                ("find_item", {"query": "x", "limit": 26}, "limit"),
                ("find_item", {"query": "x", "include_sources": "yes"}, "include_sources"),
                ("find_item", {"query": "x", "include_guesses": 1}, "include_guesses"),
                ("find_npc", {}, "query"),
                ("find_npc", {"npc_id": -1}, "npc_id"),
                ("find_npc", {"zone": "   "}, "zone"),
                ("find_npc", {"query": "a", "limit": 30}, "limit"),
                ("find_quest", {}, "query"),
                ("find_quest", {"quest_id": "6"}, "quest_id"),
                ("find_quest", {"item_id": 0}, "item_id"),
                ("find_price", {"limit": 26}, "limit"),
                ("find_price", {"item_id": -5}, "item_id"),
                ("find_price", {"character": ""}, "character"),
            ]
            replies, _stderr = _exchange(
                session,
                [
                    _rpc("tools/call", {"name": name, "arguments": args}, id=idx)
                    for idx, (name, args, _reason) in enumerate(cases, 1)
                ],
            )
        for reply, (name, args, reason) in zip(replies, cases, strict=True):
            with self.subTest(tool=name, args=args):
                self.assertEqual(reply["error"]["code"], INVALID_PARAMS)
                self.assertEqual(reply["error"]["data"]["reason"], reason)

    def test_local_lookups_work_with_synthetic_fixtures_and_fail_cleanly_when_missing(self) -> None:
        from tests.test_gamedata import write_synthetic_itemtree

        with TemporaryDirectory() as tmp:
            base = Path(tmp)
            wow_present = base / "wow_present"
            wow_missing = base / "wow_missing"
            write_synthetic_itemtree(wow_present)
            session = _empty_local(base / "out")
            session.wow_root = wow_present

            with patch("socket.create_connection", side_effect=AssertionError("http")):
                replies, stderr = _exchange(
                    session,
                    [
                        _rpc(
                            "tools/call",
                            {"name": "find_item", "arguments": {"item_id": 9101, "include_sources": True}},
                            id=1,
                        ),
                        _rpc(
                            "tools/call",
                            {"name": "find_npc", "arguments": {"query": "ada", "limit": 5}},
                            id=2,
                        ),
                        _rpc(
                            "tools/call",
                            {"name": "find_quest", "arguments": {"quest_id": 501}},
                            id=3,
                        ),
                    ],
                )
            self.assertEqual(stderr, "")
            item_res = _tool(replies, 0)
            self.assertEqual(item_res["meta"]["build"], "1.60.1.99999")
            self.assertEqual(item_res["items"][0]["name"], "Synthetic Herb")
            self.assertEqual(item_res["items"][0]["provenance"], "mined")
            self.assertFalse(replies[0]["result"]["isError"])

            npc_res = _tool(replies, 1)
            self.assertEqual(npc_res["npcs"][0]["npcId"], 4001)
            self.assertEqual(npc_res["npcs"][0]["provenance"], "mined")

            quest_res = _tool(replies, 2)
            self.assertEqual(quest_res["quests"][0]["xp"]["xp"], 450)
            self.assertEqual(quest_res["quests"][0]["requiredItems"][0]["provenance"], "player")

            # Missing addon directory returns structured addon_not_installed without leaking paths.
            missing_session = _empty_local(base / "out")
            missing_session.wow_root = wow_missing
            miss_replies, miss_stderr = _exchange(
                missing_session,
                [
                    _rpc("tools/call", {"name": "find_item", "arguments": {"item_id": 9101}}, id=1),
                    _rpc("tools/call", {"name": "find_npc", "arguments": {"query": "ada"}}, id=2),
                    _rpc("tools/call", {"name": "find_quest", "arguments": {"quest_id": 501}}, id=3),
                ],
            )
            for reply in miss_replies:
                self.assertTrue(reply["result"]["isError"])
                body = reply["result"]["structuredContent"]
                self.assertEqual(body["code"], "addon_not_installed")
                dumped = json.dumps(reply)
                self.assertNotIn(str(base), dumped)
                self.assertIsNone(MACHINE_PATH_RE.search(dumped))
            self.assertNotIn(str(base), miss_stderr)

    def test_local_only_lookups_are_refused_in_github_mode(self) -> None:
        with TemporaryDirectory() as tmp:
            session, fake, _revision = _narrow_github(Path(tmp))
            before = len(fake.calls)
            replies, _stderr = _exchange(
                session,
                [
                    _rpc("tools/call", {"name": "find_item", "arguments": {"item_id": 2589}}, id=1),
                    _rpc("tools/call", {"name": "find_npc", "arguments": {"query": "ada"}}, id=2),
                    _rpc("tools/call", {"name": "find_quest", "arguments": {"quest_id": 501}}, id=3),
                ],
            )
        for reply in replies:
            self.assertTrue(reply["result"]["isError"])
            self.assertEqual(reply["result"]["structuredContent"]["code"], "remote_source")
        self.assertEqual(len(fake.calls), before)

    def test_find_price_works_in_local_and_github_modes_without_recomputing_advice(self) -> None:
        from tests.test_gamedata import write_synthetic_itemtree

        with TemporaryDirectory() as tmp:
            base = Path(tmp)
            out = base / "out"
            wow = base / "wow"
            write_synthetic_itemtree(wow)

            # Local mode WITH ItemTree_Data installed: enriches with local vendor/sell metadata.
            session, revision = _narrow(out)
            session.wow_root = wow
            local_reply = _call(session, "find_price", {"item_id": 2589})
            self.assertFalse(local_reply["result"]["isError"])
            local_body = local_reply["result"]["structuredContent"]
            self.assertEqual(local_body["revision"], revision)
            self.assertEqual(local_body["capturedAt"], CAPTURED)
            self.assertEqual(local_body["localGameData"], "available")
            self.assertEqual(local_body["meta"]["build"], "1.60.1.99999")
            row = local_body["items"][0]
            self.assertEqual(row["itemId"], 2589)
            self.assertTrue(row["inSnapshot"])
            self.assertEqual(row["auctionPrice"], 15)
            self.assertEqual(row["priceAgeDays"], 2)
            self.assertEqual(row["priceAgeHours"], 48)
            self.assertEqual(row["vendorPrice"], 10)
            self.assertEqual(row["sellValue"], 3)
            self.assertEqual(row["sellValueState"], "positive")
            self.assertEqual(row["itemTree"]["sellPrice"], 13)
            self.assertEqual(row["itemTree"]["buyPrice"], 52)
            self.assertEqual(row["itemTree"]["foreverVendorBuyPrice"], 52)
            self.assertEqual(row["itemTree"]["provenance"], "mined")
            # Never recomputes or emits Advice verdicts or copper-per-minute scores.
            self.assertNotIn("verdict", row)
            self.assertNotIn("score", row)

            # Local mode WITHOUT ItemTree_Data: still returns snapshot prices cleanly.
            session_no_it = Session(LocalStore(out), False, utcnow=lambda: WHEN, wow_root=base / "missing")
            no_it_body = _tool([_call(session_no_it, "find_price", {"query": "linen"})])
            self.assertEqual(no_it_body["localGameData"], "addon_not_installed")
            self.assertIsNone(no_it_body["meta"])
            self.assertEqual(no_it_body["items"][0]["itemId"], 2589)
            self.assertNotIn("itemTree", no_it_body["items"][0])

            # GitHub mode: snapshot-only with explicit localGameData="remote_source" note.
            gh_session, fake, gh_rev = _narrow_github(base / "gh_out")
            gh_session.wow_root = wow
            gh_reply = _call(gh_session, "find_price", {"item_id": 2589})
            self.assertFalse(gh_reply["result"]["isError"])
            gh_body = gh_reply["result"]["structuredContent"]
            self.assertEqual(gh_body["revision"], gh_rev)
            self.assertEqual(gh_body["capturedAt"], CAPTURED)
            self.assertEqual(gh_body["localGameData"], "remote_source")
            self.assertIsNone(gh_body["meta"])
            self.assertEqual(gh_body["items"][0]["auctionPrice"], 15)
            self.assertEqual(gh_body["items"][0]["priceAgeHours"], 48)
            self.assertNotIn("itemTree", gh_body["items"][0])
            self.assertEqual(_write_calls(fake), [])

            # Character guard rejects foreign character requests.
            foreign = _call(session, "find_price", {"item_id": 2589, "character": "OtherAlt"})
            self.assertTrue(foreign["result"]["isError"])
            self.assertEqual(foreign["result"]["structuredContent"]["code"], "character")

            # No machine paths or account folder names leak in any response.
            for payload in (local_body, no_it_body, gh_body, foreign):
                dumped = json.dumps(payload)
                self.assertNotIn(str(base), dumped)
                self.assertIsNone(MACHINE_PATH_RE.search(dumped))

    def test_path_escape_error_never_leaks_machine_paths(self) -> None:
        with TemporaryDirectory() as tmp:
            base = Path(tmp)
            wow = base / "wow_escape"
            outside = base / "secret_account_12345#1"
            outside.mkdir()
            addons = wow / "_forever_" / "Interface" / "AddOns"
            (addons / "ItemTree" / "Data" / "generated").mkdir(parents=True)
            (addons / "ItemTree" / "Data" / "generated" / "Meta.lua").write_text(
                'Data.Meta = { build = "1.60.1" }\n', encoding="utf-8"
            )
            (addons / "ItemTree_Data").symlink_to(outside, target_is_directory=True)

            session = _empty_local(base / "out")
            session.wow_root = wow
            reply = _call(session, "find_item", {"item_id": 1})
            self.assertTrue(reply["result"]["isError"])
            self.assertEqual(reply["result"]["structuredContent"]["code"], "invalid_path")
            dumped = json.dumps(reply)
            self.assertNotIn(str(base), dumped)
            self.assertNotIn("secret_account_12345#1", dumped)
            self.assertIsNone(MACHINE_PATH_RE.search(dumped))

    def test_coach_docs_and_readme_document_local_lookups_and_provenance(self) -> None:
        repo = Path(__file__).resolve().parents[1]
        coach_md = (repo / "coach" / "COACH.md").read_text(encoding="utf-8")
        _raw, _fields, skill_body = _skill_markdown()
        readme = (repo / "README.md").read_text(encoding="utf-8")
        for doc in (coach_md, skill_body):
            self.assertIsNone(MACHINE_PATH_RE.search(doc))
            for tool in sorted(LOOKUP_TOOLS):
                self.assertIn(tool, doc)
            for tier in ("mined", "player", "recorded", "era", "predicted"):
                self.assertIn(tier, doc)
        for tool in sorted(LOOKUP_TOOLS):
            self.assertIn(f"`{tool}`", readme)
        self.assertIn("--wow-root", readme)

    def test_github_source_requires_and_honours_repo_config(self) -> None:
        args = _parse_args(["--source", "github"])
        with self.assertRaises(ConfigError):
            build_session(args, utcnow=lambda: WHEN, environ={TOKEN_ENV: TOKEN})
        missing_err = StringIO()
        missing_code = run_namespace(
            args, stdin=StringIO(""), stdout=StringIO(), stderr=missing_err, environ={TOKEN_ENV: TOKEN}
        )
        self.assertEqual(missing_code, 1)
        self.assertIn("HUCK_GITHUB_REPO", missing_err.getvalue())

        bad_args = _parse_args(["--source", "github", "--github-repo", "not-valid"])
        err = StringIO()
        code = run_namespace(bad_args, stdin=StringIO(""), stdout=StringIO(), stderr=err, environ={TOKEN_ENV: TOKEN})
        self.assertEqual(code, 1)
        self.assertIn("Invalid GitHub repository", err.getvalue())

        ok_args = _parse_args(["--source", "github", "--github-repo", "example-owner/example-snapshots"])
        fake = FakeGitHub()
        ok_session = build_session(ok_args, transport=fake, utcnow=lambda: WHEN, environ={TOKEN_ENV: TOKEN})
        self.assertIsInstance(ok_session.store, GitHubStore)

        no_token_session = build_session(ok_args, transport=fake, utcnow=lambda: WHEN, environ={}, home=Path("/nonexistent"))
        self.assertNotIsInstance(no_token_session.store, GitHubStore)

        env_session = build_session(
            args,
            transport=fake,
            utcnow=lambda: WHEN,
            environ={TOKEN_ENV: TOKEN, REPO_ENV: "env-owner/env-snapshots"},
        )
        self.assertIsInstance(env_session.store, GitHubStore)
