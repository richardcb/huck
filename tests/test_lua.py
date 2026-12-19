from __future__ import annotations

import unittest
from pathlib import Path

from companion.legacy import LEGACY_ADDON_NAME, LEGACY_GLOBAL_NAME
from companion.lua import MAX_DEPTH, LuaParseError, lua_to_jsonable, parse_module_table, parse_savedvariables

FIXTURES = Path(__file__).parent / "fixtures"


def load(name: str) -> dict:
    text = (FIXTURES / name).read_text(encoding="utf-8")
    return lua_to_jsonable(parse_savedvariables(text))


class LuaParserTests(unittest.TestCase):
    def test_valid_v1_reads_player_snapshot(self) -> None:
        db = load("valid-v1.lua")
        latest = db["latest"]
        self.assertEqual(db["schemaVersion"], 1)
        self.assertEqual(latest["character"]["name"], "Richard")
        self.assertEqual(latest["character"]["realm"], "Everlook")
        self.assertEqual(latest["trigger"], "logout")
        self.assertEqual(latest["equipment"][0]["itemId"], 11111)
        self.assertIn("|Hitem:11111", latest["equipment"][0]["link"])
        self.assertEqual(latest["bags"]["items"][0]["count"], 20)
        self.assertEqual(latest["bank"]["purchasedTabIDs"], [6])
        self.assertNotIn("lastError", db)

    def test_explicit_numeric_keys_become_lists(self) -> None:
        db = load("explicit-keys.lua")
        self.assertEqual(db["latest"]["equipment"][0]["slotName"], "HEADSLOT")
        self.assertEqual(db["history"][0]["trigger"], "slash")

    def test_sparse_integer_keys_become_lists(self) -> None:
        db = load("sparse-equipment.lua")
        latest = db["latest"]
        self.assertIsInstance(latest["equipment"], list)
        self.assertEqual(len(latest["equipment"]), 2)
        self.assertEqual(latest["equipment"][0]["slot"], 1)
        self.assertEqual(latest["equipment"][1]["slot"], 16)
        self.assertEqual(latest["bags"]["items"][1]["count"], 5)
        self.assertEqual(latest["prices"]["items"][0]["itemId"], 2589)
        self.assertEqual(latest["prices"]["items"][1]["itemId"], 11111)
        self.assertEqual(len(latest["prices"]["items"]), 4)
        self.assertIsInstance(latest["wealth"]["equipment"], dict)
        self.assertEqual(latest["wealth"]["equipment"]["boundCount"], 2)
        self.assertEqual(db["history"][0]["trigger"], "reload")

    def test_partial_write_fails(self) -> None:
        text = (FIXTURES / "partial-write.lua").read_text(encoding="utf-8")
        with self.assertRaises(LuaParseError):
            parse_savedvariables(text)

    def test_wrong_global_fails(self) -> None:
        text = (FIXTURES / "wrong-global.lua").read_text(encoding="utf-8")
        with self.assertRaises(LuaParseError) as ctx:
            parse_savedvariables(text)
        self.assertIn("HuckDB", str(ctx.exception))

    def test_bom_and_crlf_are_accepted(self) -> None:
        raw = (FIXTURES / "valid-v1.lua").read_text(encoding="utf-8")
        text = "\ufeff" + raw.replace("\n", "\r\n")
        db = lua_to_jsonable(parse_savedvariables(text))
        self.assertEqual(db["latest"]["addon"], "Huck")

    def test_does_not_execute_lua(self) -> None:
        text = 'HuckDB = os.execute("true")\n'
        with self.assertRaises(LuaParseError):
            parse_savedvariables(text)

    def test_identifier_keys(self) -> None:
        text = "HuckDB = { schemaVersion = 1, latest = nil, history = {} }\n"
        db = lua_to_jsonable(parse_savedvariables(text))
        self.assertEqual(db["schemaVersion"], 1)
        self.assertNotIn("latest", db)

    def test_legacy_global_parses_when_named(self) -> None:
        text = (FIXTURES / "legacy-forevercompanion.lua").read_text(encoding="utf-8")
        db = lua_to_jsonable(parse_savedvariables(text, global_name=LEGACY_GLOBAL_NAME))
        self.assertEqual(db["latest"]["addon"], LEGACY_ADDON_NAME)


class ModuleTableParserTests(unittest.TestCase):
    def test_parses_standard_module_wrapper_and_control_bytes(self) -> None:
        text = """\ufeff-- Synthetic module fixture
local _, ItemTree = ...
if type(ItemTree) ~= "table" or type(ItemTree.Data) ~= "table" then
  ItemTree = rawget(_G, "ItemTree") or ItemTree
end
local Data = ItemTree.Data or {}
ItemTree.Data = Data
Data.modules = Data.modules or {}
Data.modules["SyntheticItems"] = function()
  return {
    packed = 1,
    legend = { { "n", "s" }, { "sp", "n" } },
    [9001] = "Test Ore\\03112\\030\\029\\028",
  }
end
"""
        name, table = parse_module_table(text)
        self.assertEqual(name, "SyntheticItems")
        self.assertEqual(table["packed"], 1)
        self.assertEqual(table[9001], "Test Ore\x1f12\x1e\x1d\x1c")

    def test_parses_meta_assignment_wrapper(self) -> None:
        text = """
local _, ItemTree = ...
local Data = ItemTree.Data or {}
ItemTree.Data = Data
Data.modules = Data.modules or {}
Data.Meta = {
  build = "1.60.1.99999",
  baseline = "1.15.9.99999",
  generatedAt = "2026-12-01T00:00:00Z",
  counts = { items = 4 },
}
"""
        name, table = parse_module_table(text)
        self.assertIsNone(name)
        self.assertEqual(table["build"], "1.60.1.99999")
        self.assertEqual(table["counts"]["items"], 4)

    def test_parses_chunked_player_sources_builder(self) -> None:
        text = """
local _, ItemTree = ...
local Data = ItemTree.Data or {}
ItemTree.Data = Data
Data.modules = Data.modules or {}
Data.modules["PlayerSources"] = function(step)
  local m = { meta = { schema = 3 } }
  if step then step() end
  m.q = { [101] = { t = "Synthetic Quest", n = { 9001, 4 } } }
  if step then step() end
  for k, v in pairs({ [102] = { t = "Second Quest", r = { 9002 } } }) do m.q[k] = v end
  m.r = { [9001] = { { 1, 1, 5001, 7 } } }
  for k, v in pairs({ [9002] = { { 2, 2, 6001, 3 } } }) do m.r[k] = v end
  return m
end
"""
        name, table = parse_module_table(text)
        self.assertEqual(name, "PlayerSources")
        self.assertEqual(table["meta"]["schema"], 3)
        self.assertEqual(table["q"][101]["t"], "Synthetic Quest")
        self.assertEqual(table["q"][102]["t"], "Second Quest")
        self.assertEqual(table["r"][9001][1][3], 5001)
        self.assertEqual(table["r"][9002][1][3], 6001)

    def test_rejects_unexpected_executable_lua(self) -> None:
        cases = [
            'os.execute("rm -rf /")\nData.Meta = {}\n',
            'Data.modules["Bad"] = function()\n  print("nope")\n  return {}\nend\n',
            'Data.modules["Bad"] = function(step)\n  local m = {}\n  step()\n  return m\nend\n',
            'Data.modules["Bad"] = function(step)\n  local m = {}\n  if other then other() end\n  return m\nend\n',
            'Data.modules["Bad"] = function(step)\n  local m = {}\n  for k, v in pairs({ [1] = 2 }) do m.missing[k] = v end\n  return m\nend\n',
            'Data.Meta = {} os.exit(1)\n',
            'Data.Other = {}\n',
            'Data.modules["Bad"] = function(extra) return {} end\n',
        ]
        for bad in cases:
            with self.subTest(bad=bad):
                with self.assertRaises(LuaParseError):
                    parse_module_table(bad)

    def test_module_parser_enforces_max_depth(self) -> None:
        nested = "{" * (MAX_DEPTH + 3) + "}" * (MAX_DEPTH + 3)
        with self.assertRaises(LuaParseError):
            parse_module_table(f"Data.Meta = {nested}\n")


if __name__ == "__main__":
    unittest.main()
