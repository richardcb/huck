from __future__ import annotations

import json
import re
from dataclasses import dataclass
from pathlib import Path
from typing import Mapping, Protocol

from companion.bundle import (
    BUNDLE_DIR,
    MANAGED_PATHS,
    contract_dir,
    load_json_object,
    load_staged,
    pair_is_coherent,
    revision_for,
)
from companion.git import GitConflict, GitError, GitHubGit, GitTree
from companion.history import CharacterKey, character_key_from_snapshot
from companion.memory import MEMORY_FILES, memory_relative
from companion.output import atomic_write, encode_snapshot
from companion.schema import SchemaError, validate_snapshot

_MEMORY_PATH = re.compile(
    r"memory/(?:id|fallback)/[A-Za-z0-9](?:[A-Za-z0-9-]{0,62}[A-Za-z0-9])?/(?:notes|journal)\.json"
)


class StoreError(Exception):
    def __init__(self, code: str, *, status: int | None = None) -> None:
        self.code = code
        self.status = status
        super().__init__(code)


@dataclass(frozen=True)
class CharacterPin:
    revision: str
    commit: str | None
    key: CharacterKey
    files: Mapping[str, str | None]


class CharacterStore(Protocol):
    def pin(self) -> CharacterPin: ...

    def write(self, path: str, content: str, message: str, *, expected_commit: str | None) -> None: ...


class LocalStore:
    def __init__(self, output_dir: Path) -> None:
        self._output_dir = output_dir

    def pin(self) -> CharacterPin:
        staged = load_staged(self._output_dir)
        if staged is not None:
            latest = _object_text(staged.files["latest.json"])
            history = _object_text(staged.files["history.json"])
            if latest is None or history is None or not pair_is_coherent(latest, history):
                raise StoreError("no-character")
            files: dict[str, str | None] = {name: staged.files[name] for name in MANAGED_PATHS}
            revision = staged.revision
        else:
            pair = _working_pair(self._output_dir)
            if pair is None:
                raise StoreError("no-character")
            latest, history = pair
            files = {name: None for name in MANAGED_PATHS}
            files["latest.json"] = (self._output_dir / "latest.json").read_text(encoding="utf-8")
            files["history.json"] = (self._output_dir / "history.json").read_text(encoding="utf-8")
            files["COACH.md"] = _read_text(contract_dir() / "COACH.md")
            revision = _pair_revision(latest, history)
        key = _key_from_latest(latest)
        if key is None:
            raise StoreError("no-character")
        for filename in MEMORY_FILES:
            relative = memory_relative(key, filename)
            files[relative] = _read_text(self._output_dir / relative)
        return CharacterPin(revision, None, key, files)

    def marker(self) -> tuple[tuple[int, int] | None, ...]:
        stamps: list[tuple[int, int] | None] = []
        for path in (self._output_dir / BUNDLE_DIR / "latest.json", self._output_dir / "latest.json"):
            try:
                info = path.stat()
            except OSError:
                stamps.append(None)
                continue
            stamps.append((info.st_mtime_ns, info.st_size))
        return tuple(stamps)

    def write(self, path: str, content: str, message: str, *, expected_commit: str | None) -> None:
        del message, expected_commit
        _allow_write(path)
        destination = self._destination(path)
        destination.parent.mkdir(parents=True, exist_ok=True)
        atomic_write(destination, content)

    def _destination(self, path: str) -> Path:
        root = (self._output_dir / "memory").resolve()
        try:
            destination = (self._output_dir / path).resolve()
            destination.relative_to(root)
        except (OSError, ValueError) as err:
            raise StoreError("refused-path") from err
        if path != destination.relative_to(self._output_dir.resolve()).as_posix():
            raise StoreError("refused-path")
        return destination


class GitHubStore:
    def __init__(self, git: GitHubGit) -> None:
        self._git = git

    def pin(self) -> CharacterPin:
        try:
            head = self._git.get_ref()
            if head is None:
                raise StoreError("no-character")
            tree = self._git.read_tree(self._git.commit_tree(head))
        except StoreError:
            raise
        except GitError as err:
            raise StoreError("unavailable", status=err.status) from err
        if tree.truncated:
            raise StoreError("unavailable")
        try:
            latest_text = _blob(self._git, tree, "latest.json", required=True)
            history_text = _blob(self._git, tree, "history.json", required=True)
        except GitError as err:
            raise StoreError("unavailable", status=err.status) from err
        if latest_text is None or history_text is None:
            raise StoreError("no-character")
        latest = _object_text(latest_text)
        history = _object_text(history_text)
        if latest is None or history is None or not pair_is_coherent(latest, history):
            raise StoreError("no-character")
        key = _key_from_latest(latest)
        if key is None:
            raise StoreError("no-character")
        try:
            brief_text = _blob(self._git, tree, "brief.json", required=False)
        except GitError as err:
            raise StoreError("unavailable", status=err.status) from err
        revision = _pinned_revision(latest, history, brief_text)
        files: dict[str, str | None] = {
            "latest.json": latest_text,
            "history.json": history_text,
            "brief.json": brief_text,
        }
        try:
            for name in MANAGED_PATHS:
                if name in files:
                    continue
                files[name] = _blob(self._git, tree, name, required=False)
            for filename in MEMORY_FILES:
                relative = memory_relative(key, filename)
                files[relative] = _blob(self._git, tree, relative, required=False)
        except GitError as err:
            raise StoreError("unavailable", status=err.status) from err
        return CharacterPin(revision, head, key, files)

    def write(self, path: str, content: str, message: str, *, expected_commit: str | None) -> None:
        _allow_write(path)
        try:
            self._git.commit_file(path, content, message, expected_head=expected_commit)
        except GitConflict as err:
            raise StoreError("conflict", status=err.status) from err
        except GitError as err:
            raise StoreError("unavailable", status=err.status) from err


def _allow_write(path: str) -> None:
    if _MEMORY_PATH.fullmatch(path):
        return
    raise StoreError("refused-path")


def _working_pair(output_dir: Path) -> tuple[dict[str, object], dict[str, object]] | None:
    latest = load_json_object(output_dir / "latest.json")
    history = load_json_object(output_dir / "history.json")
    if latest is None or history is None or not pair_is_coherent(latest, history):
        return None
    if _key_from_latest(latest) is None:
        return None
    return latest, history


def _key_from_latest(latest: Mapping[str, object]) -> CharacterKey | None:
    try:
        snapshot = validate_snapshot(latest)
    except SchemaError:
        return None
    return character_key_from_snapshot(snapshot)


def _pinned_revision(
    latest: Mapping[str, object],
    history: Mapping[str, object],
    brief_text: str | None,
) -> str:
    latest_has = "revision" in latest
    history_has = "revision" in history
    if latest_has or history_has:
        latest_rev = latest.get("revision")
        history_rev = history.get("revision")
        if not (
            isinstance(latest_rev, str)
            and latest_rev
            and isinstance(history_rev, str)
            and history_rev
            and latest_rev == history_rev
        ):
            raise StoreError("unavailable")
        revision = latest_rev
    else:
        if brief_text is not None:
            raise StoreError("unavailable")
        return _pair_revision(latest, history)
    if brief_text is not None:
        brief = _object_text(brief_text)
        if brief is None:
            raise StoreError("unavailable")
        if brief.get("revision") != revision:
            raise StoreError("unavailable")
    return revision


def _pair_revision(latest: Mapping[str, object], history: Mapping[str, object]) -> str:
    shared = latest.get("revision")
    if isinstance(shared, str) and shared and shared == history.get("revision"):
        return shared
    return revision_for(encode_snapshot(latest), encode_snapshot(history))


def _object_text(text: str) -> dict[str, object] | None:
    try:
        data = json.loads(text)
    except json.JSONDecodeError:
        return None
    if not isinstance(data, dict):
        return None
    return data


def _read_text(path: Path) -> str | None:
    if not path.is_file():
        return None
    try:
        return path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        return None


def _blob(git: GitHubGit, tree: GitTree, path: str, *, required: bool) -> str | None:
    if path in tree.refused:
        if required:
            raise GitError("refused file mode")
        return None
    sha = tree.blobs.get(path)
    if sha is None:
        return None
    return git.get_blob(sha).decode("utf-8")
