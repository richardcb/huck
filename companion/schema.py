from __future__ import annotations

import math
from typing import Any, Mapping

from companion import ADDON_NAME, SCHEMA_VERSION
from companion.history import (
    DISENCHANT_SCHEMA_VERSION,
    LEDGER_CONFIDENCE,
    LEDGER_FORBIDDEN_KEYS,
    LEDGER_SCALAR_LEN,
    LEDGER_SCHEMA_VERSION,
    LEDGER_SOURCES,
    TELEMETRY_SCHEMA_VERSION,
    CharacterKey,
    CloseReason,
    ComponentTimes,
    CopperPerHour,
    ObservationFlags,
    ProvidedRates,
    RateUnavailable,
    Record,
    RecordId,
    RecordRole,
    TelemetryBatch,
    XpExact,
    XpIncomplete,
    XpPerHour,
    sanitize_token,
)
from companion.legacy import LEGACY_ADDON_NAME

TRIGGERS = frozenset(
    {
        "login",
        "reload",
        "logout",
        "slash",
        "bank_open",
        "bank_changed",
        "trade_skill",
        "zone",
        "instance",
    }
)
SNAPSHOT_SECTIONS = (
    "client",
    "character",
    "location",
    "equipment",
    "bags",
    "bank",
    "skills",
    "quests",
    "talents",
    "reputations",
)
OPTIONAL_TABLE_SECTIONS = (
    "recipes",
    "completedQuests",
    "prices",
    "wealth",
    "professions",
    "characterProgress",
    "ledgerView",
    "advice",
)
LIST_SECTIONS = frozenset({"equipment", "skills", "quests", "reputations"})
TABLE_SECTIONS = frozenset({"client", "character", "location", "bags", "bank", "talents"})
LIST_KEYS = frozenset(
    {
        "breakdown",
        "cachedSections",
        "currency",
        "currencyInfos",
        "details",
        "equipment",
        "factions",
        "groupCurrency",
        "groupDisplay",
        "groups",
        "history",
        "ids",
        "items",
        "nodes",
        "objectives",
        "purchasedTabIDs",
        "questLog",
        "quests",
        "reputations",
        "scans",
        "skills",
        "reasons",
        "sources",
        "treeIDs",
        "trees",
    }
)


class SchemaError(ValueError):
    pass


class SchemaVersionError(SchemaError):
    pass


def validate_db(raw: Mapping[str, Any]) -> dict[str, Any]:
    if not isinstance(raw, dict):
        raise SchemaError("HuckDB must be a table")
    _require_schema_version(raw.get("schemaVersion"), "root")
    latest_raw = raw.get("latest")
    latest = None if latest_raw is None else validate_snapshot(latest_raw)
    history_raw = raw.get("history")
    if "telemetry" in raw and raw.get("telemetry") is not None:
        telemetry, telemetry_error = _parse_telemetry(raw.get("telemetry"))
    else:
        telemetry, telemetry_error = None, None
    snapshot_records: list[Record] = []
    snapshot_ledger: dict[str, Any] | None = None
    snapshot_coverage: dict[str, Any] | None = None
    snapshot_disenchant: dict[str, Any] | None = None
    if isinstance(latest_raw, dict):
        session_record, snapshot_ledger, snapshot_coverage, snapshot_disenchant = _optional_snapshot_tables(
            latest_raw
        )
        if session_record is not None:
            snapshot_records.append(session_record)
    for item in _history_items(history_raw):
        if not isinstance(item, dict):
            continue
        session_record, _, _, _ = _optional_snapshot_tables(item)
        if session_record is not None:
            snapshot_records.append(session_record)
    return {
        "schemaVersion": SCHEMA_VERSION,
        "latest": latest,
        "history": _optional_history(history_raw),
        "lastError": _optional_str(raw.get("lastError")),
        "telemetry": telemetry,
        "telemetryError": telemetry_error,
        "snapshotRecords": tuple(snapshot_records),
        "snapshotLedger": snapshot_ledger,
        "snapshotPriceCoverage": snapshot_coverage,
        "snapshotDisenchant": snapshot_disenchant,
    }


def validate_snapshot(raw: Any) -> dict[str, Any]:
    if not isinstance(raw, dict):
        raise SchemaError("snapshot must be a table")
    _require_schema_version(raw.get("schemaVersion"), "snapshot")
    addon = raw.get("addon")
    if addon not in (ADDON_NAME, LEGACY_ADDON_NAME):
        raise SchemaError(f"snapshot addon must be {ADDON_NAME!r}, got {addon!r}")
    trigger = raw.get("trigger")
    if trigger not in TRIGGERS:
        raise SchemaError(f"unknown snapshot trigger {trigger!r}")
    addon_version = raw.get("addonVersion")
    if not isinstance(addon_version, str) or not addon_version:
        raise SchemaError("snapshot addonVersion must be a non-empty string")
    out: dict[str, Any] = {
        "schemaVersion": SCHEMA_VERSION,
        "addon": ADDON_NAME,
        "addonVersion": addon_version,
        "trigger": trigger,
    }
    captured_at = raw.get("capturedAt")
    if captured_at is not None and not isinstance(captured_at, str):
        raise SchemaError("capturedAt must be a string when present")
    if captured_at is not None:
        out["capturedAt"] = captured_at
    server_time = raw.get("serverTime")
    if server_time is not None and not _is_number(server_time):
        raise SchemaError("serverTime must be a number when present")
    if server_time is not None:
        out["serverTime"] = server_time
    cached_sections = raw.get("cachedSections")
    if cached_sections is not None:
        out["cachedSections"] = _as_list("cachedSections", cached_sections)
    for name in SNAPSHOT_SECTIONS:
        if name not in raw:
            raise SchemaError(f"snapshot missing {name}")
        out[name] = _section(name, raw[name])
    for name in OPTIONAL_TABLE_SECTIONS:
        if name not in raw:
            continue
        out[name] = _section(name, raw[name])
    coerced = _coerce_lists(out)
    if not isinstance(coerced, dict):
        raise SchemaError("snapshot must be a table")
    return coerced


def _require_schema_version(value: Any, where: str) -> None:
    if type(value) is int and value == SCHEMA_VERSION:
        return
    raise SchemaVersionError(
        f"unsupported {where} schemaVersion {value!r}; this watcher implements v{SCHEMA_VERSION} only"
    )


def _section(name: str, value: Any) -> Any:
    if name in LIST_SECTIONS:
        return _as_list(name, value)
    if name == "bags":
        if not isinstance(value, dict):
            raise SchemaError("bags must be a table")
        return _bags(value)
    if name == "bank":
        if not isinstance(value, dict):
            raise SchemaError("bank must be a table")
        return _bank(value)
    if name == "recipes":
        if not isinstance(value, dict):
            raise SchemaError("recipes must be a table")
        return _recipes(value)
    if name == "professions":
        if not isinstance(value, dict):
            raise SchemaError("professions must be a table")
        return _professions(value)
    if name == "characterProgress":
        if not isinstance(value, dict):
            raise SchemaError("characterProgress must be a table")
        return _character_progress(value)
    if name == "ledgerView":
        if not isinstance(value, dict):
            raise SchemaError("ledgerView must be a table")
        return _ledger_view(value)
    if name == "advice":
        if not isinstance(value, dict):
            raise SchemaError("advice must be a table")
        return _advice(value)
    if name == "completedQuests":
        if not isinstance(value, dict):
            raise SchemaError("completedQuests must be a table")
        return _completed_quests(value)
    if name == "prices":
        if not isinstance(value, dict):
            raise SchemaError("prices must be a table")
        return _prices(value)
    if name == "wealth":
        if not isinstance(value, dict):
            raise SchemaError("wealth must be a table")
        return value
    if name in TABLE_SECTIONS:
        if not isinstance(value, dict):
            raise SchemaError(f"{name} must be a table")
        return value
    raise SchemaError(f"unknown snapshot section {name}")


def _bags(value: dict[str, Any]) -> dict[str, Any]:
    out = dict(value)
    out["items"] = _as_list("bags.items", value.get("items"))
    out["bagSlotCounts"] = _optional_table("bags.bagSlotCounts", value.get("bagSlotCounts"))
    return out


def _bank(value: dict[str, Any]) -> dict[str, Any]:
    out = dict(value)
    out["items"] = _as_list("bank.items", value.get("items"))
    out["bagSlotCounts"] = _optional_table("bank.bagSlotCounts", value.get("bagSlotCounts"))
    if "purchasedTabIDs" in value:
        out["purchasedTabIDs"] = _as_list("bank.purchasedTabIDs", value.get("purchasedTabIDs"))
    return out


def _recipes(value: dict[str, Any]) -> dict[str, Any]:
    out = dict(value)
    out["items"] = _as_list("recipes.items", value.get("items"))
    if "scans" in value:
        out["scans"] = _as_list("recipes.scans", value.get("scans"))
    return out


def _professions(value: dict[str, Any]) -> dict[str, Any]:
    out = dict(value)
    out["primary"] = _as_list("professions.primary", value.get("primary"))
    out["secondary"] = _as_list("professions.secondary", value.get("secondary"))
    return out


def _ledger_view(value: dict[str, Any]) -> dict[str, Any]:
    out = dict(value)
    for name in ("session", "retained"):
        slice_raw = value.get(name)
        if isinstance(slice_raw, dict):
            copied = dict(slice_raw)
            copied["sources"] = _as_list(f"ledgerView.{name}.sources", slice_raw.get("sources"))
            copied["details"] = _as_list(f"ledgerView.{name}.details", slice_raw.get("details"))
            out[name] = copied
    return out


def _advice_item_tree(name: str, value: Any) -> dict[str, Any]:
    if not isinstance(value, dict):
        raise SchemaError(f"{name} must be a table")
    copied = dict(value)
    for field in ("tags", "questNeeds", "questStarts"):
        if field in copied:
            copied[field] = _as_list(f"{name}.{field}", copied.get(field))
    if "upToParts" in copied:
        if copied.get("upToParts") is None:
            copied.pop("upToParts", None)
        else:
            copied["upToParts"] = _optional_table(f"{name}.upToParts", copied.get("upToParts"))
    return copied


_JOURNALATOR_NUMERIC_FIELDS = (
    "successCount",
    "failureCount",
    "sellRate",
    "lastSold",
    "meanSold",
    "minSold",
    "maxSold",
    "lastBought",
    "meanBought",
)


def _advice_item_journalator(name: str, value: Any) -> dict[str, Any]:
    if not isinstance(value, dict):
        raise SchemaError(f"{name} must be a table")
    out: dict[str, Any] = {}
    for field in _JOURNALATOR_NUMERIC_FIELDS:
        if field in value:
            raw = value[field]
            if raw is None:
                continue
            if not _is_number(raw) or not math.isfinite(raw):
                raise SchemaError(f"{name}.{field} must be a finite number")
            out[field] = raw
    return out


def _advice_item_list(name: str, value: Any) -> list[Any]:
    copied: list[Any] = []
    for item in _as_list(name, value):
        if isinstance(item, dict):
            row = dict(item)
            row["reasons"] = _as_list(f"{name}.reasons", item.get("reasons"))
            if "itemTree" in item:
                if item.get("itemTree") is None:
                    row.pop("itemTree", None)
                else:
                    row["itemTree"] = _advice_item_tree(f"{name}.itemTree", item.get("itemTree"))
            if "journalator" in item:
                if item.get("journalator") is None:
                    row.pop("journalator", None)
                else:
                    row["journalator"] = _advice_item_journalator(
                        f"{name}.journalator", item.get("journalator")
                    )
            copied.append(row)
        else:
            copied.append(item)
    return copied


def _advice(value: dict[str, Any]) -> dict[str, Any]:
    out = dict(value)
    out["items"] = _advice_item_list("advice.items", value.get("items"))
    if "sweep" in value:
        out["sweep"] = _advice_item_list("advice.sweep", value.get("sweep"))
    return out


def _character_progress(value: dict[str, Any]) -> dict[str, Any]:
    out = dict(value)
    reputations = value.get("reputations")
    if isinstance(reputations, dict):
        copied = dict(reputations)
        copied["factions"] = _as_list(
            "characterProgress.reputations.factions", reputations.get("factions")
        )
        out["reputations"] = copied
    quests = value.get("quests")
    if isinstance(quests, dict):
        copied = dict(quests)
        copied["questLog"] = _as_list("characterProgress.quests.questLog", quests.get("questLog"))
        out["quests"] = copied
    return out


def _completed_quests(value: dict[str, Any]) -> dict[str, Any]:
    out = dict(value)
    if "ids" in value:
        out["ids"] = _as_list("completedQuests.ids", value.get("ids"))
    return out


def _prices(value: dict[str, Any]) -> dict[str, Any]:
    out = dict(value)
    out["items"] = _as_list("prices.items", value.get("items"))
    return out


def _coerce_lists(value: Any, key: str | None = None) -> Any:
    if key == "upToParts" and isinstance(value, dict):
        return dict(value)
    if key in LIST_KEYS:
        if value is None:
            return []
        if isinstance(value, list):
            return [_coerce_lists(item) for item in value]
        if isinstance(value, dict):
            converted = _ordered_from_keyed(value)
            if converted is not None:
                return [_coerce_lists(item) for item in converted]
            if any(_list_index(child) is not None for child in value):
                raise SchemaError(f"{key} must be a list")
            return {child: _coerce_lists(item, child) for child, item in value.items()}
        raise SchemaError(f"{key} must be a list")
    if isinstance(value, dict):
        return {child: _coerce_lists(item, child) for child, item in value.items()}
    if isinstance(value, list):
        return [_coerce_lists(item) for item in value]
    return value


def _as_list(name: str, value: Any) -> list[Any]:
    if value is None:
        return []
    if isinstance(value, list):
        return value
    if isinstance(value, dict):
        converted = _ordered_from_keyed(value)
        if converted is not None:
            return converted
    raise SchemaError(f"{name} must be a list")


def _ordered_from_keyed(value: dict[Any, Any]) -> list[Any] | None:
    if not value:
        return []
    items: dict[int, Any] = {}
    for key, item in value.items():
        index = _list_index(key)
        if index is None:
            return None
        items[index] = item
    return [items[index] for index in sorted(items)]


def _list_index(key: Any) -> int | None:
    if type(key) is int and key >= 1:
        return key
    if isinstance(key, str) and key.isdigit():
        index = int(key)
        if index >= 1 and str(index) == key:
            return index
    return None


def _optional_table(name: str, value: Any) -> dict[str, Any]:
    if value is None:
        return {}
    if isinstance(value, dict):
        return value
    raise SchemaError(f"{name} must be a table")


def _optional_history(value: Any) -> list[dict[str, Any]]:
    if value is None:
        return []
    if isinstance(value, list):
        rows = value
    elif isinstance(value, dict):
        converted = _ordered_from_keyed(value)
        if converted is None:
            raise SchemaError("history must be a list")
        rows = converted
    else:
        raise SchemaError("history must be a list")
    return [validate_snapshot(item) for item in rows]


def _optional_str(value: Any) -> str | None:
    if value is None:
        return None
    if not isinstance(value, str):
        raise SchemaError("lastError must be a string when present")
    return value


def _is_number(value: Any) -> bool:
    return type(value) in (int, float)


class _TelemetryInvalid(Exception):
    def __init__(self, reason: str, message: str) -> None:
        super().__init__(message)
        self.reason = reason
        self.message = message


_RECORD_KEYS = frozenset(
    {
        "character",
        "generation",
        "sequence",
        "sessionId",
        "role",
        "observedAt",
        "sessionSeconds",
        "netCashCopper",
        "xpGained",
        "xpSequenceComplete",
        "goldPerHourCopper",
        "xpPerHour",
        "valid",
        "cached",
        "gap",
        "cashBaselineValid",
        "coverageSufficient",
        "xpMeaningful",
        "moneyCopper",
        "level",
        "xp",
        "xpMax",
        "zone",
        "moneyAt",
        "xpAt",
        "inventoryAt",
        "pricesAt",
        "snapshotCapturedAt",
        "snapshotTrigger",
        "close",
        "ledgerCopper",
        "source",
        "confidence",
        "coalesced",
        "evidenceCount",
        "moneyAfterCopper",
        "itemsValue",
        "netWorthCopper",
        "cashIncomplete",
        "valuationAt",
    }
)
_CLOSE_REASONS = frozenset({"open", "logout", "abandoned", "complete"})
_ROLES = {
    "sample": RecordRole.SAMPLE,
    "checkpoint": RecordRole.CHECKPOINT,
    "summary": RecordRole.SUMMARY,
    "ledger": RecordRole.LEDGER,
    "snapshot": RecordRole.SNAPSHOT,
}
_COUNT_FIELDS = (
    "priced",
    "unpriced",
    "stale",
    "unknownAge",
    "queried",
    "omitted",
    "cap",
    "noQuote",
    "queriedNoPrice",
    "vendorFallback",
    "capOmitted",
    "owned",
    "staleAfterDays",
)
_FLAG_FIELDS = ("providerPresent",)


def _history_items(value: Any) -> list[Any]:
    if value is None:
        return []
    if isinstance(value, list):
        return value
    if isinstance(value, dict):
        converted = _ordered_from_keyed(value)
        if converted is not None:
            return converted
    return []


def _parse_telemetry(raw: Any) -> tuple[TelemetryBatch | None, dict[str, str] | None]:
    try:
        return _parse_telemetry_table(raw), None
    except _TelemetryInvalid as err:
        reason = err.reason
        if reason != "unsupported_version":
            reason = "invalid"
        return None, {"reason": reason, "message": err.message}


def _parse_telemetry_table(raw: Any) -> TelemetryBatch:
    if not isinstance(raw, dict):
        raise _TelemetryInvalid("invalid", "telemetry must be a table")
    version = raw.get("schemaVersion")
    if type(version) is not int:
        raise _TelemetryInvalid("invalid", "telemetry schemaVersion must be an integer")
    if version != TELEMETRY_SCHEMA_VERSION:
        raise _TelemetryInvalid("unsupported_version", f"unsupported telemetry schemaVersion {version}")
    rows = _record_rows(raw.get("records"))
    records = tuple(_parse_record(row) for row in rows)
    return TelemetryBatch(schema_version=TELEMETRY_SCHEMA_VERSION, records=records)


def _record_rows(value: Any) -> list[Any]:
    if isinstance(value, list):
        return value
    if isinstance(value, dict):
        converted = _ordered_from_keyed(value)
        if converted is not None:
            return converted
    raise _TelemetryInvalid("invalid", "telemetry records must be a list")


def parse_snapshot_ledger(raw: Any) -> dict[str, Any] | None:
    if not isinstance(raw, dict):
        return None
    version = raw.get("schemaVersion")
    if type(version) is not int or version != LEDGER_SCHEMA_VERSION:
        return None
    rows = _ledger_evidence_rows(raw.get("records"))
    if rows is None:
        return None
    parsed: list[dict[str, Any]] = []
    for row in rows:
        item = _parse_ledger_evidence_row(row)
        if item is not None:
            parsed.append(item)
    out: dict[str, Any] = {"schemaVersion": LEDGER_SCHEMA_VERSION, "records": parsed}
    for name in ("observedDeltaCopper", "attributedCopper", "unknownCopper"):
        value = raw.get(name)
        if type(value) is int:
            out[name] = value
    for name in ("complete", "truncated", "gap"):
        value = raw.get(name)
        if type(value) is bool:
            out[name] = value
    return out


def _ledger_evidence_rows(value: Any) -> list[Any] | None:
    if value is None:
        return []
    if isinstance(value, list):
        return value
    if isinstance(value, dict):
        converted = _ordered_from_keyed(value)
        if converted is not None:
            return converted
    return None


def _parse_ledger_evidence_row(row: Any) -> dict[str, Any] | None:
    if not isinstance(row, dict):
        return None
    copper = row.get("copper")
    if type(copper) is not int:
        return None
    source = row.get("source")
    if source not in LEDGER_SOURCES:
        source = "unknown"
    confidence = row.get("confidence")
    if confidence not in LEDGER_CONFIDENCE:
        confidence = "unknown"
    out: dict[str, Any] = {"copper": copper, "source": source, "confidence": confidence}
    sequence = row.get("sequence")
    if type(sequence) is int:
        out["sequence"] = sequence
    observed_at = row.get("observedAt")
    if isinstance(observed_at, str):
        out["observedAt"] = observed_at
    money_after = row.get("moneyAfter")
    if money_after is None:
        money_after = row.get("moneyAfterCopper")
    if type(money_after) is int:
        out["moneyAfter"] = money_after
    coalesced = row.get("coalesced")
    if type(coalesced) is bool:
        out["coalesced"] = coalesced
    evidence_count = row.get("evidenceCount")
    if type(evidence_count) is int:
        out["evidenceCount"] = evidence_count
    money_events = row.get("moneyEventCount")
    if type(money_events) is int:
        out["moneyEventCount"] = money_events
    window_ms = row.get("windowMs")
    if type(window_ms) is int:
        out["windowMs"] = window_ms
    kinds = _evidence_kinds(row.get("evidenceKinds"))
    if kinds:
        out["evidenceKinds"] = kinds
    return out


def _evidence_kinds(value: Any) -> list[str]:
    if value is None:
        return []
    if isinstance(value, dict):
        converted = _ordered_from_keyed(value)
        value = converted if converted is not None else []
    if not isinstance(value, list):
        return []
    kinds: list[str] = []
    for item in value:
        if not isinstance(item, str):
            continue
        if item in LEDGER_FORBIDDEN_KEYS:
            continue
        if len(item) > 40 or item[:1] < "a" or item[:1] > "z":
            continue
        allowed = True
        for char in item:
            if not ("a" <= char <= "z" or "0" <= char <= "9" or char == "_"):
                allowed = False
                break
        if allowed:
            kinds.append(item)
    return kinds


_DISENCHANT_INTS = (
    "itemCount",
    "readyCount",
    "pendingCount",
    "failedCount",
    "candidateCount",
    "blockedCount",
    "coveredCount",
    "enchantingSkill",
    "enchantingSkillMax",
)
_DISENCHANT_FLAGS = (
    "tableValidated",
    "optedIn",
    "enchantingPresent",
    "disenchantKnown",
    "truncated",
)
_DISENCHANT_STRINGS = (
    "tableVersion",
    "tableStatus",
    "blockedReason",
    "disenchantSpellApi",
    "scannedAt",
    "ruleset",
)
_DISENCHANT_FORBIDDEN = frozenset(
    {"guid", "token", "name", "link", "hyperlink", "text", "playerName", "body", "subject"}
)


def parse_snapshot_disenchant(raw: Any) -> dict[str, Any] | None:
    if not isinstance(raw, dict):
        return None
    version = raw.get("schemaVersion")
    if type(version) is not int or version != DISENCHANT_SCHEMA_VERSION:
        return None
    out: dict[str, Any] = {"schemaVersion": DISENCHANT_SCHEMA_VERSION}
    for name in _DISENCHANT_INTS:
        value = raw.get(name)
        if type(value) is int:
            out[name] = value
    for name in _DISENCHANT_FLAGS:
        value = raw.get(name)
        if type(value) is bool:
            out[name] = value
    for name in _DISENCHANT_STRINGS:
        value = raw.get(name)
        if isinstance(value, str):
            out[name] = value[:LEDGER_SCALAR_LEN]
    client = raw.get("client")
    if isinstance(client, dict):
        copied: dict[str, Any] = {}
        build = client.get("buildVersion")
        interface = client.get("interface")
        if isinstance(build, str):
            copied["buildVersion"] = build[:LEDGER_SCALAR_LEN]
        if type(interface) is int:
            copied["interface"] = interface
        if copied:
            out["client"] = copied
    items = _disenchant_items(raw.get("items"))
    if items is not None:
        out["items"] = items
    apis = _disenchant_apis(raw.get("apis"))
    if apis:
        out["apis"] = apis
    unavailable = _disenchant_unavailable(raw.get("unavailable"))
    if unavailable:
        out["unavailable"] = unavailable
    return out


def _disenchant_items(value: Any) -> list[dict[str, Any]] | None:
    if value is None:
        return []
    if isinstance(value, dict):
        converted = _ordered_from_keyed(value)
        value = converted if converted is not None else None
    if not isinstance(value, list):
        return None
    rows: list[dict[str, Any]] = []
    for item in value:
        parsed = _disenchant_item_row(item)
        if parsed is not None:
            rows.append(parsed)
    return rows


def _disenchant_item_row(row: Any) -> dict[str, Any] | None:
    if not isinstance(row, dict):
        return None
    item_id = row.get("itemId")
    if type(item_id) is not int:
        return None
    out: dict[str, Any] = {"itemId": item_id}
    for name in ("quality", "itemLevel", "classID", "subclassID", "requiredSkill"):
        value = row.get(name)
        if type(value) is int:
            out[name] = value
    for name in ("bound", "ready", "failed"):
        value = row.get(name)
        if type(value) is bool:
            out[name] = value
    for name in ("location", "eligibility", "reason", "yieldStatus"):
        value = row.get(name)
        if isinstance(value, str) and name not in _DISENCHANT_FORBIDDEN:
            out[name] = value[:LEDGER_SCALAR_LEN]
    return out


def _disenchant_apis(value: Any) -> list[dict[str, Any]]:
    if value is None:
        return []
    if isinstance(value, dict):
        converted = _ordered_from_keyed(value)
        value = converted if converted is not None else []
    if not isinstance(value, list):
        return []
    rows: list[dict[str, Any]] = []
    for item in value:
        if not isinstance(item, dict):
            continue
        name = item.get("name")
        present = item.get("present")
        if not isinstance(name, str) or type(present) is not bool:
            continue
        if name in _DISENCHANT_FORBIDDEN:
            continue
        row: dict[str, Any] = {"name": name[:LEDGER_SCALAR_LEN], "present": present}
        extra = item.get("extra")
        if type(extra) is int or type(extra) is bool:
            row["extra"] = extra
        elif isinstance(extra, str):
            row["extra"] = extra[:LEDGER_SCALAR_LEN]
        rows.append(row)
    return rows


def _disenchant_unavailable(value: Any) -> list[str]:
    if value is None:
        return []
    if isinstance(value, dict):
        converted = _ordered_from_keyed(value)
        value = converted if converted is not None else []
    if not isinstance(value, list):
        return []
    names: list[str] = []
    for item in value:
        if isinstance(item, str) and item not in _DISENCHANT_FORBIDDEN:
            names.append(item[:LEDGER_SCALAR_LEN])
    return names


def _optional_snapshot_tables(
    raw: Mapping[str, Any],
) -> tuple[Record | None, dict[str, Any] | None, dict[str, Any] | None, dict[str, Any] | None]:
    session_record: Record | None = None
    if "session" in raw:
        session = raw.get("session")
        if isinstance(session, dict):
            try:
                session_record = _parse_record(session)
            except _TelemetryInvalid:
                session_record = None
    ledger: dict[str, Any] | None = None
    if "ledger" in raw:
        ledger = parse_snapshot_ledger(raw.get("ledger"))
    coverage: dict[str, Any] | None = None
    if "priceCoverage" in raw:
        coverage_raw = raw.get("priceCoverage")
        if isinstance(coverage_raw, dict) and _coverage_ok(coverage_raw):
            coverage = coverage_raw
    disenchant: dict[str, Any] | None = None
    if "disenchant" in raw:
        disenchant = parse_snapshot_disenchant(raw.get("disenchant"))
    return session_record, ledger, coverage, disenchant


def _coverage_ok(raw: Mapping[str, Any]) -> bool:
    for name in _COUNT_FIELDS:
        if name in raw and type(raw.get(name)) is not int:
            return False
    for name in _FLAG_FIELDS:
        if name in raw and type(raw.get(name)) is not bool:
            return False
    return True


def _parse_record(row: Any) -> Record:
    if not isinstance(row, dict):
        raise _TelemetryInvalid("invalid", "telemetry record must be a table")
    character = _parse_character(row.get("character"))
    generation = _required_index(row.get("generation"), "generation")
    sequence = _required_index(row.get("sequence"), "sequence")
    session_id = row.get("sessionId")
    if not isinstance(session_id, str) or session_id == "":
        raise _TelemetryInvalid("invalid", "telemetry record sessionId must be a non-empty string")
    role_name = row.get("role")
    if not isinstance(role_name, str) or role_name not in _ROLES:
        raise _TelemetryInvalid("invalid", "telemetry record role is missing or unknown")
    role = _ROLES[role_name]
    net_cash = _optional_int(row, "netCashCopper")
    xp_complete = _flag(row, "xpSequenceComplete", False)
    if xp_complete:
        gained = row.get("xpGained")
        if type(gained) is not int:
            raise _TelemetryInvalid("invalid", "telemetry xpGained must be an integer when the sequence is complete")
        xp_gain: XpExact | XpIncomplete = XpExact(gained)
    else:
        xp_gain = XpIncomplete()
    flags = ObservationFlags(
        valid=_flag(row, "valid", True),
        cached=_flag(row, "cached", False),
        gap=_flag(row, "gap", False),
        xp_sequence_complete=xp_complete,
        cash_baseline_valid=_flag(row, "cashBaselineValid", net_cash is not None),
        coverage_sufficient=_flag(row, "coverageSufficient", True),
        xp_meaningful=_flag(row, "xpMeaningful", True),
    )
    close = _optional_close(row.get("close"))
    return Record(
        record=RecordId(character, generation, sequence),
        role=role,
        session_id=session_id,
        observed_at=_optional_str_field(row, "observedAt"),
        session_seconds=_optional_int(row, "sessionSeconds"),
        net_cash_copper=net_cash,
        xp=xp_gain,
        flags=flags,
        components=ComponentTimes(
            money=_optional_str_field(row, "moneyAt"),
            xp=_optional_str_field(row, "xpAt"),
            inventory=_optional_str_field(row, "inventoryAt"),
            prices=_optional_str_field(row, "pricesAt"),
        ),
        provided_rates=_provided_rates(row),
        snapshot_captured_at=_optional_str_field(row, "snapshotCapturedAt"),
        snapshot_trigger=_optional_str_field(row, "snapshotTrigger"),
        money_copper=_optional_int(row, "moneyCopper"),
        level=_optional_int(row, "level"),
        xp_bar=_optional_int(row, "xp"),
        xp_max=_optional_int(row, "xpMax"),
        zone=_optional_str_field(row, "zone"),
        close=close,
        ledger_copper=_optional_int(row, "ledgerCopper"),
        ledger_scalars=_ledger_scalars(row, role),
        items_value=_optional_int(row, "itemsValue"),
        net_worth_copper=_optional_int(row, "netWorthCopper"),
        cash_incomplete=_optional_bool(row, "cashIncomplete"),
        ledger_source=_optional_ledger_enum(row, "source", LEDGER_SOURCES),
        ledger_confidence=_optional_ledger_enum(row, "confidence", LEDGER_CONFIDENCE),
        ledger_coalesced=_optional_bool(row, "coalesced"),
        ledger_evidence_count=_optional_int(row, "evidenceCount"),
        ledger_money_after=_optional_int(row, "moneyAfterCopper"),
    )


def _parse_character(raw: Any) -> CharacterKey:
    if not isinstance(raw, dict):
        raise _TelemetryInvalid("invalid", "telemetry record character must be a table")
    kind = raw.get("kind")
    token = raw.get("token")
    if kind not in ("id", "fallback") or not isinstance(token, str):
        raise _TelemetryInvalid("invalid", "telemetry record character kind or token is invalid")
    cleaned = sanitize_token(token)
    if cleaned == "":
        raise _TelemetryInvalid("invalid", "telemetry record character token is empty")
    if kind == "id":
        return CharacterKey("id", cleaned)
    return CharacterKey("fallback", cleaned)


def _required_index(value: Any, name: str) -> int:
    if type(value) is not int or value < 1:
        raise _TelemetryInvalid("invalid", f"telemetry record {name} must be an integer >= 1")
    return value


def _flag(row: Mapping[str, Any], name: str, default: bool) -> bool:
    if name not in row:
        return default
    value = row.get(name)
    if type(value) is bool:
        return value
    raise _TelemetryInvalid("invalid", f"telemetry {name} must be a boolean")


def _optional_int(row: Mapping[str, Any], name: str) -> int | None:
    if name not in row:
        return None
    value = row.get(name)
    if type(value) is int:
        return value
    raise _TelemetryInvalid("invalid", f"telemetry {name} must be an integer")


def _optional_bool(row: Mapping[str, Any], name: str) -> bool | None:
    if name not in row:
        return None
    value = row.get(name)
    if type(value) is bool:
        return value
    raise _TelemetryInvalid("invalid", f"telemetry {name} must be a boolean")


def _optional_ledger_enum(row: Mapping[str, Any], name: str, allowed: frozenset[str]) -> str | None:
    if name not in row:
        return None
    value = row.get(name)
    if not isinstance(value, str):
        raise _TelemetryInvalid("invalid", f"telemetry {name} must be a string")
    if value in allowed:
        return value
    return "unknown"


def _optional_str_field(row: Mapping[str, Any], name: str) -> str | None:
    if name not in row:
        return None
    value = row.get(name)
    if isinstance(value, str):
        return value
    raise _TelemetryInvalid("invalid", f"telemetry {name} must be a string")


def _optional_close(value: Any) -> CloseReason | None:
    if value is None:
        return None
    if value in _CLOSE_REASONS:
        if value == "open":
            return "open"
        if value == "logout":
            return "logout"
        if value == "abandoned":
            return "abandoned"
        return "complete"
    raise _TelemetryInvalid("invalid", "telemetry close is invalid")


def _provided_rates(row: Mapping[str, Any]) -> ProvidedRates | None:
    has_gold = "goldPerHourCopper" in row
    has_xp = "xpPerHour" in row
    if not has_gold and not has_xp:
        return None
    gold: CopperPerHour | RateUnavailable
    if has_gold:
        gold_raw = row.get("goldPerHourCopper")
        if type(gold_raw) is not int:
            raise _TelemetryInvalid("invalid", "telemetry goldPerHourCopper must be an integer")
        gold = CopperPerHour(gold_raw)
    else:
        gold = RateUnavailable("insufficient_coverage")
    xp_rate: XpPerHour | RateUnavailable
    if has_xp:
        xp_raw = row.get("xpPerHour")
        if type(xp_raw) is not int:
            raise _TelemetryInvalid("invalid", "telemetry xpPerHour must be an integer")
        xp_rate = XpPerHour(xp_raw)
    else:
        xp_rate = RateUnavailable("insufficient_coverage")
    return ProvidedRates(gold=gold, xp=xp_rate)


def _ledger_scalars(
    row: Mapping[str, Any], role: RecordRole
) -> tuple[tuple[str, str | int | float | bool | None], ...]:
    scalars: list[tuple[str, str | int | float | bool | None]] = []
    for key, value in row.items():
        if key in _RECORD_KEYS:
            continue
        if role is not RecordRole.LEDGER:
            continue
        if isinstance(value, (dict, list)):
            raise _TelemetryInvalid("invalid", "telemetry ledger field must be a scalar")
        scalars.append((str(key)[:LEDGER_SCALAR_LEN], _scalar_value(value)))
    scalars.sort(key=lambda item: item[0])
    return tuple(scalars)


def _scalar_value(value: Any) -> str | int | float | bool | None:
    if value is None or type(value) is bool:
        return value
    if type(value) is int or type(value) is float:
        return value
    if isinstance(value, str):
        return value[:LEDGER_SCALAR_LEN]
    raise _TelemetryInvalid("invalid", "telemetry ledger field must be a scalar")
