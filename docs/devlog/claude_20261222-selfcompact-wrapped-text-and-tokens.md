# selfcompact: the continue message was typed and never sent; threshold is now tokens

2026-12-22. Report: the hook types "continue and complete all tasks the user
asked for" and it stays in the box. Follows
`claude_20260908-1930-autocompact-enter-and-nbsp.md` (plain path on purpose).

## Cause

Enter was never swallowed or late: the hook decided not to press it. The message
is 50 characters and most panes here are 45 columns wide by 8 to 12 rows, so it
wraps, and the check before Enter failed in two ways:

| pane | what the check saw | log line |
| --- | --- | --- |
| 10+ rows | `cc-prompt-state` joins the rows with the second row's indent, so `user  asked for` has two spaces and is not equal to what was typed | `ABORT before Enter — box is '...user  asked for'` |
| 9 rows or less | the two-row box pushes its own bottom border off the screen, so `cc-prompt-state` finds no box | `ABORT before Enter — no input box (dialog/menu on screen)` |

`/compact` is short, never wraps, and was always sent, which made it look like a
lost Enter. Five days of the log: 29 aborts and 32 sends of the message. In the
transcripts none of the 29 was submitted and all 32 sends arrived (10 of them
were queued first and merged with other queued prompts). No send ever needed a
second Enter. The unsent text also blocks later compactions, because the box is
then not empty.

Ruled out: the hook blocking the TUI (Enter sent while PostCompact is still
running is queued and submitted), the hook timeout, and a changed input row
(still `❯` + U+00A0, and `❯` + space for a submitted line).

## Fix

- `typed_text()` reads the row off the raw pane, from the marker to the bottom
  border or the end of the pane, and drops all whitespace. `still_typed()` is now
  an exact comparison of that with the message. It replaces both the
  `cc-prompt-state` read-back and the 24-character prefix match, so text the user
  adds behind ours now also stops Enter.
- The check before Enter polls for up to 2.4 s, for a box that draws slowly.
- `cc-prompt-state` still decides whether the box is empty before typing.

Limit: a pane too small to show the whole message (45x7, or under about 30
columns) cannot be verified, so Enter is not pressed.

## Threshold in tokens

- Default 400000 context tokens. `--set`, `--show`, `--unset`,
  `$AUTO_COMPACT_THRESHOLD` and the per-session file are all tokens; 0 disables.
- 1 to 999 and non-numeric values are leftovers from the percentage and are
  ignored; `--set` rejects them.
- The context meter's file holds only percentages (and scales them), so the count
  comes from the transcript: the newest main-chain assistant usage record, input
  + cache write + cache read + output. A compaction boundary newer than any usage
  counts as 0, so an old record cannot trigger a second compaction.
- It is checked at the end of a turn. Claude Code's own auto-compaction
  (`autoCompactWindow`) still covers a single turn that runs past it, and models
  with a smaller window.

## Tested

On a throwaway `tmux -L` server with a real `claude` 2.1.355; "submitted" means
the message is a user entry in that session's transcript.

| manual `/compact`, then the message | old hook | new hook |
| --- | --- | --- |
| 140x49 | submitted | submitted |
| 45x8, 45x9, 45x12 | 0 of 3 | 6 of 6 |
| 45x10, 36x9, 80x24 | not run | 3 of 3 |

- Installed hook with the full user settings, 45x8 twice, 45x9 twice, 45x12 once:
  submitted 5 of 5.
- Threshold set just above the count: nothing. Just below: `/compact`, then the
  message, submitted. A leftover `AUTO_COMPACT_THRESHOLD=60`: read as 400000.
- User text in the box, user text added behind ours, `/model` picker open,
  `--set 0`: no Enter, text untouched.
- A real automatic compaction (`trigger=auto`): nothing typed.
- 25 checks of the flags and the token reader, `shellcheck -x` clean.

Traps when testing: Ctrl+U clears one visual row, so a wrapped line needs several;
`/compact` right after a compaction has nothing to do; and with the full user
settings "continue" makes the session look for real work, so start it with
`--tools none`.
