module Kenshou.Env.Kafka.Admin
  ( TopicSpec (..),
    PartitionOffsets (..),
    GroupMember (..),
    GroupSnapshot (..),
    createTopics,
    describeGroup,
    awaitGroup,
    deleteRunTopics,
    deleteRunGroups,
    runRpk,
    adminAddresses,
    PartitionLeadership (..),
    describeLeadership,
    partitionLeader,
    awaitLeader,
    liveBrokerIds,
    leadershipFromClusterInfo,
    brokerIdsFromClusterInfo,
    groupCoordinator,
    transactionCoordinator,
    coordinatorFromGroupDescription,
    coordinatorFromTransactionList,
    PartitionExtent (..),
    topicExtents,
    extentsFromTopicDescription,
  )
where

import Control.Applicative ((<|>))
import Control.Concurrent (threadDelay)
import Control.Exception (IOException, try)
import Control.Monad (forM, forM_)
import Data.Aeson (Value (..), decodeStrict')
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString.Char8 qualified as ByteString
import Data.Int (Int64)
import Data.List (intercalate, sortOn)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe, mapMaybe)
import Data.Scientific (toBoundedInteger)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Vector qualified as Vector
import Kenshou.Env.Kafka.Identifiers (BrokerAddress (..), ConsumerGroupId (..), PartitionId (..), TopicName (..))
import Kenshou.Env.Kafka.Naming (topicName)
import Kenshou.Env.Kafka.Spec (BrokerBackend (..))
import Kenshou.Env.Kafka.Types (BrokerLane (..), KafkaEnv (..))
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.Process (readProcessWithExitCode)

data TopicSpec = TopicSpec {name :: Text, partitions :: Int, config :: Map Text Text}
  deriving stock (Eq, Show)

data PartitionOffsets = PartitionOffsets
  { topic :: TopicName,
    partition :: PartitionId,
    committed :: Maybe Int64,
    logEnd :: Int64,
    lag :: Maybe Int64
  }
  deriving stock (Eq, Show)

data GroupMember = GroupMember {memberId :: Text, clientId :: Text, host :: Text}
  deriving stock (Eq, Show)

data GroupSnapshot = GroupSnapshot
  { group :: ConsumerGroupId,
    state :: Text,
    members :: [GroupMember],
    offsets :: [PartitionOffsets]
  }
  deriving stock (Eq, Show)

-- | The fixture's administration address list: the unproxied control
-- listener when the backend has one, otherwise the first lane.
adminAddresses :: KafkaEnv -> [BrokerAddress]
adminAddresses env
  | null env.adminBrokers = case env.lanes of lane :| _ -> lane.laneBrokers
  | otherwise = env.adminBrokers

-- | Run @rpk@ against the administration addresses. All of them are given as
-- seeds, so a request is still answered while one broker of a cluster is down.
runRpk :: KafkaEnv -> [String] -> IO String
runRpk env args = do
  let address = case adminAddresses env of
        [] -> error "Kafka environment has no broker"
        addresses -> intercalate "," [Text.unpack value | BrokerAddress value <- addresses]
      configPath = env.workDir </> "rpk.yaml"
  (code, output, errorOutput) <- readProcessWithExitCode "rpk" (["--config", configPath, "-X", "brokers=" <> address] <> args) ""
  case code of
    ExitSuccess -> pure output
    ExitFailure _ -> ioError (userError ("rpk " <> unwords args <> ": " <> errorOutput))

-- | Create the run's topics. Each is replicated to every broker the fixture
-- started, so a topic on a three-broker cluster has three replicas and one on
-- a single broker has one. A scenario sets @min.insync.replicas@ and the like
-- through 'TopicSpec.config'.
createTopics :: KafkaEnv -> [TopicSpec] -> IO [TopicName]
createTopics env specs = forM specs \spec -> do
  let topic@(TopicName fullName) = topicName env spec.name
      replicas = max 1 (length env.nodes)
      topicConfig = if env.backend == RedpandaContainer then Map.insertWith (\_ configured -> configured) "write.caching" "false" spec.config else spec.config
      configArgs = concat [["-c", Text.unpack key <> "=" <> Text.unpack value] | (key, value) <- Map.toAscList topicConfig]
  if spec.partitions < 1 || spec.partitions > 64
    then ioError (userError "Kafka topic partitions must be between 1 and 64")
    else runRpk env (["topic", "create", Text.unpack fullName, "-p", show spec.partitions, "-r", show replicas] <> configArgs) >> pure topic

describeGroup :: KafkaEnv -> ConsumerGroupId -> IO GroupSnapshot
describeGroup env group@(ConsumerGroupId name) = do
  output <- runRpk env ["group", "describe", Text.unpack name, "--format", "json"]
  case decodeStrict' (ByteString.pack output) of
    Nothing -> ioError (userError "rpk group describe returned invalid JSON")
    Just value -> pure (snapshot group value)

awaitGroup :: KafkaEnv -> ConsumerGroupId -> Int -> (GroupSnapshot -> Bool) -> IO (Either GroupSnapshot GroupSnapshot)
awaitGroup env group seconds predicate = do
  initial <- describeGroup env group
  loop (seconds * 5) initial
  where
    loop 0 previous = pure (Left previous)
    loop remaining previous
      | predicate previous = pure (Right previous)
      | otherwise = do
          threadDelay 200000
          current <- describeGroup env group
          loop (remaining - 1) current

-- | The broker that coordinates a consumer group right now, as the cluster
-- answers it; 'Nothing' when the answer names none. A group nobody has
-- joined has one too: the broker that would coordinate it. The question
-- fails, as 'describeGroup' does, while the cluster cannot answer it.
groupCoordinator :: KafkaEnv -> ConsumerGroupId -> IO (Maybe Int)
groupCoordinator env (ConsumerGroupId name) = do
  output <- runRpk env ["group", "describe", Text.unpack name, "--format", "json"]
  case decodeStrict' (ByteString.pack output) of
    Nothing -> ioError (userError "rpk group describe returned invalid JSON")
    Just value -> pure (coordinatorFromGroupDescription value)

-- | Read a group's coordinator out of @rpk group describe --format json@.
coordinatorFromGroupDescription :: Value -> Maybe Int
coordinatorFromGroupDescription value = brokerIdentifier "coordinator_node" case arrayMembers value of
  item : _ -> item
  [] -> value

-- | The broker that coordinates the transactions of a transactional
-- identifier right now; 'Nothing' while the cluster knows no producer with
-- that identifier. The question fails while a broker cannot be asked.
transactionCoordinator :: KafkaEnv -> Text -> IO (Maybe Int)
transactionCoordinator env identifier = do
  output <- runRpk env ["cluster", "txn", "list", "--format", "json"]
  case decodeStrict' (ByteString.pack output) of
    Nothing -> ioError (userError "rpk cluster txn list returned invalid JSON")
    Just value -> pure (coordinatorFromTransactionList identifier value)

-- | Read one identifier's coordinator out of @rpk cluster txn list --format json@.
coordinatorFromTransactionList :: Text -> Value -> Maybe Int
coordinatorFromTransactionList wanted value =
  listToMaybe [found | item <- arrayMembers value, fieldText "transaction_id" item == Just wanted, Just found <- [brokerIdentifier "broker" item]]

brokerIdentifier :: Text -> Value -> Maybe Int
brokerIdentifier key item = case numberMaybe key item of
  Just found | found >= 0 -> Just (fromIntegral found)
  _ -> Nothing

deleteRunTopics :: KafkaEnv -> IO Int
deleteRunTopics env = do
  output <- runRpk env ["topic", "list", "--format", "json"]
  names <- decodeNames "name" output
  let owned = filter (Text.isPrefixOf (env.prefix <> "-")) names
  forM_ owned \name -> do
    _ <- runRpk env ["topic", "delete", Text.unpack name]
    pure ()
  pure (length owned)

deleteRunGroups :: KafkaEnv -> IO Int
deleteRunGroups env = do
  output <- runRpk env ["group", "list", "--format", "json"]
  names <- decodeNames "group" output
  let owned = filter (Text.isPrefixOf (env.prefix <> "-")) names
  forM_ owned \name -> do
    _ <- runRpk env ["group", "delete", Text.unpack name]
    pure ()
  pure (length owned)

-- | Where one partition's replicas are, as the cluster's metadata reports it.
data PartitionLeadership = PartitionLeadership
  { partition :: PartitionId,
    -- | The identifier of the leading broker; 'Nothing' while the partition
    -- has no leader.
    leader :: Maybe Int,
    leaderEpoch :: Int,
    replicas :: [Int],
    offlineReplicas :: [Int]
  }
  deriving stock (Eq, Show)

-- | The leadership of every partition of a topic, in partition order. It is
-- read from cluster metadata alone, which a cluster with one broker down
-- still answers; an offsets request would fail until the dead leader is
-- replaced. A topic the cluster does not know has no partitions.
describeLeadership :: KafkaEnv -> TopicName -> IO [PartitionLeadership]
describeLeadership env topic = leadershipFromClusterInfo topic <$> clusterInfo env

partitionLeader :: KafkaEnv -> TopicName -> PartitionId -> IO (Maybe Int)
partitionLeader env topic wanted = do
  leadership <- describeLeadership env topic
  pure case [item.leader | item <- leadership, item.partition == wanted] of
    found : _ -> found
    [] -> Nothing

-- | Wait up to the given number of seconds for a partition to have a leader
-- the predicate accepts. 'Left' carries the last leader seen. Metadata that
-- cannot be read during a fault counts as no leader, not as an error.
awaitLeader :: KafkaEnv -> TopicName -> PartitionId -> Int -> (Int -> Bool) -> IO (Either (Maybe Int) Int)
awaitLeader env topic wanted seconds accepted = loop (seconds * 5) Nothing
  where
    loop :: Int -> Maybe Int -> IO (Either (Maybe Int) Int)
    loop remaining previous = do
      current <- either (const previous) id <$> tryIO (partitionLeader env topic wanted)
      case current of
        Just found | accepted found -> pure (Right found)
        _ | remaining <= 0 -> pure (Left current)
        _ -> threadDelay 200000 >> loop (remaining - 1) current
    tryIO :: IO a -> IO (Either IOException a)
    tryIO = try

-- | Where one partition's log begins and ends, as its leader tells it. The
-- high watermark is the offset the next record would get, so a partition
-- that was never trimmed holds as many records as its high watermark says.
data PartitionExtent = PartitionExtent
  { partition :: PartitionId,
    logStart :: Int64,
    highWatermark :: Int64
  }
  deriving stock (Eq, Show)

-- | The extent of every partition of a topic, in partition order. A scenario
-- can so count what a topic holds without reading it. The answer needs the
-- leader of every partition, so the call fails while one is away; and it
-- counts the control records that end transactions, as offsets do.
topicExtents :: KafkaEnv -> TopicName -> IO [PartitionExtent]
topicExtents env (TopicName topic) = do
  output <- runRpk env ["topic", "describe", Text.unpack topic, "--print-partitions", "--format", "json"]
  case decodeStrict' (ByteString.pack output) of
    Nothing -> ioError (userError "rpk topic describe returned invalid JSON")
    Just document -> case extentsFromTopicDescription document of
      [] -> ioError (userError ("rpk topic describe " <> Text.unpack topic <> " named no partition with offsets"))
      extents -> pure extents

-- | Read the partitions out of @rpk topic describe --print-partitions --format
-- json@. A partition whose offsets the answer leaves out is left out.
extentsFromTopicDescription :: Value -> [PartitionExtent]
extentsFromTopicDescription document =
  sortOn
    (.partition)
    [ PartitionExtent (PartitionId (fromIntegral number)) start end
    | described <- arrayMembers document,
      item <- members "partitions" described,
      Just number <- [numberMaybe "partition" item],
      Just start <- [numberMaybe "log_start_offset" item],
      Just end <- [numberMaybe "high_watermark" item]
    ]

-- | The identifiers of the brokers registered with the cluster right now.
liveBrokerIds :: KafkaEnv -> IO [Int]
liveBrokerIds env = brokerIdsFromClusterInfo <$> clusterInfo env

clusterInfo :: KafkaEnv -> IO Value
clusterInfo env = do
  output <- runRpk env ["cluster", "info", "--print-detailed-topics", "--format", "json"]
  maybe (ioError (userError "rpk cluster info returned invalid JSON")) pure (decodeStrict' (ByteString.pack output))

-- | Read one topic's leadership out of @rpk cluster info --print-detailed-topics
-- --format json@.
leadershipFromClusterInfo :: TopicName -> Value -> [PartitionLeadership]
leadershipFromClusterInfo (TopicName wanted) document =
  sortOn
    (.partition)
    [ PartitionLeadership
        { partition = PartitionId (integer "partition" item),
          leader = case numberMaybe "leader" item of Just found | found >= 0 -> Just (fromIntegral found); _ -> Nothing,
          leaderEpoch = integer "leader_epoch" item,
          replicas = integers "replicas" item,
          offlineReplicas = integers "offline_replicas" item
        }
    | topic <- members "topics" document,
      fieldText "name" topic == Just wanted,
      item <- members "partitions" topic
    ]
  where
    integer key item = maybe 0 fromIntegral (numberMaybe key item)

brokerIdsFromClusterInfo :: Value -> [Int]
brokerIdsFromClusterInfo document = [fromIntegral identifier | broker <- members "brokers" document, Just identifier <- [numberMaybe "id" broker]]

members :: Text -> Value -> [Value]
members key value = case field key value of
  Just (Array values) -> Vector.toList values
  _ -> []

integers :: Text -> Value -> [Int]
integers key value = [fromIntegral number | Number scientific <- members key value, Just number <- [toBoundedInteger scientific :: Maybe Int64]]

decodeNames :: Text -> String -> IO [Text]
decodeNames key output = case decodeStrict' (ByteString.pack output) of
  Nothing -> ioError (userError "rpk list returned invalid JSON")
  Just value -> pure (mapMaybe (fieldText key) (arrayMembers value))

snapshot :: ConsumerGroupId -> Value -> GroupSnapshot
snapshot group value = GroupSnapshot group (maybe "unknown" id (fieldText "state" detail)) memberValues offsetValues
  where
    detail = case arrayMembers value of item : _ -> item; [] -> value
    memberValues = [GroupMember (text "member_id" item) (text "client_id" item) (text "host" item) | item <- arrayMembers =<< maybe [] pure (field "members_details" detail)]
    offsetValues =
      [ PartitionOffsets (TopicName (text "topic" item)) (PartitionId (fromIntegral (number "partition" item))) (numberMaybe "current_offset" item) (number "log_end_offset" item) (numberMaybe "lag" item)
      | item <- arrayMembers =<< maybe [] pure (field "partitions" detail)
      ]
    text key item = maybe "" id (fieldText key item)
    number key item = maybe 0 id (numberMaybe key item)

arrayMembers :: Value -> [Value]
arrayMembers (Array values) = Vector.toList values
arrayMembers (Object value) = maybe [] arrayMembers (KeyMap.lookup "topics" value <|> KeyMap.lookup "groups" value)
arrayMembers _ = []

field :: Text -> Value -> Maybe Value
field key (Object value) = KeyMap.lookup (Key.fromText key) value
field _ _ = Nothing

fieldText :: Text -> Value -> Maybe Text
fieldText key value = field key value >>= \case String text -> Just text; _ -> Nothing

numberMaybe :: Text -> Value -> Maybe Int64
numberMaybe key value =
  field key value >>= \case
    Number number -> toBoundedInteger number
    _ -> Nothing
