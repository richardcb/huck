# Contributing to Huck

Thanks for helping improve **Huck**!

## Core principles

Every change must preserve Huck's four principles:

1. **Honest data:** Surface data age (`Live`, `Cached`, `Stale`) and confidence (`Verified`, `Likely`, `Unknown`). Never treat unpriced items as worthless or missing data as zero.
2. **Never act in the game:** Huck is strictly read-only. Never automate selling, posting, buying, disenchanting, or mail.
3. **Private by default:** No real character data, Battle.net account names, SavedVariables dumps, or tokens in commits, tests, or screenshots. Use the synthetic fixtures and `Huck/SampleData.lua`.
4. **Compute once in Lua and export:** Derived wealth, ledger totals, and Advice verdicts are computed in Lua and copied verbatim by the companion.

## Running checks locally

Requirements: Lua 5.1, `luacheck`, and Python 3.11+ (`ruff`, `mypy`).

```text
lua5.1 tests/run.lua
python3 tests/check_lua_locals.py
luacheck Huck tests/dump_ui_scene.lua
ruff check companion tests scripts
mypy companion tests scripts
python3 -m unittest discover -s tests -p "test_*.py" -v
```

## Pull requests

- Keep PRs focused and include a regression test for bug fixes.
- If you edit `Huck/Huck.toc`, keep `Huck/Huck_Forever.toc` byte-identical.
- All contributions are licensed under **GPL-3.0-or-later** (see [LICENSE](LICENSE)).
