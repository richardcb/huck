![Huck Advice tab in the Un'Goro Primordial theme](https://raw.githubusercontent.com/richardcb/huck/main/docs/curseforge/media/hero-ungoro.png)

# Your heads-up dashboard and AI coach for World of Warcraft: Forever.

**Huck is a free, open-source, read-only dashboard and economy companion for World of Warcraft: Forever.** Track your net worth, reconciled gold ledger, professions, and effort-adjusted sell/disenchant advice right in game — and optionally connect your own AI agent (Claude, Cursor, Codex, Antigravity, or any MCP client) on a second monitor.

**Get started:** install with the CurseForge app, restart WoW completely, and click the gold minimap button (or type `/huck show`).

## Unified Home at a glance

See where your character stands without digging through five windows: XP progress and session ETA, rested XP, a configurable savings goal (like your Mount Fund), a continuous Net Worth & Gold chart (`Session`, `7d`, `All`), Value Breakdown (`Cash`, `Bags`, `Bank`, `Gear`), profession caps, Do Next actions, and your Recent Ledger.

![Huck Unified Home showing XP progress, Mount Fund, Net Worth & Gold chart, Value Breakdown, and Professions](https://raw.githubusercontent.com/richardcb/huck/main/docs/curseforge/media/overview.png)

## Effort-adjusted Advice (never auto-sells)

Huck compares **Auction House**, **Disenchant**, and **Vendor** routes by estimated net copper per minute of player effort — factoring in AH cuts, deposit quotes, disenchant yields, and profession skill-up value — and keeps confirmed upgrades, quest items, and your personal Keep/Reserve lists protected.

Hovering any bag or bank item also shows a compact tooltip verdict with the winning action and runner-up percentage. Huck is strictly **read-only**: it advises and never sells, posts, buys, or disenchants on your behalf.

## Honest, reconciled gold ledger

Track session and retained income, spending, and net cash flow across loot, quests, vendors, repairs, training, flight paths, and the Auction House. Huck checks its ledger totals against your actual observed cash change and tells you plainly when a session is **Reconciled** versus partial or unattributed.

![Huck Ledger tab showing session income, spend, net cash flow, and reconciliation status](https://raw.githubusercontent.com/richardcb/huck/main/docs/curseforge/media/ledger-ingame.png)

## Items, professions & 7 Warcraft biome themes

Inspect your top bag and bank stacks by AH value (with unpriced and 7d+ stale prices called out honestly), track profession recipes, reputations, and quest progress, and switch between **WoW-Native Bronze** and six illustrated Warcraft zone themes — **Elwynn Woodland**, **Northrend Frost**, **Stranglethorn Canopy**, **Un'Goro Primordial**, **Blackrock Forge**, and **Ashenvale Moonlit** — with toggleable ambient motion, `80%`–`120%` UI scaling, and a compact **Huck Live** HUD.

![Huck Items tab with AH valuation and price coverage](https://raw.githubusercontent.com/richardcb/huck/main/docs/curseforge/media/items.png)

![Huck Character tab showing professions, reputations, and quest progress](https://raw.githubusercontent.com/richardcb/huck/main/docs/curseforge/media/character.png)

## Connect your own AI coach (optional)

Want to chat with an AI coach on your second screen using your character's real numbers? Install the free, open-source **Huck Companion** from [GitHub](https://github.com/richardcb/huck) and run `huck-setup` (or `install.bat` on Windows). It watches your local `HuckDB` save file and exposes a read-only local **MCP server** for **Claude Desktop**, **Claude Code**, **Cursor**, **Codex**, **Antigravity**, or any standard MCP client — completely local, zero cloud account required.

## Feature summary

| Feature | What it does |
| --- | --- |
| **Read-only always** | Never sells, posts, buys, disenchants, sends mail, or automates gameplay. |
| **Honest data** | Shows data age (`Live`, `Cached`, `Stale`) and confidence (`Verified`, `Likely`, `Unknown`). Unpriced items are never valued at zero. |
| **Auctionator integration** | Reads your local Auctionator price cache and quote ages automatically (never triggers scans). |
| **ItemTree integration** | Protects quest, Waylaid Supplies, Darkmoon Faire, tool, and active profession-route items in Advice and blocks impossible disenchants. |
| **Journalator integration** | Surfaces realm-wide realised AH sale history in Advice and retroactively labels flight, training, repair, and vendor cash flows in Ledger. |
| **Per-character isolation** | Each character keeps its own history, goals, reserves, and prefs. |
| **Private by default** | Never stores chat, guild, friends, combat logs, or other players. |

## Getting started

1. **Install Huck** via the CurseForge app (or unzip `Huck-<version>.zip` into `_forever_/Interface/AddOns/`).
2. **Restart World of Warcraft completely** and enable **Huck** at character select.
3. **Click the gold minimap button** or type `/huck show`.
4. *(Optional)* Download **Huck Companion** from [github.com/richardcb/huck](https://github.com/richardcb/huck) to connect your AI agent via local MCP.

## FAQ

**Does Huck require the Companion or an AI agent?**  
No. The in-game add-on works completely standalone. The Companion is optional for players who want a second-screen AI coach via MCP.

**Which slash commands are available?**  
`/huck show` opens the dashboard without reloading, `/huck` saves a fresh snapshot and reloads UI, `/huck panel` toggles the Live HUD, `/huck minimap` toggles the minimap button, `/huck remind` toggles an optional post-Auctionator-scan hint, and `/huck help` lists them in chat.

**Does Huck ever write to my WoW folder or act in game?**  
No. The add-on only writes its own `HuckDB` SavedVariables, and the optional Companion never writes into `WTF` or `Interface/AddOns`.
