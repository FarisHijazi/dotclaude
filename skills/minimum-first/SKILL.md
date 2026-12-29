---
name: minimum-first
description: Use when a request asks for exhaustive or comprehensive research, a spec, a deep dive, or a fan-out of agents/workflows, or mentions a stakeholder, a sync, a meeting or a deadline. Invoke before launching any agent, workflow or research, and again before reporting research results.
---

# Minimum first

A tiny amount of certain, sendable information beats a comprehensive answer that is incomplete or
unconfirmed. Research is allowed; its **output** is a short answer to every item on the stakeholder's
list, in their order.

## The contract (do these in order)

1. **Write the stakeholder's list** verbatim (what they expect back, per item). If it is not in the
   request, ask one question: "what are the outputs you expect, as a list?" Save it as
   `<workdir>/minimum.md` with one `##` heading per item, in their order.
2. **Mark open-ended items** ("everything that could go wrong", a full catalogue, buy-vs-build) as
   `(appendix)` in that file. They are never answered inside the minimum; they get their own section
   after it.
3. **Answer every non-appendix item now**, from what is already known: the whole minimum fits on ONE page (a short
   paragraph per item; per-item detail pages may sit behind it), every claim
   labelled MEASURED / DOC / ASSUMED, and "unknown, needs X" is a valid answer. Hand it over
   (artifact or file path + URL) **before** any fan-out. With a deadline, this hand-over happens at
   deadline − 2 h at the latest.
4. **Only then expand**: agents, workflows, catalogues. Each research round ends by **rewriting
   `minimum.md`**, item by item, with what the research changed, and re-handing it over. Appendices
   grow underneath; the minimum stays on top and stays short.

## Done means

The stakeholder can read `minimum.md` in 5 minutes and find each item of their list answered or
explicitly marked unknown. Nothing in it says "pending", "the skeptics are still running" or
"see the 9,000-line spec".

## Red flags: stop and do step 1

- "Let's make it exhaustive / comprehensive first"
- "I'll summarise once the workflow finishes"
- A sync or deadline is today and no file answers the list item by item
- The only deliverable is an artifact with 10+ tabs

## Why this exists

A full day of multi-agent research once produced a 9,000-line spec and a failed sync: the stakeholder wanted four
things per service (job, definition of healthy, signals, questions). In a before/after test of the same request, with
this skill the first action was writing `minimum.md` and the fan-out came fifth; without it the agent planned a fan-out
before writing anything handable. A "minimum" is **one page for all items**, not one long page per item; the detailed
pages sit behind it.
