module CohortSpec (spec) where

import Control.Exception (finally)
import Data.Aeson qualified as Aeson
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.Text (Text)
import Data.Text qualified as Text
import GHC.IO.Handle (hDuplicate, hDuplicateTo)
import Kenshou.Cli (Program (..), runWithArgsWith, selfTestAssembly)
import Kenshou.Core.Bundle (LayerBundle, mkBundle)
import Kenshou.Core.Cohort (CohortIdentity (..), CohortName (..))
import Kenshou.Core.Context (RunContext (..), SummarySection (..), putSummary)
import Kenshou.Core.Dimension (noDimensions)
import Kenshou.Core.Env (noEnvironment)
import Kenshou.Core.Id (mkLayerId, parseScenarioId)
import Kenshou.Core.Outcome (Outcome (..))
import Kenshou.Core.Phase (zeroPhases)
import Kenshou.Core.Scenario (Placement (..), Scenario (..), ScenarioReport (..), Tier (..))
import System.Directory (copyFile, createDirectoryIfMissing, listDirectory, makeAbsolute, removeDirectoryRecursive, withCurrentDirectory)
import System.Environment (lookupEnv, setEnv, unsetEnv)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO (hClose, hFlush, stdout)
import System.IO.Temp (withSystemTempDirectory, withSystemTempFile)
import Test.Hspec

-- A project whose active cohort is @released@ and which also describes a second
-- cohort, @baseline@, with the same pins. Both are resolved from one plan, as a
-- project does when it builds each cohort into a directory of its own.
spec :: Spec
spec = describe "cohort command" do
  it "resolves the active cohort when no descriptor is given" $ withProject \project -> do
    identity <- shown project.arguments
    identity.identityCohort `shouldBe` CohortName "released"

  it "resolves the cohort an explicit descriptor names, whatever the active cohort is" $ withProject \project -> do
    active <- shown project.arguments
    named <- shown (project.arguments <> ["--descriptor", project.baseline])
    named.identityCohort `shouldBe` CohortName "baseline"
    named.identityPlanHash `shouldBe` active.identityPlanHash
    named.identityComponents `shouldBe` active.identityComponents
    named.identityDescriptorSha256 `shouldNotBe` active.identityDescriptorSha256

  it "writes the same identity for the active cohort with or without its descriptor" $ withProject \project -> do
    (_, implicit) <- capture (run (["cohort", "show", "--json"] <> project.arguments))
    (_, explicit) <- capture (run (["cohort", "show", "--json"] <> project.arguments <> ["--descriptor", project.released]))
    explicit `shouldBe` implicit

  it "prefers an explicit descriptor to the identity named by the environment" $ withProject \project ->
    withIdentityEnvironment project.captured do
      fromEnvironment <- shown []
      fromEnvironment.identityCohort `shouldBe` CohortName "captured"
      named <- shown (project.arguments <> ["--descriptor", project.baseline])
      named.identityCohort `shouldBe` CohortName "baseline"

  it "rejects a descriptor together with a captured identity" $ withProject \project ->
    run (["cohort", "show"] <> project.arguments <> ["--descriptor", project.baseline, "--identity", project.captured]) `shouldReturn` ExitFailure 2

  it "checks a plan against a descriptor that is not the active one" $ withProject \project -> do
    run (["cohort", "check"] <> project.arguments <> ["--descriptor", project.baseline]) `shouldReturn` ExitSuccess
    run (["cohort", "check"] <> project.arguments) `shouldReturn` ExitSuccess

  it "still reports a plan that does not satisfy the named descriptor" $ withProject \project ->
    run (["cohort", "check"] <> project.arguments <> ["--descriptor", project.unsatisfied]) `shouldReturn` ExitFailure 1

  it "reports a missing descriptor as an infrastructure error" $ withProject \project ->
    run (["cohort", "show"] <> project.arguments <> ["--descriptor", project.baseline <> ".missing"]) `shouldReturn` ExitFailure 4

  -- IR-6: a scenario reads from its context the identity its result records,
  -- by each of the three routes `run` has to an identity.
  describe "the identity a scenario reads" do
    it "is the active project's when nothing else names one" $ withProject \project -> do
      createDirectoryIfMissing True (project.root </> "dist-newstyle" </> "cache")
      copyFile project.plan (project.root </> "dist-newstyle" </> "cache" </> "plan.json")
      seen <- withCurrentDirectory project.root (probed project.root [])
      seen `shouldBe` "released"

    it "is the one KENSHOU_COHORT_IDENTITY names" $ withProject \project ->
      withIdentityEnvironment project.captured do
        seen <- probed project.root []
        seen `shouldBe` "captured"

    it "is the one --cohort-identity names, which the environment does not override" $ withProject \project -> do
      Aeson.eitherDecodeFileStrict' project.captured >>= either fail (Aeson.encodeFile (project.root </> "passed.json") . renamed "passed")
      withIdentityEnvironment project.captured do
        seen <- probed project.root ["--cohort-identity", project.root </> "passed.json"]
        seen `shouldBe` "passed"

data Project = Project
  { root :: FilePath,
    plan :: FilePath,
    arguments :: [String],
    released :: FilePath,
    baseline :: FilePath,
    unsatisfied :: FilePath,
    captured :: FilePath
  }

withProject :: (Project -> IO a) -> IO a
withProject action = withSystemTempDirectory "kenshou-cohort-cli" \root -> do
  plan <- makeAbsolute "../kenshou-core/test/fixtures/plan-released.json"
  descriptor <- Aeson.eitherDecodeFileStrict' "../kenshou-core/test/fixtures/descriptor-released.json" >>= either fail pure
  identity <- Aeson.eitherDecodeFileStrict' "../kenshou-core/test/fixtures/cohort-identity.golden.json" >>= either fail pure
  createDirectoryIfMissing True (root </> "cohort")
  BS.writeFile (root </> "cohort" </> "active.project") "import: released.project\n"
  let released = root </> "cohort" </> "released.json"
      baseline = root </> "cohort" </> "baseline.json"
      unsatisfied = root </> "cohort" </> "unsatisfied.json"
      captured = root </> "captured.json"
  copyFile "../kenshou-core/test/fixtures/descriptor-released.json" released
  Aeson.encodeFile baseline (set "name" (Aeson.String "baseline") descriptor)
  Aeson.encodeFile unsatisfied (set "compiler" (Aeson.String "ghc-0.0.0") (set "name" (Aeson.String "unsatisfied") descriptor))
  Aeson.encodeFile captured (set "cohort" (Aeson.String "captured") identity)
  withoutIdentityEnvironment (action Project {root, plan, arguments = ["--project-dir", root, "--plan-json", plan], released, baseline, unsatisfied, captured})

set :: Text -> Aeson.Value -> Aeson.Value -> Aeson.Value
set key value = \case
  Aeson.Object fields -> Aeson.Object (KeyMap.insert (Key.fromText key) value fields)
  other -> other

renamed :: Text -> Aeson.Value -> Aeson.Value
renamed name = set "cohort" (Aeson.String name)

-- | Runs the probe scenario into a directory under @root@ and returns the
-- cohort name it read from its context, after checking that the whole identity
-- it read is the one the same run's result records.
probed :: FilePath -> [String] -> IO Text
probed root arguments = do
  let out = root </> "runs"
      program = selfTestAssembly {bundles = selfTestAssembly.bundles <> [probeBundle]}
  (code, _) <- capture (runWithArgsWith program (["run", "probe/cohort/correctness/seen", "--out", out] <> arguments))
  code `shouldBe` ExitSuccess
  [directory] <- listDirectory out
  result <- Aeson.eitherDecodeFileStrict' (out </> directory </> "run-result.json") >>= either fail pure
  let recorded = member "cohort" result
      seen = member "summaries" result >>= member "verdicts" >>= member "cohort"
  removeDirectoryRecursive out
  seen `shouldBe` recorded
  case recorded >>= member "cohort" of
    Just (Aeson.String name) -> pure name
    other -> fail ("the run result names no cohort: " <> show other)
  where
    member :: Text -> Aeson.Value -> Maybe Aeson.Value
    member key = \case
      Aeson.Object fields -> KeyMap.lookup (Key.fromText key) fields
      _ -> Nothing

-- | A layer whose one scenario writes the cohort identity it was given into a
-- summary. It depends on the kernel alone.
probeBundle :: LayerBundle
probeBundle = mkBundle layer [scenario] []
  where
    layer = either (error . Text.unpack) id (mkLayerId "probe")
    scenario =
      Scenario
        { id = either (error . show) id (parseScenarioId "probe/cohort/correctness/seen"),
          revision = 1,
          summary = "Writes the cohort identity of its run into a summary.",
          tier = TierSmoke,
          placement = PlaceEither,
          knobs = [],
          dimensions = noDimensions,
          phases = zeroPhases,
          requires = noEnvironment,
          knownDefect = Nothing,
          run = \context -> do
            putSummary context Verdicts "cohort" (Aeson.toJSON context.cohort)
            pure (ScenarioReport Passed Nothing [])
        }

shown :: [String] -> IO CohortIdentity
shown arguments = do
  (code, bytes) <- capture (run (["cohort", "show", "--json"] <> arguments))
  code `shouldBe` ExitSuccess
  either fail pure (Aeson.eitherDecodeStrict' bytes)

run :: [String] -> IO ExitCode
run = runWithArgsWith selfTestAssembly

withIdentityEnvironment :: FilePath -> IO a -> IO a
withIdentityEnvironment path action = do
  original <- lookupEnv variable
  setEnv variable path
  action `finally` maybe (unsetEnv variable) (setEnv variable) original

withoutIdentityEnvironment :: IO a -> IO a
withoutIdentityEnvironment action = do
  original <- lookupEnv variable
  unsetEnv variable
  action `finally` maybe (pure ()) (setEnv variable) original

variable :: String
variable = "KENSHOU_COHORT_IDENTITY"

capture :: IO a -> IO (a, BS.ByteString)
capture action = withSystemTempFile "cohort-stdout" \path handle -> do
  hFlush stdout
  saved <- hDuplicate stdout
  hDuplicateTo handle stdout
  result <- action `finally` (hFlush stdout >> hDuplicateTo saved stdout >> hClose saved)
  hClose handle
  (result,) <$> BS.readFile path
