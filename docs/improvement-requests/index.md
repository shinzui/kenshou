---
okf_version: "0.2"
---

# Files

- [profile.dhall](profile.dhall)

# Improvement Request

- [Derive fix-verification dispositions from immutable evidence](derive-fix-verification-dispositions-from-immutable-evidence.md) - Join canonical owner snapshots, scenario declarations, resolved cohorts, and immutable run evidence to derive traceable fix-verification dispositions with separate evidence trust.
- [Give a scenario the cohort identity of its run](give-a-scenario-the-cohort-identity-of-its-run.md) - Make the cohort identity that run resolves and records available to the scenario it runs, so a scenario can judge something against it without resolving the cohort a second time.
- [Let a suite document name variants and seeds, and run its plan in parallel](let-a-suite-document-name-variants-and-seeds-and-run-its-plan-in-parallel.md) - Give kenshou.suite a place for the knob settings a scenario is to be run under and for more than one seed, and let execute make several runs at a time, so a release run set can be a suite document run by plan and execute.
- [Reconcile known-defect scopes with owner version claims](reconcile-known-defect-scopes-with-owner-version-claims.md) - Expose complete defect scope data and reusable reconciliation against owner version claims, with explicit consumer package mappings and reviewable corrections rather than automatic source edits.
- [Record and attest many runs in one call](record-and-attest-many-runs-in-one-call.md) - Let record and attest take a list of runs, publish and fetch their files with few calls to the object store, and write the bundle once, so the evidence of a release of a few hundred runs is recorded in minutes and not hours.
- [Resolve owner records through consumer-supplied sources](resolve-owner-records-through-consumer-supplied-sources.md) - Provide reusable owner-record discovery, resolution, duplicate handling, and status reporting from consumer-supplied findings and scenario references, without embedding a particular runtime or tracker.
- [Run every package test suite from its source distribution](run-every-package-test-suite-from-its-source-distribution.md) - About eighty test cases read fixtures outside their own package (the consumer baseline, the repository's policies and suites, and sibling packages' goldens), so the suites pass only in the repository checkout. Make each suite pass, or skip those cases explicitly, when built from its Hackage tarball, so builders that run tests by default can consume the release.
- [Run verification rounds against frozen baseline evidence](run-verification-rounds-against-frozen-baseline-evidence.md) - Provide generic round snapshots, conservative rerun planning, and replayable reports that compare exact baseline and candidate evidence without imposing consumer-specific tracking or repair policy.
