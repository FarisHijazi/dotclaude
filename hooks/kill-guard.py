#!/usr/bin/env python3
"""PreToolUse(Bash) guard: signal exactly ONE literal PID per kill, never by name/pattern/group.

2026-12-06: a subagent's `pkill -x python` took down every Claude session on dev.
"""
import json
import os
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
    (re.compile(r"\bProcess\.kill\(\s*[^,]+,(?!\s*\d+\s*\))"), "Process.kill with a computed PID"),
    (re.compile(r"\bkill\s*\(?\s*['\"]?-?\w+['\"]?\s*,\s*[$@]"), "perl kill with a computed PID"),
]
SCRIPT_RAW = [
    (re.compile(r"""["'\s\[(](pkill|killall)\b"""), "runs pkill/killall"),
    (re.compile(r"""["']kill["']\s*,\s*(["']-\w+["']\s*,\s*)?(?!["']?\d+["']?\s*[\])])"""), "runs kill with a computed PID"),
    (re.compile(r"""\b(system|exec\w*|popen|run|call)\(\s*[f]?["'][^"']*\bkill\s+[^"'\d\s-]"""), "shells out to kill with a computed PID"),
]
RUNNERS = {"bash", "sh", "zsh", "dash", "source", ".", "python", "python3", "node", "perl", "ruby", "uv", "uvx", "bun", "deno", "tsx", "npx"}
CWD = os.getcwd()
KEYWORDS = {"do", "then", "else", "elif", "if", "while", "until", "!", "{", "}", "done", "fi"}
SHELLS = {"ssh", "bash", "sh", "zsh", "dash", "eval", "su", "watch", "tmux", "xargs"}
HEREDOC = re.compile(r"<<-?\s*['\"]?(\w+)['\"]?[^\n]*\n.*?\n\s*\1[ \t]*(?=\n|$)", re.S)
COMMENT = re.compile(r"(^|(?<=\s))#[^\n]*", re.M)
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


def split_substitutions(cmd):
    out, single, double, stack, i = [], False, False, [], 0
    while i < len(cmd):
        c = cmd[i]
        if c == "\\" and not single:
            out.append(cmd[i : i + 2])
            i += 2
            continue
        if c == "'" and not double:
            single = not single
        elif c == '"' and not single:
            double = not double
        elif not single and cmd.startswith("$(", i):
            stack.append(double)
            out.append('" ; ' if double else " ; ")
            double = False
            i += 2
            continue
        elif not single and not double and c == ")" and stack:
            double = stack.pop()
            c = ' ; "' if double else " ; "
        elif not single and c == "`":
            c = " ; "
        out.append(c)
        i += 1
    return "".join(out)


def problems(cmd, depth=0):
    if depth > 3:
        return []
    cmd = COMMENT.sub("", HEREDOC.sub("\n", cmd))
    try:
        lex = shlex.shlex(split_substitutions(cmd).replace("\n", " ; "), posix=True, punctuation_chars=";&|()")
        lex.whitespace_split = True
        toks = list(lex)
    except ValueError:
        return ["unparsable command containing pkill/killall"] if re.search(r"\b(pkill|killall)\b", cmd) else []
    found, seg = [], []
    for t in toks + [";"]:
        if t in OPS or set(t) <= set(";&|()"):
            found += [p for p in check(seg, depth) if p != DYNAMIC or KILLWORD.search(cmd)]
            if {w.rsplit("/", 1)[-1] for w in seg} & SHELLS:
                found += [p for w in seg if " " in w for p in problems(w, depth + 1)]
            seg = []
        else:
            seg.append(t)
    return found


def script(word):
    if word.startswith("-") or "$" in word:
        return None
    path = os.path.join(CWD, os.path.expanduser(word))
    if os.path.realpath(path) == os.path.realpath(__file__):
        return None
    return path if os.path.isfile(path) and os.path.getsize(path) < 2_000_000 else None


def scan_script(path, depth):
    try:
        text = open(path, errors="replace").read()
    except OSError:
        return []
    first = text.split("\n", 1)[0]
    shell = path.endswith((".sh", ".bash", ".zsh")) or (first.startswith("#!") and re.search(r"\b(ba|z|da)?sh\b", first))
    return problems(text, depth + 1) if shell else [why for rx, why in SCRIPT_RAW + RAW if rx.search(text)]


def check(seg, depth=0):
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
    if name in ("cd", "pushd") and len(words) > 1 and "$" not in words[1]:
        global CWD
        CWD = os.path.join(CWD, os.path.expanduser(words[1]))
        return []
    target = next((f for w in words[1:] if (f := script(w))), None) if name in RUNNERS else script(words[0])
    found = [f"script {target}: {p}" for p in scan_script(target, depth)] if target else []
    if found:
        return found
    if name in RUNNERS and ({"-c", "-e"} & set(words)):
        code = " ".join(words[1:])
        found = [why for rx, why in SCRIPT_RAW + RAW if rx.search(code)] if name not in SHELLS else []
        if found:
            return found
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
    global CWD
    try:
        event = json.load(sys.stdin)
    except ValueError:
        return 0
    cmd = event.get("tool_input", {}).get("command", "")
    CWD = event.get("cwd") or CWD
    found = problems(cmd)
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
