#!/usr/bin/env bash
# Fail when the resolved Cabal plan contains a consumer layer package or a runtime
# migration library, or when a harness package depends on a service fixture
# package. A service fixture starts one external service for suites that ask for
# it, so the generic packages and the synthetic suite must build without it.
set -euo pipefail
cd "$(dirname "$0")/.."
cabal build all --dry-run >/dev/null
forbidden='^(kenshou-(pgmq|kiroku|shibuya|kafka|keiro|runtime)|keiro-migrations|kiroku-store-migrations|pgmq-migration)$'
found=$(jq -r '."install-plan"[] | ."pkg-name"' dist-newstyle/cache/plan.json | sort -u | grep -E "$forbidden" || true)
if [ -n "$found" ]; then
  echo "plan-check: forbidden packages in build plan:" >&2
  printf '%s\n' "$found" >&2
  exit 1
fi
fixtures='^kenshou-kafka-broker$'
dependents=$(jq -r --arg fixtures "$fixtures" '
  ."install-plan" as $plan
  | ($plan | map(select(."pkg-name" | test($fixtures)) | .id)) as $fixtureUnits
  | $plan[]
  | select(.style == "local")
  | select(."pkg-name" | test($fixtures) | not)
  | select(((.depends // []) + [(.components // {})[] | (.depends // [])[]]) | any(. as $unit | $fixtureUnits | index($unit)))
  | ."pkg-name"' dist-newstyle/cache/plan.json | sort -u)
if [ -n "$dependents" ]; then
  echo "plan-check: harness packages depend on a service fixture package:" >&2
  printf '%s\n' "$dependents" >&2
  exit 1
fi
if ! jq -e --arg fixtures "$fixtures" '[."install-plan"[] | select(."pkg-name" | test($fixtures))] | length > 0' dist-newstyle/cache/plan.json >/dev/null; then
  echo "plan-check: no service fixture package in the plan; the dependency check would be vacuous" >&2
  exit 1
fi
echo "plan-check: clean"
