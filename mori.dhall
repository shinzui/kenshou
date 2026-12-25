let Schema =
      https://raw.githubusercontent.com/shinzui/mori-schema/3522f4a51181d73c9c90fc27a7c0838bd29ae95f/package.dhall
        sha256:dcb19e2312e790bad14e622cc98a1281cd2298c5b564a2f0d0534d3c718d8803

in  Schema.Project::{
    , project = Schema.ProjectIdentity::{
      , name = "kenshou"
      , namespace = "shinzui"
      , stableId = Some "project_01m615zvfqe8esvekhvzth4ynr"
      , type = Schema.PackageType.Library
      , language = Schema.Language.Haskell
      , lifecycle = Schema.Lifecycle.Experimental
      , description = Some
          "Package-agnostic verification harness for Haskell systems: the scenario kernel plus the correctness, measurement, diagnostics, telemetry, evidence, and remote-cell toolkits, extracted from mori://shinzui/keiro-runtime-kenshou so any project can register its own layer suites. First release: v0.1.0.0."
      , domains = [ "Testing", "Benchmarking", "Verification" ]
      , owners = [ "shinzui" ]
      }
    , repos =
      [ Schema.Repo::{ name = "kenshou", github = Some "shinzui/kenshou" } ]
    , packages =
      [ Schema.Package::{
        , name = "kenshou-core"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , path = Some "./kenshou-core"
        , description = Some
            "Scenario kernel: run specs, results, roles, knobs, dimensions, cohort identity, and change-aware planning"
        }
      , Schema.Package::{
        , name = "kenshou-check"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , path = Some "./kenshou-check"
        , description = Some
            "Correctness toolkit: fact ledgers, invariants, fault injection, process control, and linearizability checking"
        }
      , Schema.Package::{
        , name = "kenshou-kafka-broker"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , path = Some "./kenshou-kafka-broker"
        , description = Some
            "Service fixture: a private Kafka-compatible broker per run, with fault lanes, a control listener, and topic and group administration; depends on no Kafka client"
        }
      , Schema.Package::{
        , name = "kenshou-measure"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , path = Some "./kenshou-measure"
        , description = Some
            "Measurement toolkit: load generation, latency recording, samplers, statistics, and paired comparison"
        }
      , Schema.Package::{
        , name = "kenshou-diagnose"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , path = Some "./kenshou-diagnose"
        , description = Some
            "Diagnostics toolkit: heap-leak verdicts, stall capture, lock graphs, and profiling guards"
        }
      , Schema.Package::{
        , name = "kenshou-telemetry"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , path = Some "./kenshou-telemetry"
        , description = Some
            "Telemetry arms, endpoint scraping, and observability-overhead reports"
        }
      , Schema.Package::{
        , name = "kenshou-evidence"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , path = Some "./kenshou-evidence"
        , description = Some
            "Immutable run records, evidence bundles, attestation, and history"
        }
      , Schema.Package::{
        , name = "kenshou-remote"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , path = Some "./kenshou-remote"
        , description = Some
            "Leased verification cells, payload publishing, and object stores"
        }
      , Schema.Package::{
        , name = "kenshou-cli"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , path = Some "./kenshou-cli"
        , description = Some
            "Operator command set that a consuming project assembles into its own verification executable"
        }
      , Schema.Package::{
        , name = "kenshou-synthetic"
        , type = Schema.PackageType.Application
        , language = Schema.Language.Haskell
        , path = Some "./kenshou-synthetic"
        , description = Some
            "Synthetic reference layer and standalone executable that prove the harness boundary and show consumers how to register a suite"
        }
      ]
    , dependencies =
      [ "shinzui/pg-migrate"
      , "shinzui/ephemeral-pg"
      , "shinzui/settei"
      , "iand675/hs-opentelemetry"
      , "shinzui/okf"
      ]
    , dependencyRefs =
      [ Schema.MoriRef::{ namespace = "shinzui", name = "pg-migrate" }
      , Schema.MoriRef::{ namespace = "shinzui", name = "ephemeral-pg" }
      , Schema.MoriRef::{ namespace = "shinzui", name = "settei" }
      , Schema.MoriRef::{ namespace = "iand675", name = "hs-opentelemetry" }
      , Schema.MoriRef::{ namespace = "shinzui", name = "okf" }
      ]
    , docs =
      [ Schema.DocRef::{
        , key = "adopting-kenshou"
        , kind = Schema.DocKind.Guide
        , audience = Schema.DocAudience.User
        , description = Some
            "Add the kenshou packages to a cabal project, register a layer bundle, and run a first scenario"
        , location =
            Schema.DocLocation.LocalFile
              "./docs/guides/adopting-kenshou-in-a-project.md"
        }
      ]
    , okfBundles =
      [ Schema.OkfBundle::{
        , name = "adrs"
        , path = "docs/adr"
        , profile = Some "docs/adr/profile.dhall"
        , profileBinding = Some
            ( Schema.ProfileBinding.Published
                Schema.PinnedImport::{
                , publisher = "shinzui/okf-profiles"
                , publisherRef = Some Schema.MoriRef::{
                  , namespace = "shinzui"
                  , name = "okf-profiles"
                  }
                , export = Some "documentation.architectureDecisions"
                , version = Some "v0.25.0"
                , pin = Some
                    "sha256:ec74cc6f7b8ee1a5af81ee7fc8804f35cf2c9ba4010671d9e881da72eb6719d3"
                }
            )
        , okfVersion = "0.2"
        , description = Some "Durable harness architecture decisions"
        }
      , Schema.OkfBundle::{
        , name = "terminology"
        , path = "docs/terminology"
        , profile = Some "docs/terminology/profile.dhall"
        , profileBinding = Some
            ( Schema.ProfileBinding.Published
                Schema.PinnedImport::{
                , publisher = "shinzui/okf-profiles"
                , publisherRef = Some Schema.MoriRef::{
                  , namespace = "shinzui"
                  , name = "okf-profiles"
                  }
                , export = Some "documentation.terminology"
                , version = Some "v0.25.0"
                , pin = Some
                    "sha256:ec74cc6f7b8ee1a5af81ee7fc8804f35cf2c9ba4010671d9e881da72eb6719d3"
                }
            )
        , okfVersion = "0.2"
        , description = Some
            "Controlled vocabulary for scenarios, runs, evidence, and layer bundles"
        }
      , Schema.OkfBundle::{
        , name = "guides"
        , path = "docs/guides"
        , profile = Some "docs/guides/profile.dhall"
        , profileBinding = Some
            ( Schema.ProfileBinding.Published
                Schema.PinnedImport::{
                , publisher = "shinzui/okf-profiles"
                , publisherRef = Some Schema.MoriRef::{
                  , namespace = "shinzui"
                  , name = "okf-profiles"
                  }
                , export = Some "documentation.userDocumentation"
                , version = Some "v0.25.0"
                , pin = Some
                    "sha256:ec74cc6f7b8ee1a5af81ee7fc8804f35cf2c9ba4010671d9e881da72eb6719d3"
                }
            )
        , okfVersion = "0.2"
        , description = Some "Guides for projects adopting the harness"
        }
      , Schema.OkfBundle::{
        , name = "improvement-requests"
        , path = "docs/improvement-requests"
        , profile = Some "docs/improvement-requests/profile.dhall"
        , profileBinding = Some
            ( Schema.ProfileBinding.Published
                Schema.PinnedImport::{
                , publisher = "shinzui/okf-profiles"
                , publisherRef = Some Schema.MoriRef::{
                  , namespace = "shinzui"
                  , name = "okf-profiles"
                  }
                , export = Some "coordination.improvementRequests"
                , version = Some "v0.25.0"
                , pin = Some
                    "sha256:ec74cc6f7b8ee1a5af81ee7fc8804f35cf2c9ba4010671d9e881da72eb6719d3"
                }
            )
        , okfVersion = "0.2"
        , description = Some
            "Requests to improve the harness, its toolkits, and its operator commands"
        }
      , Schema.OkfBundle::{
        , name = "friction-log"
        , path = "docs/friction-log"
        , profile = Some "docs/friction-log/profile.dhall"
        , profileBinding = Some
            ( Schema.ProfileBinding.Published
                Schema.PinnedImport::{
                , publisher = "shinzui/okf-profiles"
                , publisherRef = Some Schema.MoriRef::{
                  , namespace = "shinzui"
                  , name = "okf-profiles"
                  }
                , export = Some "coordination.frictionLog"
                , version = Some "v0.25.0"
                , pin = Some
                    "sha256:ec74cc6f7b8ee1a5af81ee7fc8804f35cf2c9ba4010671d9e881da72eb6719d3"
                }
            )
        , okfVersion = "0.2"
        , description = Some
            "Friction met while implementing plans, before triage into bug reports and requests"
        }
      ]
    }
