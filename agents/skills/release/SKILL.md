---
name: release
description: Release the kenshou packages to Hackage following PVP, tag the umbrella release, publish its GitHub release and record it in Mori
argument-hint: "[major|minor|patch]"
disable-model-invocation: true
allowed-tools: Read, Bash, Edit, Glob, Grep, Write, AskUserQuestion
---

# Kenshou Release Skill

Release the kenshou packages to Hackage. Each package keeps its own version. One
annotated repository tag, `vA.B.C.D`, marks the release of the whole set and is the
release Mori records.

Run every command from the repository root inside the dev shell (`nix develop`, or
the direnv shell). Outside it, Cabal fails with "Cannot find the program 'ghc'
… 'ghc-9.12.4'".

## Versioning Strategy

All versions follow the Haskell PVP `A.B.C.D`:

- `A.B` is the **major** version. Bump it for breaking API changes: removed or renamed
  exports, changed types, new fields or constructors that break positional construction
  or exhaustive matches, or changed semantics.
- `C` is the **minor** version. Bump it for backwards-compatible additions: new exports,
  modules or instances.
- `D` is the **patch** version. Bump it for bug fixes, documentation, internal changes
  and performance work.

There are two kinds of version:

- **Package versions are independent.** Development bumps a package's cabal version and
  adds a dated section to its `CHANGELOG.md` with the change itself, so several versions
  can accumulate between Hackage releases (for example `kenshou-cli` went 0.1.4.0 →
  0.2.0.0 → 0.2.0.1 while Hackage still had 0.1.0.0). A release publishes each package's
  **current** cabal version. Intermediate versions are never uploaded, and their
  changelog sections stay as they are.
- **The umbrella version** is the version in the repository tag `vA.B.C.D`, the GitHub
  release "Kenshou A.B.C.D", and the Mori release. It starts from the previous tag. It
  takes the largest change of any package released this time: major if any released
  package's major version moved since its previous Hackage version, otherwise minor if
  any minor moved, otherwise patch.

`kenshou-core`'s `suiteVersion` (`Kenshou.Core.Version`) comes from its cabal version
through `Paths_`. It is part of comparison and series keys, so a new `kenshou-core`
version must say so in its changelog, as earlier sections do.

## Packages (in dependency order)

All ten packages are released. Publish them in this order, which is the
`release_packages` list in the `justfile`. Each package's kenshou dependencies come
before it:

1. **kenshou-core** (`kenshou-core/`): scenario kernel, no internal deps
2. **kenshou-measure** (`kenshou-measure/`): depends on core
3. **kenshou-check** (`kenshou-check/`): depends on core
4. **kenshou-kafka-broker** (`kenshou-kafka-broker/`): depends on core, check. Its first
   Hackage release is still pending.
5. **kenshou-diagnose** (`kenshou-diagnose/`): depends on core, measure
6. **kenshou-telemetry** (`kenshou-telemetry/`): depends on core, measure
7. **kenshou-remote** (`kenshou-remote/`): depends on core, measure
8. **kenshou-evidence** (`kenshou-evidence/`): depends on core, remote
9. **kenshou-cli** (`kenshou-cli/`): depends on core, check, measure, diagnose,
   telemetry, remote, evidence
10. **kenshou-synthetic** (`kenshou-synthetic/`): reference suite and the standalone
    `kenshou` executable. Depends on core, check, measure, diagnose, cli.

**Not released separately:** nothing is excluded. The `kenshou-check-fixture-worker`
executable and the test suites ship inside their packages' tarballs and are not
separate artifacts. If a new `kenshou-<name>/` package appears, add it to
`release_packages` in its dependency position before releasing, and to `mori.dhall`.

A release uploads only the packages whose current version Hackage does not have yet.
`just release-pending` lists them in publish order.

## Arguments

`$ARGUMENTS` is optional:

- `major`, `minor`, or `patch` sets the **umbrella** bump level. If it is lower than the
  level the released packages require (step 2), say so and ask before continuing.
- If omitted, derive the level from the packages (step 2).

## Steps

### 1. Determine what changed since the last release

- Find the last release tag: `git describe --tags --abbrev=0 --match 'v*'`.
- List the commits since it: `git log --oneline <last-tag>..HEAD`. If there are none,
  say there is nothing to release and stop.
- For every package, collect:
  - its current cabal version: `awk '$1 == "version:" { print $2; exit }' <pkg>/<pkg>.cabal`
  - its latest Hackage version:
    `curl -s -H 'Accept: application/json' https://hackage.haskell.org/package/<pkg>/preferred`
    ("Package not found" means it was never published)
  - whether its directory changed since the last tag: `git diff --stat <last-tag> -- <pkg>/`
- Run `just release-pending` for the packages whose current version is new to Hackage.

Present a table: package, Hackage version, current version, changed since tag (yes/no),
pending (yes/no).

**Changed but not pending is an error to fix.** If a package's sources or cabal file
changed since the tag but its cabal version equals its Hackage version, Hackage will
not take the new contents under that version. Typical cases are a dependency bound
raised to follow a new major of `kenshou-core` or `kenshou-cli`, or a source change
committed without a version bump. Such a package needs a bump in step 2.

### 2. Determine the versions using PVP

**Packages that need a bump** (changed but not pending):

- Read `git diff <last-tag> -- <pkg>/` and pick the level by the PVP rules above.
- When the only change is a raised bound on an internal dependency's new **major**
  version, look at whether that dependency's types appear in this package's exported API.
  They usually do, since every package builds on `kenshou-core` types. If they do, the
  change can break users, so bump major. If they don't, bump minor.
- Increment: **major** increments `B` and resets `C`, `D` (`0.1.0.0` → `0.2.0.0`);
  **minor** increments `C` and resets `D`; **patch** increments `D`.

**Pending packages** already carry their version. Check it against their changelog
sections since their previous Hackage version: any `### Breaking Changes` there means
`A.B` must have moved. Flag a mismatch rather than silently fixing it.

**Umbrella version**: take the previous tag's version and bump it by the largest level
among all released packages. Compare each package's new version with its previous
Hackage version. A never-published package counts as minor. Honor `$ARGUMENTS` as
described above.

Present the proposed package versions and the umbrella version, with the reason for
each, and **ask the user to confirm** before editing anything.

### 3. Update versions, bounds, changelogs and release notes

#### Versions
- Edit `version:` in each `<pkg>/<pkg>.cabal` that needs a bump.

#### Internal dependency bounds
- Find every bound on a package whose version changed:
  `grep -n 'kenshou-<pkg> *\^>=' kenshou-*/*.cabal`. Check the library, test-suite and
  executable stanzas.
- After a **major** bump, every dependent's bound must become `^>=A.B.C.D` at the new
  version. After a minor or patch bump, keep `^>=` on the same major. Raise the lower
  bound only where the dependent needs the new API.
- A dependent whose bound changed has itself changed. Go back to step 2 for it if it is
  not already pending. This cascades down the dependency order.

#### Package changelogs
- Each package has its own `<pkg>/CHANGELOG.md` with sections
  `## A.B.C.D - YYYY-MM-DD` and subsections, in this order and only when they have
  entries: `### Breaking Changes`, `### New Features`, `### Bug Fixes`,
  `### Other Changes`. There is no "Unreleased" section.
- Pending packages already have their sections. Don't merge or rename them.
- Each package bumped in step 2 gets a new section above the previous one, dated today.
  A bound-only bump goes under `### Other Changes`, for example "Builds against
  `kenshou-core` 0.3."
  Use `### Breaking Changes` only for a breaking change. Keep one section per version.

#### Release notes: `docs/releases/v<umbrella>.md`
This file is the GitHub release body, and `scripts/record-release.sh` reads that body
as the release's **permanent notes in Mori**. It must be final and committed before
the tag. It must hold no secret, private address or customer detail.

Model it on `docs/releases/v0.1.0.0.md`:
- An opening paragraph saying what this release is.
- `## Packages`, then one `### [<pkg> <version>](https://hackage.haskell.org/package/<pkg>-<version>)`
  per released package, in dependency order. Under each, bullets that summarize every
  changelog section since the package's previous Hackage version.
- When a package has breaking changes, put them under a `#### Breaking Changes` heading
  in that package's section. That heading marks the whole release as breaking in Mori,
  so use it, or any "breaking" label, only when there really are breaking changes.
- A closing line naming the packages that are unchanged and stay at their current Hackage
  versions.

Show the user ALL changes (versions, bounds, changelog sections, release notes) and get
approval before going on.

### 4. Run the check gates

All of these must pass before the commit and tag. Pushing the tag is where the
release becomes public.

1. `git add` any new files first. Nix evaluates the git tree and does not see untracked files.
2. `just fmt`, then review what it changed.
3. `just verify`. It runs the format check, `cabal build all`, plan, coupling, cohort and
   graph checks, every package's tests, schema checks, the self-test and synthetic
   scenarios, and the OKF docs validation and index checks. The PostgreSQL scenarios
   need the database. Start it with `just postgres-start` (and `just create-database`)
   if they cannot connect.
4. `just sdist-check`: `cabal check` for every package. Hackage rejects what it rejects.
5. `just upload-candidate`. It builds the sdists and uploads each pending package as a
   Hackage candidate, which can be replaced. Open
   `https://hackage.haskell.org/package/<pkg>-<version>/candidate` for each one and make
   sure it looks right.

If any gate fails, stop and report it. Fix the cause, then re-run the gates from the start.

### 5. Commit, tag, and push

- Stage the edited `.cabal` and `CHANGELOG.md` files, `docs/releases/v<umbrella>.md`
  and anything `just fmt` changed.
- Commit with a Conventional Commits message: `chore(release): kenshou <umbrella>`.
  The body lists each released package and version, plus the reason for the umbrella
  bump.
- Make an annotated tag in the existing format:
  `git tag -a v<umbrella> -m "kenshou <umbrella>"`
- Push the commit and only that tag: `git push origin master && git push origin v<umbrella>`.

### 6. Publish to Hackage (in dependency order)

Publishing is permanent. First confirm with the user, through `AskUserQuestion`, the
exact list `just release-pending` prints. Then run:

```bash
KENSHOU_PUBLISH_CONFIRMED=yes just publish
```

`just publish` re-runs `cabal check`, builds the sdists, and then, for each pending
package in dependency order, runs `cabal upload --publish` on its tarball and
`just publish-docs <pkg>` (Hackage haddocks with hyperlinked source and quickjump). It
stops at the first failure. `KENSHOU_PUBLISH_CONFIRMED=yes` replaces its
press-Enter prompt, which an agent cannot answer. Set it only after the user confirms.

If it stops:
- **Source upload failed:** don't upload anything after it. Report the error. After the
  cause is fixed, `just publish` continues with what is still pending.
- **Only the docs upload failed:** the package is already published, so it is no longer
  pending. Re-run `just publish-docs <pkg>`, then `just publish` for the rest.

Then present the summary:

| Package | Version | Hackage URL |
|---------|---------|-------------|
| kenshou-… | A.B.C.D | https://hackage.haskell.org/package/kenshou-…-A.B.C.D |

The signed Hackage index can lag the package pages by minutes (FRIC-6). Before
pinning an `index-state` or telling consumers to upgrade, run `cabal update` until
`cabal info <pkg>-<version>` finds every released version. That lag doesn't mean the
release failed.

### 7. Create the GitHub release

After every upload succeeds:

```bash
gh release create v<umbrella> --verify-tag --title "Kenshou <umbrella>" --notes-file docs/releases/v<umbrella>.md
```

Report the release URL.

### 8. Record the release in Mori

Nothing records tags automatically, so do this by hand as the last step, once the tag
is pushed, every Hackage upload has succeeded and the GitHub release exists:

1. `./scripts/record-release.sh --show v<umbrella>`. It writes nothing. Check the notes
   (the GitHub release body), the breaking claim, the commit and the comparison link.
2. `just record-release v<umbrella>` (this runs `./scripts/record-release.sh v<umbrella>`).
3. Confirm with `mori registry release show shinzui/kenshou <umbrella>`.

If this step fails, the release is already out. Fix the cause and run the same command
again; repeating it is safe. Never re-tag or re-upload because of it.

## Important

- Always confirm the package versions, umbrella version, changelogs and release notes
  with the user before committing.
- Always publish in dependency order: core → measure → check → kafka-broker → diagnose
  → telemetry → remote → evidence → cli → synthetic.
- Never skip `just verify`, `just sdist-check` or the candidate upload. They all run
  before the tag.
- If any step fails, stop and report the error rather than continuing.
- If a Hackage upload fails for a package, do NOT upload any package after it.
- A package that changed since its last Hackage version must get a new version. Hackage
  never accepts the same version twice.
- Never set `KENSHOU_PUBLISH_CONFIRMED=yes` without the user's explicit confirmation of
  the pending list.
- Create the commit and tag only AFTER user approval of all changes. Push only the release tag.
- Record the release in Mori last. Mori keeps recorded releases and notes permanently.
