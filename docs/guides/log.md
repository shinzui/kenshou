# Bundle Update Log

## 2026-12-25

* **Update**: DOC-1 mentions the three-broker backend of the Kafka broker fixture.


* **Update**: DOC-1 describes naming native libraries on a bundle and reading the run's cohort from the context.

* **Update**: DOC-1 describes the private Kafka broker fixture shipped as kenshou-kafka-broker.

## 2026-11-20

* **Update**: Recorded the first release's Hackage index-state and linked its eight verified Nix source hashes in DOC-2.

* **Update**: Reworked DOC-2 for the consumer's installed Git pin and the remaining Cabal, Nix and verification steps for Hackage adoption.

* **Update**: Walk through a frozen verification round from capture through candidate evaluation and report.

* **Update**: Added capture and replay of fix-verification dispositions to the adoption guide (DOC-1).

## 2026-11-19
* **Update**: Added a section on reconciling known-defect scopes with owners reconcile and a package map to DOC-1.

## 2026-11-18
* **Update**: Added a section on reporting owner records with owners status, snapshots, and OwnerConfig to DOC-1.

## 2026-10-28
* **Create**: Added DOC-2, the consumer's adoption of the first release: divergence audit, deletions and relocations, bundle contributions, executable assembly, cohort pins, Nix overrides, and acceptance.
* **Create**: Added DOC-1, the adoption guide: add the packages, declare a layer bundle, assemble the executable, run a first scenario, and record evidence, with every snippet taken from kenshou-synthetic.
* **Adoption**: Adopt the `user-documentation` profile (`documentation.userDocumentation`) from https://raw.githubusercontent.com/shinzui/okf-profiles/v0.25.0/package.dhall.
