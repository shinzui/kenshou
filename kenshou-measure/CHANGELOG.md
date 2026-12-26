# Changelog

## 0.1.1.0 - 2026-12-26

### New Features

- A measurement summary reports `proc.cpu-ns-per-op`, the processor time the scenario's process used in the steady window divided by the operations completed in it. Allocation per operation was already there; a comparison can now gate both costs of an operation, where utilisation alone moves with the offered rate.
- It also reports `proc.cpu-ns-per-unit` and `rts.alloc-bytes-per-unit` for a run whose operations report units of work. A scenario that records one operation for a batch of records, to keep the recorder out of the cost it measures, can so be gated on the cost of a record.

### Bug Fixes

- A counter's growth over the steady window is read up to the sample that closes the window. The samplers name the sample taken at a phase boundary after the phase that begins, so the closing sample was left out and the growth stopped at the last periodic sample: allocation, processor time, write-ahead log bytes and checkpoints were understated by up to one sampling interval, by a different amount in every run. Allocation per operation and processor utilisation of a short window are larger than before by that share.

## 0.1.0.0 - 2026-10-28

### New Features

- First public release of the measurement toolkit: load models, latency recording, samplers, statistics, health gates, and paired comparison.
- `poolMethodologyFor` reads a layer's recommended pool size from its bundle instead of a built-in constant.

### Other Changes

- Extracted from `mori://shinzui/keiro-runtime-kenshou` at commit `a1648293443ad88ff1695ed800ff44c99993574e`, with its package and module names unchanged.
