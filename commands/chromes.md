---
description: List connected Chrome browsers across every configured Claude account
allowed-tools: Read, ToolSearch, mcp__account-chrome__list_connected_browsers
---

List all connected Chrome browsers across accounts. This is the cross-account command, unlike the account-local native `/chrome` settings panel.

1. Read `~/.claude/chrome-profiles.json` if present. Use its device IDs only as saved identity hints, not as proof that a browser is connected.
2. Load `mcp__account-chrome__list_connected_browsers` with ToolSearch if necessary, then call it once. Do not substitute `mcp__claude-in-chrome__list_connected_browsers`, which lists only the native account.
3. Display every returned browser in one table with profile or host, Claude account alias, platform, connection state, and the exact aggregate device ID. Keep the returned account prefix in device IDs. Match saved profile identities against the native ID after the aggregate prefix. Mark identities without a verified mapping as unidentified instead of guessing from connection-order names.
4. Report all `accountStatuses` that are not available. A failed account lookup is unavailable, not an empty account. If the aggregate tool itself is unavailable, explain that this session needs the account-aware launcher. Never present an account-local listing as a complete aggregate.
5. If a saved profile is absent from a successful result for its owning account, mark it not connected separately. If its owning account is unknown or unavailable, mark its connection state unknown instead. If `expected_hosts` is present in the saved map, list expected hosts with no identified live device separately as "No connected device identified". These are expected hosts, not discovered browsers. Never count saved profiles or expected hosts as live connections or claim a complete fleet from an expected count.

Listing is read-only. Do not select a browser, create tabs, navigate, open account pages, or change any browser configuration.
