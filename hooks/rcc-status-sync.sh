#!/usr/bin/env bash
# Claude Code Stop hook for Rex:
# 1. Maps cc-notify outcome emoji (🚨 💯 ✅ ❌ 🚫 🙋 👍 👎 🏃 ℹ️ 🥱) from the
#    last assistant reply into Rex OSC 7501 via rcc's private 0600 FIFO:
#      🥱 -> state=idle (quiet tick, suppresses Rex done banner)
#      🚨 -> state=error + msg="🚨 <summary>" (urgent Rex error alert)
#      others -> state=done + msg="<emoji> <summary>"
# 2. Renames the Rex session after Claude's customTitle / aiTitle / pane title
#    (first block only, never hq-* / hub/* / wm-*, collision -2/-3).
# Zero-cost no-op outside Rex.
[ -n "${REX_BLOCK:-}" ] || [ -n "${RCC_SID_FIFO:-}" ] || exit 0
set -u

payload="$(cat 2>/dev/null || true)"
[ -n "$payload" ] || exit 0

python3 - "$payload" <<'PY' >/dev/null 2>&1 || true
import base64, json, os, pathlib, re, subprocess, sys

try:
    ev = json.loads(sys.argv[1])
except Exception:
    sys.exit(0)

transcript = ev.get("transcript_path") or ""
fifo = os.environ.get("RCC_SID_FIFO") or ""
rex_block = os.environ.get("REX_BLOCK") or ""

TOKENS = ["🚨", "💯", "✅", "❌", "🚫", "🙋", "👍", "👎", "🏃", "ℹ️", "🥱"]

def read_transcript_info(path: str):
    last_text = ""
    custom_title = ""
    ai_title = ""
    if not path or not os.path.isfile(path):
        return last_text, custom_title, ai_title
    try:
        with open(path, "r", encoding="utf-8", errors="ignore") as f:
            lines = f.readlines()[-200:]
    except OSError:
        return last_text, custom_title, ai_title
    for line in lines:
        if not line.strip():
            continue
        try:
            obj = json.loads(line)
        except Exception:
            continue
        if isinstance(obj.get("customTitle"), str) and obj["customTitle"].strip():
            custom_title = obj["customTitle"].strip()
        if isinstance(obj.get("aiTitle"), str) and obj["aiTitle"].strip():
            ai_title = obj["aiTitle"].strip()
        if obj.get("type") == "assistant":
            msg = obj.get("message")
            content = msg.get("content") if isinstance(msg, dict) else None
            if isinstance(content, list):
                texts = [b.get("text", "") for b in content if isinstance(b, dict) and b.get("type") == "text"]
                joined = "\n".join(t for t in texts if t).strip()
                if joined:
                    last_text = joined
            elif isinstance(content, str) and content.strip():
                last_text = content.strip()
    return last_text, custom_title, ai_title

last_text, custom_title, ai_title = read_transcript_info(transcript)

# 1. Outcome emoji -> Rex OSC 7501 via rcc FIFO (delayed 0.35s so it lands after
#    Claude Code's own Stop OSC 7501 done report).
if fifo and os.path.exists(fifo) and last_text:
    tail = last_text.rstrip()
    token = ""
    for t in TOKENS:
        if tail.endswith(t) or (t == "ℹ️" and tail.endswith("ℹ")):
            token = t
            break
    if token:
        # Build clean single-line summary without control chars or trailing token.
        body = tail[:-len(token)].strip()
        first_line = ""
        for ln in body.splitlines():
            s = re.sub(r"[\x00-\x1f\x7f-\x9f]+", " ", ln).strip()
            if s:
                first_line = s
                break
        if len(first_line) > 84:
            first_line = first_line[:81].rstrip() + "..."
        if token == "🥱":
            target_state, target_msg = "idle", ""
            status_line = "STATUS:idle:"
        elif token == "🚨":
            target_state = "error"
            target_msg = f"🚨 {first_line}" if first_line else "🚨 Urgent attention required"
            b64 = base64.b64encode(target_msg.encode("utf-8")).decode("ascii")
            status_line = f"STATUS:error:{b64}"
        else:
            target_state = "done"
            target_msg = f"{token} {first_line}" if first_line else token
            b64 = base64.b64encode(target_msg.encode("utf-8")).decode("ascii")
            status_line = f"STATUS:done:{b64}"
        # Claude Code's own async Stop summary writes OSC 7501 1-4s after hooks
        # run. Re-check at 0.4s, 2.5s, and 6.0s (stopping immediately if a new
        # turn begins -> state in working/blocked) and only emit when Rex's
        # program_status was overwritten.
        helper = (
            "import json,os,subprocess,sys,time\n"
            "status_line,fifo,rex_blk,rex_srv,t_state,t_msg = sys.argv[1:7]\n"
            "def emit():\n"
            "  try:\n"
            "    fd=os.open(fifo, os.O_WRONLY|os.O_NONBLOCK)\n"
            "    os.write(fd, (status_line+'\\n').encode()); os.close(fd)\n"
            "  except OSError:\n"
            "    pass\n"
            "def cur_status():\n"
            "  if not rex_blk: return None, None\n"
            "  cmd=['rex'] + (['-S', rex_srv] if rex_srv else []) + ['block','call','-b',rex_blk,'program_status','{}']\n"
            "  try:\n"
            "    d=json.loads(subprocess.check_output(cmd, timeout=2, text=True, stderr=subprocess.DEVNULL))\n"
            "    recs=d.get('records') or []\n"
            "    if recs: return recs[0].get('state',''), recs[0].get('msg','')\n"
            "  except Exception:\n"
            "    pass\n"
            "  return None, None\n"
            "for wait_s in (0.4, 2.1, 3.5):\n"
            "  time.sleep(wait_s)\n"
            "  st, msg = cur_status()\n"
            "  if st in ('working', 'blocked'): break\n"
            "  if st == t_state and (msg or '') == t_msg: continue\n"
            "  emit()\n"
        )
        subprocess.Popen(
            [
                "python3",
                "-c",
                helper,
                status_line,
                fifo,
                rex_block,
                os.environ.get("REX_SERVER", ""),
                target_state,
                target_msg,
            ],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )

# 2. Auto-rename Rex session after Claude title (first block only, skip hq-*/hub/*/wm-*).
def first_block_of_session(sess_info: dict) -> str:
    wins = sess_info.get("windows") or []
    if not wins:
        return ""
    for layer in wins[0].get("layers") or []:
        blocks = layer.get("blocks") or []
        if blocks:
            return blocks[0].get("block_id", "")
    return ""

def slugify(raw: str) -> str:
    s = re.sub(r"^[\u2733\u2800-\u28FF]\s+", "", raw.strip())
    if not s or s == "Claude Code":
        return ""
    s = s.lower()
    s = re.sub(r"[^\w-]+", "-", s, flags=re.UNICODE)
    s = s.strip("-")
    return s[:40]

if rex_block:
    try:
        sess_info = json.loads(
            subprocess.check_output(["rex", "session", "inspect", rex_block, "--json"], timeout=2, text=True)
        )
    except Exception:
        sess_info = {}
    sess_id = sess_info.get("session_id", "")
    cur_label = sess_info.get("label", "")
    if (
        sess_id
        and cur_label
        and not cur_label.startswith(("hq-", "hub/", "wm-"))
        and first_block_of_session(sess_info) == rex_block
    ):
        raw_title = custom_title or ai_title
        if not raw_title:
            try:
                tinfo = json.loads(
                    subprocess.check_output(["rex", "block", "call", "-b", rex_block, "title", "{}"], timeout=2, text=True)
                )
                tstr = tinfo.get("title", "")
                if re.match(r"^[\u2733\u2800-\u28FF]\s+", tstr):
                    raw_title = tstr
            except Exception:
                raw_title = ""
        slug = slugify(raw_title)
        if slug and cur_label != slug and not re.match(rf"^{re.escape(slug)}-[0-9]+$", cur_label):
            try:
                all_s = json.loads(subprocess.check_output(["rex", "ls", "--json"], timeout=2, text=True))
                taken = {s.get("label", "") for s in all_s.get("sessions") or [] if s.get("session_id") != sess_id}
            except Exception:
                taken = set()
            cand = slug
            n = 2
            while cand in taken:
                cand = f"{slug}-{n}"
                n += 1
            subprocess.run(["rex", "session", "rename", sess_id, cand], timeout=2, check=False)
PY
exit 0
