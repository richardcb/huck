from __future__ import annotations

import base64
import email.message
import json
import threading
import time
import unittest
import urllib.error
import urllib.request
from io import BytesIO, StringIO
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Any, Mapping
from unittest.mock import patch
from urllib.parse import urlparse

from companion import __main__ as companion_main
from companion.bundle import MANAGED_PATHS, load_staged
from companion.git import GitHubGit
from companion.ingest import ingest_text, reconcile_output
from companion.paths import ConfigError
from companion.publish import (
    BRANCH_ENV,
    HTTP_BODY_LIMIT,
    INITIAL_RETRY_SECONDS,
    REPO_ENV,
    TOKEN_ENV,
    BundlePublisher,
    HttpResponse,
    NullPublisher,
    UrlLibTransport,
    build_publisher,
    load_token,
    parse_github_branch,
    parse_github_repo,
    redact,
    token_file_path,
)
from companion.service import Stopper

FIXTURES = Path(__file__).parent / "fixtures"
ACCOUNT = "12345678#1"
TOKEN = "github_pat_TESTTOKEN_DO_NOT_LEAK"


def matching_lua() -> str:
    extra = """["telemetry"] = {
["schemaVersion"] = 1,
["records"] = {
{
["character"] = { ["kind"] = "fallback", ["token"] = "Everlook|Richard|pvp" },
["generation"] = 1,
["sequence"] = 1,
["sessionId"] = "sess-1",
["role"] = "summary",
["close"] = "logout",
["observedAt"] = "2026-11-13T12:00:00Z",
["sessionSeconds"] = 3600,
["netCashCopper"] = 100,
["xpGained"] = 50,
["xpSequenceComplete"] = true,
["valid"] = true,
["coverageSufficient"] = true,
["cashBaselineValid"] = true,
["xpMeaningful"] = true,
},
},
},
["lastError"] = nil,"""
    return (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8").replace(
        '["lastError"] = nil,', extra, 1
    )


def wow_root_with_save(root: Path, lua: str | None = None) -> tuple[Path, Path]:
    src = (
        root
        / "_forever_"
        / "WTF"
        / "Account"
        / ACCOUNT
        / "SavedVariables"
        / "Huck.lua"
    )
    src.parent.mkdir(parents=True)
    (root / "_forever_" / "Interface" / "AddOns").mkdir(parents=True)
    src.write_text(lua if lua is not None else matching_lua(), encoding="utf-8")
    return root, src


def sample_bundle(revision: str = "rev-a") -> dict[str, str]:
    files = {name: f"{name} {revision}\n" for name in MANAGED_PATHS}
    files["brief.json"] = json.dumps({"revision": revision, "schemaVersion": 1}) + "\n"
    files["latest.json"] = json.dumps({"revision": revision, "trigger": "logout"}) + "\n"
    files["history.json"] = json.dumps({"revision": revision, "points": []}) + "\n"
    return files


class Clock:
    def __init__(self) -> None:
        self.value = 100.0

    def __call__(self) -> float:
        return self.value

    def advance(self, seconds: float) -> None:
        self.value += seconds


class FakeGitHub:
    def __init__(self) -> None:
        self.calls: list[dict[str, Any]] = []
        self.blobs: dict[str, str] = {}
        self.trees: dict[str, dict[str, str]] = {}
        self.commits: dict[str, dict[str, Any]] = {}
        self.refs: dict[str, str] = {}
        self._n = 0
        self.failures_remaining = 0
        self.fail_patch = False
        self.lost_ack = False
        self.conflict_unrelated = False
        self.tree_truncated = False
        self.ref_status: int | None = None
        self.forbidden_blobs: set[str] = set()
        self.commit_statuses: dict[str, int] = {}
        self.blob_statuses: dict[str, int] = {}
        self.after_get_ref: Any = None
        self.modes: dict[str, str] = {}

    def seed(self, files: Mapping[str, str], extra: Mapping[str, str] | None = None) -> str:
        combined = dict(files)
        if extra:
            combined.update(extra)
        tree: dict[str, str] = {}
        for path, payload in combined.items():
            sha = self._store_blob(payload)
            tree[path] = sha
        tree_sha = self._store_tree(tree)
        commit_sha = self._store_commit(tree_sha, [])
        self.refs["main"] = commit_sha
        return commit_sha

    def commit_files(self, files: Mapping[str, str] | None = None, extra: Mapping[str, str] | None = None) -> str:
        head = self.refs.get("main")
        tree: dict[str, str] = {}
        if head is not None:
            tree.update(self.trees[self.commits[head]["tree"]])
        combined = dict(files or {})
        if extra:
            combined.update(extra)
        for path, payload in combined.items():
            tree[path] = self._store_blob(payload)
        tree_sha = self._store_tree(tree)
        commit_sha = self._store_commit(tree_sha, [head] if head else [])
        self.refs["main"] = commit_sha
        return commit_sha

    def files_at_head(self) -> dict[str, str]:
        head = self.refs.get("main")
        if head is None:
            return {}
        tree = self.trees[self.commits[head]["tree"]]
        return {path: self.blobs[sha] for path, sha in tree.items()}

    def commits_on_main(self) -> list[str]:
        seen: list[str] = []
        sha = self.refs.get("main")
        while sha and sha not in seen:
            seen.append(sha)
            parents = self.commits[sha]["parents"]
            sha = parents[0] if parents else None
        return list(reversed(seen))

    def request(
        self,
        method: str,
        url: str,
        headers: Mapping[str, str],
        body: bytes | None,
        timeout: float,
    ) -> HttpResponse:
        self.calls.append(
            {
                "method": method,
                "url": url,
                "headers": dict(headers),
                "body": body,
                "timeout": timeout,
            }
        )
        if self.failures_remaining > 0:
            self.failures_remaining -= 1
            raise TimeoutError("network down")
        parsed = urlparse(url)
        path = parsed.path
        payload = json.loads(body.decode("utf-8")) if body else None
        if method == "GET" and "/git/ref/heads/" in path:
            if self.ref_status is not None:
                status = self.ref_status
                self.ref_status = None
                return HttpResponse(status, json.dumps({"message": "ref failed"}).encode("utf-8"))
            branch = path.rsplit("/", 1)[-1]
            sha = self.refs.get(branch)
            if sha is None:
                return HttpResponse(404, json.dumps({"message": "Not Found"}).encode("utf-8"))
            result = self._json(200, {"object": {"sha": sha}})
            if self.after_get_ref is not None:
                self.after_get_ref()
            return result
        if method == "GET" and "/git/commits/" in path:
            sha = path.rsplit("/", 1)[-1]
            if sha in self.commit_statuses:
                return HttpResponse(
                    self.commit_statuses[sha],
                    json.dumps({"message": "commit failed"}).encode("utf-8"),
                )
            commit = self.commits.get(sha)
            if commit is None:
                return HttpResponse(404, json.dumps({"message": "Not Found"}).encode("utf-8"))
            return self._json(200, {"tree": {"sha": commit["tree"]}, "parents": commit["parents"]})
        if method == "GET" and "/git/trees/" in path:
            sha = path.rsplit("/", 1)[-1]
            tree = self.trees.get(sha)
            if tree is None:
                return HttpResponse(404, json.dumps({"message": "Not Found"}).encode("utf-8"))
            entries = [
                {
                    "path": name,
                    "sha": blob,
                    "type": "commit" if self.modes.get(name) == "160000" else "blob",
                    "mode": self.modes.get(name, "100644"),
                }
                for name, blob in tree.items()
            ]
            truncated = self.tree_truncated
            self.tree_truncated = False
            return self._json(200, {"sha": sha, "tree": entries, "truncated": truncated})
        if method == "GET" and "/git/blobs/" in path:
            sha = path.rsplit("/", 1)[-1]
            if sha in self.blob_statuses:
                return HttpResponse(
                    self.blob_statuses[sha],
                    json.dumps({"message": "blob failed"}).encode("utf-8"),
                )
            if sha in self.forbidden_blobs:
                return HttpResponse(403, json.dumps({"message": "permission denied"}).encode("utf-8"))
            if sha not in self.blobs:
                return HttpResponse(404, json.dumps({"message": "Not Found"}).encode("utf-8"))
            encoded = base64.b64encode(self.blobs[sha].encode("utf-8")).decode("ascii")
            wrapped = "\n".join(encoded[i : i + 60] for i in range(0, len(encoded), 60)) + "\n"
            return self._json(200, {"sha": sha, "content": wrapped, "encoding": "base64"})
        if method == "POST" and path.endswith("/git/blobs"):
            content = payload.get("content") if isinstance(payload, dict) else None
            if not isinstance(content, str):
                return self._json(400, {"message": "missing content"})
            sha = self._store_blob(content)
            return self._json(201, {"sha": sha})
        if method == "POST" and path.endswith("/git/trees"):
            entries_raw = payload.get("tree") if isinstance(payload, dict) else None
            if not isinstance(entries_raw, list):
                return self._json(400, {"message": "missing tree"})
            new_tree: dict[str, str] = {}
            base = payload.get("base_tree") if isinstance(payload, dict) else None
            if isinstance(base, str) and base in self.trees:
                new_tree.update(self.trees[base])
            for item in entries_raw:
                if isinstance(item, dict) and isinstance(item.get("path"), str) and isinstance(item.get("sha"), str):
                    new_tree[item["path"]] = item["sha"]
            sha = self._store_tree(new_tree)
            return self._json(201, {"sha": sha})
        if method == "POST" and path.endswith("/git/commits"):
            tree = payload.get("tree") if isinstance(payload, dict) else None
            parents = payload.get("parents") if isinstance(payload, dict) else None
            if not isinstance(tree, str):
                return self._json(400, {"message": "missing tree"})
            sha = self._store_commit(tree, list(parents) if isinstance(parents, list) else [])
            return self._json(201, {"sha": sha})
        if method == "POST" and path.endswith("/git/refs"):
            ref = payload.get("ref") if isinstance(payload, dict) else None
            sha = payload.get("sha") if isinstance(payload, dict) else None
            if not isinstance(ref, str) or not isinstance(sha, str):
                return self._json(400, {"message": "missing ref"})
            branch = ref.rsplit("/", 1)[-1]
            self.refs[branch] = sha
            return self._json(201, {"ref": ref, "object": {"sha": sha}})
        if method == "PATCH" and "/git/refs/heads/" in path:
            branch = path.rsplit("/", 1)[-1]
            sha = payload.get("sha") if isinstance(payload, dict) else None
            force = payload.get("force") if isinstance(payload, dict) else None
            if force is not False:
                return self._json(400, {"message": "force must be false"})
            if not isinstance(sha, str):
                return self._json(400, {"message": "missing sha"})
            if self.fail_patch:
                self.fail_patch = False
                return self._json(500, {"message": "interrupted"})
            if self.conflict_unrelated:
                self.conflict_unrelated = False
                extra_blob = self._store_blob("unrelated\n")
                current = self.refs.get(branch)
                current_tree = dict(self.trees[self.commits[current]["tree"]]) if current else {}
                current_tree["README.md"] = extra_blob
                tree_sha = self._store_tree(current_tree)
                other = self._store_commit(tree_sha, [current] if current else [])
                self.refs[branch] = other
                return self._json(422, {"message": "Update is not a fast forward"})
            current = self.refs.get(branch)
            commit = self.commits.get(sha)
            parents = commit["parents"] if commit else []
            if current is not None and (not parents or parents[0] != current):
                return self._json(422, {"message": "Update is not a fast forward"})
            self.refs[branch] = sha
            if self.lost_ack:
                self.lost_ack = False
                return self._json(500, {"message": "ack lost"})
            return self._json(200, {"object": {"sha": sha}})
        raise AssertionError(f"unexpected {method} {url}")

    def _store_blob(self, payload: str) -> str:
        sha = self._sha("blob")
        self.blobs[sha] = payload
        return sha

    def _store_tree(self, tree: dict[str, str]) -> str:
        sha = self._sha("tree")
        self.trees[sha] = dict(tree)
        return sha

    def _store_commit(self, tree: str, parents: list[str]) -> str:
        sha = self._sha("commit")
        self.commits[sha] = {"tree": tree, "parents": parents}
        return sha

    def _sha(self, kind: str) -> str:
        self._n += 1
        return f"{self._n:040x}"

    def _json(self, status: int, body: dict[str, Any]) -> HttpResponse:
        return HttpResponse(status, json.dumps(body).encode("utf-8"))


def publisher(
    transport: FakeGitHub,
    *,
    debounce: float = 0.0,
    clock: Clock | None = None,
    logs: list[str] | None = None,
    errors: list[str] | None = None,
) -> BundlePublisher:
    return BundlePublisher(
        TOKEN,
        owner="example-owner",
        repo="example-snapshots",
        debounce_seconds=debounce,
        transport=transport,
        log=(logs if logs is not None else []).append,
        error=(errors if errors is not None else []).append,
        now=clock if clock is not None else Clock(),
    )


class TokenTests(unittest.TestCase):
    def test_env_token_wins_over_file(self) -> None:
        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            path = token_file_path(home)
            path.parent.mkdir(parents=True)
            path.write_text("file-token\n", encoding="utf-8")
            token = load_token(environ={TOKEN_ENV: " env-token \n"}, home=home)
            self.assertEqual(token, "env-token")

    def test_reads_token_file_with_bom_and_whitespace(self) -> None:
        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            path = token_file_path(home)
            path.parent.mkdir(parents=True)
            path.write_bytes(" file-token \r\n".encode("utf-8-sig"))
            token = load_token(environ={}, home=home)
            self.assertEqual(token, "file-token")

    def test_missing_token_is_none(self) -> None:
        with TemporaryDirectory() as tmp:
            self.assertIsNone(load_token(environ={}, home=Path(tmp)))

    def test_empty_env_falls_back_to_file(self) -> None:
        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            path = token_file_path(home)
            path.parent.mkdir(parents=True)
            path.write_text("file-token\n", encoding="utf-8")
            token = load_token(environ={TOKEN_ENV: "   "}, home=home)
            self.assertEqual(token, "file-token")

    def test_build_publisher_without_repo_is_null_even_with_token(self) -> None:
        with TemporaryDirectory() as tmp:
            pub, status = build_publisher(
                enabled=True,
                environ={TOKEN_ENV: TOKEN},
                home=Path(tmp),
            )
            self.assertIsInstance(pub, NullPublisher)
            self.assertEqual(status, "publish off (no repo configured)")

    def test_build_publisher_without_token_is_null(self) -> None:
        with TemporaryDirectory() as tmp:
            pub, status = build_publisher(
                enabled=True,
                github_repo="example-owner/example-snapshots",
                environ={},
                home=Path(tmp),
            )
            self.assertIsInstance(pub, NullPublisher)
            self.assertEqual(status, "publish off (no token)")

    def test_build_publisher_uses_env_and_cli_override(self) -> None:
        pub_env, status_env = build_publisher(
            enabled=True,
            environ={TOKEN_ENV: TOKEN, REPO_ENV: "env-owner/env-repo", BRANCH_ENV: "snapshots"},
        )
        self.assertIsInstance(pub_env, BundlePublisher)
        self.assertEqual(status_env, "publish env-owner/env-repo")

        pub_cli, status_cli = build_publisher(
            enabled=True,
            github_repo="cli-owner/cli-repo",
            github_branch="custom",
            environ={TOKEN_ENV: TOKEN, REPO_ENV: "env-owner/env-repo", BRANCH_ENV: "snapshots"},
        )
        self.assertIsInstance(pub_cli, BundlePublisher)
        self.assertEqual(status_cli, "publish cli-owner/cli-repo")

    def test_parse_github_repo_and_branch_reject_invalid(self) -> None:
        self.assertEqual(parse_github_repo("  owner/repo  "), ("owner", "repo"))
        self.assertEqual(parse_github_branch("main"), "main")
        for bad in ("", "noslash", "a/b/c", "../evil", "owner/..", "owner/ repo", "/repo", "owner/"):
            with self.assertRaises(ConfigError):
                parse_github_repo(bad)
        for bad_branch in ("", "/main", "main/", "a..b", "a//b", "bad branch"):
            with self.assertRaises(ConfigError):
                parse_github_branch(bad_branch)
        with self.assertRaises(ConfigError):
            build_publisher(enabled=True, github_repo="bad-repo", environ={TOKEN_ENV: TOKEN})

    def test_build_publisher_no_publish_flag(self) -> None:
        pub, status = build_publisher(
            enabled=False,
            environ={TOKEN_ENV: TOKEN},
        )
        self.assertIsInstance(pub, NullPublisher)
        self.assertEqual(status, "publish off (--no-publish)")

    def test_redact_replaces_token(self) -> None:
        self.assertEqual(redact(f"Bearer {TOKEN} failed", TOKEN), "Bearer *** failed")
        self.assertEqual(redact("github_pat_OTHERSECRET boom", None), "*** boom")

    def test_reads_utf16_token_file(self) -> None:
        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            path = token_file_path(home)
            path.parent.mkdir(parents=True)
            path.write_bytes("file-token\n".encode("utf-16"))
            token = load_token(environ={}, home=home)
            self.assertEqual(token, "file-token")


class PublishTests(unittest.TestCase):
    def test_one_commit_advances_eight_files_and_keeps_unrelated(self) -> None:
        fake = FakeGitHub()
        fake.seed({}, extra={"README.md": "keep me\n"})
        files = sample_bundle("rev-1")
        logs: list[str] = []
        publisher(fake, logs=logs).publish(files)
        self.assertEqual(len(fake.commits_on_main()), 2)
        remote = fake.files_at_head()
        for name in MANAGED_PATHS:
            self.assertEqual(remote[name], files[name])
        self.assertEqual(remote["README.md"], "keep me\n")
        self.assertNotIn("question.json", remote)
        patch = [call for call in fake.calls if call["method"] == "PATCH"]
        self.assertEqual(len(patch), 1)
        self.assertFalse(json.loads(patch[0]["body"].decode("utf-8"))["force"])
        self.assertEqual(logs, ["published bundle revision=rev-1"])

    def test_seven_file_remote_gains_journal_and_keeps_memory(self) -> None:
        fake = FakeGitHub()
        remote = sample_bundle("rev-1")
        remote.pop("journal.md")
        memory = "memory/fallback/Everlook-Richard-pvp/journal.json"
        fake.seed(remote, extra={memory: '{"entries":[]}\n'})
        files = sample_bundle("rev-2")
        publisher(fake).publish(files)
        head = fake.files_at_head()
        self.assertEqual(head["journal.md"], files["journal.md"])
        self.assertEqual(set(name for name in head if name in MANAGED_PATHS), set(MANAGED_PATHS))
        self.assertEqual(head[memory], '{"entries":[]}\n')
        for call in fake.calls:
            self.assertNotIn(TOKEN, call["url"])
            self.assertTrue(call["url"].startswith("https://api.github.com/repos/example-owner/example-snapshots/"))

    def test_publish_preserves_memory_paths(self) -> None:
        memory = "memory/fallback/Everlook-Richard-pvp/notes.json"
        fake = FakeGitHub()
        fake.seed(
            {},
            extra={"README.md": "keep me\n", memory: '{"notes":[]}\n'},
        )
        publisher(fake).publish(sample_bundle("rev-1"))
        remote = fake.files_at_head()
        self.assertEqual(remote[memory], '{"notes":[]}\n')
        self.assertEqual(remote["README.md"], "keep me\n")

    def test_read_tree_keeps_regular_files_and_refuses_links(self) -> None:
        fake = FakeGitHub()
        fake.seed({"latest.json": "{}\n", "link": "x\n", "submodule": "y\n"})
        fake.modes["latest.json"] = "100755"
        fake.modes["link"] = "120000"
        fake.modes["submodule"] = "160000"
        git = GitHubGit(TOKEN, owner="example-owner", repo="example-snapshots", transport=fake)
        head = git.get_ref()
        assert head is not None
        tree = git.read_tree(git.commit_tree(head))
        self.assertIn("latest.json", tree.blobs)
        self.assertEqual(tree.refused, frozenset({"link", "submodule"}))
        self.assertNotIn("link", tree.blobs)
        self.assertNotIn("submodule", tree.blobs)

    def test_commit_file_skips_equal_content(self) -> None:
        fake = FakeGitHub()
        fake.seed({"notes.json": "same\n"}, extra={"README.md": "keep\n"})
        git = GitHubGit(TOKEN, owner="example-owner", repo="example-snapshots", transport=fake)
        head = git.get_ref()
        assert head is not None
        posts_before = len([call for call in fake.calls if call["method"] == "POST"])
        same = git.commit_file("notes.json", "same\n", "coach notes", expected_head=head)
        self.assertEqual(same, head)
        self.assertEqual(len([call for call in fake.calls if call["method"] == "POST"]), posts_before)
        self.assertEqual(fake.files_at_head()["README.md"], "keep\n")

    def test_unchanged_bundle_does_not_commit(self) -> None:
        files = sample_bundle("rev-1")
        fake = FakeGitHub()
        fake.seed(files, extra={"README.md": "keep\n"})
        logs: list[str] = []
        publisher(fake, logs=logs).publish(files)
        self.assertEqual(len(fake.commits_on_main()), 1)
        self.assertEqual(logs, [])
        self.assertTrue(any(call["method"] == "GET" for call in fake.calls))
        self.assertFalse(any(call["method"] == "POST" and call["url"].endswith("/git/commits") for call in fake.calls))

    def test_stale_remote_is_replaced_together(self) -> None:
        fake = FakeGitHub()
        fake.seed(sample_bundle("old"), extra={"notes.txt": "stay\n"})
        files = sample_bundle("new")
        publisher(fake).publish(files)
        remote = fake.files_at_head()
        self.assertEqual(json.loads(remote["brief.json"])["revision"], "new")
        self.assertEqual(json.loads(remote["latest.json"])["revision"], "new")
        self.assertEqual(json.loads(remote["history.json"])["revision"], "new")
        self.assertEqual(remote["notes.txt"], "stay\n")

    def test_interrupted_upload_before_ref_retries_without_mixed_head(self) -> None:
        fake = FakeGitHub()
        clock = Clock()
        fake.seed(sample_bundle("old"))
        fake.fail_patch = True
        files = sample_bundle("new")
        errors: list[str] = []
        pub = publisher(fake, clock=clock, errors=errors)
        pub.publish(files)
        head = fake.files_at_head()
        self.assertEqual(json.loads(head["brief.json"])["revision"], "old")
        self.assertEqual(json.loads(head["latest.json"])["revision"], "old")
        self.assertTrue(errors)
        clock.advance(INITIAL_RETRY_SECONDS)
        pub.tick()
        head = fake.files_at_head()
        self.assertEqual(json.loads(head["brief.json"])["revision"], "new")
        self.assertEqual(json.loads(head["latest.json"])["revision"], "new")
        self.assertEqual(json.loads(head["history.json"])["revision"], "new")

    def test_lost_ack_after_ref_does_not_commit_again(self) -> None:
        fake = FakeGitHub()
        clock = Clock()
        fake.seed(sample_bundle("old"))
        fake.lost_ack = True
        files = sample_bundle("new")
        errors: list[str] = []
        pub = publisher(fake, clock=clock, errors=errors)
        pub.publish(files)
        self.assertEqual(json.loads(fake.files_at_head()["brief.json"])["revision"], "new")
        commits = len(fake.commits_on_main())
        clock.advance(INITIAL_RETRY_SECONDS)
        pub.tick()
        self.assertEqual(len(fake.commits_on_main()), commits)
        self.assertEqual(json.loads(fake.files_at_head()["brief.json"])["revision"], "new")

    def test_ref_conflict_with_unrelated_change_retries_non_forced(self) -> None:
        fake = FakeGitHub()
        clock = Clock()
        fake.seed(sample_bundle("old"), extra={"README.md": "v1\n"})
        fake.conflict_unrelated = True
        files = sample_bundle("new")
        errors: list[str] = []
        pub = publisher(fake, clock=clock, errors=errors)
        pub.publish(files)
        self.assertTrue(errors)
        self.assertEqual(fake.files_at_head()["README.md"], "unrelated\n")
        clock.advance(INITIAL_RETRY_SECONDS)
        pub.tick()
        remote = fake.files_at_head()
        self.assertEqual(json.loads(remote["brief.json"])["revision"], "new")
        self.assertEqual(remote["README.md"], "unrelated\n")
        patches = [call for call in fake.calls if call["method"] == "PATCH"]
        for call in patches:
            self.assertFalse(json.loads(call["body"].decode("utf-8"))["force"])

    def test_coalesce_and_backoff_only_advance_the_newest_complete_bundle(self) -> None:
        fake = FakeGitHub()
        clock = Clock()
        errors: list[str] = []
        pub = publisher(fake, debounce=5.0, clock=clock, errors=errors)
        fake.failures_remaining = 1
        pub.publish(sample_bundle("one"))
        clock.advance(5)
        pub.tick()
        self.assertTrue(errors)
        pub.publish(sample_bundle("two"))
        clock.advance(INITIAL_RETRY_SECONDS)
        pub.tick()
        self.assertEqual(json.loads(fake.files_at_head()["brief.json"])["revision"], "two")
        self.assertNotIn("one", fake.files_at_head()["brief.json"])

    def test_close_flushes_before_debounce_elapses(self) -> None:
        fake = FakeGitHub()
        clock = Clock()
        pub = publisher(fake, debounce=30.0, clock=clock)
        pub.publish(sample_bundle("rev-1"))
        pub.tick()
        self.assertEqual(fake.refs, {})
        pub.close()
        self.assertEqual(json.loads(fake.files_at_head()["brief.json"])["revision"], "rev-1")

    def test_http_error_does_not_raise(self) -> None:
        fake = FakeGitHub()
        fake.failures_remaining = 3
        errors: list[str] = []
        publisher(fake, errors=errors).publish(sample_bundle())
        self.assertTrue(errors)
        self.assertNotIn(TOKEN, errors[0])

    def test_ingest_still_writes_when_github_fails(self) -> None:
        fake = FakeGitHub()
        fake.failures_remaining = 3
        errors: list[str] = []
        pub = publisher(fake, errors=errors)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            result = ingest_text(matching_lua(), out, pub)
            self.assertEqual(result.status, "emitted")
            self.assertTrue((out / "latest.json").is_file())
            payload = (out / "latest.json").read_text(encoding="utf-8")
            self.assertNotIn(ACCOUNT, payload)
            self.assertNotIn(TOKEN, payload)
            self.assertIsNotNone(load_staged(out))
        self.assertTrue(errors)


class UrlLibTransportTests(unittest.TestCase):
    def test_put_uses_method_timeout_and_body(self) -> None:
        captured: dict[str, Any] = {}

        class FakeResp:
            status = 201

            def read(self) -> bytes:
                return b"{}"

            def __enter__(self) -> FakeResp:
                return self

            def __exit__(self, *args: object) -> None:
                return None

        def urlopen(req: urllib.request.Request, timeout: float | None = None) -> FakeResp:
            captured["method"] = req.get_method()
            captured["url"] = req.full_url
            captured["timeout"] = timeout
            captured["data"] = req.data
            captured["auth"] = req.get_header("Authorization")
            return FakeResp()

        with patch("companion.publish._OPENER.open", side_effect=urlopen):
            response = UrlLibTransport().request(
                "POST",
                "https://api.github.com/repos/example-owner/example-snapshots/git/blobs",
                {"Authorization": "Bearer x", "User-Agent": "forever-companion"},
                b'{"content":"x"}',
                20.0,
            )
        self.assertEqual(response.status, 201)
        self.assertEqual(captured["method"], "POST")
        self.assertEqual(captured["timeout"], 20.0)
        self.assertEqual(captured["data"], b'{"content":"x"}')

    def test_http_error_becomes_response(self) -> None:
        def urlopen(req: urllib.request.Request, timeout: float | None = None) -> None:
            raise urllib.error.HTTPError(
                req.full_url,
                404,
                "Not Found",
                hdrs=email.message.Message(),
                fp=BytesIO(b'{"message":"Not Found"}'),
            )

        with patch("companion.publish._OPENER.open", side_effect=urlopen):
            response = UrlLibTransport().request(
                "GET",
                "https://api.github.com/x",
                {"User-Agent": "forever-companion"},
                None,
                20.0,
            )
        self.assertEqual(response.status, 404)
        self.assertIn(b"Not Found", response.body)

    def test_body_read_stops_at_the_limit(self) -> None:
        seen = {"read": 0}

        class Huge:
            status = 200

            def read(self, size: int = 65536) -> bytes:
                if seen["read"] > HTTP_BODY_LIMIT:
                    return b""
                seen["read"] += size
                return b"x" * size

            def __enter__(self) -> Huge:
                return self

            def __exit__(self, *args: object) -> None:
                return None

        with patch("companion.publish._OPENER.open", return_value=Huge()):
            with self.assertRaises(OSError):
                UrlLibTransport().request("GET", "https://api.github.com/x", {}, None, 20.0)
        self.assertLessEqual(seen["read"], HTTP_BODY_LIMIT + 65536)
        self.assertLess(seen["read"], 8 * 1024 * 1024)


class RecordingPublisher:
    def __init__(self) -> None:
        self.bundles: list[dict[str, str]] = []

    def publish(self, bundle: Mapping[str, str]) -> None:
        self.bundles.append(dict(bundle))

    def tick(self) -> None:
        return

    def close(self) -> None:
        return


class MainPublishTests(unittest.TestCase):
    def test_once_publishes_through_fake_transport(self) -> None:
        from companion.__main__ import main

        fake = FakeGitHub()

        class Transport:
            def request(self, *args: Any, **kwargs: Any) -> HttpResponse:
                return fake.request(*args, **kwargs)

        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            src = home / "Huck.lua"
            out = home / "out"
            src.write_text(matching_lua(), encoding="utf-8")
            with patch("companion.publish.load_token", return_value=TOKEN):
                with patch("companion.publish.UrlLibTransport", Transport):
                    code = main(
                        [
                            "--once",
                            "--github-repo",
                            "example-owner/example-snapshots",
                            "--saved-variables",
                            str(src),
                            "--output",
                            str(out),
                        ]
                    )
            self.assertEqual(code, 0)
            self.assertTrue((out / "latest.json").is_file())
            self.assertTrue((out / "history.json").is_file())
            remote = fake.files_at_head()
            self.assertEqual(set(name for name in remote if name in MANAGED_PATHS), set(MANAGED_PATHS))
            revision = json.loads(remote["brief.json"])["revision"]
            self.assertEqual(json.loads(remote["latest.json"])["revision"], revision)
            self.assertNotIn(TOKEN, remote["latest.json"])
            self.assertNotIn(ACCOUNT, remote["latest.json"])

    def test_once_with_token_and_no_publish_does_not_call_http(self) -> None:
        from companion.__main__ import main

        fake = FakeGitHub()

        class BoomTransport:
            def request(self, *args: Any, **kwargs: Any) -> HttpResponse:
                fake.request(*args, **kwargs)
                raise AssertionError("HTTP should not run with --no-publish")

        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            src = home / "Huck.lua"
            out = home / "out"
            src.write_text((FIXTURES / "valid-v1.lua").read_text(encoding="utf-8"), encoding="utf-8")
            with patch("companion.publish.load_token", return_value=TOKEN):
                with patch("companion.publish.UrlLibTransport", BoomTransport):
                    code = main(
                        [
                            "--once",
                            "--no-publish",
                            "--saved-variables",
                            str(src),
                            "--output",
                            str(out),
                        ]
                    )
            self.assertEqual(code, 0)
            self.assertEqual(fake.calls, [])
            self.assertTrue((out / "latest.json").is_file())

    def test_once_publishes_eight_files_without_addon_writes(self) -> None:
        from companion.__main__ import main

        fake = FakeGitHub()

        class Transport:
            def request(self, *args: Any, **kwargs: Any) -> HttpResponse:
                return fake.request(*args, **kwargs)

        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            wow, src = wow_root_with_save(home / "wow")
            out = home / "out"
            argv = [
                "--once",
                "--github-repo",
                "example-owner/example-snapshots",
                "--wow-root",
                str(wow),
                "--output",
                str(out),
            ]
            with patch("companion.publish.load_token", return_value=TOKEN):
                with patch("companion.publish.UrlLibTransport", Transport):
                    code = main(argv)
            self.assertEqual(code, 0)
            remote = fake.files_at_head()
            self.assertEqual(set(name for name in remote if name in MANAGED_PATHS), set(MANAGED_PATHS))
            self.assertEqual(len(MANAGED_PATHS), 8)
            self.assertNotIn("question.json", remote)
            addons = wow / "_forever_" / "Interface" / "AddOns"
            self.assertEqual(list(addons.iterdir()), [])
            after_first = len(fake.calls)
            with patch("companion.publish.load_token", return_value=TOKEN):
                with patch("companion.publish.UrlLibTransport", Transport):
                    code = main(argv)
            self.assertEqual(code, 0)
            later = fake.calls[after_first:]
            self.assertTrue(all(call["method"] == "GET" for call in later))
            self.assertEqual(list(addons.iterdir()), [])

    def test_once_failed_ingest_skips_publish(self) -> None:
        from companion.__main__ import main

        fake = FakeGitHub()

        class Transport:
            def request(self, *args: Any, **kwargs: Any) -> HttpResponse:
                return fake.request(*args, **kwargs)

        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            wow, src = wow_root_with_save(home / "wow")
            out = home / "out"
            with patch("companion.publish.load_token", return_value=TOKEN):
                with patch("companion.publish.UrlLibTransport", Transport):
                    code = main(
                        ["--once", "--wow-root", str(wow), "--output", str(out)]
                    )
            self.assertEqual(code, 0)
            n = len(fake.calls)
            src.write_text((FIXTURES / "schema-v2.lua").read_text(encoding="utf-8"), encoding="utf-8")
            with patch("companion.publish.load_token", return_value=TOKEN):
                with patch("companion.publish.UrlLibTransport", Transport):
                    code = main(
                        ["--once", "--wow-root", str(wow), "--output", str(out)]
                    )
            self.assertEqual(code, 2)
            self.assertEqual(len(fake.calls), n)

    def test_watch_never_writes_into_wow_addons(self) -> None:
        fake = FakeGitHub()
        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            wow, src = wow_root_with_save(home / "wow")
            out = home / "out"
            ingest_text(matching_lua(), out, NullPublisher())
            staged = load_staged(out)
            self.assertIsNotNone(staged)
            assert staged is not None
            fake.seed(staged.files)
            pub = publisher(fake)
            stopper = Stopper()
            thread = threading.Thread(
                target=companion_main._run_watch,
                kwargs={
                    "wow_root": wow,
                    "account": None,
                    "saved_variables": src,
                    "output_dir": out,
                    "publisher": pub,
                    "debounce_seconds": 0.2,
                    "poll_seconds": 0.05,
                    "stopper": stopper,
                },
                daemon=True,
            )
            thread.start()
            try:
                saved_mtime = src.stat().st_mtime_ns
                time.sleep(0.3)
                self.assertEqual(src.stat().st_mtime_ns, saved_mtime)
                addons = wow / "_forever_" / "Interface" / "AddOns"
                self.assertEqual(list(addons.iterdir()), [])
            finally:
                stopper.stop()
                thread.join(timeout=5)

    def test_local_only_once_makes_zero_http_and_no_addon_writes(self) -> None:
        from companion.__main__ import main

        fake = FakeGitHub()

        class BoomTransport:
            def request(self, *args: Any, **kwargs: Any) -> HttpResponse:
                fake.request(*args, **kwargs)
                raise AssertionError("HTTP should not run with --no-publish")

        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            wow, src = wow_root_with_save(home / "wow")
            out = home / "out"
            with patch("companion.publish.load_token", return_value=TOKEN):
                with patch("companion.publish.UrlLibTransport", BoomTransport):
                    code = main(
                        [
                            "--once",
                            "--no-publish",
                            "--wow-root",
                            str(wow),
                            "--output",
                            str(out),
                        ]
                    )
            self.assertEqual(code, 0)
            self.assertEqual(fake.calls, [])
            addons = wow / "_forever_" / "Interface" / "AddOns"
            self.assertEqual([path.name for path in addons.iterdir()], [])


class ReconcileTests(unittest.TestCase):
    def test_restart_with_no_new_source_publishes_staged_bundle(self) -> None:
        fake = FakeGitHub()
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            src = Path(tmp) / "Huck.lua"
            ingest_text(matching_lua(), out, NullPublisher())
            staged = load_staged(out)
            self.assertIsNotNone(staged)
            latest_mtime = (out / "latest.json").stat().st_mtime_ns
            history_mtime = (out / "history.json").stat().st_mtime_ns
            archive = {path.name: path.read_bytes() for path in (out / "snapshots").glob("*.json")}
            pub = publisher(fake)
            stopper = Stopper()
            stopper.stop()
            companion_main._run_watch(
                None, None, src, out, pub, 0.2, 0.05, stopper
            )
            remote = fake.files_at_head()
            assert staged is not None
            self.assertEqual(remote["brief.json"], staged.files["brief.json"])
            self.assertEqual((out / "latest.json").stat().st_mtime_ns, latest_mtime)
            self.assertEqual((out / "history.json").stat().st_mtime_ns, history_mtime)
            self.assertEqual({path.name: path.read_bytes() for path in (out / "snapshots").glob("*.json")}, archive)

    def test_first_upgrade_matching_pair_stages_and_mismatched_does_not(self) -> None:
        fake = FakeGitHub()
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            for child in (out / "bundle",):
                if child.exists():
                    for item in child.iterdir():
                        item.unlink()
                    child.rmdir()
            self.assertIsNone(load_staged(out))
            reconcile_output(out, publisher(fake))
            self.assertEqual(json.loads(fake.files_at_head()["brief.json"])["schemaVersion"], 1)
        fake_bad = FakeGitHub()
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            for child in (out / "bundle",):
                if child.exists():
                    for item in child.iterdir():
                        item.unlink()
                    child.rmdir()
            history = json.loads((out / "history.json").read_text(encoding="utf-8"))
            history["telemetry"].pop("captures", None)
            (out / "history.json").write_text(json.dumps(history, indent=2) + "\n", encoding="utf-8")
            reconcile_output(out, publisher(fake_bad))
            self.assertEqual(fake_bad.calls, [])
            self.assertIsNone(load_staged(out))

    def test_failed_stage_retries_on_unchanged_ingest_and_reconcile(self) -> None:
        recorder = RecordingPublisher()
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            with patch("companion.bundle._write_bundle_dir", return_value=False):
                ingest_text(matching_lua(), out, recorder)
            self.assertEqual(recorder.bundles, [])
            self.assertIsNone(load_staged(out))
            result = ingest_text(matching_lua(), out, recorder)
            self.assertEqual(result.status, "unchanged")
            self.assertEqual(len(recorder.bundles), 1)
            self.assertIsNotNone(load_staged(out))
        recorder2 = RecordingPublisher()
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            with patch("companion.bundle._write_bundle_dir", return_value=False):
                ingest_text(matching_lua(), out, recorder2)
            self.assertEqual(recorder2.bundles, [])
            reconcile_output(out, recorder2)
            self.assertEqual(len(recorder2.bundles), 1)

    def test_malformed_history_list_does_not_queue(self) -> None:
        fake = FakeGitHub()
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            for child in out.glob("bundle"):
                import shutil

                shutil.rmtree(child)
            history = json.loads((out / "history.json").read_text(encoding="utf-8"))
            history["points"] = "nope"
            (out / "history.json").write_text(json.dumps(history), encoding="utf-8")
            with patch("sys.stderr", StringIO()):
                reconcile_output(out, publisher(fake))
            self.assertEqual(fake.calls, [])

    def test_latest_write_failure_does_not_queue_a_partial_bundle(self) -> None:
        recorder = RecordingPublisher()
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            with patch("companion.output.atomic_write", side_effect=OSError("full")):
                result = ingest_text(matching_lua(), out, recorder)
            self.assertEqual(result.status, "history")
            self.assertTrue((out / "history.json").is_file())
            self.assertFalse((out / "latest.json").exists())
            self.assertEqual(recorder.bundles, [])

    def test_set_aside_is_not_uploaded(self) -> None:
        recorder = RecordingPublisher()
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            corrupt = b'{"not": "history"'
            (out / "history.json").write_bytes(corrupt)
            with patch("sys.stderr"):
                result = ingest_text(matching_lua(), out, recorder)
            self.assertEqual(result.status, "emitted")
            set_asides = list(out.glob("history.json.unreadable-*"))
            self.assertEqual(len(set_asides), 1)
            self.assertEqual(set_asides[0].read_bytes(), corrupt)
            self.assertEqual(len(recorder.bundles), 1)
            self.assertNotIn(set_asides[0].name, recorder.bundles[0])

    def test_history_only_ingest_publishes_when_latest_already_matches(self) -> None:
        recorder = RecordingPublisher()
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, recorder)
            self.assertEqual(len(recorder.bundles), 1)
            extra = """HuckDB = {
["schemaVersion"] = 1,
["latest"] = nil,
["history"] = {},
["telemetry"] = {
["schemaVersion"] = 1,
["records"] = {
{
["character"] = { ["kind"] = "fallback", ["token"] = "Everlook|Richard|pvp" },
["generation"] = 1,
["sequence"] = 2,
["sessionId"] = "sess-1",
["role"] = "sample",
["moneyCopper"] = 4,
["observedAt"] = "2026-11-13T12:01:00Z",
},
},
},
}
"""
            result = ingest_text(extra, out, recorder)
            self.assertEqual(result.status, "history")
            self.assertEqual(len(recorder.bundles), 2)
            history = json.loads(recorder.bundles[1]["history.json"])
            self.assertIn("fallback:Everlook-Richard-pvp", history["telemetry"]["characters"])

    def test_once_reconciles_unchanged_and_skips_failed_input(self) -> None:
        from companion.__main__ import main

        fake = FakeGitHub()

        class Transport:
            def request(self, *args: Any, **kwargs: Any) -> HttpResponse:
                return fake.request(*args, **kwargs)

        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            src = home / "Huck.lua"
            out = home / "out"
            src.write_text(matching_lua(), encoding="utf-8")
            with patch("companion.publish.load_token", return_value=TOKEN):
                with patch("companion.publish.UrlLibTransport", Transport):
                    code = main(["--once", "--saved-variables", str(src), "--output", str(out)])
            self.assertEqual(code, 0)
            first_commits = len(fake.commits_on_main())
            with patch("companion.publish.load_token", return_value=TOKEN):
                with patch("companion.publish.UrlLibTransport", Transport):
                    code = main(["--once", "--saved-variables", str(src), "--output", str(out)])
            self.assertEqual(code, 0)
            self.assertEqual(len(fake.commits_on_main()), first_commits)
            src.write_text((FIXTURES / "schema-v2.lua").read_text(encoding="utf-8"), encoding="utf-8")
            after = len(fake.calls)
            with patch("companion.publish.load_token", return_value=TOKEN):
                with patch("companion.publish.UrlLibTransport", Transport):
                    code = main(["--once", "--saved-variables", str(src), "--output", str(out)])
            self.assertEqual(code, 2)
            self.assertEqual(len(fake.calls), after)

    def test_local_only_reconcile_makes_no_http(self) -> None:
        fake = FakeGitHub()

        class BoomTransport:
            def request(self, *args: Any, **kwargs: Any) -> HttpResponse:
                fake.request(*args, **kwargs)
                raise AssertionError("HTTP should not run with --no-publish")

        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            src = home / "Huck.lua"
            out = home / "out"
            src.write_text(matching_lua(), encoding="utf-8")
            with patch("companion.publish.load_token", return_value=TOKEN):
                with patch("companion.publish.UrlLibTransport", BoomTransport):
                    from companion.__main__ import main

                    code = main(
                        [
                            "--once",
                            "--no-publish",
                            "--saved-variables",
                            str(src),
                            "--output",
                            str(out),
                        ]
                    )
            self.assertEqual(code, 0)
            self.assertEqual(fake.calls, [])

    def test_newer_ingest_supersedes_startup_payload(self) -> None:
        fake = FakeGitHub()
        clock = Clock()
        pub = publisher(fake, debounce=5.0, clock=clock)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            ingest_text(matching_lua(), out, NullPublisher())
            reconcile_output(out, pub)
            self.assertEqual(fake.calls, [])
            later = matching_lua().replace("2026-11-13T12:00:00Z", "2026-11-13T12:00:05Z")
            ingest_text(later, out, pub)
            clock.advance(5)
            pub.tick()
            payload = fake.files_at_head()["latest.json"]
            self.assertIn('"capturedAt": "2026-11-13T12:00:05Z"', payload)
            self.assertNotIn('"capturedAt": "2026-11-13T12:00:00Z"', payload)


if __name__ == "__main__":
    unittest.main()
