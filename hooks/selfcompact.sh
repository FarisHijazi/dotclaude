#!/usr/bin/env bash
# Auto-compact a Claude Code session when its context fills up, then tell it to
# continue. Registered on Stop + PostCompact in settings.json; documented for
# users in commands/selfcompact.md (KEEP THE TWO IN SYNC).
#
#   Stop:                  context tokens >= threshold -> type /compact
#   PostCompact trigger=manual -> type "continue ..."
#   PostCompact trigger=auto   -> nothing
#
# Why the trigger split: Claude Code's OWN auto-compaction fires mid-turn and
# resumes by itself, so nudging it would queue a spurious extra prompt. A
# *manual* /compact — whether we typed it or the user did — leaves the session
# sitting idle, and that is the case worth continuing. (`trigger` is the
# documented PostCompact matcher: "manual" | "auto".)
#
# Threshold, in context TOKENS: --set <tokens> per tmux session >
# $AUTO_COMPACT_THRESHOLD > THR_DEFAULT. 0 disables both halves. --force compacts
# now regardless. It used to be a percentage, so a leftover 1..THR_MIN-1 (or
# anything non-numeric) is ignored and the next source applies.
#
# SAFETY: everything is typed into the pane with `tmux send-keys`, so it may only
# be sent when the Claude Code input box is EMPTY — otherwise "/compact" is
# appended to whatever the user is mid-way through typing and submitted with it.
# No hook/env/API exposes unsubmitted input, so the box is read off the screen
# with cc-prompt-state (from the cc-notify plugin). If it can't be read we do
# nothing: a missed compaction is recoverable, a mangled message is not.
#
# Requires: tmux, jq, cc-prompt-state (on $PATH or via $CC_PROMPT_STATE).
set -uo pipefail

THR_DEFAULT=400000
THR_MIN=1000
TMP="${TMPDIR:-/tmp}"; TMP="${TMP%/}"
me="${0##*/}"

# Typing the text and pressing Enter are two separate keystrokes and the TUI
# needs a beat between them: as "/compact" lands Claude Code redraws the input
# row and opens the slash-command menu, and an Enter that arrives mid-redraw is
# swallowed. ENTER_DELAY is that pause; CONFIRM_SECS is how long afterwards the
# input row is watched to prove the text really left it.
ENTER_DELAY="${AUTO_COMPACT_ENTER_DELAY:-1}"
CONFIRM_SECS="${AUTO_COMPACT_CONFIRM_SECS:-10}"

MARK=$'\342\235\257'   # U+276F  the prompt marker Claude Code draws
NBSP=$'\302\240'        # U+00A0  see typed_text()

log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*" >>"$TMP/cc-autocompact.log"; }
die() { echo "$me: $*" >&2; exit 2; }

usage() {
  cat >&2 <<USAGE
usage: $me [--force] [--set <tokens>|--unset|--show] [--session <tmux-session>]

  --force            compact now, ignoring the threshold (self-trigger)
  --set <tokens>     auto-compact this session at <tokens> of context (0 = never)
  --unset            drop the per-session setting (back to \$AUTO_COMPACT_THRESHOLD / $THR_DEFAULT)
  --show             print the effective threshold and where it comes from
  --session <name>   act on another tmux session instead of the current one
USAGE
  exit 2
}

force=0 action='' want_thr='' want_sess=''
while [[ $# -gt 0 ]]; do
  case "$1" in
    --force|--skip-check) force=1 ;;
    --set)     action='set'; want_thr="${2:-}"; shift ;;
    --unset)   action='unset' ;;
    --show)    action='show' ;;
    --session) want_sess="${2:-}"; shift ;;
    *) usage ;;
  esac
  shift
done

# Per-session threshold file, keyed by tmux session name — the granularity the
# hook already works at (it types into `-t <session>`). Unlike the env var it can
# be changed while the session is running.
thr_file() { printf '%s/cc-ac-threshold-%s' "$TMP" "$(printf '%s' "$1" | tr -c 'A-Za-z0-9_.-' '_')"; }

# tmux session name: $1 if given, else the one holding $TMUX (socket,pid,$id).
resolve_sess() {
  command -v tmux >/dev/null || return 1
  if [[ -n "${1:-}" ]]; then
    tmux has-session -t "$1" 2>/dev/null || return 1
    printf '%s' "$1"; return 0
  fi
  [[ -n "${TMUX:-}" ]] || return 1
  local id="${TMUX##*,}"
  tmux display-message -t "\$${id#\$}" -p '#S' 2>/dev/null
}

valid_thr() { [[ "$1" == 0 || ( "$1" =~ ^[1-9][0-9]*$ && "$1" -ge "$THR_MIN" ) ]]; }

threshold_for() {  # "<tokens> <where it came from>"
  local v
  v=$(cat "$(thr_file "$1")" 2>/dev/null)
  valid_thr "$v" && { echo "$v set for this session"; return; }
  v="${AUTO_COMPACT_THRESHOLD:-}"
  valid_thr "$v" && { echo "$v from \$AUTO_COMPACT_THRESHOLD"; return; }
  echo "$THR_DEFAULT default"
}

if [[ -n "$action" ]]; then
  if ! sess=$(resolve_sess "$want_sess"); then
    [[ -n "$want_sess" ]] && die "no such tmux session: $want_sess"
    die "not inside tmux — pass --session <name>"
  fi
  f=$(thr_file "$sess")
  case "$action" in
    set)
      valid_thr "$want_thr" || die "--set takes context tokens: 0 (never) or a whole number >= $THR_MIN, e.g. 400000"
      printf '%s\n' "$want_thr" >"$f" ;;
    unset) rm -f "$f" ;;
  esac
  read -r thr src <<<"$(threshold_for "$sess")"
  if [[ "$thr" == 0 ]]; then echo "'$sess': auto-compact disabled ($src)"
  else echo "'$sess': auto-compact at $thr context tokens ($src)"; fi
  exit 0
fi

# ---- hook path (or --force from inside a session) ----------------------------

if [[ "$force" == 1 ]]; then
  event=Stop                              # self-triggered: no hook JSON on stdin
  trigger=manual
  sid="${CLAUDE_CODE_SESSION_ID:-}"
else
  input=$(cat || true)
  json_str() { printf '%s' "$input" | sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -1; }
  event=$(json_str hook_event_name)
  trigger=$(json_str trigger)
  sid=$(json_str session_id)
  transcript=$(json_str transcript_path)
fi
[[ -n "$sid" ]] || exit 0
sess=$(resolve_sess "") || exit 0          # not in tmux / no tmux → nothing to type into

# cc-prompt-state: explicit override, then $PATH, then the newest plugin-cache
# copy (any marketplace), then a local dev checkout. Never hardcode a version.
find_prompt_state() {
  [[ -n "${CC_PROMPT_STATE:-}" ]] && { printf '%s' "$CC_PROMPT_STATE"; return; }
  command -v cc-prompt-state 2>/dev/null && return
  local best='' f
  shopt -s nullglob
  for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/*/cc-notify/*/bin/cc-prompt-state \
           "$HOME"/Projects/cc-notify/bin/cc-prompt-state; do
    [[ -x "$f" && ( -z "$best" || "$f" -nt "$best" ) ]] && best="$f"
  done
  shopt -u nullglob
  printf '%s' "$best"
}
prompt_state=$(find_prompt_state)

# cc-notify ships the pane type-lock next to cc-prompt-state. Its cc-color-apply
# hook types `/color <name>` into this very pane, and PostCompact fires both at
# the same instant: unserialised, the box ends up holding
# '/color bluecontinue and complete all tasks...' and BOTH abort, so neither is
# ever submitted. Absent (no cc-notify) → no-op stubs, unchanged behaviour.
lock_lib="$(dirname "$prompt_state")/cc-type-lock.sh"
# shellcheck source=/dev/null
[[ -r "$lock_lib" ]] && . "$lock_lib"
declare -F cc_type_lock >/dev/null || { cc_type_lock() { :; }; cc_type_unlock() { :; }; }

# cc-prompt-state, with the input row's padding treated as the whitespace it is.
#
# Claude Code separates the "❯" marker from the text with U+00A0, and an EMPTY
# row is exactly "❯" + U+00A0 and nothing else. cc-prompt-state trims with
# [[:space:]], which matches U+00A0 on macOS but NOT under glibc — so on the
# Debian boxes an empty box read as "the user is typing" (one U+00A0 of
# "text"), and a typed line came back with a leading U+00A0 that could never
# equal what we typed. Same script, same session, opposite verdicts by OS.
#
#   stdout: the box text, U+00A0 folded to a space and trimmed
#   return: 0 = empty, 1 = holds text, 2 = no input box on screen
read_box() {
  local t rc
  t=$("$prompt_state" "$1" 2>/dev/null); rc=$?
  [[ "$rc" -eq 2 ]] && return 2
  t="${t//$NBSP/ }"
  t="${t#"${t%%[![:space:]]*}"}"
  t="${t%"${t##*[![:space:]]}"}"
  printf '%s' "$t"
  [[ -z "$t" ]]
}

# Wait briefly for the input box to be readable AND empty (cc-prompt-state exit
# 0). Straight after a compaction the pane is still redrawing and has no box at
# all (exit 2), so a single probe would abandon a session that is a moment away
# from being perfectly safe. Worst case ~2.4s. Together with ENTER_DELAY and
# CONFIRM_SECS a stuck send costs ~17s, which is why settings.json gives this
# hook a 20s timeout rather than the stock 5s.
box_empty() {
  local i
  for ((i = 0; i < 8; i++)); do
    read_box "$sess" >/dev/null 2>&1 && return 0
    sleep 0.3
  done
  return 1
}

# The text in the input row of pane $1, all whitespace removed.
#
# Read off the raw pane, not through cc-prompt-state, for three reasons, each of
# which left our text sitting unsent:
#   * a recognised slash command is coloured, which cc-prompt-state drops as
#     decoration, so '/compact' reads back as '';
#   * text wider than the pane wraps onto a second, indented row ("user" +
#     "  asked for"), so it only equals what we typed once whitespace is ignored;
#   * in a pane of ~9 rows or less the wrapped box pushes its own bottom border
#     off the screen, and cc-prompt-state then finds no box at all.
#
# The row starts with "❯" + U+00A0; the transcript echo of an already SUBMITTED
# line is "❯" + an ordinary space, so it cannot match. The box ends at its bottom
# border or at the end of the pane.
# shortcut: a pane too small to show the whole text (under ~8 rows or ~30
# columns) never matches, so nothing is submitted; shorten the message if needed.
typed_text() {
  tmux capture-pane -p -t "$1" 2>/dev/null | awk -v mark="$MARK$NBSP" '
    index($0, mark) == 1 { on = 1; t = ""; $0 = substr($0, length(mark) + 1) }
    index($0, "─") == 1  { on = 0 }
    on { t = t $0 }
    END { print t }' | sed "s/$NBSP//g" | tr -d '[:space:]'
}

# Does the input row of pane $1 hold exactly $2? A dialog or menu covers the
# row, and anything the user added makes it differ: both are a "no".
still_typed() { [[ "$(typed_text "$1")" == "${2//[[:space:]]/}" ]]; }

# Keep pressing Enter while $1 is still sitting in the input row, for up to
# CONFIRM_SECS. The first Enter does not always take — it can arrive while
# Claude Code is still opening the slash-command menu — and then nothing is
# submitted, the context never shrinks, and the next Stop hits the same wall.
# Returns as soon as the row clears. still_typed is its own dialog guard: a
# permission dialog covers the input row, so our text cannot be seen there.
confirm_submitted() {
  local want="$1" deadline n=0
  deadline=$(( $(date +%s) + CONFIRM_SECS ))
  while :; do
    sleep 0.5
    if ! still_typed "$sess" "$want"; then
      [[ "$n" -gt 0 ]] && log "$sess: '$want' went through after $n extra Enter(s)"
      return 0
    fi
    [[ $(date +%s) -ge "$deadline" ]] && return 1
    tmux send-keys -t "$sess" Enter
    n=$(( n + 1 ))
  done
}

# Type $1 into the pane and submit it — only into an empty input box.
# One pane, one typist: hold the lock across the whole check-type-verify dance.
send() {
  local rc
  cc_type_lock "$sess" || { log "$sess: SKIP — another hook holds the pane type-lock"; return 1; }
  send_locked "$1"; rc=$?
  cc_type_unlock
  return "$rc"
}

send_locked() {
  local want="$1" i
  [[ -x "$prompt_state" ]] || { log "$sess: ABORT no cc-prompt-state (cannot verify the box is empty)"; return 1; }
  box_empty || { log "$sess: SKIP box not empty / not present — user is typing or a dialog is open"; return 1; }
  tmux send-keys -t "$sess" -l -- "$want"
  sleep "$ENTER_DELAY"

  # The user can start typing, or a dialog can open, between the check and now,
  # so press Enter only once the box holds exactly what we typed (a busy box can
  # take a moment to draw it). Otherwise abort WITHOUT backspacing: our text
  # sits there unsent (harmless), whereas blind backspaces would eat the
  # characters they just typed.
  for ((i = 0; i < 8; i++)); do
    still_typed "$sess" "$want" && break
    sleep 0.3
  done
  if ! still_typed "$sess" "$want"; then
    log "$sess: ABORT before Enter — input row reads '$(typed_text "$sess")', expected '$want' (user typing, dialog open, or pane too small)"
    return 1
  fi
  tmux send-keys -t "$sess" Enter
  log "$sess: sent '$want'"
  confirm_submitted "$want" ||
    log "$sess: WARNING '$want' STILL in the input row after ${CONFIRM_SECS}s"
}

mtime() {  # epoch seconds; GNU stat then BSD stat, 0 if neither works
  local t
  t=$(stat -c %Y "$1" 2>/dev/null) || t=$(stat -f %m "$1" 2>/dev/null) || t=0
  [[ "$t" =~ ^[0-9]+$ ]] || t=0
  printf '%s' "$t"
}

enabled() { local t; read -r t _ <<<"$(threshold_for "$1")"; [[ "$t" != 0 ]]; }

# Context tokens in use, from the newest API usage record in transcript $1.
# Everything before a compaction boundary is gone from the context, so reaching
# one first means 0: a stale record there must not trigger a second compaction.
context_tokens() {
  { tac "$1" 2>/dev/null || tail -r "$1"; } 2>/dev/null | jq -nRr '
    first(inputs | fromjson? |
      if .type == "system" and .subtype == "compact_boundary" then 0
      elif .type == "assistant" and (.isSidechain | not) and .message.model != "<synthetic>"
      then .message.usage | select(.) | .input_tokens + .cache_creation_input_tokens
           + .cache_read_input_tokens + .output_tokens
      else empty end)'
}

pending="$TMP/cc-ac-pending-$sid"          # debounces the Stop path only

case "$event" in
  Stop)
    if [[ "$force" == 0 ]]; then
      enabled "$sess" || exit 0
      read -r thr _ <<<"$(threshold_for "$sess")"
      command -v jq >/dev/null || { log "$sess: jq is not installed, cannot count context tokens"; exit 0; }
      # The reply that just ended may not be written yet, so this can lag by one.
      used=$(context_tokens "$transcript")
      [[ "$used" =~ ^[0-9]+$ && "$used" -ge "$thr" ]] || exit 0
      log "$sess: context $used tokens >= $thr"
    fi
    # Skip only while a compact we triggered is still in flight (<2 min); stale → retry.
    if [[ -e "$pending" ]]; then
      (( $(date +%s) - $(mtime "$pending") < 120 )) && exit 0
      rm -f "$pending"
    fi
    : >"$pending"
    # Nothing submitted (user typing / dialog open) → drop the marker so the next
    # Stop retries instead of leaving a 2-minute dead window.
    send '/compact' || rm -f "$pending"
    ;;
  PostCompact)
    rm -f "$pending"                       # a compaction happened: unblock Stop
    # Continue after ANY manual /compact, not just ours: the session is idle
    # either way, and the whole point is that context pressure never stops work.
    if [[ "$trigger" == auto ]]; then
      log "$sess: PostCompact trigger=auto — Claude resumes on its own, not typing"; exit 0
    fi
    enabled "$sess" || { log "$sess: PostCompact but auto-compact is disabled here"; exit 0; }
    send 'continue and complete all tasks the user asked for'
    ;;
esac
exit 0
