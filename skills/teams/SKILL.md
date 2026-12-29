---
name: teams
description: Run the Microsoft Teams CLI (`teams`, from teams-connector) against multiple Microsoft accounts by setting `TEAMS_PROFILE=<name>`, with per-account profiles under `~/.config/teams-connector/profiles/<name>/`. Use when asked to read or search Teams chats and channels, send a Teams message, add or remove an emoji reaction, watch for reactions as a trigger, list/set up Teams profiles, or sign a new Microsoft account in. Works even in tenants that have approved no third-party app, by acting through the user's own signed-in Teams web session.
---

# teams multi-account usage

`teams` is the Microsoft/Teams counterpart to `gws`, and follows the same pattern:
**one isolated config directory per account**, selected with a native environment
variable. No wrapper, no aliases.

Source: the `teams-connector` checkout, called `$TEAMS_CONNECTOR` below; its path on this
machine is in `~/.claude/CLAUDE.local.md`. Run it with
`uv run --directory $TEAMS_CONNECTOR teams …`, or install it
once with `uv tool install --from $TEAMS_CONNECTOR teams-connector`.

```text
~/.config/teams-connector/profiles/
  <profile-1>/     <- e.g. work
  <profile-2>/     <- e.g. client-a
    config.json    <- transport, bridge port, bridge token   (chmod 600)
    state/         <- watch cursors, own-reaction ledger, MSAL token cache
```

**`TEAMS_PROFILE` moves the state as well as the config**, and that is
load-bearing: the watch cursor, the own-reaction ledger and the token cache must
never be shared between tenants. Each profile also gets its **own bridge port and
its own bridge token**, so a browser tab signed into one tenant cannot execute
commands aimed at another.

## Running a command against a profile

Prefix inline, so the choice travels with the command:

```bash
TEAMS_PROFILE=<name> teams doctor                      # always start here
TEAMS_PROFILE=<name> teams chats
TEAMS_PROFILE=<name> teams messages <conversation-id> --since 2h --json
TEAMS_PROFILE=<name> teams reactions <conversation-id> <message-id>
TEAMS_PROFILE=<name> teams react   <conversation-id> <message-id> 👀
TEAMS_PROFILE=<name> teams unreact <conversation-id> <message-id> 👀
TEAMS_PROFILE=<name> teams send    <conversation-id> "text"
```

- A **chat** id looks like `19:<hash>@thread.v2`.
- A **channel** is one slash-joined string: `<teamId>/<channelId>`.
- `--since` takes an ISO stamp or an age (`30m`, `2h`, `3d`) and filters on
  **modified** time, so a reaction on an old message surfaces it.
- `--json` on any read verb for scripting.

## Adding a profile (one-time per account)

```bash
teams profile add <name>            # own dir, own port, own token
teams profile list                  # '*' marks the active one
TEAMS_PROFILE=<name> teams profile show
```

Then give that profile a working transport — try Graph first only if the tenant
is known to be cooperative, otherwise go straight to the bridge:

```bash
# A. tenant allows Graph (needs an Entra app AND a tenant admin to consent)
TEAMS_PROFILE=<name> teams graph setup      # prints the exact steps + which
TEAMS_PROFILE=<name> teams graph login      # permissions require an admin

# B. tenant allows nothing (the normal case)
TEAMS_PROFILE=<name> teams bridge serve     # leave running; own port per profile
TEAMS_PROFILE=<name> teams bridge token     # paste into the extension popup
teams bridge install                        # prints how to load extension/
# then open https://teams.microsoft.com in that browser and re-run doctor
```

`teams doctor` names every transport, says what each can do, and what to fix. It
exits non-zero when nothing is live.

## Reaction triggers (the launcher primitive)

```bash
TEAMS_PROFILE=<name> teams watch --emoji 🤖 --emoji 🔍 --emoji 📝 \
  --exec $TEAMS_CONNECTOR/examples/launcher.sh
```

The hook script receives `TEAMS_EVENT_KIND`, `TEAMS_CONVERSATION_ID`,
`TEAMS_MESSAGE_ID`, `TEAMS_EMOJI`, `TEAMS_USER_ID`, `TEAMS_USER_NAME`,
`TEAMS_MESSAGE_TEXT`, `TEAMS_MESSAGE_URL`, `TEAMS_EVENT_AT`, `TEAMS_EVENT_SOURCE`,
`TEAMS_DEDUPE_KEY`. Use `--once` for a single pass and `--dry-run` to detect
without writing any cursor state.

**The first run on a conversation is deliberately silent** — it records existing
reactions instead of firing a trigger for each one.

## As an MCP server

```bash
claude mcp add teams -- env TEAMS_PROFILE=<name> teams mcp
```

Nine tools: `teams_doctor`, `teams_me`, `teams_list_conversations`,
`teams_list_messages`, `teams_get_message`, `teams_send_message`, `teams_react`,
`teams_unreact`, `teams_watch_once`. One MCP server per profile — the profile is
baked into the registration.

## Notes for Claude

- **Ask which profile if ambiguous**, exactly as with `gws`. Account-to-profile
  mapping for this user is in `~/.claude/CLAUDE.local.md`.
- Prefer the inline env-var prefix over `export`, so the account choice cannot
  leak into later unrelated commands.
- **`teams doctor` first** whenever anything fails. "No results" and "no transport
  is live" are different problems and it distinguishes them; the verbs raise named
  errors rather than returning empty lists.
- **`teams send` posts to real people.** Confirm the conversation and the text
  before running it. It is the user's own account, with no bot badge and no
  disclaimer, so a message is indistinguishable from one they typed — treat it
  with that weight.
- **`teams unreact` refuses by default** to remove a reaction the tool did not set
  itself (tracked in the per-profile own-reaction ledger). If it refuses, that
  reaction was almost certainly a human's — do not reach for `--force` without
  asking.
- Reading is free and safe: `chats`, `messages`, `reactions`, `doctor`, `me`.
- If the bridge says "no Teams tab attached", the fix is a browser action the user
  must take (open teams.microsoft.com in the browser holding the extension), not
  anything you can do.
