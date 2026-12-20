# Security Policy

## Reporting a vulnerability

If you discover a security or privacy issue in **Huck** or **Huck Companion** (such as a credential leak, path traversal, or unintended write outside `%USERPROFILE%\Huck`), please **do not open a public issue**.

Instead, report it privately using [GitHub Security Advisories](https://github.com/richardcb/huck/security/advisories/new).

## Privacy boundaries

- Huck never writes to `_forever_/WTF` or `_forever_/Interface/AddOns` from the companion watcher or MCP server.
- Huck never sells, posts, buys, disenchants, sends mail, or automates gameplay.
- Never share `github.token`, `FOREVER_SNAPSHOTS_TOKEN`, or raw `SavedVariables/Huck.lua` files in public issues or pull requests.
