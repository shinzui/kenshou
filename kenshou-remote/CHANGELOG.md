# Changelog

## 0.1.1.0 - 2026-12-26

### New Features

- `publishPayload` publishes a payload for any cohort a project describes, not only `released` and `head`. A project that compares a library with a baseline built from another library can now measure both on a cell. The cohort's name is lower-case letters, digits and hyphens; a name that begins `perf-` or ends in `-info-table` or `-profiled` is refused, because a prepared performance input or a variant would have the same flake attribute. The schemas `kenshou.payload/v1`, `kenshou.payload-identity/v1` and `kenshou.cohort-nix-lock/v1` accept the same names.

## 0.1.0.0 - 2026-10-28

### New Features

- First public release of the leased verification cell client, payload publishing, and file and GCS object stores.
- Cells bind named resources through a `resources` block; `Kenshou.Remote.Cell.Legacy` adapts cells that still describe a broker.

### Other Changes

- Extracted from `mori://shinzui/keiro-runtime-kenshou` at commit `a1648293443ad88ff1695ed800ff44c99993574e`, with its package and module names unchanged.
