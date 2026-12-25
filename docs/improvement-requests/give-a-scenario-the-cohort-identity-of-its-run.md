---
type: Improvement Request
title: "Give a scenario the cohort identity of its run"
description: "Make the cohort identity that run resolves and records available to the scenario it runs, so a scenario can judge something against it without resolving the cohort a second time."
generated:
  by: "claude-code/claude-fable-5-2"
  at: "2026-12-25T20:24:33Z"
requestId: IR-6
status: completed
completedAt: "2026-12-25T21:21:45Z"
resolution: >-
  kenshou-core 0.3.0.0 adds the field cohort to Kenshou.Core.Context.RunContext, set from the
  identity the runner was given, which is also the one it writes into the run result. AC-1:
  the kernel test "gives a scenario the cohort identity its result records" compares the
  identity a scenario reads with the cohort in the same run-result.json. AC-2: the CLI tests
  under "the identity a scenario reads" run a probe scenario by each route (the active
  project, KENSHOU_COHORT_IDENTITY, and --cohort-identity FILE) with three different
  identities and compare each summary with its run result. AC-3: the probe layer and the
  kernel test scenario import kenshou-core alone, and the coupling and plan checks pass.
origin: mori://shinzui/rdkafka-hs-kenshou/okf/friction-log/concepts/FRIC-3
acceptanceCriteria:
  - id: AC-1
    statement: "Code in Scenario.run can read the resolved cohort identity of its run from what the harness passes it."
    verification: "A synthetic scenario writes the cohort name and plan hash it reads into a summary; the test compares them with the cohort recorded in the same run-result.json."
  - id: AC-2
    statement: "The identity a scenario reads is the one the run records, whichever way run resolved it: from the active project, from KENSHOU_COHORT_IDENTITY, or from --cohort-identity FILE."
    verification: "Run the synthetic scenario once per resolution route with three different identities and compare each summary with its run result."
  - id: AC-3
    statement: "A layer bundle needs only kenshou-core to read the identity."
    verification: "The synthetic layer that reads it has no kenshou-cli dependency, and the coupling and plan checks pass."
reviews:
  - kind: model
    reviewer: claude-code
    reviewed_at: "2026-12-25T20:24:33Z"
    document_timestamp: "2026-12-25T20:24:33Z"
    scope: content-and-metadata
    outcome: commented
    provider: anthropic
    model: "claude-fable-5-2"
    effort: unspecified
    context: >-
      Author self-check against Kenshou.Core.Context.RunContext, Kenshou.Cli.Cohort and
      Kenshou.Cli.Command.Run at commit 28c9d1d, and against the consumer scenario that
      met the gap. This is not an independent review.
---

# Give a scenario the cohort identity of its run

## Problem

`run` resolves a cohort identity before it starts a scenario, refuses to start without
one, and writes it into `run-result.json`
([ADR-2](../adr/0002-every-result-carries-a-resolved-cohort-identity.md)). The scenario
itself never sees it. `Kenshou.Core.Context.RunContext` carries the run identifier,
knobs, dimensions, seed, phases, environment, output directory, logger and state, and
no cohort.

A scenario sometimes has to judge something against the cohort. The first case is in
`mori://shinzui/rdkafka-hs-kenshou`: one source tree builds against either of two
Kafka clients, and the scenario `rdkafka/client/correctness/identity` must fail when
the client the executable links is not the one the run's cohort resolved. Other uses are
likely: a scenario that asserts a contract only from a given package version, or one
that records which of two sources a dependency came from.

Today such a scenario resolves the cohort again with
`Kenshou.Cli.Cohort.resolveDefaultCohortIdentity`. That has three costs:

- The layer bundle depends on `kenshou-cli` to read one value.
- The scenario and `run` resolve separately. They agree only because they call the
  same function with the same environment.
- A file passed as `run --cohort-identity FILE` is invisible to the scenario. The
  consumer's scenario returns an inconclusive outcome when it finds that option on the
  command line, because it cannot give a verdict about an identity it cannot read.

## Requested outcome

The identity that `run` resolved is available to `Scenario.run`, and it is the same
value the run result records. The shape is the harness's choice: a field on
`RunContext`, an accessor over the run state, or another route.

## Notes for the implementer

- Adding a field to `RunContext` breaks code that builds the record, so it needs a
  major version of `kenshou-core`.
- Worker roles run in other processes. Whether they also need the identity is not
  part of this request; the consumer's scenario reads it in the coordinating process.
- The friction entry that led here is
  `mori://shinzui/rdkafka-hs-kenshou/okf/friction-log/concepts/FRIC-3`.

## Resolution

`kenshou-core` 0.3.0.0 adds `cohort :: CohortIdentity` to `RunContext`. The runner
sets it from the one identity it holds, and writes the same value into
`run-result.json`, so the two cannot differ. A scenario reads `context.cohort`.

Worker roles still do not receive the identity. A role that needs it must be sent
it by the coordinating process.
