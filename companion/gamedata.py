from __future__ import annotations

import re
from collections.abc import Mapping, Sequence
from pathlib import Path
from typing import Any

from companion.lua import LuaParseError, parse_module_table
from companion.paths import (
    ITEMTREE_DATA_DIR,
    ITEMTREE_DIR,
    ConfigError,
    itemtree_data_dir,
    itemtree_dir,
    resolve_within_addons,
)

FIELD_SEP = "\x1f"
TOKEN_SEP = "\x1e"
ROW_SEP = "\x1d"
RECORD_SEP = "\x1c"

BASE91_FIRST = 35
BASE91_LAST = 126
BASE91_SKIP = 92
BASE91_BASE = 91

BOSS_QUEST_ONLY = 2048
BOSS_LOOT_RECORD_WIDTH = 5
BOSS_INDEX_RECORD_WIDTH = 8

PROVENANCE_TIERS = ("mined", "player", "recorded", "era", "predicted", "guess")

DIFF_ITEM_FLAGS = (
    "new",
    "newUndiscovered",
    "changed",
    "changedMinor",
    "removed",
    "absent",
    "hidden",
    "sod",
    "discovered",
)
DIFF_ITEM_ARRAY_FLAGS = frozenset(("new", "newUndiscovered", "discovered", "hidden", "sod"))

CREATURE_CLASSIFICATIONS: dict[int, str] = {
    0: "Normal",
    1: "Elite",
    2: "Rare elite",
    3: "Boss",
    4: "Rare",
}

PLAYER_SECTIONS: dict[int, str] = {
    1: "drop",
    2: "gather",
    3: "container",
    4: "disenchant",
    5: "loot",
    6: "mining",
    7: "skin",
    8: "fishing",
}

PLAYER_SOURCE_KINDS: dict[int, str] = {
    1: "npc",
    2: "object",
    3: "item",
    4: "zone",
    5: "area",
}

_NUMBER_RE = re.compile(r"-?\d+")

MAX_DETAIL_ITEMS = 25
MAX_RECIPE_LINKS = 15
MAX_DIFF_CHANGES = 25
MAX_SOURCES_PER_TIER = 15


class GameDataError(Exception):
    def __init__(self, code: str, reason: str | None = None) -> None:
        self.code = code
        self.reason = reason or code
        super().__init__(self.reason)


def _parse_number_token(token: str) -> int | float | None:
    if not token:
        return None
    try:
        if any(ch in token for ch in ".eE"):
            val = float(token)
            return int(val) if val.is_integer() and "." not in token else val
        return int(token)
    except ValueError:
        return None


def _lua_array(table: Any) -> list[Any]:
    if isinstance(table, list):
        return table
    if not isinstance(table, dict):
        return []
    int_keys = [k for k in table if type(k) is int and k >= 1]
    if not int_keys:
        return []
    int_keys.sort()
    return [table[k] for k in int_keys]


def _normalise_legend(legend: Any) -> list[tuple[Any, str, Any]]:
    entries: list[tuple[Any, str, Any]] = []
    items = _lua_array(legend) if isinstance(legend, dict) else list(legend)
    for raw in items:
        if isinstance(raw, dict):
            key = raw.get(1)
            kind = raw.get(2)
            sub = raw.get(3)
        elif isinstance(raw, (list, tuple)) and len(raw) >= 2:
            key = raw[0]
            kind = raw[1]
            sub = raw[2] if len(raw) >= 3 else None
        else:
            continue
        if isinstance(kind, str):
            entries.append((key, kind, sub))
    return entries


def unpack_table(raw: str) -> list[Any]:
    if raw == "{}":
        return []
    root: list[Any] = []
    top = root
    stack: list[list[Any]] = []
    for token in raw.split(TOKEN_SEP):
        if not token:
            continue
        first = token[0]
        if first == "'":
            top.append(token[1:])
        elif first == "{":
            child: list[Any] = []
            top.append(child)
            stack.append(top)
            top = child
        elif first == "}":
            if stack:
                top = stack.pop()
        else:
            parsed = _parse_number_token(token)
            if parsed is not None:
                top.append(parsed)
    return root


def unpack_row(
    raw: str,
    legend: Sequence[Sequence[Any]] | Mapping[Any, Any],
    *,
    sep: str = FIELD_SEP,
) -> dict[Any, Any]:
    normalised = _normalise_legend(legend)
    row: dict[Any, Any] = {}
    if not raw:
        return row
    parts = raw.split(sep)
    for slot, part in enumerate(parts):
        if slot >= len(normalised):
            break
        if part == "":
            continue
        key, kind, sub_legend = normalised[slot]
        if key is None:
            continue
        if kind == "n":
            parsed = _parse_number_token(part)
            if parsed is not None:
                row[key] = parsed
        elif kind == "s":
            row[key] = "" if part == TOKEN_SEP else part
        elif kind == "b":
            row[key] = part == "1"
        elif kind == "t":
            row[key] = unpack_table(part)
        elif kind == "v":
            vals = unpack_table(part)
            row[key] = vals[0] if vals else None
        elif kind == "r":
            row[key] = _unpack_subrecords(part, sub_legend)
    return row


def _unpack_subrecords(raw: str, sub_legend: Any) -> list[Any]:
    if not raw:
        return []
    if ROW_SEP in raw:
        chunks = raw.split(ROW_SEP)
    elif sub_legend is not None and TOKEN_SEP in raw:
        chunks = raw.split(TOKEN_SEP)
    else:
        chunks = [raw]
    if sub_legend is not None:
        return [unpack_row(chunk, sub_legend, sep=RECORD_SEP) for chunk in chunks if chunk]
    return [chunk.split(RECORD_SEP) for chunk in chunks if chunk]


def unpack_rows(raw: str, legend: Sequence[Sequence[Any]] | Mapping[Any, Any]) -> list[dict[Any, Any]]:
    if not raw:
        return []
    return [unpack_row(chunk, legend) for chunk in raw.split(ROW_SEP) if chunk]


def decode_base91(text: str, offset: int, width: int) -> int:
    """Decode a big-endian unsigned integer from ItemTree's 91-character ASCII alphabet.

    Alphabet spans ASCII 35 (``#``) through 126 (``~``), skipping ASCII 92 (``\\``).
    """
    if width < 1 or offset < 0 or offset + width > len(text):
        raise ValueError("base-91 slice out of bounds")
    value = 0
    for idx in range(offset, offset + width):
        byte = ord(text[idx])
        if byte < BASE91_FIRST or byte > BASE91_LAST or byte == BASE91_SKIP:
            raise ValueError(f"invalid base-91 byte {byte}")
        digit = (byte - BASE91_FIRST) if byte < BASE91_SKIP else (byte - BASE91_FIRST - 1)
        value = value * BASE91_BASE + digit
    return value


def encode_base91(value: int, width: int) -> str:
    if value < 0 or width < 1:
        raise ValueError("base-91 value must be non-negative and width positive")
    chars = [""] * width
    rem = value
    for idx in range(width - 1, -1, -1):
        rem, digit = divmod(rem, BASE91_BASE)
        code = BASE91_FIRST + digit
        if code >= BASE91_SKIP:
            code += 1
        chars[idx] = chr(code)
    if rem != 0:
        raise ValueError("base-91 value overflows width")
    return "".join(chars)


def unzigzag(val: int) -> int:
    if val < 0:
        raise ValueError("zigzag value must be non-negative")
    if val % 2 == 0:
        return val // 2
    return -((val + 1) // 2)


def _split_boss_value(raw_value: int) -> tuple[float | None, bool]:
    quest_only = False
    value = raw_value
    if value >= BOSS_QUEST_ONLY:
        quest_only = True
        value -= BOSS_QUEST_ONLY
    if value <= 0:
        return None, quest_only
    return round(value / 10.0, 1), quest_only


def decode_boss_loot(packed: str) -> list[dict[str, Any]]:
    if not packed:
        return []
    out: list[dict[str, Any]] = []
    limit = len(packed) - (len(packed) % BOSS_LOOT_RECORD_WIDTH)
    for at in range(0, limit, BOSS_LOOT_RECORD_WIDTH):
        try:
            item_id = decode_base91(packed, at, 3)
            raw_val = decode_base91(packed, at + 3, 2)
        except ValueError:
            continue
        if item_id <= 0:
            continue
        drop_pct, quest_only = _split_boss_value(raw_val)
        out.append(
            {
                "itemId": item_id,
                "dropPercent": drop_pct,
                "questOnly": quest_only,
                "provenance": "era",
            }
        )
    return out


def decode_boss_loot_index_records(packed: str) -> list[dict[str, Any]]:
    if not packed:
        return []
    out: list[dict[str, Any]] = []
    limit = len(packed) - (len(packed) % BOSS_INDEX_RECORD_WIDTH)
    for at in range(0, limit, BOSS_INDEX_RECORD_WIDTH):
        try:
            item_id = decode_base91(packed, at, 3)
            raw_val = decode_base91(packed, at + 3, 2)
            type_code = decode_base91(packed, at + 5, 1)
            item_level = decode_base91(packed, at + 6, 2)
        except ValueError:
            continue
        if item_id <= 0:
            continue
        drop_pct, quest_only = _split_boss_value(raw_val)
        out.append(
            {
                "itemId": item_id,
                "dropPercent": drop_pct,
                "questOnly": quest_only,
                "typeCode": type_code,
                "itemLevel": item_level,
                "provenance": "era",
            }
        )
    return out


def parse_quest_xp(raw: str) -> dict[int, dict[str, Any]]:
    out: dict[int, dict[str, Any]] = {}
    if not isinstance(raw, str) or not raw:
        return out
    for segment in raw.split(";"):
        segment = segment.strip()
        if not segment:
            continue
        parts = segment.split(":")
        if len(parts) not in (3, 4):
            continue
        try:
            quest_id = int(parts[0])
            xp = int(parts[1])
            level = int(parts[2])
        except ValueError:
            continue
        if quest_id <= 0 or xp <= 0 or level <= 0:
            continue
        entry: dict[str, Any] = {"xp": xp, "level": level}
        if len(parts) == 4 and parts[3] != "":
            try:
                alt = int(parts[3])
            except ValueError:
                continue
            if alt > 0 and alt != xp:
                entry["alt"] = alt
        out[quest_id] = entry
    return out


def _decode_recorded_rows(module: Mapping[Any, Any], letter: str, item_id: int) -> list[list[int]]:
    legend = module.get("legend")
    records = module.get(letter)
    if not isinstance(legend, dict) or not isinstance(records, dict):
        return []
    widths = [w for w in _lua_array(legend.get(letter)) if type(w) is int and w >= 1]
    packed = records.get(item_id)
    if not widths or not isinstance(packed, str) or not packed:
        return []
    stride = sum(widths)
    if stride <= 0 or len(packed) % stride != 0:
        return []
    rows: list[list[int]] = []
    for start in range(0, len(packed), stride):
        at = start
        row: list[int] = []
        valid = True
        for width in widths:
            try:
                row.append(decode_base91(packed, at, width))
            except ValueError:
                valid = False
                break
            at += width
        if valid:
            rows.append(row)
    return rows


def _decode_open_record(module: Mapping[Any, Any], letter: str, record_id: int) -> dict[str, Any] | None:
    legend_root = module.get("legend")
    records = module.get(letter)
    if not isinstance(legend_root, dict) or not isinstance(records, dict):
        return None
    legend = legend_root.get(letter)
    packed = records.get(record_id)
    if not isinstance(legend, dict) or not isinstance(packed, str) or not packed:
        return None
    signed_root = module.get("signed")
    raw_signed = signed_root.get(letter) if isinstance(signed_root, dict) else None
    signed = raw_signed if isinstance(raw_signed, dict) else {}
    xy = legend_root.get("xy")
    out: dict[str, Any] = {}
    for segment in packed.split("!"):
        if len(segment) < 2:
            continue
        key = segment[0]
        width = legend.get(key)
        if type(width) is not int or width < 1:
            continue
        if key == "s" and letter in ("n", "o"):
            if type(xy) is not int or xy < 1 or len(segment) < 1 + width:
                continue
            rest = len(segment) - 1 - width
            if rest % (2 * xy) != 0:
                continue
            try:
                zone = decode_base91(segment, 1, width)
                if signed.get(key):
                    zone = unzigzag(zone)
                points = [decode_base91(segment, at, xy) for at in range(1 + width, len(segment), xy)]
            except ValueError:
                continue
            out.setdefault("s", []).append({"zone": zone, "points": points})
            continue
        body_len = len(segment) - 1
        if body_len <= 0 or body_len % width != 0:
            continue
        values: list[int] = []
        ok = True
        for at in range(1, len(segment), width):
            try:
                val = decode_base91(segment, at, width)
            except ValueError:
                ok = False
                break
            if signed.get(key):
                val = unzigzag(val)
            values.append(val)
        if ok:
            out[key] = values
    return out or None


def _parse_int_list(text: Any) -> list[int]:
    if isinstance(text, str):
        return [int(m.group(0)) for m in _NUMBER_RE.finditer(text)]
    if isinstance(text, dict):
        return [v for v in _lua_array(text) if type(v) is int]
    if isinstance(text, list):
        return [v for v in text if type(v) is int]
    return []


def _to_json_counts(raw: Any) -> dict[str, int]:
    if not isinstance(raw, dict):
        return {}
    out: dict[str, int] = {}
    for key, val in raw.items():
        if isinstance(key, str) and type(val) is int:
            out[key] = val
    return out


def _string_at(strings: Any, index: Any) -> str | None:
    if not isinstance(strings, dict) or type(index) is not int:
        return None
    val = strings.get(index)
    return val if isinstance(val, str) and val != "" else None


def _match_rank(name: str, needle: str) -> int | None:
    folded = name.casefold()
    if folded == needle:
        return 0
    if folded.startswith(needle):
        return 1
    if needle in folded:
        return 2
    return None


class GameDataStore:
    def __init__(self, wow_root: Path) -> None:
        self.wow_root = Path(wow_root)
        self._modules: dict[str, dict[Any, Any] | None] = {}
        self._meta_cache: dict[str, Any] | None = None
        self._names_list: list[tuple[int, str, int | None, int | None, bool]] | None = None
        self._names_by_id: dict[int, tuple[str, int | None, int | None, bool]] | None = None
        self._item_cache: dict[int, dict[str, Any] | None] = {}
        self._diff_item_sets: dict[str, frozenset[int]] | None = None
        self._item_crates: dict[int, list[dict[str, Any]]] | None = None
        self._quest_xp_cache: dict[int, dict[str, Any]] | None = None
        self._quest_starts_by_quest: dict[int, list[int]] | None = None
        self._quest_rewards_by_item: dict[int, list[tuple[int, bool]]] | None = None
        self._stale_by_quest: dict[int, list[dict[str, Any]]] | None = None
        self._vendor_inventory: dict[int, list[int]] | None = None
        self._boss_by_creature: dict[int, dict[str, Any]] | None = None
        self._boss_by_item: dict[int, list[dict[str, Any]]] | None = None
        self._player_quests_by_item: dict[int, list[dict[str, Any]]] | None = None
        self._predicted_quests_by_item: dict[int, list[dict[str, Any]]] | None = None
        self._recipes_by_item: dict[int, tuple[list[int], list[int]]] | None = None

    @property
    def loaded_modules(self) -> frozenset[str]:
        return frozenset(key for key, val in self._modules.items() if val is not None)

    def _resolve_generated(self, addon: str, filename: str) -> Path:
        try:
            if addon == ITEMTREE_DIR:
                itemtree_dir(self.wow_root)
            elif addon == ITEMTREE_DATA_DIR:
                itemtree_data_dir(self.wow_root)
            else:
                raise ConfigError("unsupported add-on directory")
            return resolve_within_addons(self.wow_root, addon, "Data", "generated", filename)
        except ConfigError as err:
            raise GameDataError(
                "invalid_path",
                "ItemTree path escapes _forever_/Interface/AddOns/",
            ) from err

    def check_installed(self) -> None:
        meta_path = self._resolve_generated(ITEMTREE_DIR, "Meta.lua")
        index_path = self._resolve_generated(ITEMTREE_DATA_DIR, "Index.lua")
        if not meta_path.is_file() or not index_path.is_file():
            raise GameDataError(
                "addon_not_installed",
                "ItemTree and ItemTree_Data are not installed under _forever_/Interface/AddOns/",
            )

    def is_installed(self) -> bool:
        try:
            self.check_installed()
            return True
        except GameDataError:
            return False

    def _load_module(self, addon: str, module_name: str, *, required: bool = False) -> dict[Any, Any] | None:
        cache_key = f"{addon}:{module_name}"
        if cache_key in self._modules:
            cached = self._modules[cache_key]
            if cached is None and required:
                raise GameDataError(
                    "addon_not_installed",
                    f"Required ItemTree module {module_name} is missing under _forever_/Interface/AddOns/",
                )
            return cached
        path = self._resolve_generated(addon, f"{module_name}.lua")
        if not path.is_file():
            self._modules[cache_key] = None
            if required:
                raise GameDataError(
                    "addon_not_installed",
                    f"Required ItemTree module {module_name} is missing under _forever_/Interface/AddOns/",
                )
            return None
        try:
            text = path.read_text(encoding="utf-8")
            _parsed_name, table = parse_module_table(text)
        except (OSError, UnicodeDecodeError, LuaParseError) as err:
            raise GameDataError(
                "corrupt_data",
                f"Failed to read ItemTree module {module_name}",
            ) from err
        self._modules[cache_key] = table
        return table

    def meta(self) -> dict[str, Any]:
        self.check_installed()
        if self._meta_cache is None:
            raw = self._load_module(ITEMTREE_DIR, "Meta", required=True)
            assert raw is not None
            generated = raw.get("generatedAt")
            if not isinstance(generated, str):
                generated = raw.get("generated") if isinstance(raw.get("generated"), str) else None
            self._meta_cache = {
                "build": raw.get("build") if isinstance(raw.get("build"), str) else None,
                "baseline": raw.get("baseline") if isinstance(raw.get("baseline"), str) else None,
                "generated": generated,
                "counts": _to_json_counts(raw.get("counts")),
            }
        return dict(self._meta_cache)

    def _index(self) -> dict[Any, Any]:
        mod = self._load_module(ITEMTREE_DATA_DIR, "Index", required=True)
        assert mod is not None
        return mod

    def _ensure_names(self) -> None:
        if self._names_list is not None and self._names_by_id is not None:
            return
        mod = self._load_module(ITEMTREE_DATA_DIR, "Names")
        entries: list[tuple[int, str, int | None, int | None, bool]] = []
        by_id: dict[int, tuple[str, int | None, int | None, bool]] = {}
        if isinstance(mod, dict):
            ids_tbl = mod.get("ids")
            names_tbl = mod.get("names")
            if isinstance(ids_tbl, dict) and isinstance(names_tbl, dict):
                raw_q = mod.get("q")
                q_tbl = raw_q if isinstance(raw_q, dict) else {}
                raw_c = mod.get("c")
                c_tbl = raw_c if isinstance(raw_c, dict) else {}
                era_set = set(_lua_array(mod.get("era")))
                for pos, iid in ids_tbl.items():
                    if type(pos) is not int or type(iid) is not int:
                        continue
                    name = names_tbl.get(pos)
                    if not isinstance(name, str) or not name:
                        continue
                    qual = q_tbl.get(pos) if type(q_tbl.get(pos)) is int else None
                    cls = c_tbl.get(pos) if type(c_tbl.get(pos)) is int else None
                    is_era = pos in era_set
                    entries.append((iid, name, qual, cls, is_era))
                    by_id[iid] = (name, qual, cls, is_era)
            else:
                for iid, name in mod.items():
                    if type(iid) is int and isinstance(name, str) and name:
                        entries.append((iid, name, None, None, False))
                        by_id[iid] = (name, None, None, False)
        self._names_list = entries
        self._names_by_id = by_id

    def item_name(self, item_id: int) -> str | None:
        self._ensure_names()
        assert self._names_by_id is not None
        hit = self._names_by_id.get(item_id)
        if hit is not None:
            return hit[0]
        row = self._get_item_row(item_id)
        if row is not None and isinstance(row.get("n"), str):
            return row["n"]
        return None

    def _get_item_row(self, item_id: int) -> dict[Any, Any] | None:
        if item_id in self._item_cache:
            return self._item_cache[item_id]
        index = self._index()
        class_id = index.get(item_id)
        if type(class_id) is not int:
            self._item_cache[item_id] = None
            return None
        shard = self._load_module(ITEMTREE_DATA_DIR, f"Items_{class_id}")
        if not isinstance(shard, dict):
            self._item_cache[item_id] = None
            return None
        raw = shard.get(item_id)
        if isinstance(raw, str) and shard.get("packed") == 1 and "legend" in shard:
            row = unpack_row(raw, shard["legend"])
        elif isinstance(raw, dict):
            row = dict(raw)
        else:
            row = None
        self._item_cache[item_id] = row
        return row

    def disenchant_bands(self) -> list[dict[str, Any]]:
        self.check_installed()
        mod = self._load_module(ITEMTREE_DATA_DIR, "Disenchant")
        if not isinstance(mod, dict):
            return []
        out: list[dict[str, Any]] = []
        for band in _lua_array(mod.get("bands")):
            if not isinstance(band, dict):
                continue
            outputs = []
            for entry in _lua_array(band.get("out")):
                arr = _lua_array(entry)
                if len(arr) >= 4:
                    outputs.append(
                        {
                            "itemId": arr[0],
                            "chance": arr[1],
                            "minCount": arr[2],
                            "maxCount": arr[3],
                        }
                    )
            out.append(
                {
                    "classId": band.get("c"),
                    "quality": band.get("q"),
                    "minItemLevel": band.get("min"),
                    "maxItemLevel": band.get("max"),
                    "outputs": outputs,
                    "predicted": True,
                    "provenance": "predicted",
                }
            )
        return out

    def _ensure_diff_item_sets(self) -> dict[str, frozenset[int]]:
        if self._diff_item_sets is not None:
            return self._diff_item_sets
        sets: dict[str, frozenset[int]] = {}
        diff_mod = self._load_module(ITEMTREE_DIR, "Diff")
        items_diff = diff_mod.get("items") if isinstance(diff_mod, dict) else None
        if isinstance(items_diff, dict):
            for flag in DIFF_ITEM_FLAGS:
                bucket = items_diff.get(flag)
                if not isinstance(bucket, dict) or not bucket:
                    continue
                if all(type(v) is bool for v in bucket.values()):
                    sets[flag] = frozenset(k for k, v in bucket.items() if type(k) is int and v)
                elif flag in DIFF_ITEM_ARRAY_FLAGS:
                    sets[flag] = frozenset(v for v in bucket.values() if type(v) is int)
                else:
                    sets[flag] = frozenset(k for k in bucket if type(k) is int)
        self._diff_item_sets = sets
        return sets

    def _item_diff(self, item_id: int) -> dict[str, Any]:
        diff_sets = self._ensure_diff_item_sets()
        statuses = [flag for flag in DIFF_ITEM_FLAGS if item_id in diff_sets.get(flag, ())]
        all_changes: list[dict[str, Any]] = []
        if "changed" in statuses or "changedMinor" in statuses:
            changes_mod = self._load_module(ITEMTREE_DATA_DIR, "DiffChanges")
            if isinstance(changes_mod, dict):
                items_ch = changes_mod.get("items")
                changed_map = items_ch.get("changed") if isinstance(items_ch, dict) else None
                raw = changed_map.get(item_id) if isinstance(changed_map, dict) else None
                legend = changes_mod.get("legend")
                if isinstance(raw, str) and legend is not None:
                    for parsed in unpack_rows(raw, legend):
                        all_changes.append(
                            {
                                "field": parsed.get(1) if 1 in parsed else parsed.get("f"),
                                "before": parsed.get(2) if 2 in parsed else parsed.get("b"),
                                "after": parsed.get(3) if 3 in parsed else parsed.get("a"),
                                "provenance": "mined",
                            }
                        )
                elif isinstance(raw, dict):
                    for entry in _lua_array(raw):
                        if isinstance(entry, dict):
                            all_changes.append(
                                {
                                    "field": entry.get(1) if 1 in entry else entry.get("f"),
                                    "before": entry.get(2) if 2 in entry else entry.get("b"),
                                    "after": entry.get(3) if 3 in entry else entry.get("a"),
                                    "provenance": "mined",
                                }
                            )
        total_changes = len(all_changes)
        return {
            "status": statuses,
            "changes": all_changes[:MAX_DIFF_CHANGES],
            "changesTotal": total_changes,
            "changesTruncated": total_changes > MAX_DIFF_CHANGES,
            "provenance": "mined",
        }

    def _skill_name(self, skill_id: int | None) -> str | None:
        if skill_id is None:
            return None
        skills = self._load_module(ITEMTREE_DATA_DIR, "Skills")
        if not isinstance(skills, dict):
            return None
        row = skills.get(skill_id)
        if isinstance(row, dict) and isinstance(row.get("n"), str):
            return row["n"]
        return None

    def _recipe_entry(self, spell_id: int) -> dict[str, Any] | None:
        rec_index = self._load_module(ITEMTREE_DATA_DIR, "RecipeIndex")
        if not isinstance(rec_index, dict):
            return None
        skill_id = rec_index.get(spell_id)
        if type(skill_id) is not int:
            return None
        shard = self._load_module(ITEMTREE_DATA_DIR, f"Recipes_{skill_id}")
        if not isinstance(shard, dict):
            return None
        raw = shard.get(spell_id)
        if not isinstance(raw, dict):
            return None
        reagents = []
        for pair in _lua_array(raw.get("re")):
            arr = _lua_array(pair)
            if len(arr) >= 2 and type(arr[0]) is int and type(arr[1]) is int:
                reagents.append({"itemId": arr[0], "count": arr[1]})
        return {
            "spellId": spell_id,
            "name": raw.get("n") if isinstance(raw.get("n"), str) else None,
            "skillId": skill_id,
            "skillName": self._skill_name(skill_id),
            "minRank": raw.get("r") if type(raw.get("r")) is int else None,
            "producesItemId": raw.get("o") if type(raw.get("o")) is int else None,
            "reagents": reagents,
            "provenance": "mined",
        }

    def _ensure_recipes_by_item(self) -> dict[int, tuple[list[int], list[int]]]:
        if self._recipes_by_item is not None:
            return self._recipes_by_item
        index: dict[int, tuple[list[int], list[int]]] = {}
        uses_mod = self._load_module(ITEMTREE_DIR, "Uses")
        if isinstance(uses_mod, dict):
            for iid, entry in uses_mod.items():
                if type(iid) is int and isinstance(entry, dict):
                    produced = [s for s in _lua_array(entry.get("p")) if type(s) is int]
                    reagent_for = [s for s in _lua_array(entry.get("r")) if type(s) is int]
                    if produced or reagent_for:
                        index[iid] = (produced, reagent_for)
            self._recipes_by_item = index
            return index
        rec_index = self._load_module(ITEMTREE_DATA_DIR, "RecipeIndex")
        if isinstance(rec_index, dict):
            skills = sorted({s for s in rec_index.values() if type(s) is int})
            for skill_id in skills:
                shard = self._load_module(ITEMTREE_DATA_DIR, f"Recipes_{skill_id}")
                if not isinstance(shard, dict):
                    continue
                for spell_id, raw in shard.items():
                    if type(spell_id) is not int or not isinstance(raw, dict):
                        continue
                    out_id = raw.get("o")
                    if type(out_id) is int:
                        prod, reag = index.setdefault(out_id, ([], []))
                        prod.append(spell_id)
                    for pair in _lua_array(raw.get("re")):
                        arr = _lua_array(pair)
                        if len(arr) >= 1 and type(arr[0]) is int:
                            prod, reag = index.setdefault(arr[0], ([], []))
                            reag.append(spell_id)
        self._recipes_by_item = index
        return index

    def _item_recipes(self, item_id: int) -> dict[str, Any]:
        by_item = self._ensure_recipes_by_item()
        produced_ids, reagent_ids = by_item.get(item_id, ([], []))
        all_crafted = [
            entry
            for sid in produced_ids
            if (entry := self._recipe_entry(sid)) is not None
        ]
        all_reagent = [
            entry
            for sid in reagent_ids
            if (entry := self._recipe_entry(sid)) is not None
        ]
        return {
            "craftedBy": all_crafted[:MAX_RECIPE_LINKS],
            "craftedByTotal": len(all_crafted),
            "craftedByTruncated": len(all_crafted) > MAX_RECIPE_LINKS,
            "reagentFor": all_reagent[:MAX_RECIPE_LINKS],
            "reagentForTotal": len(all_reagent),
            "reagentForTruncated": len(all_reagent) > MAX_RECIPE_LINKS,
            "provenance": "mined",
        }

    def _ensure_supplies_index(self) -> dict[int, list[dict[str, Any]]]:
        if self._item_crates is not None:
            return self._item_crates
        index: dict[int, list[dict[str, Any]]] = {}
        mod = self._load_module(ITEMTREE_DATA_DIR, "Supplies")
        if isinstance(mod, dict):
            crates = mod.get("crates")
            if isinstance(crates, dict):
                for crate_id, info in crates.items():
                    if type(crate_id) is not int or not isinstance(info, dict):
                        continue
                    level = info.get("l") if type(info.get("l")) is int else None
                    req_items: list[dict[str, Any]] = []
                    for entry in _lua_array(info.get("b")):
                        arr = _lua_array(entry)
                        if len(arr) >= 2 and type(arr[0]) is int and type(arr[1]) is int:
                            req_item_id = arr[0]
                            req_count = arr[1]
                            req_quest = arr[2] if len(arr) >= 3 and type(arr[2]) is int else None
                            rec = {
                                "crateItemId": crate_id,
                                "requiredItemId": req_item_id,
                                "requiredCount": req_count,
                                "level": level,
                                "questId": req_quest,
                                "provenance": "mined",
                            }
                            index.setdefault(req_item_id, []).append(rec)
                            req_items.append({"itemId": req_item_id, "count": req_count})
                    index.setdefault(crate_id, []).append(
                        {
                            "crateItemId": crate_id,
                            "isCrate": True,
                            "level": level,
                            "requirements": req_items,
                            "provenance": "mined",
                        }
                    )
        self._item_crates = index
        return index

    def _item_supplies(self, item_id: int) -> list[dict[str, Any]]:
        raw = self._ensure_supplies_index().get(item_id, [])
        if not raw:
            return []
        out: list[dict[str, Any]] = []
        for rec in raw:
            copy = dict(rec)
            copy["crateName"] = self.item_name(rec["crateItemId"])
            out.append(copy)
        return out

    def _creature_name(self, npc_id: int) -> str | None:
        creatures = self._load_module(ITEMTREE_DATA_DIR, "Creatures")
        if isinstance(creatures, dict):
            rows = creatures.get("c")
            row = rows.get(npc_id) if isinstance(rows, dict) else None
            if isinstance(row, dict):
                name = _string_at(creatures.get("s"), row.get("n"))
                if name:
                    return name
        vendors = self._load_module(ITEMTREE_DATA_DIR, "ForeverVendors")
        if isinstance(vendors, dict):
            vmap = vendors.get("v")
            vrow = vmap.get(npc_id) if isinstance(vmap, dict) else None
            if isinstance(vrow, dict):
                name = _string_at(vendors.get("s"), vrow.get("n"))
                if name:
                    return name
        return None

    def _item_vendors(self, item_id: int, buy_price: int | None) -> tuple[list[dict[str, Any]], int]:
        vendors = self._load_module(ITEMTREE_DATA_DIR, "ForeverVendors")
        if not isinstance(vendors, dict):
            return [], 0
        imap = vendors.get("i")
        vmap = vendors.get("v")
        if not isinstance(imap, dict):
            return [], 0
        npc_ids = [nid for nid in _lua_array(imap.get(item_id)) if type(nid) is int]
        out: list[dict[str, Any]] = []
        for npc_id in npc_ids[:MAX_RECIPE_LINKS]:
            vrow = vmap.get(npc_id) if isinstance(vmap, dict) else None
            entry: dict[str, Any] = {
                "npcId": npc_id,
                "name": self._creature_name(npc_id),
                "buyPrice": buy_price,
                "provenance": "mined",
            }
            if isinstance(vrow, dict):
                if type(vrow.get("a")) is int:
                    entry["areaId"] = vrow["a"]
                if type(vrow.get("m")) is int:
                    entry["mapId"] = vrow["m"]
                if isinstance(vrow.get("x"), (int, float)) and not isinstance(vrow.get("x"), bool):
                    entry["x"] = vrow["x"]
                if isinstance(vrow.get("y"), (int, float)) and not isinstance(vrow.get("y"), bool):
                    entry["y"] = vrow["y"]
            out.append(entry)
        return out, len(npc_ids)

    def _ensure_quest_rewards_by_item(self) -> dict[int, list[tuple[int, bool]]]:
        if self._quest_rewards_by_item is not None:
            return self._quest_rewards_by_item
        index: dict[int, list[tuple[int, bool]]] = {}
        mod = self._load_module(ITEMTREE_DIR, "QuestRewards")
        if isinstance(mod, dict):
            for qid, entry in mod.items():
                if type(qid) is not int or not isinstance(entry, dict):
                    continue
                guaranteed = _lua_array(entry.get(1))
                choices = _lua_array(entry.get(2))
                for iid in guaranteed:
                    if type(iid) is int:
                        index.setdefault(iid, []).append((qid, False))
                for iid in choices:
                    if type(iid) is int:
                        index.setdefault(iid, []).append((qid, True))
        self._quest_rewards_by_item = index
        return index

    def _ensure_quest_starts_by_quest(self) -> dict[int, list[int]]:
        if self._quest_starts_by_quest is not None:
            return self._quest_starts_by_quest
        index: dict[int, list[int]] = {}
        mod = self._load_module(ITEMTREE_DATA_DIR, "QuestStarts")
        if isinstance(mod, dict):
            for iid, qvals in mod.items():
                if type(iid) is not int:
                    continue
                qids = [qvals] if type(qvals) is int else [q for q in _lua_array(qvals) if type(q) is int]
                for qid in qids:
                    index.setdefault(qid, []).append(iid)
        self._quest_starts_by_quest = index
        return index

    def _ensure_player_quests_by_item(self) -> dict[int, list[dict[str, Any]]]:
        if self._player_quests_by_item is not None:
            return self._player_quests_by_item
        index: dict[int, list[dict[str, Any]]] = {}
        mod = self._load_module(ITEMTREE_DATA_DIR, "PlayerSources")
        if isinstance(mod, dict) and isinstance(mod.get("q"), dict):
            for qid, entry in mod["q"].items():
                if type(qid) is not int or not isinstance(entry, dict):
                    continue
                needs = _lua_array(entry.get("n"))
                for idx in range(0, len(needs) - 1, 2):
                    iid, count = needs[idx], needs[idx + 1]
                    if type(iid) is int and type(count) is int:
                        index.setdefault(iid, []).append(
                            {"questId": qid, "count": count, "provenance": "player"}
                        )
        self._player_quests_by_item = index
        return index

    def _ensure_predicted_quests_by_item(self) -> dict[int, list[dict[str, Any]]]:
        if self._predicted_quests_by_item is not None:
            return self._predicted_quests_by_item
        index: dict[int, list[dict[str, Any]]] = {}
        mod = self._load_module(ITEMTREE_DATA_DIR, "QuestsPredicted")
        if isinstance(mod, dict) and isinstance(mod.get("objectives"), dict):
            for qid, raw in mod["objectives"].items():
                if type(qid) is not int:
                    continue
                nums = _parse_int_list(raw)
                for idx in range(0, len(nums) - 2, 3):
                    kind, obj_id, count = nums[idx], nums[idx + 1], nums[idx + 2]
                    if kind == 3 and obj_id > 0:
                        index.setdefault(obj_id, []).append(
                            {
                                "questId": qid,
                                "count": count if count > 0 else 1,
                                "provenance": "predicted",
                            }
                        )
        self._predicted_quests_by_item = index
        return index

    def _item_quests(self, item_id: int) -> dict[str, Any]:
        starts_mod = self._load_module(ITEMTREE_DATA_DIR, "QuestStarts")
        starts_raw = starts_mod.get(item_id) if isinstance(starts_mod, dict) else None
        if type(starts_raw) is int:
            starts = [{"questId": starts_raw, "provenance": "mined"}]
        else:
            starts = [
                {"questId": qid, "provenance": "mined"}
                for qid in _lua_array(starts_raw)
                if type(qid) is int
            ]
        all_rewards_from = [
            {"questId": qid, "choice": choice, "provenance": "mined"}
            for qid, choice in self._ensure_quest_rewards_by_item().get(item_id, [])
        ]
        needed_by: list[dict[str, Any]] = []
        seen_quests: set[int] = set()
        for rec in self._ensure_player_quests_by_item().get(item_id, []):
            needed_by.append(dict(rec))
            seen_quests.add(rec["questId"])
        for rec in self._ensure_predicted_quests_by_item().get(item_id, []):
            if rec["questId"] not in seen_quests:
                needed_by.append(dict(rec))
                seen_quests.add(rec["questId"])
        stale_mod = self._load_module(ITEMTREE_DATA_DIR, "StaleAfter")
        stale_raw = stale_mod.get(item_id) if isinstance(stale_mod, dict) else None
        stale_after: dict[str, Any] | None = None
        if isinstance(stale_raw, dict):
            stale_after = {
                "kind": stale_raw.get("k"),
                "quests": [q for q in _lua_array(stale_raw.get("q")) if type(q) is int],
                "level": stale_raw.get("l") if type(stale_raw.get("l")) is int else None,
                "provenance": "mined",
            }
        elif type(stale_raw) is int:
            stale_after = {"level": stale_raw, "provenance": "mined"}
        return {
            "starts": starts[:MAX_RECIPE_LINKS],
            "startsTotal": len(starts),
            "startsTruncated": len(starts) > MAX_RECIPE_LINKS,
            "rewardsFrom": all_rewards_from[:MAX_RECIPE_LINKS],
            "rewardsFromTotal": len(all_rewards_from),
            "rewardsFromTruncated": len(all_rewards_from) > MAX_RECIPE_LINKS,
            "neededBy": needed_by[:MAX_RECIPE_LINKS],
            "neededByTotal": len(needed_by),
            "neededByTruncated": len(needed_by) > MAX_RECIPE_LINKS,
            "staleAfter": stale_after,
        }

    @staticmethod
    def _decode_index_loot_field(value: Any) -> list[dict[str, Any]]:
        if isinstance(value, str):
            return decode_boss_loot_index_records(value)
        if isinstance(value, dict):
            out: list[dict[str, Any]] = []
            for _key, packed in sorted(
                value.items(),
                key=lambda kv: (0, kv[0], "") if type(kv[0]) is int else (1, 0, str(kv[0])),
            ):
                if isinstance(packed, str):
                    out.extend(decode_boss_loot_index_records(packed))
            return out
        return []

    def _ensure_boss_indexes(self) -> tuple[dict[int, dict[str, Any]], dict[int, list[dict[str, Any]]]]:
        if self._boss_by_creature is not None and self._boss_by_item is not None:
            return self._boss_by_creature, self._boss_by_item
        by_creature: dict[int, dict[str, Any]] = {}
        by_item: dict[int, list[dict[str, Any]]] = {}
        boss_loot = self._load_module(ITEMTREE_DATA_DIR, "BossLoot")
        boss_index = self._load_module(ITEMTREE_DATA_DIR, "BossLootIndex")
        strings = boss_index.get("s") if isinstance(boss_index, dict) else None
        places = boss_index.get("p") if isinstance(boss_index, dict) else None
        boss_meta_by_npc: dict[int, dict[str, Any]] = {}
        if isinstance(boss_index, dict) and isinstance(boss_index.get("b"), dict):
            for entry in _lua_array(boss_index["b"]):
                if not isinstance(entry, dict):
                    continue
                boss_name = _string_at(strings, entry.get("n"))
                place_name = None
                place_idx = entry.get("d")
                if isinstance(places, dict) and type(place_idx) is int:
                    place_row = places.get(place_idx)
                    if isinstance(place_row, dict):
                        place_name = _string_at(strings, place_row.get("n"))
                index_loot: list[dict[str, Any]] = []
                for field in ("l", "cl", "rc"):
                    index_loot.extend(self._decode_index_loot_field(entry.get(field)))
                for cid in _lua_array(entry.get("c")):
                    if type(cid) is not int:
                        continue
                    boss_meta_by_npc[cid] = {
                        "name": boss_name,
                        "place": place_name,
                        "minLevel": entry.get("lo") if type(entry.get("lo")) is int else None,
                        "maxLevel": entry.get("hi") if type(entry.get("hi")) is int else None,
                        "indexLoot": index_loot,
                    }
        creature_map = boss_loot.get("c") if isinstance(boss_loot, dict) else None
        all_cids: set[int] = set(boss_meta_by_npc)
        if isinstance(creature_map, dict):
            all_cids.update(cid for cid in creature_map if type(cid) is int)
        for cid in sorted(all_cids):
            meta = boss_meta_by_npc.get(cid, {})
            packed = creature_map.get(cid) if isinstance(creature_map, dict) else None
            era_loot = decode_boss_loot(packed) if isinstance(packed, str) else []
            loot: list[dict[str, Any]] = []
            seen_items: set[int] = set()
            for rec in era_loot + list(meta.get("indexLoot", [])):
                iid = rec["itemId"]
                if iid in seen_items:
                    continue
                seen_items.add(iid)
                loot.append(rec)
            by_creature[cid] = {
                "npcId": cid,
                "name": meta.get("name"),
                "place": meta.get("place"),
                "minLevel": meta.get("minLevel"),
                "maxLevel": meta.get("maxLevel"),
                "loot": loot,
                "provenance": "era",
            }
            for rec in loot:
                by_item.setdefault(rec["itemId"], []).append(
                    {
                        "npcId": cid,
                        "npcName": meta.get("name"),
                        "place": meta.get("place"),
                        "dropPercent": rec["dropPercent"],
                        "questOnly": rec["questOnly"],
                        "provenance": "era",
                    }
                )
        self._boss_by_creature = by_creature
        self._boss_by_item = by_item
        return by_creature, by_item

    def _item_sources(
        self,
        item_id: int,
        *,
        include_guesses: bool,
    ) -> tuple[list[dict[str, Any]], int, bool, dict[str, dict[str, Any]]]:
        per_tier: dict[str, list[dict[str, Any]]] = {
            "player": [],
            "recorded": [],
            "era": [],
            "predicted": [],
        }
        if include_guesses:
            per_tier["guess"] = []

        player_mod = self._load_module(ITEMTREE_DATA_DIR, "PlayerSources")
        if isinstance(player_mod, dict):
            rows_map = player_mod.get("r")
            if isinstance(rows_map, dict):
                for row in _lua_array(rows_map.get(item_id)):
                    arr = _lua_array(row)
                    if len(arr) >= 3 and type(arr[0]) is int and type(arr[1]) is int and type(arr[2]) is int:
                        per_tier["player"].append(
                            {
                                "kind": PLAYER_SECTIONS.get(arr[0], "other"),
                                "sourceKind": PLAYER_SOURCE_KINDS.get(arr[1], "unknown"),
                                "sourceId": arr[2],
                                "seen": arr[3] if len(arr) >= 4 and type(arr[3]) is int else None,
                                "provenance": "player",
                            }
                        )
            sales_map = player_mod.get("v")
            if isinstance(sales_map, dict):
                for row in _lua_array(sales_map.get(item_id)):
                    arr = _lua_array(row)
                    if len(arr) >= 3 and type(arr[0]) is int:
                        per_tier["player"].append(
                            {
                                "kind": "vendor",
                                "sourceKind": "npc",
                                "sourceId": arr[0],
                                "name": self._creature_name(arr[0]),
                                "copper": arr[2] if type(arr[2]) is int and arr[2] > 0 else None,
                                "provenance": "player",
                            }
                        )
        recorded_mod = self._load_module(ITEMTREE_DATA_DIR, "RecordedSources")
        if isinstance(recorded_mod, dict):
            for rec in _decode_recorded_rows(recorded_mod, "d", item_id):
                if len(rec) >= 3:
                    rate = round(rec[1] / 100.0, 2) if rec[1] > 0 and rec[2] > 0 else None
                    per_tier["recorded"].append(
                        {
                            "kind": "drop",
                            "sourceKind": "npc",
                            "sourceId": rec[0],
                            "name": self._creature_name(rec[0]),
                            "dropPercent": rate,
                            "kills": rec[2],
                            "provenance": "recorded",
                        }
                    )
            for rec in _decode_recorded_rows(recorded_mod, "s", item_id):
                if len(rec) >= 2:
                    per_tier["recorded"].append(
                        {
                            "kind": "vendor",
                            "sourceKind": "npc",
                            "sourceId": rec[0],
                            "name": self._creature_name(rec[0]),
                            "copper": rec[1] if rec[1] > 0 else None,
                            "provenance": "recorded",
                        }
                    )
        _, boss_by_item = self._ensure_boss_indexes()
        for boss_rec in boss_by_item.get(item_id, []):
            per_tier["era"].append(
                {
                    "kind": "boss_drop",
                    "sourceKind": "npc",
                    "sourceId": boss_rec["npcId"],
                    "name": boss_rec["npcName"] or self._creature_name(boss_rec["npcId"]),
                    "place": boss_rec["place"],
                    "dropPercent": boss_rec["dropPercent"],
                    "questOnly": boss_rec["questOnly"],
                    "provenance": "era",
                }
            )
        open_mod = self._load_module(ITEMTREE_DATA_DIR, "OpenSources")
        if isinstance(open_mod, dict):
            decoded = _decode_open_record(open_mod, "i", item_id)
            if isinstance(decoded, dict):
                for key, kind_label, src_kind in (
                    ("d", "drop", "npc"),
                    ("v", "vendor", "npc"),
                    ("o", "object", "object"),
                    ("r", "quest_reward", "quest"),
                ):
                    for sid in decoded.get(key, []):
                        per_tier["predicted"].append(
                            {
                                "kind": kind_label,
                                "sourceKind": src_kind,
                                "sourceId": sid,
                                "provenance": "predicted",
                            }
                        )
        if include_guesses:
            guess_mod = self._load_module(ITEMTREE_DATA_DIR, "GuessSources")
            if isinstance(guess_mod, dict):
                matched_guess = False
                for bucket in ("m", "s"):
                    mapping = guess_mod.get(bucket)
                    if isinstance(mapping, dict) and item_id in mapping:
                        matched_guess = True
                        per_tier["guess"].append(
                            {
                                "kind": "guess",
                                "sourceKind": "speculative",
                                "bucket": bucket,
                                "provenance": "guess",
                            }
                        )
                if not matched_guess and item_id in guess_mod:
                    per_tier["guess"].append(
                        {
                            "kind": "guess",
                            "sourceKind": "speculative",
                            "provenance": "guess",
                        }
                    )

        sources: list[dict[str, Any]] = []
        by_tier: dict[str, dict[str, Any]] = {}
        total = 0
        truncated = False
        for tier, rows in per_tier.items():
            tier_total = len(rows)
            capped = rows[:MAX_SOURCES_PER_TIER]
            tier_truncated = tier_total > MAX_SOURCES_PER_TIER
            sources.extend(capped)
            total += tier_total
            truncated = truncated or tier_truncated
            by_tier[tier] = {
                "returned": len(capped),
                "total": tier_total,
                "truncated": tier_truncated,
            }
        return sources, total, truncated, by_tier

    def find_item(
        self,
        *,
        query: str | None = None,
        item_id: int | None = None,
        limit: int = 10,
        include_sources: bool = False,
        include_guesses: bool = False,
    ) -> dict[str, Any]:
        meta = self.meta()
        index = self._index()
        candidate_ids: list[int] = []
        total = 0
        if item_id is not None:
            if item_id in index:
                candidate_ids = [item_id]
                total = 1
            else:
                self._ensure_names()
                assert self._names_by_id is not None
                if item_id in self._names_by_id:
                    candidate_ids = [item_id]
                    total = 1
                else:
                    undisc = self._load_module(ITEMTREE_DIR, "Undiscovered")
                    diff_sets = self._ensure_diff_item_sets()
                    if (
                        (isinstance(undisc, dict) and isinstance(undisc.get(item_id), dict))
                        or item_id in diff_sets.get("newUndiscovered", ())
                    ):
                        candidate_ids = [item_id]
                        total = 1
        elif query is not None:
            self._ensure_names()
            assert self._names_list is not None
            needle = query.strip().casefold()
            ranked: list[tuple[int, int]] = []
            for iid, entry_name, _q, _c, _era in self._names_list:
                rank = _match_rank(entry_name, needle)
                if rank is not None:
                    ranked.append((rank, iid))
            ranked.sort(key=lambda pair: (pair[0], pair[1]))
            total = len(ranked)
            candidate_ids = [iid for _rank, iid in ranked[:limit]]

        items: list[dict[str, Any]] = []
        for iid in candidate_ids:
            row = self._get_item_row(iid)
            name_hit = None
            if row is None or not isinstance(row.get("n"), str):
                self._ensure_names()
                assert self._names_by_id is not None
                name_hit = self._names_by_id.get(iid)
            class_id = index.get(iid) if type(index.get(iid)) is int else (name_hit[2] if name_hit else None)
            name: str | None
            quality: int | None
            if row is not None:
                raw_name = row.get("n")
                name = raw_name if isinstance(raw_name, str) else (name_hit[0] if name_hit else None)
                raw_qual = row.get("q")
                quality = raw_qual if type(raw_qual) is int else (name_hit[1] if name_hit else None)
                subclass_id = row.get("sc") if type(row.get("sc")) is int else None
                item_level = row.get("il") if type(row.get("il")) is int else None
                req_level = row.get("rl") if type(row.get("rl")) is int else None
                sell_price = row.get("sp") if type(row.get("sp")) is int else None
                buy_price = row.get("bp") if type(row.get("bp")) is int else None
                stack_size = row.get("st") if type(row.get("st")) is int else None
                bind_raw = row.get("b") if "b" in row else row.get("bd")
                bind_type = bind_raw if type(bind_raw) is int else None
                no_de = bool(row.get("xd"))
                item_prov = "mined"
            else:
                undisc = self._load_module(ITEMTREE_DIR, "Undiscovered")
                raw_urow = undisc.get(iid) if isinstance(undisc, dict) else None
                urow = raw_urow if isinstance(raw_urow, dict) else None
                if class_id is None and urow is not None and type(urow.get("c")) is int:
                    class_id = urow["c"]
                name = name_hit[0] if name_hit else None
                quality = name_hit[1] if name_hit else None
                subclass_id = urow.get("sc") if urow is not None and type(urow.get("sc")) is int else None
                item_level = None
                req_level = None
                sell_price = None
                buy_price = None
                stack_size = None
                bind_type = None
                no_de = False
                item_prov = "era" if (name_hit and name_hit[3]) else "mined"

            vendors, vendor_count = self._item_vendors(iid, buy_price)
            record: dict[str, Any] = {
                "itemId": iid,
                "name": name,
                "quality": quality,
                "classId": class_id,
                "subclassId": subclass_id,
                "itemLevel": item_level,
                "reqLevel": req_level,
                "sellPrice": sell_price,
                "buyPrice": buy_price,
                "stackSize": stack_size,
                "bindType": bind_type,
                "noDisenchant": no_de,
                "provenance": item_prov,
                "diff": self._item_diff(iid),
                "recipes": self._item_recipes(iid),
                "supplies": self._item_supplies(iid),
                "vendors": vendors,
                "vendorCount": vendor_count,
                "vendorsTruncated": vendor_count > MAX_RECIPE_LINKS,
                "quests": self._item_quests(iid),
            }
            if include_sources or include_guesses:
                sources, sources_total, sources_truncated, sources_by_tier = self._item_sources(
                    iid, include_guesses=include_guesses
                )
                record["sources"] = sources
                record["sourcesTotal"] = sources_total
                record["sourcesTruncated"] = sources_truncated
                record["sourcesByTier"] = sources_by_tier
            items.append(record)

        return {
            "meta": meta,
            "query": query,
            "itemId": item_id,
            "includeSources": include_sources,
            "includeGuesses": include_guesses,
            "items": items,
            "total": total,
            "truncated": total > limit,
        }

    def _ensure_vendor_inventory(self) -> dict[int, list[int]]:
        if self._vendor_inventory is not None:
            return self._vendor_inventory
        inv: dict[int, list[int]] = {}
        vendors = self._load_module(ITEMTREE_DATA_DIR, "ForeverVendors")
        if isinstance(vendors, dict) and isinstance(vendors.get("i"), dict):
            for iid, npcs in vendors["i"].items():
                if type(iid) is not int:
                    continue
                for npc_id in _lua_array(npcs):
                    if type(npc_id) is int:
                        inv.setdefault(npc_id, []).append(iid)
            for held in inv.values():
                held.sort()
        self._vendor_inventory = inv
        return inv

    def _zone_name_for_id(self, area_or_map_id: int | None) -> str | None:
        if area_or_map_id is None:
            return None
        places = self._load_module(ITEMTREE_DATA_DIR, "EraPlaces")
        if isinstance(places, dict):
            zmap = places.get("z")
            if isinstance(zmap, dict) and isinstance(zmap.get(area_or_map_id), str):
                return zmap[area_or_map_id]
        return None

    def find_npc(
        self,
        *,
        query: str | None = None,
        npc_id: int | None = None,
        zone: str | None = None,
        limit: int = 10,
    ) -> dict[str, Any]:
        meta = self.meta()
        creatures = self._load_module(ITEMTREE_DATA_DIR, "Creatures")
        raw_c_rows = creatures.get("c") if isinstance(creatures, dict) else None
        c_rows = raw_c_rows if isinstance(raw_c_rows, dict) else {}
        c_strings = creatures.get("s") if isinstance(creatures, dict) else None
        vendors = self._load_module(ITEMTREE_DATA_DIR, "ForeverVendors")
        raw_v_rows = vendors.get("v") if isinstance(vendors, dict) else None
        v_rows = raw_v_rows if isinstance(raw_v_rows, dict) else {}
        v_strings = vendors.get("s") if isinstance(vendors, dict) else None
        vendor_inv = self._ensure_vendor_inventory()
        boss_by_creature, _ = self._ensure_boss_indexes()

        all_ids: set[int] = set()
        if npc_id is not None:
            if npc_id in c_rows or npc_id in v_rows or npc_id in boss_by_creature or npc_id in vendor_inv:
                all_ids.add(npc_id)
        else:
            all_ids.update(cid for cid in c_rows if type(cid) is int)
            all_ids.update(cid for cid in v_rows if type(cid) is int)
            all_ids.update(boss_by_creature)
            all_ids.update(vendor_inv)

        needle = query.strip().casefold() if query is not None else None
        zone_needle = zone.strip().casefold() if zone is not None else None
        ranked: list[tuple[int, int, dict[str, Any]]] = []

        for cid in sorted(all_ids):
            raw_crow = c_rows.get(cid)
            crow = raw_crow if isinstance(raw_crow, dict) else None
            raw_vrow = v_rows.get(cid)
            vrow = raw_vrow if isinstance(raw_vrow, dict) else None
            brow = boss_by_creature.get(cid)

            name = _string_at(c_strings, crow.get("n")) if crow else None
            if not name and vrow:
                name = _string_at(v_strings, vrow.get("n"))
            if not name and brow:
                name = brow.get("name")
            title = _string_at(c_strings, crow.get("ti")) if crow else None

            rank = 0
            if needle is not None:
                name_rank = _match_rank(name, needle) if name else None
                title_rank = _match_rank(title, needle) if title else None
                candidates = [r for r in (name_rank, title_rank) if r is not None]
                if not candidates:
                    continue
                rank = min(candidates)

            zones: list[dict[str, Any]] = []
            zone_texts: list[str] = []
            if crow:
                tz = _string_at(c_strings, crow.get("tz"))
                if tz:
                    zones.append({"name": tz, "provenance": "mined"})
                    zone_texts.append(tz)
                sp = _lua_array(crow.get("sp"))
                for idx in range(0, len(sp) - 2, 3):
                    m_id, x_raw, y_raw = sp[idx], sp[idx + 1], sp[idx + 2]
                    if type(m_id) is int and type(x_raw) is int and type(y_raw) is int:
                        zname = self._zone_name_for_id(m_id)
                        zones.append(
                            {
                                "mapId": m_id,
                                "name": zname,
                                "x": round(x_raw / 10.0, 1),
                                "y": round(y_raw / 10.0, 1),
                                "provenance": "mined",
                            }
                        )
                        if zname:
                            zone_texts.append(zname)
            if vrow:
                zname = self._zone_name_for_id(vrow.get("a") if type(vrow.get("a")) is int else vrow.get("m"))
                zones.append(
                    {
                        "areaId": vrow.get("a") if type(vrow.get("a")) is int else None,
                        "mapId": vrow.get("m") if type(vrow.get("m")) is int else None,
                        "name": zname,
                        "x": vrow.get("x") if isinstance(vrow.get("x"), (int, float)) else None,
                        "y": vrow.get("y") if isinstance(vrow.get("y"), (int, float)) else None,
                        "provenance": "mined",
                    }
                )
                if zname:
                    zone_texts.append(zname)
            if brow and brow.get("place"):
                zones.append({"name": brow["place"], "provenance": "era"})
                zone_texts.append(brow["place"])

            if zone_needle is not None:
                if not any(zone_needle in zt.casefold() for zt in zone_texts):
                    continue

            lo = crow.get("lo") if crow and type(crow.get("lo")) is int else (brow.get("minLevel") if brow else None)
            hi = crow.get("hi") if crow and type(crow.get("hi")) is int else (brow.get("maxLevel") if brow else None)
            level_range = {"min": lo, "max": hi} if (lo is not None or hi is not None) else None
            raw_kind = crow.get("k") if crow else None
            classification = CREATURE_CLASSIFICATIONS.get(raw_kind) if type(raw_kind) is int else None

            inv_ids = vendor_inv.get(cid, [])
            boss_loot_rows = brow["loot"] if brow else []
            prov = "mined" if (crow is not None or vrow is not None or bool(inv_ids)) else "era"

            ranked.append(
                (
                    rank,
                    cid,
                    {
                        "npcId": cid,
                        "name": name,
                        "title": title,
                        "classification": classification,
                        "levelRange": level_range,
                        "zones": zones[:MAX_DETAIL_ITEMS],
                        "zonesTotal": len(zones),
                        "zonesTruncated": len(zones) > MAX_DETAIL_ITEMS,
                        "isVendor": vrow is not None or bool(inv_ids),
                        "vendorInventoryIds": inv_ids,
                        "bossLootRaw": boss_loot_rows,
                        "provenance": prov,
                    },
                )
            )

        ranked.sort(key=lambda item: (item[0], item[1]))
        total = len(ranked)
        npcs: list[dict[str, Any]] = []
        for _rank, _cid, record in ranked[:limit]:
            inv_ids = record.pop("vendorInventoryIds")
            boss_raw = record.pop("bossLootRaw")
            vendor_items: list[dict[str, Any]] = []
            for iid in inv_ids[:MAX_DETAIL_ITEMS]:
                row = self._get_item_row(iid)
                vendor_items.append(
                    {
                        "itemId": iid,
                        "name": self.item_name(iid),
                        "buyPrice": row.get("bp") if row and type(row.get("bp")) is int else None,
                        "provenance": "mined",
                    }
                )
            boss_items: list[dict[str, Any]] = []
            for entry in boss_raw[:MAX_DETAIL_ITEMS]:
                boss_items.append(
                    {
                        "itemId": entry["itemId"],
                        "name": self.item_name(entry["itemId"]),
                        "dropPercent": entry["dropPercent"],
                        "questOnly": entry["questOnly"],
                        "provenance": "era",
                    }
                )
            record["vendorInventory"] = vendor_items
            record["vendorInventoryTotal"] = len(inv_ids)
            record["vendorInventoryTruncated"] = len(inv_ids) > MAX_DETAIL_ITEMS
            record["bossLoot"] = boss_items
            record["bossLootTotal"] = len(boss_raw)
            record["bossLootTruncated"] = len(boss_raw) > MAX_DETAIL_ITEMS
            npcs.append(record)

        return {
            "meta": meta,
            "query": query,
            "npcId": npc_id,
            "zone": zone,
            "npcs": npcs,
            "total": total,
            "truncated": total > limit,
        }

    def _ensure_quest_xp(self) -> dict[int, dict[str, Any]]:
        if self._quest_xp_cache is None:
            mod = self._load_module(ITEMTREE_DATA_DIR, "QuestXP")
            raw = mod.get("x") if isinstance(mod, dict) else ""
            self._quest_xp_cache = parse_quest_xp(raw) if isinstance(raw, str) else {}
        return self._quest_xp_cache

    def _ensure_stale_by_quest(self) -> dict[int, list[dict[str, Any]]]:
        if self._stale_by_quest is not None:
            return self._stale_by_quest
        index: dict[int, list[dict[str, Any]]] = {}
        mod = self._load_module(ITEMTREE_DATA_DIR, "StaleAfter")
        if isinstance(mod, dict):
            for iid, entry in mod.items():
                if type(iid) is not int or not isinstance(entry, dict):
                    continue
                kind = entry.get("k")
                level = entry.get("l") if type(entry.get("l")) is int else None
                for qid in _lua_array(entry.get("q")):
                    if type(qid) is int:
                        index.setdefault(qid, []).append(
                            {
                                "itemId": iid,
                                "kind": kind,
                                "level": level,
                                "provenance": "mined",
                            }
                        )
        self._stale_by_quest = index
        return index

    def _quest_record(self, quest_id: int) -> dict[str, Any] | None:
        xp_map = self._ensure_quest_xp()
        rewards_mod = self._load_module(ITEMTREE_DIR, "QuestRewards")
        starts_by_quest = self._ensure_quest_starts_by_quest()
        player_mod = self._load_module(ITEMTREE_DATA_DIR, "PlayerSources")
        predicted_mod = self._load_module(ITEMTREE_DATA_DIR, "QuestsPredicted")
        stale_by_quest = self._ensure_stale_by_quest()

        xp_row = xp_map.get(quest_id)
        rew_row = rewards_mod.get(quest_id) if isinstance(rewards_mod, dict) else None
        start_items = starts_by_quest.get(quest_id, [])
        raw_pq_map = player_mod.get("q") if isinstance(player_mod, dict) else None
        pq_map = raw_pq_map if isinstance(raw_pq_map, dict) else {}
        raw_pq_row = pq_map.get(quest_id)
        pq_row = raw_pq_row if isinstance(raw_pq_row, dict) else None
        stale_rows = stale_by_quest.get(quest_id, [])

        pred_facts_raw = (
            predicted_mod["facts"].get(quest_id)
            if isinstance(predicted_mod, dict) and isinstance(predicted_mod.get("facts"), dict)
            else None
        )
        pred_obj_raw = (
            predicted_mod["objectives"].get(quest_id)
            if isinstance(predicted_mod, dict) and isinstance(predicted_mod.get("objectives"), dict)
            else None
        )
        pred_rew_raw = (
            predicted_mod["rewards"].get(quest_id)
            if isinstance(predicted_mod, dict) and isinstance(predicted_mod.get("rewards"), dict)
            else None
        )
        pred_choice_raw = (
            predicted_mod["choices"].get(quest_id)
            if isinstance(predicted_mod, dict) and isinstance(predicted_mod.get("choices"), dict)
            else None
        )

        if (
            xp_row is None
            and rew_row is None
            and not start_items
            and pq_row is None
            and not stale_rows
            and pred_facts_raw is None
            and pred_obj_raw is None
            and pred_rew_raw is None
            and pred_choice_raw is None
        ):
            return None

        title: str | None = None
        if pq_row and isinstance(pq_row.get("t"), str):
            title = pq_row["t"]

        pred_facts: dict[str, int] = {}
        if pred_facts_raw is not None:
            nums = _parse_int_list(pred_facts_raw)
            for idx, field_name in enumerate(("level", "requiredLevel", "side", "uiMap", "money", "xp", "classes")):
                if idx < len(nums) and nums[idx] > 0:
                    pred_facts[field_name] = nums[idx]

        xp_info: dict[str, Any] | None = None
        if xp_row is not None:
            xp_info = {"xp": xp_row["xp"], "level": xp_row["level"], "provenance": "mined"}
            if "alt" in xp_row:
                xp_info["alt"] = xp_row["alt"]
        elif "xp" in pred_facts:
            xp_info = {
                "xp": pred_facts["xp"],
                "level": pred_facts.get("level"),
                "provenance": "predicted",
            }

        level = xp_row["level"] if xp_row is not None else pred_facts.get("level")

        rewards: list[dict[str, Any]] = []
        seen_rewards: set[tuple[int, bool]] = set()
        if isinstance(rew_row, dict):
            for iid in _lua_array(rew_row.get(1)):
                if type(iid) is int:
                    rewards.append(
                        {"itemId": iid, "name": self.item_name(iid), "choice": False, "provenance": "mined"}
                    )
                    seen_rewards.add((iid, False))
            for iid in _lua_array(rew_row.get(2)):
                if type(iid) is int:
                    rewards.append(
                        {"itemId": iid, "name": self.item_name(iid), "choice": True, "provenance": "mined"}
                    )
                    seen_rewards.add((iid, True))
        if pq_row:
            for iid in _lua_array(pq_row.get("r")):
                if type(iid) is int and (iid, False) not in seen_rewards and (iid, True) not in seen_rewards:
                    rewards.append(
                        {"itemId": iid, "name": self.item_name(iid), "choice": False, "provenance": "player"}
                    )
                    seen_rewards.add((iid, False))
        for raw_list, is_choice in ((pred_rew_raw, False), (pred_choice_raw, True)):
            if raw_list is not None:
                for iid in _parse_int_list(raw_list):
                    if iid > 0 and (iid, is_choice) not in seen_rewards:
                        rewards.append(
                            {
                                "itemId": iid,
                                "name": self.item_name(iid),
                                "choice": is_choice,
                                "provenance": "predicted",
                            }
                        )
                        seen_rewards.add((iid, is_choice))

        started_by = [
            {"itemId": iid, "name": self.item_name(iid), "provenance": "mined"}
            for iid in sorted(start_items)
        ]

        required_items: list[dict[str, Any]] = []
        seen_required: set[int] = set()
        if pq_row:
            needs = _lua_array(pq_row.get("n"))
            for idx in range(0, len(needs) - 1, 2):
                iid, count = needs[idx], needs[idx + 1]
                if type(iid) is int and type(count) is int:
                    required_items.append(
                        {
                            "itemId": iid,
                            "name": self.item_name(iid),
                            "count": count,
                            "provenance": "player",
                        }
                    )
                    seen_required.add(iid)
        if pred_obj_raw is not None:
            nums = _parse_int_list(pred_obj_raw)
            for idx in range(0, len(nums) - 2, 3):
                kind, obj_id, count = nums[idx], nums[idx + 1], nums[idx + 2]
                if kind == 3 and obj_id > 0 and obj_id not in seen_required:
                    required_items.append(
                        {
                            "itemId": obj_id,
                            "name": self.item_name(obj_id),
                            "count": count if count > 0 else 1,
                            "provenance": "predicted",
                        }
                    )
                    seen_required.add(obj_id)

        has_mined = xp_row is not None or rew_row is not None or bool(start_items) or bool(stale_rows)
        has_player = pq_row is not None
        provenance = "mined" if has_mined else ("player" if has_player else "predicted")

        return {
            "questId": quest_id,
            "title": title,
            "level": level,
            "xp": xp_info,
            "rewards": rewards[:MAX_DETAIL_ITEMS],
            "rewardsTotal": len(rewards),
            "rewardsTruncated": len(rewards) > MAX_DETAIL_ITEMS,
            "startedByItems": started_by[:MAX_DETAIL_ITEMS],
            "startedByItemsTotal": len(started_by),
            "startedByItemsTruncated": len(started_by) > MAX_DETAIL_ITEMS,
            "requiredItems": required_items[:MAX_DETAIL_ITEMS],
            "requiredItemsTotal": len(required_items),
            "requiredItemsTruncated": len(required_items) > MAX_DETAIL_ITEMS,
            "staleAfter": stale_rows[:MAX_DETAIL_ITEMS],
            "staleAfterTotal": len(stale_rows),
            "staleAfterTruncated": len(stale_rows) > MAX_DETAIL_ITEMS,
            "provenance": provenance,
        }

    def find_quest(
        self,
        *,
        query: str | None = None,
        quest_id: int | None = None,
        item_id: int | None = None,
        limit: int = 10,
    ) -> dict[str, Any]:
        meta = self.meta()
        candidate_ids: set[int] | None = None

        if quest_id is not None:
            candidate_ids = {quest_id}

        if item_id is not None:
            item_qids: set[int] = set()
            for qid, _choice in self._ensure_quest_rewards_by_item().get(item_id, []):
                item_qids.add(qid)
            starts_mod = self._load_module(ITEMTREE_DATA_DIR, "QuestStarts")
            if isinstance(starts_mod, dict) and item_id in starts_mod:
                raw_s = starts_mod[item_id]
                if type(raw_s) is int:
                    item_qids.add(raw_s)
                else:
                    item_qids.update(q for q in _lua_array(raw_s) if type(q) is int)
            for rec in self._ensure_player_quests_by_item().get(item_id, []):
                item_qids.add(rec["questId"])
            for rec in self._ensure_predicted_quests_by_item().get(item_id, []):
                item_qids.add(rec["questId"])
            stale_mod = self._load_module(ITEMTREE_DATA_DIR, "StaleAfter")
            if isinstance(stale_mod, dict) and isinstance(stale_mod.get(item_id), dict):
                item_qids.update(q for q in _lua_array(stale_mod[item_id].get("q")) if type(q) is int)
            candidate_ids = item_qids if candidate_ids is None else (candidate_ids & item_qids)

        ranked: list[tuple[int, int]] = []
        if query is not None:
            needle = query.strip().casefold()
            player_mod = self._load_module(ITEMTREE_DATA_DIR, "PlayerSources")
            raw_pq_map = player_mod.get("q") if isinstance(player_mod, dict) else None
            pq_map = raw_pq_map if isinstance(raw_pq_map, dict) else {}
            search_pool = candidate_ids if candidate_ids is not None else {
                qid for qid in pq_map if type(qid) is int
            }
            for qid in sorted(search_pool):
                entry = pq_map.get(qid)
                title = entry.get("t") if isinstance(entry, dict) and isinstance(entry.get("t"), str) else None
                if title:
                    rank = _match_rank(title, needle)
                    if rank is not None:
                        ranked.append((rank, qid))
            ranked.sort(key=lambda pair: (pair[0], pair[1]))
        elif candidate_ids is not None:
            ranked = [(0, qid) for qid in sorted(candidate_ids)]

        quests: list[dict[str, Any]] = []
        valid_ids: list[int] = []
        for _rank, qid in ranked:
            quest_rec = self._quest_record(qid)
            if quest_rec is not None:
                valid_ids.append(qid)
                if len(quests) < limit:
                    quests.append(quest_rec)

        total = len(valid_ids)
        return {
            "meta": meta,
            "query": query,
            "questId": quest_id,
            "itemId": item_id,
            "quests": quests,
            "total": total,
            "truncated": total > limit,
        }

    def price_enrichment(self, item_id: int) -> dict[str, Any] | None:
        if not self.is_installed():
            return None
        row = self._get_item_row(item_id)
        name = row.get("n") if row and isinstance(row.get("n"), str) else self.item_name(item_id)
        if row is None and name is None:
            return None
        sell_price = row.get("sp") if row and type(row.get("sp")) is int else None
        buy_price = row.get("bp") if row and type(row.get("bp")) is int else None
        vendors, vendor_count = self._item_vendors(item_id, buy_price)
        return {
            "name": name,
            "sellPrice": sell_price,
            "buyPrice": buy_price,
            "foreverVendorBuyPrice": buy_price if vendor_count > 0 else None,
            "vendorCount": vendor_count,
            "vendors": vendors[:5],
            "vendorsTruncated": vendor_count > 5,
            "provenance": "mined",
        }
