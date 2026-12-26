module Kenshou.Env.Kafka
  ( kafkaProvider,
    BrokerBackend (..),
    BrokerControlHooks (..),
    KafkaEnvSpec (..),
    kafkaEnvSpecFromValue,
    kafkaEnvSpecFromRunSpec,
    BrokerAddress (..),
    TopicName (..),
    ConsumerGroupId (..),
    PartitionId (..),
    BrokerLane (..),
    BrokerControl (..),
    BrokerNode (..),
    KafkaEnv (..),
    withKafkaEnv,
    kafkaHomeVariable,
    remainingRunResources,
    TopicSpec (..),
    topicName,
    groupName,
    createTopics,
    PartitionOffsets (..),
    GroupMember (..),
    GroupSnapshot (..),
    describeGroup,
    awaitGroup,
    deleteRunTopics,
    deleteRunGroups,
    adminAddresses,
    PartitionLeadership (..),
    describeLeadership,
    partitionLeader,
    awaitLeader,
    liveBrokerIds,
    groupCoordinator,
    transactionCoordinator,
    PartitionExtent (..),
    topicExtents,
    LogRecord (..),
    ReadIsolation (..),
    readTopic,
    readTopicWithin,
    ListenerAnswer (..),
    probeListener,
    probeLane,
    KafkaEnvUnavailable (..),
    unavailableReason,
    requestLanes,
    requestCluster,
    laneAt,
    laneProxy,
    requireControl,
    nodeAt,
    requireNodes,
    groupLag,
    topicLag,
  )
where

import Control.Exception (IOException, bracket, try)
import Control.Monad (forM, forM_, unless, when)
import Data.Aeson (Value (..), object, (.=))
import Data.List (isPrefixOf)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Kenshou.Core.Context (RunContext (..), SummarySection (..), putSummary)
import Kenshou.Core.Resource (CellBinding (..), ProvisionedResource (..), ResourceProvider (..))
import Kenshou.Core.Resource.Types (legacyKafkaName)
import Kenshou.Env.Kafka.Access
import Kenshou.Env.Kafka.Admin
import Kenshou.Env.Kafka.ApacheKafkaProcess (kafkaHomeVariable, ownedProcesses, recordedProcesses, withApacheKafkaProcesses)
import Kenshou.Env.Kafka.External (withExternalBrokers)
import Kenshou.Env.Kafka.Naming (groupName, runPrefix, topicName)
import Kenshou.Env.Kafka.Probe (ListenerAnswer (..), probeLane, probeListener)
import Kenshou.Env.Kafka.Readback (LogRecord (..), ReadIsolation (..), readTopic, readTopicWithin)
import Kenshou.Env.Kafka.RedpandaContainer (withRedpandaContainer)
import Kenshou.Env.Kafka.Spec
import Kenshou.Env.Kafka.Types
import System.Directory (createDirectory, doesDirectoryExist, doesFileExist, findExecutable, getTemporaryDirectory, listDirectory, removePathForcibly)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.Posix.Process (getProcessID)
import System.Posix.Signals (nullSignal, sigKILL, signalProcess)
import System.Process (readProcessWithExitCode)
import Text.Read (readMaybe)

withKafkaEnv :: RunContext -> KafkaEnvSpec -> (KafkaEnv -> IO a) -> IO a
withKafkaEnv context rawSpec action = do
  spec <- either (ioError . userError . Text.unpack) pure (validateKafkaEnvSpec rawSpec)
  temporary <- getTemporaryDirectory
  sweepStale temporary
  let prefix = runPrefix context.runId
      workDir = temporary </> ("kenshou-kafka-" <> Text.unpack (Text.drop 8 prefix))
      run env = do
        putSummary context Measurements "kafka" $
          object
            [ "backend" .= backendName env.backend,
              "brokerVersion" .= env.brokerVersion,
              "brokers" .= length env.nodes,
              "lanes" .= length env.lanes,
              "brokerProps" .= spec.brokerProps
            ]
        action env
  bracket
    ( do
        createDirectory workDir
        writeFile (workDir </> "rpk.yaml") ""
        pid <- getProcessID
        writeFile (workDir </> "harness.pid") (show pid)
        when spec.keepData (writeFile (workDir </> "keep-data") "")
        pure ()
    )
    (\_ -> if spec.keepData then pure () else removePathForcibly workDir)
    ( \_ -> case spec.backend of
        RedpandaContainer -> withRedpandaContainer context spec workDir prefix run
        ApacheKafkaProcess -> withApacheKafkaProcesses context spec workDir prefix run
        ExternalBrokers -> withExternalBrokers context spec workDir prefix run
    )

-- | What the broker fixture of this run still holds after 'withKafkaEnv' has
-- returned: its work directory, a broker container it started, or a broker
-- process started from that directory. The list is empty after a clean exit,
-- so a scenario can assert that it left nothing behind. A run that asked to
-- keep its data keeps its directory and container on purpose.
--
-- Only this run's own names are looked up. Nothing is stopped or removed.
remainingRunResources :: RunContext -> IO [Text]
remainingRunResources context = do
  temporary <- getTemporaryDirectory
  let suffix = Text.unpack (Text.drop 8 (runPrefix context.runId))
      workDir = temporary </> ("kenshou-kafka-" <> suffix)
      container = "kenshou-rp-" <> suffix
  directory <- doesDirectoryExist workDir
  containers <- forM ["container", "docker"] \runtime -> do
    installed <- findExecutable runtime
    case installed of
      Nothing -> pure []
      Just _ -> do
        (code, _, _) <- readProcessWithExitCode runtime ["inspect", container] ""
        pure [Text.pack (runtime <> ":" <> container) | code == ExitSuccess]
  processes <- ownedProcesses workDir
  pure ([Text.pack ("directory:" <> workDir) | directory] <> concat containers <> [Text.pack ("process:" <> show pid) | pid <- processes])

backendName :: BrokerBackend -> Text
backendName RedpandaContainer = "redpanda-container"
backendName ApacheKafkaProcess = "apache-kafka-process"
backendName ExternalBrokers = "external"

sweepStale :: FilePath -> IO ()
sweepStale temporary = do
  entries <- listDirectory temporary
  forM_ (filter ("kenshou-kafka-" `isPrefixOf`) entries) \entry -> do
    let directory = temporary </> entry
        pidFile = directory </> "harness.pid"
    marked <- doesFileExist pidFile
    retained <- doesFileExist (directory </> "keep-data")
    when (marked && not retained) do
      pidText <- readFile pidFile
      let pid = readMaybe @Int pidText
      alive <- maybe (pure False) processAlive pid
      unless alive do
        runtimeFile <- doesFileExist (directory </> "container-runtime")
        nameFile <- doesFileExist (directory </> "container-name")
        when (runtimeFile && nameFile) do
          runtime <- readFile (directory </> "container-runtime")
          name <- readFile (directory </> "container-name")
          when ("kenshou-rp-" `isPrefixOf` name && runtime `elem` ["container", "docker"]) do
            _ <- readProcessWithExitCode runtime ["stop", name] ""
            _ <- readProcessWithExitCode runtime [if runtime == "container" then "delete" else "rm", name] ""
            pure ()
        -- Brokers a dead run started as processes: the ones it recorded that
        -- still run from this very directory. A recorded number alone is not
        -- enough, because the system may have given it to another process.
        recorded <- recordedProcesses directory
        owned <- ownedProcesses directory
        forM_ (filter (`elem` owned) recorded) \broker ->
          try @IOException (signalProcess sigKILL (fromIntegral broker))
        removePathForcibly directory

processAlive :: Int -> IO Bool
processAlive pid = do
  result <- try @IOException (signalProcess nullSignal (fromIntegral pid))
  pure case result of Right () -> True; Left _ -> False

-- The scenario fixture owns broker fault hooks and process lifetime. Register its
-- configuration so the kernel can validate requirements, carry it to workers,
-- and bind existing external-broker cells through the named-resource protocol.
kafkaProvider :: ResourceProvider
kafkaProvider =
  ResourceProvider
    { name = legacyKafkaName,
      summary = "Private or cell-provided Kafka broker configuration",
      normalize = \value -> kafkaEnvSpecFromValue value >> pure (fromMaybe Null value),
      withLocal = \_ value action -> action (ProvisionedResource value value),
      cell = Just (CellBinding "kafka" (Just (object ["wipe" .= True])))
    }
