from __future__ import annotations

import base64
import hashlib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Callable, Mapping, Protocol
from urllib.parse import quote

from companion.bundle import MANAGED_PATHS
from companion.paths import OUTPUT_DIR_NAME, ConfigError

TOKEN_ENV = "FOREVER_SNAPSHOTS_TOKEN"
TOKEN_FILENAME = "github.token"
REPO_ENV = "HUCK_GITHUB_REPO"
BRANCH_ENV = "HUCK_GITHUB_BRANCH"
DEFAULT_OWNER: str | None = None
DEFAULT_REPO: str | None = None
DEFAULT_BRANCH = "main"
DEFAULT_PUBLISH_DEBOUNCE = 5.0
INITIAL_RETRY_SECONDS = 5.0
MAX_RETRY_SECONDS = 5 * 60.0
API_ROOT = "https://api.github.com"
API_VERSION = "2022-11-28"
USER_AGENT = "huck-companion"
HTTP_TIMEOUT = 20.0
HTTP_BODY_LIMIT = 4 * 1024 * 1024
_SECRET_RE = re.compile(r"(?:github_pat_|ghp_|gho_|ghu_|ghs_|ghr_)[A-Za-z0-9_]+")
_REPO_SEGMENT_RE = re.compile(r"^[A-Za-z0-9._-]+$")
_BRANCH_RE = re.compile(r"^[A-Za-z0-9._/-]+$")
_FILE_MODE = "100644"


def parse_github_repo(value: str) -> tuple[str, str]:
    cleaned = value.strip()
    parts = cleaned.split("/")
    if len(parts) != 2:
        raise ConfigError(f"Invalid GitHub repository {value!r}; expected 'owner/repo'.")
    owner, repo = parts
    if (
        not owner
        or not repo
        or owner in {".", ".."}
        or repo in {".", ".."}
        or not _REPO_SEGMENT_RE.fullmatch(owner)
        or not _REPO_SEGMENT_RE.fullmatch(repo)
    ):
        raise ConfigError(f"Invalid GitHub repository {value!r}; expected 'owner/repo'.")
    return owner, repo


def parse_github_branch(value: str) -> str:
    cleaned = value.strip()
    if (
        not cleaned
        or cleaned.startswith("/")
        or cleaned.endswith("/")
        or ".." in cleaned
        or "//" in cleaned
        or not _BRANCH_RE.fullmatch(cleaned)
    ):
        raise ConfigError(f"Invalid GitHub branch {value!r}.")
    return cleaned


def resolve_github_target(
    *,
    github_repo: str | None = None,
    github_branch: str | None = None,
    environ: Mapping[str, str] | None = None,
) -> tuple[str, str, str] | None:
    env = os.environ if environ is None else environ
    raw_repo = github_repo if github_repo is not None else env.get(REPO_ENV)
    if raw_repo is None or not raw_repo.strip():
        return None
    owner, repo = parse_github_repo(raw_repo)
    raw_branch = github_branch if github_branch is not None else env.get(BRANCH_ENV)
    branch = parse_github_branch(raw_branch) if (raw_branch is not None and raw_branch.strip()) else DEFAULT_BRANCH
    return owner, repo, branch


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req: object, fp: object, code: int, msg: str, headers: object, newurl: str) -> None:
        return None


_OPENER = urllib.request.build_opener(_NoRedirect)


class Publisher(Protocol):
    def publish(self, bundle: Mapping[str, str]) -> None: ...

    def tick(self) -> None: ...

    def close(self) -> None: ...


class NullPublisher:
    def publish(self, bundle: Mapping[str, str]) -> None:
        return

    def tick(self) -> None:
        return

    def close(self) -> None:
        return


@dataclass(frozen=True)
class HttpResponse:
    status: int
    body: bytes


class HttpTransport(Protocol):
    def request(
        self,
        method: str,
        url: str,
        headers: Mapping[str, str],
        body: bytes | None,
        timeout: float,
    ) -> HttpResponse: ...


class UrlLibTransport:
    def request(
        self,
        method: str,
        url: str,
        headers: Mapping[str, str],
        body: bytes | None,
        timeout: float,
    ) -> HttpResponse:
        req = urllib.request.Request(url, data=body, headers=dict(headers), method=method)
        try:
            with _OPENER.open(req, timeout=timeout) as resp:
                return HttpResponse(int(resp.status), _read_bounded(resp, HTTP_BODY_LIMIT))
        except urllib.error.HTTPError as err:
            try:
                payload = _read_bounded(err, HTTP_BODY_LIMIT)
            except Exception:
                payload = b""
            return HttpResponse(int(err.code), payload)


class BundlePublisher:
    def __init__(
        self,
        token: str,
        *,
        owner: str,
        repo: str,
        branch: str = DEFAULT_BRANCH,
        debounce_seconds: float = DEFAULT_PUBLISH_DEBOUNCE,
        transport: HttpTransport | None = None,
        timeout: float = HTTP_TIMEOUT,
        log: Callable[[str], None] | None = None,
        error: Callable[[str], None] | None = None,
        now: Callable[[], float] | None = None,
    ) -> None:
        self._token = token
        self._owner = owner
        self._repo = repo
        self._branch = branch
        self._debounce = max(0.0, debounce_seconds)
        self._transport = transport if transport is not None else UrlLibTransport()
        self._timeout = timeout
        self._log = log if log is not None else _print_log
        self._error = error if error is not None else _print_error
        self._now = now if now is not None else time.monotonic
        self._pending: dict[str, str] | None = None
        self._ready_at = 0.0
        self._retry_at: float | None = None
        self._failures = 0
        self._last_key: str | None = None

    def publish(self, bundle: Mapping[str, str]) -> None:
        try:
            files = {name: bundle[name] for name in MANAGED_PATHS}
            self._pending = files
            ready_at = self._now() + self._debounce
            if self._retry_at is not None:
                ready_at = max(ready_at, self._retry_at)
            self._ready_at = ready_at
            if self._now() >= self._ready_at:
                self._flush()
        except Exception as err:
            self._report_error(err)

    def tick(self) -> None:
        try:
            if self._pending is None:
                return
            if self._now() < self._ready_at:
                return
            self._flush()
        except Exception as err:
            self._report_error(err)

    def close(self) -> None:
        try:
            if self._pending is None:
                return
            if self._retry_at is not None and self._now() < self._retry_at:
                return
            self._flush()
        except Exception as err:
            self._report_error(err)

    def _flush(self) -> None:
        files = self._pending
        if files is None:
            return
        key = _bundle_key(files)
        if key == self._last_key:
            self._clear_pending()
            return
        try:
            committed = self._push_bundle(files)
        except Exception as err:
            self._last_key = None
            self._failures += 1
            delay = min(INITIAL_RETRY_SECONDS * (2 ** (self._failures - 1)), MAX_RETRY_SECONDS)
            self._retry_at = self._now() + delay
            self._ready_at = self._retry_at
            self._report_error(err)
            return
        self._last_key = key
        self._clear_pending()
        if committed:
            revision = _revision_from_files(files)
            self._log(f"published bundle revision={revision}")

    def _clear_pending(self) -> None:
        self._pending = None
        self._retry_at = None
        self._failures = 0

    def _push_bundle(self, files: Mapping[str, str]) -> bool:
        head = self._get_ref()
        if head is not None:
            remote = self._files_at(head)
            if remote is not None and _managed_match(remote, files):
                return False
        blobs: dict[str, str] = {}
        for name, payload in files.items():
            blobs[name] = self._post_blob(payload)
        base_tree = None if head is None else self._commit_tree(head)
        tree_sha = self._post_tree(blobs, base_tree)
        parents = [] if head is None else [head]
        commit_sha = self._post_commit(tree_sha, parents, _commit_message(files))
        self._update_ref(commit_sha, head)
        return True

    def _get_ref(self) -> str | None:
        url = f"{self._repo_url}/git/ref/heads/{quote(self._branch, safe='')}"
        response = self._request("GET", url, None)
        if response.status == 404:
            return None
        if response.status != 200:
            raise RuntimeError(_github_error(response))
        data = _json_object(response.body)
        obj = data.get("object") if data else None
        sha = obj.get("sha") if isinstance(obj, dict) else None
        if not isinstance(sha, str) or not sha:
            raise RuntimeError("GitHub GET ref: missing sha")
        return sha

    def _commit_tree(self, commit_sha: str) -> str:
        url = f"{self._repo_url}/git/commits/{quote(commit_sha, safe='')}"
        response = self._request("GET", url, None)
        if response.status != 200:
            raise RuntimeError(_github_error(response))
        data = _json_object(response.body)
        tree = data.get("tree") if data else None
        sha = tree.get("sha") if isinstance(tree, dict) else None
        if not isinstance(sha, str) or not sha:
            raise RuntimeError("GitHub GET commit: missing tree")
        return sha

    def _files_at(self, commit_sha: str) -> dict[str, str] | None:
        tree_sha = self._commit_tree(commit_sha)
        url = f"{self._repo_url}/git/trees/{quote(tree_sha, safe='')}?recursive=1"
        response = self._request("GET", url, None)
        if response.status != 200:
            raise RuntimeError(_github_error(response))
        data = _json_object(response.body)
        if data is None:
            raise RuntimeError("GitHub GET tree: invalid JSON")
        entries = data.get("tree")
        if not isinstance(entries, list):
            raise RuntimeError("GitHub GET tree: missing entries")
        by_path = {
            item["path"]: item["sha"]
            for item in entries
            if isinstance(item, dict)
            and isinstance(item.get("path"), str)
            and isinstance(item.get("sha"), str)
            and item.get("type") == "blob"
        }
        files: dict[str, str] = {}
        for name in MANAGED_PATHS:
            sha = by_path.get(name)
            if sha is None:
                return {}
            files[name] = self._get_blob(sha)
        return files

    def _get_blob(self, sha: str) -> str:
        url = f"{self._repo_url}/git/blobs/{quote(sha, safe='')}"
        response = self._request("GET", url, None)
        if response.status != 200:
            raise RuntimeError(_github_error(response))
        data = _json_object(response.body)
        if data is None:
            raise RuntimeError("GitHub GET blob: invalid JSON")
        raw = data.get("content")
        if not isinstance(raw, str):
            raise RuntimeError("GitHub GET blob: missing content")
        try:
            return base64.b64decode("".join(raw.split())).decode("utf-8")
        except (ValueError, UnicodeDecodeError) as err:
            raise RuntimeError(f"GitHub GET blob: invalid content ({err})") from err

    def _post_blob(self, payload: str) -> str:
        body = json.dumps({"content": payload, "encoding": "utf-8"}).encode("utf-8")
        response = self._request("POST", f"{self._repo_url}/git/blobs", body)
        if response.status not in (200, 201):
            raise RuntimeError(_github_error(response))
        data = _json_object(response.body)
        sha = data.get("sha") if data else None
        if not isinstance(sha, str) or not sha:
            raise RuntimeError("GitHub POST blob: missing sha")
        return sha

    def _post_tree(self, blobs: Mapping[str, str], base_tree: str | None) -> str:
        tree = [{"path": name, "mode": _FILE_MODE, "type": "blob", "sha": sha} for name, sha in blobs.items()]
        payload: dict[str, Any] = {"tree": tree}
        if base_tree is not None:
            payload["base_tree"] = base_tree
        response = self._request("POST", f"{self._repo_url}/git/trees", json.dumps(payload).encode("utf-8"))
        if response.status not in (200, 201):
            raise RuntimeError(_github_error(response))
        data = _json_object(response.body)
        sha = data.get("sha") if data else None
        if not isinstance(sha, str) or not sha:
            raise RuntimeError("GitHub POST tree: missing sha")
        return sha

    def _post_commit(self, tree: str, parents: list[str], message: str) -> str:
        payload = {"message": message, "tree": tree, "parents": parents}
        response = self._request("POST", f"{self._repo_url}/git/commits", json.dumps(payload).encode("utf-8"))
        if response.status not in (200, 201):
            raise RuntimeError(_github_error(response))
        data = _json_object(response.body)
        sha = data.get("sha") if data else None
        if not isinstance(sha, str) or not sha:
            raise RuntimeError("GitHub POST commit: missing sha")
        return sha

    def _update_ref(self, commit_sha: str, previous: str | None) -> None:
        payload: dict[str, Any]
        if previous is None:
            payload = {"ref": f"refs/heads/{self._branch}", "sha": commit_sha}
            response = self._request("POST", f"{self._repo_url}/git/refs", json.dumps(payload).encode("utf-8"))
            if response.status in (200, 201):
                return
            raise RuntimeError(_github_error(response))
        payload = {"sha": commit_sha, "force": False}
        url = f"{self._repo_url}/git/refs/heads/{quote(self._branch, safe='')}"
        response = self._request("PATCH", url, json.dumps(payload).encode("utf-8"))
        if response.status in (200, 201):
            return
        if response.status in (409, 422):
            head = self._get_ref()
            if head is not None:
                remote = self._files_at(head)
                if remote is not None and self._pending is not None and _managed_match(remote, self._pending):
                    return
            raise RuntimeError(_github_error(response))
        raise RuntimeError(_github_error(response))

    def _request(self, method: str, url: str, body: bytes | None) -> HttpResponse:
        headers = {
            "Accept": "application/vnd.github+json",
            "Authorization": f"Bearer {self._token}",
            "X-GitHub-Api-Version": API_VERSION,
            "User-Agent": USER_AGENT,
        }
        if body is not None:
            headers["Content-Type"] = "application/json"
        return self._transport.request(method, url, headers, body, self._timeout)

    @property
    def _repo_url(self) -> str:
        return f"{API_ROOT}/repos/{self._owner}/{self._repo}"

    def _report_error(self, err: BaseException) -> None:
        self._error(f"publish failed: {redact(str(err), self._token)}")


def build_publisher(
    *,
    enabled: bool,
    github_repo: str | None = None,
    github_branch: str | None = None,
    debounce_seconds: float = DEFAULT_PUBLISH_DEBOUNCE,
    transport: HttpTransport | None = None,
    environ: Mapping[str, str] | None = None,
    home: Path | None = None,
    log: Callable[[str], None] | None = None,
    error: Callable[[str], None] | None = None,
    now: Callable[[], float] | None = None,
) -> tuple[Publisher, str]:
    if not enabled:
        return NullPublisher(), "publish off (--no-publish)"
    target = resolve_github_target(
        github_repo=github_repo,
        github_branch=github_branch,
        environ=environ,
    )
    if target is None:
        return NullPublisher(), "publish off (no repo configured)"
    owner, repo, branch = target
    token = load_token(environ=environ, home=home)
    if not token:
        return NullPublisher(), "publish off (no token)"
    publisher = BundlePublisher(
        token,
        owner=owner,
        repo=repo,
        branch=branch,
        debounce_seconds=debounce_seconds,
        transport=transport,
        log=log,
        error=error,
        now=now,
    )
    return publisher, f"publish {owner}/{repo}"


def load_token(
    environ: Mapping[str, str] | None = None,
    home: Path | None = None,
) -> str | None:
    env = os.environ if environ is None else environ
    raw = env.get(TOKEN_ENV)
    if isinstance(raw, str) and raw.strip():
        return raw.strip()
    return read_token_file(token_file_path(home))


def token_file_path(home: Path | None = None) -> Path:
    root = home if home is not None else Path.home()
    return root / OUTPUT_DIR_NAME / TOKEN_FILENAME


def read_token_file(path: Path) -> str | None:
    try:
        data = path.read_bytes()
    except FileNotFoundError:
        return None
    except OSError as err:
        print(f"could not read {TOKEN_FILENAME}: {err}", file=sys.stderr, flush=True)
        return None
    text = _decode_token_bytes(data)
    if text is None:
        print(f"could not read {TOKEN_FILENAME}: not UTF-8 or UTF-16 text", file=sys.stderr, flush=True)
        return None
    token = text.strip()
    return token or None


def _read_bounded(stream: Any, limit: int) -> bytes:
    try:
        first = stream.read(65536)
    except TypeError:
        data = stream.read()
        if not isinstance(data, (bytes, bytearray)):
            data = b""
        if len(data) > limit:
            raise OSError("HTTP body exceeds limit") from None
        return bytes(data)
    if not isinstance(first, (bytes, bytearray)):
        first = b""
    chunks = [bytes(first)]
    total = len(first)
    if total > limit:
        raise OSError("HTTP body exceeds limit")
    while first:
        try:
            block = stream.read(65536)
        except TypeError:
            break
        if not block:
            break
        if not isinstance(block, (bytes, bytearray)):
            break
        total += len(block)
        if total > limit:
            raise OSError("HTTP body exceeds limit")
        chunks.append(bytes(block))
        first = block
    return b"".join(chunks)


def redact(text: str, token: str | None) -> str:
    if token:
        text = text.replace(token, "***")
    return _SECRET_RE.sub("***", text)


def _decode_token_bytes(data: bytes) -> str | None:
    for encoding in ("utf-8-sig", "utf-16"):
        try:
            return data.decode(encoding)
        except UnicodeDecodeError:
            continue
    return None


def _bundle_key(files: Mapping[str, str]) -> str:
    digest = hashlib.sha256()
    for name in MANAGED_PATHS:
        payload = files[name].encode("utf-8")
        digest.update(name.encode("utf-8"))
        digest.update(len(payload).to_bytes(8, "big"))
        digest.update(payload)
    return digest.hexdigest()


def _managed_match(remote: Mapping[str, str], files: Mapping[str, str]) -> bool:
    return all(remote.get(name) == files[name] for name in MANAGED_PATHS)


def _revision_from_files(files: Mapping[str, str]) -> str:
    try:
        data = json.loads(files["brief.json"])
    except json.JSONDecodeError:
        return "unknown"
    revision = data.get("revision") if isinstance(data, dict) else None
    return revision if isinstance(revision, str) and revision else "unknown"


def _commit_message(files: Mapping[str, str]) -> str:
    return f"coach bundle {_revision_from_files(files)}"


def _json_object(body: bytes) -> dict[str, Any] | None:
    try:
        data = json.loads(body.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        return None
    return data if isinstance(data, dict) else None


def _github_error(response: HttpResponse) -> str:
    message = _github_message(response.body)
    if message:
        return f"GitHub HTTP {response.status}: {message}"
    return f"GitHub HTTP {response.status}"


def _github_message(body: bytes) -> str:
    data = _json_object(body)
    if data is None:
        return ""
    message = data.get("message")
    if isinstance(message, str) and message:
        return message
    return ""


def _print_log(message: str) -> None:
    print(message, flush=True)


def _print_error(message: str) -> None:
    print(message, file=sys.stderr, flush=True)
