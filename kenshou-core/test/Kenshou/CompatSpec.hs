module Kenshou.CompatSpec (spec) where

import Data.Aeson (Value (..), eitherDecode, object, toJSON, (.=))
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as ByteString
import Data.ByteString.Char8 qualified as ByteString.Char8
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Kenshou.Core.Canonical (canonicalEncode)
import Kenshou.Core.Compat (CompatField (..), CompatInputs (..), comparisonKey, compatibleExcept, seriesKey, withNativeLibraries)
import Kenshou.Core.Dimension (Dimensions (..), MetricsArm (..), PgDurability (..), PgVersion (..), TracingArm (..))
import Kenshou.Core.Env (mkMigrationSetName)
import Kenshou.Core.Id (mkSeed, parseRunId, parseScenarioId)
import Kenshou.Core.Phase (PhasePlan (..))
import Kenshou.Core.Resource (ResourceName, mkResourceName)
import Kenshou.Core.RunSpec (EffectiveRunSpec (..), EnvironmentSpec (..), SpecPlacement (..))
import Test.Hspec

spec :: Spec
spec = describe "compatibility inputs" do
  -- test/golden/compat-inputs.json was written by kenshou-core 0.2.0.0, before
  -- compatibility inputs could name native libraries. A change that makes these
  -- cases differ changes every comparison key consumers have recorded.
  it "renders inputs that name no native library exactly as kenshou-core 0.2.0.0 did" do
    golden <- ByteString.readFile "test/golden/compat-inputs.json"
    canonicalEncode (document recordedCases) `shouldBe` ByteString.Char8.strip golden
  it "leaves a native library member out of inputs that name none" do
    mapM_ (\(_, value) -> members (toJSON value) `shouldSatisfy` notElem "nativeLibraries") recordedCases
  it "renders the native libraries a layer names, and both keys change with them" do
    let plain = inputs Map.empty
        loaded = withNativeLibraries (Map.fromList [("libexample", "2.15.0"), ("libother", "1.0")]) plain
    member "nativeLibraries" (toJSON loaded) `shouldBe` Just (object ["libexample" .= ("2.15.0" :: Text), "libother" .= ("1.0" :: Text)])
    comparisonKey loaded `shouldNotBe` comparisonKey plain
    seriesKey loaded `shouldNotBe` seriesKey plain
    comparisonKey (withNativeLibraries Map.empty loaded) `shouldBe` comparisonKey plain
  it "refuses to compare runs that loaded different versions of a native library" do
    let loaded version = withNativeLibraries (Map.singleton "libexample" version) (inputs Map.empty)
    compatibleExcept [] (loaded "2.15.0") (loaded "2.15.0") `shouldBe` Right ()
    compatibleExcept [] (loaded "2.15.0") (loaded "2.16.0") `shouldBe` Left (CfNativeLibrary "libexample" :| [])
    compatibleExcept [] (loaded "2.15.0") (inputs Map.empty) `shouldBe` Left (CfNativeLibrary "libexample" :| [])
    compatibleExcept [CfNativeLibrary "libexample"] (loaded "2.15.0") (loaded "2.16.0") `shouldBe` Right ()
    comparisonKey (loaded "2.15.0") `shouldNotBe` comparisonKey (loaded "2.16.0")
  where
    members = \case
      Object fields -> fmap Key.toText (KeyMap.keys fields)
      _ -> []
    member name = \case
      Object fields -> KeyMap.lookup (Key.fromText name) fields
      _ -> Nothing

recordedCases :: [(Text, CompatInputs)]
recordedCases =
  [ ("plain", inputs Map.empty),
    ("resources", inputs (Map.fromList [(resource "cache", object ["nodes" .= (2 :: Int)]), (resource "object-store", object ["bucket" .= ("fixture" :: Text)])]))
  ]

-- | One member per case: its inputs as a run result records them and both keys.
document :: [(Text, CompatInputs)] -> Value
document cases = toJSON (Map.fromList [(name, object ["inputs" .= toJSON value, "comparisonKey" .= comparisonKey value, "seriesKey" .= seriesKey value]) | (name, value) <- cases])

inputs :: Map ResourceName Value -> CompatInputs
inputs resources =
  CompatInputs
    { suiteVersion = "0.2.0.0",
      spec =
        EffectiveRunSpec
          { runId = right (parseRunId "01997f3a-5b7c-7e21-8a44-0d6c2f9b1e55"),
            scenario = right (parseScenarioId "acme/widget/benchmark/throughput"),
            scenarioRevision = 3,
            knobs = either error id (eitherDecode "{\"acme.batch\":64,\"acme.mode\":\"sync\",\"acme.ratio\":0.5,\"acme.strict\":true}"),
            dimensions = Dimensions (Just TracingNoop) (Just MetricsCollect) (Just PgFsyncOff) (Just Pg18),
            seed = right (mkSeed 7),
            phases = PhasePlan 5 30 5,
            timeoutSeconds = 120,
            environment = EnvironmentSpec RunLocal (Just "golden/profile") Nothing Map.empty resources Nothing,
            cohortExpectation = Nothing,
            comparison = Nothing,
            labels = Map.empty
          },
      postgres = Nothing,
      schemas = [right (mkMigrationSetName "acme_schema")],
      cohortPlanHash = "sha256:0f1e2d3c4b5a69788796a5b4c3d2e1f00f1e2d3c4b5a69788796a5b4c3d2e1f0",
      nativeLibraries = Map.empty
    }

resource :: Text -> ResourceName
resource = right . mkResourceName

right :: (Show problem) => Either problem value -> value
right = either (error . show) id
