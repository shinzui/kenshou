module Main (main) where

import Control.Concurrent (forkIO, killThread, threadDelay)
import Control.Exception (SomeException, bracket, finally, try)
import Control.Monad (forever, unless, void)
import Data.Aeson (Value (..), eitherDecodeFileStrict', object, toJSON, (.=))
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as ByteString
import Data.Foldable (toList)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.IO qualified as Text.IO
import Kenshou.Check.Fault.Network (ProxyMode (..), proxyPort, setProxyMode, withTcpProxy)
import Kenshou.Env.Kafka
import Kenshou.Env.Kafka.Admin (brokerIdsFromClusterInfo, coordinatorFromGroupDescription, coordinatorFromTransactionList, extentsFromTopicDescription, leadershipFromClusterInfo)
import Kenshou.Env.Kafka.ApacheKafkaProcess (NodeLayout (..), serverProperties)
import Kenshou.Env.Kafka.Probe (apiVersionsRequest)
import Kenshou.Env.Kafka.Readback (parseLogRecords)
import Kenshou.Env.Kafka.Spec (defaultKafkaEnvSpec, validateKafkaEnvSpec)
import Network.Socket (Family (AF_INET), PortNumber, SockAddr (SockAddrInet), Socket, SocketType (Stream), accept, bind, close, defaultProtocol, listen, socket, socketPort, tupleToHostAddress)
import Network.Socket.ByteString qualified as Socket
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

  describe "Apache Kafka process backend" do
    let processes count = defaultKafkaEnvSpec {backend = ApacheKafkaProcess, lanes = 0, brokerCount = count}
        named fields = kafkaEnvSpecFromValue (Just (object (("backend" .= ("apache-kafka-process" :: String)) : fields)))
    it "starts one broker without lanes unless the run asks for three" do
      fmap (\spec -> (spec.backend, spec.brokerCount, spec.lanes)) (named []) `shouldBe` Right (ApacheKafkaProcess, 1, 0)
      cluster <- eitherDecodeFileStrict' "test/fixtures/kafka-env.cluster.json" >>= either fail pure
      fmap (\spec -> (spec.backend, spec.brokerCount, spec.lanes, spec.brokerProps)) (kafkaEnvSpecFromValue (Just cluster))
        `shouldBe` Right (ApacheKafkaProcess, 3, 0, Map.singleton "min.insync.replicas" "2")
    it "accepts one or three brokers and nothing else" do
      fmap (.brokerCount) (validateKafkaEnvSpec (processes 1)) `shouldBe` Right 1
      fmap (.brokerCount) (validateKafkaEnvSpec (processes 3)) `shouldBe` Right 3
      mapM_ (\count -> validateKafkaEnvSpec (processes count) `shouldSatisfy` isLeft) [0, 2, 4, 5]
    it "keeps the broker count to itself" do
      validateKafkaEnvSpec (defaultKafkaEnvSpec {brokerCount = 3}) `shouldSatisfy` isLeft
      validateKafkaEnvSpec (defaultKafkaEnvSpec {backend = ExternalBrokers, brokers = [BrokerAddress "10.0.0.1:9092"], lanes = 0, brokerCount = 3}) `shouldSatisfy` isLeft
    it "has no proxy lanes" do
      validateKafkaEnvSpec (defaultKafkaEnvSpec {backend = ApacheKafkaProcess, lanes = 1, brokerCount = 3}) `shouldBe` Left "the Apache Kafka process backend has no proxy lanes; set lanes to 0"
    it "takes Apache Kafka property names, and never the ones that place a broker" do
      validateKafkaEnvSpec ((processes 3) {brokerProps = Map.singleton "min.insync.replicas" "2"}) `shouldSatisfy` isRight
      validateKafkaEnvSpec (defaultKafkaEnvSpec {brokerProps = Map.singleton "min.insync.replicas" "2"}) `shouldSatisfy` isLeft
      mapM_
        (\key -> validateKafkaEnvSpec ((processes 3) {brokerProps = Map.singleton key "x"}) `shouldSatisfy` isLeft)
        ["listeners", "advertised.listeners", "log.dirs", "node.id", "process.roles", "controller.quorum.voters", "controller.listener.names", "inter.broker.listener.name", "listener.security.protocol.map", "Min.Insync.Replicas"]
    it "asks for a cluster from any backend the fixture starts" do
      let asked = requestCluster 3 defaultKafkaEnvSpec
      (asked.backend, asked.brokerCount, asked.lanes) `shouldBe` (ApacheKafkaProcess, 3, 0)
      validateKafkaEnvSpec asked `shouldSatisfy` isRight
      let external = defaultKafkaEnvSpec {backend = ExternalBrokers, brokers = [BrokerAddress "10.0.0.1:9092"], lanes = 0}
      requestCluster 3 external `shouldBe` external
    it "writes each node the whole quorum, its own listeners, and replication to every node" do
      let layouts = [NodeLayout index (41000 + index) (42000 + index) ("/work/node-" <> show index <> "/data") | index <- [0 .. 2]]
          second = Map.fromList (serverProperties layouts Map.empty (layouts !! 1))
      Map.lookup "node.id" second `shouldBe` Just "1"
      Map.lookup "process.roles" second `shouldBe` Just "broker,controller"
      Map.lookup "controller.quorum.voters" second `shouldBe` Just "0@127.0.0.1:42000,1@127.0.0.1:42001,2@127.0.0.1:42002"
      Map.lookup "listeners" second `shouldBe` Just "PLAINTEXT://127.0.0.1:41001,CONTROLLER://127.0.0.1:42001"
      Map.lookup "advertised.listeners" second `shouldBe` Just "PLAINTEXT://127.0.0.1:41001"
      Map.lookup "log.dirs" second `shouldBe` Just "/work/node-1/data"
      fmap (`Map.lookup` second) ["default.replication.factor", "offsets.topic.replication.factor", "transaction.state.log.replication.factor", "transaction.state.log.min.isr", "min.insync.replicas"]
        `shouldBe` fmap Just ["3", "3", "3", "2", "1"]
      Map.lookup "auto.create.topics.enable" second `shouldBe` Just "false"
    it "replicates nothing on a single node, and lets a run change what is not the fixture's" do
      let layout = NodeLayout 0 41000 42000 "/work/node-0/data"
          alone = Map.fromList (serverProperties [layout] (Map.fromList [("min.insync.replicas", "1"), ("num.partitions", "6"), ("node.id", "9")]) layout)
      fmap (`Map.lookup` alone) ["default.replication.factor", "offsets.topic.replication.factor", "transaction.state.log.replication.factor", "transaction.state.log.min.isr"]
        `shouldBe` fmap Just ["1", "1", "1", "1"]
      Map.lookup "num.partitions" alone `shouldBe` Just "6"
      Map.lookup "node.id" alone `shouldBe` Just "0"
      Map.lookup "controller.quorum.voters" alone `shouldBe` Just "0@127.0.0.1:42000"

  describe "partition leadership" do
    it "reads each partition's leader and replicas from cluster metadata, in partition order" do
      document <- eitherDecodeFileStrict' "test/fixtures/cluster-info.three-brokers.json" >>= either fail pure
      leadershipFromClusterInfo (TopicName "probe") document
        `shouldBe` [ PartitionLeadership (PartitionId 0) (Just 2) 0 [2, 0, 1] [],
                     PartitionLeadership (PartitionId 1) (Just 0) 0 [0, 1, 2] [],
                     PartitionLeadership (PartitionId 2) (Just 1) 0 [1, 2, 0] []
                   ]
      leadershipFromClusterInfo (TopicName "missing") document `shouldBe` []
      brokerIdsFromClusterInfo document `shouldBe` [0, 1, 2]
    it "reports a lost leader as none, and the replicas that are offline" do
      document <- eitherDecodeFileStrict' "test/fixtures/cluster-info.leader-lost.json" >>= either fail pure
      fmap (\item -> (item.leader, item.leaderEpoch, item.offlineReplicas)) (leadershipFromClusterInfo (TopicName "probe") document)
        `shouldBe` [(Just 0, 1, [2]), (Nothing, 1, [2]), (Just 1, 0, [2])]
      brokerIdsFromClusterInfo document `shouldBe` [0, 1]
    it "reads where each partition's log begins and ends, in partition order" do
      described <- eitherDecodeFileStrict' "test/fixtures/topic-describe.partitions.json" >>= either fail pure
      extentsFromTopicDescription described
        `shouldBe` [ PartitionExtent (PartitionId 0) 0 1102,
                     PartitionExtent (PartitionId 1) 0 1102,
                     PartitionExtent (PartitionId 2) 40 1104
                   ]
    it "leaves out a partition whose offsets the answer does not have" do
      let answer = toJSON [object ["partitions" .= [object ["partition" .= (1 :: Int), "leader" .= (0 :: Int)], object ["partition" .= (0 :: Int), "log_start_offset" .= (0 :: Int), "high_watermark" .= (7 :: Int)]]]]
      extentsFromTopicDescription answer `shouldBe` [PartitionExtent (PartitionId 0) 0 7]
      extentsFromTopicDescription (toJSON ([] :: [Int])) `shouldBe` []
    it "reads the broker that coordinates a group, and none where the answer names none" do
      described <- eitherDecodeFileStrict' "test/fixtures/group-describe.json" >>= either fail pure
      coordinatorFromGroupDescription described `shouldBe` Just 2
      coordinatorFromGroupDescription (toJSON [object ["group_name" .= ("probe" :: Text), "coordinator_node" .= (-1 :: Int)]]) `shouldBe` Nothing
      coordinatorFromGroupDescription (toJSON ([] :: [Value])) `shouldBe` Nothing
    it "reads the broker that coordinates a transactional identifier, and none for one it does not list" do
      listed <- eitherDecodeFileStrict' "test/fixtures/txn-list.json" >>= either fail pure
      coordinatorFromTransactionList "probe-mover" listed `shouldBe` Just 0
      coordinatorFromTransactionList "probe-other" listed `shouldBe` Just 1
      coordinatorFromTransactionList "probe" listed `shouldBe` Nothing
    it "finds a broker by the identifier a leader lookup returned" do
      let env = (directEnv []) {nodes = [BrokerNode index (BrokerAddress "127.0.0.1:1") idle | index <- [0 .. 2]]}
          idle = BrokerControl (pure ()) (pure ()) (pure ()) (pure True) (pure "1:1")
      fmap (.nodeId) (nodeAt env 2) `shouldBe` Right 2
      either Just (const Nothing) (nodeAt env 3) `shouldBe` Just (BrokerNodesUnavailable 4 3)
      fmap length (requireNodes env 3) `shouldBe` Right 3
      either (Just . unavailableReason) (const Nothing) (requireNodes (directEnv []) 3) `shouldBe` Just "broker-nodes-unavailable"

  describe "topic readback" do
    it "reads what rpk prints for records with and without keys, values and headers" do
      printed <- ByteString.readFile "test/fixtures/readback.records.txt"
      -- Printed in fetch order; returned by partition and offset.
      parseLogRecords printed
        `shouldBe` Right
          [ LogRecord (PartitionId 0) 0 "k1" "v1" [("", "")],
            LogRecord (PartitionId 0) 2 "k-tombstone" "" [],
            LogRecord (PartitionId 1) 0 "kh" "vh" [("a", "2"), ("b", "x")],
            LogRecord (PartitionId 1) 1 "" "v-empty-key" []
          ]
    it "reads an empty topic as no records" do
      parseLogRecords "" `shouldBe` Right []
    it "keeps every byte value of a key" do
      fmap (fmap (.key)) (parseLogRecords "0 0 00ff0a20 61 0\n") `shouldBe` Right [ByteString.pack [0, 255, 10, 32]]
    it "refuses a line that is not a record, naming it" do
      -- rpk reports a partial failure on standard output with exit status 0.
      parseLogRecords "0 0 6b 76 0\n(partial ListOffsets to broker 127.0.0.1:9 (1) failure\n" `shouldSatisfy` either (Text.isPrefixOf "line 2 is not a record") (const False)
      parseLogRecords "0 0 6b 7 0\n" `shouldSatisfy` either (const True) (const False)
      parseLogRecords "0 0 6b 76 2 61=32\n" `shouldSatisfy` either (const True) (const False)
      parseLogRecords "0 -1 6b 76 0\n" `shouldSatisfy` either (const True) (const False)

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

  describe "listener probe" do
    it "asks the question every Kafka client asks first" do
      -- Size 23, then ApiVersions (key 18) version 0, the correlation
      -- identifier, and the client's name with its length.
      ByteString.unpack (apiVersionsRequest 0x01020304)
        `shouldBe` ([0, 0, 0, 23, 0, 18, 0, 0, 1, 2, 3, 4, 0, 13] <> ByteString.unpack "kenshou-probe")
    it "times one whole answer and counts its bytes" do
      withListener (answering 300) \address _ ->
        probeListener address 2000 >>= \case
          Answered millis bytes -> do
            bytes `shouldBe` 308
            millis `shouldSatisfy` (< 2000)
          other -> expectationFailure ("expected an answer, got " <> show other)
    it "says silent when the listener keeps the connection and sends nothing" do
      withListener (\connection -> void (Socket.recv connection 4096) >> threadDelay 5000000) \address _ ->
        probeListener address 300 `shouldReturn` Silent
    it "says hung up when the listener closes before a whole answer" do
      withListener (\connection -> void (Socket.recv connection 4096) >> Socket.sendAll connection (ByteString.pack [0, 0, 1, 0, 9, 9])) \address _ ->
        probeListener address 2000 `shouldReturn` HungUp
    it "says garbled when the answer is to another question" do
      withListener (\connection -> void (Socket.recv connection 4096) >> Socket.sendAll connection (ByteString.pack [0, 0, 0, 6, 9, 9, 9, 9, 0, 0])) \address _ ->
        probeListener address 2000 `shouldReturn` Garbled
    it "says refused when nothing listens at the address" do
      port <- bracket (listening 0) close socketPort
      probeListener (BrokerAddress ("127.0.0.1:" <> Text.pack (show port))) 2000 >>= \case
        Refused _ -> pure ()
        other -> expectationFailure ("expected a refusal, got " <> show other)
    it "sees each fault of a proxy in front of the listener" do
      withListener (answering 300) \_ port ->
        withTcpProxy (pure ("127.0.0.1", port)) \proxy -> do
          let through = probeListener (BrokerAddress ("127.0.0.1:" <> Text.pack (show (proxyPort proxy))))
              answeredAfter = \case
                Answered millis _ -> Just millis
                _ -> Nothing
          (answeredAfter <$> through 2000) >>= (`shouldSatisfy` maybe False (< 150))
          setProxyMode proxy (Latency 150)
          -- The question waits once on its way in, the answer once on its way out.
          (answeredAfter <$> through 3000) >>= (`shouldSatisfy` maybe False (>= 300))
          setProxyMode proxy Blackhole
          through 300 `shouldReturn` Silent
          setProxyMode proxy Stall
          through 300 `shouldReturn` Silent
          setProxyMode proxy RefuseNew
          through 2000 `shouldReturn` HungUp
          setProxyMode proxy Forward
          (answeredAfter <$> through 2000) >>= (`shouldSatisfy` maybe False (< 150))
    it "probes the first broker of a lane, and names a lane that is not there" do
      withListener (answering 16) \address _ -> do
        let env = KafkaEnv RedpandaContainer (BrokerLane [address] Nothing :| []) "kenshou-test" Nothing "test" "/nonexistent" [] []
        probeLane env 0 2000 >>= \case
          Right (Answered _ bytes) -> bytes `shouldBe` 24
          other -> expectationFailure ("expected an answer, got " <> show (either (const "unavailable") show other))
        (either Just (const Nothing) <$> probeLane env 1 2000) `shouldReturn` Just (LanesUnavailable 1 1)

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
directEnv admin = KafkaEnv RedpandaContainer (BrokerLane [BrokerAddress "127.0.0.1:40001"] Nothing :| []) "kenshou-test" Nothing "test" "/nonexistent" admin []

isLeft :: Either a b -> Bool
isLeft (Left _) = True
isLeft _ = False

isRight :: Either a b -> Bool
isRight (Right _) = True
isRight _ = False

-- | A listener on a free local port that handles each connection with the
-- given action and then closes it.
withListener :: (Socket -> IO ()) -> (BrokerAddress -> PortNumber -> IO value) -> IO value
withListener handle action = bracket (listening 5) close \server -> do
  port <- socketPort server
  acceptor <- forkIO . forever $ do
    (connection, _) <- accept server
    void . forkIO $ void (try @SomeException (handle connection)) `finally` close connection
  action (BrokerAddress ("127.0.0.1:" <> Text.pack (show port))) port `finally` killThread acceptor

-- | A socket bound to a free local port, listening when the backlog is not
-- zero.
listening :: Int -> IO Socket
listening backlog = do
  server <- socket AF_INET Stream defaultProtocol
  bind server (SockAddrInet 0 (tupleToHostAddress (127, 0, 0, 1)))
  unless (backlog == 0) (listen server backlog)
  pure server

-- | Read a request and answer with a response of this many bytes after the
-- correlation identifier, which is the request's.
answering :: Int -> Socket -> IO ()
answering size connection = do
  request <- Socket.recv connection 4096
  let correlation = ByteString.take 4 (ByteString.drop 8 request)
      total = size + 4
      prefix = ByteString.pack [fromIntegral (total `div` 16777216), fromIntegral (total `div` 65536 `mod` 256), fromIntegral (total `div` 256 `mod` 256), fromIntegral (total `mod` 256)]
  Socket.sendAll connection (prefix <> correlation <> ByteString.replicate size 0)
  -- The probe closes first; wait for that, so the answer is not cut short.
  void (Socket.recv connection 1)
