#!/usr/bin/env bash
# rcc-session-sync.sh — Claude Code SessionStart hook for rcc.
# Sends the live session_id (on startup, /resume, /clear, /branch, -c) to rcc's
# private FIFO so rcc re-emits a signed OSC 7577 resume record without exposing
# OSC7577_TOKEN to Claude or its tools. Instant no-op outside rcc.
[ -n "${RCC_SID_FIFO:-}" ] && [ -p "$RCC_SID_FIFO" ] || exit 0

sid="$(python3 -c '
import json, re, sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(0)
s = d.get("session_id") or d.get("sessionId") or ""
if re.fullmatch(r"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}", s):
    print(s.lower())
' 2>/dev/null || true)"

[ -n "$sid" ] || exit 0
# Non-blocking write with 1s timeout so a dead watcher can never stall Claude.
timeout 1 bash -c 'printf "%s\n" "$1" > "$2"' _ "$sid" "$RCC_SID_FIFO" 2>/dev/null || true
exit 0
