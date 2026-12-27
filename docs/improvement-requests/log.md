# Bundle Update Log

## 2026-12-27
* **Create**: Filed IR-7, variants, seeds and parallel runs for a suite document, and IR-8, recording and attesting many runs in one call, originating from mori://shinzui/rdkafka-hs-kenshou.

## 2026-12-25

* **Update**: IR-6 is completed: kenshou-core 0.3.0.0 gives a scenario the cohort identity of its run as context.cohort.

* **Create**: Filed IR-6: give a scenario the cohort identity of its run, originating from mori://shinzui/rdkafka-hs-kenshou/okf/friction-log/concepts/FRIC-3.

## 2026-11-20

* **Update**: Implement the generic frozen verification round protocol for IR-5 under ExecPlan 11.

* **Update**: Implemented the observation loader, disposition derivation, and owners dispositions under docs/plans/10-derive-fix-verification-dispositions-from-immutable-evidence.md (IR-4).

## 2026-11-19
* **Update**: IR-3 is in progress under docs/plans/9-reconcile-known-defect-scopes-with-owner-version-claims.md; complete declarations in the catalog, the single scope evaluator, and owners reconcile are implemented.

## 2026-11-18
* **Update**: IR-2 is in progress under docs/plans/8-resolve-owner-records-through-consumer-supplied-sources.md; the owners command and its library are implemented.

## 2026-11-17
* **Create**: Filed IR-2 through IR-5 for generic owner-record lookup, defect-scope reconciliation, evidence-based fix dispositions, and frozen verification rounds, originating from mori://shinzui/keiro-runtime-kenshou/masterplans/2-close-the-verification-and-repair-loop-for-the-keiro-runtime-in-rounds.

## 2026-10-28
* **Create**: Filed IR-1: run every package test suite from its source distribution.
* **Adoption**: Adopt the `cross-repository-improvement-requests` profile (`coordination.improvementRequests`) from https://raw.githubusercontent.com/shinzui/okf-profiles/v0.25.0/package.dhall.
