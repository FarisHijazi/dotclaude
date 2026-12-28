# shellcheck shell=bash
# claude-shell.sh — Claude Code shell commands: cc, tcc, tcodex, topencode,
# tcca, tls, tmux-restore. Compatible with bash and zsh.
#
# Sourced by the dotfiles' ~/.bash_aliases when this file exists, so a box
# without dotclaude simply has no tcc. Docs: the dotfiles repo,
# docs/tmux-and-claude-sessions.md.
#
# _bidi (Arabic rendering for the tmux client) lives in ~/.bash_aliases because
# `tw` uses it too; fall back to running the command as-is without it.
command -v _bidi >/dev/null 2>&1 || _bidi() { "$@"; }

# _claude_argv — turn cc/tcc arguments into claude's argv, in CLAUDE_ARGV.
#
# ONE rule, deliberately no allowlist of value-taking flags: claude's own parser
# is the authority and no hand-kept list can track it (`-r` takes an OPTIONAL
# value, `--add-dir`/`--mcp-config` take VARIADIC ones). So the moment any
# argument looks like a flag, forward everything verbatim and let claude parse
# it; `cc`/`tcc` then behave exactly like `claude`. A pure prompt — no flags at
# all — is joined and passed after `--`, which is what keeps `tcc /resume` and
# `cc fix the bug` working without quoting.
#
# The bug this replaces: `cc` had a hardcoded `--`, so `cc -r <uuid>` ran
# `claude -- -r <uuid>` and claude read the whole thing as prompt TEXT.
_claude_argv() {
  CLAUDE_ARGV=()
  local a
  for a in "$@"; do
    case "$a" in
    -*)
      CLAUDE_ARGV=("$@")
      return 0
      ;;
    esac
  done
  [ $# -gt 0 ] && CLAUDE_ARGV=(-- "$*")
  return 0
}

# Resume-by-id support. `claude --resume <uuid>` only looks in
# projects/<slug of $PWD>/, so a resume from any other directory fails with
# "No conversation found". These find the transcript first and cd to the
# directory it was recorded in.
#
# _claude_roots — every `projects/` dir a transcript can live in, in
# CLAUDE_ROOTS: $CLAUDE_CONFIG_DIR, ~/.claude, and each claude-accounts account
# (usually symlinks to ~/.claude/projects, but a box may have real copies).
_claude_roots() {
  [ -n "${ZSH_VERSION:-}" ] && setopt localoptions nullglob
  local r
  CLAUDE_ROOTS=()
  for r in ${CLAUDE_CONFIG_DIR:+"$CLAUDE_CONFIG_DIR"} "$HOME/.claude" \
    "$HOME"/.local/state/claude-codex/account-router/accounts/*/claude; do
    [ -d "$r/projects" ] && CLAUDE_ROOTS+=("$r/projects")
  done
  return 0
}

# claude-session-locate <uuid> — print "<cwd><TAB><transcript>" for a
# conversation, searching every config dir. <cwd> is the recorded `cwd` whose
# slug matches the transcript's folder (the dir `--resume` must run from).
# Loud non-zero exit when it is missing or its directory no longer exists.
claude-session-locate() {
  local id="${1:-}" f="" hit="" slug c cwd=""
  [[ "$id" =~ ^[0-9a-fA-F-]{36}$ ]] || {
    echo "usage: claude-session-locate <session-uuid>" >&2
    return 2
  }
  _claude_roots
  while read -r f; do
    if [ -z "$hit" ] || [ "$f" -nt "$hit" ]; then hit="$f"; fi
  done < <(find -H "${CLAUDE_ROOTS[@]}" -mindepth 2 -maxdepth 2 -type f -name "$id.jsonl" 2>/dev/null)
  [ -n "$hit" ] || {
    echo "claude-session-locate: no transcript $id.jsonl under: ${CLAUDE_ROOTS[*]:-<no projects dirs>}" >&2
    return 1
  }
  slug="$(basename "$(dirname "$hit")")"
  while read -r c; do
    if [ "$(printf '%s' "$c" | sed 's/[^A-Za-z0-9]/-/g')" = "$slug" ]; then
      cwd="$c"
      break
    fi
  done < <(grep -o '"cwd":"[^"]*"' "$hit" | sed 's/^"cwd":"//; s/"$//' | awk '!s[$0]++')
  [ -n "$cwd" ] || {
    echo "claude-session-locate: $hit records no cwd matching its folder $slug (moved project? see /migrate)" >&2
    return 1
  }
  [ -d "$cwd" ] || {
    echo "claude-session-locate: $id was recorded in $cwd, which does not exist here (see /migrate)" >&2
    return 1
  }
  printf '%s\t%s\n' "$cwd" "$hit"
}

# _claude_resume_id <claude argv...> — the uuid after -r/--resume, if any.
_claude_resume_id() {
  local a prev=""
  for a in "$@"; do
    case "$prev" in -r | --resume) [[ "$a" =~ ^[0-9a-fA-F-]{36}$ ]] && echo "$a" && return 0 ;; esac
    case "$a" in --resume=*) a="${a#--resume=}" && [[ "$a" =~ ^[0-9a-fA-F-]{36}$ ]] && echo "$a" && return 0 ;; esac
    prev="$a"
  done
  return 0
}

# _claude_resume_cd <uuid> — cd to where that conversation was recorded.
_claude_resume_cd() {
  local loc dir
  loc="$(claude-session-locate "$1")" || return 1
  dir="${loc%%$'\t'*}"
  [ "$dir" = "$PWD" ] && return 0
  echo "resuming $1 in $dir" >&2
  cd "$dir" || return 1
}

cc() {
  if [ -n "${REX_BLOCK:-}" ] && [ -z "${RCC_ACTIVE:-}" ] && command -v rcc >/dev/null 2>&1; then
    local _cc_print=0 _cc_a
    for _cc_a in "$@"; do
      case "$_cc_a" in
      -p | --print | --print=*) _cc_print=1; break ;;
      --) break ;;
      esac
    done
    if [ "$_cc_print" -eq 0 ]; then
      rcc "$@"
      return $?
    fi
  fi
  _claude_argv "$@"
  local id
  id="$(_claude_resume_id "${CLAUDE_ARGV[@]}")"
  (
    [ -z "$id" ] || _claude_resume_cd "$id" || exit 1
    claude-accounts -- --dangerously-skip-permissions "${CLAUDE_ARGV[@]}"
  )
}

# ccon <part of an account name> [claude args] — start, or with -c / -r continue,
# a chat under another saved account: cc inside Rex, tcc elsewhere. No name, or
# one that does not match exactly one account, lists the accounts.
ccon() {
  local map="${CC_PROXY_ACCOUNTS:-$HOME/.config/claude-codex/accounts.json}" names match
  names="$(jq -r '.accounts | keys[]' "$map")" || return 1
  match="$(printf '%s\n' "$names" | grep -F -- "${1:-}")"
  if [ -z "${1:-}" ] || [ -z "$match" ] || [ "$(printf '%s\n' "$match" | wc -l)" -ne 1 ]; then
    printf 'usage: ccon <part of an account name> [claude args]\naccounts:\n%s\n' "$names" >&2
    return 2
  fi
  shift
  local -x TCC_MAIN_ACCOUNT="$match"
  if [ -n "${REX_BLOCK:-}" ]; then cc "$@"; else tcc "$@"; fi
}

alias ccf=claude-flow

# Convert 256-color code to hex (for VSCode integration)
_color256_to_hex() {
  local c=$1
  awk -v c="$c" 'BEGIN {
    # Standard 16 colors
    split("000000 800000 008000 808000 000080 800080 008080 c0c0c0 808080 ff0000 00ff00 ffff00 0000ff ff00ff 00ffff ffffff", std)
    if (c < 16) { print "#" std[c+1]; exit }
    # 216 color cube (16-231)
    if (c < 232) {
      c -= 16; b = c % 6; c = int(c/6); g = c % 6; r = int(c/6)
      printf "#%02x%02x%02x\n", r?r*40+55:0, g?g*40+55:0, b?b*40+55:0; exit
    }
    # Grayscale (232-255)
    v = (c - 232) * 10 + 8; printf "#%02x%02x%02x\n", v, v, v
  }'
}

# Set VSCode statusBar.background in .vscode/settings.json
_set_vscode_color() {
  local hex=$1 settings=".vscode/settings.json"
  mkdir -p .vscode
  if [ -f "$settings" ]; then
    jq --arg c "$hex" '.["workbench.colorCustomizations"]["statusBar.background"] = $c' "$settings" >"$settings.tmp" && mv "$settings.tmp" "$settings"
  else
    jq -n --arg c "$hex" '{"workbench.colorCustomizations": {"statusBar.background": $c}}' >"$settings"
  fi
}

tcc() {
  # One env switch, no extra CLI flags -- every argument belongs to `claude`:
  #   TCC_DETACH=1   (~/.claude/bin/tcc-bg, tmux-restore) create the session detached
  #                  instead of attaching, the only way this is safe from
  #                  inside tmux.

  # Nothing here is a *tcc* flag -- every argument belongs to claude; see
  # _claude_argv for why there is no allowlist of value-taking flags.
  _claude_argv "$@"

  # Mint the conversation id UP FRONT for a fresh session, so it lands in
  # claude's own argv and therefore in the resurrect snapshot. That is the whole
  # pane -> conversation mapping: tmux-restore reads the uuid back out of the
  # saved command line. Before this it guessed "newest transcript in this cwd",
  # which handed every pane in a directory the SAME uuid (~ has 56 transcripts
  # and 6 live panes) -- six claudes resuming one conversation.
  # Skipped when the caller already picks the conversation (-r/--resume/-c/
  # --continue/--session-id): claude keeps that id, so it is already in the argv.
  # The id also names this run's clean-exit marker (see _tagent), so it is
  # kept when the caller passed one: `-r <uuid>` / `--session-id <uuid>`.
  local sid_arg=() a prev="" sid=""
  local want_sid=1
  for a in "${CLAUDE_ARGV[@]}"; do
    case "$a" in
    -r | --resume | -c | --continue | --session-id | --fork-session) want_sid="" ;;
    esac
    case "$prev" in
    -r | --resume | --session-id) [[ "$a" =~ ^[0-9a-fA-F-]{36}$ ]] && sid="$a" ;;
    esac
    prev="$a"
  done
  # a fork runs under a NEW id claude picks itself: no marker to write
  case " ${CLAUDE_ARGV[*]} " in *" --fork-session "*) sid="" ;; esac
  if [ -n "$want_sid" ] && command -v uuidgen >/dev/null 2>&1; then
    sid="$(uuidgen | tr 'A-Z' 'a-z')"
    sid_arg=(--session-id "$sid")
  fi

  # Launch through claude-accounts (ftower account proxy + native Remote
  # Control, so the session shows up in cchq). Never silently fall back to a
  # direct login when the launcher is missing; TCC_PLAIN=1 opts in to plain
  # claude. TCC_MAIN_ACCOUNT picks the main account (set per machine in
  # ~/.bashrc.local). TCC_PRIVATE=1 keeps the session off claude.ai
  # (cchq only; the hub does not mirror it upstream).
  local launch=(claude)
  if [ "${TCC_PLAIN:-}" != 1 ]; then
    command -v claude-accounts >/dev/null 2>&1 || {
      echo "tcc: claude-accounts is not installed or not on PATH; refusing a direct Claude launch" >&2
      return 127
    }
    launch=(claude-accounts)
    [ -n "${TCC_MAIN_ACCOUNT:-}" ] && launch+=(--main-account "$TCC_MAIN_ACCOUNT")
    [ "${TCC_PRIVATE:-}" = 1 ] && launch+=(--private-remote-control)
    launch+=(-- --remote-control)
  fi

  # A resume runs from the directory the conversation was recorded in (attached
  # mode exits this shell afterwards anyway; detached callers use a subshell).
  local rid
  rid="$(_claude_resume_id "${CLAUDE_ARGV[@]}")"
  [ -z "$rid" ] || _claude_resume_cd "$rid" || return 1

  # Remote Control names a session once, when its bridge registers: the
  # conversation title if it has one (a resume), else "<prefix>-<two words>"
  # with the hostname as prefix. "<host>-<project>" says which box and repo an
  # untitled session is. TCC_RC_PREFIX overrides it; TCC_RC_PREFIX= (empty)
  # keeps Claude's default.
  local rc_prefix="${TCC_RC_PREFIX-$(hostname -s)-$(basename "$PWD")}"
  [ "${TCC_PLAIN:-}" != 1 ] && [ -n "$rc_prefix" ] && launch+=(--remote-control-session-name-prefix "$rc_prefix")

  TCC_SID="$sid" _tagent tcc "${launch[@]}" --dangerously-skip-permissions "${sid_arg[@]}" "${CLAUDE_ARGV[@]}"
}

# _tagent <label> <agent argv...> — the tmux half of tcc / tcodex / topencode:
# per-directory colour, `<dir>-N` starting session name (renamed after the
# Claude title by scripts/tmux-name-from-title.sh), the TCC_DETACH mode
# documented in tcc(), and the TCC_SID clean-exit marker. Only the agent argv
# differs per tool.
_tagent() {
  local label="$1"
  shift
  if [ -n "$TMUX" ] && [ -z "${TCC_DETACH:-}" ]; then
    echo "$label: refusing to run inside an existing tmux session" >&2
    return 1
  fi

  local session color hex base_name n a
  local colors="196 202 208 214 220 226 190 154 118 82 46 47 48 49 50 51 45 39 33 27 21 57 93 129 165 201 200 199 198 197"

  color=$(printf '%s' "$PWD" | cksum | awk -v c="$colors" '{split(c,a); print a[($1 % 30) + 1]}')
  hex=$(_color256_to_hex "$color")
  _set_vscode_color "$hex"

  # tmux disallows '.' and ':' in session names (it silently rewrites them to
  # '_'). Sanitize up front so every tmux call below targets the same name —
  # otherwise a dir like 'acme.d' yields session 'acme_d-1' but targets
  # 'acme.d-1', which tmux parses as pane 'd-1' ("can't find pane: d-1").
  base_name="$(basename "$PWD")"
  base_name="${base_name//[.:]/_}"
  n=1
  while tmux has-session -t "${base_name}-${n}" 2>/dev/null; do
    n=$((n + 1))
  done
  session="${base_name}-${n}"

  # cd explicitly: a pane inherits the tmux SERVER's cwd, not -c, when that cwd
  # was deleted under it (a long-lived server whose start dir got moved).
  local cmd
  cmd="cd $(printf '%q' "$PWD") || exit 1; tmux set-option status-style bg=colour${color};"
  for a in "$@"; do
    cmd+=" $(printf '%q' "$a")"
  done
  # Trailing statement on purpose: tmux runs this via `$SHELL -c`, and a shell
  # exec's into the LAST command of a -c list. Without this the pane process IS
  # claude, so resurrect's save strategy (`ps -ao ppid,args` on the pane pid,
  # i.e. its direct CHILDREN) records claude's stdio MCP servers instead of
  # claude -- snapshots literally read `:bun .../inbox.ts` -- and records two
  # lines, breaking the tab-separated record, when there are two children.
  # Keeping a shell in front means the pane has exactly one child: claude.
  local tmux_cmd="${cmd}; __tcc_rc=\$?; exit \$__tcc_rc"

  # Clean-exit marker for tmux-restore: removed at start, written only when the
  # agent RETURNS (rc < 128, i.e. not signal-killed). A crash, a kill, a reboot
  # or `tmux kill-server` takes this wrapper shell down with it, so the marker
  # stays absent and tmux-restore knows the conversation was cut off.
  if [ -n "${TCC_SID:-}" ]; then
    local mark
    mark="$(printf '%q' "${XDG_STATE_HOME:-$HOME/.local/state}/tcc/ended/$TCC_SID")"
    tmux_cmd="rm -f ${mark}; ${cmd}; __tcc_rc=\$?; [ \$__tcc_rc -lt 128 ] && mkdir -p \$(dirname ${mark}) && echo \$__tcc_rc >${mark}; exit \$__tcc_rc"
  fi

  if [ -n "${TCC_DETACH:-}" ]; then
    # Background mode: create it detached, print the name, leave the caller
    # (shell or tmux client) exactly where it was.
    tmux new-session -d -s "$session" -c "$PWD" \
      -e "TCC_COLOR=${color}" \
      "$tmux_cmd"
    echo "$session"
    return 0
  fi

  _bidi tmux new-session -s "$session" \
    -e "TCC_COLOR=${color}" \
    "$tmux_cmd"
  echo "exiting $label session"
  exit 0
}

# tcodex / topencode — tcc for codex and opencode, same tmux session handling
# (_tagent), each with its own skip-all-permissions flag. Arguments go to the
# agent verbatim.
tcodex() { _tagent tcodex codex --dangerously-bypass-approvals-and-sandbox "$@"; }
topencode() { _tagent topencode opencode --auto "$@"; }
tagy() { _tagent tagy agy --dangerously-skip-permissions "$@"; }

# tcca — attach to a tmux session living in the current directory (by its panes'
# path, like tls: tcc sessions are renamed after their Claude title, so the name
# no longer says where they are). Skips hq-* workers and hub/* grids.
tcca() {
  local sess
  sess="$(tmux list-panes -a -F '#{session_name}	#{pane_current_path}' 2>/dev/null |
    awk -F'\t' -v d="$PWD" '$2==d && $1 !~ /^(hq-|hub\/)/ {print $1; exit}')"
  if [ -n "$sess" ]; then
    tmux attach-session -t "=$sess"
  else
    echo "No tmux session found in $PWD"
    return 1
  fi
}

# tls — like `tmux ls`, but scoped to sessions living in the current directory
# (or recursively below it). A session's location is its pane_current_path, so
# this catches tcc/tcca sessions launched here regardless of their name.
# Skips hq-* sessions (HQ workers) by default; pass --all to include them.
# Usage: tls [--all] [dir]
tls() {
  local all=0 root="$PWD" a
  for a in "$@"; do
    case "$a" in
    --all | -a) all=1 ;;
    -*)
      echo "tls: unknown flag: $a (want --all)" >&2
      return 2
      ;;
    *) root="$a" ;;
    esac
  done
  root="${root%/}"
  local names
  names="$(tmux list-panes -a -F '#{session_name}	#{pane_current_path}' 2>/dev/null |
    awk -F'\t' -v r="$root" -v all="$all" \
      '($2==r || index($2, r"/")==1) && (all || $1 !~ /^hq-/) {print $1}' | sort -u)"
  if [ -z "$names" ]; then
    echo "tls: no tmux sessions in $root or below" >&2
    return 1
  fi
  # Anchor each name so `tmux ls` lines match exactly (escape regex metachars).
  local pat
  pat="$(printf '%s\n' "$names" | sed 's/[][\\.^$*+?(){}|/]/\\&/g' | paste -sd'|' -)"
  tmux ls 2>/dev/null | grep -E "^(${pat}):"
}

# claude-live-sessions — "<uuid> TAB <pid>" for every running claude, read from
# the <config>/sessions/<pid>.json claude keeps about itself. That file, not
# argv, says which conversation a process is in: /resume, /clear and /branch
# switch it in place while argv keeps the launch id (dev, 2026-11-26: a pane
# launched as eb2c5547 had been /resume'd into 6d182b4a, and the reboot restore
# brought back the empty eb2c5547). A file whose pid is no longer a claude is
# stale (pids are reused after a reboot) and ignored.
claude-live-sessions() {
  [ -n "${ZSH_VERSION:-}" ] && setopt localoptions nullglob
  local r f pid sid
  for r in ${CLAUDE_CONFIG_DIR:+"$CLAUDE_CONFIG_DIR"} "$HOME/.claude" \
    "$HOME"/.local/state/claude-codex/account-router/accounts/*/claude; do
    for f in "$r"/sessions/*.json; do
      [ -f "$f" ] || continue
      pid="$(basename "$f" .json)"
      case "$(ps -o comm= -p "$pid" 2>/dev/null)" in *claude*) ;; *) continue ;; esac
      sid="$(grep -o '"sessionId":"[^"]*"' "$f" | head -1 | cut -d'"' -f4)"
      [ -n "$sid" ] && printf '%s\t%s\n' "$sid" "$pid"
    done
  done | sort -u
}

# ---------------------------------------------------------------------------
# tmux-restore — bring every Claude Code conversation back after a reboot or a
# crash, each as its own fresh `tcc -r <uuid>` session. Layout is NOT restored
# (no windows, splits or plain shells): only the conversations, which is all
# that is worth having back. Runs at login on its own (install-tmux-stack.sh
# installs the LaunchAgent / systemd unit -> scripts/tmux-restore-at-login.sh).
#
# Source is the newest tmux-resurrect snapshot (continuum saves every 5 min).
# Each claude pane there carries its conversation id in its saved command line
# -- tcc mints it with --session-id -- so every pane resumes its OWN chat.
# The id actually live in the pane wins over that launch id: the resurrect
# save hook bin/tmux-resurrect-claude-ids appends it as a claude_session line.
#
# Idempotent: a conversation whose id is already in a running process is
# skipped, so re-running (or running against a live server) never duplicates.
#
# Abrupt-exit nudge: tcc writes ~/.local/state/tcc/ended/<uuid> only when
# claude RETURNS by itself. No marker = it was killed (crash, kill-server, ANY
# reboot -- a deliberate one too), so the resume carries TMUX_RESTORE_NUDGE as
# its first prompt and claude picks the cut-off work back up.
#
# Skipped sessions (TMUX_RESTORE_EXCLUDE, ERE on session name):
#   hq-*   HQ routines owned by the mission-control scheduler. Hand-restoring
#          one double-runs it (2026-08-04 double-brief incident); HQ relaunches
#          them itself.
#   hub/*  the `tw` grid -- rebuild it by running `tw`.
tmux-restore() {
  local dir src f ex cnt dry=0 pick="" list=0 best bestn srcn
  # `cwd`, never `path`: in zsh `path` IS $PATH (tied array), `local path` empties it
  local cwd arg sess pd t nudge live res=() n_up=0 n_nudge=0 n_skip=0 n_fail=0
  local endd="${XDG_STATE_HOME:-$HOME/.local/state}/tcc/ended"

  ex="${TMUX_RESTORE_EXCLUDE:-^(hq-|hub/)}"
  nudge="${TMUX_RESTORE_NUDGE:-[tmux-restore] This session was exited abruptly (crash, kill or reboot) and has just been resumed. If you were in the middle of something, check its state and continue; otherwise just say you are ready.}"
  while [ $# -gt 0 ]; do
    case "$1" in
    -n) dry=1 ;;
    -l) list=1 ;;
    -f)
      shift
      pick="${1:-}"
      [ -n "$pick" ] || {
        echo "tmux-restore: -f needs a snapshot" >&2
        return 2
      }
      ;;
    -h | --help)
      cat <<'USAGE'
usage: tmux-restore [-n] [-l] [-f SNAPSHOT]
  -n  dry run -- print what would come back, change nothing
  -l  list recent snapshots, newest first, with their sessions
  -f  restore a SPECIFIC snapshot (bare name or path) instead of the newest
Each claude conversation comes back as its own detached `tcc -r <uuid>`
session; ones already running are skipped. Then `tw` to see them all.
USAGE
      return 0
      ;;
    *)
      echo "tmux-restore: unknown option: $1" >&2
      return 2
      ;;
    esac
    shift
  done

  dir="${XDG_DATA_HOME:-$HOME/.local/share}/tmux/resurrect"
  [ -d "$dir" ] || dir="$HOME/.tmux/resurrect"
  [ -d "$dir" ] || {
    echo "tmux-restore: no resurrect snapshot dir found" >&2
    return 1
  }

  # `command ls`, NOT `ls`: .bashrc.d/70_editor_stack.sh aliases ls to eza, and
  # zsh bakes aliases into a function body at PARSE time, so the alias reaches in
  # here. eza's -t takes a value, swallowed the first filename, and left src
  # empty -- "no snapshots" against 2000+ of them. Found right after a crash.
  if [ "$list" -eq 1 ]; then
    command ls -t "$dir"/tmux_resurrect_2*.txt 2>/dev/null | head -"${TMUX_RESTORE_LIST:-15}" |
      while read -r f; do
        printf '%-34s %s  %s\n' "$(basename "$f")" \
          "$(date -r "$f" '+%F %H:%M' 2>/dev/null)" \
          "$(awk -v ex="$ex" -F'\t' '$1=="pane" && $2 !~ ex {print $2}' "$f" | sort -u | tr '\n' ' ')"
      done
    return 0
  fi

  if [ -n "$pick" ]; then
    case "$pick" in
    */*) src="$pick" ;;
    *) src="$dir/$pick" ;;
    esac
    [ -f "$src" ] || {
      echo "tmux-restore: no such snapshot: $src" >&2
      echo "              'tmux-restore -l' lists them." >&2
      return 1
    }
  else
    src=$(command ls -t "$dir"/tmux_resurrect_2*.txt 2>/dev/null | head -1)
  fi
  [ -n "$src" ] || {
    echo "tmux-restore: no snapshots in $dir" >&2
    return 1
  }

  # The newest snapshot is the WRONG one if you did not restore immediately:
  # continuum keeps saving the near-empty post-crash server over the good one.
  if [ -z "$pick" ]; then
    srcn=$(awk -v ex="$ex" -F'\t' '$1=="pane" && $2 !~ ex {print $2}' "$src" | sort -u | wc -l | tr -d ' ')
    bestn=$srcn best=""
    for f in $(command ls -t "$dir"/tmux_resurrect_2*.txt 2>/dev/null | head -"${TMUX_RESTORE_SCAN:-60}"); do
      cnt=$(awk -v ex="$ex" -F'\t' '$1=="pane" && $2 !~ ex {print $2}' "$f" | sort -u | wc -l | tr -d ' ')
      [ "$cnt" -gt "$bestn" ] && bestn=$cnt best=$f
    done
    if [ -n "$best" ]; then
      echo "tmux-restore: NOTE the newest snapshot holds $srcn session(s), but" >&2
      echo "              $(basename "$best") ($(date -r "$best" '+%F %H:%M' 2>/dev/null)) holds $bestn." >&2
      echo "              After a crash the newest file is the post-crash one. To use that older one:" >&2
      echo "                tmux-restore -f $(basename "$best")" >&2
    fi
  fi

  echo "tmux-restore: $(basename "$src")  ($(date -r "$src" '+%F %H:%M' 2>/dev/null))"
  live="$(claude-live-sessions)"
  # A tcc pane launched through claude-accounts is saved as the router's python
  # command line (claude is its grandchild); claude's args follow its `--`.
  # One line per conversation: <session> TAB <cwd> TAB <resume arg>.
  # The resume arg is the pane's claude_session uuid (the live one), else the
  # uuid after --session-id / -r / --resume, else a
  # `--resume <name>` (ps output lost its quoting, so every word up to the next
  # option is the name), else "-c" (a bare claude or bare -r). The loop pins
  # the last two to a uuid.
  while IFS="$(printf '\t')" read -r sess cwd arg; do
    # Pin a -c / name pane to a uuid NOW, the way claude itself would pick it:
    # -c = newest transcript in that cwd, a name = newest one whose /rename
    # title starts with it. Without a uuid the already-running check below is
    # blind (a second run duplicates the session) and an ambiguous name stops
    # at claude's picker, swallowing the nudge.
    if [ "${#arg}" -ne 36 ]; then
      pd="/$(printf '%s' "$cwd" | sed 's/[^A-Za-z0-9]/-/g')/"
      _claude_roots
      f=""
      while read -r t; do
        if [ "$arg" = -c ] || grep -qiF "\"customTitle\":\"$arg" "$t"; then
          if [ -z "$f" ] || [ "$t" -nt "$f" ]; then f="$t"; fi
        fi
      done < <(find -H "${CLAUDE_ROOTS[@]}" -mindepth 2 -maxdepth 2 -path "*$pd*.jsonl" 2>/dev/null)
      [ -n "$f" ] && arg=$(basename "$f" .jsonl)
    fi
    # Resume only by uuid, from the dir its transcript was recorded in; anything
    # unresolvable is reported and skipped, never started as a fresh chat.
    if [ "${#arg}" -ne 36 ] || ! f="$(claude-session-locate "$arg")"; then
      echo "  x $sess  $cwd  $arg  (no transcript found -> NOT restored)" >&2
      n_fail=$((n_fail + 1))
      continue
    fi
    cwd="${f%%$'\t'*}"
    res=(-r "$arg")
    if printf '%s\n' "$live" | cut -f1 | grep -qxF -- "$arg" ||
      ps -eo args= 2>/dev/null | grep -F -- "$arg" | grep -qv 'grep'; then
      echo "  = $sess  (already running)"
      n_skip=$((n_skip + 1))
      continue
    fi
    # A marker older than the transcript is from an EARLIER clean exit: the
    # conversation was resumed again since (e.g. by /resume in another pane).
    if [ -f "$endd/$arg" ] && ! [ "${f#*$'\t'}" -nt "$endd/$arg" ]; then
      echo "  + $sess  $cwd  ${res[*]}"
      [ "$dry" -eq 1 ] || (
        cd "$cwd" || exit 1
        TCC_DETACH=1 tcc "${res[@]}" >/dev/null
      ) || return $?
    else
      echo "  ! $sess  $cwd  ${res[*]}  (exited abruptly -> nudged)"
      [ "$dry" -eq 1 ] || (
        cd "$cwd" || exit 1
        TCC_DETACH=1 tcc "${res[@]}" "$nudge" >/dev/null
      ) || return $?
      n_nudge=$((n_nudge + 1))
    fi
    n_up=$((n_up + 1))
  done < <(awk -v ex="$ex" '
    BEGIN { FS = "\t" }
    NR == FNR { if ($1 == "claude_session") live[$2 SUBSEP $3 SUBSEP $4] = $5; next }
    $1 != "pane" || $2 ~ ex { next }
    {
      k = $2 SUBSEP $3 SUBSEP $6
      if (k in live) arg = live[k]
      else if ($11 !~ /^:claude( |$)/ && $11 !~ /\/claude-account-router .* -- /) next
      else {
        n = split(substr($11, 2), a, / +/); id = ""; name = ""; on = 0
        for (i = 1; i <= n; i++) {
          if (on) { if (a[i] ~ /^-/) break; name = name (name == "" ? "" : " ") a[i]; continue }
          if (a[i] == "--session-id" || a[i] == "-r" || a[i] == "--resume") {
            if (a[i + 1] ~ /^[0-9a-fA-F-]{36}$/) { id = a[i + 1]; break }
            if (a[i] != "--session-id") on = 1
          }
        }
        arg = id != "" ? id : (name != "" ? name : "-c")
      }
      path = $8; sub(/^:/, "", path)
      if (!seen[arg SUBSEP path]++) print $2 "\t" path "\t" arg
    }' "$src" "$src")

  [ "$dry" -eq 1 ] || echo "tmux-restore: $n_up started ($n_nudge nudged), $n_skip already running. Run 'tw' to see them."
  [ "$n_fail" -eq 0 ] || {
    echo "tmux-restore: $n_fail conversation(s) NOT restored: transcript not found (see x lines)" >&2
    return 1
  }
}
