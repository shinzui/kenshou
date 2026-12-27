---
type: Improvement Request
title: "Record and attest many runs in one call"
description: "Let record and attest take a list of runs, publish and fetch their files with few calls to the object store, and write the bundle once, so the evidence of a release of a few hundred runs is recorded in minutes and not hours."
generated:
  by: "claude-code/claude-fable-5-2"
  at: "2026-12-27T07:34:30Z"
requestId: IR-8
status: proposed
origin: mori://shinzui/rdkafka-hs-kenshou/okf/friction-log/concepts/FRIC-15
acceptanceCriteria:
  - id: AC-1
    statement: "record and attest accept a list of runs and treat each as a single call does: the same records, the same log entries, the same checks."
    verification: "Record and attest ten runs from a list and, in a second bundle, the same ten one a call; the two bundles hold the same records and attestations apart from their times."
  - id: AC-2
    statement: "The number of object-store processes started does not grow with the number of files: the project is checked once a call, and files are published and fetched in batches."
    verification: "Recording 300 runs of 16 files each against a store that counts its calls starts the store's tool a number of times that is independent of the number of files, and takes minutes on a workstation."
  - id: AC-3
    statement: "Two calls on one bundle at the same time do not lose each other's records or log entries, or the second is refused while the first holds the bundle."
    verification: "Start two record calls on one bundle together; afterwards the bundle validates and holds both records and both log entries, or one call exited with a message that names the lock."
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
      Author self-check against Kenshou.Evidence.Store, Kenshou.Evidence.Bundle and the record
      and attest commands at commit 16427a3, and against the batch script of the consumer that
      met the gap. This is not an independent review.
---

# Record and attest many runs in one call

## Problem

`record` publishes one run and `attest` checks one record. For each file that `record`
publishes, `Kenshou.Evidence.Store` starts `gcloud` at least four times: the check of
the active project twice, a description of the object before the copy and one after.
`attest` starts it twice for each file it fetches. Starting `gcloud` alone takes 0.58
seconds on the consumer's workstation, so before any network time a run of 16 files
takes 37 seconds to record and 19 to attest.

`mori://shinzui/rdkafka-hs-kenshou` judges a release by 312 runs, three soaks and 140
benchmark trials. One run a call, that is over three hours to record and over an hour
and a half to attest.

The calls cannot simply be made in parallel. `Kenshou.Evidence.Bundle.write` reads the
bundle's log, links the record in, rewrites the log and the indexes, validates, and
removes its record again when validation fails. It takes no lock, so two calls on one
bundle lose each other's entries.

That consumer works around both with a script that gives each of twelve workers a copy
of the bundle, lets each record or attest its share, and merges the copies: each file
from the copy that changed it, the log entries gathered under their dates, the indexes
generated again. The first version of that merge undid one worker's change with
another's unchanged copy, which shows that this is not a thing each consumer should
write for itself.

## Requested outcome

The evidence of a release is recorded and attested by one call each, in minutes, and
the bundle is whole afterwards.

## Notes for the implementer

- The consumer's script is `scripts/evidence-batch.sh` of
  `mori://shinzui/rdkafka-hs-kenshou`; its artifact-level URI is pending. Its list
  format shows what a call needs for each run: the run directory, the data location,
  and whether the files are already there and only to be verified.
- The precondition that an object is not replaced, and the digest kept as object
  metadata, must hold for a batch as they do for one file.
- A cell trial is recorded with `--verify-only` and its own data location, the one in
  its `cell-run.json`, so one list holds runs with different locations.
- The friction entry that led here is
  `mori://shinzui/rdkafka-hs-kenshou/okf/friction-log/concepts/FRIC-15`.
