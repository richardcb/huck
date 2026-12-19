from __future__ import annotations

import json
import re
from dataclasses import dataclass, replace
from datetime import datetime, timezone
from typing import Any, Mapping

from companion.history import CharacterKey
from companion.publish import _SECRET_RE

NOTES_SCHEMA_VERSION = 1
JOURNAL_SCHEMA_VERSION = 1
NOTES_BYTE_LIMIT = 16 * 1024
JOURNAL_BYTE_LIMIT = 64 * 1024
MAX_NOTES = 32
MAX_JOURNAL_ENTRIES = 100
NOTE_TEXT_MAX = 280
SUMMARY_MAX = 400
ADVICE_MAX = 5
ADVICE_TEXT_MAX = 160
FOLLOW_UP_MAX = 200
SESSION_ID_MAX = 64
ID_MAX = 40
NOTE_ID_PATTERN = r"^[a-z0-9][a-z0-9_-]{0,39}$"
TOKEN_PATTERN = r"^[A-Za-z0-9](?:[A-Za-z0-9-]{0,62}[A-Za-z0-9])?$"
CHARACTER_KEY_PATTERN = r"^(id|fallback):[A-Za-z0-9](?:[A-Za-z0-9-]{0,62}[A-Za-z0-9])?$"
TIMESTAMP_PATTERN = r"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$"
REVISION_PATTERN = r"^[0-9a-f]{64}$"
CATEGORIES = ("preference", "goal", "context", "reminder")
STATUSES = ("active", "resolved")
MEMORY_FILES = ("notes.json", "journal.json")

_NOTE_ID_RE = re.compile(NOTE_ID_PATTERN)
_TOKEN_RE = re.compile(TOKEN_PATTERN)
_TIMESTAMP_RE = re.compile(TIMESTAMP_PATTERN)
_REVISION_RE = re.compile(REVISION_PATTERN)
_NOTES_FIELDS = frozenset({"schemaVersion", "characterKey", "updatedAt", "notes"})
_NOTE_FIELDS = frozenset({"id", "category", "text", "recordedAt", "status", "basedOnRevision"})
_JOURNAL_FIELDS = frozenset({"schemaVersion", "characterKey", "updatedAt", "truncated", "entries"})
_ENTRY_FIELDS = frozenset(
    {"id", "recordedAt", "summary", "adviceGiven", "sessionId", "basedOnRevision", "followUp"}
)


class MemoryError(ValueError):
    def __init__(self, code: str) -> None:
        self.code = code
        super().__init__(code)


@dataclass(frozen=True)
class Note:
    id: str
    category: str
    text: str
    recorded_at: datetime
    status: str
    based_on_revision: str | None


@dataclass(frozen=True)
class NotesDoc:
    schema_version: int
    character: CharacterKey
    updated_at: datetime
    notes: tuple[Note, ...]


@dataclass(frozen=True)
class JournalEntry:
    id: str
    recorded_at: datetime
    summary: str
    advice_given: tuple[str, ...]
    session_id: str | None
    based_on_revision: str | None
    follow_up: str | None


@dataclass(frozen=True)
class JournalDoc:
    schema_version: int
    character: CharacterKey
    updated_at: datetime
    truncated: bool
    entries: tuple[JournalEntry, ...]


def memory_relative(key: CharacterKey, filename: str) -> str:
    if key.kind not in ("id", "fallback") or _TOKEN_RE.fullmatch(key.token) is None:
        raise MemoryError("character")
    if filename not in MEMORY_FILES:
        raise MemoryError("character")
    return f"memory/{key.kind}/{key.token}/{filename}"


def empty_notes(character: CharacterKey, updated_at: datetime) -> NotesDoc:
    return NotesDoc(NOTES_SCHEMA_VERSION, character, updated_at, ())


def empty_journal(character: CharacterKey, updated_at: datetime) -> JournalDoc:
    return JournalDoc(JOURNAL_SCHEMA_VERSION, character, updated_at, False, ())


def parse_notes(raw: bytes, *, character: CharacterKey) -> NotesDoc:
    data = _load_object(raw, NOTES_BYTE_LIMIT)
    _exact_fields(data, _NOTES_FIELDS)
    _version(data.get("schemaVersion"), NOTES_SCHEMA_VERSION)
    parsed = _character_key(data.get("characterKey"))
    if parsed != character:
        raise MemoryError("character")
    updated = _timestamp(data.get("updatedAt"))
    notes_raw = data.get("notes")
    if not isinstance(notes_raw, list):
        raise MemoryError("type")
    if len(notes_raw) > MAX_NOTES:
        raise MemoryError("cap")
    notes = tuple(_parse_note(item) for item in notes_raw)
    _unique_ids(tuple(note.id for note in notes))
    return NotesDoc(NOTES_SCHEMA_VERSION, character, updated, notes)


def parse_journal(raw: bytes, *, character: CharacterKey) -> JournalDoc:
    data = _load_object(raw, JOURNAL_BYTE_LIMIT)
    _exact_fields(data, _JOURNAL_FIELDS)
    _version(data.get("schemaVersion"), JOURNAL_SCHEMA_VERSION)
    parsed = _character_key(data.get("characterKey"))
    if parsed != character:
        raise MemoryError("character")
    updated = _timestamp(data.get("updatedAt"))
    truncated = data.get("truncated")
    if type(truncated) is not bool:
        raise MemoryError("type")
    entries_raw = data.get("entries")
    if not isinstance(entries_raw, list):
        raise MemoryError("type")
    if len(entries_raw) > MAX_JOURNAL_ENTRIES:
        raise MemoryError("cap")
    entries = tuple(_parse_entry(item) for item in entries_raw)
    _unique_ids(tuple(entry.id for entry in entries))
    return JournalDoc(JOURNAL_SCHEMA_VERSION, character, updated, truncated, entries)


def parse_note_body(raw: Mapping[str, Any]) -> Note:
    if not isinstance(raw, dict):
        raise MemoryError("type")
    _no_unknown(raw, _NOTE_FIELDS)
    for name in ("id", "category", "text", "recordedAt", "status"):
        if name not in raw:
            raise MemoryError("missing-field")
    return _parse_note(raw)


def parse_entry_body(raw: Mapping[str, Any]) -> JournalEntry:
    if not isinstance(raw, dict):
        raise MemoryError("type")
    _no_unknown(raw, _ENTRY_FIELDS)
    for name in ("id", "recordedAt", "summary", "adviceGiven"):
        if name not in raw:
            raise MemoryError("missing-field")
    return _parse_entry(raw)


def upsert_note(doc: NotesDoc, note: Note, updated_at: datetime) -> NotesDoc:
    notes = list(doc.notes)
    for index, existing in enumerate(notes):
        if existing.id == note.id:
            notes[index] = note
            break
    else:
        if len(notes) >= MAX_NOTES:
            raise MemoryError("cap")
        notes.append(note)
    return replace(doc, notes=tuple(notes), updated_at=updated_at)


def resolve_note(doc: NotesDoc, note_id: str, updated_at: datetime) -> NotesDoc:
    found = False
    notes: list[Note] = []
    for note in doc.notes:
        if note.id == note_id:
            notes.append(replace(note, status="resolved"))
            found = True
        else:
            notes.append(note)
    if not found:
        raise MemoryError("missing")
    return replace(doc, notes=tuple(notes), updated_at=updated_at)


def remove_note(doc: NotesDoc, note_id: str, updated_at: datetime) -> NotesDoc:
    notes = tuple(note for note in doc.notes if note.id != note_id)
    if len(notes) == len(doc.notes):
        return doc
    return replace(doc, notes=notes, updated_at=updated_at)


def append_entry(doc: JournalDoc, entry: JournalEntry, updated_at: datetime) -> JournalDoc:
    if any(existing.id == entry.id for existing in doc.entries):
        raise MemoryError("duplicate-id")
    entries = list(doc.entries)
    entries.append(entry)
    truncated = doc.truncated
    if len(entries) > MAX_JOURNAL_ENTRIES:
        overflow = len(entries) - MAX_JOURNAL_ENTRIES
        del entries[:overflow]
        truncated = True
    return replace(doc, entries=tuple(entries), truncated=truncated, updated_at=updated_at)


def encode_notes(doc: NotesDoc) -> str:
    return _encode(notes_json(doc), NOTES_BYTE_LIMIT)


def encode_journal(doc: JournalDoc) -> str:
    return _encode(journal_json(doc), JOURNAL_BYTE_LIMIT)


def notes_json(doc: NotesDoc) -> dict[str, Any]:
    return {
        "schemaVersion": doc.schema_version,
        "characterKey": doc.character.storage_id(),
        "updatedAt": _format_timestamp(doc.updated_at),
        "notes": [_note_json(note) for note in doc.notes],
    }


def journal_json(doc: JournalDoc) -> dict[str, Any]:
    return {
        "schemaVersion": doc.schema_version,
        "characterKey": doc.character.storage_id(),
        "updatedAt": _format_timestamp(doc.updated_at),
        "truncated": doc.truncated,
        "entries": [_entry_json(entry) for entry in doc.entries],
    }


def missing_notes(character: CharacterKey) -> dict[str, Any]:
    return {
        "schemaVersion": NOTES_SCHEMA_VERSION,
        "characterKey": character.storage_id(),
        "notes": [],
        "missing": True,
    }


def missing_journal(character: CharacterKey) -> dict[str, Any]:
    return {
        "schemaVersion": JOURNAL_SCHEMA_VERSION,
        "characterKey": character.storage_id(),
        "truncated": False,
        "entries": [],
        "missing": True,
    }


def _encode(body: Mapping[str, Any], limit: int) -> str:
    text = json.dumps(body, indent=2, sort_keys=True, ensure_ascii=False) + "\n"
    if len(text.encode("utf-8")) > limit:
        raise MemoryError("byte-limit")
    return text


def _load_object(raw: bytes, limit: int) -> dict[str, Any]:
    if len(raw) > limit:
        raise MemoryError("byte-limit")
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError as err:
        raise MemoryError("utf8") from err
    try:
        data = json.loads(text, object_pairs_hook=_reject_duplicate_keys)
    except MemoryError:
        raise
    except json.JSONDecodeError as err:
        raise MemoryError("json") from err
    if not isinstance(data, dict):
        raise MemoryError("type")
    return data


def _reject_duplicate_keys(pairs: list[tuple[Any, Any]]) -> dict[str, Any]:
    out: dict[str, Any] = {}
    for key, value in pairs:
        if key in out:
            raise MemoryError("duplicate-key")
        out[key] = value
    return out


def _exact_fields(data: Mapping[str, Any], fields: frozenset[str]) -> None:
    if set(data) - fields:
        raise MemoryError("unknown-field")
    if fields - set(data):
        raise MemoryError("missing-field")


def _no_unknown(data: Mapping[str, Any], fields: frozenset[str]) -> None:
    if set(data) - fields:
        raise MemoryError("unknown-field")


def _version(value: Any, expected: int) -> None:
    if type(value) is not int or value != expected:
        raise MemoryError("version")


def _character_key(value: Any) -> CharacterKey:
    if not isinstance(value, str) or value.count(":") != 1:
        raise MemoryError("character")
    kind, token = value.split(":", 1)
    if _TOKEN_RE.fullmatch(token) is None:
        raise MemoryError("character")
    if kind == "id":
        return CharacterKey("id", token)
    if kind == "fallback":
        return CharacterKey("fallback", token)
    raise MemoryError("character")


def _timestamp(value: Any) -> datetime:
    if not isinstance(value, str) or _TIMESTAMP_RE.fullmatch(value) is None:
        raise MemoryError("timestamp")
    try:
        parsed = datetime.strptime(value, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
    except ValueError as err:
        raise MemoryError("timestamp") from err
    return parsed


def _format_timestamp(value: datetime) -> str:
    return value.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _parse_note(raw: Any) -> Note:
    if not isinstance(raw, dict):
        raise MemoryError("type")
    _no_unknown(raw, _NOTE_FIELDS)
    for name in ("id", "category", "text", "recordedAt", "status"):
        if name not in raw:
            raise MemoryError("missing-field")
    category = raw.get("category")
    status = raw.get("status")
    if category not in CATEGORIES or status not in STATUSES:
        raise MemoryError("category" if category not in CATEGORIES else "status")
    return Note(
        id=_note_id(raw.get("id")),
        category=category,
        text=_text(raw.get("text"), NOTE_TEXT_MAX),
        recorded_at=_timestamp(raw.get("recordedAt")),
        status=status,
        based_on_revision=_revision(raw.get("basedOnRevision")) if "basedOnRevision" in raw else None,
    )


def _parse_entry(raw: Any) -> JournalEntry:
    if not isinstance(raw, dict):
        raise MemoryError("type")
    _no_unknown(raw, _ENTRY_FIELDS)
    for name in ("id", "recordedAt", "summary", "adviceGiven"):
        if name not in raw:
            raise MemoryError("missing-field")
    advice = raw.get("adviceGiven")
    if not isinstance(advice, list) or len(advice) > ADVICE_MAX:
        raise MemoryError("cap" if isinstance(advice, list) else "type")
    return JournalEntry(
        id=_note_id(raw.get("id")),
        recorded_at=_timestamp(raw.get("recordedAt")),
        summary=_text(raw.get("summary"), SUMMARY_MAX),
        advice_given=tuple(_text(item, ADVICE_TEXT_MAX) for item in advice),
        session_id=_optional_text(raw, "sessionId", SESSION_ID_MAX),
        based_on_revision=_revision(raw.get("basedOnRevision")) if "basedOnRevision" in raw else None,
        follow_up=_optional_text(raw, "followUp", FOLLOW_UP_MAX),
    )


def _note_id(value: Any) -> str:
    if not isinstance(value, str) or _NOTE_ID_RE.fullmatch(value) is None:
        raise MemoryError("id")
    _reject_secret(value)
    return value


def _text(value: Any, limit: int) -> str:
    if not isinstance(value, str):
        raise MemoryError("type")
    if value == "" or value.strip() == "":
        raise MemoryError("blank")
    if len(value) > limit:
        raise MemoryError("cap")
    _reject_controls(value)
    _reject_secret(value)
    return value


def _optional_text(raw: Mapping[str, Any], name: str, limit: int) -> str | None:
    if name not in raw or raw[name] is None:
        return None
    return _text(raw[name], limit)


def _revision(value: Any) -> str | None:
    if value is None:
        return None
    if not isinstance(value, str) or _REVISION_RE.fullmatch(value) is None:
        raise MemoryError("revision")
    return value


def _unique_ids(ids: tuple[str, ...]) -> None:
    if len(set(ids)) != len(ids):
        raise MemoryError("duplicate-id")


def _reject_controls(value: str) -> None:
    for char in value:
        code = ord(char)
        if code <= 0x1F or code == 0x7F:
            raise MemoryError("control")
        if 0xD800 <= code <= 0xDFFF:
            raise MemoryError("surrogate")


def _reject_secret(value: str) -> None:
    if _SECRET_RE.search(value):
        raise MemoryError("secret")


def _note_json(note: Note) -> dict[str, Any]:
    body: dict[str, Any] = {
        "id": note.id,
        "category": note.category,
        "text": note.text,
        "recordedAt": _format_timestamp(note.recorded_at),
        "status": note.status,
    }
    if note.based_on_revision is not None:
        body["basedOnRevision"] = note.based_on_revision
    return body


def _entry_json(entry: JournalEntry) -> dict[str, Any]:
    body: dict[str, Any] = {
        "id": entry.id,
        "recordedAt": _format_timestamp(entry.recorded_at),
        "summary": entry.summary,
        "adviceGiven": list(entry.advice_given),
    }
    if entry.session_id is not None:
        body["sessionId"] = entry.session_id
    if entry.based_on_revision is not None:
        body["basedOnRevision"] = entry.based_on_revision
    if entry.follow_up is not None:
        body["followUp"] = entry.follow_up
    return body
