#!/usr/bin/env python3
"""PreToolUse(Bash) guard: signal exactly ONE literal PID per kill, never by name/pattern/group.

2026-12-06: a subagent's `pkill -x python` took down every Claude session on dev.
"""
import json
import re
import shlex
import sys

OPS = {";", "&&", "||", "|", "&", "(", ")", "\n", "|&", ";;"}
WRAPPERS = {"sudo", "nohup", "env", "command", "exec", "builtin", "time", "nice", "ionice", "doas"}
KILLWORD = re.compile(r"\b(kill|pkill|killall)\b")
DYNAMIC = "a kill-related command name held in a variable"
RAW = [
    (re.compile(r"\b(os|process)\.kill\(\s*(?!\d+\s*[,)])"), "os.kill/process.kill with a computed PID"),
    (re.compile(r"\bkillpg\b"), "killpg signals a whole process group"),
    (re.compile(r"\bpsutil\b.*\.(kill|terminate)\("), "psutil kill/terminate"),
]
KEYWORDS = {"do", "then", "else", "elif", "if", "while", "until", "!", "{", "}", "done", "fi"}
SHELLS = {"ssh", "bash", "sh", "zsh", "dash", "eval", "su", "watch", "tmux", "xargs"}
HEREDOC = re.compile(r"<<-?\s*['\"]?(\w+)['\"]?[^\n]*\n.*?\n\s*\1[ \t]*(?=\n|$)", re.S)
SIG = re.compile(r"^-(\d+|[A-Za-z][A-Za-z0-9+]*)$")


def kill_ok(args):
    rest = list(args)
    if rest[:1] in (["-l"], ["-L"]):
        return True
    if rest[:1] in (["-s"], ["-n"]) and len(rest) >= 2:
        rest = rest[2:]
    elif rest and SIG.match(rest[0]):
        rest = rest[1:]
    if rest[:1] == ["--"]:
        rest = rest[1:]
    return len(rest) == 1 and rest[0].isdigit() and int(rest[0]) > 1


def problems(cmd, depth=0):
    if depth > 3:
        return []
    cmd = HEREDOC.sub("\n", cmd)
    try:
        lex = shlex.shlex(cmd.replace("\n", " ; ").replace("$(", "; ").replace("`", " ; "), posix=True, punctuation_chars=";&|()")
        lex.whitespace_split = True
        toks = list(lex)
    except ValueError:
        return ["unparsable command containing pkill/killall"] if re.search(r"\b(pkill|killall)\b", cmd) else []
    found, seg = [], []
    for t in toks + [";"]:
        if t in OPS or set(t) <= set(";&|()"):
            found += [p for p in check(seg) if p != DYNAMIC or KILLWORD.search(cmd)]
            if {w.rsplit("/", 1)[-1] for w in seg} & SHELLS:
                found += [p for w in seg if " " in w for p in problems(w, depth + 1)]
            seg = []
        else:
            seg.append(t)
    return found


def check(seg):
    i = 0
    while i < len(seg):
        w = seg[i]
        if w in ("-u", "-g", "-C", "-p") or w == "timeout":
            i += 2
        elif w in WRAPPERS or w in KEYWORDS or w.startswith("-") or w.isdigit() or ("=" in w and not w.startswith("=")):
            i += 1
        else:
            break
    words = seg[i:]
    if not words:
        return []
    if "$" in words[0]:
        return [DYNAMIC]
    name = words[0].rsplit("/", 1)[-1]
    if name in ("pkill", "killall"):
        return [f"`{name}` selects by name/pattern"]
    if name == "xargs" and any(w.rsplit("/", 1)[-1] in ("kill", "pkill", "killall") for w in words[1:]):
        return ["`xargs kill` signals PIDs you have not read"]
    if name == "fuser" and any(w.startswith("-") and "k" in w for w in words[1:]):
        return ["`fuser -k` kills every process on a file/port"]
    if name == "kill" and not kill_ok(words[1:]):
        return [f"`{' '.join(words)}` is not exactly one literal PID"]
    return []


def main():
    try:
        cmd = json.load(sys.stdin).get("tool_input", {}).get("command", "")
    except ValueError:
        return 0
    found = problems(cmd) + [why for rx, why in RAW if rx.search(cmd)]
    if not found:
        return 0
    print(
        "BLOCKED by kill-guard: " + "; ".join(dict.fromkeys(found)) + ".\n"
        "Signal exactly ONE process per command: run `pgrep -a <name>` (or `ps`), read the output, "
        "then `kill <PID>` with the literal number. No pkill/killall/xargs kill/fuser -k, "
        "no $VAR or $(...) PIDs, no process groups, no multiple PIDs.",
        file=sys.stderr,
    )
    return 2


if __name__ == "__main__":
    sys.exit(main())
