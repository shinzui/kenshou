---
type: Improvement Request
title: "Let a suite document name variants and seeds, and run its plan in parallel"
description: "Give kenshou.suite a place for the knob settings a scenario is to be run under and for more than one seed, and let execute make several runs at a time, so a release run set can be a suite document run by plan and execute."
generated:
  by: "claude-code/claude-fable-5-2"
  at: "2026-12-27T07:34:30Z"
requestId: IR-7
status: proposed
origin: mori://shinzui/rdkafka-hs-kenshou/okf/friction-log/concepts/FRIC-14
acceptanceCriteria:
  - id: AC-1
    statement: "A suite document can name, for a scenario, one or more variants, each a named set of knob values and resource settings, and a list of seeds; plan makes one entry for each scenario, variant and seed."
    verification: "A suite document with two scenarios, three variants between them and three seeds plans nine entries, each with the knobs and the seed of its line; a variant that names an unknown knob or a value the knob does not take is refused at plan time."
  - id: AC-2
    statement: "execute can make several runs of a plan at a time, with a separate limit for entries that say they need the machine to themselves."
    verification: "A plan of twelve short runs with a pool of four takes about a third of the time of the same plan run one at a time, and two entries marked exclusive never overlap."
  - id: AC-3
    statement: "The suite check fails when a registered blocking scenario is neither planned by the document nor named in it as judged elsewhere, with a reason."
    verification: "Remove one scenario from a suite document that accounted for every registered scenario; the check exits non-zero and names it."
reviews:
  - kind: model
    reviewer: claude-code
    reviewed_at: "2026-12-27T07:34:30Z"
    document_timestamp: "2026-12-27T07:34:30Z"
    scope: content-and-metadata
    outcome: commented
    provider: anthropic
    model: "claude-fable-5-2"
    effort: unspecified
    context: >-
      Author self-check against Kenshou.Plan.Suite and the plan and execute commands at commit
      16427a3, and against the release run set of the consumer that met the gap. This is not an
      independent review.
---

# Let a suite document name variants and seeds, and run its plan in parallel

## Problem

A suite document (`kenshou.suite/v1`, `Kenshou.Plan.Suite`) selects scenarios and adjusts
the plan policy: tiers, kinds, placement, the dimension and knob policies, trials and a
budget. A plan made from it has one seed. `--set` pins a knob for every selected
scenario at once, and the `declared-variants` knob policy plans a second run of a
scenario only for a variant the scenario itself declares. `execute` makes a plan's runs
one after another.

A verdict on a release needs more. `mori://shinzui/rdkafka-hs-kenshou` judges a release
by 43 scenarios in 104 variants on three seeds, 312 runs. Its variants are settings its
acceptance scripts pass with `--set`: both callback poll modes of a consumer, the commit
styles, the assignors, the fault modes and targets, the points at which a process is
killed, and for some a second broker backend. None of that fits a suite document, and
312 runs one after another take about three hours where six at a time take one.

That consumer therefore keeps a document of its own schema and a shell script that
calls `run` for each line, six at a time, with the scenarios that start a cluster one at
a time. The script has to restate what the harness already knows: which knobs a
scenario has and which values they take, which scenarios are registered, and how to
tell a run that failed for a known defect from one that failed.

## Requested outcome

A release run set can be written as a suite document and run with `plan` and
`execute`: variants and seeds are named in the document, the plan has one entry for
each, several entries can run at a time, and a check fails when a registered blocking
scenario is unaccounted for.

## Notes for the implementer

- The consumer's document is `suites/production-readiness.json` of
  `mori://shinzui/rdkafka-hs-kenshou`, with the schema `rdkafka-kenshou.release-set/v1`,
  and its runner is `scripts/release-set.sh` there; the artifact-level URIs of both
  are pending. They show the fields that were needed: a variant's name, its knob
  values, an optional broker backend, a lane for runs that must not overlap, the
  scenarios judged elsewhere and the variants left out, each with a reason.
- A variant differs from a declared variant of a scenario: it is the suite's choice of
  settings, not the scenario's. Both may be wanted.
- Each run of the consumer's set still stores its complete run specification, so
  `record` and `attest` needed no change.
- The friction entry that led here is
  `mori://shinzui/rdkafka-hs-kenshou/okf/friction-log/concepts/FRIC-14`.
