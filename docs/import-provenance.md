# Import provenance

The packages `kenshou-core`, `kenshou-check`, `kenshou-measure`, `kenshou-diagnose`,
`kenshou-telemetry`, `kenshou-evidence`, and `kenshou-remote`, the generic modules of
`kenshou-cli`, the generic JSON schemas under `schemas/`, the suites under `suites/`, and
four generic policies under `policies/` were copied from
`mori://shinzui/keiro-runtime-kenshou` at commit
`a1648293443ad88ff1695ed800ff44c99993574e` (2026-10-12) by
`docs/plans/1-import-the-harness-packages-from-keiro-runtime-kenshou-and-build-them-standalone.md`.
Compare against that commit, not against the consumer's head, when auditing divergence.

## Imported paths

```text
kenshou-core/
kenshou-check/
kenshou-measure/
kenshou-diagnose/
kenshou-telemetry/
kenshou-evidence/
kenshou-remote/
kenshou-cli/                     (generic modules only; see below)
schemas/                         (layer-specific schemas removed; see below)
suites/
policies/default.json
policies/selftest.json
policies/leak-default.json
policies/telemetry-overhead.json
```

## Removed after extraction

```text
schemas/kenshou.inbox-*.json
schemas/kenshou.outbox-*.json
schemas/kenshou.queue-*.json
schemas/kenshou.kafka-env.v1.json
kenshou-cli/linkproof/
kenshou-cli/app/
kenshou-cli/src/Kenshou/Cli/Attest/Keiro*.hs
kenshou-cli/test/fixtures/{inbox,outbox,queue,producer-identity}-*.json
```

The seven packages are committed verbatim in the import commit. The `kenshou-cli` sources
were extracted and reshaped in one commit (the generic-CLI-library commit that follows
it); the edits are described in the plan named above. `cohort/` is not imported: this
repository has its own `harness` cohort.

## Later promotions

`kenshou-kafka-broker/` was copied from the `kenshou-kafka` package of
`mori://shinzui/keiro-runtime-kenshou` at commit
`62a56483ad594edb2a653f55d393a1cfcd26d0b6` (2026-11-17) by
`mori://shinzui/rdkafka-hs-kenshou/plans/2-promote-the-private-kafka-broker-fixture-into-kenshou-and-record-native-library-identity`.
Only the fixture modules under `src/Kenshou/Env/` and the pure tests of the
specification and of environment access were taken; the consumer's scenarios,
roles and models stayed there. The four identifier types the fixture imported
from a Kafka client were replaced with the package's own
(`Kenshou.Env.Kafka.Identifiers`), and `schemas/kenshou.kafka-env.v1.json` was
carried along as `kenshou-kafka-broker/schemas/kenshou.kafka-env.v1.schema.json`.
