{-# LANGUAGE FieldSelectors #-}

module Kenshou.Cli.Cohort
  ( runCohortCommand,
    resolveDefaultCohortIdentity,
  )
where

import Control.Applicative ((<|>))
import Control.Exception (IOException, displayException, try)
import Data.Aeson qualified as Aeson
import Data.Bifunctor (first)
import Data.ByteString qualified as ByteString
import Data.ByteString.Lazy.Char8 qualified as LazyByteString
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.IO qualified as Text.IO
import Kenshou.Cli.Options (CohortCommand (..))
import Kenshou.Core.Canonical (sha256Hex)
import Kenshou.Core.Cohort
import System.Environment (lookupEnv)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO (stderr)

resolveDefaultCohortIdentity :: IO (Either CohortError CohortIdentity)
resolveDefaultCohortIdentity = do
  selected <- lookupEnv "KENSHOU_COHORT_IDENTITY"
  resolveCohortIdentity (maybe (FromProject "." Nothing Nothing) FromIdentityFile selected)

runCohortCommand :: CohortCommand -> IO ExitCode
runCohortCommand (CohortShow _ _ _ (Just _) (Just _)) = do
  Text.IO.hPutStrLn stderr "kenshou: choose only one of --descriptor or --identity"
  pure (ExitFailure 2)
runCohortCommand (CohortShow json projectDir planJson descriptorOverride identityOption) = do
  identityEnvironment <- lookupEnv "KENSHOU_COHORT_IDENTITY"
  -- A descriptor asks for the identity of the cohort it names, resolved from a
  -- plan, so it takes precedence over the KENSHOU_COHORT_IDENTITY default.
  result <- case (descriptorOverride, identityOption <|> identityEnvironment) of
    (Nothing, Just path) -> resolveCohortIdentity (FromIdentityFile path)
    _ -> resolvePlanIdentity projectDir planJson descriptorOverride
  case result of
    Left err -> reportError err
    Right identity -> do
      if json
        then LazyByteString.putStrLn (Aeson.encode identity)
        else Text.IO.putStr (renderCohortIdentity identity)
      pure ExitSuccess
runCohortCommand (CohortCheck projectDir planJson descriptorOverride identityOption) = do
  identityEnvironment <- lookupEnv "KENSHOU_COHORT_IDENTITY"
  descriptorResult <- loadActiveDescriptor projectDir descriptorOverride
  identityResult <-
    maybe
      (resolvePlanIdentity projectDir planJson descriptorOverride)
      (resolveCohortIdentity . FromIdentityFile)
      (identityOption <|> identityEnvironment)
  case (descriptorResult, identityResult) of
    (Left err, _) -> reportError err
    (_, Left err) -> reportError err
    (Right descriptor, Right identity) ->
      case checkCohort descriptor identity of
        [] -> pure ExitSuccess
        mismatches -> do
          mapM_ (Text.IO.hPutStrLn stderr . renderMismatch) mismatches
          pure (ExitFailure 1)

-- | Resolve an identity from a Cabal plan. Without a descriptor the cohort is the
-- one @cohort/active.project@ names. An explicit descriptor names the cohort
-- itself and the active project is not consulted, so a project can resolve a
-- cohort it built into a directory of its own beside the active one.
resolvePlanIdentity :: FilePath -> Maybe FilePath -> Maybe FilePath -> IO (Either CohortError CohortIdentity)
resolvePlanIdentity projectDir planJson Nothing = resolveCohortIdentity (FromProject projectDir planJson Nothing)
resolvePlanIdentity projectDir planJson (Just descriptorPath) = do
  let planPath = fromMaybe (projectDir </> "dist-newstyle" </> "cache" </> "plan.json") planJson
  descriptorBytes <- readBytes descriptorPath
  planBytes <- readBytes planPath
  pure do
    descriptor <- descriptorBytes >>= decodeBytes descriptorPath
    plan <- planBytes >>= decodeBytes planPath
    -- The kernel records the descriptor digest as bare hexadecimal.
    digest <- Text.drop (Text.length "sha256:") . sha256Hex <$> descriptorBytes
    identityFromPlan descriptor digest plan
  where
    readBytes path = first (\err -> CohortIoError (Text.pack (path <> ": " <> displayException err))) <$> try @IOException (ByteString.readFile path)
    decodeBytes :: (Aeson.FromJSON value) => FilePath -> ByteString.ByteString -> Either CohortError value
    decodeBytes path = first (\err -> CohortDecodeError (Text.pack (path <> ": " <> err))) . Aeson.eitherDecodeStrict'

loadActiveDescriptor :: FilePath -> Maybe FilePath -> IO (Either CohortError CohortDescriptor)
loadActiveDescriptor _ (Just path) = loadCohortDescriptor path
loadActiveDescriptor projectDir Nothing = do
  nameResult <- activeCohortName projectDir
  case nameResult of
    Left err -> pure (Left err)
    Right (CohortName name) -> loadCohortDescriptor (projectDir </> "cohort" </> Text.unpack name <> ".json")

reportError :: CohortError -> IO ExitCode
reportError err = do
  Text.IO.hPutStrLn stderr (renderError err)
  pure (ExitFailure 4)

renderError :: CohortError -> Text
renderError (CohortIoError message)
  | "dist-newstyle/cache/plan.json" `Text.isInfixOf` message = "no dist-newstyle/cache/plan.json; run cabal build all first"
  | otherwise = message
renderError (CohortDecodeError message) = message
renderError (CohortPlanError message) = message
renderError (CohortInvalidActive message) = message

renderMismatch :: CohortMismatch -> Text
renderMismatch (CohortNameMismatch (CohortName expected) (CohortName actual)) =
  "cohort: expected " <> expected <> ", resolved " <> actual
renderMismatch (CompilerMismatch expected actual) =
  "compiler: expected " <> expected <> ", resolved " <> actual
renderMismatch (MissingPackage packageName) = "missing package: " <> packageName
renderMismatch (VersionMismatch packageName expected actual) =
  packageName <> ": expected version " <> expected <> ", resolved " <> actual
renderMismatch (SourceMismatch packageName expected actual) =
  packageName <> ": expected source " <> Text.pack (show expected) <> ", resolved " <> Text.pack (show actual)
renderMismatch (LocalPathSource packageName path) = packageName <> ": resolved from forbidden local path " <> Text.pack path
