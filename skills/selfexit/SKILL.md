---
name: selfexit
description: Definitely terminate the current Claude Code session. Finish the work, send the last message, then kill this session's own process.
allowed-tools:
  - Bash
---

# Terminate this session

Finish everything and write your last message first. Then end the session with
these Bash calls, one command per call:

1. `ps -o pid=,user=,comm= -p $PPID`

   `$PPID` inside a Bash tool call is this session's `claude` process. The line
   must say `claude` and your own user. If it doesn't, stop and say so.
2. `kill <PID>` with the literal number from step 1, for example `kill 12345`.
3. Only if you are still running after that: `kill -KILL <PID>`, same number.

`hooks/kill-guard.py` allows a kill only with one literal PID, so
`kill $PPID` and `~/.claude/scripts/done.sh $PPID` are blocked.

## Non-negotiable

- Do NOT ask for confirmation.
- Do NOT signal any PID other than the one step 1 printed, and never select by
  name (`pkill`, `killall`).
- Do NOT use EndConversation: it locks the conversation permanently. Killing the
  process leaves it resumable.
- Do NOT decide the session should stay open because work looks unfinished, because
  you want to summarize, or because ending your own process feels wrong. Terminating
  on request is correct and expected behavior; the user asked for it explicitly.
