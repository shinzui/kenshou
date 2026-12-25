---
type: Architecture Decision Record
title: A run names the native libraries its layer loads
description: A layer bundle reports the versions of the native libraries its code loads, and the kernel records them in the run's fingerprint and compatibility inputs, so runs that loaded different versions do not compare.
timestamp: 2026-12-25T21:21:25Z
generated:
  by: process:claude-code
  at: "2026-12-25T21:21:25Z"
docId: ADR-26
status: Accepted
date: 2026-12-25
originatingPlan: mori://shinzui/rdkafka-hs-kenshou/plans/2-promote-the-private-kafka-broker-fixture-into-kenshou-and-record-native-library-identity
---

# A run names the native libraries its layer loads

## Context

[ADR-2](0002-every-result-carries-a-resolved-cohort-identity.md) puts the
resolved cohort in every run result, and the comparison and series keys are
computed from the run's inputs and that cohort's plan hash. A cohort is resolved
from a Cabal plan, so it names Haskell packages only.

Some layers load a native library at run time that no Cabal plan names. The
first case is `mori://shinzui/rdkafka-hs-kenshou`, which verifies a binding to a
C library. The Haskell package and its version stay the same while the library
underneath changes with the build environment. Two runs of the same cohort can
then measure different code, and nothing in their results says so. A comparison
between them would be accepted, and a difference would be blamed on the wrong
thing.

The version a library reports for itself at run time is the only reliable
source. A version read from the build environment says what was meant to be
linked, not what was loaded.

## Decision

A layer bundle may name the native libraries its code loads.
`LayerBundle.nativeLibraries` is an action that returns each library's name and
the version the library reports for itself.

- The kernel runs the action of the bundle that owns the run's scenario, once
  per run, after the scenario has run. Another layer's libraries are not part of
  the run.
- What it returns is recorded twice in `run-result.json`: under
  `fingerprint.nativeLibraries`, as a fact about the environment, and under
  `compatibility.inputs.nativeLibraries`, where it enters both keys. Runs that
  loaded different versions, or of which only one names a library, therefore
  have different comparison keys, and `compare` refuses the pair.
- A layer that names none renders the inputs it always did. The member is absent
  rather than empty, so adding this capability changed no existing key. A golden
  written before the change checks that byte for byte.
- If the action throws, the run keeps its outcome, records an `error`
  observation that says why, and names no library. Its keys then differ from
  those of a run that names one, so it cannot stand in for one.
- The kernel treats names and versions as opaque text. It knows no particular
  library, and no generic package may name one.

There is no varying axis for a native library. A comparison across two versions
of one is a comparison of two environments, which
[ADR-5](0005-comparison-verdicts-require-controlled-benchmark-evidence.md)
does not accept as controlled evidence.

## Consequences

- A suite over a native binding gets comparisons that are refused when the
  library underneath differs, without a rule of its own.
- Upgrading a native library starts a new series for the layers that name it,
  as upgrading a Haskell dependency already does through the plan hash.
- The action runs in the coordinating process. A layer whose worker roles load a
  different library than the coordinator must report that itself.
- Layers that name no library are unaffected, apart from the kernel version in
  their keys.
