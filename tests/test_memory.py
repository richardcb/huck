from __future__ import annotations

import json
import unittest
from datetime import datetime, timezone
from pathlib import Path

from companion.bundle import MANAGED_PATHS
from companion.history import CharacterKey
from companion.memory import (
    ADVICE_MAX,
    ADVICE_TEXT_MAX,
    CATEGORIES,
    CHARACTER_KEY_PATTERN,
    FOLLOW_UP_MAX,
    JOURNAL_BYTE_LIMIT,
    JOURNAL_SCHEMA_VERSION,
    MAX_JOURNAL_ENTRIES,
    MAX_NOTES,
    NOTE_ID_PATTERN,
    NOTE_TEXT_MAX,
    NOTES_BYTE_LIMIT,
    NOTES_SCHEMA_VERSION,
    REVISION_PATTERN,
    SESSION_ID_MAX,
    STATUSES,
    SUMMARY_MAX,
    TIMESTAMP_PATTERN,
    TOKEN_PATTERN,
    MemoryError,
    append_entry,
    empty_journal,
    empty_notes,
    encode_journal,
    encode_notes,
    memory_relative,
    parse_entry_body,
    parse_journal,
    parse_note_body,
    parse_notes,
    remove_note,
    resolve_note,
    upsert_note,
)
from companion.publish import _SECRET_RE

ROOT = Path(__file__).resolve().parents[1]
KEY = CharacterKey("fallback", "Everlook-Richard-pvp")
WHEN = "2026-11-13T12:00:00Z"
STAMP = datetime(2026, 11, 13, 12, 0, tzinfo=timezone.utc)
REVISION = "ab" * 32


def note(**overrides: object) -> dict[str, object]:
    body: dict[str, object] = {
        "id": "n1",
        "category": "preference",
        "text": "Prefer linen bags",
        "recordedAt": WHEN,
        "status": "active",
    }
    body.update(overrides)
    return body


def notes_body(items: list[dict[str, object]] | None = None, **overrides: object) -> dict[str, object]:
    body: dict[str, object] = {
        "schemaVersion": 1,
        "characterKey": KEY.storage_id(),
        "updatedAt": WHEN,
        "notes": [] if items is None else items,
    }
    body.update(overrides)
    return body


def entry(**overrides: object) -> dict[str, object]:
    body: dict[str, object] = {
        "id": "j1",
        "recordedAt": WHEN,
        "summary": "Sold spare linen",
        "adviceGiven": ["List the stack"],
    }
    body.update(overrides)
    return body


def journal_body(items: list[dict[str, object]] | None = None, **overrides: object) -> dict[str, object]:
    body: dict[str, object] = {
        "schemaVersion": 1,
        "characterKey": KEY.storage_id(),
        "updatedAt": WHEN,
        "truncated": False,
        "entries": [] if items is None else items,
    }
    body.update(overrides)
    return body


def raw(body: dict[str, object]) -> bytes:
    return json.dumps(body).encode("utf-8")


class SchemaContractTests(unittest.TestCase):
    def test_notes_schema_matches_memory_constants(self) -> None:
        schema = json.loads((ROOT / "coach" / "notes.schema.json").read_text(encoding="utf-8"))
        note_schema = schema["properties"]["notes"]["items"]
        self.assertEqual(schema["properties"]["schemaVersion"]["const"], NOTES_SCHEMA_VERSION)
        self.assertFalse(schema["additionalProperties"])
        self.assertEqual(schema["properties"]["notes"]["maxItems"], MAX_NOTES)
        self.assertEqual(schema["properties"]["characterKey"]["pattern"], CHARACTER_KEY_PATTERN)
        self.assertEqual(schema["properties"]["updatedAt"]["pattern"], TIMESTAMP_PATTERN)
        self.assertEqual(schema["properties"]["updatedAt"]["format"], "date-time")
        self.assertEqual(note_schema["properties"]["id"]["pattern"], NOTE_ID_PATTERN)
        self.assertEqual(note_schema["properties"]["text"]["maxLength"], NOTE_TEXT_MAX)
        self.assertEqual(note_schema["properties"]["text"]["pattern"], ".*\\S.*")
        self.assertEqual(note_schema["properties"]["category"]["enum"], list(CATEGORIES))
        self.assertEqual(note_schema["properties"]["status"]["enum"], list(STATUSES))
        self.assertEqual(NOTES_BYTE_LIMIT, 16 * 1024)
        self.assertFalse(note_schema["additionalProperties"])

    def test_journal_schema_matches_memory_constants(self) -> None:
        schema = json.loads((ROOT / "coach" / "journal.schema.json").read_text(encoding="utf-8"))
        item = schema["properties"]["entries"]["items"]
        self.assertEqual(schema["properties"]["schemaVersion"]["const"], JOURNAL_SCHEMA_VERSION)
        self.assertFalse(schema["additionalProperties"])
        self.assertEqual(schema["properties"]["entries"]["maxItems"], MAX_JOURNAL_ENTRIES)
        self.assertEqual(schema["properties"]["truncated"]["type"], "boolean")
        self.assertEqual(item["properties"]["summary"]["maxLength"], SUMMARY_MAX)
        self.assertEqual(item["properties"]["adviceGiven"]["maxItems"], ADVICE_MAX)
        self.assertEqual(item["properties"]["adviceGiven"]["items"]["maxLength"], ADVICE_TEXT_MAX)
        self.assertEqual(item["properties"]["followUp"]["anyOf"][1]["maxLength"], FOLLOW_UP_MAX)
        self.assertEqual(item["properties"]["sessionId"]["anyOf"][1]["maxLength"], SESSION_ID_MAX)
        self.assertEqual(item["properties"]["id"]["pattern"], NOTE_ID_PATTERN)
        self.assertEqual(REVISION_PATTERN, "^[0-9a-f]{64}$")
        self.assertEqual(TOKEN_PATTERN, r"^[A-Za-z0-9](?:[A-Za-z0-9-]{0,62}[A-Za-z0-9])?$")
        self.assertEqual(JOURNAL_BYTE_LIMIT, 64 * 1024)

    def test_coach_rules_document_memory_and_eight_managed_paths(self) -> None:
        text = (ROOT / "coach" / "COACH.md").read_text(encoding="utf-8")
        self.assertIn("memory/<kind>/<token>/notes.json", text)
        self.assertIn("journal.json", text)
        self.assertNotIn("plan.json", text)
        self.assertNotIn("coachQuestion", text)
        self.assertNotIn("question.json", text)
        self.assertIn("journal.md", text)
        self.assertEqual(len(MANAGED_PATHS), 8)
        self.assertIn("journal.md", MANAGED_PATHS)
        self.assertNotIn("question.json", MANAGED_PATHS)
        self.assertNotIn("notes.json", MANAGED_PATHS)
        self.assertNotIn("journal.json", MANAGED_PATHS)
        self.assertNotIn("plan.json", MANAGED_PATHS)
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        self.assertIn("Coach MCP server", readme)
        self.assertIn("memory/**", readme)
        schema_doc = (ROOT / "docs" / "snapshot-schema.md").read_text(encoding="utf-8")
        self.assertIn("## Coach memory", schema_doc)
        self.assertIn("### journal.md", schema_doc)
        self.assertIn("milestoneState", schema_doc)
        self.assertIn("eight-file bundle", schema_doc)
        self.assertNotIn("### question.json", schema_doc)
        self.assertIn("get_milestones", readme)
        self.assertIn("huck://character/journal.md", readme)

    def test_mcp_playbook_is_outside_managed_paths(self) -> None:
        path = ROOT / "coach" / "skills" / "huck-coach" / "SKILL.md"
        text = path.read_text(encoding="utf-8")
        self.assertTrue(text.startswith("---\n"))
        self.assertIn("name: huck-coach\n", text)
        description = text.split("\n---\n", 1)[0].split("description:", 1)[1].strip()
        self.assertTrue(description)
        self.assertIsNone(_SECRET_RE.search(text))
        self.assertNotRegex(text, r"(?:[A-Za-z]:\\|/Users/|/home/|%USERPROFILE%|github\.token)")
        self.assertEqual(len(MANAGED_PATHS), 8)
        self.assertNotIn("SKILL.md", MANAGED_PATHS)
        self.assertNotIn("skills/huck-coach/SKILL.md", MANAGED_PATHS)
        body = text.split("\n---\n", 1)[1]
        self.assertIn("get_ledger_by_range", body)
        self.assertNotIn("huck://character/plan", body)
        self.assertIn("--allow-writes", body)
        self.assertIn("confirm: true", body)
        self.assertIn("coach/COACH.md", body)
        self.assertIn("update_memory_note", body)
        self.assertIn("append_journal_entry", body)
        self.assertIn("get_milestones", body)
        self.assertIn("get_character_journal", body)
        self.assertIn("includeCoachMemory", body)


class ParseTests(unittest.TestCase):
    def test_empty_documents_round_trip(self) -> None:
        notes = parse_notes(raw(notes_body()), character=KEY)
        self.assertEqual(notes.notes, ())
        journal = parse_journal(raw(journal_body()), character=KEY)
        self.assertEqual(journal.entries, ())
        self.assertFalse(journal.truncated)
        self.assertEqual(parse_notes(encode_notes(notes).encode("utf-8"), character=KEY), notes)

    def test_maximum_notes_and_journal_fit(self) -> None:
        notes = [
            note(id=f"n{index}", text=f"note {index}", category=CATEGORIES[index % len(CATEGORIES)])
            for index in range(MAX_NOTES)
        ]
        parsed = parse_notes(raw(notes_body(notes)), character=KEY)
        self.assertEqual(len(parsed.notes), MAX_NOTES)
        self.assertLessEqual(len(raw(notes_body(notes))), NOTES_BYTE_LIMIT)
        entries = [entry(id=f"e{index}", summary=f"row {index}", adviceGiven=[]) for index in range(MAX_JOURNAL_ENTRIES)]
        journal = parse_journal(raw(journal_body(entries)), character=KEY)
        self.assertEqual(len(journal.entries), MAX_JOURNAL_ENTRIES)
        self.assertLessEqual(len(raw(journal_body(entries))), JOURNAL_BYTE_LIMIT)
        self.assertEqual(journal.entries[0].id, "e0")
        self.assertEqual(journal.entries[-1].id, f"e{MAX_JOURNAL_ENTRIES - 1}")

    def test_optional_nulls_and_revision_are_kept(self) -> None:
        parsed = parse_notes(
            raw(notes_body([note(basedOnRevision=REVISION)])),
            character=KEY,
        )
        self.assertEqual(parsed.notes[0].based_on_revision, REVISION)
        cleared = parse_notes(raw(notes_body([note(basedOnRevision=None)])), character=KEY)
        self.assertIsNone(cleared.notes[0].based_on_revision)
        kept = parse_journal(
            raw(journal_body([entry(sessionId="sess-1", followUp="Check the price", basedOnRevision=None)])),
            character=KEY,
        )
        self.assertEqual(kept.entries[0].session_id, "sess-1")
        self.assertIsNone(kept.entries[0].based_on_revision)
        self.assertEqual(kept.entries[0].follow_up, "Check the price")

    def test_rejections_use_stable_codes(self) -> None:
        cases: list[tuple[str, bytes]] = [
            ("byte-limit", b"{" + b"x" * NOTES_BYTE_LIMIT),
            ("duplicate-key", raw(notes_body()).replace(b"{", b'{"schemaVersion":1,', 1)),
            ("unknown-field", raw(notes_body(extra=True))),
            ("version", raw(notes_body(schemaVersion=2))),
            ("timestamp", raw(notes_body(updatedAt="2026-13-01T00:00:00Z"))),
            ("blank", raw(notes_body([note(text="   ")]))),
            ("control", raw(notes_body([note(text="keep\nthis")]))),
            ("surrogate", raw(notes_body([note(text="PLACE")])).replace(b"PLACE", b"ok\\ud800no")),
            ("secret", raw(notes_body([note(text="github_pat_ABCDEFGHIJ")]))),
            ("character", raw(notes_body(characterKey="id:Other-9"))),
            ("duplicate-id", raw(notes_body([note(id="n1"), note(id="n1", text="other")]))),
            ("cap", raw(notes_body([note(id=f"n{index}") for index in range(MAX_NOTES + 1)]))),
            ("id", raw(notes_body([note(id="Bad")]))),
        ]
        for code, payload in cases:
            with self.subTest(code=code):
                with self.assertRaises(MemoryError) as caught:
                    parse_notes(payload, character=KEY)
                self.assertEqual(caught.exception.code, code)

    def test_journal_rejections_use_stable_codes(self) -> None:
        oversized = b"{" + b"y" * JOURNAL_BYTE_LIMIT
        with self.assertRaises(MemoryError) as caught:
            parse_journal(oversized, character=KEY)
        self.assertEqual(caught.exception.code, "byte-limit")
        cases = [
            journal_body(truncated="yes"),
            journal_body([entry(summary="   ")]),
            journal_body([entry(adviceGiven=["ok"] * (ADVICE_MAX + 1))]),
            journal_body([entry(id="j1"), entry(id="j1")]),
            journal_body([entry(followUp="x" * (FOLLOW_UP_MAX + 1))]),
            journal_body([entry(sessionId="")]),
        ]
        for body in cases:
            with self.subTest(body=body):
                with self.assertRaises(MemoryError):
                    parse_journal(raw(body), character=KEY)
        self.assertEqual(parse_note_body(note()).text, "Prefer linen bags")
        self.assertEqual(parse_entry_body(entry()).summary, "Sold spare linen")


class ReducerTests(unittest.TestCase):
    def test_upsert_resolve_and_remove_are_deterministic(self) -> None:
        doc = empty_notes(KEY, STAMP)
        first = parse_note_body(note())
        doc = upsert_note(doc, first, STAMP)
        again = upsert_note(doc, parse_note_body(note(text="Prefer wool")), STAMP)
        self.assertEqual(len(again.notes), 1)
        self.assertEqual(again.notes[0].text, "Prefer wool")
        resolved = resolve_note(again, "n1", STAMP)
        self.assertEqual(resolved.notes[0].status, "resolved")
        removed = remove_note(resolved, "n1", STAMP)
        self.assertEqual(removed.notes, ())
        self.assertEqual(remove_note(removed, "n1", STAMP), removed)

    def test_journal_append_evicts_the_oldest_and_sets_truncated(self) -> None:
        doc = empty_journal(KEY, STAMP)
        for index in range(MAX_JOURNAL_ENTRIES):
            doc = append_entry(doc, parse_entry_body(entry(id=f"e{index}", summary=f"row {index}")), STAMP)
        self.assertFalse(doc.truncated)
        self.assertEqual(len(doc.entries), MAX_JOURNAL_ENTRIES)
        doc = append_entry(doc, parse_entry_body(entry(id="overflow", summary="newest")), STAMP)
        self.assertTrue(doc.truncated)
        self.assertEqual(len(doc.entries), MAX_JOURNAL_ENTRIES)
        self.assertEqual(doc.entries[0].id, "e1")
        self.assertEqual(doc.entries[-1].id, "overflow")
        self.assertNotIn("e0", [item.id for item in doc.entries])
        with self.assertRaises(MemoryError) as caught:
            append_entry(doc, parse_entry_body(entry(id="overflow", summary="again")), STAMP)
        self.assertEqual(caught.exception.code, "duplicate-id")
        encoded = encode_journal(doc)
        self.assertLessEqual(len(encoded.encode("utf-8")), JOURNAL_BYTE_LIMIT)
        self.assertTrue(parse_journal(encoded.encode("utf-8"), character=KEY).truncated)


class PathTests(unittest.TestCase):
    def test_memory_paths_use_slash_and_reject_traversal(self) -> None:
        relative = memory_relative(KEY, "notes.json")
        self.assertEqual(relative, "memory/fallback/Everlook-Richard-pvp/notes.json")
        self.assertNotIn(":", relative)
        self.assertNotIn(KEY.storage_id(), relative)
        journal = memory_relative(CharacterKey("id", "Player-9"), "journal.json")
        self.assertEqual(journal, "memory/id/Player-9/journal.json")
        for token in ("..", ".", "a/b", "a\\b", "-ab", "ab-", "a:b", ""):
            with self.subTest(token=token):
                with self.assertRaises(MemoryError) as caught:
                    memory_relative(CharacterKey("fallback", token), "notes.json")
                self.assertEqual(caught.exception.code, "character")
        with self.assertRaises(MemoryError):
            memory_relative(CharacterKey("fallback", "ok"), "plan.json")
