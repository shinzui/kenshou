module Kenshou.Core.Compat
  ( CompatField (..),
    CompatInputs (..),
    compatInputs,
    withNativeLibraries,
    comparisonKey,
    seriesKey,
    compatibleExcept,
    renderResourceInputs,
  )
where

import Data.Aeson (ToJSON (..), Value, object, (.=))
import Data.Aeson.Key qualified as Key
import Data.Aeson.Types (Pair)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Kenshou.Core.Canonical (canonicalEncode, sha256Hex)
import Kenshou.Core.Cohort (CohortIdentity (..), PlanHash (..))
import Kenshou.Core.Dimension (DimensionName (..), Dimensions (..))
import Kenshou.Core.Env (MigrationSetName, renderMigrationSetName)
import Kenshou.Core.Env.Postgres (PgSettingsSnapshot)
import Kenshou.Core.Knob (KnobName)
import Kenshou.Core.Knob qualified as Knob
import Kenshou.Core.Resource.Types (ResourceName, legacyKafkaName, renderResourceName)
import Kenshou.Core.RunSpec (EffectiveRunSpec (..), EnvironmentSpec (..))
import Kenshou.Core.Version (suiteVersion)

data CompatField
  = CfSuiteVersion
  | CfScenario
  | CfKnob KnobName
  | CfDimension DimensionName
  | CfPhases
  | CfMachineProfile
  | CfPostgresProfile
  | CfSchemas
  | CfCohort
  | CfResource ResourceName
  | -- | A native library, by the name its layer gave it.
    CfNativeLibrary Text
  deriving stock (Eq, Show)

data CompatInputs = CompatInputs
  { suiteVersion :: Text,
    spec :: EffectiveRunSpec,
    postgres :: Maybe PgSettingsSnapshot,
    schemas :: [MigrationSetName],
    cohortPlanHash :: Text,
    -- | Versions of the native libraries the run's layer loaded, by name. Two
    -- runs that loaded different versions do not compare. Empty for a layer
    -- that names none, and then absent from the rendered inputs.
    nativeLibraries :: Map Text Text
  }
  deriving stock (Eq, Show)

-- | The inputs of a run that names no native library. Add the libraries its
-- layer supplies with 'withNativeLibraries'.
compatInputs :: EffectiveRunSpec -> Maybe PgSettingsSnapshot -> [MigrationSetName] -> CohortIdentity -> CompatInputs
compatInputs spec postgres schemas cohort = CompatInputs suiteVersion spec postgres schemas (unPlanHash cohort.identityPlanHash) Map.empty

withNativeLibraries :: Map Text Text -> CompatInputs -> CompatInputs
withNativeLibraries libraries inputs = inputs {nativeLibraries = libraries}

comparisonKey :: CompatInputs -> Text
comparisonKey = sha256Hex . canonicalEncode . comparisonValue

seriesKey :: CompatInputs -> Text
seriesKey = sha256Hex . canonicalEncode . toJSON

compatibleExcept :: [CompatField] -> CompatInputs -> CompatInputs -> Either (NonEmpty CompatField) ()
compatibleExcept allowed left right = case filter (`notElem` allowed) (differences left right) of
  [] -> Right ()
  first : rest -> Left (first :| rest)

instance ToJSON CompatInputs where
  toJSON = compatibilityValue True

comparisonValue :: CompatInputs -> Value
comparisonValue = compatibilityValue False

compatibilityValue :: Bool -> CompatInputs -> Value
compatibilityValue includeCohort inputs =
  object $
    [ "suiteVersion" .= inputs.suiteVersion,
      "scenario" .= inputs.spec.scenario,
      "scenarioRevision" .= inputs.spec.scenarioRevision,
      "knobs" .= inputs.spec.knobs,
      "dimensions" .= inputs.spec.dimensions,
      "phases" .= inputs.spec.phases,
      "machineProfile" .= inputs.spec.environment.machineProfile,
      "postgresProfile" .= inputs.postgres,
      "schemas" .= fmap renderMigrationSetName inputs.schemas
    ]
      <> renderResourceInputs inputs.spec.environment.resources
      -- Omitted when empty, so a run that names no native library renders the
      -- inputs, and so the keys, it always did.
      <> ["nativeLibraries" .= inputs.nativeLibraries | not (Map.null inputs.nativeLibraries)]
      <> ["cohortPlanHash" .= inputs.cohortPlanHash | includeCohort]

-- | compat-key/v1 shim: keeps Kafka comparison keys stable for recorded baselines.
-- The resource that documents once carried as a top-level field renders there; every
-- other resource renders under @resources@, which is omitted when empty.
renderResourceInputs :: Map ResourceName Value -> [Pair]
renderResourceInputs resources =
  maybe [] (pure . (Key.fromText (renderResourceName legacyKafkaName) .=)) (Map.lookup legacyKafkaName resources)
    <> ["resources" .= others | not (Map.null others)]
  where
    others = Map.delete legacyKafkaName resources

differences :: CompatInputs -> CompatInputs -> [CompatField]
differences left right =
  [CfSuiteVersion | left.suiteVersion /= right.suiteVersion]
    <> [CfScenario | left.spec.scenario /= right.spec.scenario || left.spec.scenarioRevision /= right.spec.scenarioRevision]
    <> [CfPhases | left.spec.phases /= right.spec.phases]
    <> [CfMachineProfile | left.spec.environment.machineProfile /= right.spec.environment.machineProfile]
    <> [CfPostgresProfile | left.postgres /= right.postgres]
    <> [CfCohort | left.cohortPlanHash /= right.cohortPlanHash]
    <> [CfSchemas | left.schemas /= right.schemas]
    <> [CfDimension DimTracing | left.spec.dimensions.tracing /= right.spec.dimensions.tracing]
    <> [CfDimension DimMetrics | left.spec.dimensions.metrics /= right.spec.dimensions.metrics]
    <> [CfDimension DimPgDurability | left.spec.dimensions.pgDurability /= right.spec.dimensions.pgDurability]
    <> [CfDimension DimPgVersion | left.spec.dimensions.pgVersion /= right.spec.dimensions.pgVersion]
    <> [CfKnob name | name <- Set.toAscList knobNames, Map.lookup name leftKnobs /= Map.lookup name rightKnobs]
    <> [CfResource name | name <- Set.toAscList resourceNames, Map.lookup name left.spec.environment.resources /= Map.lookup name right.spec.environment.resources]
    <> [CfNativeLibrary name | name <- Set.toAscList libraryNames, Map.lookup name left.nativeLibraries /= Map.lookup name right.nativeLibraries]
  where
    libraryNames = Map.keysSet left.nativeLibraries <> Map.keysSet right.nativeLibraries
    resourceNames = Map.keysSet left.spec.environment.resources <> Map.keysSet right.spec.environment.resources
    leftKnobs = Knob.resolvedKnobsMap left.spec.knobs
    rightKnobs = Knob.resolvedKnobsMap right.spec.knobs
    knobNames = Map.keysSet leftKnobs <> Map.keysSet rightKnobs
