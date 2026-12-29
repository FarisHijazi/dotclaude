#!/usr/bin/env python3
"""Build AWS console deep links for evidence-backed messages. Stdlib only; prints one URL.

CloudWatch Logs' console encodes each path segment with encodeURIComponent and then replaces '%'
with '$25', and the query string ('?', '=', '&') becomes $3F, $3D, $26. Easy to get wrong by hand.
"""
import argparse
from urllib.parse import quote


def cw(s):
    return quote(s, safe="").replace("%", "$25")


def console(region):
    return f"https://{region}.console.aws.amazon.com"


def build(o):
    c, r = console(o.region), o.region
    if o.kind == "log-event":
        pad = o.pad_ms
        return (f"{c}/cloudwatch/home?region={r}#logsV2:log-groups/log-group/{cw(o.group)}"
                f"/log-events/{cw(o.stream)}$3Fstart$3D{o.ts - pad}$26end$3D{o.ts + pad}")
    if o.kind == "alarm":
        return f"{c}/cloudwatch/home?region={r}#alarmsV2:alarm/{quote(o.name, safe='')}"
    if o.kind == "alarms":
        return f"{c}/cloudwatch/home?region={r}#alarmsV2:?search={quote(o.search, safe='')}"
    if o.kind == "cloudtrail":
        return f"{c}/cloudtrailv2/home?region={r}#/events/{o.event_id}"
    if o.kind == "ddb-table":
        return f"{c}/dynamodbv2/home?region={r}#item-explorer?table={quote(o.table, safe='')}"
    raise SystemExit(f"unknown kind {o.kind}")


def main(argv=None):
    p = argparse.ArgumentParser()
    p.add_argument("kind", choices=["log-event", "alarm", "alarms", "cloudtrail", "ddb-table"])
    p.add_argument("--region", required=True)
    p.add_argument("--group")
    p.add_argument("--stream")
    p.add_argument("--ts", type=int, help="event timestamp, epoch ms")
    p.add_argument("--pad-ms", type=int, default=1000, help="window either side of --ts")
    p.add_argument("--name")
    p.add_argument("--search")
    p.add_argument("--event-id")
    p.add_argument("--table")
    print(build(p.parse_args(argv)))


if __name__ == "__main__":
    main()
