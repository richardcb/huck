from __future__ import annotations

import base64
import json
from dataclasses import dataclass
from typing import Any, Callable
from urllib.parse import quote

from companion import publish as github_publish
from companion.publish import (
    API_ROOT,
    API_VERSION,
    DEFAULT_BRANCH,
    HTTP_TIMEOUT,
    USER_AGENT,
    HttpResponse,
    HttpTransport,
)

BLOB_BYTE_LIMIT = 1_048_576


class GitError(RuntimeError):
    def __init__(self, message: str, *, status: int | None = None) -> None:
        super().__init__(message)
        self.status = status


class GitConflict(GitError):
    def __init__(self, status: int) -> None:
        super().__init__("GitHub HTTP", status=status)


REGULAR_BLOB_MODES = frozenset({"100644", "100755"})
REFUSED_BLOB_MODES = frozenset({"120000", "160000"})


@dataclass(frozen=True)
class GitTree:
    truncated: bool
    blobs: dict[str, str]
    refused: frozenset[str] = frozenset()


def github_headers(token: str, has_body: bool) -> dict[str, str]:
    headers = {
        "Accept": "application/vnd.github+json",
        "Authorization": f"Bearer {token}",
        "X-GitHub-Api-Version": API_VERSION,
        "User-Agent": USER_AGENT,
    }
    if has_body:
        headers["Content-Type"] = "application/json"
    return headers


class GitHubGit:
    def __init__(
        self,
        token: str,
        *,
        owner: str,
        repo: str,
        branch: str = DEFAULT_BRANCH,
        transport: HttpTransport | None = None,
        timeout: float = HTTP_TIMEOUT,
        log: Callable[[str], None] | None = None,
        error: Callable[[str], None] | None = None,
    ) -> None:
        self._token = token
        self._owner = owner
        self._repo = repo
        self._branch = branch
        self._transport = (
            transport if transport is not None else github_publish.UrlLibTransport()
        )
        self._timeout = timeout
        self._log = log
        self._error = error

    def get_ref(self) -> str | None:
        url = f"{self._repo_url}/git/ref/heads/{quote(self._branch, safe='')}"
        response = self._request("GET", url)
        if response.status == 404:
            return None
        if response.status != 200:
            raise GitError("GitHub GET ref", status=response.status)
        data = _json_object(response.body)
        obj = data.get("object") if data else None
        sha = obj.get("sha") if isinstance(obj, dict) else None
        if not isinstance(sha, str) or not sha:
            raise GitError("GitHub GET ref: missing sha")
        return sha

    def commit_tree(self, commit_sha: str) -> str:
        url = f"{self._repo_url}/git/commits/{quote(commit_sha, safe='')}"
        response = self._request("GET", url)
        if response.status != 200:
            raise GitError("GitHub GET commit", status=response.status)
        data = _json_object(response.body)
        tree = data.get("tree") if data else None
        sha = tree.get("sha") if isinstance(tree, dict) else None
        if not isinstance(sha, str) or not sha:
            raise GitError("GitHub GET commit: missing tree")
        return sha

    def read_tree(self, tree_sha: str) -> GitTree:
        url = f"{self._repo_url}/git/trees/{quote(tree_sha, safe='')}?recursive=1"
        response = self._request("GET", url)
        if response.status != 200:
            raise GitError("GitHub GET tree", status=response.status)
        data = _json_object(response.body)
        if data is None:
            raise GitError("GitHub GET tree: invalid JSON")
        entries = data.get("tree")
        if not isinstance(entries, list):
            raise GitError("GitHub GET tree: missing entries")
        blobs: dict[str, str] = {}
        refused: set[str] = set()
        for item in entries:
            if not isinstance(item, dict):
                continue
            path = item.get("path")
            sha = item.get("sha")
            mode = item.get("mode")
            if not isinstance(path, str):
                continue
            if mode in REFUSED_BLOB_MODES:
                refused.add(path)
                continue
            if item.get("type") != "blob" or mode not in REGULAR_BLOB_MODES:
                continue
            if isinstance(sha, str):
                blobs[path] = sha
        truncated = data.get("truncated") is True
        return GitTree(truncated, blobs, frozenset(refused))

    def get_blob(self, sha: str, limit: int = BLOB_BYTE_LIMIT) -> bytes:
        url = f"{self._repo_url}/git/blobs/{quote(sha, safe='')}"
        response = self._request("GET", url)
        if response.status != 200:
            raise GitError("GitHub GET blob", status=response.status)
        data = _json_object(response.body)
        if data is None:
            raise GitError("GitHub GET blob: invalid JSON")
        raw = data.get("content")
        if not isinstance(raw, str):
            raise GitError("GitHub GET blob: missing content")
        try:
            payload = base64.b64decode("".join(raw.split()), validate=False)
        except (ValueError, TypeError) as err:
            raise GitError("GitHub GET blob: invalid content") from err
        if len(payload) > limit:
            raise GitError("GitHub GET blob: too large")
        return payload

    def commit_file(
        self,
        path: str,
        content: str,
        message: str,
        *,
        expected_head: str | None = None,
    ) -> str:
        head = self.get_ref()
        if expected_head is not None and head != expected_head:
            raise GitConflict(409)
        base_tree = None if head is None else self.commit_tree(head)
        if base_tree is not None:
            assert head is not None
            tree = self.read_tree(base_tree)
            if tree.truncated:
                raise GitError("incomplete tree")
            if path in tree.refused:
                raise GitError("refused file mode")
            current = tree.blobs.get(path)
            if current is not None and self.get_blob(current) == content.encode("utf-8"):
                return head
        blob_sha = self._post_blob(content)
        tree_sha = self._post_tree(path, blob_sha, base_tree)
        parents: list[str] = [] if head is None else [head]
        commit_sha = self._post_commit(tree_sha, parents, message)
        self._patch_ref(commit_sha, head)
        return commit_sha

    def _post_blob(self, payload: str) -> str:
        body = json.dumps({"content": payload, "encoding": "utf-8"}).encode("utf-8")
        response = self._request("POST", f"{self._repo_url}/git/blobs", body)
        if response.status not in (200, 201):
            raise GitError("GitHub POST blob", status=response.status)
        data = _json_object(response.body)
        sha = data.get("sha") if data else None
        if not isinstance(sha, str) or not sha:
            raise GitError("GitHub POST blob: missing sha")
        return sha

    def _post_tree(self, path: str, blob_sha: str, base_tree: str | None) -> str:
        payload: dict[str, Any] = {
            "tree": [{"path": path, "mode": "100644", "type": "blob", "sha": blob_sha}]
        }
        if base_tree is not None:
            payload["base_tree"] = base_tree
        response = self._request("POST", f"{self._repo_url}/git/trees", json.dumps(payload).encode("utf-8"))
        if response.status not in (200, 201):
            raise GitError("GitHub POST tree", status=response.status)
        data = _json_object(response.body)
        sha = data.get("sha") if data else None
        if not isinstance(sha, str) or not sha:
            raise GitError("GitHub POST tree: missing sha")
        return sha

    def _post_commit(self, tree: str, parents: list[str], message: str) -> str:
        payload = {"message": message, "tree": tree, "parents": parents}
        response = self._request("POST", f"{self._repo_url}/git/commits", json.dumps(payload).encode("utf-8"))
        if response.status not in (200, 201):
            raise GitError("GitHub POST commit", status=response.status)
        data = _json_object(response.body)
        sha = data.get("sha") if data else None
        if not isinstance(sha, str) or not sha:
            raise GitError("GitHub POST commit: missing sha")
        return sha

    def _patch_ref(self, commit_sha: str, previous: str | None) -> None:
        payload: dict[str, Any]
        if previous is None:
            payload = {"ref": f"refs/heads/{self._branch}", "sha": commit_sha}
            response = self._request("POST", f"{self._repo_url}/git/refs", json.dumps(payload).encode("utf-8"))
            if response.status in (200, 201):
                return
            if response.status in (409, 422):
                raise GitConflict(response.status)
            raise GitError("GitHub POST ref", status=response.status)
        payload = {"sha": commit_sha, "force": False}
        url = f"{self._repo_url}/git/refs/heads/{quote(self._branch, safe='')}"
        response = self._request("PATCH", url, json.dumps(payload).encode("utf-8"))
        if response.status in (200, 201):
            return
        if response.status in (409, 422):
            raise GitConflict(response.status)
        raise GitError("GitHub PATCH ref", status=response.status)

    def _request(self, method: str, url: str, body: bytes | None = None) -> HttpResponse:
        try:
            return self._transport.request(
                method,
                url,
                github_headers(self._token, body is not None),
                body,
                self._timeout,
            )
        except GitError:
            raise
        except Exception as err:
            raise GitError("GitHub request failed") from err

    @property
    def _repo_url(self) -> str:
        return f"{API_ROOT}/repos/{self._owner}/{self._repo}"


def _json_object(body: bytes) -> dict[str, Any] | None:
    try:
        data = json.loads(body.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        return None
    return data if isinstance(data, dict) else None

