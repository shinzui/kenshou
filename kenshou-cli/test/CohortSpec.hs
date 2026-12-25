module CohortSpec (spec) where

import Control.Exception (finally)
import Data.Aeson qualified as Aeson
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.Text (Text)
import GHC.IO.Handle (hDuplicate, hDuplicateTo)
import Kenshou.Cli (runWithArgsWith, selfTestAssembly)
import Kenshou.Core.Cohort (CohortIdentity (..), CohortName (..))
import System.Directory (copyFile, createDirectoryIfMissing, makeAbsolute)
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

data Project = Project
  { arguments :: [String],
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
  withoutIdentityEnvironment (action Project {arguments = ["--project-dir", root, "--plan-json", plan], released, baseline, unsatisfied, captured})
  where
    set :: Text -> Aeson.Value -> Aeson.Value -> Aeson.Value
    set key value = \case
      Aeson.Object fields -> Aeson.Object (KeyMap.insert (Key.fromText key) value fields)
      other -> other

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
