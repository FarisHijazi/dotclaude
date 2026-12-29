---
name: claude-machine-migrate
description: Move, copy, sync or merge a Claude Code setup — ~/.claude settings, skills, commands, agents, hooks, memory, credentials and project conversation history — from one machine to another, so Claude runs signed-in with full history on the new box. Use this skill whenever the user talks about moving their work, setup, config, history or "everything" to another machine, a server, a VM, a new laptop, a dev box or a remote host; whenever they say they want to "continue there", "not sign in again", "keep my history", or "sync my .claude"; and whenever a project directory moves to a different path on a different host. Also use it when a migrated Claude Code is missing history, asks to log in again, or its hooks/statusline started failing after a move.
---

# Migrating a Claude Code setup to another machine

A Claude Code setup is four separate things that fail in four different ways.
Copying the directory handles only the first.

| Layer | Lives in | Fails as |
|---|---|---|
| Config & extensions | `~/.claude/{settings.json,skills,commands,agents,hooks,memory}` | hooks error every turn |
| Credentials | **OS keychain on macOS**, `~/.claude/.credentials.json` elsewhere | asks you to sign in again |
| Project history | `~/.claude/projects/<path-mangled-name>/` | `--continue` finds nothing |
| Native dependencies | `plugins/cache`, `node_modules`, `node`, `python3` | plugins/statusline break |

Work through them in that order, then verify. Read
`references/platform-notes.md` for the per-OS specifics (credential locations,
rsync flavors, exclusion table) — pull it up before the first copy, not after.

## Before you touch anything

Establish these, because every later decision depends on them:

```bash
ssh <target> 'uname -s -m; echo "home=$HOME"; for c in node python3 rsync git claude; do
  printf "%-8s %s\n" "$c" "$(command -v $c || echo MISSING)"; done'
```

- **Source OS vs target OS** — decides where credentials live and which files are
  poison (a macOS `.dylib` on Linux).
- **The target's `$HOME`** — the project history name is derived from the
  project's absolute path, so a different home means a different name.
- **Whether `node` and `python3` exist.** Most hooks and statuslines are node or
  python scripts. A box with no node fails every hook, which reads as "Claude is
  broken" rather than "a dependency is missing".

Confirm this is a copy, not a move. Never delete the source `~/.claude` while a
session is running there — that is the session you are talking to. Say plainly
that you copied, and let the user clean up afterwards.

## 1. Config and extensions

Copy `~/.claude` with **anchored** excludes. See the exclusion table in
`references/platform-notes.md`; the short version is: keep every `.json` under
`plugins/` but none of its downloaded payload, because that payload is compiled
for the source machine's OS and CPU.

An unanchored `--exclude 'tmp/'` matches `tmp/` at *every* depth and will
quietly drop `jobs/*/tmp/`. Anchor with a leading slash — `--exclude '/tmp/'` —
so it only means the top-level one.

Then verify by **listing files, not by eyeballing sizes**:

```bash
# on the source, applying the same exclusions as the copy
find ~/.claude -type f ... | sed 's|.*/\.claude/||' | sort > /tmp/src.txt
ssh <target> 'cd ~/.claude && find . -type f | sed "s|^\./||"' | sort > /tmp/dst.txt
comm -23 /tmp/src.txt /tmp/dst.txt      # present on source, missing on target
```

If the missing list is non-empty, group it by top directory before concluding
anything — a cluster under one folder is usually an over-broad exclude, not a
transfer failure.

### Fix hardcoded absolute paths

Hooks normally use `$HOME`, but one written in a hurry will hardcode
`/Users/<name>/...` or `/home/<name>/...`. On the new machine that path does not
exist and the hook fails on every single turn.

```bash
grep -oE '(/Users|/home)/[^"]*' ~/.claude/settings.json | sort -u
```

For each hit, rewrite **the target's copy** so it no-ops when absent rather than
erroring, and keep a backup:

```text
test -f "<path>" && python3 "<path>" || true
```

Do not silently delete the hook — guarding preserves the user's intent if they
later clone the missing repo. Re-validate the JSON after editing.

### Resolve dangling symlinks

A symlink pointing outside `~/.claude` copies as a symlink and lands broken. A
dangling entry inside `skills/` is worse than a missing one, because it looks
installed.

```bash
ssh <target> 'find ~/.claude -xtype l'
```

Repoint each one at the target's equivalent path if it exists, copy the real
content in if it is small, or remove it. Finish with zero.

## 2. Credentials — the step with a silent failure mode

**On macOS the live token is in the login Keychain, and the on-disk
`~/.claude/.credentials.json` is often stale.** Linux and Windows read the file.
So a plain directory copy carries a file that looks right, is the wrong
credential, and fails at first use.

Compare before choosing a source:

```bash
kc=$(security find-generic-password -s "Claude Code-credentials" -a "$USER" -w)
echo "keychain: ${#kc} bytes"; wc -c < ~/.claude/.credentials.json
```

Different sizes mean the file is stale — take the Keychain. Pipe it over
**stdin**, never as a command argument, since arguments are visible in the
target's process list:

```bash
security find-generic-password -s "Claude Code-credentials" -a "$USER" -w \
  | ssh <target> 'umask 077; mkdir -p ~/.claude; cat > ~/.claude/.credentials.json'
```

Confirm mode `600`, then report the **refresh token expiry** — that is how long
the user has before they must sign in again — and the count of MCP OAuth entries
carried across. Never print token values.

If the source has no keychain entry and no valid file, stop and have the user run
`claude` and sign in on the target. Signing in is theirs to do, not yours.

## 3. Project history — delegate, do not hand-roll

`~/.claude/projects/` names each folder after the project's **absolute path**
with separators replaced (`/Users/me/Projects/app` → `-Users-me-Projects-app`).
Move the project or change the home directory and the history is orphaned: every
byte copied, and `--continue` still sees nothing.

**The `/migrate` command owns this step — invoke it, per project, rather than
reimplementing it here.** Read `~/.claude/commands/migrate.md` and follow it: it
knows the local and remote flows, bootstraps `uvx` on the target, resolves
`.incoming` conflicts, and — critically — **rewrites the old absolute path inside
the transcript text**, which a hand-rolled copy does not.

A plain `cp` of `projects/<name>/` fails twice over: it lands under a directory
name the target never looks up, and it leaves thousands of stale source paths
embedded in the chat content. Both look like success at the time.

Only fall back to copying by hand if `uvx` cannot be made to run on either end —
and if you do, copy the whole directory (transcripts have sibling `subagents/`
and `workflows/` files) and tell the user the in-transcript references were not
rewritten.

## 4. Native dependencies

Install whatever the hooks and statusline need — check `settings.json` for which
interpreters are actually invoked, rather than guessing. Excluded plugin payloads
re-download on first run because the `plugins/*.json` config came across.

State plainly which plugins cannot work on the target OS (notification plugins
built on macOS-only tooling are the usual case) instead of leaving the user to
discover it.

## 5. Verify — each rung tests something the one below cannot

Do not report success before the resume rung. Everything above it passes on a
setup with no history at all.

```bash
ssh <target> 'export PATH="$HOME/.local/bin:$PATH"; cd <project>
  claude --version'                                    # binary
ssh <target> '... claude -p "Reply with exactly: OK"'  # credentials
ssh <target> '... claude -p "Run: ls | wc -l" --allowed-tools Bash'   # tools + hooks fire clean
ssh <target> '... claude --continue -p "What did you just report?"'   # history is actually wired
```

Then run two `claude -p` calls concurrently to confirm the setup is not
single-use.

Watch for a tell on the tool-use rung: if the reply follows a personal
convention from the user's global `CLAUDE.md` (a required sign-off, a format
rule), the instruction files loaded correctly. That is stronger evidence than
the file merely existing on disk.

## Keeping them in sync afterwards

A migration is a one-off; ongoing work happens on both machines. For that,
`~/.claude/scripts/claude-history-sync.py` does a two-way pass:

```bash
claude-history-sync.py            # one pass
claude-history-sync.py -n -v      # show what would move
claude-history-sync.py --interval 300
```

It syncs exactly the projects whose directory exists on **both** machines —
that single rule is the whole scoping model, so nothing leaks onto a box that
does not have the project checked out. It holds off on any transcript touched in
the last `settle_seconds`, because syncing a live session is the reliable way to
manufacture a merge conflict. It keeps **no state file**: `claude-migrate
import` merges, so a repeat run just reports `identical`.

Config is `~/.claude/history-sync.json` — peers with `ssh`, `identity` and a
`path_map`. Give the `identity` explicitly rather than relying on an ssh agent;
a timer-launched run has no agent. On macOS a LaunchAgent needs `PATH` set in
`EnvironmentVariables` too, or `uvx` will not be found.

Run it from whichever machine can open the connection — it drives both
directions, so the usual case of an unreachable laptop still syncs.

## Reporting

Lead with what was verified, not what was copied — "resume works, two instances
ran" beats "2.0 GB transferred". Then give:

- the file-count delta, and why any gap is benign
- **the credential expiry date**
- what was deliberately excluded and what re-downloads by itself
- anything you edited on the target, and where the backup is
- remaining manual steps, each with its exact command

Call out the near-misses explicitly — a stale credential file, an over-broad
exclude, a hardcoded hook path. Those are the failures that would otherwise
surface hours later as "Claude is broken on the new box".
