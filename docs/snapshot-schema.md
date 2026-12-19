# Huck snapshot schema

`schemaVersion` 1. SavedVariables global `HuckDB`.

The companion app reads this file. The add-on is the only writer.

## Root

| Field | Type | Notes |
| --- | --- | --- |
| schemaVersion | number | Always 1 for this document. Bump only on a breaking change. |
| latest | Snapshot or nil | Last committed snapshot. |
| history | Snapshot[] | Oldest first. Cap 8. The last history entry is `latest`. History does not add a second copy. |
| bankCache | BankCache or nil | Last complete live bank scan for one character. |
| recipeCache | RecipeCache or nil | Last successful live profession recipe scan for one character. |
| lastError | string or nil | Set when a build throws. `latest` stays unchanged. Cleared on the next successful snapshot. |
| remindAfterScan | boolean or omitted | `/huck remind` toggle. Off when missing or false. When true, chat suggests `/huck` after an Auctionator full scan. |
| telemetry | Telemetry or omitted | Optional retained batch. Separately versioned. Missing, invalid, or an unsupported `schemaVersion` does not fail the snapshot. |
| ui | table or omitted | Window, minimap, chart, shots, live-panel prefs, and per-character home prefs. `windowScale` is 0.8, 0.9, 1.0, 1.1, or 1.2; missing or invalid values use 1.0. Dashboard shown-state keys on `ui` itself are `windowShown` (boolean; missing or false means closed; only an explicit open writes true) and `windowCollapsed` (boolean; missing or false is the full dashboard; true is the heads-up ticker). Position keys remain `windowPoint`, `windowRelative`, `windowX`, and `windowY`. Live-panel keys on `ui` itself are `livePanelHidden` (boolean; missing means shown), `livePanelPoint`, `livePanelRelative`, `livePanelX`, `livePanelY`, and `livePanelScale` (same 0.8–1.2 steps as the dashboard). Live-panel field values are in-memory only: they are never written to `latest` or `history`, and watcher ingest never copies them. `shots` is the last `/huck shots` manifest (start time, per-step timestamps, window rect times effective scale, `GetScreenWidth`/`Height`, `GetPhysicalScreenSize`). `pendingShots` of `true`/`live`/`demo` runs that capture after login, then clears. Demo sample data is never stored in `latest` or `history`. `characters` is a map of per-identity home rows (see UI characters). Watcher ingest never copies root `ui`. |
| shoppingListOwned | boolean or omitted | Legacy local UI field from the retired Auctionator shopping-list panel (`Present.lua`). No longer written; older SavedVariables files may still carry it. Watcher ingest never copies this field. Not a snapshot field. |

The dashboard also keeps an in-memory live view (`HuckCapture.view`). Wallet, bags and equipment publish as one wealth group. Quests and skills have their own rows. Bank, recipes and prices are borrowed from the matching saved snapshot or cache with their original stamps. Overview, Items, Character and Advice select that view when it matches the live identity, then the matching `latest`, then none. Ledger stays on the matching saved snapshot. Live refresh and Recalculate never call `Commit`, never append history, never write a telemetry snapshot record, never flush Ledger, and never reload. They add no `trigger` value. The watcher reads SavedVariables only.

## UI characters

`HuckDB.ui.characters` is a map. The map key is `name .. "\0" .. strippedRealm` from `Identity.RealmForms`. Reads walk every row and take the first `Identity.Same` match. Invalid rows (non-table, unknown `homeMode`, non-positive gold) are ignored.

| Field | Type | Notes |
| --- | --- | --- |
| name | string | Character name. |
| realm | string | Any stored realm form. |
| normalizedRealm | string or omitted | |
| homeMode | `"levelling"` or `"economy"` or omitted | Omitted is Auto. Auto is levelling below 60 and economy from 60. |
| savingsGoalGold | number or omitted | Positive whole gold. Omitted uses the default 100g Likely target. Not a mount cost or riding-eligibility claim. |
| keepItems | table or omitted | Map of `itemId` → `true` for player-marked keep. Missing map, missing keys, and old saves without this field behave as no keep. |
| reservedCounts | table or omitted | Map of `itemId` → reserved count. Missing map, missing keys, non-positive values, and old saves without this field behave as no reserve. |
| listingMinCopper | number or omitted | The player's own listing minimum in copper. Missing, zero or non-positive means none is set; Advice then uses its default of 100 (one silver). |
| lastSeenPlan | table or omitted | `{ revision, expires, capturedAt }` from the last login notice. Missing means no notice has been recorded for this character. |
| coachQuestion | table or omitted | Pending `{ text, askedAt, askedServerTime }` for the next snapshot. Missing means none is stored. Cleared on explicit Clear or when a matching plan's `capturedAt` is at or after `askedAt`. |
| spokenPlanEnabled | boolean or omitted | Opt-in Spoken narrator for the current plan. Missing or false is off. |

Demo and `/huck shots demo` never read or write this map. Window, minimap, chart, live-panel and shots keys stay on `HuckDB.ui` itself. Keep, reserve and listing-min controls are isolated in demo: they never read or write live rows.

Reserve allocation: for each `itemId`, the reserved count fills bags first, then bank. Location rows stay separate. `disposableCount = count - allocatedReserve` (0 when keep-all or a confirmed upgrade). Scoring, Overview home actions, runners-up and the vendor sweep use disposable quantities only.

## BankCache

| Field | Type | Notes |
| --- | --- | --- |
| name | string or nil | `character.name` at scan time. |
| realm | string or nil | `character.realm` at scan time. |
| cachedAt | string or nil | ISO-8601 UTC. |
| cachedServerTime | number or nil | `GetServerTime()` at scan time. |
| purchasedTabIDs | number[] or nil | From `C_Bank.FetchPurchasedBankTabIDs`. |
| items | Item[] | Copies of item rows. |
| bagSlotCounts | table | `{ [bagName] = { bag, numSlots } }` |

A later snapshot copies this cache only when `name` equals `character.name` and `realm` equals `character.realm`. Both must be strings. Item rows in the snapshot are new tables. They do not share references with `bankCache`. The add-on writes this cache only after a complete live scan: purchased tab IDs enumerated, every required container read, and every required slot succeeded. A partial or failed read leaves the previous cache in place, including a cache for another character.

## Snapshot

| Field | Type | Notes |
| --- | --- | --- |
| schemaVersion | number | Same as root. |
| addon | string | `Huck`. Consumers should accept `ForeverCompanion` in older history. The watcher rewrites either value to `Huck`. |
| addonVersion | string | TOC Version, for example `1.0.0` |
| capturedAt | string or nil | ISO-8601 UTC from `date("!%Y-%m-%dT%H:%M:%SZ", GetServerTime())` |
| serverTime | number or nil | `GetServerTime()` |
| trigger | string | `login` `reload` `logout` `slash` `bank_open` `bank_changed` `trade_skill` `zone` `instance` |
| client | Client |
| character | Character |
| location | Location |
| equipment | EquipmentItem[] |
| bags | Bags |
| bank | Bank |
| skills | Skill[] |
| quests | Quest[] |
| talents | Talents |
| reputations | Reputation[] |
| recipes | Recipes |
| professions | Professions | Derived profession grouping, recipe counts, and scan state. Computed once in Lua from `skills` and `recipes`. The watcher copies this table. It does not regroup skills or recount recipes. |
| characterProgress | CharacterProgress | Derived reputation bars and quest progress. Computed once in Lua from `reputations`, `quests`, and `completedQuests`. The watcher copies this table. It does not recompute fills, standing bands, or quest have/need. |
| ledgerView | LedgerView or omitted | Session and retained cash movement from the same capture as `ledger`. Computed once in Lua. The watcher copies headline totals, source totals, and flags. It does not re-sum copper or flip `reconciled`. |
| advice | Advice or omitted | Derived per-item disenchant/sell/keep recommendations and reasons. Computed once in Lua. The watcher copies this table. It does not recompute expected copper, AH net, or verdicts. |
| completedQuests | CompletedQuests or omitted | Omitted when the completed-quest API is missing and nothing was cached. |
| prices | Prices or omitted | Omitted when Auctionator is not loaded or `Auctionator.API.v1` price functions are missing. When present, `items` lists every queried ID, including rows with neither a unit nor a vendor price. |
| wealth | Wealth | Liquid gold plus bag, bank, and equipment value. Present even when Auctionator is missing (item values are then 0). `incomplete` is true when cash is missing. |
| priceCoverage | PriceCoverage | Lookup status and owned-row coverage. Present even when `prices` is omitted or `prices.items` is empty. Invalid count fields drop the table. Published coverage is this Lua table plus `capturedAt` / `ageState`. |
| cachedSections | CachedSection[] or omitted | Present on logout when a list section was filled from the session cache. |
| session | TelemetryRecord or omitted | Optional. A valid record is ingested and removed from the published snapshot. An invalid value is omitted. |
| ledger | LedgerContract or omitted | Optional versioned money-evidence section. Invalid or unsupported `schemaVersion` is omitted. The snapshot still ingests. Totals are Lua-authored and copied; the watcher does not recompute them. Sequenced `role = ledger` rows live under telemetry, not here. |
| disenchant | Disenchant or omitted | Optional. Lua-authored item-data and yield-table contract. Copied onto `latest.json`. Invalid or unsupported `schemaVersion` is omitted. The snapshot still ingests. |
| coachQuestion | omitted on ingest | Legacy additive table from pre-17b `Huck.lua`. Silently omitted by `validate_snapshot` so older add-on saves still ingest cleanly. |

No `fields`, `warnings`, `eventLog`, `summary`, or `apiOkCount`.

Missing APIs omit fields. They do not fail the snapshot. A throw during the build leaves the previous `latest` in place and sets `lastError`.

`cachedSections`, `prices`, `wealth`, `priceCoverage`, `professions`, `characterProgress`, `ledger`, `ledgerView`, `disenchant`, and `advice` are additive. Older snapshots omit them. `schemaVersion` stays 1.

## Session cache

The add-on keeps an in-memory session cache of `character`, `equipment`, `bags`, `skills`, `quests`, `talents`, `recipes`, `completedQuests`, and `prices`. It refreshes those sections on `PLAYER_ENTERING_WORLD`, on `/reload`, and whenever a live snapshot is built (`login`, `reload`, `slash`, `zone`, `instance`, `bank_open`, `bank_changed`, `trade_skill`). A section is stored only when the live APIs return real data. The cache is matched to `character.name` and `character.realm`, the same way `bankCache` and `recipeCache` are.

`PLAYER_LOGOUT` still writes immediately. If a live section failed to enumerate, the add-on copies the cached section into the snapshot instead. Last-good data always carries `fromCache` / `cachedSections` metadata. Confirmed zeros stay live. Bags are the exception to trusting a zero: a character always has a backpack, so a read in which every bag reports zero slots (seen at logout) counts as a failed read and the cached bags are used.

Logout `GetMoney` / XP of 0 is trusted only when a `PLAYER_MONEY` or XP event in this session confirmed 0, or when the last-good wallet / XP was already 0. A session that started broke and later earned gold does not treat logout 0 as live. Otherwise the close keeps the last-good values and marks the compact session cached, so a Forever logout cannot publish a fake spend of the whole balance.

- `character` is live when name and realm are present and at least one of money, level, xp, or xpMax is a number. `xpMax > 0` is not required. Zero money and capped `xpMax` of 0 stay live.
- `equipment` is empty when no slot has `itemId` or `link`.
- `bags` is live when `enumerated` is true, including an empty `items` list. Failed enumeration (`enumerated` false, no numeric slot counts) restores the cache. Confirmed empty bags do not.
- `skills` is empty when the list is empty.
- `quests` are zeroed when every quest has level `0`, `isComplete` is not true, and there are no objectives.
- `talents` are empty when `combat.importString`, `combat.nodes`, and `combat.breakdown` are missing.
- `recipes` are empty when `items` is empty.
- `completedQuests` are empty when `ids` is empty.
- `prices` are empty when Auctionator is missing. A live Auctionator lookup with zero queried IDs still stores `prices` with an empty `items` list.

Table sections (`character`, `location`, `bags`, `talents`, `bank`, `recipes`, `completedQuests`, `prices`) set `fromCache`, `cachedAt`, and `cachedServerTime` on the section. List sections (`equipment`, `skills`, `quests`) stay lists. Each restored list is named in `cachedSections`. `wealth` is computed from the snapshot's gold, items, and prices after those sections are filled. It is not session-cached on its own.

Logout commits only when the session cache matches this character's name and realm. A logout with no PEW cache, or a different character, does not commit. `latest` stays unchanged so an empty logout cannot overwrite a previous snapshot.

The session cache is not written to SavedVariables. `bankCache` and `recipeCache` still persist across sessions.

## Client

`version`, `build`, `buildDate`, `interface`, `projectId`, `camelotConstant`, `isCamelot`, `ruleset`

`ruleset` is `pvp`, `pve`, `rp`, `hardcore`, or nil.

## Character

`name`, `realm`, `normalizedRealm`, `unitRealm`, `level`, `xp`, `xpMax`, `restedXp`, `money`, `race`, `raceFile`, `raceID`, `className`, `class`, `classID`

Money is integer copper. A known 0 is valid. The add-on does not persist a raw guid or foreverId on this table. Compact records use the same fallback key the watcher derives from realm, name, and ruleset, so `latest.json` session can attach. When `realm` and `normalizedRealm` are empty, the watcher falls back to `unitRealm`.

`fromCache` is true when this section was copied from the session cache. `cachedAt` and `cachedServerTime` are the live capture that filled the cache. Live captures set `fromCache` to false and omit those timestamps.

`realm` comes from `GetRealmName`. `normalizedRealm` comes from `GetNormalizedRealmName`. `unitRealm` comes from the second return of `UnitName("player")`. On WoW Forever those realm APIs can return `""` while `unitRealm` is still set. When `realm` or `normalizedRealm` is empty or missing and `unitRealm` is a non-empty string, capture, identity matching, recipe/bank cache keys, and telemetry fall back to `unitRealm` so a published snapshot still carries a non-empty `realm`.

## Location

`zone`, `subzone`, `inInstance`, `instanceType`, `uiMapId`, `mapName`, `x`, `y`

Map fields are nil when `C_Map.GetBestMapForUnit` returns nil, which includes instances. The add-on records those nils and does not error.

`fromCache` is `false` on a live read. At logout the client no longer names a map outside instances. The add-on then copies the last captured position for the same zone and sets `fromCache = true`, `cachedAt` and `cachedServerTime`, so a logout position can be minutes old and says so. It never reuses a position from a different zone, and a logout inside an instance stays a live read with no map fields.

## EquipmentItem

`slot`, `slotName`, `link`, `itemId`, `bound`, plus the item-metadata fields below when known.

`bound` comes from `C_Item.IsBound` on an `ItemLocation` for that slot. It is omitted when that API is missing. Equipped items with no `bound` field are treated as soulbound when computing wealth.

The equipment section stays an `EquipmentItem[]`. The add-on packs it (and every other array) into a dense `1..n` list before writing SavedVariables, so empty slots cannot leave holes. The watcher still accepts a keyed or sparse Lua table for list fields and orders the rows by numeric key. `wealth.equipment` is a WealthGroup table, not this list.

When logout copies equipment from the session cache, `cachedSections` includes `{ section = "equipment", fromCache = true, cachedAt, cachedServerTime }`. Metadata fields are part of that copy.

## Bags

`items` is `Item[]`.

`bagSlotCounts` is `{ [bagName] = { bag, numSlots } }`.

`enumerated` is true when at least one bag returned a numeric slot count. Empty `items` with `enumerated` true is a confirmed empty inventory. `enumerated` false is a failed scan.

`fromCache` is true when this section was copied from the session cache. `cachedAt` and `cachedServerTime` are the live capture that filled the cache. Live captures set `fromCache` to false.

Item fields are `bag`, `bagName`, `slot`, `itemId`, `count`, `quality`, `link`, `bound`, plus the item-metadata fields below when known.

Character bag names are `Backpack`, `Bag_1`, `Bag_2`, `Bag_3`, `Bag_4`, and `ReagentBag`.

## Item metadata

Additive fields on bag, bank, and equipment rows. Older snapshots omit them. `schemaVersion` stays 1. Computed once in Lua and copied onto `latest.json` / `history.json`. The watcher does not recompute `requiredSkill` or readiness.

Forever item data uses `C_Item.*` and `GET_ITEM_INFO_RECEIVED`. Global `GetItemInfo`, `GetItemInfoInstant`, and `GetDetailedItemLevelInfo` are absent on Forever and are not required. Pending data stays pending. `C_Item.GetItemInfoInstant` alone does not mark a row ready. `ready` is true only when quality, `itemLevel`, and `requiredSkill` are all present. A successful `GET_ITEM_INFO_RECEIVED` does not mark ready from cached quality when the captured location no longer holds that `itemId` and `itemLevel` was never captured.

| Field | Type | Notes |
| --- | --- | --- |
| itemLevel | number or omitted | Forever: `C_Item.GetCurrentItemLevel` with `ItemLocation` when that location still holds this `itemId`. |
| classID | number or omitted | Item class. Weapon is 2, armor is 4. |
| subclassID | number or omitted | |
| inventoryType | string or number or omitted | Equip location / inventory type. |
| requiredSkill | number or omitted | Classic-era Enchanting skill required, from `itemLevel`. `itemLevel <= 20` → 1; otherwise `25 * ceil((itemLevel - 20) / 5)`. Uses `HuckDisenchantTable.SkillRequired` when that returns a number. Never omitted when `itemLevel` is a number. Lua-authored; the watcher copies it. |
| ready | boolean or omitted | True when quality, `itemLevel`, and `requiredSkill` are usable. False means pending. |
| failed | boolean or omitted | True when a load failed. |
| failReason | string or omitted | Specific reason such as `failed_load` or `failed_cached_empty`. Omitted when not failed. |
| bindType | number or omitted | From item info when present. Not a GUID. |

Bag and equipment `bag`/`slot` (or equipment `slot`) keep instance identity when two rows share an `itemId`. Links with different suffixes stay distinct. Names are not persisted. Valuation still uses `itemId`, `count`, and `bound` only.

These fields survive live capture, `bankCache` copies, logout session-cache copies, and watcher export. Requests to `C_Item.RequestLoadItemDataByID` are capped at 20 unique IDs per scan. A late `GET_ITEM_INFO_RECEIVED` after a character or session change is ignored.

## Bank

| Field | Type | Notes |
| --- | --- | --- |
| scanned | boolean | True when this snapshot did a complete live scan. |
| fromCache | boolean | True when items were copied from a matching `bankCache`. |
| openAtScan | boolean | True when the bank frame was open for a complete live scan. |
| canView | boolean or nil | `C_Bank.CanViewBank` for the character bank. Kept as the observed API signal on fallback. |
| purchasedTabIDs | number[] or nil | |
| cachedAt | string or nil | Bank scan time. Absent when there is no complete scan and no matching cache. |
| cachedServerTime | number or nil | Bank scan `GetServerTime()`. Overview bank age uses this field only. |
| items | Item[] | |
| bagSlotCounts | table | Same shape as bags. |

A live scan is attempted when the bank frame is open or `CanViewBank` is true. An explicit `CanViewBank` of false vetoes the live scan, including a close flush. The scan is saved only when `FetchPurchasedBankTabIDs` returns a complete, accessible list of purchased indices and every required container and slot is read. An empty ID list is complete only when `FetchNumPurchasedBankTabs` also returns zero. Purchased indices are required and must have a positive slot count. `Characterbanktab` and unpurchased `CharacterBankTab_*` values are optional; zero slots there is a successful unused-container read. Optional rows are kept only from complete container reads. Legacy `Bank` / `Bankbag` enums contribute no required containers.

On a complete live scan the add-on replaces `bankCache` with copies of the rows, including a complete empty scan replacing stale non-empty contents. A failed or skipped attempt copies a matching `bankCache` into `items`, `bagSlotCounts`, `purchasedTabIDs`, and the bank timestamps, sets `scanned` and `openAtScan` false, and sets `fromCache` only when that cache was copied. If no cache matches, `items` and `bagSlotCounts` stay empty and the bank has no timestamp. A cache for another name or realm is not attached and is left in place. Pricing, wealth, and Advice use this chosen bank section. Overview bank age does not fall back to the snapshot time.

## Skill

`index`, `skillId`, `name`, `rank`, `maxRank`, `modifier`, `tempPoints`, `category`, `parentSkillLineID`

Headers are skipped.

The skills section stays a `Skill[]`. When logout copies it from the session cache, `cachedSections` includes `{ section = "skills", fromCache = true, cachedAt, cachedServerTime }`. Weapon skills, class skills, Lockpicking, Poisons, and languages are captured here. They are not professions. The Character tab and `professions` table keep that split.

## Quest

`questLogIndex`, `questId`, `title`, `level`, `difficultyLevel`, `isComplete`, `isFailed`

`objectives` is `{ text, type, have, need, finished }[]`.

Headers are skipped.

The quests section stays a `Quest[]`. When logout copies it from the session cache, `cachedSections` includes `{ section = "quests", fromCache = true, cachedAt, cachedServerTime }`.

## CachedSection

| Field | Type | Notes |
| --- | --- | --- |
| section | string | `equipment`, `skills`, or `quests`. |
| fromCache | boolean | Always true for these rows. |
| cachedAt | string or nil | ISO-8601 UTC of the live capture. |
| cachedServerTime | number or nil | `GetServerTime()` of the live capture. |

## Talents

`activeSpecGroup`, `combatConfigId`, `activeConfigId`

`fromCache` is true when this section was copied from the session cache. `cachedAt` and `cachedServerTime` are the live capture that filled the cache. Live captures set `fromCache` to false.

`combat` is `{ configId, configInfo, importString, trees, nodes, groups }`.

`classTalents` uses that same shape when `activeConfigId` is present and differs from `combatConfigId`. Otherwise `classTalents` is omitted.

`configInfo` leaves are `ID`, `type`, `name`, `treeIDs`, and `usesSharedActionBars`.

`importString` is the full `C_Traits.GenerateImportString` result. It is not truncated.

`trees` entries are `{ treeId, info, currency, groupDisplay, groupCurrency, nodeCount, purchasedCount }`.

`info` leaves are `ID`, `hideSingleRankNumbers`, `cannotRefund`, `rootNodeID`, `uiTextureKit`, and `titleText`.

`currency` entries are `{ traitCurrencyID, quantity, maxQuantity, spent, spentInTree }`.

`groupDisplay` entries are `{ groupID, treeID, skillLineID, orderIndex, displayName, icon }`.

`groupCurrency` entries are `{ traitNodeGroupID, currencyInfos }`. `currencyInfos` uses the currency leaves above.

`groups` is built from `GetGroupDisplayInfoByTreeID` plus `GetGroupCurrencyInfo`. Each group has the `groupDisplay` leaves. `currencyInfos` is added when a currency row matches `groupID`. Display names include Assassination, Combat, and Subtlety when the client returns them.

`nodes` lists purchased nodes only. Each node is `{ nodeId, rank, activeRank, currentRank, maxRank, entryId, definitionId, spellId, name }`. `name` comes from `C_Traits.GetDefinitionInfo.overrideName`, then `C_Spell.GetSpellName` / `GetSpellInfo`. A missing name API omits `name`.

`spec` is the specialization name from `C_SpecializationInfo.GetSpecialization` / `GetSpecializationInfo`. If that is missing, it is the group `displayName` with the most spent currency.

`loadoutName` is `configInfo.name`.

`breakdown` is the readable purchased-node list: `{ name, rank, maxRank, spellId }[]`. It is omitted when empty. The import string and `nodes` stay in place.

Those spec, loadout, and breakdown fields are also copied onto `talents.spec` and `talents.loadoutName` from the combat loadout.

The node walk counts every node. It loads node details for the first 200 nodes in each tree.

## Reputation

`factionId`, `name`, `reaction`, `standing`, `standingLabel`, `min`, `max`, `isHeader`, `isHeaderWithRep`

The list is complete. The add-on expands faction headers, reads every visible row including headers and children of collapsed groups, then restores the previous collapsed headers. `standingLabel` is `FACTION_STANDING_LABEL<reaction>` (`GetText` or `_G`). A missing label API omits `standingLabel`.

## Recipes

| Field | Type | Notes |
| --- | --- | --- |
| scanned | boolean | True when this snapshot did a live scan. |
| fromCache | boolean | True when items were copied from a matching `recipeCache` or the session cache. |
| openAtScan | boolean | True when the trade-skill UI was ready for a live scan. |
| cachedAt | string or nil | |
| cachedServerTime | number or nil | |
| items | Recipe[] | |
| scans | ProfessionScan[] or omitted | Per-profession scan times. Present after a live scan or when copied from `recipeCache`. |

A live scan runs when the matching window is open and ready: `C_TradeSkillUI.IsTradeSkillReady` (and the window is not NPC, linked, or guild crafting), classic `GetNumTradeSkills` `> 0`, or the Craft UI (`GetNumCrafts` `> 0`, used for Enchanting on this client). `TRADE_SKILL_UPDATE` and `CRAFT_UPDATE` rescan against the identity captured when the window opened; they do not rewrite that identity from the current API. `TRADESKILL_DATA_SOURCE_CHANGED` adopts the new profession, then rescans. Those three events are optional: Forever 1.60.1 does not know `TRADE_SKILL_UPDATE`, and a missing event is skipped rather than aborting load. Capture still uses `TRADE_SKILL_SHOW` / `TRADE_SKILL_CLOSE` and `CRAFT_SHOW` / `CRAFT_CLOSE` when those exist. Craft APIs (`GetCraftDisplaySkillLine`, `GetNumCrafts`) are used only while the craft window is open, so leftover Enchanting rows cannot be stored as Cooking. On success the add-on merges that profession into `recipeCache` with copies of the rows and updates that profession's scan row. Other professions already in the cache are kept. When the window is closed, a matching cache is copied into `items` and `fromCache` is true. A cache for another name or realm is not attached.

Huck never opens a profession window for the player.

An open window that returns no recipes does not replace cached recipes for that profession. A not-ready or all-dropped pass leaves the profession unscanned and keeps the existing cache. If that profession had no cached recipes and the window was ready and fully enumerated, the add-on stores a scan row with `recipeCount` 0 so gathering professions can show as scanned.

Opening the trade-skill or craft window writes trigger `trade_skill` after 0.25 seconds. Closing it writes nothing unless that scan is still waiting and the window is ready. A not-ready close mid-switch does not flush.

## Recipe

`recipeId`, `spellId`, `name`, `profession`, `professionId`

At least `recipeId` or `spellId` is present. `recipeId` is a number when the client returns a spell id, or the crafted item id when classic Cooking (and similar) rows have no spell link. `spellId` is only the spell id; item ids are not copied into it. A stable `profession:name` string is used when neither link is present. Unlearned C_TradeSkillUI recipes and classic headers are skipped. Craft-UI recipes (`GetCraftRecipeLink` / `GetCraftItemLink`) merge into the same list.

## ProfessionScan

| Field | Type | Notes |
| --- | --- | --- |
| profession | string or nil | Trade-skill name at scan time. |
| professionId | number or nil | |
| cachedAt | string or nil | ISO-8601 UTC of that profession's last successful scan. |
| cachedServerTime | number or nil | `GetServerTime()` of that scan. |
| recipeCount | number or nil | Learned recipes for this profession after the merge. |

A later snapshot copies scan rows with the matching `recipeCache`. Bots that want a current age add elapsed time since `cachedServerTime`. The in-game Character tab does the same. It does not store a frozen "2d ago" string.

## RecipeCache

| Field | Type | Notes |
| --- | --- | --- |
| name | string or nil | `character.name` at scan time. |
| realm | string or nil | `character.realm` at scan time. |
| cachedAt | string or nil | ISO-8601 UTC of the last live recipe scan that stored rows. |
| cachedServerTime | number or nil | `GetServerTime()` of that scan. |
| items | Recipe[] | Copies of recipe rows. |
| scans | ProfessionScan[] or omitted | One row per scanned profession. Survives a later scan of a different profession. |

A later snapshot copies this cache only when `name` equals `character.name` and `realm` equals `character.realm`. Both must be strings. Recipe rows in the snapshot are new tables. They do not share references with `recipeCache`.

## Professions

Lua writes this table on every snapshot so the Character tab and published `latest.json` agree. The watcher copies it. It does not decide which skills are professions and does not recount recipes.

Lockpicking, Poisons, weapons, and other captured skills stay in `skills`. They are omitted here.

| Field | Type | Notes |
| --- | --- | --- |
| primary | Profession[] | Alchemy, Blacksmithing, Enchanting, Engineering, Herbalism, Leatherworking, Mining, Skinning, Tailoring. Skill-panel order. |
| secondary | Profession[] | First Aid, Cooking, Fishing. Skill-panel order. |
| recipeCount | number | Learned recipes attached to a listed profession. |
| otherRecipeCount | number | Learned recipes that do not match a listed profession, for example Poisons. |
| scanned | number | Listed professions with a scan row, or with attached recipes when `scans` is missing (legacy cache). |
| unscanned | number | Listed professions with no scan evidence. |

### Profession

| Field | Type | Notes |
| --- | --- | --- |
| name | string or omitted | Skill name. Omitted when missing. |
| skillId | number or omitted | |
| group | string | `primary` or `secondary`. |
| rank | number or omitted | |
| maxRank | number or omitted | |
| index | number or omitted | Skill-panel index. |
| recipeCount | number | Learned recipes attached to this profession. |
| scanned | boolean | True after a per-profession scan or, for legacy caches without `scans`, when `recipeCount` is greater than 0. |
| cachedAt | string or omitted | That profession's scan time. Legacy inferred rows may use `recipes.cachedAt`. |
| cachedServerTime | number or omitted | |
| incomplete | boolean | True when name, skillId, rank, or maxRank is missing. |

Grouping uses Vanilla profession skill IDs, then the same names if `skillId` is missing. Rank and max come from `skills`. Recipe counts come from `recipes.items`. Scan times come from `recipes.scans`. The dashboard reads this table. It does not open profession windows.

## CharacterProgress

Lua writes this table on every snapshot so the Character tab and published `latest.json` agree. The watcher copies it. It does not recompute standing bands, bar fills, quest have/need, or completed-quest truncation.

Display progress only where a valid denominator exists. Reputation bars use `max - min` as the standing band. Quest bars use objective `need` when it is a number greater than 0. There is no zone or overall quest-completion percentage: completed IDs have no catalog denominator.

| Field | Type | Notes |
| --- | --- | --- |
| reputations | ReputationProgress | Derived faction rows, including headers. |
| quests | QuestProgress | Derived active-quest rows plus completed-ID totals. |

### ReputationProgress

| Field | Type | Notes |
| --- | --- | --- |
| factions | ReputationProgressRow[] | Same order as captured `reputations`. Capped at `MAX_FACTIONS` (400). |
| captured | number | Row count after the cap. |
| truncated | boolean | True when `captured` is 400. More factions may exist. |
| cap | number | 400. |

### ReputationProgressRow

| Field | Type | Notes |
| --- | --- | --- |
| kind | string | `header` for grouping headers (`isHeader` and not `isHeaderWithRep`). `faction` otherwise, including headers that carry reputation. |
| name | string or omitted | |
| factionId | number or omitted | |
| reaction | number or omitted | 1–8 when present. |
| standingLabel | string or omitted | Missing when the label API is unavailable. The dashboard then shows numeric `standing`. |
| standing | number or omitted | Raw `currentStanding`. |
| min | number or omitted | `currentReactionThreshold`. |
| max | number or omitted | `nextReactionThreshold`. |
| current | number or omitted | `standing - min`, clamped to the band. Present only when `barValid` is true. |
| span | number or omitted | `max - min`. Present only when `barValid` is true. |
| fill | number | 0–1. 0 when `barValid` is false. |
| barValid | boolean | True when `standing`, `min`, and `max` are numbers and `max > min`. Headers without reputation are never valid bars (zero-width). |
| isHeader | boolean | |
| isHeaderWithRep | boolean | |

The Character tab does not expand or collapse the player's faction panel. Capture still expands, reads, and restores collapsed headers.

### QuestProgress

| Field | Type | Notes |
| --- | --- | --- |
| questLog | QuestProgressRow[] | Active log quests, headers already omitted by capture. |
| activeCount | number | `#questLog`. |
| completedCount | number or omitted | Uncapped completed-quest total from `completedQuests.count`. Omitted when that section is missing. |
| storedCount | number or omitted | `#completedQuests.ids`, at most 4000. |
| truncated | boolean | True when completed IDs were capped or `count` is greater than stored IDs. |
| cap | number | 4000. |
| missingCompleted | boolean | True when `completedQuests` is omitted. |

### QuestProgressRow

| Field | Type | Notes |
| --- | --- | --- |
| questId | number or omitted | |
| title | string or omitted | |
| objective | string or omitted | Text of the chosen objective. The first unfinished objective with `need > 0` wins; otherwise the first valid objective. |
| have | number or omitted | |
| need | number or omitted | |
| fill | number | 0–1. Complete quests are 1. |
| barValid | boolean | True when `need` is a number greater than 0, or the quest is complete (full bar with no catalog). |
| complete | boolean | |
| failed | boolean | |
| progressHidden | boolean | True when there is no valid have/need total and the quest is not complete. The dashboard shows "progress not shown" instead of a bar. |

## CompletedQuests

| Field | Type | Notes |
| --- | --- | --- |
| fromCache | boolean | True when this section was copied from the session cache. |
| cachedAt | string or nil | |
| cachedServerTime | number or nil | |
| ids | number[] | Completed quest IDs. Capped at 4000. |
| count | number | Total IDs before the cap. |
| truncated | boolean or omitted | True when `count` is greater than the stored list. |

IDs come from `C_QuestLog.GetAllCompletedQuestIDs`, then `C_QuestLog.GetCompletedQuestIDs`, then `GetQuestsCompleted`. A missing function omits `completedQuests` unless logout restores a cached section. Names are not stored.

## Prices

Omitted when `Auctionator` is not loaded or `Auctionator.API.v1` has neither `GetAuctionPriceByItemID` nor `GetAuctionPriceByItemLink`. The add-on does not parse `Auctionator.lua` SavedVariables. The per-realm price table is a serialized blob.

| Field | Type | Notes |
| --- | --- | --- |
| source | string | `Auctionator` |
| fromCache | boolean | True when this section was copied from the session cache. Live captures set `fromCache` to false. |
| cachedAt | string or nil | ISO-8601 UTC of the live capture. |
| cachedServerTime | number or nil | `GetServerTime()` of the live capture. |
| items | PriceItem[] | Unique `itemId`. Capped at `MAX_PRICE_ITEMS`. |

Queried item IDs are everything in bags, bank, and equipment, plus reagents and products for known `recipes` rows when `C_TradeSkillUI` / classic trade-skill APIs resolve them, plus material IDs from eligible validated disenchant bands. Owned IDs are queued first, then recipe IDs, then disenchant material IDs, up to `MAX_PRICE_ITEMS`. Deduplicated. Every queried ID is stored, including rows with neither a unit price nor a vendor price. IDs past the cap are not queried; `priceCoverage.omitted` counts them. Recipe-only and material-only IDs are lookup rows only. They are not owned rankings. Cap omission is distinct from a missing quote (`priceCoverage` / `priceState`).

Logout may not be able to query Auctionator. Empty live results are replaced from the session cache the same way other table sections are.

## PriceItem

| Field | Type | Notes |
| --- | --- | --- |
| itemId | number | |
| unitPrice | number or omitted | Last scanned AH unit price in copper from `GetAuctionPriceByItemID` or `GetAuctionPriceByItemLink`. |
| age | number or omitted | Days since that item was seen on the AH, from `GetAuctionAgeByItemID` / `GetAuctionAgeByItemLink`. Nil when the age is older than Auctionator's `price_history_days` (21) or the item was never seen. |
| vendorPrice | number or omitted | Copper from `GetVendorPriceByItemID` / `GetVendorPriceByItemLink`. Merchant buy price. Never used as vendor proceeds or material vendor proceeds. |
| sellValue | number or omitted | Game vendor sell value (return 11 of `C_Item.GetItemInfo`) when a verified read is injected. Production Forever reads are unverified, so this stays omitted unless tests inject it. |
| sellValueState | string or omitted | `positive`, `zero`, `missing`, or `inaccessible`. Distinguishes numeric zero from nil or inaccessible. |

A row with only `itemId` means the ID was queried and Auctionator returned neither a unit price nor a vendor price. Cap omissions are not rows. They are `priceCoverage.capOmitted` on owned stacks and `priceCoverage.omitted` on the wanted list. Auctionator `vendorPrice` remaining on a row still cannot supply vendor proceeds.

The caller id passed to Auctionator is `Huck`.

## Wealth

Net worth for this snapshot. Present on snapshots from this version. Older snapshots omit it.

| Field | Type | Notes |
| --- | --- | --- |
| gold | number or omitted | Liquid `character.money` in copper. Omitted when money is missing (including secret values). Zero is valid cash. |
| itemsValue | number | Bags + bank + equipment. |
| boundValue | number | Vendor value of soulbound items. Included in `itemsValue`. Reported separately because those items cannot be sold on the AH. Soulbound is a filter/subtotal, never an extra additive component. |
| total | number | `gold` plus `itemsValue` when cash is present. `itemsValue` alone when cash is missing. Missing cash does not become 0. |
| incomplete | boolean or omitted | True when `gold` is omitted. Missing cash makes net worth incomplete. |
| priced | number | Item rows with a usable valuation price (AH then verified sell value for unbound; verified sell value only for bound). Auctionator merchant buy prices are not a valuation source. A known zero sell value counts as priced. |
| unpriced | number | Item rows with no usable price. They contribute 0. Missing prices mean unvalued, not worthless. |
| bags | WealthGroup | |
| bank | WealthGroup | `fromCache` is true when `bank.fromCache` is true. |
| equipment | WealthGroup | Equipped items are treated as soulbound unless `bound` is false. |

Unbound items use Auctionator `unitPrice`, then `vendorPrice`, then 0. Soulbound items use `vendorPrice` only, then 0. Stack value is `count * unit`. Equipment count is 1.

## WealthGroup

| Field | Type | Notes |
| --- | --- | --- |
| value | number | Copper. |
| priced | number | Rows with a usable price. |
| unpriced | number | Rows with no price. |
| boundValue | number | Vendor value of soulbound rows in this group. |
| boundCount | number | Soulbound rows. |
| fromCache | boolean or omitted | Only on `bank`. True when the bank section was filled from `bankCache`. |

## Caps

- `MAX_HISTORY` is 8.
- Product strings are stored in full. There is no 220-character clamp.
- `MAX_NODES` is 200 per tree.
- `MAX_RECIPES` is 500 learned recipes in a live scan.
- `MAX_PRICE_ITEMS` is 250 additional recipe and disenchant material IDs after owned equipment, bag and bank IDs, which are always queried.
- `MAX_COMPLETED_QUESTS` is 4000 IDs stored in `completedQuests.ids`.
- `MAX_FACTIONS` is 400 reputation rows.
- `bank_changed` waits 1.5 seconds and writes one snapshot for that burst. `BANKFRAME_CLOSED` pays a waiting `bank_open` or `bank_changed` scan immediately, then treats the bank as closed.
- `TRADE_SKILL_SHOW` waits 0.25 seconds and writes trigger `trade_skill`. `TRADE_SKILL_CLOSE` pays a waiting scan immediately, then treats the window as closed. Huck registers every event through `HuckIdentity.RegisterEvent`: `C_EventUtils.IsEventValid` skips unknown names when that API exists, otherwise `RegisterEvent` is called under `pcall`. A missing Forever event never aborts load.
- `PLAYER_ENTERING_WORLD` never writes a snapshot. It arms a 1 second settle with the zone text it sees (`login`, `reload`, `instance`, or `zone`).
- `ZONE_CHANGED_NEW_AREA` during settle writes early only when the zone text differs from that seen text. A same-text event leaves the deadline in place.
- After settle, a new zone waits 0.35 seconds. A repeat of the last paid zone is ignored.
- `BAG_UPDATE`, `BAG_UPDATE_DELAYED`, `PLAYER_EQUIPMENT_CHANGED`, quest-log and skill-line events stay behind `LIVE_EVENT_FAMILIES` until client coverage is confirmed. A confirmed family refreshes the in-memory live view only. It does not write a snapshot and does not add a trigger name.
- Combat defers every snapshot trigger except logout and a `/reload` flush. Live refresh uses a separate pending slot.
- Recalculate requests that live refresh immediately. It does not snapshot or reload.
- `/huck` with no arguments writes trigger `slash`, then calls `ReloadUI` so the client saves SavedVariables. The logout that reload causes does not write a second snapshot. `/huck help`, `/huck show`, `/huck minimap`, `/huck remind`, `/huck panel`, `/huck ask`, and `/huck shots [demo]` do not snapshot. `/huck show` opens the dashboard. `/huck minimap` hides or restores the minimap button. `/huck panel` toggles the in-memory live panel (`show`, `hide`, `reset`, `scale 80|90|100|110|120`). `/huck ask` stores a question for the next snapshot. `/huck shots` centres the window at scale 1, screenshots each tab/filter, writes `ui.shots`, then reloads. That shots-end reload is treated like `/huck` and does not write a `reload` snapshot. `/huck shots demo` renders bundled sample data with a SAMPLE DATA badge and never exports or publishes that data. In combat, `/huck` waits until combat ends, then snapshots and reloads. `/huck shots` is blocked in combat.
- `PLAYER_LOGOUT` writes immediately, including in combat and while `/huck shots` is running. Logout during shots commits live character data, never demo sample data. Screenshot CVars are restored on that logout or `/reload` interrupt as well as at a clean shots-end reload. If this unload came from `/huck` or from the shots-end reload, that snapshot is kept. If `ReloadUI` was hooked for this unload, the trigger is `reload` and the live APIs are stored as usual. Otherwise the trigger is `logout`. Empty or zeroed `character`, `equipment`, `bags`, `skills`, `quests`, `talents`, `recipes`, `completedQuests`, and `prices` sections are replaced from the session cache. If none of `character`, `equipment`, `bags`, `skills`, `quests`, or `talents` have live or cached data this session, logout does not commit. That snapshot is the one the client writes to disk.

## Disenchant

Optional snapshot table. `schemaVersion` is 1. Huck writes per-item metadata on bag, bank, and equipment rows (see Item metadata). It does not yet write this `disenchant` contract section (PR 13). The watcher copies a valid table onto `latest.json` for optional private snapshot publishing. It does not recompute counts, expected values, or eligibility.

Units: copper is not present here. Yield quantities are item counts. Skill is Enchanting rank.

| Field | Type | Notes |
| --- | --- | --- |
| schemaVersion | number | 1. Any other integer omits the section. |
| tableVersion | string | Bundled yield-table version (`"2"`; `"1"` had no yield bands). |
| tableStatus | string | `likely` while the bands are the seeded public table, `validated` only after a human go, `unvalidated` when no usable table applies. |
| tableValidated | boolean | Lua-authored. The watcher copies it. |
| blockedReason | string | Why Advice must not recommend disenchant. `yield_table_unvalidated` when the table is neither `likely` nor `validated`; omitted otherwise. |
| itemCount, readyCount, pendingCount, failedCount, candidateCount, blockedCount, coveredCount | number | Derived once in Lua. `coveredCount` is items with a validated yield band. |
| enchantingSkill, enchantingSkillMax | number or omitted | Enchanting skill line 333. |
| enchantingPresent, disenchantKnown | boolean | Spell 13262 when `IsSpellKnown` / `C_Spell.IsSpellKnown` exists. Forever uses `IsSpellKnown`. |
| client | `{ buildVersion, interface }` | Forever build used to classify the table. |
| ruleset | string or omitted | `pvp`, `rp`, `hardcore`, or `standard`. |
| items | DisenchantItem[] | Bounded. Names, links, GUIDs, and tokens are stripped. `reason` is specific (`failed_load`, `failed_cached_empty`, `failed_item_data`, `ineligible_quality`, `ineligible_class`, `ineligible_no_item_level`, `pending`, `candidate_unvalidated`). Never a generic `failed`. |

Item-level alone does not prove eligibility. A candidate still needs a validated yield band, a weapon or armor class, quality 2–4, and a numeric item level. Forever item level comes from `C_Item.GetCurrentItemLevel` with `ItemLocation`; a missing global `GetItemInfo` is not a failure. Missing tables block disenchant advice; sell/keep may still proceed.

The bundled table format lives in `Huck/DisenchantTable.lua`. Provenance is in `docs/disenchant-provenance.md`. No other WoW version’s yield table is imported as Forever truth.

## Advice

Derived presentation of disenchant / AH sale / vendor sale / keep-review. Computed once in Lua when a snapshot is built and when the in-game Advice tab opens or Recalculate is pressed. Recalculate looks up quotes first, then values wealth and Advice from those same quotes. The watcher copies the table. It does not re-sum `followCopper`, expected disenchant copper, or AH net, does not add skill credit into copper totals, and it does not change `verdict`.

Units are copper unless noted. Ranking uses net copper after the cost of the player's time, plus explicit skill-up copper when evidence exists. Score is `netCopper + skillCopper - effortSeconds * copperPerSecond` when the action is available and `effortSeconds > 0`. `copperPerSecond` is the value of the player's time; no caller supplies one yet, so it is 0 and the larger net wins. An auction is offered only when its net beats the alternative by at least the listing minimum; otherwise it is `below_listing_min`. The alternative is the vendor net, or zero when the vendor is unavailable, so an item only an auction will take must itself net the minimum. (Until 30 November 2026 the score was a ratio, `(netCopper + skillCopper) * 60 / effortSeconds`, which chose a small quick sale over a larger slow one.) Documented effort estimates (overridable in tests): vendor 8s handling, auction 25s handling plus listing, disenchant 12s, plus 15s when DE proceeds assume AH sale of materials. Effort and scores are estimates.

Listing net is `floor(unitPrice * (100 - cutPercent) / 100) * qty - depositOnce` only when tests inject both a cut and a read-only deposit quote for the proposed item, quantity and duration. Deposit is deducted once per proposed listing. Production has no verified cut or closed-window deposit, so `ahCut` and `ahNetCopper` are omitted and auction stays unavailable. Stale or unknown-age auction quotes and unknown binding also withhold auction. Never move an item to the AH sell slot. Never call `GetAuctionDeposit`. A sell-slot-only deposit quote must not enable auction advice.

Vendor proceeds use a verified game sell value (return 11 of `C_Item.GetItemInfo`) only. Auctionator `GetVendorPrice*` is a merchant buy-price cache and never supplies vendor proceeds, including for materials. Production Forever sell-value reads are unverified, so vendor stays unavailable unless a verified value is injected. Numeric zero, missing and inaccessible are distinct.

Disenchant expected value uses bundled `tableVersion` `"2"` yield bands marked `validated` or `likely` and already-queried material prices, probability-weighted net of each material's usable sale route (same cut and deposit rules as direct sales). The production table's bands are all `likely`: a row valued from one carries `yieldStatus` `likely`, a reason saying the value is an estimate, and never high confidence. The 250-ID lookup cap is not enlarged. Missing economically material prices leave disenchant unavailable. Bands that are neither validated nor likely, version mismatch, unsupported ruleset or missing eligibility produce no disenchant recommendation. Skill-up credit is `copperPerSkillPoint * expectedSkillPoints` only with a known rank below a known cap **and** injected evidence that the indicated action at that rank grants those points. Production has no action-attribution evidence, so skill credit stays unavailable and scoring uses copper alone, with a reason.

Keep rows are not counted in follow totals. Copper totals never include skill credit. Ranking picks the highest available action score; ties break on higher net copper, then item ID, bags before bank, then name. Keep/review is the safe outcome when nothing is available.

The dashboard Advice tab, Overview home actions and bots all read this table. On-screen verdicts match the exported rows. The vendor sweep is advice only; it triggers no sale. Bank rows never enter the sweep. Blizzard overlays and the shopping-list preview read the selected in-game model. They do not add published fields.

Older copper fields remain. New score, effort, skill, protection and quote-provenance fields are optional.

| Field | Type | Notes |
| --- | --- | --- |
| schemaVersion | number | 1. |
| providerPresent | boolean | True when Auctionator price rows were present on the snapshot. |
| enchantingSkill | number or omitted | Enchanting skill line 333. |
| disenchantKnown | boolean | Spell 13262 via `IsSpellKnown`. |
| tableVersion | string | Bundled yield-table version (`"2"`). |
| tableStatus | string | `likely`, `validated` or `unvalidated`. |
| blockedReason | string or omitted | `yield_table_unvalidated` when no usable table applies. |
| ahCut | number or omitted | Percent cut applied to AH unit prices. Omitted when the cut is unknown (production default). Older snapshots may still store `5`. |
| staleAfterDays | number | 7. |
| listingMinCopper | number or omitted | The least an auction must beat the vendor by, after cut and deposit, to be offered (or must net on its own when the vendor is unavailable). Default 100 when the player has set none. |
| counts | `{ all, disenchant, ah, vendor, keep }` | Lua-authored bags and bank row counts. Equipped is omitted, matching the tab. |
| totals | `{ disenchantCopper, ahCopper, vendorCopper, followCopper }` | Lua-authored copper. Keep is omitted from `followCopper`. Skill credit is never included. |
| actionCount | number | Disenchant + AH + vendor rows. |
| truncated | boolean | True after the 80-row cap. |
| assumptions | string | Effort estimates, fee, table, and cap text shown on the tab. |
| items | AdviceItem[] | Bounded. No GUIDs, tokens, or machine paths. |
| sweep | AdviceItem[] or omitted | Bag rows whose winning proceeds path is vendor and whose auction is unavailable or below `listingMinCopper`. Built from the capped `items` list. Bank never appears. |

### AdviceItem

| Field | Type | Notes |
| --- | --- | --- |
| itemId | number | Item ID. |
| name | string | Display name from `C_Item.*`, never global `GetItemInfo`. |
| quality | number or omitted | 0–5. |
| count | number | Stack size at that location. |
| location | string | `bags` or `bank`. Bags and bank copies stay separate. Equipped is omitted from Advice. |
| bound | boolean or omitted | Unknown binding omits AH. |
| itemLevel | number or omitted | Copied from PR 12 capture on bag, bank, and equipment rows. |
| classID | number or omitted | Copied from PR 12 capture. 2 weapon / 4 armor / 9 recipe / 12 quest. |
| eligibility | string or omitted | From the bundled table: `eligible`, `candidate`, `blocked`, `pending`, `failed`. |
| readiness | string | `ready`, `pending`, or `failed`. |
| requiredSkill | number or omitted | Copied from PR 12 capture (`itemLevel` → Classic Enchanting skill). Missing treats disenchant as uncertain (keep/review). If character skill is lower, disenchant is not recommended. Advice does not recompute this number. |
| verdict | string | `disenchant`, `ah`, `vendor`, or `keep`. |
| reasons | string[] | Short explanations: skill gate, stale price, cap omission, missing material prices, soulbound, cached bank, unknown cut or deposit, unverified sell value, reserved quantity. |
| vendorCopper, ahNetCopper, deCopper | number or omitted | Lua-authored copper. `ahNetCopper` is after cut and a once-per-listing deposit when both are known; omitted when cut or deposit is unknown. `deCopper` is expected material **net** from validated yields only. |
| deBlocked | string or omitted | `disenchant_unavailable`, `no_disenchant`, `required_skill_unknown`, `skill_gated`, `missing_material_price`, `spell_unknown`. `no_disenchant` comes from ItemTree's client-mined flag when ItemTree is installed and ready. |
| yieldStatus | string or omitted | `validated`, `likely`, `unvalidated`, `no_coverage`, `unavailable`. |
| bestCopper, bestKind, runnerCopper, runnerKind | number/string or omitted | Best allowed action vs runner-up. Protected quantities never appear as a runner-up sale or DE. |
| followCopper | number or omitted | Counted when verdict is not `keep`. Copper only; never includes skill credit. |
| confidence | string | `high`, `medium`, or `low`. |
| priceState | string | `fresh`, `stale`, `unknown_age`, `cap_omitted`, `missing`, `no_quote`, `vendor_only`, `provider_absent`. |
| skillGated | boolean | True when character Enchanting is below `requiredSkill`. |
| priceAgeDays | number or omitted | Copied from the Advice model at capture. Days since that item's Auctionator quote. Omitted when the model has no numeric age. This is the item quote age, not disenchant material quote age. |
| fromCache | boolean | True when this Advice row came from cached inventory (typically a cached bank copy). Distinct from price cache status. |
| priceFromCache | boolean or omitted | True when a usable item quote contributed and `prices.fromCache` was true on the snapshot. Present only when `priceState` is `fresh`, `stale`, or `unknown_age`. Distinct from inventory `fromCache`. |
| effortSeconds | number or omitted | Estimated handling (and listing) seconds for the winning action. |
| score | number or omitted | Net copper after the cost of the player's time, including skill copper when credited. |
| skillCopper | number or omitted | Skill-up copper credited to the winning action. Distinct from net copper. 0 when unavailable. |
| skillBlocked | string or omitted | Why skill credit is unavailable (`missing_evidence`, `unknown_rank`, `capped`, or similar). |
| listingMinCopper | number or omitted | Per-listing floor applied to this row. |
| depositCopper | number or omitted | Deposit deducted once for the proposed listing, when known. |
| ahUnavailableReason | string or omitted | Why auction is withheld: `cut_unknown`, `deposit_unknown`, `below_listing_min`, `stale`, `unknown_age`, `unknown_binding`, `soulbound`, `no_quote`. |
| vendorUnavailableReason | string or omitted | Why vendor is withheld: `sell_value_unverified`, `sell_value_inaccessible`, `sell_value_zero`. (`de_candidate` appeared until 30 November 2026, when vendoring was withheld for every uncommon or better weapon and armour piece.) |
| upgradeStatus | string or omitted | `upgrade`, `later`, `ambiguous`, `unsupported`, `unavailable`, or `none`. True `IsUpgrade(link)` is keep-only. When it is false, Forever Leveling BiS `GetGain(link, line, { carried = true })` decides, across every spec line: a gain at or over `UPGRADE_GAIN` is `upgrade`; no gain now but one with `later = true` is `later` (kept); a loading answer, or an API without `GetGain` and `UPGRADE_GAIN`, is `ambiguous` (keep/review); anything else is `none`, a definite not-an-upgrade, and the item is valued like any other. Missing API is `unavailable`. Unsupported link input is `unsupported`. |
| reservedCount | number or omitted | Quantity allocated to the reserve at this location (bags first, then bank). |
| disposableCount | number or omitted | `count - reservedCount`, or 0 when keep-all or confirmed upgrade. |
| sweepEligible | boolean or omitted | True when this bag row's winning path is vendor and auction is unavailable or below the listing minimum. Bank is never true. |
| sellValueState | string or omitted | Quote sell-value class: `positive`, `zero`, `missing`, or `inaccessible`. |
| unitPrice | number or omitted | Auction unit price copied onto the row when present. |
| itemTree | AdviceItemTree or omitted | Optional compact ItemTree context read from `_G.ItemTreeAPI` (`version = 1`) when ItemTree is installed, ready, and neither ItemTree nor Huck is in demo/shots mode. Omitted otherwise. |
| journalator | AdviceItemJournalator or omitted | Optional realm-wide realised AH history read from `Journalator.API.v1` when `Journalator` and `Journalator_Statistics` are loaded (feature-detected via `GetRealmMeanSoldByItemName`) and Huck is not in demo mode. Omitted when unavailable or when the item has zero recorded history. |

#### AdviceItemTree

Read-only summary exported on `AdviceItem.itemTree` when `_G.ItemTreeAPI` (`version = 1`) is available and ready. WoW colour, hyperlink and texture markup is stripped from every string field; GUIDs and ItemTree's own sale/price verdicts are never copied. Empty Lua arrays for `questNeeds`, `questStarts` and `tags` are normalised by the watcher to JSON arrays `[]`.

| Field | Type | Notes |
| --- | --- | --- |
| known | boolean | True when the item exists in ItemTree's Forever database. |
| noDisenchant | boolean | True only when ItemTree's client-mined non-disenchantable flag (`row.xd`) is set. |
| marked | boolean | True when `keep.marked` is true and `keep.off` is not set. |
| never | boolean | True when the player marked "never keep" in ItemTree; skips ItemTree protections and `upTo` reserves. |
| always | boolean | True when the player marked "always keep" in ItemTree. |
| tool | boolean | True when ItemTree marks the item as a profession or world tool. |
| finished | boolean | True when all known quest/crate uses for this character are finished (informational hint only). |
| staleQuest | boolean | True when quest uses are completed or outlevelled for this character (informational hint only). |
| questPredicted | boolean | True when quest links come from predicted data rather than mined/confirmed data; never force-keeps on its own. |
| questNeeds | number[] | Sorted, deduplicated active/upcoming quest IDs requiring this item (at most 5). |
| questStarts | number[] | Sorted, deduplicated quest IDs started by this item (at most 5). |
| crateVerdict | string or omitted | Markup-neutralised short Waylaid Supplies crate verdict from `keep.crate.verdict`. |
| crateFavour | number or omitted | Waylaid Supplies favour reward from `keep.crate.favour`. |
| darkmoonQuest | number or omitted | Darkmoon Faire turn-in quest ID from `keep.darkmoon.quest`. |
| darkmoonCount | number or omitted | Darkmoon Faire turn-in quantity from `keep.darkmoon.count`. |
| routeNeeded | boolean | True when needed for the active profession levelling route (`route.needed`). |
| routeNeed | number or omitted | Positive integer quantity needed for the active profession route (`route.need`). |
| routeProfession | string or omitted | Markup-neutralised short profession name from `route.profession`. |
| upTo | number or omitted | Positive integer split-stack keep threshold from `keep.upTo`. Effective reserve is `max(manualReserved, upTo)` unless manual `keepAll` or `never` applies. |
| upToParts | object or omitted | Optional map with positive integer counts for any subset of `{ crates, route, stock, quests }`. |
| tags | string[] | Deduplicated, markup-neutralised short tags from `keep.tags` (at most 6). |
| heldMail | number or omitted | Positive integer mailbox count from the third return of `GetHeldCounts(itemId)` when available; supplementary hint only. |

#### AdviceItemJournalator

Read-only summary exported on `AdviceItem.journalator` when `Journalator` and `Journalator_Statistics` are loaded and the item has recorded realm-wide AH history. Contains numeric fields only (no item names, character names, or GUIDs). Realised sale/purchase history never replaces Auctionator's `unitPrice` in `ahCopper`, `ahNetCopper`, or `score`; repeated listing failures (`failureCount >= 3` and `sellRate < 0.25`) warn in `reasons` and cap AH verdict confidence at `medium`.

| Field | Type | Notes |
| --- | --- | --- |
| successCount | number or omitted | Non-negative integer count of realised realm AH sales from `GetRealmSuccessCountByItemName` (`0` when cleanly absent; omitted if the API call throws, is secret, or returns a non-integer). |
| failureCount | number or omitted | Non-negative integer count of expired or cancelled realm AH listings from `GetRealmFailureCountByItemName` (`0` when cleanly absent; omitted if the API call throws, is secret, or returns a non-integer). |
| sellRate | number or omitted | `successCount / (successCount + failureCount)` rounded to 3 decimal places (`0`–`1`) only when both `successCount` and `failureCount` were read cleanly and `successCount + failureCount > 0`; omitted otherwise. |
| lastSold | number or omitted | Positive integer copper from `GetRealmLastSoldByItemName`. |
| meanSold | number or omitted | Positive integer copper from `GetRealmMeanSoldByItemName`. |
| minSold | number or omitted | Positive integer copper from `GetRealmMinSoldByItemName`. |
| maxSold | number or omitted | Positive integer copper from `GetRealmMaxSoldByItemName`. |
| lastBought | number or omitted | Positive integer copper from `GetRealmLastBoughtByItemName`. |
| meanBought | number or omitted | Positive integer copper from `GetRealmMeanBoughtByItemName`. |

Advice lists bags and bank only. Equipped is omitted (never sold, posted, or disenchanted here). Default uncertain, quest/protected, recipe (class 9), confirmed upgrade, ambiguous or unavailable upgrade check, keep-marked, reserved, or potentially useful bag/bank gear to keep/review unless an explicit comparison supports another decision. Learned `recipes.recipeId` values are spell IDs and are not matched against owned `itemId`s. Disenchant stays unavailable outside validated yield coverage. Sell/keep may proceed. Unavailable quotes stay unavailable.

## Telemetry

Optional root table. `schemaVersion` is 1. The add-on writes this section. Root and snapshot `schemaVersion` stay 1. Extra producer fields (`generation`, `reloadPending`, `streams`) stay in SavedVariables. The watcher reads `schemaVersion` and `records` only.

| Field | Type | Notes |
| --- | --- | --- |
| schemaVersion | number | 1. Any other integer is skipped. The snapshot is still ingested. |
| records | TelemetryRecord[] | Retained rows. Order does not matter. Dense 1-minute samples, summaries, snapshots, ledger, and checkpoints. Capped at 400 samples per character. |
| streams | extra producer | SavedVariables only. Each stream may keep a compact `longRange` chart series (1 point per 10 minutes of session time, session boundaries, and completed valuations). Cap 2,000 points per character. Not copied into `records` and not ingested by the watcher. Counts toward the add-on's 1 MiB telemetry budget. |

### LongRangePoint

Compact Overview All-range chart rows on `streams[].longRange`. Oldest evicted first. Not a `TelemetryRecord`.

| Field | Type | Notes |
| --- | --- | --- |
| observedAt | string or omitted | ISO-8601 UTC. |
| sessionId | string or omitted | Session that produced the point. |
| generation | number or omitted | Saved-variable generation. |
| sequence | number or omitted | Sequence of the source sample. |
| role | string | Always `sample`. |
| moneyCopper | number or omitted | Cash on hand, copper. |
| netWorthCopper | number or omitted | Cash plus items. Present on completed valuations. |
| itemsValue | number or omitted | Bags + bank + gear. Present on completed valuations. |
| sessionSeconds | number or omitted | AFK-inclusive session time. |
| gap | boolean or omitted | True at a coverage gap. |

A record that fails to parse rejects the whole root batch. The watcher still applies snapshot `session` records. It does not raise for that batch.

### TelemetryRecord

Money fields are integer copper. `sessionSeconds` is AFK-inclusive session time from the producer. It is not active playtime. Wall-clock chart time is `observedAt`.

| Field | Type | Notes |
| --- | --- | --- |
| character | CharacterKey | Required. `kind` is `id` or `fallback`. `token` is sanitized. |
| generation | number | Required integer `>= 1`. One saved-variable generation. |
| sequence | number | Required integer `>= 1`. Increases inside that generation. |
| sessionId | string | Required. Not part of the dedup key. |
| role | string | `sample`, `checkpoint`, `summary`, `ledger`, or `snapshot`. |
| observedAt | string or omitted | ISO-8601 UTC. |
| sessionSeconds | number or omitted | AFK-inclusive seconds for a checkpoint or summary. |
| netCashCopper | number or omitted | Net cash change for that session, in copper. May be negative. |
| xpGained | number or omitted | Used only when `xpSequenceComplete` is true. |
| xpSequenceComplete | boolean or omitted | Missing means false. Exact XP is stored only when this is true. |
| goldPerHourCopper | number or omitted | Lua-authored gold rate. Copied when present. |
| xpPerHour | number or omitted | Lua-authored XP rate. Copied when present. |
| valid | boolean or omitted | Missing means true. |
| cached | boolean or omitted | Missing means false. |
| gap | boolean or omitted | Missing means false. |
| cashBaselineValid | boolean or omitted | Missing means true only when `netCashCopper` is present. Otherwise false. |
| coverageSufficient | boolean or omitted | Missing means true. |
| xpMeaningful | boolean or omitted | Missing means true. False at level cap when XP is not a rate. |
| moneyCopper | number or omitted | Cash on hand, copper. |
| itemsValue | number or omitted | Bags + bank + gear, copper. Present only on a sample that observed a completed inventory valuation. Cash-only samples omit it. |
| netWorthCopper | number or omitted | Lua-authored `moneyCopper + itemsValue` for that valuation observation. Omitted when cash is missing (`cashIncomplete` true) or when this sample is not a valuation. The watcher copies this number and does not recompute it. |
| cashIncomplete | boolean or omitted | True when a valuation observation has no cash. Missing means false. Net worth is not published for that point. |
| valuationAt | string or omitted | Capture time of the inventory valuation. Cash-only samples omit it. |
| level | number or omitted | |
| xp | number or omitted | Current bar, not XP gained. |
| xpMax | number or omitted | Current bar size. Not used to invent skipped bars on this path. |
| zone | string or omitted | |
| moneyAt | string or omitted | Component capture time. |
| xpAt | string or omitted | |
| inventoryAt | string or omitted | |
| pricesAt | string or omitted | |
| snapshotCapturedAt | string or omitted | For `role = snapshot`. Matched exactly with `snapshotTrigger`. |
| snapshotTrigger | string or omitted | For `role = snapshot`. |
| close | string or omitted | `open`, `logout`, `abandoned`, or `complete`. |
| ledgerCopper | number or omitted | Signed copper for `role = ledger`. |
| source | string or omitted | `loot`, `vendor_sale`, `quest`, `auction`, `repair`, `purchase`, `transfer_refund`, `flight`, `training`, or `unknown`. Other strings become `unknown`. |
| confidence | string or omitted | `high`, `medium`, `low`, or `unknown`. Other strings become `unknown`. |
| coalesced | boolean or omitted | True when more than one money or evidence event shared the window. |
| evidenceCount | number or omitted | Count of structured evidence events in the window. |
| moneyAfterCopper | number or omitted | Cash on hand after the delta, copper. |

The watcher keeps extra scalar fields on a `ledger` row. Each string is at most 200 characters. A nested table in a ledger row rejects the batch. Chat text, mail bodies, counterpart names, and GUIDs are not valid ledger fields.

### CharacterKey

`kind = id` is a sanitized Forever guid or `character.foreverId`. `kind = fallback` is sanitized `realm`, name, and `client.ruleset`. The two kinds stay different characters when the display name matches.

The add-on writes fallback records. Snapshot character has no guid, so the watcher looks up that same fallback key when it reattaches `latest.json` session. `kind = id` remains valid ingest when a snapshot does carry guid or foreverId.

The sanitizer strips the token. It turns spaces and separator characters into `-`. It drops every other character. The result is at most 64 characters. An empty result is not a key. A snapshot with no guid and no realm or name stays unattributed.

## Published session

`latest.json` `session` is the active checkpoint for the snapshot character. The same object is `telemetry.characters.*.active`. After logout there is no active checkpoint, so the watcher copies the newest closed summary onto `latest.json` `session` using the rates already stored on that summary. Closed rows in `summaries` use the same rate fields plus `origin`.

| Field | Type | Notes |
| --- | --- | --- |
| sessionId | string | |
| generation | number | |
| sequence | number | |
| observedAt | string or nil | |
| sessionSeconds | number or nil | AFK-inclusive. |
| netCashCopper | number or nil | Copper. |
| xp | XpGain | `{ "exact": number }` or `{ "incomplete": true }`. Never both. |
| goldPerHour | Rate | `{ "copperPerHour": number }` or `{ "unavailable": RateReason }`. Never both. |
| xpPerHour | Rate | `{ "perHour": number }` or `{ "unavailable": RateReason }`. Never both. |
| close | string | `open`, `logout`, `abandoned`, or `complete`. |
| valid, cached, gap | boolean | |
| xpSequenceComplete | boolean | |
| cashBaselineValid | boolean | |
| coverageSufficient | boolean | |
| xpMeaningful | boolean | |
| moneyAt, xpAt, inventoryAt, pricesAt | string or nil | Present on the active checkpoint. |

Gold per hour is net cash change per session hour, in integer copper. The add-on computes gold/hr and XP/hr with half-away-from-zero integer division. When both rates are available it writes `goldPerHourCopper` and `xpPerHour`. The watcher copies those numbers and does not recompute them. When either rate is unavailable the add-on omits both fields and sets `sessionSeconds`, `cashBaselineValid`, `xpSequenceComplete`, `coverageSufficient`, and `xpMeaningful` so watcher derivation matches the same reasons.

When the record includes `goldPerHourCopper`, `xpPerHour`, or both, the watcher copies each present rate. It does not derive the missing half. The missing half is `insufficient_coverage`. Otherwise the watcher divides `netCashCopper * 3600` by `sessionSeconds`, half away from zero.

`RateReason` is `zero_duration`, `invalid_baseline`, `insufficient_coverage`, or `xp_not_meaningful`. Zero or missing `sessionSeconds` is `zero_duration`. A false cash baseline is `invalid_baseline` for gold. Incomplete XP is `insufficient_coverage` for XP. `xpMeaningful` false is `xp_not_meaningful`.

The telemetry path does not invent skipped-level bars. A level jump greater than one sets `xpSequenceComplete` false and omits `xpGained`. That estimate remains only on legacy sessions.

A session starts on `PLAYER_ENTERING_WORLD` with `isInitialLogin` as soon as identity and money/XP are readable. It does not wait for zone text. `/reload` and bare `/huck` resume the same `sessionId` when identity matches and reload evidence is present (`isReloadingUi` or a persisted reload flag). A later initial login closes the previous checkpoint with `close = abandoned`. Compact session finalization runs on logout even when `/huck` suppresses the full snapshot. Component times (`moneyAt`, `xpAt`, `inventoryAt`, `pricesAt`) keep the original observation age. Crashes lose unsaved Lua memory.

## Price coverage

Lua writes this table on every snapshot, including when Auctionator is missing or `prices.items` is empty. The watcher copies those integers and booleans onto `latest.json`. It does not recompute the counts. There is no `fresh` boolean and no `stale` boolean. A bot that wants the current age of a known quote adds elapsed time since `capturedAt` to `prices.items[].age`. Unknown age stays unknown.

Units are copper for money fields elsewhere. Coverage counts are item rows or unique IDs as listed. Stale is seven days or older at capture time.

| Field | Type | Notes |
| --- | --- | --- |
| capturedAt | string or omitted | `prices.cachedAt` when that string is present. |
| staleAfterDays | number | 7. Copied from Lua when present. |
| ageState | string | `known` when `capturedAt` is present. Otherwise `unknown`. |
| cap | number | `MAX_PRICE_ITEMS` (250). |
| providerPresent | boolean | False when Auctionator was not loaded. |
| queried | number | Unique IDs looked up. Owned bags, bank and equipment are always included, even when that exceeds `cap`. |
| omitted | number | Unique wanted IDs not looked up because of the cap. Recipe and disenchant extras after owned IDs. |
| priced | number | Owned item rows with a usable valuation price. Same rule as `wealth.priced`. |
| unpriced | number | Owned item rows with no usable valuation price. Same rule as `wealth.unpriced`. |
| stale | number | Owned unbound rows with an AH `unitPrice` whose stored `age` is `>= 7`. Not a boolean. |
| unknownAge | number | Owned unbound rows with an AH `unitPrice` and no `age`. Separate from stale. |
| noQuote | number | Owned unbound rows whose ID was queried and has no `unitPrice`. |
| queriedNoPrice | number | Owned rows whose ID was queried and has neither `unitPrice` nor `vendorPrice`. |
| vendorFallback | number | Owned unbound rows using vendor because there is no AH quote. |
| capOmitted | number | Owned rows whose ID was not queried because of the cap. Stays 0 when every owned ID was included. |
| owned | number | Owned item rows walked (bags + bank + equipment). |

Item `prices.items[].age` stays in days on the price row at capture. The in-game Items tab advances a known snapshot age from `prices.cachedServerTime` when Auctionator does not return a live age. A live Auctionator quote uses that current age and is not kept stale from the snapshot. It does not invent an age when `age` is missing. Scan nudges are advice only. The add-on does not scan the AH.

## history.json

Written by the Python watcher next to `latest.json` (`%USERPROFILE%\Huck\history.json`). It is not SavedVariables. `HuckDB.history` is still the last 8 snapshots.

The watcher appends one identity-free point per new full snapshot. It caps `points` at 400 and rebuilds `sessions` and `wealth` from those points. It folds optional telemetry into the same file before it writes `latest.json`. It stores a batch when `latest` is missing or unchanged. When a private snapshots repository is configured, it publishes `history.json` with the same token, debounce, and skip-if-unchanged rules as `latest.json`. A publish failure for `history.json` does not block `latest.json`.

`points`, `sessions`, and `wealth` are legacy. The watcher does not assign them to the logged-in character. Attributed rows live under `telemetry`. A `role = snapshot` record suppresses a new legacy point only when `snapshotCapturedAt`, `snapshotTrigger`, and the character key all match that snapshot. The watcher does not delete an existing point. A sample with the same timestamp does not suppress the point.

A missing `history.json` is treated as a first run. If the active file exists but cannot be read as a UTF-8 JSON object, the watcher moves it intact to a uniquely named sibling `history.json.unreadable-<timestamp>-<suffix>` in the same folder, reports the reason and that basename, and rebuilds `history.json` from the current save. An existing set-aside is never overwritten. If the move fails, or `history.json` is not a regular file, the original is left in place, latest can still write, and no rebuilt history is published until the file can be preserved. Only the active `history.json` is uploaded. The watcher does not read a sibling `.history.json.tmp` file.

### Root

| Field | Type | Notes |
| --- | --- | --- |
| schemaVersion | number | 1 |
| points | HistoryPoint[] | Oldest first. Append-only, capped at 400. No character key. |
| sessions | HistorySession[] | Built from `points`. Legacy gap estimate. |
| wealth | WealthPoint[] | One row per point: `capturedAt`, `gold`, `itemsValue`, `total`. |
| telemetry | HistoryTelemetry or omitted | Present after the first accepted character stream, a telemetry error, or an unrecognized telemetry object. |

### HistoryPoint

| Field | Type | Notes |
| --- | --- | --- |
| capturedAt | string or nil | From the snapshot. |
| trigger | string or nil | |
| money | number or nil | `character.money` in copper. |
| level | number or nil | |
| xp | number or nil | |
| xpMax | number or nil | Used to compute XP across a level-up. |
| zone | string or nil | |
| gold | number or nil | From `wealth.gold` |
| itemsValue | number or nil | From `wealth.itemsValue` |
| boundValue | number or nil | From `wealth.boundValue` |
| total | number or nil | From `wealth.total` |

### HistorySession

A session starts at `login` or the first point, and ends at `logout` or a gap of more than 30 minutes between consecutive points.

| Field | Type | Notes |
| --- | --- | --- |
| startedAt | string or nil | First point `capturedAt`. |
| endedAt | string or nil | Last point `capturedAt`. |
| durationSeconds | number or omitted | `endedAt - startedAt`. |
| triggerStart | string or nil | |
| triggerEnd | string or nil | |
| goldDelta | number or omitted | Last money minus first money, in copper. Negative when gold is spent. |
| wealthDelta | number or omitted | Last `total` minus first `total`. Next to `goldDelta`. |
| xpGained | number or omitted | Walked across points, including remaining XP in a ding. A jump of more than one level adds the later `xpMax` for each skipped full bar (intermediate bars are not stored). |
| startLevel | number or omitted | |
| endLevel | number or omitted | |
| levelsGained | number or omitted | `endLevel - startLevel`. |
| zones | string[] | Unique zones visited, first seen order. |
| origin | string | `legacy_gap` on sessions written by this watcher. |
| xpMethod | string | `skipped_level_xpmax`. The skipped-bar estimate above applies only to these rows. |

### WealthPoint

| Field | Type | Notes |
| --- | --- | --- |
| capturedAt | string or nil | |
| gold | number or nil | Liquid gold. |
| itemsValue | number or nil | Bags + bank + equipment. |
| total | number or nil | Gold plus items. |

### HistoryTelemetry

`schemaVersion` 1. `characters` is an object keyed by `kind:token` in sorted order. `error` is present when the root batch was skipped.

| Field | Type | Notes |
| --- | --- | --- |
| schemaVersion | number | 1. A stored object with any other `schemaVersion` is written back unchanged and is not merged with v1 records. |
| characters | object | One CharacterStream per retained character. At most 10. |
| error | object or omitted | `{ "reason": "unsupported_version" or "invalid", "message": string }`. |

### CharacterStream

| Field | Type | Notes |
| --- | --- | --- |
| key | CharacterKey | `kind` and `token`. |
| streams | StreamCursor[] | One entry per generation. Older generations stay. |
| samples | Sample[] | Chart rows. Oldest evicted first. |
| summaries | Summary[] | Closed sessions. Independent of chart samples. |
| ledger | LedgerRow[] | Sequenced `role = ledger` rows only. |
| active | Published session or nil | One open checkpoint. Rates are already published. |
| truncated | boolean | True after any sample for this character was evicted. |
| coverageFromSequence | number or nil | Oldest remaining sample sequence when `truncated` is true. |
| milestones | Milestone[] | Durable crossings, oldest first. At most 200. |
| milestoneState | MilestoneState | Watermarks. These survive sample and summary eviction. |

The watcher drops the oldest `observedAt`, then the lowest sequence. Caps are 400 samples, 30 summaries, and 200 ledger rows per character. Global caps are 1600 samples, 120 summaries, and 800 ledger rows. The watcher does not drop the active checkpoint as a sample. When more than 10 characters remain, the watcher drops the character whose newest observation is oldest. It prefers a character that is absent from the current batch.

The dedup key is character kind, token, generation, and sequence. Session id is not part of the key. The stored hash is the sha256 of the sorted-key JSON payload. The same hash is a no-op. A different hash against a stored row keeps the stored hash and records one conflict. Two bodies for one id in a single batch keep the smaller hash. Each stream keeps hashes for the newest 638 sequences. That window is the per-character sample, summary, and ledger caps plus 8. A sequence older than that window is ignored. A replay cannot restore an evicted row. A replay cannot insert a duplicate of one.

### Milestones

`milestones` is the durable list for one character, oldest first, at most 200. `milestoneState` holds the watermarks. Sample and summary eviction does not remove them. A history file from before these fields is still valid. Missing keys mean an empty list and empty watermarks. The next reduce fills them from the samples, summaries, and matching snapshots that are still available. A malformed milestone row is skipped. Valid rows are kept. The same id is never written twice, and a later replay does not change its timestamp.

| Field | Type | Notes |
| --- | --- | --- |
| id | string | Lowercase slug, `^[a-z0-9][a-z0-9_-]{0,79}$`. |
| kind | string | `level`, `gold`, `net_worth`, `session`, `profession`, `reputation`, `quests`, or `instance`. |
| label | string | Short text. No control characters, surrogates, or token-shaped secrets. |
| observedAt | string or nil | UTC time of the observation that crossed the threshold. |
| confidence | string | `verified`, `likely`, or `unknown`. |
| source | string | `samples`, `summaries`, or `snapshot`. |
| value | number or string | Threshold, or the instance slug. |
| previousValue | number or nil | The prior observation. Skipped levels are not given invented times. |
| sessionId | string or nil | |
| generation | number or nil | |
| sequence | number or nil | |
| major | boolean | Levels 10, 20, 30, 40, 50, and 60. Gold and net worth at 100g and above. Session counts 1, 10, 50, and 100. Profession tier 300. Reputation Honored and above. Completed quests at 100 and above. Every instance entry. |

### MilestoneState

| Field | Type | Notes |
| --- | --- | --- |
| firstObservedAt | string or nil | |
| firstObservedLevel | number or nil | Baseline level. A start at 28 does not emit `level-28`. |
| maxLevel | number or nil | |
| maxGoldCopper | number or nil | Never lowered by a gold drop. |
| maxNetWorthCopper | number or nil | From Lua-authored `netWorthCopper` or `wealth.total`, never `money + itemsValue`. |
| comparableSessionCount | number | Distinct comparable session ids. |
| seenComparableSessionIds | string[] | Newest 100. |
| professions | object | Skill key to rank. At most 16 keys. |
| reputations | object | Faction id to reaction. At most 400 keys. |
| maxCompletedQuests | number or nil | |
| visitedInstances | string[] | First-visit slugs. At most 100. |
| truncated | boolean | True after the 200-milestone cap. |

The first valid observation of a metric sets that watermark. It does not emit milestones for thresholds already passed. A later crossing emits one milestone. A drop in gold or net worth does not lower the watermark and does not fire the milestone again. Net worth copies Lua `netWorthCopper`, or `wealth.total` when `wealth.incomplete` is not true. It is not recomputed as money plus item value. Instance rows record an entry for `party` and `raid` only, labelled `Entered <zone> (<instanceType>)`. They do not claim a boss kill. `truncated` becomes true when the list hits 200. Watermarks still advance.

### StreamCursor

| Field | Type | Notes |
| --- | --- | --- |
| generation | number | |
| highSequence | number | Highest sequence still in `hashes`. |
| hashes | `{ sequence, hash }[]` | Dedup checkpoint. Survives sample eviction. |
| conflicts | `{ sequence, keptHash, rejectedHash }[]` | Stored hash was kept. |

### Sample

`generation`, `sequence`, `sessionId`, `observedAt`, `moneyCopper`, `level`, `xp`, `xpMax`, `zone`, the observation flags, and `moneyAt`, `xpAt`, `inventoryAt`, `pricesAt`. Optional valuation fields: `itemsValue`, `netWorthCopper`, `cashIncomplete`. `moneyCopper` is copper. `xp` is the bar, not XP gained.

`itemsValue` and `netWorthCopper` are present only when that sample observed a completed inventory valuation (a full snapshot). A cash-only sample updates `moneyCopper` and does not copy a previous inventory value. Chart net-worth points are those valuation observations. Chart gold/cash points are samples with `moneyCopper`. Do not assign identity-free `points` to a character stream.

### Summary

A summary has the published session rate and flag fields, plus `origin`. It omits component times. `origin` is `record` for a `role = summary` row. `origin` is `superseded` when a checkpoint was closed because another session became active. That row uses the checkpoint id, `close = abandoned`, and the rates already on that checkpoint.

`quarantined` is true when the watcher has marked a stored summary as not a real cash loss. `quarantineReason` is `logout_zero` for the pre-fix Forever logout that treated 0 money/XP as live. The known records are session ids `s1-1` and `s1-38` with `close = logout`, `xpMeaningful` false, and a negative `copperPerHour`. Quarantined summaries omit `netCashCopper`, publish `goldPerHour` as `{ "unavailable": "insufficient_coverage" }`, and must not be charted or answered as losses. The flag is kept on rewrite so a later pass cannot restore the bogus rate. Identity-free legacy `points` stay unattributed.

### LedgerRow

`generation`, `sequence`, `sessionId`, `observedAt`, `copper`, and `scalars`. `copper` is signed copper. `scalars` is `{ name, value }[]`. Values are strings, numbers, booleans, or nil. Optional copied fields: `source`, `confidence`, `coalesced`, `evidenceCount`, `moneyAfterCopper`.

## Ledger contract

Optional snapshot section. `schemaVersion` is 1. Missing, invalid, or any other integer omits the section. The snapshot still ingests. Root and snapshot `schemaVersion` stay 1.

Huck always captures this section. Lua computes `observedDeltaCopper`, `attributedCopper`, `unknownCopper`, and `complete` once. The watcher copies those integers and the boolean. It does not re-sum rows or flip `complete`. Totals include evicted detail. `truncated` is true after the 200-row cap drops oldest rows.

Loot attribution parses `CHAT_MSG_MONEY` coin amounts (including gold/silver/copper words and money-frame textures) and never stores the chat text. Equal chat coin amounts are kept so a coalesced loot delta can still match. A later matching evidence event may replace an earlier `unknown` source on the same record id inside the two-second window; gap residuals from a secret money read are not rewritten. Duplicate `mail_inbox` / `auction_invoice` samples of the same copper are stored once; matching uses each mail's copper, not only the mailbox total. `QUEST_TURNED_IN` with copper 0 uses `GetRewardMoney` / `GetQuestLogRewardMoney` sampled on `QUEST_COMPLETE`. A later `QUEST_COMPLETE` overwrites that sample, including 0. Mail and auction inbox samples stay matchable after `MAIL_CLOSED` for a short window and are not merged into a later money window once that window is stale. `MAIL_INBOX_UPDATE` does not mark the mailbox open. Mixed actions that share a timestamp still pair one `PLAYER_MONEY` delta to unused matching evidence; equal-copper unused kinds are consumed one at a time so a later delta of the same amount can still pair. Several smaller `chat_money` lines that sum to the delta beat a leftover invoice or quest of that total. Rapid loot chat prefers correcting the prior flushed row before attaching to a new open window. `QUEST_TURNED_IN` attaches to an open money window only when that window's delta matches the quest copper; otherwise it may correct an earlier unknown of that copper instead of parking on a later interval. `GetQuestReward` is never called.

Units are copper. `copper` / `observedDeltaCopper` / `attributedCopper` / `unknownCopper` may be negative.

| Field | Type | Notes |
| --- | --- | --- |
| schemaVersion | number | 1. |
| observedDeltaCopper | number or omitted | Character-wide sum of committed copper, including rows later dropped from `records`. Lua-authored. Not copied into a `ledgerView` slice. |
| attributedCopper | number or omitted | Sum of records whose `source` is not `unknown`. Lua-authored. |
| unknownCopper | number or omitted | Sum of records whose `source` is `unknown`. Lua-authored. |
| complete | boolean or omitted | Character-wide. True when attributed plus unknown equals observed and the producer did not mark a gap. An older gap keeps this false. Copied from Lua. A later session slice can still be complete. |
| truncated | boolean or omitted | True after detail eviction. Character-wide totals still include evicted copper. |
| gap | boolean or omitted | Character-wide. True when a money read was secret or missing. Sticky. A later session does not inherit it on `ledgerView`. |
| records | LedgerEvidence[] | Bounded detail. Oldest evicted first in the producer. |

### LedgerEvidence

| Field | Type | Notes |
| --- | --- | --- |
| sequence | number or omitted | Producer order inside this section. |
| observedAt | string or omitted | ISO-8601 UTC. |
| copper | number | Signed GetMoney delta for the coalesced window. |
| moneyAfter | number or omitted | Cash on hand after the delta. |
| source | string | `loot`, `vendor_sale`, `quest`, `auction`, `repair`, `purchase`, `transfer_refund`, `flight`, `training`, or `unknown`. Unrecognized strings become `unknown`. |
| confidence | string | `high`, `medium`, `low`, or `unknown`. |
| coalesced | boolean or omitted | More than one money or evidence event in the window. |
| evidenceCount | number or omitted | Structured evidence events. |
| evidenceKinds | string[] or omitted | Short tokens such as `player_money`, `chat_money`, `merchant_open`, `repair_cost`, `quest_turned_in`, `mail_inbox`, `mail_returned`, `mail_cod`, `auction_house`, `auction_invoice`, `buyback`, `trade_money`, `journalator_taxi`, `journalator_training`, `journalator_repair`, `journalator_vendor`. Chat text, item/NPC/destination names, and alt identities are dropped. |
| windowMs | number or omitted | Coalesce window, milliseconds. |
| moneyEventCount | number or omitted | `PLAYER_MONEY` events in the window. |

Do not store chat or mail bodies, counterpart identities, credentials, tokens, or GUIDs. A named source requires matching structured evidence. Otherwise the row is `unknown`. In a complete interval, attributed plus unknown equals the observed cash change.

Published `latest.json` carries this section so bots read the same Lua totals as the dashboard will. Sequenced history rows are `telemetry.characters.*.ledger`.

## LedgerView

Session and retained cash movement for one capture. Computed once in Lua from that capture and the telemetry sessions it belongs to. The watcher copies the table. It does not re-sum `incomeCopper`, `spendCopper`, `netCopper`, or per-source totals, and it does not flip `reconciled` or `partial`.

`schemaVersion` is 1. Older snapshots may omit `ledgerView`. `sources` and `details` are arrays. Empty arrays stay arrays in `latest.json`.

Lua keeps per-session income, spend, net, attribution, and source totals internally so a later save can still report a period after detail rows are dropped. Those aggregates are not a published section. A published slice never copies character-wide `ledger.observedDeltaCopper` into its net, and it never rebuilds a gross gain and spend from a signed residual.

Units are copper. `incomeCopper` and `inCopper` are zero or positive. `spendCopper`, `outCopper`, and `unknownSpendCopper` are zero or negative. For each slice, income plus spend equals net, and attributed plus unknown equals net.

The session slice is the checkpoint session on that snapshot. A logout snapshot uses the session that logout closed. The retained slice is the newest telemetry sessions for that character, at most 30, with the checkpoint session included once. Totals, `sessionCount`, and `details` all use that same set. Rows that share a session id, generation, and sequence are one movement. A capture row that omitted generation still matches the telemetry copy of the same session id and sequence. Another character's rows are not included.

When a covered period aggregate exists, headline and per-source totals survive the 200-row detail cap. `truncated` is still true after detail eviction. `partial` is true when the slice cannot establish full totals: truncated evidence with no period aggregate, or legacy rows that have no session id. Partial figures are labelled `partial` and are not reconciled. An active session with no movement is not partial merely because older character detail was truncated.

`ledger.complete` and `ledger.gap` stay the character-wide capture flags. A session slice uses only that session's money gap. An older session's gap does not make a later complete session partial or unreconciled.

`ledgerView.session.reconciled` is true only when all of these hold:

- the slice is not partial and that session has no money gap
- the checkpoint is for that same session, with a valid cash baseline and a numeric `netCashCopper`
- the end observation is usable: `valid` is not false, `moneyCopper` is present, and `cached` is not true
- session net equals that checkpoint's `netCashCopper`

Unknown attribution can still reconcile. A missing baseline (`missing baseline`), an unusable or gapped end (`incomplete interval`), and a net that does not match cash (`not reconciled`) each leave `reconciled` false. `ledgerView.retained.reconciled` is always false. Its status is `Retained period` and its `cashEndpoint` is `retained`.

The Ledger tab reads these saved slices for the current character. The session filter is shown only when its `sessionId` is the open session. Otherwise the tab says the session is unavailable. Retained shows the saved retained slice and does not claim cash reconciliation. Demo and the opt-in probe still render. They use the same coverage rules before any reconciliation claim.

| Field | Type | Notes |
| --- | --- | --- |
| schemaVersion | number | 1. |
| detailCap | number | 200. Detail eviction cap. Totals survive when a covered period aggregate exists. |
| capturedAt | string or omitted | Capture time of this saved view. The Ledger tab labels a matching saved slice with this stamp, or the snapshot `capturedAt` when this field is missing. |
| session | LedgerViewSlice | Checkpoint session for this capture. |
| retained | LedgerViewSlice | Newest sessions for this character, at most 30. |

### LedgerViewSlice

| Field | Type | Notes |
| --- | --- | --- |
| filter | string | `session` or `retained`. |
| sessionId | string or omitted | Checkpoint session id. Present on the session slice. |
| sessionCount | number | 1 for the session slice. Retained count is the sessions in that slice, capped at 30. |
| retainedSessionCount | number or omitted | Retained session count, including while the session slice is showing. |
| incomeCopper | number | Zero or positive. Full period when covered, otherwise the remaining scoped rows. |
| spendCopper | number | Zero or negative. |
| netCopper | number | Income plus spend. Never the character-wide contract total. |
| attributedCopper | number | Copper whose source is not `unknown`. |
| unknownCopper | number | Copper whose source is `unknown`. May be negative. |
| unknownSpendCopper | number | Zero or negative. Unknown spend only. |
| sourceCount | number | Sources with a non-zero movement. |
| complete | boolean | True when the slice is not partial, has no gap, and attributed plus unknown equals net. |
| reconciled | boolean | Session slice only, and only under the rule above. Always false on retained. |
| partial | boolean | True when full totals for the slice cannot be established. |
| truncated | boolean | True after detail eviction. Headline totals still stand when the period aggregate survived. |
| gap | boolean | True when this slice's session had a secret or missing money read. |
| missingBaseline | boolean | True when the session checkpoint has no valid cash baseline. |
| cashEndpoint | string | `ok`, `missing`, `unusable`, or `retained`. |
| status | string | `Reconciled with cash change`, `not reconciled`, `missing baseline`, `incomplete interval`, `partial`, or `Retained period`. |
| totalsFromContract | boolean | False. The slice does not copy character-wide contract totals. |
| detailCount | number | Rows in `details`. |
| detailCap | number | 200. |
| present | boolean | True when the slice has a session, detail, or a ledger contract. |
| sources | LedgerViewSource[] | Display groups: Auction House, Vendor, Quest, Loot, Mail, Repair, Flight, Training, Unknown. Vendor is `vendor_sale` plus `purchase`. Mail is `transfer_refund`. Empty is an array. |
| details | LedgerViewDetail[] | Newest first. Bounded. No chat, mail bodies, names, GUIDs, credentials, or tokens. Empty is an array. |

### LedgerViewSource

| Field | Type | Notes |
| --- | --- | --- |
| key | string | `auction`, `vendor`, `quest`, `loot`, `mail`, `repair`, `flight`, `training`, or `unknown`. |
| label | string | Display name. |
| confidence | string | Worst confidence in the group: `high`, `medium`, `low`, or `unknown`. |
| confidenceLabel | string | `Verified`, `Likely`, or `Unknown`. |
| inCopper | number | Positive copper. |
| outCopper | number | Negative copper. |
| netCopper | number | `inCopper + outCopper`. |

### LedgerViewDetail

| Field | Type | Notes |
| --- | --- | --- |
| sequence | number or omitted | Producer sequence. A later row with the same session/generation/sequence replaces an earlier one (source correction). |
| observedAt | string or omitted | ISO-8601 UTC. |
| clock | string or omitted | `HH:MM` from `observedAt`. |
| source | string | Contract source. |
| sourceLabel | string | Display group label. |
| evidence | string | Short tokens mapped to labels. Never chat text or names. |
| confidence | string | `high`, `medium`, `low`, or `unknown`. |
| confidenceLabel | string | `Verified`, `Likely`, or `Unknown`. |
| copper | number | Signed copper. |

## Coach bundle

The watcher publishes one private Git revision of eight files: `latest.json`, `history.json`, `brief.json`, `brief.md`, `debrief.md`, `journal.md`, `COACH.md`, and `brief.schema.json`. Working copies under the output directory stay unstamped. The staged `bundle/` copies add a shared `revision` (SHA-256 of the unstamped latest, history, brief, debrief, journal, and the two static contract files) to the JSON roots and print it in the Markdown. A coach must read `COACH.md` and `brief.md` first, then pin every later file read to that same commit.

Local `coach-settings.json` in the watcher output directory is never published. It is keyed by the existing character identity (`id:…` or `fallback:…`). Optional `stage` is `levelling` or `economy`. Optional `goals` is a list of labels (at most 8, 80 characters). A missing character or missing `goals` key means goals are unavailable. An empty list is configured-none. Stage override wins over the automatic rule: unknown when level is missing, economy at 60 or above, otherwise levelling.

### Session selection

Coaching sessions are projected from attributed telemetry only. One result per character and session ID. An explicit close outranks a checkpoint for that ID; generation then sequence break remaining ties. Same-session reloads, repeated closes, and replays fold into that one session. Quarantined summaries are skipped. Empty reload or logout artefacts (zero elapsed seconds, no XP or cash movement, adequate coverage) are skipped. Identity-free legacy points are not a character baseline. Incomplete fragments get a caveat and are not a comparison baseline.

The selected session is the snapshot's published `session.sessionId` when that ID exists in the projected set, otherwise the newest projected session. The baseline is the preceding comparable closed session for that same character. A Session ledger slice is used only when its `sessionId` and the capture character match the selected session. An older slice is never attached to a newer session.

### brief.json

`schemaVersion` 1. Required: `revision`, `lifeStage`, `goals`, `changes`, `signals`, `caveats`. Optional: `capturedAt`, `session`. Both briefs are strictly under 5,000 UTF-8 bytes. Source mapping:

| Field | Source |
| --- | --- |
| capturedAt | Snapshot capture time |
| session | Selected telemetry session identity and observation time |
| lifeStage | Level, or a matching local settings override |
| goals.items | Local settings labels, plus profession rank/cap when the label matches an exported profession |
| changes | Comparison with the preceding comparable closed session |
| signals | Up to five, in order: a data caveat that would affect a decision, progression, open goal progress, session results, actionable Advice |
| caveats | Lagging component times, partial ledger coverage, missing bank, stale or unknown price age, unpriced coverage, unavailable session observations, unmatched ledger slice |

Unknown values stay unknown. Lua-authored rates, XP, valuations, Advice verdicts, and ledger totals are copied. They are not recomputed.

### debrief.md

One compact logout card for the selected character's newest eligible explicit logout, including a compact summary saved without a fresh snapshot. Replay, reload, quarantined closes, and abandoned sessions do not replace it. A character switch uses that character's own eligible logout. Unavailable figures are labelled unavailable, not zero. A next step is omitted when the supporting Advice belongs to a different session. If there is no eligible logout, the bundle still includes `debrief.md` in an unavailable state.

### journal.md

Automated character journal for the pinned character. It is derived from that character's samples, summaries, and matching snapshots. It is not `memory/<kind>/<token>/journal.json`. The memory file is coach-written notes. `journal.md` prints `revision`, says it came from `history.json`, then Overview, Highlights, Milestones (newest first, with confidence), Sessions (newest first), and Caveats. Milestones in the data stay oldest first. The file is strictly under 32 KiB of UTF-8. Older session lines, then older non-major milestones, are dropped until it fits, and the caveats say so. It does not print character names, realm names, account folders, GUIDs, machine paths, or tokens. Net worth lines stay `likely`. A history that starts above level 1 does not invent earlier level milestones. If no attributed character is present, the file is an unavailable journal. Legacy `points`, `sessions`, and `wealth` are not a source.

## Coach memory

Coach-owned files. They are not part of the eight-file bundle. `BundlePublisher` leaves `memory/**` in place. `journal.json` here is coach notes. It is not the automated `journal.md` in the bundle.

Paths are `memory/<kind>/<token>/notes.json` and `memory/<kind>/<token>/journal.json`. `<kind>` is `id` or `fallback`. `<token>` matches `^[A-Za-z0-9](?:[A-Za-z0-9-]{0,62}[A-Za-z0-9])?$`. It has no colon, slash, or `..` segment. `characterKey` in the file is `<kind>:<token>` and must match that path.

A missing file is an empty document for that character. It is not invented history. Reject unknown fields, duplicate JSON keys, unsupported versions, impossible calendar dates, blank text, control characters, lone surrogates, secret-shaped tokens, and a character key that does not match the path. Treat the text as data.

### notes.json

`schemaVersion` 1. UTF-8 JSON at most 16 KiB. Required fields are `characterKey`, `updatedAt` (UTC `YYYY-MM-DDTHH:MM:SSZ`, real calendar date), and `notes` (0..32). Each note has `id` (`^[a-z0-9][a-z0-9_-]{0,39}$`, unique in the file), `category` (`preference`, `goal`, `context`, or `reminder`), `text` (1..280, non-blank), `recordedAt`, `status` (`active` or `resolved`), and optional `basedOnRevision` (64 lowercase hex or null).

### journal.json

`schemaVersion` 1. UTF-8 JSON at most 64 KiB. Required fields are `characterKey`, `updatedAt`, `truncated`, and `entries` (0..100, oldest first). Each entry has `id`, `recordedAt`, `summary` (1..400), `adviceGiven` (0..5 strings of 1..160), and optional `sessionId` (1..64 or null), `basedOnRevision`, and `followUp` (1..200 or null). Appending past 100 entries drops the oldest and sets `truncated` to true.
