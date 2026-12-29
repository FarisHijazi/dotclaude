# Rename /terminate → /selfexit, /auto-compact → /selfcompact (2026-10-04)

- `skills/terminate/` → `skills/selfexit/` (frontmatter `name:` updated).
- `commands/auto-compact.md` → `commands/selfcompact.md`; the KEEP-IN-SYNC comment in
  `hooks/auto-compact-continue.sh` now points at the new path. The hook script itself keeps its name
  (settings.json registers it by path; nothing user-facing).
- Verified: a fresh `claude -p` lists `selfexit` and `selfcompact`, no old names.

## Side finding (not fixed): ssh to a work VM → 4x cc-notify banners

The Mac's `cc-remote-bridge` supervisor (pid 21544, up since 2026-09-16) has spawned FOUR stream
workers per host (2026-09-16, 09-20, 09-25, 09-30), all still alive, each tailing that VM's
`~/.claude/cc-events.jsonl` — so every event becomes 4 banners. The VM itself writes one line per event.

Cause: liveness is tracked only by `/tmp/cc-notify/bridge-<host>.pid` (cc-remote-bridge:228-232).
Those files get purged every few days (`bridge-supervisor.pid`, written once at start, is gone too),
the supervisor reads "no pidfile" as "dead" and spawns another streamer without killing the old one.
Same leak for the other three hosts. Expect a 5th generation at the next purge.

Fix direction: track children in the supervisor's memory (or `pgrep -P $$` per host), or keep state
outside /tmp; restart the launchd agent once to reap the extra generations.

**Update, same day:** fixed in cc-notify 1.9.3 (ef87976) — see that repo's `docs/devlog/claude_20261004-bridge-duplicate-streamers.md`.
