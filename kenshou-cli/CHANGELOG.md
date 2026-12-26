# Changelog

## 0.2.0.1 - 2026-12-26

### Other Changes

- `kenshou cell payload publish --cohort` documents that it takes the name of any cohort the project describes; `kenshou help cells` says which names are refused. The behavior is in `kenshou-remote` 0.1.1.0.

## 0.2.0.0 - 2026-12-25

### Breaking Changes

- `Kenshou.Cli.Options.CohortShow` gains a fourth field, the descriptor path, before the identity path. Code that builds or matches the constructor must supply it.

### New Features

- `kenshou cohort show --descriptor FILE` resolves the identity of the cohort the descriptor names, from the plan given by `--plan-json` or the default plan. A project can build several cohorts into separate build directories and capture each one's identity without changing `cohort/active.project`. The option takes precedence over `KENSHOU_COHORT_IDENTITY` and cannot be combined with `--identity`.

### Bug Fixes

- `kenshou cohort check --descriptor FILE` no longer fails with "active cohort name does not match descriptor name" when the descriptor names a cohort other than the active one. It checks the plan against the descriptor it was given.

## 0.1.4.0 - 2026-11-19

### New Features

- `standardCommands` includes `round` with `open`, `plan`, `evaluate`, and `report`. Consumer programs can replace it with `roundCommandWith` to configure evidence sources and dated report paths.
- `round plan` uses the same selectors and policy options as `plan`. Use `kenshou help rounds` for a walkthrough.

## 0.1.3.0 - 2026-11-19

- Add the `owners dispositions` subcommand and help for live capture and
  deterministic replay. Use `kenshou-evidence` 0.2.

## 0.1.2.0 - 2026-11-19

### New Features

- `kenshou owners reconcile` compares known-defect scopes with a snapshot's owner version claims and prints reviewable proposals, as text or `kenshou.scope-reconciliation/v1` JSON. `kenshou help owners` describes it.
- `kenshou list --json` includes each scenario's complete `knownDefectDeclaration`.

### Other Changes

- Requires `kenshou-core` 0.1.1.0 and `kenshou-evidence` 0.1.2.0.

## 0.1.1.0 - 2026-11-18

### New Features

- `standardCommands` now includes `owners`, which reports what owners claim about the records that known defects and findings cite, live or from a snapshot. `kenshou help owners` describes it.
- `withCommand` replaces the command of the same name in a command list, or appends the command when none has that name. It is re-exported from `Kenshou.Cli`.

### Other Changes

- A program that already contributes its own command named `owners` now has two commands with that name. Replace the standard one with `withCommand` instead of appending yours.

## 0.1.0.0 - 2026-10-28

### New Features

- First public release of the operator command library: `list`, `plan`, `run`, `execute`, `summarize`, `compare`, `diagnose`, `overhead`, `cell`, `record`, `attest`, `evidence`, `history`, `cohort`, and `perf`.
- The library takes its assembly from the executable: `mainWith`, `runWithArgsWith`, `standardCommands`, `standardTopics`, and `selfTestAssembly`.

### Other Changes

- Extracted from `mori://shinzui/keiro-runtime-kenshou` at commit `a1648293443ad88ff1695ed800ff44c99993574e`, with its package and module names unchanged.
