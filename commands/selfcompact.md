This skill is the user-facing half of the hook script
`~/.claude/hooks/selfcompact.sh` — every command below is that script,
and it is registered on `Stop` + `PostCompact` in `~/.claude/settings.json`.
**The two are a pair: change the script's flags or defaults and update this file
in the same edit** (and vice versa). Design notes and test evidence:
`~/.claude/docs/devlog/claude_20260901-1535-claudemd-slim-and-autocompact-portable.md`.
(Referenced by path, not `@`-imported, so running this skill doesn't pull ~200
lines of bash into the context it exists to protect.)

Don't worry about the context limit at all — it auto-compacts. If you see the
context getting high, never let that stop you or cut work short: keep going.

**Never stop because context is filling up.**

If you genuinely need to compact right now, don't hand-roll it with tmux
send-keys — run this one line:

```bash
bash ~/.claude/hooks/selfcompact.sh --force
```

That submits `/compact` into this session and, once it finishes, the
`PostCompact` hook automatically sends you "continue and complete all tasks the
user asked for" — so you pick straight back up. Both hooks are already
registered; you don't need to send anything yourself.

Why not to do it manually: typing `/compact` in with `tmux send-keys` appends it
to whatever the user is *currently typing* in their input box and submits their
half-written sentence along with it. The flag-based path checks the input box is
empty first, re-verifies immediately before pressing Enter, and refuses outright
if a menu or permission dialog is open.

Notes:

- Only works inside tmux (it exits silently otherwise). The threshold also needs `jq`.
- The continue message fires after **any manual compaction** — one this script
  typed, or one the user typed themselves. It deliberately does **not** fire
  after Claude Code's own built-in auto-compaction (hook `trigger` is `"auto"`),
  which happens mid-turn and resumes by itself; typing at that would queue a
  spurious extra prompt.
- If it declines (user mid-typing, dialog open), **that's correct** — it logs the
  reason to `$TMPDIR/cc-autocompact.log` and the next turn-end retries
  automatically. Don't work around it by typing into the pane yourself.
- Typing and pressing Enter are separate keystrokes, and Enter can be swallowed
  while Claude Code is still opening the slash-command menu. The script waits
  `$AUTO_COMPACT_ENTER_DELAY` (1s) before Enter, then watches the input row for
  `$AUTO_COMPACT_CONFIRM_SECS` (10s) and presses Enter again for as long as the
  text is still sitting there — so `sent '/compact'` in the log now means it was
  really submitted, not just typed.
- The text is read back off the raw pane ignoring whitespace, so a message that
  wraps in a narrow pane is still recognised. A pane too small to show the whole
  message (under about 8 rows or 30 columns) can't be verified, so Enter is not
  pressed and the log says `ABORT before Enter`.
- It holds cc-notify's pane type-lock (`bin/cc-type-lock.sh`) for the whole
  type-and-confirm dance, because cc-notify's colour hook types `/color <name>`
  into the same box and PostCompact fires both at once — unserialised they glue
  their texts together and both abort. Without cc-notify installed the lock is a
  no-op and nothing changes.
- Run it, then finish your current turn normally. The compact runs at the turn
  boundary, not mid-response.
- The auto-continue message is generic, so if there's task detail that must
  survive, write a short handoff note to a file first (e.g.
  `docs/devlog/...` or a scratch file) and mention the path — a file survives
  compaction far better than anything you type into the prompt.
- It also fires on its own at the end of a turn once the context holds
  **400000 tokens** (default), so most of the time you never need to think about
  this. The count is the last API usage record in the session's transcript. A
  model whose window is smaller than that never gets there: Claude Code's own
  auto-compaction (`autoCompactWindow`) handles it, as it does a single turn that
  runs far past the threshold.

To change *when* it fires for one session (works on a session that's already
running, from inside it or from any other terminal):

```bash
H=~/.claude/hooks/selfcompact.sh
bash $H --show                              # effective threshold + where it came from
bash $H --set 250000                        # this session: compact at 250000 tokens
bash $H --set 0                             # this session: never auto-compact
bash $H --set 250000 --session <tmux-session>  # some other session, from outside
bash $H --unset                             # back to the default
```

Settings are keyed by **tmux session name** and beat `$AUTO_COMPACT_THRESHOLD`
(which can only be set when launching `claude`, and can't be changed afterwards).
`--set 0` disables **both** halves: no threshold compaction and no continue
message. Values are context tokens: 0, or 1000 and up. Smaller ones are leftovers
from when this was a percentage; in the variable or an old per-session file they are
ignored and the next source applies.
