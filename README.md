<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/banner-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/banner-light.svg">
    <img src="docs/assets/banner-dark.svg" alt="Huck: Read-only heads-up dashboard and local MCP coach for World of Warcraft: Forever" width="880">
  </picture>
</p>

<p align="center">
  A free, open-source, read-only dashboard and local AI-coach companion for <b>World of Warcraft: Forever</b>: track your net worth, reconciled gold ledger, professions, and effort-adjusted sell/disenchant advice in game — then connect your own AI agent (Claude, Cursor, Codex, Antigravity, or any MCP client) on monitor two.
</p>

<p align="center">
  <a href="https://github.com/richardcb/huck/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/richardcb/huck?filter=v*&style=flat-square&label=release&labelColor=251a11&color=d7a84f"></a>
  <a href="https://github.com/richardcb/huck/actions/workflows/lua-check.yml"><img alt="CI" src="https://img.shields.io/github/actions/workflow/status/richardcb/huck/lua-check.yml?style=flat-square&label=CI&labelColor=251a11"></a>
  <a href="LICENSE"><img alt="License: GPL-3.0" src="https://img.shields.io/badge/license-GPL--3.0-d7a84f?style=flat-square&labelColor=251a11"></a>
</p>

<p align="center">
  <img src="docs/curseforge/media/hero-ungoro.png" width="840" alt="Huck Advice tab in the Un'Goro Primordial biome theme showing real WoW Forever item icons, effort-adjusted Sell on AH verdicts, route comparison, and Verified badges">
</p>

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/curseforge/media/overview.png" width="416" alt="Huck Unified Home showing XP progress, Mount Fund goal, continuous Net Worth and Gold chart, Value Breakdown, Professions, and Recent Ledger">
      <br><sub><b>Unified Home.</b> XP ETA, savings goal, continuous Net Worth &amp; Gold chart, Value Breakdown, and professions at a glance.</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/curseforge/media/ledger-ingame.png" width="416" alt="Huck Ledger tab showing session income, spend, net cash flow, and reconciliation status">
      <br><sub><b>Reconciled gold ledger.</b> Session and retained income/spend totals checked honestly against your observed cash change.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="docs/curseforge/media/items.png" width="416" alt="Huck Items tab listing top owned stacks by AH value alongside unpriced and stale price coverage">
      <br><sub><b>Honest item valuation.</b> Top bag and bank stacks by AH value, with unpriced and stale (7d+) quotes called out clearly.</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/curseforge/media/character.png" width="416" alt="Huck Character tab showing professions, recipe scan age, reputations, and quest progress">
      <br><sub><b>Professions &amp; progress.</b> Learned recipes, standing bands, and quest progress without touching Blizzard windows.</sub>
    </td>
  </tr>
</table>

<p align="center">
  <a href="#quick-start">Quick start</a> ·
  <a href="#what-huck-does">What Huck does</a> ·
  <a href="#coach-mcp-server">Connect your AI agent</a> ·
  <a href="#companion-add-ons">Companion add-ons</a> ·
  <a href="#in-game-commands">In-game commands</a> ·
  <a href="#privacy-and-honesty">Privacy &amp; honesty</a>
</p>

---

## Quick start

Huck works in two layers. You can use the **in-game add-on on its own**, or add the **Huck Companion** to connect your AI agent of choice on a second screen.

### 1. Install the WoW Forever add-on

1. **CurseForge app (easiest):** search for **Huck** and install it into **World of Warcraft: Forever**, then skip to step 3.
2. **Manual install:** download `Huck-<version>.zip` from the [latest release](https://github.com/richardcb/huck/releases/latest) under *Assets* (not "Source code") and unzip it into `_forever_/Interface/AddOns/` so `Huck.toc` sits directly at:
   ```text
   World of Warcraft/_forever_/Interface/AddOns/Huck/Huck.toc
   ```
3. **Restart WoW completely**, enable **Huck** at character select, and enter the world. Click the gold minimap button or type `/huck show` to open the dashboard.

### 2. Install Huck Companion & connect your AI agent (optional)

Huck Companion is a lightweight Python 3.11+ background watcher + local stdio MCP server (zero third-party dependencies, no Windows SmartScreen unsigned `.exe` prompts).

- **Option A — `uv` or `pipx` (recommended, zero `PYTHONPATH`):**
  ```text
  uv tool install git+https://github.com/richardcb/huck.git
  huck-setup
  ```
  *(With `pipx`: `pipx install git+https://github.com/richardcb/huck.git`, then `huck-setup`.)*

- **Option B — Windows companion zip:**
  1. Install Python 3.11+ from [python.org/downloads/windows](https://www.python.org/downloads/windows/) (tick **Add python.exe to PATH**).
  2. Download and unzip `Huck-Companion-<version>.zip` from [GitHub Releases](https://github.com/richardcb/huck/releases) into a permanent folder (e.g. `C:\Tools\Huck`).
  3. Double-click **`install.bat`**.

`huck-setup` (and `install.bat`) auto-detects your WoW Forever folder, starts the local system-tray watcher at login on Windows, and walks you through connecting **Claude Desktop**, **Claude Code**, **Cursor**, **Codex**, **Antigravity**, or any generic MCP client — with optional automatic JSON config merge (`.bak` backup included).

---

## What Huck does

| Surface | What you get |
| --- | --- |
| **Unified Home** | XP progress and session ETA, rested XP, configurable savings goal (e.g. Mount Fund), continuous Net Worth & Gold chart (`Session`, `7d`, `All`), Value Breakdown (`Cash`, `Bags`, `Bank`, `Gear`), profession caps, Do Next actions, and Recent Ledger. |
| **Items** | Top owned stacks by AH value (or vendor value in Soulbound view) with honest price coverage: missing quotes, stale quotes (7+ days), and unknown age stay clearly labelled. |
| **Character** | Profession ranks, grouped learned recipes with search and scan age, reputation standing bands, and quest progress. Open a profession window once to capture its recipes. |
| **Ledger** | Session and retained income, spend, and net totals reconciled against your observed cash change, with explicit `Reconciled` vs partial/unattributed status. |
| **Advice** | On-demand Disenchant, Auction House, Vendor, and Keep/Review verdicts ranked by estimated net copper per minute of effort (plus skill-up value when supported), with per-character Keep/Reserve controls and compact item tooltips. |
| **Huck Live HUD** | Movable, scalable (`80%`–`120%`) compact HUD tracking live XP, rested XP, gold, zone, coordinates, quest readiness, and bag space. |
| **7 Biome Themes** | Switchable in the Settings drawer: **WoW-Native Bronze**, **Elwynn Woodland**, **Northrend Frost**, **Stranglethorn Canopy**, **Un'Goro Primordial**, **Blackrock Forge**, and **Ashenvale Moonlit**, with toggleable ambient motion. |

---

## Coach MCP server

The MCP server (`huck-mcp`, `py -3 -m companion.mcp`, or `py -3 -m companion --mcp`) is a local stdio process. It never listens on a network port and never writes to WoW's `WTF` or `Interface/AddOns` folders.

```text
huck-mcp --source local
```

`--source local` is the default. It reads the staged local bundle in `%USERPROFILE%\Huck` (or `~/Huck` on macOS/Linux) and makes zero HTTP requests. Pass `--wow-root <path>` if World of Warcraft is installed outside the default folder.

### Connect an agent

The fastest way is `huck-setup`:

```text
huck-setup --agent claude-desktop --apply   # also: claude-code, cursor, codex, antigravity, generic
```

Or configure your client manually:

- **Claude Code (installed via `uv` / `pipx`):**
  ```text
  claude mcp add --scope user huck -e PYTHONIOENCODING=utf-8 -- huck-mcp --source local
  ```
- **Claude Code (from an unpacked zip / source checkout in Command Prompt):**
  ```text
  claude mcp add --scope user huck -e "PYTHONPATH=%CD%" -e PYTHONIOENCODING=utf-8 -- py -3 -m companion.mcp --source local
  ```
  *(Use Command Prompt rather than PowerShell on Windows, as PowerShell's `claude` shim drops `--`.)*
- **Claude Desktop / Cursor / Antigravity:** run `huck-setup --agent claude-desktop --apply` (or `cursor` / `antigravity`) to merge `mcpServers.huck` into `claude_desktop_config.json` (or your editor's MCP config) with a `.bak` backup, or add it manually:
  ```json
  {
    "mcpServers": {
      "huck": {
        "command": "huck-mcp",
        "args": ["--source", "local"],
        "env": {
          "PYTHONIOENCODING": "utf-8"
        }
      }
    }
  }
  ```

### MCP tools, prompts, and skills

All tools are **read-only by default** and return explicit `capturedAt` and `ageSeconds` stamps:

- **Live character & economy:** `get_status`, `get_location`, `get_inventory`, `get_quests`, `get_ledger_by_range`, `get_milestones`, `get_character_journal` (and read-only resources `huck://character/journal.md`, `huck://character/milestones`, `huck://character/latest`), `wait_for_update`, and `capture_live_screen` (local-only read-only window capture).
- **Offline Forever lookups (with ItemTree):** `find_item`, `find_npc`, `find_quest`, and `find_price` read locally installed `ItemTree` / `ItemTree_Data` tables under `_forever_/Interface/AddOns/` (pass `--wow-root` if WoW is in a non-default folder). Every row carries an explicit provenance tier (`mined`, `player`, `recorded`, `era`, `predicted`, or opt-in `guess`).
- **Coach playbook prompt & Skills over MCP:** Every MCP client gets the standard `huck-coach-playbook` prompt via `prompts/list` and `prompts/get` (served from `coach/skills/huck-coach/SKILL.md`). Claude clients that advertise the beta `io.modelcontextprotocol/skills` extension during `initialize` can also load the same playbook via Skills over MCP (`skill://huck-coach/SKILL.md`).
- **Optional persistent coach memory:** Memory writes (`update_memory_note`, `append_journal_entry` under `memory/**`) stay dry-run only unless the server is started with `--allow-writes` and the tool call passes `confirm: true`.

### Optional GitHub snapshot publishing

Local-only + MCP is the default (`publish off (no repo configured)`). If you also want the watcher to commit your 8-file snapshot bundle to a **private** GitHub repository of your own (leaving unrelated paths such as `memory/**` untouched):

1. Create a private repository on GitHub (e.g. `yourname/my-wow-snapshots`).
2. Create a fine-grained personal access token scoped **only** to that repository with **Contents: Read and write**, and save the token in `%USERPROFILE%\Huck\github.token` (or env var `FOREVER_SNAPSHOTS_TOKEN`).
3. Pass `--github-repo yourname/my-wow-snapshots` (or set `HUCK_GITHUB_REPO=yourname/my-wow-snapshots`) when running `huck-watch` or `huck-mcp --source github`.

---

## Companion add-ons

Huck works standalone and automatically integrates (read-only) with these WoW Forever add-ons when installed:

- **Auctionator:** Supplies AH price quotes and quote ages for wealth valuation and Advice.
- **ItemTree & ItemTree_Data:** Protects quest, Waylaid Supplies, Darkmoon Faire, tool, and profession-route items in Advice, blocks impossible disenchants, and powers offline `find_item` / `find_npc` / `find_quest` / `find_price` MCP lookups.
- **Journalator & Journalator_Statistics:** Surfaces realm-wide realised AH sale history in Advice and retroactively labels unattributed Ledger cash flows (`flight`, `training`, `repair`, `purchase`, `vendor_sale`).

---

## In-game commands

| Command | Action |
| --- | --- |
| `/huck show` | Open the dashboard without taking a snapshot or reloading |
| `/huck` | Save a fresh snapshot and reload UI (waits until combat ends) |
| `/huck panel` | Toggle the Huck Live HUD (`show`, `hide`, `reset`, `scale 80\|90\|100\|110\|120`) |
| `/huck minimap` | Hide or restore the gold minimap button |
| `/huck remind` | Toggle an optional chat hint after an Auctionator full scan (off by default) |
| `/huck help` | List player commands (`/huck help dev` for layout self-check & debug commands) |

You can also bind **Toggle Huck dashboard**, **Toggle Huck live panel**, and **Capture Huck live screenshot** under **Options > Keybindings > Huck**.

---

## Privacy and honesty

- **Read-only always:** Huck never sells, posts, buys, disenchants, sends mail, or automates gameplay.
- **Private by default:** Everything stays on your machine (`HuckDB` and `%USERPROFILE%\Huck\`). Huck never records Battle.net account folder names, machine paths, chat, guild, friends, other players, or combat logs.
- **Honest data:** Every metric carries freshness (`Live`, `Cached`, `Stale`) and confidence (`Verified`, `Likely`, `Unknown`). An unpriced item is never treated as worthless, and a missing measurement is never treated as zero.
- **Zero writes into WoW:** The companion watcher and MCP server never write into `_forever_/WTF` or `_forever_/Interface/AddOns`.

---

## License

Huck is free software licensed under the [GNU General Public License v3.0](LICENSE) (`GPL-3.0-or-later`).
