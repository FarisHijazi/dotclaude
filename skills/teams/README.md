# teams skill

Multi-account usage of the `teams` CLI (`teams-connector`) — the Microsoft/Teams
counterpart to the `gws` skill, using the same one-config-dir-per-account pattern
selected by an environment variable.

Read `SKILL.md`. Source and full design notes:
the `teams-connector` checkout (path in `~/.claude/CLAUDE.local.md`) (`README.md`, `CLAUDE.md`,
`docs/PRIOR-ART.md`).

Scope note: Teams only. Outlook/mail is deliberately out — Graph mail has plenty
of working tooling already (e.g. `ms-365-mcp-server`), and unlike Teams reactions
it needs nothing invented.
