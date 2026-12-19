from __future__ import annotations

import json
import tomllib
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from companion import __main__ as companion_main
from companion.paths import DEFAULT_WOW_ROOT, ConfigError
from companion.setup import (
    SERVER_KEY,
    SUPPORTED_AGENTS,
    agent_config_path,
    apply_json_mcp_config,
    build_mcp_spec,
    detect_wow_roots,
    render_agent_config,
    run_setup,
)


class SetupDetectionAndSpecTests(unittest.TestCase):
    def test_detect_wow_roots_finds_forever_only_and_deduplicates(self) -> None:
        with TemporaryDirectory() as tmp:
            base = Path(tmp)
            valid = base / "WoW_A"
            (valid / "_forever_").mkdir(parents=True)
            classic_only = base / "WoW_B"
            (classic_only / "_classic_era_").mkdir(parents=True)
            missing = base / "NoSuchDir"

            found = detect_wow_roots([valid, classic_only, missing, valid])
            self.assertEqual(found, [valid])

    def test_build_mcp_spec_prefers_installed_binary_without_pythonpath(self) -> None:
        spec = build_mcp_spec(
            huck_mcp_bin=Path("/opt/bin/huck-mcp"),
            platform="darwin",
        )
        self.assertEqual(spec.command, "/opt/bin/huck-mcp")
        self.assertEqual(spec.args, ("--source", "local"))
        self.assertNotIn("PYTHONPATH", spec.env)
        self.assertEqual(spec.env["PYTHONIOENCODING"], "utf-8")

    def test_build_mcp_spec_source_fallback_windows_and_posix(self) -> None:
        win = build_mcp_spec(
            wow_root=Path(r"D:\Games\World of Warcraft"),
            allow_writes=True,
            use_installed_binary=False,
            workdir=Path(r"C:\Tools\huck"),
            platform="win32",
        )
        self.assertEqual(win.command, "py")
        self.assertEqual(
            win.args,
            ("-3", "-m", "companion.mcp", "--source", "local", "--wow-root", r"D:\Games\World of Warcraft", "--allow-writes"),
        )
        self.assertEqual(win.env["PYTHONPATH"], r"C:\Tools\huck")

        posix = build_mcp_spec(
            wow_root=DEFAULT_WOW_ROOT,
            use_installed_binary=False,
            executable=Path("/usr/bin/python3.12"),
            workdir=Path("/home/player/huck"),
            platform="linux",
        )
        self.assertEqual(posix.command, "/usr/bin/python3.12")
        self.assertEqual(posix.args, ("-m", "companion.mcp", "--source", "local"))
        self.assertNotIn("--wow-root", posix.args)
        self.assertNotIn("--allow-writes", posix.args)


class AgentRendererAndApplyTests(unittest.TestCase):
    def test_render_all_supported_agents(self) -> None:
        spec = build_mcp_spec(huck_mcp_bin=Path("/usr/local/bin/huck-mcp"), platform="darwin")
        with TemporaryDirectory() as tmp:
            home = Path(tmp)
            for agent in SUPPORTED_AGENTS:
                rendered = render_agent_config(agent, spec, home=home, platform="darwin")
                self.assertEqual(rendered.agent, agent)
                if rendered.format == "json":
                    parsed = json.loads(rendered.content)
                    self.assertEqual(parsed["mcpServers"][SERVER_KEY]["command"], "/usr/local/bin/huck-mcp")
                elif rendered.format == "toml":
                    parsed_toml = tomllib.loads(rendered.content)
                    self.assertEqual(parsed_toml["mcp_servers"][SERVER_KEY]["command"], "/usr/local/bin/huck-mcp")
                    self.assertEqual(parsed_toml["mcp_servers"][SERVER_KEY]["args"], ["--source", "local"])
                elif rendered.format == "cli":
                    self.assertIn("claude mcp add --scope user huck", rendered.content)
                    self.assertIn("/usr/local/bin/huck-mcp", rendered.content)

    def test_render_rejects_unknown_agent(self) -> None:
        spec = build_mcp_spec(huck_mcp_bin=Path("/usr/local/bin/huck-mcp"), platform="darwin")
        with self.assertRaises(ConfigError):
            render_agent_config("unknown-agent", spec)

    def test_apply_json_mcp_config_creates_merges_and_backs_up(self) -> None:
        with TemporaryDirectory() as tmp:
            cfg = Path(tmp) / "Claude" / "claude_desktop_config.json"
            entry = {"command": "huck-mcp", "args": ["--source", "local"]}

            backup1 = apply_json_mcp_config(cfg, SERVER_KEY, entry)
            self.assertIsNone(backup1)
            self.assertEqual(json.loads(cfg.read_text(encoding="utf-8")), {"mcpServers": {"huck": entry}})

            existing = {
                "theme": "dark",
                "mcpServers": {"other": {"command": "other-mcp", "args": []}},
            }
            cfg.write_text(json.dumps(existing, indent=2), encoding="utf-8")

            backup2 = apply_json_mcp_config(cfg, SERVER_KEY, entry)
            self.assertIsNotNone(backup2)
            assert backup2 is not None
            self.assertTrue(backup2.is_file())
            self.assertEqual(json.loads(backup2.read_text(encoding="utf-8")), existing)

            merged = json.loads(cfg.read_text(encoding="utf-8"))
            self.assertEqual(merged["theme"], "dark")
            self.assertIn("other", merged["mcpServers"])
            self.assertEqual(merged["mcpServers"]["huck"], entry)

    def test_apply_json_mcp_config_refuses_corrupt_or_non_object_files(self) -> None:
        with TemporaryDirectory() as tmp:
            bad_json = Path(tmp) / "bad.json"
            bad_json.write_text("{not valid json", encoding="utf-8")
            with self.assertRaises(ConfigError):
                apply_json_mcp_config(bad_json, SERVER_KEY, {"command": "huck-mcp", "args": []})
            self.assertEqual(bad_json.read_text(encoding="utf-8"), "{not valid json")

            list_json = Path(tmp) / "list.json"
            list_json.write_text("[1, 2, 3]", encoding="utf-8")
            with self.assertRaises(ConfigError):
                apply_json_mcp_config(list_json, SERVER_KEY, {"command": "huck-mcp", "args": []})

            bad_servers = Path(tmp) / "bad_servers.json"
            bad_servers.write_text('{"mcpServers": ["not-a-dict"]}', encoding="utf-8")
            with self.assertRaises(ConfigError):
                apply_json_mcp_config(bad_servers, SERVER_KEY, {"command": "huck-mcp", "args": []})


class RunSetupEndToEndTests(unittest.TestCase):
    def test_noninteractive_apply_and_json_output(self) -> None:
        with TemporaryDirectory() as tmp:
            base = Path(tmp)
            wow = base / "World of Warcraft"
            (wow / "_forever_").mkdir(parents=True)
            appdata = base / "AppData"
            installed_calls: list[list[str]] = []

            def fake_install(extra: list[str]) -> int:
                print("Installed. Starts at login: fake.lnk")
                installed_calls.append(extra)
                return 0

            out_lines: list[str] = []
            code = run_setup(
                ["--agent", "claude-desktop", "--apply", "--json"],
                platform="win32",
                home=base,
                appdata=str(appdata),
                localappdata=str(base / "LocalAppData"),
                wow_candidates=[wow],
                huck_mcp_bin=Path(r"C:\Tools\huck-mcp.exe"),
                install_fn=fake_install,
                print_fn=out_lines.append,
                is_tty=False,
            )
            self.assertEqual(code, 0)
            self.assertEqual(installed_calls, [["--wow-root", str(wow)]])
            summary = json.loads("\n".join(out_lines))
            self.assertEqual(summary["agent"], "claude-desktop")
            self.assertTrue(summary["watcherInstalled"])
            self.assertTrue(summary["applied"])
            cfg = appdata / "Claude" / "claude_desktop_config.json"
            self.assertTrue(cfg.is_file())
            self.assertEqual(
                json.loads(cfg.read_text(encoding="utf-8"))["mcpServers"]["huck"]["command"],
                r"C:\Tools\huck-mcp.exe",
            )

    def test_json_mode_multiple_detects_unsupported_apply_and_relative_paths(self) -> None:
        with TemporaryDirectory() as tmp:
            base = Path(tmp)
            wow1 = base / "WoW1"
            wow2 = base / "WoW2"
            (wow1 / "_forever_").mkdir(parents=True)
            (wow2 / "_forever_").mkdir(parents=True)
            out_lines: list[str] = []
            code = run_setup(
                ["--agent", "codex", "--apply", "--json", "--no-install-watcher"],
                platform="win32",
                home=base,
                wow_candidates=[wow1, wow2],
                huck_mcp_bin=Path(r"C:\Tools\huck-mcp.exe"),
                print_fn=out_lines.append,
                is_tty=False,
            )
            self.assertEqual(code, 0)
            summary = json.loads("\n".join(out_lines))
            self.assertEqual(summary["wowRoot"], str(wow1))
            self.assertEqual(len(summary["detectedWowRoots"]), 2)
            self.assertFalse(summary["applied"])
            self.assertIn("--apply is not supported", summary["applyNote"])

            rel_lines: list[str] = []
            rel_code = run_setup(
                ["--agent", "generic", "--wow-root", "rel-wow", "--output", "rel-out", "--json", "--no-install-watcher"],
                platform="linux",
                home=base,
                huck_mcp_bin=Path("/usr/local/bin/huck-mcp"),
                print_fn=rel_lines.append,
                is_tty=False,
            )
            self.assertEqual(rel_code, 0)
            rel_summary = json.loads("\n".join(rel_lines))
            self.assertTrue(Path(rel_summary["wowRoot"]).is_absolute())
            mcp_args = rel_summary["mcpServer"]["args"]
            self.assertTrue(Path(mcp_args[mcp_args.index("--wow-root") + 1]).is_absolute())
            self.assertTrue(Path(mcp_args[mcp_args.index("--output") + 1]).is_absolute())

    def test_macos_fallback_uses_applications_root(self) -> None:
        with TemporaryDirectory() as tmp:
            out_lines: list[str] = []
            code = run_setup(
                ["--agent", "generic", "--json", "--no-install-watcher"],
                platform="darwin",
                home=Path(tmp),
                wow_candidates=[],
                huck_mcp_bin=Path("/usr/local/bin/huck-mcp"),
                print_fn=out_lines.append,
                is_tty=False,
            )
            self.assertEqual(code, 0)
            summary = json.loads("\n".join(out_lines))
            self.assertEqual(summary["wowRoot"], "/Applications/World of Warcraft")
            self.assertIn("/Applications/World of Warcraft", summary["mcpServer"]["args"])

    def test_antigravity_and_windows_store_claude_paths(self) -> None:
        import os

        with TemporaryDirectory() as tmp:
            base = Path(tmp)
            ag = agent_config_path("antigravity", home=base, platform="darwin")
            self.assertEqual(ag, base / ".gemini" / "config" / "mcp_config.json")

            localappdata = base / "LocalAppData"
            (localappdata / "Claude-Data").mkdir(parents=True)
            (localappdata / "Packages" / "Claude_stale").mkdir(parents=True)
            fallback_cfg = agent_config_path(
                "claude-desktop",
                home=base,
                appdata=str(base / "AppData"),
                localappdata=str(localappdata),
                platform="win32",
            )
            self.assertEqual(fallback_cfg, base / "AppData" / "Claude" / "claude_desktop_config.json")

            store_cfg_path = (
                localappdata
                / "Packages"
                / "AnthropicPBC.Claude_pzs8sxrjxfjjc"
                / "LocalCache"
                / "Roaming"
                / "Claude"
                / "claude_desktop_config.json"
            )
            store_cfg_path.parent.mkdir(parents=True)
            store_cfg_path.write_text("{}", encoding="utf-8")
            os.utime(store_cfg_path, (1000, 1000))
            self.assertEqual(
                agent_config_path(
                    "claude-desktop",
                    home=base,
                    appdata=str(base / "AppData"),
                    localappdata=str(localappdata),
                    platform="win32",
                ),
                store_cfg_path,
            )

            pkg_data_cfg = localappdata / "Claude-Data" / "AnthropicPBC.Claude_pzs8sxrjxfjjc" / "claude_desktop_config.json"
            pkg_data_cfg.parent.mkdir(parents=True)
            pkg_data_cfg.write_text("{}", encoding="utf-8")
            os.utime(pkg_data_cfg, (2000, 2000))
            self.assertEqual(
                agent_config_path(
                    "claude-desktop",
                    home=base,
                    appdata=str(base / "AppData"),
                    localappdata=str(localappdata),
                    platform="win32",
                ),
                pkg_data_cfg,
            )

    def test_main_setup_flag_delegates_json(self) -> None:
        import contextlib
        import io

        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            code = companion_main.main(["--setup", "--agent", "generic", "--no-install-watcher", "--json"])
        self.assertEqual(code, 0)
        parsed = json.loads(buf.getvalue())
        self.assertEqual(parsed["agent"], "generic")

    def test_interactive_flow_picks_agent_and_applies(self) -> None:
        with TemporaryDirectory() as tmp:
            base = Path(tmp)
            answers = iter(["3", "y"])
            lines: list[str] = []
            code = run_setup(
                ["--no-install-watcher"],
                platform="darwin",
                home=base,
                wow_candidates=[],
                huck_mcp_bin=Path("/usr/local/bin/huck-mcp"),
                prompt_fn=lambda _msg: next(answers),
                print_fn=lines.append,
                is_tty=True,
            )
            self.assertEqual(code, 0)
            cursor_cfg = base / ".cursor" / "mcp.json"
            self.assertTrue(cursor_cfg.is_file())
            self.assertIn("huck", json.loads(cursor_cfg.read_text(encoding="utf-8"))["mcpServers"])

    def test_main_setup_flag_delegates(self) -> None:
        code = companion_main.main(["--setup", "--agent", "generic", "--no-install-watcher"])
        self.assertEqual(code, 0)


if __name__ == "__main__":
    unittest.main()
