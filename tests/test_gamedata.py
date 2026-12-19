from __future__ import annotations

import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from companion.gamedata import (
    FIELD_SEP,
    MAX_RECIPE_LINKS,
    MAX_SOURCES_PER_TIER,
    RECORD_SEP,
    ROW_SEP,
    TOKEN_SEP,
    GameDataError,
    GameDataStore,
    decode_base91,
    decode_boss_loot,
    decode_boss_loot_index_records,
    encode_base91,
    parse_quest_xp,
    unpack_row,
    unpack_rows,
    unzigzag,
)


def _mod(name: str, body: str) -> str:
    return (
        "local _, ItemTree = ...\n"
        "local Data = ItemTree.Data or {}\n"
        "ItemTree.Data = Data\n"
        "Data.modules = Data.modules or {}\n"
        f'Data.modules["{name}"] = function()\n'
        f"  return {body}\n"
        "end\n"
    )


def write_synthetic_itemtree(wow_root: Path) -> None:
    """Create tiny synthetic ItemTree and ItemTree_Data Lua modules under wow_root."""
    it_gen = wow_root / "_forever_" / "Interface" / "AddOns" / "ItemTree" / "Data" / "generated"
    data_gen = wow_root / "_forever_" / "Interface" / "AddOns" / "ItemTree_Data" / "Data" / "generated"
    it_gen.mkdir(parents=True, exist_ok=True)
    data_gen.mkdir(parents=True, exist_ok=True)

    (it_gen / "Meta.lua").write_text(
        (
            "local _, ItemTree = ...\n"
            "local Data = ItemTree.Data or {}\n"
            "ItemTree.Data = Data\n"
            "Data.modules = Data.modules or {}\n"
            "Data.Meta = {\n"
            '  build = "1.60.1.99999",\n'
            '  baseline = "1.15.9.99999",\n'
            '  generatedAt = "2026-12-01T00:00:00Z",\n'
            "  counts = { items = 3, creatures = 2 },\n"
            "}\n"
        ),
        encoding="utf-8",
    )

    (it_gen / "Diff.lua").write_text(
        _mod(
            "Diff",
            (
                "{"
                'build="1.60.1.99999",'
                'baseline="1.15.9.99999",'
                "items={new={9102},changed={[9101]=true},changedMinor={},absent={},hidden={},sod={}}"
                "}"
            ),
        ),
        encoding="utf-8",
    )

    (it_gen / "QuestRewards.lua").write_text(
        _mod("QuestRewards", "{[501]={{9102},{9103}}}"),
        encoding="utf-8",
    )

    (it_gen / "Uses.lua").write_text(
        _mod("Uses", "{[9101]={r={8001}},[9102]={p={8001}}}"),
        encoding="utf-8",
    )

    # Index maps synthetic item IDs to classes: 9101 -> class 7, 9102 -> class 4, 9103 -> class 0, 2589 -> class 7.
    (data_gen / "Index.lua").write_text(
        _mod("Index", "{[2589]=7,[9101]=7,[9102]=4,[9103]=0}"),
        encoding="utf-8",
    )

    (data_gen / "Names.lua").write_text(
        _mod(
            "Names",
            (
                "{"
                "ids={2589,9101,9102,9103},"
                'names={"Synthetic Linen","Synthetic Herb","Synthetic Helm","Synthetic Potion"},'
                "q={1,1,2,1},"
                "c={7,7,4,0},"
                "era={}"
                "}"
            ),
        ),
        encoding="utf-8",
    )

    # Class 7 shard: synthetic trade goods (item 2589 matches test_mcp snapshot linen ID, item 9101 is herb)
    (data_gen / "Items_7.lua").write_text(
        _mod(
            "Items_7",
            (
                "{"
                "packed=1,"
                'legend={{"n","s"},{"q","n"},{"c","n"},{"sc","n"},{"il","n"},{"rl","n"},{"sp","n"},{"bp","n"},{"st","n"},{"b","n"},{"xd","b"}},'
                '[2589]="Synthetic Linen\\0311\\0317\\0315\\0315\\0310\\03113\\03152\\03120\\0310\\0310",'
                '[9101]="Synthetic Herb\\0311\\0317\\0316\\03110\\0310\\03125\\031100\\03120\\0310\\0310"'
                "}"
            ),
        ),
        encoding="utf-8",
    )

    # Class 4 shard: synthetic armour with xd=1 (cannot be disenchanted)
    (data_gen / "Items_4.lua").write_text(
        _mod(
            "Items_4",
            (
                "{"
                "packed=1,"
                'legend={{"n","s"},{"q","n"},{"c","n"},{"sc","n"},{"il","n"},{"rl","n"},{"sp","n"},{"bp","n"},{"st","n"},{"b","n"},{"xd","b"}},'
                '[9102]="Synthetic Helm\\0312\\0314\\0311\\03120\\03115\\031250\\0311000\\0311\\0311\\0311"'
                "}"
            ),
        ),
        encoding="utf-8",
    )

    # Class 0 shard: synthetic consumable
    (data_gen / "Items_0.lua").write_text(
        _mod(
            "Items_0",
            (
                "{"
                "packed=1,"
                'legend={{"n","s"},{"q","n"},{"c","n"},{"sc","n"},{"il","n"},{"rl","n"},{"sp","n"},{"bp","n"},{"st","n"},{"b","n"}},'
                '[9103]="Synthetic Potion\\0311\\0310\\0311\\03110\\0315\\03115\\03160\\0315\\0310"'
                "}"
            ),
        ),
        encoding="utf-8",
    )

    (data_gen / "DiffChanges.lua").write_text(
        _mod(
            "DiffChanges",
            (
                "{"
                "packed=1,"
                'legend={{1,"s"},{2,"v"},{3,"v"}},'
                'items={changed={[9101]="sell_price\\03120\\03125"}}'
                "}"
            ),
        ),
        encoding="utf-8",
    )

    (data_gen / "Supplies.lua").write_text(
        _mod(
            "Supplies",
            "{crates={[9103]={l=15,b={{9101,5,501}}}}}",
        ),
        encoding="utf-8",
    )

    (data_gen / "ForeverVendors.lua").write_text(
        _mod(
            "ForeverVendors",
            (
                "{"
                "i={[2589]={4001},[9101]={4001}},"
                's={[1]="Merchant Ada"},'
                "v={[4001]={a=1429,m=1429,x=42.5,y=65.0,n=1}}"
                "}"
            ),
        ),
        encoding="utf-8",
    )

    (data_gen / "Skills.lua").write_text(
        _mod("Skills", '{[171]={cat=11,n="Alchemy"}}'),
        encoding="utf-8",
    )

    (data_gen / "RecipeIndex.lua").write_text(
        _mod("RecipeIndex", "{[8001]=171}"),
        encoding="utf-8",
    )

    (data_gen / "Recipes_171.lua").write_text(
        _mod("Recipes_171", '{[8001]={n="Synthetic Brew",r=25,o=9102,re={{9101,2}}}}'),
        encoding="utf-8",
    )

    (data_gen / "QuestStarts.lua").write_text(
        _mod("QuestStarts", "{[9101]={501}}"),
        encoding="utf-8",
    )

    (data_gen / "QuestXP.lua").write_text(
        _mod("QuestXP", '{v=1,x=";501:450:12;502:900:20:950;"}'),
        encoding="utf-8",
    )

    (data_gen / "StaleAfter.lua").write_text(
        _mod("StaleAfter", "{[9101]={k=1,l=18,q={501}}}"),
        encoding="utf-8",
    )

    (data_gen / "QuestsPredicted.lua").write_text(
        _mod(
            "QuestsPredicted",
            (
                "{"
                'facts={[502]="20 16 1 1429 1200 900 0"},'
                'objectives={[502]="3 9103 6"},'
                'rewards={[502]="9102"},'
                "choices={}"
                "}"
            ),
        ),
        encoding="utf-8",
    )

    (data_gen / "Creatures.lua").write_text(
        _mod(
            "Creatures",
            (
                "{"
                's={[1]="Merchant Ada",[2]="Trade Goods",[3]="Elwynn Forest",[4]="Boss Bruiser"},'
                "c={[4001]={n=1,ti=2,k=0,tz=3,lo=15,hi=15,sp={1429,425,650}},[4002]={n=4,k=3,lo=22,hi=24}}"
                "}"
            ),
        ),
        encoding="utf-8",
    )

    (data_gen / "EraPlaces.lua").write_text(
        _mod("EraPlaces", '{z={[1429]="Elwynn Forest"}}'),
        encoding="utf-8",
    )

    # Synthetic 5-byte BossLoot record for boss 4002 dropping item 9101 at 25.0% (250) and 9102 quest-only at 10.0% (2048+100)
    boss_packed = (
        encode_base91(9101, 3)
        + encode_base91(250, 2)
        + encode_base91(9102, 3)
        + encode_base91(2048 + 100, 2)
    )
    (data_gen / "BossLoot.lua").write_text(
        _mod("BossLoot", f'{{v=2,c={{[4002]="{boss_packed}"}},o={{}}}}'),
        encoding="utf-8",
    )

    rc_packed = (
        encode_base91(9101, 3)
        + encode_base91(250, 2)
        + encode_base91(1, 1)
        + encode_base91(10, 2)
    )
    (data_gen / "BossLootIndex.lua").write_text(
        _mod(
            "BossLootIndex",
            (
                "{"
                "v=1,"
                's={[1]="Boss Bruiser",[2]="Synthetic Cave"},'
                "p={[1]={n=2,k=1,lo=20,hi=25}},"
                f'b={{[1]={{c={{4002}},n=1,d=1,lo=22,hi=24,rc="{rc_packed}"}}}}'
                "}"
            ),
        ),
        encoding="utf-8",
    )

    # RecordedSources: d widths [3, 3, 2] -> npcId=4002, rate=1500 (15.0%), kills=20
    rec_packed = encode_base91(4002, 3) + encode_base91(1500, 3) + encode_base91(20, 2)
    (data_gen / "RecordedSources.lua").write_text(
        _mod(
            "RecordedSources",
            (
                "{"
                "v=1,"
                'b="1.60.1.99999",'
                "legend={d={3,3,2},s={3,4},n={1,1,2}},"
                f'd={{[9101]="{rec_packed}"}},'
                "s={},n={}"
                "}"
            ),
        ),
        encoding="utf-8",
    )

    # OpenSources: item 9101 dropped by npc 4002
    open_packed = "d" + encode_base91(4002, 3)
    (data_gen / "OpenSources.lua").write_text(
        _mod(
            "OpenSources",
            (
                "{"
                "v=1,"
                "legend={xy=2,i={d=3,v=3},n={z=3},o={z=3},q={l=2}},"
                "signed={},"
                f'i={{[9101]="{open_packed}"}},'
                "n={},o={},q={}"
                "}"
            ),
        ),
        encoding="utf-8",
    )

    # PlayerSources chunked builder shape
    (data_gen / "PlayerSources.lua").write_text(
        (
            "local _, ItemTree = ...\n"
            "local Data = ItemTree.Data or {}\n"
            "ItemTree.Data = Data\n"
            "Data.modules = Data.modules or {}\n"
            'Data.modules["PlayerSources"] = function(step)\n'
            "  local m = { meta = { schema = 3 } }\n"
            "  if step then step() end\n"
            '  m.q = { [501] = { t = "Gather Synthetic Herbs", n = { 9101, 4 }, r = { 9102 } } }\n'
            "  if step then step() end\n"
            '  for k, v in pairs({ [502] = { t = "Brew Synthetic Potion" } }) do m.q[k] = v end\n'
            "  m.r = { [9101] = { { 1, 1, 4002, 9 } } }\n"
            "  m.v = {}\n"
            "  return m\n"
            "end\n"
        ),
        encoding="utf-8",
    )

    (data_gen / "GuessSources.lua").write_text(
        _mod("GuessSources", '{m={[9101]="speculative"},s={}}'),
        encoding="utf-8",
    )

    (data_gen / "Disenchant.lua").write_text(
        _mod(
            "Disenchant",
            "{predicted=true,bands={{c=4,q=2,min=16,max=20,out={{9101,0.75,1,2}}}}}",
        ),
        encoding="utf-8",
    )


class DecoderTests(unittest.TestCase):
    def test_unpack_row_decodes_all_six_legend_types_dynamically(self) -> None:
        # Legend drives field positions dynamically (order changed on purpose).
        legend = [
            ("flag", "b"),
            ("count", "n"),
            ("empty_str", "s"),
            ("nested", "t"),
            ("single", "v"),
            ("subrows", "r"),
            ("omitted", "n"),
            ("label", "s"),
        ]
        nested_tok = TOKEN_SEP.join(["{", "1", "'alpha", "}", "42"])
        subrows_raw = ROW_SEP.join(
            [
                RECORD_SEP.join(["a", "10"]),
                RECORD_SEP.join(["b", "20"]),
            ]
        )
        raw = FIELD_SEP.join(
            [
                "1",
                "3.5",
                TOKEN_SEP,
                nested_tok,
                "'sole",
                subrows_raw,
                "",
                "Hello",
            ]
        )
        row = unpack_row(raw, legend)
        self.assertIs(row["flag"], True)
        self.assertEqual(row["count"], 3.5)
        self.assertEqual(row["empty_str"], "")
        self.assertEqual(row["nested"], [[1, "alpha"], 42])
        self.assertEqual(row["single"], "sole")
        self.assertEqual(row["subrows"], [["a", "10"], ["b", "20"]])
        self.assertNotIn("omitted", row)
        self.assertEqual(row["label"], "Hello")

        # Sub-legend r decoding (3-tuple) and unpack_rows on ROW_SEP.
        sub_legend = [("q", "n"), ("n", "n")]
        nested_r = unpack_row(
            f"1{RECORD_SEP}2{TOKEN_SEP}3{RECORD_SEP}4",
            [("m", "r", sub_legend)],
        )
        self.assertEqual(nested_r["m"], [{"q": 1, "n": 2}, {"q": 3, "n": 4}])
        multi = unpack_rows(
            f"sp{FIELD_SEP}10{FIELD_SEP}20{ROW_SEP}bp{FIELD_SEP}40{FIELD_SEP}80",
            [(1, "s"), (2, "v"), (3, "v")],
        )
        self.assertEqual(multi, [{1: "sp", 2: 10, 3: 20}, {1: "bp", 2: 40, 3: 80}])

    def test_base91_round_trips_across_backslash_gap_and_unzigzag(self) -> None:
        # Digits 55, 56 (ASCII 91 '['), 57 (ASCII 93 ']', skipping 92 '\'), 58, and max 90 ('~').
        for value in (0, 1, 55, 56, 57, 58, 90, 91, 56 * 91 + 57, 91**3 - 1):
            encoded = encode_base91(value, 3)
            self.assertNotIn("\\", encoded)
            self.assertEqual(decode_base91(encoded, 0, 3), value)

        # Direct boundary characters around ASCII 92 (\).
        self.assertEqual(decode_base91("[", 0, 1), 56)
        self.assertEqual(decode_base91("]", 0, 1), 57)
        with self.assertRaises(ValueError):
            decode_base91("\\", 0, 1)
        with self.assertRaises(ValueError):
            decode_base91("#", 1, 1)

        # Signed zigzag decoding.
        self.assertEqual([unzigzag(i) for i in range(7)], [0, -1, 1, -2, 2, -3, 3])
        with self.assertRaises(ValueError):
            unzigzag(-1)

        # 5-byte BossLoot and 8-byte BossLootIndex decoding.
        boss5 = encode_base91(9101, 3) + encode_base91(125, 2) + encode_base91(9102, 3) + encode_base91(2048 + 50, 2)
        decoded5 = decode_boss_loot(boss5)
        self.assertEqual(
            decoded5,
            [
                {"itemId": 9101, "dropPercent": 12.5, "questOnly": False, "provenance": "era"},
                {"itemId": 9102, "dropPercent": 5.0, "questOnly": True, "provenance": "era"},
            ],
        )
        boss8 = (
            encode_base91(9102, 3)
            + encode_base91(333, 2)
            + encode_base91(4, 1)
            + encode_base91(55, 2)
        )
        self.assertEqual(
            decode_boss_loot_index_records(boss8),
            [
                {
                    "itemId": 9102,
                    "dropPercent": 33.3,
                    "questOnly": False,
                    "typeCode": 4,
                    "itemLevel": 55,
                    "provenance": "era",
                }
            ],
        )

    def test_parse_quest_xp_handles_three_and_four_fields_and_blanks(self) -> None:
        parsed = parse_quest_xp(";;6:170:1;;8:40:2:45;bad:row;9:0:1;10:250:5:250;;")
        self.assertEqual(
            parsed,
            {
                6: {"xp": 170, "level": 1},
                8: {"xp": 40, "level": 2, "alt": 45},
                10: {"xp": 250, "level": 5},
            },
        )


class GameDataStoreTests(unittest.TestCase):
    def test_lazy_shard_loading_meta_provenance_and_guess_opt_in(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_synthetic_itemtree(root)
            store = GameDataStore(root)

            res = store.find_item(item_id=9101, include_sources=True)
            self.assertEqual(res["meta"]["build"], "1.60.1.99999")
            self.assertEqual(res["meta"]["baseline"], "1.15.9.99999")
            self.assertEqual(res["meta"]["generated"], "2026-12-01T00:00:00Z")
            self.assertEqual(res["meta"]["counts"], {"items": 3, "creatures": 2})

            # Only Items_7 should be loaded; Items_4 and Items_0 must stay unloaded.
            self.assertIn("ItemTree_Data:Items_7", store.loaded_modules)
            self.assertNotIn("ItemTree_Data:Items_4", store.loaded_modules)
            self.assertNotIn("ItemTree_Data:Items_0", store.loaded_modules)

            item = res["items"][0]
            self.assertEqual(item["name"], "Synthetic Herb")
            self.assertFalse(item["noDisenchant"])
            self.assertEqual(item["provenance"], "mined")
            self.assertEqual(item["diff"]["status"], ["changed"])
            self.assertEqual(item["diff"]["changes"][0]["field"], "sell_price")
            self.assertEqual(item["recipes"]["reagentFor"][0]["spellId"], 8001)
            self.assertEqual(item["supplies"][0]["crateItemId"], 9103)
            self.assertEqual(item["vendorCount"], 1)
            self.assertEqual(item["quests"]["starts"][0]["questId"], 501)
            self.assertEqual(item["quests"]["neededBy"][0]["provenance"], "player")

            source_tiers = {src["provenance"] for src in item["sources"]}
            self.assertEqual(source_tiers, {"player", "recorded", "era", "predicted"})
            self.assertNotIn("guess", source_tiers)

            # Opt-in include_guesses surfaces GuessSources with provenance="guess".
            with_guesses = store.find_item(item_id=9101, include_sources=True, include_guesses=True)
            guess_tiers = {src["provenance"] for src in with_guesses["items"][0]["sources"]}
            self.assertIn("guess", guess_tiers)

            # Disenchant entries always carry predicted=True.
            bands = store.disenchant_bands()
            self.assertEqual(len(bands), 1)
            self.assertIs(bands[0]["predicted"], True)
            self.assertEqual(bands[0]["provenance"], "predicted")

            # Item 9102 sets noDisenchant=True and loads Items_4 only now.
            helm = store.find_item(item_id=9102)["items"][0]
            self.assertIs(helm["noDisenchant"], True)
            self.assertIn("ItemTree_Data:Items_4", store.loaded_modules)

    def test_find_npc_and_find_quest_preserve_provenance(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_synthetic_itemtree(root)
            store = GameDataStore(root)

            vendor = store.find_npc(query="ada", zone="elwynn")
            self.assertEqual(vendor["total"], 1)
            npc = vendor["npcs"][0]
            self.assertEqual(npc["npcId"], 4001)
            self.assertTrue(npc["isVendor"])
            self.assertEqual(npc["provenance"], "mined")
            self.assertEqual({row["itemId"] for row in npc["vendorInventory"]}, {2589, 9101})

            boss = store.find_npc(npc_id=4002)["npcs"][0]
            self.assertEqual(len(boss["bossLoot"]), 2)
            self.assertTrue(all(row["provenance"] == "era" for row in boss["bossLoot"]))

            q1 = store.find_quest(quest_id=501)["quests"][0]
            self.assertEqual(q1["title"], "Gather Synthetic Herbs")
            self.assertEqual(q1["xp"], {"xp": 450, "level": 12, "provenance": "mined"})
            self.assertEqual(q1["requiredItems"][0]["provenance"], "player")
            self.assertEqual(q1["startedByItems"][0]["itemId"], 9101)
            self.assertEqual(q1["staleAfter"][0]["level"], 18)

            by_item = store.find_quest(item_id=9103)["quests"]
            self.assertEqual([q["questId"] for q in by_item], [501, 502])
            q2 = by_item[1]
            self.assertEqual(q2["questId"], 502)
            self.assertEqual(q2["xp"]["alt"], 950)
            self.assertEqual(q2["requiredItems"][0]["provenance"], "predicted")

    def test_missing_addon_raises_structured_error_without_machine_paths(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            store = GameDataStore(root)
            with self.assertRaises(GameDataError) as ctx:
                store.find_item(item_id=9101)
            self.assertEqual(ctx.exception.code, "addon_not_installed")
            self.assertNotIn(str(root), ctx.exception.reason)

    def test_path_containment_rejects_symlink_escape(self) -> None:
        with TemporaryDirectory() as tmp:
            base = Path(tmp)
            root = base / "wow"
            outside = base / "outside"
            outside.mkdir()
            secret = outside / "Index.lua"
            secret.write_text(_mod("Index", "{[1]=1}"), encoding="utf-8")

            # Case 1: entire ItemTree_Data symlinked outside AddOns.
            addons = root / "_forever_" / "Interface" / "AddOns"
            (addons / "ItemTree" / "Data" / "generated").mkdir(parents=True)
            (addons / "ItemTree" / "Data" / "generated" / "Meta.lua").write_text(
                'Data.Meta = { build = "1.60.1" }\n', encoding="utf-8"
            )
            (addons / "ItemTree_Data").symlink_to(outside, target_is_directory=True)

            store = GameDataStore(root)
            with self.assertRaises(GameDataError) as ctx:
                store.find_item(item_id=1)
            self.assertEqual(ctx.exception.code, "invalid_path")
            self.assertNotIn(str(base), ctx.exception.reason)

            # Case 2: real ItemTree_Data directory, but Index.lua is a symlink escaping AddOns.
            (addons / "ItemTree_Data").unlink()
            gen = addons / "ItemTree_Data" / "Data" / "generated"
            gen.mkdir(parents=True)
            (gen / "Index.lua").symlink_to(secret)

            store2 = GameDataStore(root)
            with self.assertRaises(GameDataError) as ctx2:
                store2.find_item(item_id=1)
            self.assertEqual(ctx2.exception.code, "invalid_path")
            self.assertNotIn(str(base), ctx2.exception.reason)

    def test_diff_includes_new_undiscovered_flag(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_synthetic_itemtree(root)
            it_gen = root / "_forever_" / "Interface" / "AddOns" / "ItemTree" / "Data" / "generated"
            (it_gen / "Diff.lua").write_text(
                _mod(
                    "Diff",
                    (
                        "{"
                        'build="1.60.1.99999",'
                        'baseline="1.15.9.99999",'
                        "items={new={9102},newUndiscovered={9103,9999},changed={[9101]=true}}"
                        "}"
                    ),
                ),
                encoding="utf-8",
            )
            (it_gen / "Undiscovered.lua").write_text(
                _mod("Undiscovered", "{[9999]={c=4,sc=2,i=1000,it=8,u=1}}"),
                encoding="utf-8",
            )
            store = GameDataStore(root)
            item = store.find_item(item_id=9103)["items"][0]
            self.assertIn("newUndiscovered", item["diff"]["status"])
            self.assertFalse(item["diff"]["changesTruncated"])

            # Undiscovered.lua-only item (absent from Index.lua and Names.lua) resolves with newUndiscovered.
            undisc = store.find_item(item_id=9999)["items"][0]
            self.assertEqual(undisc["classId"], 4)
            self.assertEqual(undisc["subclassId"], 2)
            self.assertIn("newUndiscovered", undisc["diff"]["status"])

    def test_boss_loot_index_decodes_cl_alongside_rc_and_boss_loot(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_synthetic_itemtree(root)
            data_gen = root / "_forever_" / "Interface" / "AddOns" / "ItemTree_Data" / "Data" / "generated"
            # Item 9103 lives only in BossLootIndex.b[].cl (community loot), while 9101 is in BossLoot.c and rc.
            cl_packed = (
                encode_base91(9103, 3)
                + encode_base91(185, 2)
                + encode_base91(2, 1)
                + encode_base91(25, 2)
            )
            rc_packed = (
                encode_base91(9101, 3)
                + encode_base91(250, 2)
                + encode_base91(1, 1)
                + encode_base91(10, 2)
            )
            (data_gen / "BossLootIndex.lua").write_text(
                _mod(
                    "BossLootIndex",
                    (
                        "{"
                        "v=1,"
                        's={[1]="Boss Bruiser",[2]="Synthetic Cave"},'
                        "p={[1]={n=2,k=1,lo=20,hi=25}},"
                        f'b={{[1]={{c={{4002}},n=1,d=1,lo=22,hi=24,cl="{cl_packed}",rc="{rc_packed}"}}}}'
                        "}"
                    ),
                ),
                encoding="utf-8",
            )
            store = GameDataStore(root)

            # find_npc surfaces 9101, 9102 (from BossLoot.c) AND 9103 (from BossLootIndex cl) without duplicates.
            boss = store.find_npc(npc_id=4002)["npcs"][0]
            loot_ids = [row["itemId"] for row in boss["bossLoot"]]
            self.assertEqual(loot_ids, [9101, 9102, 9103])
            self.assertEqual(boss["bossLootTotal"], 3)
            self.assertFalse(boss["bossLootTruncated"])
            cl_row = boss["bossLoot"][2]
            self.assertEqual(cl_row["dropPercent"], 18.5)
            self.assertEqual(cl_row["provenance"], "era")

            # find_item also surfaces the cl boss drop under Era sources.
            item = store.find_item(item_id=9103, include_sources=True)["items"][0]
            era_sources = [src for src in item["sources"] if src["provenance"] == "era"]
            self.assertEqual(len(era_sources), 1)
            self.assertEqual(era_sources[0]["kind"], "boss_drop")
            self.assertEqual(era_sources[0]["sourceId"], 4002)
            self.assertEqual(era_sources[0]["dropPercent"], 18.5)

    def test_item_links_report_totals_and_truncation_honestly(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_synthetic_itemtree(root)
            it_gen = root / "_forever_" / "Interface" / "AddOns" / "ItemTree" / "Data" / "generated"
            data_gen = root / "_forever_" / "Interface" / "AddOns" / "ItemTree_Data" / "Data" / "generated"

            # 18 recipes using item 9101 as reagent and 2 crafting it (tests both truncated=True and truncated=False).
            reagent_spells = list(range(8101, 8119))
            crafted_spells = [8201, 8202]
            (it_gen / "Uses.lua").write_text(
                _mod(
                    "Uses",
                    f"{{[9101]={{p={{{','.join(map(str, crafted_spells))}}},r={{{','.join(map(str, reagent_spells))}}}}}}}",
                ),
                encoding="utf-8",
            )
            all_spells = reagent_spells + crafted_spells
            (data_gen / "RecipeIndex.lua").write_text(
                _mod("RecipeIndex", "{" + ",".join(f"[{sid}]=171" for sid in all_spells) + "}"),
                encoding="utf-8",
            )
            (data_gen / "Recipes_171.lua").write_text(
                _mod(
                    "Recipes_171",
                    "{"
                    + ",".join(f'[{sid}]={{n="Recipe {sid}",r=10,o=9102,re={{{{9101,1}}}}}}' for sid in all_spells)
                    + "}",
                ),
                encoding="utf-8",
            )

            # 19 quests rewarding item 9101 and 17 quests requiring item 9101.
            (it_gen / "QuestRewards.lua").write_text(
                _mod("QuestRewards", "{" + ",".join(f"[{qid}]={{{{9101}},{{}}}}" for qid in range(601, 620)) + "}"),
                encoding="utf-8",
            )
            player_q = ",".join(f'[{qid}]={{t="Quest {qid}",n={{9101,2}}}}' for qid in range(701, 718))
            # 18 player drop rows for item 9101 (> MAX_SOURCES_PER_TIER).
            player_r = ",".join(f"{{1,1,{5000 + i},3}}" for i in range(18))
            (data_gen / "PlayerSources.lua").write_text(
                (
                    "local _, ItemTree = ...\n"
                    "local Data = ItemTree.Data or {}\n"
                    "ItemTree.Data = Data\n"
                    "Data.modules = Data.modules or {}\n"
                    'Data.modules["PlayerSources"] = function(step)\n'
                    "  local m = { meta = { schema = 3 } }\n"
                    "  if step then step() end\n"
                    f"  m.q = {{{player_q}}}\n"
                    f"  m.r = {{[9101]={{{player_r}}}}}\n"
                    "  m.v = {}\n"
                    "  return m\n"
                    "end\n"
                ),
                encoding="utf-8",
            )

            store = GameDataStore(root)
            item = store.find_item(item_id=9101, include_sources=True)["items"][0]

            # Recipes: craftedBy within cap (2), reagentFor truncated (18 -> 15).
            self.assertEqual(len(item["recipes"]["craftedBy"]), 2)
            self.assertEqual(item["recipes"]["craftedByTotal"], 2)
            self.assertFalse(item["recipes"]["craftedByTruncated"])
            self.assertEqual(len(item["recipes"]["reagentFor"]), MAX_RECIPE_LINKS)
            self.assertEqual(item["recipes"]["reagentForTotal"], 18)
            self.assertTrue(item["recipes"]["reagentForTruncated"])

            # Quests: starts within cap (1), rewardsFrom truncated (19 -> 15), neededBy truncated (17 -> 15).
            self.assertEqual(item["quests"]["startsTotal"], 1)
            self.assertFalse(item["quests"]["startsTruncated"])
            self.assertEqual(len(item["quests"]["rewardsFrom"]), MAX_RECIPE_LINKS)
            self.assertEqual(item["quests"]["rewardsFromTotal"], 19)
            self.assertTrue(item["quests"]["rewardsFromTruncated"])
            self.assertEqual(len(item["quests"]["neededBy"]), MAX_RECIPE_LINKS)
            self.assertEqual(item["quests"]["neededByTotal"], 17)
            self.assertTrue(item["quests"]["neededByTruncated"])

            # Sources: player tier truncated (18 -> 15), other tiers not truncated, overall sourcesTruncated=True.
            self.assertTrue(item["sourcesTruncated"])
            self.assertEqual(
                item["sourcesByTier"]["player"],
                {"returned": MAX_SOURCES_PER_TIER, "total": 18, "truncated": True},
            )
            self.assertEqual(item["sourcesByTier"]["recorded"]["truncated"], False)
            expected_total = sum(tier["total"] for tier in item["sourcesByTier"].values())
            self.assertEqual(item["sourcesTotal"], expected_total)
            self.assertEqual(len(item["sources"]), sum(tier["returned"] for tier in item["sourcesByTier"].values()))

            # Within-cap item reports truncated=False across links and sources.
            helm = store.find_item(item_id=9102, include_sources=True)["items"][0]
            self.assertFalse(helm["sourcesTruncated"])
            self.assertFalse(helm["vendorsTruncated"])
            self.assertFalse(helm["quests"]["neededByTruncated"])

    def test_boss_loot_index_sorts_integer_keys_numerically(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_synthetic_itemtree(root)
            data_gen = root / "_forever_" / "Interface" / "AddOns" / "ItemTree_Data" / "Data" / "generated"
            # Chunk 2 (25.0%) must precede chunk 10 (5.0%) numerically so chunk 2 wins deduplication.
            chunk2 = encode_base91(9103, 3) + encode_base91(250, 2) + encode_base91(1, 1) + encode_base91(15, 2)
            chunk10 = encode_base91(9103, 3) + encode_base91(50, 2) + encode_base91(1, 1) + encode_base91(15, 2)
            (data_gen / "BossLootIndex.lua").write_text(
                _mod(
                    "BossLootIndex",
                    (
                        "{"
                        "v=1,"
                        's={[1]="Boss Bruiser",[2]="Synthetic Cave"},'
                        "p={[1]={n=2,k=1,lo=20,hi=25}},"
                        f'b={{[1]={{c={{4002}},n=1,d=1,lo=22,hi=24,cl={{[10]="{chunk10}",[2]="{chunk2}"}}}}}}'
                        "}"
                    ),
                ),
                encoding="utf-8",
            )
            store = GameDataStore(root)
            boss = store.find_npc(npc_id=4002)["npcs"][0]
            matching = [row for row in boss["bossLoot"] if row["itemId"] == 9103]
            self.assertEqual(len(matching), 1)
            self.assertEqual(matching[0]["dropPercent"], 25.0)

    def test_removed_and_absent_diff_only_items_do_not_resolve_as_mined_hits(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_synthetic_itemtree(root)
            it_gen = root / "_forever_" / "Interface" / "AddOns" / "ItemTree" / "Data" / "generated"
            (it_gen / "Diff.lua").write_text(
                _mod(
                    "Diff",
                    (
                        "{"
                        'build="1.60.1.99999",'
                        'baseline="1.15.9.99999",'
                        "items={new={9102},newUndiscovered={9998},removed={[9996]=true},absent={[9997]=1}}"
                        "}"
                    ),
                ),
                encoding="utf-8",
            )
            store = GameDataStore(root)
            for missing_id in (9996, 9997):
                res = store.find_item(item_id=missing_id)
                self.assertEqual(res["total"], 0)
                self.assertEqual(res["items"], [])
            # Sanity check: newUndiscovered still resolves cleanly.
            undisc = store.find_item(item_id=9998)
            self.assertEqual(undisc["total"], 1)
            self.assertIn("newUndiscovered", undisc["items"][0]["diff"]["status"])


if __name__ == "__main__":
    unittest.main()
