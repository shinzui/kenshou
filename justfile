set shell := ["zsh", "-cu"]

pg_host := env_var_or_default("PGHOST", "db")
pg_data := env_var_or_default("PGDATA", "db/db")
pg_log := env_var_or_default("PGLOG", "db/postgres.log")
pg_user := env_var_or_default("PGUSER", `whoami`)
pg_database := env_var_or_default("PGDATABASE", "kenshou")

[group('meta')]
default:
    just --list

[group('meta')]
verify: fmt-check haskell-build plan-check coupling-check cohort-check graph-check haskell-test schemas-check selftest synthetic adr-validate terminology-validate guides-validate improvement-requests-validate friction-log-validate docs-index-check

# Fails when Cabal's resolved plan contains a consumer layer package or a
# runtime migration library.
[group('boundary')]
plan-check:
    bash scripts/plan-check.sh

# Fails when a generic package, the synthetic suite, or a JSON schema names a
# consumer layer outside the exact lines in scripts/coupling-allowlist.txt.
[group('boundary')]
coupling-check:
    bash scripts/coupling-guard.sh

[group('verification')]
graph-check:
    cabal run -v0 kenshou -- plan --graph-check

[group('verification')]
schemas-check:
    check-jsonschema --schemafile schemas/kenshou.perf-calibration-definition.v1.schema.json kenshou-core/test/golden/perf-calibration-definition.synthetic.json
    check-jsonschema --schemafile schemas/kenshou.perf-calibration-acceptance.v1.schema.json kenshou-core/test/golden/perf-calibration-acceptance.synthetic.json
    check-jsonschema --schemafile schemas/kenshou.perf-calibration-reference.v1.schema.json kenshou-core/test/golden/perf-calibration-reference.synthetic.json
    check-jsonschema --schemafile schemas/kenshou.perf-publication.v1.schema.json kenshou-cli/test/fixtures/perf-publication.synthetic.json
    check-jsonschema --schemafile schemas/kenshou.perf-session.v1.schema.json fixtures/consumer-baseline/kenshou-remote/test/golden/perf-session.fixture.json
    check-jsonschema --schemafile schemas/kenshou.perf-result.v1.schema.json kenshou-core/test/golden/perf-result.*.fixture.json fixtures/consumer-baseline/kenshou-core/test/golden/perf-result.*.fixture.json
    check-jsonschema --schemafile schemas/kenshou.perf-prepared.v1.schema.json fixtures/consumer-baseline/kenshou-core/test/golden/perf-prepared.fixture.json
    check-jsonschema --schemafile schemas/kenshou.perf-plan.v1.schema.json fixtures/consumer-baseline/kenshou-core/test/golden/perf-plan.json
    check-jsonschema --schemafile schemas/kenshou.perf-request.v1.schema.json fixtures/consumer-baseline/kenshou-core/test/golden/perf-request.json
    for fixture in kenshou-remote/test/golden/cell/cell.*.v1.json; do schema="${fixture%.json}.schema.json"; check-jsonschema --base-uri "file://$PWD/$schema" --schemafile "$schema" "$fixture" || exit; done
    check-jsonschema --schemafile schemas/kenshou.cohort-identity.v1.schema.json kenshou-core/test/fixtures/cohort-identity.golden.json
    check-jsonschema --schemafile schemas/kenshou.payload.v1.schema.json kenshou-remote/test/golden/payload.json
    check-jsonschema --schemafile schemas/kenshou.payload-identity.v1.schema.json kenshou-remote/test/golden/payload-identity.json
    check-jsonschema --schemafile schemas/kenshou.cell-run.v1.schema.json kenshou-remote/test/golden/cell-run.json
    check-jsonschema --schemafile schemas/kenshou.cell-session.v1.schema.json kenshou-remote/test/golden/cell-session.json
    check-jsonschema --schemafile schemas/kenshou.cell-capabilities.v1.schema.json kenshou-remote/test/golden/cell-capabilities.json
    check-jsonschema --schemafile schemas/kenshou.cell-route.v1.schema.json kenshou-remote/test/golden/cell-route.json
    check-jsonschema --schemafile schemas/kenshou.parity-report.v1.schema.json kenshou-remote/test/golden/parity-report.json
    check-jsonschema --schemafile kenshou-kafka-broker/schemas/kenshou.kafka-env.v1.schema.json kenshou-kafka-broker/test/fixtures/kafka-env.*.json
    check-jsonschema --schemafile schemas/component-graph.v1.schema.json kenshou-core/data/components.json
    check-jsonschema --schemafile schemas/run-plan.v1.schema.json kenshou-core/test/golden/run-plan.minimal.json
    check-jsonschema --schemafile schemas/plan-summary.v1.schema.json kenshou-core/test/golden/plan-summary.minimal.json
    check-jsonschema --schemafile schemas/suite.v1.schema.json suites/*.json
    check-jsonschema --schemafile schemas/run-spec-v1.schema.json kenshou-core/test/golden/run-spec.minimal.json kenshou-core/test/golden/run-spec.effective.json kenshou-core/test/golden/run-spec.external.json
    check-jsonschema --schemafile schemas/run-result-v1.schema.json kenshou-core/test/golden/run-result.passed.json kenshou-core/test/golden/run-result.known-defect.json kenshou-core/test/golden/run-result.native-libraries.json
    check-jsonschema --schemafile schemas/artifact-manifest-v1.schema.json kenshou-core/test/golden/manifest.json
    check-jsonschema --schemafile schemas/comparison-policy-v1.schema.json policies/default.json policies/selftest.json
    check-jsonschema --schemafile schemas/overhead-policy-v1.schema.json policies/telemetry-overhead.json
    check-jsonschema --schemafile schemas/overhead-report-v1.schema.json kenshou-telemetry/test/golden/overhead-report.minimal.json
    check-jsonschema --schemafile schemas/health-notice-v1.schema.json kenshou-measure/test/fixtures/health-notice.json
    check-jsonschema --schemafile schemas/diagnosis.v1.schema.json kenshou-diagnose/test/golden/leak-diagnosis.json
    check-jsonschema --schemafile schemas/leak-policy.v1.schema.json policies/leak-default.json
    check-jsonschema --schemafile schemas/scenario-list-v1.schema.json kenshou-core/test/golden/scenario-list.json
    check-jsonschema --schemafile schemas/kenshou.owner-findings.v1.schema.json kenshou-evidence/test/fixtures/owners/findings.json
    check-jsonschema --schemafile schemas/kenshou.owner-status.v1.schema.json kenshou-evidence/test/fixtures/owners/status.golden.json
    check-jsonschema --schemafile schemas/kenshou.owner-snapshot.v1.schema.json kenshou-evidence/test/fixtures/owners/snapshot.golden.json
    check-jsonschema --schemafile schemas/kenshou.owner-package-map.v1.schema.json kenshou-evidence/test/fixtures/reconcile/package-map.json
    check-jsonschema --schemafile schemas/scenario-list-v1.schema.json kenshou-evidence/test/fixtures/reconcile/catalog.json
    check-jsonschema --base-uri "file://$PWD/schemas/kenshou.disposition-input.v1.schema.json" --schemafile schemas/kenshou.disposition-input.v1.schema.json kenshou-evidence/test/fixtures/dispositions/input.json
    check-jsonschema --base-uri "file://$PWD/schemas/kenshou.dispositions.v1.schema.json" --schemafile schemas/kenshou.dispositions.v1.schema.json kenshou-evidence/test/fixtures/dispositions/report.golden.json
    tmpdir=$(mktemp -d); trap 'rm -rf -- "$tmpdir"' EXIT; K=$(cabal list-bin kenshou); F=kenshou-evidence/test/fixtures/dispositions; "$K" owners dispositions --input "$F/input.json" --json | jq -S . > "$tmpdir/dispositions.json"; diff -u "$F/report.golden.json" "$tmpdir/dispositions.json"
    check-jsonschema --base-uri "file://$PWD/schemas/kenshou.round.v1.schema.json" --schemafile schemas/kenshou.round.v1.schema.json kenshou-evidence/test/fixtures/round/r1/round.json
    check-jsonschema --base-uri "file://$PWD/schemas/kenshou.round-coverage.v1.schema.json" --schemafile schemas/kenshou.round-coverage.v1.schema.json kenshou-evidence/test/fixtures/round/coverage.json
    check-jsonschema --base-uri "file://$PWD/schemas/kenshou.round-scope-overrides.v1.schema.json" --schemafile schemas/kenshou.round-scope-overrides.v1.schema.json kenshou-evidence/test/fixtures/round/r1/inputs/scope-overrides.json
    tmpdir=$(mktemp -d); trap 'rm -rf -- "$tmpdir"' EXIT; K=$(cabal list-bin kenshou); F=kenshou-evidence/test/fixtures/round; set +e; "$K" round report --round "$F/r1" --evaluation e1 --json > "$tmpdir/round-report.json"; code=$?; set -e; test "$code" = 1; check-jsonschema --base-uri "file://$PWD/schemas/kenshou.round-report.v1.schema.json" --schemafile schemas/kenshou.round-report.v1.schema.json "$tmpdir/round-report.json"
    check-jsonschema --schemafile schemas/kenshou.owner-snapshot.v1.schema.json kenshou-evidence/test/fixtures/reconcile/snapshot/snapshot.json
    check-jsonschema --base-uri "file://$PWD/schemas/kenshou.scope-reconciliation.v1.schema.json" --schemafile schemas/kenshou.scope-reconciliation.v1.schema.json kenshou-evidence/test/fixtures/reconcile/report.golden.json
    tmpdir=$(mktemp -d); trap 'rm -rf -- "$tmpdir"' EXIT; K=$(cabal list-bin kenshou); F=kenshou-evidence/test/fixtures/reconcile; set +e; "$K" owners reconcile --snapshot "$F/snapshot" --catalog "$F/catalog.json" --package-map "$F/package-map.json" --json > "$tmpdir/reconciliation.json" 2>/dev/null; code=$?; set -e; test "$code" = 1; check-jsonschema --base-uri "file://$PWD/schemas/kenshou.scope-reconciliation.v1.schema.json" --schemafile schemas/kenshou.scope-reconciliation.v1.schema.json "$tmpdir/reconciliation.json"
    tmpdir=$(mktemp -d); trap 'rm -rf -- "$tmpdir"' EXIT; K=$(cabal list-bin kenshou); F=kenshou-evidence/test/fixtures/owners; "$K" owners snapshot --out "$tmpdir/snapshot" --findings "$F/findings.json" --map mori://fixture/owner-a/okf/bug-reports="$F/owner-a/bug-reports" --map mori://fixture/owner-b/okf/bug-reports="$F/owner-b/bug-reports" > /dev/null 2>&1; "$K" owners status --snapshot "$tmpdir/snapshot" --json > "$tmpdir/owner-status.json" 2>/dev/null; check-jsonschema --schemafile schemas/kenshou.owner-status.v1.schema.json "$tmpdir/owner-status.json"; check-jsonschema --schemafile schemas/kenshou.owner-snapshot.v1.schema.json "$tmpdir/snapshot/snapshot.json"
    tmpdir=$(mktemp -d); trap 'rm -rf -- "$tmpdir"' EXIT; K=$(cabal list-bin kenshou); mkdir "$tmpdir/bundle"; KENSHOU_EVIDENCE_BUNDLE="$tmpdir/bundle" "$K" evidence check --json > "$tmpdir/evidence-check.json"; check-jsonschema --schemafile schemas/evidence-check-v1.schema.json "$tmpdir/evidence-check.json"
    tmpdir=$(mktemp -d); trap 'rm -rf -- "$tmpdir"' EXIT; K=$(cabal list-bin kenshou); mkdir "$tmpdir/bundle"; KENSHOU_EVIDENCE_BUNDLE="$tmpdir/bundle" KENSHOU_EVIDENCE_BUNDLE_URI=mori://shinzui/kenshou/okf/verification "$K" history --scenario selftest/kernel/correctness/always-pass --json > "$tmpdir/evidence-history.json"; check-jsonschema --schemafile schemas/evidence-history-v1.schema.json "$tmpdir/evidence-history.json"
    tmpdir=$(mktemp -d); trap 'rm -rf -- "$tmpdir"' EXIT; K=$(cabal list-bin kenshou); "$K" attest invalid --project fixture --json > "$tmpdir/attest-result.json" || test "$?" = 2; check-jsonschema --schemafile schemas/attest-result-v1.schema.json "$tmpdir/attest-result.json"
    jq -c . kenshou-core/test/golden/worker-messages.jsonl | while IFS= read -r line; do printf '%s\n' "$line" | check-jsonschema --schemafile schemas/worker-message-v1.schema.json -; done
    tmpdir=$(mktemp -d); trap 'rm -rf -- "$tmpdir"' EXIT; K=$(cabal list-bin kenshou); "$K" list --json > "$tmpdir/scenario-list.json"; "$K" run selftest/kernel/correctness/always-pass --out "$tmpdir/runs" >/dev/null; rundir=$(find "$tmpdir/runs" -mindepth 1 -maxdepth 1 -type d | head -1); check-jsonschema --schemafile schemas/scenario-list-v1.schema.json "$tmpdir/scenario-list.json"; check-jsonschema --schemafile schemas/run-spec-v1.schema.json "$rundir/run-spec.json"; check-jsonschema --schemafile schemas/run-result-v1.schema.json "$rundir/run-result.json"; check-jsonschema --schemafile schemas/artifact-manifest-v1.schema.json "$rundir/manifest.json"
    tmpdir=$(mktemp -d); trap 'rm -rf -- "$tmpdir"' EXIT; K=$(cabal list-bin kenshou); "$K" run selftest/check/correctness/ledger-detects-loss-dup-reorder --set ledger.facts=1000 --out "$tmpdir" >/dev/null; rundir=$(find "$tmpdir" -mindepth 1 -maxdepth 1 -type d | head -1); check-jsonschema --schemafile schemas/kenshou.verdict.v1.schema.json "$rundir"/verdicts/*.json; jq '{"$schema": .["$schema"], "type": "array", "items": .}' schemas/kenshou.ledger-fact.v1.schema.json > "$tmpdir/ledger-array.schema.json"; jq -s 'map(select(.schema == "kenshou.ledger-fact/v1"))' "$rundir"/verdicts/ledger/*.jsonl > "$tmpdir/ledger-facts.json"; check-jsonschema --schemafile "$tmpdir/ledger-array.schema.json" "$tmpdir/ledger-facts.json"

[group('verification')]
selftest:
    tmpdir=$(mktemp -d); trap 'rm -rf -- "$tmpdir"' EXIT; K=$(cabal list-bin kenshou); "$K" run selftest/kernel/correctness/always-pass --out "$tmpdir"; "$K" run selftest/kernel/correctness/outcome --out "$tmpdir"; "$K" run selftest/kernel/correctness/known-defect --out "$tmpdir"; "$K" run selftest/kernel/correctness/postgres-roundtrip --dim pg.durability=fsync-off --out "$tmpdir"; "$K" run selftest/kernel/correctness/postgres-roundtrip --dim pg.durability=durable --out "$tmpdir"; "$K" run selftest/kernel/concurrency/worker-echo --out "$tmpdir"; set +e; "$K" run selftest/kernel/correctness/always-fail --out "$tmpdir"; fail=$?; "$K" run selftest/kernel/correctness/errors --out "$tmpdir"; errored=$?; set -e; test "$fail" = 1; test "$errored" = 4
    tmpdir=$(mktemp -d); trap 'rm -rf -- "$tmpdir"' EXIT; K=$(cabal list-bin kenshou); "$K" run selftest/check/correctness/ledger-detects-loss-dup-reorder --set ledger.facts=1000 --out "$tmpdir"; "$K" run selftest/check/concurrency/kill-and-restart-worker --set kill.count=2 --out "$tmpdir"; "$K" run selftest/check/concurrency/postgres-backend-kill --dim pg.durability=fsync-off --out "$tmpdir"; "$K" run selftest/check/concurrency/postgres-backend-kill --dim pg.durability=durable --out "$tmpdir"; "$K" run selftest/check/concurrency/proxy-partition --out "$tmpdir"; "$K" run selftest/check/correctness/model-replays-counterexample --set model.tests=20 --out "$tmpdir"

# Runs the synthetic reference suite's quick scenarios: the boundary proof that a
# suite built only on the generic packages registers and runs.
[group('boundary')]
synthetic:
    tmpdir=$(mktemp -d); trap 'rm -rf -- "$tmpdir"' EXIT; K=$(cabal list-bin kenshou); "$K" run synthetic/table/correctness/append-survives-kill-restart --out "$tmpdir"; "$K" run synthetic/table/concurrency/competing-writers-hold-disjoint-leases --out "$tmpdir"; "$K" run synthetic/echo/correctness/resource-roundtrip --out "$tmpdir"

[group('haskell')]
haskell-build:
    cabal build all

[group('haskell')]
haskell-test:
    cabal test kenshou-core:tests
    cabal test kenshou-check:test:kenshou-check-test
    cabal test kenshou-kafka-broker:test:kenshou-kafka-broker-test
    cabal test kenshou-measure:test:kenshou-measure-test
    cabal test kenshou-diagnose:test:kenshou-diagnose-test
    cabal test kenshou-telemetry:test:kenshou-telemetry-test
    cabal test kenshou-evidence:test:kenshou-evidence-test
    cabal test kenshou-remote:test:kenshou-remote-test
    cabal test kenshou-cli:test:kenshou-cli-test

[group('format')]
fmt:
    nix fmt

[group('format')]
fmt-check:
    nix fmt -- --fail-on-change

[group('cohort')]
cohort-show:
    cabal run -v0 kenshou -- cohort show

[group('cohort')]
cohort-check:
    check-jsonschema --schemafile schemas/kenshou.cohort.v1.schema.json cohort/*.json
    cabal run -v0 kenshou -- cohort check

[group('database')]
postgres-init:
    mkdir -p "{{pg_host}}" .dev
    if [ ! -d "{{pg_data}}" ]; then PGDATA="{{pg_data}}" initdb --auth=trust --no-locale --encoding=UTF8; fi

[group('database')]
postgres-start: postgres-init
    pg_ctl status -D "{{pg_data}}" >/dev/null || pg_ctl start -w -D "{{pg_data}}" -l "{{pg_log}}" -o "--unix_socket_directories='{{pg_host}}'" -o "-c listen_addresses=''"

[group('database')]
postgres-stop:
    pg_ctl stop -D "{{pg_data}}"

[group('database')]
create-database db=pg_database:
    PGHOST="{{pg_host}}" createdb "{{db}}" 2>/dev/null || PGHOST="{{pg_host}}" psql -d "{{db}}" -Atqc 'SELECT 1' >/dev/null

[group('docs')]
adr-validate:
    okf validate docs/adr --strict --profile docs/adr/profile.dhall --profile-enforce --log-enforce

[group('docs')]
terminology-validate:
    okf validate docs/terminology --strict --profile docs/terminology/profile.dhall --profile-enforce --log-enforce

[group('docs')]
guides-validate:
    okf validate docs/guides --strict --profile docs/guides/profile.dhall --profile-enforce --log-enforce

[group('docs')]
improvement-requests-validate:
    okf validate docs/improvement-requests --strict --profile docs/improvement-requests/profile.dhall --profile-enforce --log-enforce

[group('docs')]
friction-log-validate:
    okf validate docs/friction-log --strict --profile docs/friction-log/profile.dhall --profile-enforce --log-enforce

# Regenerates every bundle index and fails when one changed, so a concept added
# without its index entry is caught whether or not the work is committed.
[group('docs')]
docs-index-check:
    #!/usr/bin/env bash
    set -euo pipefail
    stale=0
    for bundle in adr terminology guides improvement-requests friction-log; do
      before=$(cat "docs/$bundle/index.md")
      okf index "docs/$bundle" --write >/dev/null
      if [ "$before" != "$(cat "docs/$bundle/index.md")" ]; then
        echo "docs-index-check: docs/$bundle/index.md was stale and has been regenerated" >&2
        stale=1
      fi
    done
    exit "$stale"

# The released packages, in the order Hackage must receive them: each one's
# kenshou dependencies come before it.
release_packages := "kenshou-core kenshou-measure kenshou-check kenshou-kafka-broker kenshou-diagnose kenshou-telemetry kenshou-remote kenshou-evidence kenshou-cli kenshou-synthetic"

# Writes one source tarball per package under dist-newstyle/sdist/.
[group('release')]
sdist:
    cabal sdist all

# Fails when Hackage would warn about or reject any package.
[group('release')]
sdist-check:
    for p in {{release_packages}}; do (cd "$p" && cabal check) || exit 1; done

# A release uploads exactly these, in this order.
# Prints "package version" for each released package whose cabal version Hackage does not have yet.
[group('release')]
release-pending:
    #!/usr/bin/env bash
    set -euo pipefail
    for p in {{release_packages}}; do
      v=$(awk '$1 == "version:" { print $2; exit }' "$p/$p.cabal")
      code=$(curl -s -o /dev/null -w '%{http_code}' "https://hackage.haskell.org/package/$p-$v")
      case $code in
        200) ;;
        404) echo "$p $v" ;;
        *) echo "release-pending: Hackage answered $code for $p-$v" >&2; exit 1 ;;
      esac
    done

# Uploads every pending package as a Hackage candidate; candidates can be replaced.
[group('release')]
upload-candidate: sdist-check sdist
    #!/usr/bin/env bash
    set -euo pipefail
    pending=$(just release-pending)
    while read -r p v <&3; do if [ -n "$p" ]; then cabal upload "dist-newstyle/sdist/$p-$v.tar.gz"; fi; done 3<<< "$pending"

# Stops at the first failure and never uploads a package after one that failed.
# Publishes every pending package and its documentation to Hackage, in publish order. Permanent.
[group('release')]
publish: sdist-check sdist
    #!/usr/bin/env bash
    set -euo pipefail
    pending=$(just release-pending)
    if [ -z "$pending" ]; then echo "publish: every released package is already on Hackage"; exit 0; fi
    printf 'Will permanently publish to Hackage:\n%s\n' "$pending"
    # An agent that has the operator's confirmation sets KENSHOU_PUBLISH_CONFIRMED=yes, having no terminal to answer.
    if [ "${KENSHOU_PUBLISH_CONFIRMED:-}" != yes ]; then echo "Press Enter to continue or Ctrl+C to cancel."; read -r _ </dev/tty; fi
    while read -r p v <&3; do
      cabal upload --publish "dist-newstyle/sdist/$p-$v.tar.gz"
      just publish-docs "$p"
      echo "Published https://hackage.haskell.org/package/$p-$v"
    done 3<<< "$pending"
    echo "Once the release tag is pushed, publish its notes, then record it in Mori:"
    echo "  gh release create vX.Y.Z.W --verify-tag --title 'Kenshou X.Y.Z.W' --notes-file docs/releases/vX.Y.Z.W.md"
    echo "  just record-release vX.Y.Z.W"

# Safe to repeat, for instance after a documentation upload failed.
# Builds and publishes one package's Hackage documentation at its cabal version.
[group('release')]
publish-docs package:
    #!/usr/bin/env bash
    set -euo pipefail
    p={{package}}
    v=$(awk '$1 == "version:" { print $2; exit }' "$p/$p.cabal")
    cabal haddock "$p" --haddock-for-hackage --haddock-hyperlink-source --haddock-quickjump
    docs="dist-newstyle/$p-$v-docs.tar.gz"
    test -f "$docs" || { echo "publish-docs: $docs was not built" >&2; exit 1; }
    cabal upload --publish --documentation "$docs"

# The release is already out if this fails; fix the cause and run it again,
# which is safe. Mori keeps recorded notes permanently, so they must hold no
# secret. See scripts/record-release.sh --plan and --show TAG.
# Last step of a release: records the pushed tag, its GitHub notes and commit in Mori.
[group('release')]
record-release tag:
    ./scripts/record-release.sh {{tag}}
