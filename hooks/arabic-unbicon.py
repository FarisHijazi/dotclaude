#!/usr/bin/env python3
import json
import re
import sys
import unicodedata

RUN = re.compile(r"[ﭐ-﷿ﹰ-ﻼ]+(?:[ \t]+[ﭐ-﷿ﹰ-ﻼ]+)*")


def decode(run):
    return unicodedata.normalize("NFKC", run[::-1])


def main():
    prompt = json.load(sys.stdin).get("prompt", "")
    pairs = {m: decode(m) for m in RUN.findall(prompt)}
    if not pairs:
        return
    lines = "\n".join(f"- `{bicon}` -> `{real}`" for bicon, real in pairs.items())
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "UserPromptSubmit",
        "additionalContext": (
            "The prompt contains Arabic copied from the BiCon-rendered terminal: reversed "
            "presentation-form glyphs, not the real characters. Use the decoded text in paths, "
            "searches and commands:\n" + lines
        ),
    }}, ensure_ascii=False))


main()
