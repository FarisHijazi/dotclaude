---
name: evidence
description: Explain a finding, investigation, review or plan to the user in full referenced detail, where every claim links to its exact source (a code permalink pinned to a commit and line range, the exact log event, alarm, CloudTrail event, dashboard or PR) and each item states CURRENT vs CHANGE/PROPOSED and MEASURED vs INFERRED. Use when the user asks for "exact URLs", "link everything", "with references/evidence", "show me where", or wants to understand and verify something deeply. NOT for texting other people; messages to humans stay short and human.
---

# evidence: explain with a link behind every claim

This is for explaining things to the user so they can understand and verify them: every sentence
can be clicked through to the exact line, log event or config that proves it. Nothing says "see the
code" or "in the logs".

**Not for texting people.** A message another human will read (Basecamp, Slack, email, a PR comment
to a colleague) stays short and human: a few lines, the 1-2 links that matter, no CURRENT/CHANGE
scaffolding. Use this skill to work out and show the user the full picture, then write the human
message separately and much shorter.

## The shape of one item

```md
1. 🔴 **<short title: what is wrong>**: <path>#L<a>-L<b> ([link](<permalink>))
   - CURRENT: `<the literal line or value>`; <one line on what that does>
   - CHANGE: <what the fix does>   (or PROPOSED: … when nothing is implemented yet)
   - Evidence: [<what it proves>](<url>), [<what it proves>](<url>)   MEASURED | INFERRED
```

Rules:

- **Quote the real thing.** CURRENT shows the literal code line, log line, config value or metric
  reading, not a paraphrase. Real captured output for before/after.
- **Link text says what it proves**, never just a filename.
- **CURRENT and CHANGE/PROPOSED are never mixed** in one sentence. Mark facts MEASURED (you read it)
  or INFERRED (your reasoning).
- **Group by repo or system**, ordered by severity, numbered so the user can refer to "3".
- **End with what is unverified**: anything taken from docs rather than run, and anything you could
  not reach.
- Every URL is one you opened, or built from IDs you read in this session. Never guess a line
  number or an event ID.

## Getting exact URLs

### Code: a permalink pinned to a commit

Branch links rot when lines move, so always pin to a SHA:

```bash
git fetch -q origin && SHA=$(git rev-parse origin/main)
git grep -n "<symbol>" origin/main -- <path>          # line numbers on that SHA
# https://github.com/<org>/<repo>/blob/$SHA/<path>#L<a>-L<b>
```

Link a commit as `https://github.com/<org>/<repo>/commit/<full sha>`, and a PR or run by its full URL.

### AWS console deep links

`scripts/console_url.py` (stdlib only) prints the URL. It handles CloudWatch Logs' `$25`
double-encoding:

```bash
S=~/.claude/skills/evidence/scripts/console_url.py
python3 $S log-event  --region <r> --group /aws/lambda/<fn> --stream '<yyyy/mm/dd/[$LATEST]id>' --ts <epoch ms>
python3 $S alarm      --region <r> --name '<prefix>/<ch>/<check>'
python3 $S alarms     --region <r> --search '<prefix>/'
python3 $S cloudtrail --region <r> --event-id <eventID>
python3 $S ddb-table  --region <r> --table <Table>
```

Get the IDs with read-only calls:

- **Log event:** `aws logs filter-log-events --filter-pattern '"text"'` returns `logStreamName` and `timestamp`.
- **CloudTrail:** `aws cloudtrail lookup-events` returns `eventID` inside `CloudTrailEvent`.
- **Alarms:** `aws cloudwatch describe-alarms --alarm-name-prefix …`.

### Other sources

- **Basecamp comment:** `<message url>#__recording_<comment id>`.
- **Dashboards (Grafana, Datadog, Conviva):** a URL with the time range in it, never a bare dashboard link.

## Before sending

- [ ] Every claim has a link, or is marked INFERRED.
- [ ] Code links are SHA permalinks whose `#L` lines you checked show the claim.
- [ ] CURRENT quotes are literal.
- [ ] Unverified items are listed at the end.
- [ ] If any of this goes to another human, write that message separately: short, a few links.
