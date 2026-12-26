# Changelog

## 0.3.0.1 - 2026-12-26

### Bug Fixes

- A worker's `send` writes each message as one whole line, and threads of one worker may call it at the same time. Before, a message was written in pieces without a lock, so a role that sent from a callback thread beside its own loop could put one message inside another, and the supervisor then read neither as a message. `Kenshou.Core.Role.Dispatch.workerSender` is the function behind `RoleContext.send`.

### Other Changes

- `suiteVersion` is now `0.3.0.1`. It is part of comparison and series keys, so runs made with this version do not compare with runs made with 0.3.0.0.

## 0.3.0.0 - 2026-12-25

### Breaking Changes

- `Kenshou.Core.Context.RunContext` adds the field `cohort`, the resolved cohort identity the run's result records. Code that builds a `RunContext` positionally must supply it.
- `Kenshou.Core.Bundle.LayerBundle` adds the field `nativeLibraries`. Bundles built with `mkBundle` are unaffected; code that builds a `LayerBundle` with the constructor must supply it.
- `Kenshou.Core.Compat.CompatInputs` adds the field `nativeLibraries`, and `CompatField` adds the constructor `CfNativeLibrary`. Exhaustive matches must handle it.
- `suiteVersion` is now `0.3.0.0`. It is part of comparison and series keys, so runs made with this version do not compare with runs made with 0.2.0.0.

### New Features

- A layer bundle can name the native libraries its code loads: `nativeLibraries` is an action returning each library's name and the version it reports for itself. The kernel runs it once per run of the layer's scenarios, after the scenario, and records the result under `fingerprint.nativeLibraries` and `compatibility.inputs.nativeLibraries` of the run result. Two runs that loaded different versions therefore have different keys, and `compare` refuses the pair.
- A layer that names no native library renders the compatibility inputs it always did. The golden `test/golden/compat-inputs.json`, written by 0.2.0.0, checks that byte for byte.
- If the action throws, the run keeps its outcome, records an `error` observation that says why, and names no native library.
- A scenario reads the cohort its result will record from `context.cohort`, whether the runner got the identity from the project, from `KENSHOU_COHORT_IDENTITY` or from `--cohort-identity`.
- `withNativeLibraries` sets the libraries on compatibility inputs built by `compatInputs`.

### Other Changes

- The run-result schema describes the two new members. Both are optional, and the schema identifier stays `v1`.
- Every harness package that depends on the kernel now requires `kenshou-core ^>=0.3.0.0`.

## 0.2.0.0 - 2026-11-19

### Breaking Changes

- `Kenshou.Plan.Change.ChangeSource` adds `OwnerReproduction`. Exhaustive matches must handle the new constructor. The run-plan codec uses `owner-reproduction` and records the canonical owner reference in the reason.
- The cohort identity compatibility key now uses the new kernel suite version.

### New Features

- The planner can compare the package versions and sources resolved in two cohort identities.

## 0.1.1.0 - 2026-11-19

### New Features

- `kenshou.scenario-list/v1` documents, from `scenarioListDocumentFor` and the planning catalog's `ToJSON ScenarioInfo`, carry each scenario's complete known-defect declaration under the new optional field `knownDefectDeclaration`: every reference, summary, excused failure label, group (nested groups preserved), and cohort condition. The `knownDefect` reference field is unchanged, and the schema identifier stays `v1`.
- `Kenshou.Plan.Catalog.decodeCatalog` reads `knownDefectDeclaration` back, so a catalog written to a file keeps its declarations. Documents without the field still decode, with no declaration.
- `Kenshou.Core.Defect` provides the hand-written declaration codec (`defectValue`, `parseDefect`, and the scope and condition codecs).
- `Kenshou.Core.Scenario.evaluateScope` explains whether a scope applies to a list of `ScopePackage` values, condition by condition (`ConditionHolds`, `ConditionFails`, `ConditionPackageMissing`, `ConditionMalformed`). `scopeApplies` reduces the explanation to a Boolean, `cohortScopePackages` converts a resolved cohort, and `parseScopeVersion` is the version parser for bounds. All are re-exported from `Kenshou.Core.Defect`.

### Other Changes

- `cohortScopeApplies` keeps its type and meaning and is now defined through `evaluateScope`; a test compares it with a frozen copy of the previous definition.
- `suiteVersion` is now `0.1.1.0`. It is part of comparison and series keys, so runs made with this version do not compare with runs made with 0.1.0.0.

## 0.1.0.0 - 2026-10-28

### New Features

- First public release of the scenario kernel: run specifications, results, worker roles, knobs, dimensions, phases, cohort identity, change-aware planning, and the performance session protocol.
- Open layer identifiers (`LayerId`, `mkLayerId`) replace the closed `Layer` type, and a suite registers its layers as `LayerBundle` values built with `mkBundle`.
- Suite-supplied migration sets (`MigrationSet`) compose into one pg-migrate ledger per run database.
- Named resources (`ResourceProvider`, `requiresResource`) replace the broker-shaped environment fields; documents written in the legacy shape remain readable.
- Bundles contribute oracles, advisory-lock labels, pool methodology, routing rules, and their evidence subject.
- `Program`, `defaultProgram`, and `runCli` let an executable supply its bundles, commands, component graph, and performance contracts.

### Other Changes

- Extracted from `mori://shinzui/keiro-runtime-kenshou` at commit `a1648293443ad88ff1695ed800ff44c99993574e`, with its package and module names unchanged.
- The kernel no longer depends on any runtime migration library; its own self-test schema is the `kenshou-selftest` migration set.
