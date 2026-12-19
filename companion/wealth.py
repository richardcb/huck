from __future__ import annotations

from typing import Any, Mapping


def wealth_from_snapshot(snapshot: Mapping[str, Any]) -> dict[str, Any]:
    existing = snapshot.get("wealth")
    if isinstance(existing, dict):
        return _from_section(existing, snapshot)
    return compute_wealth(snapshot)


def compute_wealth(snapshot: Mapping[str, Any]) -> dict[str, Any]:
    price_map = _price_map(snapshot.get("prices"))
    raw_bags = snapshot.get("bags")
    bags = raw_bags if isinstance(raw_bags, dict) else {}
    raw_bank = snapshot.get("bank")
    bank = raw_bank if isinstance(raw_bank, dict) else {}
    raw_equipment = snapshot.get("equipment")
    equipment = raw_equipment if isinstance(raw_equipment, list) else []
    bag_group = _value_items(bags.get("items"), price_map, bound_by_default=False)
    bank_group = _value_items(bank.get("items"), price_map, bound_by_default=False)
    bank_group["fromCache"] = bank.get("fromCache") is True
    equip_group = _value_equipment(equipment, price_map)
    items_value = bag_group["value"] + bank_group["value"] + equip_group["value"]
    bound_value = bag_group["boundValue"] + bank_group["boundValue"] + equip_group["boundValue"]
    priced = bag_group["priced"] + bank_group["priced"] + equip_group["priced"]
    unpriced = bag_group["unpriced"] + bank_group["unpriced"] + equip_group["unpriced"]
    raw_character = snapshot.get("character")
    character = raw_character if isinstance(raw_character, dict) else {}
    gold = _number(character.get("money"))
    wealth: dict[str, Any] = {
        "itemsValue": items_value,
        "boundValue": bound_value,
        "priced": priced,
        "unpriced": unpriced,
        "bags": bag_group,
        "bank": bank_group,
        "equipment": equip_group,
        "total": items_value if gold is None else gold + items_value,
    }
    if gold is not None:
        wealth["gold"] = gold
    else:
        wealth["incomplete"] = True
    return wealth


def _from_section(existing: Mapping[str, Any], snapshot: Mapping[str, Any]) -> dict[str, Any]:
    gold = _number(existing.get("gold"))
    items_value = _number(existing.get("itemsValue"))
    total = _number(existing.get("total"))
    if items_value is None or total is None:
        return compute_wealth(snapshot)
    out: dict[str, Any] = dict(existing)
    out["itemsValue"] = items_value
    out["total"] = total
    if gold is not None:
        out["gold"] = gold
        out.pop("incomplete", None)
    else:
        out["incomplete"] = True
    return out


def _price_map(prices: Any) -> dict[int, dict[str, Any]]:
    if not isinstance(prices, dict):
        return {}
    items = prices.get("items")
    if not isinstance(items, list):
        return {}
    out: dict[int, dict[str, Any]] = {}
    for row in items:
        if not isinstance(row, dict):
            continue
        item_id = row.get("itemId")
        if type(item_id) is int:
            out[item_id] = row
    return out


def _empty_group() -> dict[str, Any]:
    return {"value": 0, "priced": 0, "unpriced": 0, "boundValue": 0, "boundCount": 0}


def _value_items(items: Any, price_map: Mapping[int, Mapping[str, Any]], *, bound_by_default: bool) -> dict[str, Any]:
    group = _empty_group()
    if not isinstance(items, list):
        return group
    for item in items:
        if not isinstance(item, dict):
            continue
        bound = bound_by_default
        if item.get("bound") is True:
            bound = True
        elif item.get("bound") is False:
            bound = False
        _add_item(group, price_map, item.get("itemId"), item.get("count"), bound)
    return group


def _value_equipment(items: Any, price_map: Mapping[int, Mapping[str, Any]]) -> dict[str, Any]:
    group = _empty_group()
    if not isinstance(items, list):
        return group
    for item in items:
        if not isinstance(item, dict):
            continue
        bound = True
        if item.get("bound") is False:
            bound = False
        elif item.get("bound") is True:
            bound = True
        _add_item(group, price_map, item.get("itemId"), 1, bound)
    return group


def _add_item(
    group: dict[str, Any],
    price_map: Mapping[int, Mapping[str, Any]],
    item_id: Any,
    count: Any,
    bound: bool,
) -> None:
    if type(item_id) is not int:
        return
    qty = count if type(count) in (int, float) and count > 0 else 1
    row = price_map.get(item_id)
    vendor = _number(row.get("vendorPrice")) if isinstance(row, Mapping) else None
    unit_price = _number(row.get("unitPrice")) if isinstance(row, Mapping) else None
    unit: int | float = 0
    priced = False
    if bound:
        if vendor is not None:
            unit = vendor
            priced = True
        group["boundValue"] += unit * qty
        group["boundCount"] += 1
    elif unit_price is not None:
        unit = unit_price
        priced = True
    elif vendor is not None:
        unit = vendor
        priced = True
    group["value"] += unit * qty
    if priced:
        group["priced"] += 1
    else:
        group["unpriced"] += 1


def _number(value: Any) -> int | float | None:
    if type(value) in (int, float):
        return value
    return None
