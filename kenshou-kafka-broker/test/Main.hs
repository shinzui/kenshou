module Main (main) where

import Control.Monad (unless)
import Data.Aeson (Value (..), eitherDecodeFileStrict', object, (.=))
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Foldable (toList)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.IO qualified as Text.IO
import Kenshou.Env.Kafka
import Kenshou.Env.Kafka.Spec (defaultKafkaEnvSpec, validateKafkaEnvSpec)
import System.Directory (doesFileExist)
import Test.Hspec

main :: IO ()
main = hspec do
  describe "Kafka broker specification" do
    it "rejects every spelling of the shared broker" do
      mapM_
        (\address -> validateKafkaEnvSpec (defaultKafkaEnvSpec {backend = ExternalBrokers, brokers = [BrokerAddress address], lanes = 0}) `shouldSatisfy` isLeft)
        ["127.0.0.1:9092", "localhost:9092", "[::1]:9092"]
    it "rejects shared addresses from the run specification" do
      mapM_
        (\address -> kafkaEnvSpecFromValue (Just (object ["backend" .= ("external" :: String), "brokers" .= [address :: String]])) `shouldSatisfy` isLeft)
        ["127.0.0.1:9092", "localhost:9092", "[::1]:9092"]
    it "accepts a distinct external broker" do
      validateKafkaEnvSpec (defaultKafkaEnvSpec {backend = ExternalBrokers, brokers = [BrokerAddress "10.0.0.1:9092"], lanes = 0}) `shouldSatisfy` isRight
    it "rejects listener overrides" do
      validateKafkaEnvSpec (defaultKafkaEnvSpec {brokerProps = Map.singleton "advertised.listeners" "127.0.0.1:9092"}) `shouldSatisfy` isLeft
    it "reads the documents its schema describes" do
      private <- eitherDecodeFileStrict' "test/fixtures/kafka-env.private.json" >>= either fail pure
      fmap (\spec -> (spec.backend, spec.lanes, spec.readyTimeoutSeconds)) (kafkaEnvSpecFromValue (Just private)) `shouldBe` Right (RedpandaContainer, 2, 120)
      external <- eitherDecodeFileStrict' "test/fixtures/kafka-env.external.json" >>= either fail pure
      fmap (\spec -> (spec.backend, spec.brokers, spec.lanes)) (kafkaEnvSpecFromValue (Just external)) `shouldBe` Right (ExternalBrokers, [BrokerAddress "10.0.0.1:9092"], 0)
    it "uses the default specification when a run names none" do
      kafkaEnvSpecFromValue Nothing `shouldBe` Right defaultKafkaEnvSpec
      kafkaEnvSpecFromValue (Just Null) `shouldBe` Right defaultKafkaEnvSpec

  describe "Kafka environment access" do
    it "requests proxied lanes only from private backends" do
      (requestLanes 2 defaultKafkaEnvSpec).lanes `shouldBe` 2
      (requestLanes 9 defaultKafkaEnvSpec).lanes `shouldBe` 4
      (requestLanes 0 defaultKafkaEnvSpec).lanes `shouldBe` 1
      let external = defaultKafkaEnvSpec {backend = ExternalBrokers, brokers = [BrokerAddress "10.0.0.1:9092"], lanes = 0}
      requestLanes 2 external `shouldBe` external
    it "reports missing lanes, proxies and control with the suite-wide labels" do
      let env = directEnv []
      fmap (.laneBrokers) (laneAt env 0) `shouldBe` Right [BrokerAddress "127.0.0.1:40001"]
      either Just (const Nothing) (laneAt env 1) `shouldBe` Just (LanesUnavailable 1 1)
      either Just (const Nothing) (laneAt env (-1)) `shouldBe` Just (LanesUnavailable (-1) 1)
      either Just (const Nothing) (laneProxy env 0) `shouldBe` Just (LaneProxyUnavailable 0)
      either (Just . unavailableReason) (const Nothing) (requireControl env) `shouldBe` Just "broker-control-unavailable"
      fmap unavailableReason [LanesUnavailable 1 1, LaneProxyUnavailable 0] `shouldBe` ["lanes-unavailable", "lanes-unavailable"]
    it "administers through the control listener when one exists" do
      adminAddresses (directEnv []) `shouldBe` [BrokerAddress "127.0.0.1:40001"]
      adminAddresses (directEnv [BrokerAddress "127.0.0.1:40009"]) `shouldBe` [BrokerAddress "127.0.0.1:40009"]
    it "sums group lag only when every partition has committed" do
      let offsets committed lag partition topic = PartitionOffsets (TopicName topic) (PartitionId partition) committed 10 lag
          snapshot = GroupSnapshot (ConsumerGroupId "g") "Stable" []
      groupLag (snapshot []) `shouldBe` Nothing
      groupLag (snapshot [offsets (Just 10) (Just 0) 0 "a", offsets (Just 7) (Just 3) 1 "a"]) `shouldBe` Just 3
      groupLag (snapshot [offsets (Just 10) (Just 0) 0 "a", offsets Nothing (Just 10) 1 "a"]) `shouldBe` Nothing
      topicLag (TopicName "b") (snapshot [offsets Nothing Nothing 0 "a", offsets (Just 4) (Just 6) 0 "b"]) `shouldBe` Just 6
      topicLag (TopicName "c") (snapshot [offsets (Just 4) (Just 6) 0 "b"]) `shouldBe` Nothing

  describe "Kafka resource names" do
    it "prefixes topics and groups with the run's prefix" do
      topicName (directEnv []) "orders" `shouldBe` TopicName "kenshou-test-orders"
      groupName (directEnv []) "readers" `shouldBe` ConsumerGroupId "kenshou-test-readers"
    it "exposes each identifier's representation through its field" do
      (BrokerAddress "127.0.0.1:40001").unBrokerAddress `shouldBe` "127.0.0.1:40001"
      unTopicName (TopicName "t") `shouldBe` "t"
      unConsumerGroupId (ConsumerGroupId "g") `shouldBe` "g"
      unPartitionId (PartitionId 3) `shouldBe` 3

  -- A suite links this package beside the one Kafka client it verifies. Two
  -- clients export the same modules, so a client dependency here would make
  -- the package unusable for the suites that verify the other client.
  describe "independence from Kafka clients" do
    it "names no Kafka client among its own dependencies" do
      description <- Text.IO.readFile "kenshou-kafka-broker.cabal"
      let named = [client | client <- kafkaClients, line <- Text.lines description, dependencyOf client line]
      named `shouldBe` []
    it "has no Kafka client in its resolved dependency closure" do
      present <- doesFileExist planPath
      if not present
        then pendingWith ("no resolved plan at " <> planPath <> "; this check runs in the repository checkout")
        else do
          plan <- eitherDecodeFileStrict' planPath >>= either fail pure
          let units = planUnits plan
              roots = [unit | (unit, (name, _)) <- Map.toList units, name == "kenshou-kafka-broker"]
              closure = reachable units (Set.fromList roots)
              names = Set.fromList [name | unit <- Set.toList closure, Just (name, _) <- [Map.lookup unit units]]
          unless (Set.member "kenshou-check" names) (expectationFailure "the plan does not contain this package's dependencies")
          filter (`Set.member` names) kafkaClients `shouldBe` []
  where
    planPath = "../dist-newstyle/cache/plan.json"

-- | Kafka client libraries a suite might link, by Cabal package name.
kafkaClients :: [Text]
kafkaClients = ["hw-kafka-client", "rdkafka-hs", "kafka-effectful", "hw-kafka-streamly", "shibuya-kafka-adapter"]

-- | Whether a line of a Cabal file lists the package as a dependency.
dependencyOf :: Text -> Text -> Bool
dependencyOf package line = case Text.words (Text.replace "," " " line) of
  name : _ -> name == package
  [] -> False

-- | Each unit of a Cabal @plan.json@, with its package name and the units it
-- depends on.
planUnits :: Value -> Map Text (Text, [Text])
planUnits plan = Map.fromList [(unit, (name, depends item)) | item <- members "install-plan" plan, Just unit <- [text "id" item], Just name <- [text "pkg-name" item]]
  where
    depends item = strings "depends" item <> concat [strings "depends" component | Object components <- toList (field "components" item), component <- KeyMap.elems components]
    strings key item = [value | String value <- members key item]
    members key item = case field key item of
      Just (Array values) -> toList values
      _ -> []
    text key item = case field key item of
      Just (String value) -> Just value
      _ -> Nothing
    field key = \case
      Object fields -> KeyMap.lookup key fields
      _ -> Nothing

reachable :: Map Text (Text, [Text]) -> Set Text -> Set Text
reachable units = go Set.empty . Set.toList
  where
    go seen [] = seen
    go seen (unit : rest)
      | Set.member unit seen = go seen rest
      | otherwise = go (Set.insert unit seen) (maybe [] snd (Map.lookup unit units) <> rest)

directEnv :: [BrokerAddress] -> KafkaEnv
directEnv admin = KafkaEnv RedpandaContainer (BrokerLane [BrokerAddress "127.0.0.1:40001"] Nothing :| []) "kenshou-test" Nothing "test" "/nonexistent" admin

isLeft :: Either a b -> Bool
isLeft (Left _) = True
isLeft _ = False

isRight :: Either a b -> Bool
isRight (Right _) = True
isRight _ = False
