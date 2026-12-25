---
type: Architecture Decision Record
title: Ship service fixtures as packages outside the generic set
description: A fixture that starts one external service is its own package in this repository, depends on no client of that service, and is depended on by no generic harness package.
timestamp: 2026-12-25T20:45:38Z
generated:
  by: process:claude-code
  at: "2026-12-25T20:45:38Z"
docId: ADR-25
status: Accepted
date: 2026-12-25
originatingPlan: mori://shinzui/rdkafka-hs-kenshou/plans/2-promote-the-private-kafka-broker-fixture-into-kenshou-and-record-native-library-identity
---

# Ship service fixtures as packages outside the generic set

## Context

A second suite, `mori://shinzui/rdkafka-hs-kenshou`, needed the private Kafka
broker that `mori://shinzui/keiro-runtime-kenshou` had built for itself: a broker
owned by one run, with fault-injection lanes and an unproxied control listener.
[ADR-1](0001-toolkit-packages-never-depend-on-a-layer-bundle.md) says what layers
share belongs in the harness, so the fixture moves here.

Two properties of the fixture do not fit the generic packages:

- It names an external service. The coupling guard rejects the name of any
  consumer layer in the generic packages, so that no generic package grows
  knowledge of a particular system under test. A broker fixture is all about one
  service.
- It is useless, and costly, to suites that never touch that service. A suite
  that verifies only PostgreSQL code should not build or audit broker code.

The fixture also imported four types from one Kafka client library. The second
suite verifies a different client that exports the same module names, and the two
cannot be linked into one executable.

## Decision

A fixture that starts one external service is a *service fixture package*: its
own package in this repository, named for the service (`kenshou-kafka-broker`).

- A service fixture depends on the kernel and the toolkits. No generic package
  (`kenshou-core`, the toolkits, `kenshou-cli`) and not the synthetic suite
  depends on a service fixture. `scripts/plan-check.sh` enforces this from the
  resolved Cabal plan and fails if the check would be vacuous.
- A service fixture depends on no client library of its service. It defines the
  identifiers it hands out itself, with the representation the clients use, so a
  suite converts with `coerce`. The package's test suite fails if a client
  appears in its declared dependencies or its resolved closure.
- A service fixture is outside the coupling guard's package list, because naming
  its service is its purpose. The guard continues to cover every generic package.
  A service fixture still never names a consumer layer or a system under test.
- Module names, resource names and document spellings are kept when a fixture is
  promoted, as [ADR-18](0018-keep-the-package-and-module-names-of-the-extracted-harness.md)
  and [ADR-19](0019-provision-named-resources-and-keep-legacy-documents-readable.md)
  require. The Kafka fixture keeps `Kenshou.Env.Kafka.*` and the resource name
  `kafka`.

PostgreSQL provisioning stays in the kernel. Migration sets and the fingerprint
depend on it, so it is part of what every run is, not a service some suites ask
for.

## Consequences

- A suite adopts the broker fixture by adding one package to its cohort and
  registering `kafkaProvider` on a bundle. The original consumer can replace its
  private copy with a dependency.
- A suite that uses no broker builds none of the fixture.
- The fixture can serve suites that verify different Kafka clients, including two
  builds of one suite that link different clients.
- Each further service needs its own package and its own line in the plan check.
- Suites must convert identifiers at the boundary between fixture and client.
