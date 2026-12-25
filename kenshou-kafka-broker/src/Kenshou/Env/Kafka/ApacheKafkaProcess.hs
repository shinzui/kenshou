-- | The Apache Kafka process backend: one or three brokers that belong to one
-- run, each a combined broker and controller process.
--
-- The run owns every process through the handle it got when it started the
-- process. Nothing here finds a process by name. A broker is stopped, killed
-- and started again through its own handle, which is what a scenario needs to
-- move the leader of a partition.
module Kenshou.Env.Kafka.ApacheKafkaProcess
  ( withApacheKafkaProcesses,
    kafkaHomeVariable,
    NodeLayout (..),
    serverProperties,
    ownedProcesses,
    recordedProcesses,
  )
where

import Control.Concurrent (threadDelay)
import Control.Exception (Exception, IOException, bracket, mask_, throwIO, try)
import Control.Monad (forM, forM_, unless, void, when)
import Data.Aeson (decodeStrict')
import Data.ByteString.Char8 qualified as ByteString
import Data.Char (isSpace)
import Data.IORef (IORef, modifyIORef', newIORef, readIORef, writeIORef)
import Data.List (intercalate, isInfixOf, isPrefixOf, sort)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isNothing)
import Data.Text (Text)
import Data.Text qualified as Text
import Kenshou.Core.Context (InfrastructureError (..), RunContext (..))
import Kenshou.Env.Kafka.Admin (brokerIdsFromClusterInfo)
import Kenshou.Env.Kafka.Port (freePort, loopbackAddress)
import Kenshou.Env.Kafka.Spec (BrokerBackend (..), KafkaEnvSpec (..))
import Kenshou.Env.Kafka.Types
import System.Directory (copyFile, createDirectoryIfMissing, doesDirectoryExist, doesFileExist, findExecutable, listDirectory, removePathForcibly)
import System.Environment (getEnvironment, lookupEnv)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO (IOMode (AppendMode), openFile)
import System.Posix.Signals (Signal, sigKILL, signalProcess, signalProcessGroup)
import System.Process (ProcessHandle, StdStream (..), createProcess, getPid, getProcessExitCode, proc, readCreateProcessWithExitCode, readProcessWithExitCode, terminateProcess, waitForProcess)
import System.Process qualified as Process
import Text.Read (readMaybe)

-- | The environment variable that names the Apache Kafka distribution: the
-- directory that holds @bin/kafka-storage.sh@ and @bin/kafka-server-start.sh@.
kafkaHomeVariable :: String
kafkaHomeVariable = "KENSHOU_KAFKA_HOME"

-- | Where one broker listens and keeps its log.
data NodeLayout = NodeLayout
  { nodeId :: Int,
    clientPort :: Int,
    controllerPort :: Int,
    dataDirectory :: FilePath
  }
  deriving stock (Eq, Show)

-- | The @server.properties@ of one node of a cluster, in key order.
--
-- Listeners, node identity, the controller quorum and the log directory are
-- the fixture's and cannot be overridden. Everything else starts from defaults
-- that suit a disposable cluster (every topic and internal topic replicated to
-- all nodes, no topic auto-creation, no rebalance delay) and gives way to the
-- run's own broker properties.
serverProperties :: [NodeLayout] -> Map Text Text -> NodeLayout -> [(Text, Text)]
serverProperties cluster overrides node = Map.toAscList (fixed <> overrides <> defaults)
  where
    count = Text.pack (show (length cluster))
    quorum = Text.pack (show (min 2 (length cluster)))
    number = Text.pack . show
    fixed =
      Map.fromList
        [ ("process.roles", "broker,controller"),
          ("node.id", number node.nodeId),
          ("controller.quorum.voters", Text.intercalate "," [number member.nodeId <> "@" <> loopbackAddress member.controllerPort | member <- cluster]),
          ("listeners", "PLAINTEXT://" <> loopbackAddress node.clientPort <> ",CONTROLLER://" <> loopbackAddress node.controllerPort),
          ("advertised.listeners", "PLAINTEXT://" <> loopbackAddress node.clientPort),
          ("controller.listener.names", "CONTROLLER"),
          ("inter.broker.listener.name", "PLAINTEXT"),
          ("listener.security.protocol.map", "CONTROLLER:PLAINTEXT,PLAINTEXT:PLAINTEXT"),
          ("log.dirs", Text.pack node.dataDirectory)
        ]
    defaults =
      Map.fromList
        [ ("num.partitions", "1"),
          ("default.replication.factor", count),
          ("min.insync.replicas", "1"),
          ("offsets.topic.replication.factor", count),
          ("offsets.topic.num.partitions", "8"),
          ("transaction.state.log.replication.factor", count),
          ("transaction.state.log.min.isr", quorum),
          ("transaction.state.log.num.partitions", "8"),
          ("share.coordinator.state.topic.replication.factor", count),
          ("share.coordinator.state.topic.min.isr", quorum),
          ("group.initial.rebalance.delay.ms", "0"),
          ("auto.create.topics.enable", "false")
        ]

data Node = Node
  { layout :: NodeLayout,
    directory :: FilePath,
    process :: IORef (Maybe ProcessHandle),
    starts :: IORef Int,
    lastPid :: IORef (Maybe Int)
  }

-- | A cluster that did not come up. The flag says whether a port the fixture
-- had chosen was taken before the broker bound it, which is worth another
-- attempt with new ports.
data StartFailure = StartFailure Bool Text
  deriving stock (Show)

instance Exception StartFailure

withApacheKafkaProcesses :: RunContext -> KafkaEnvSpec -> FilePath -> Text -> (KafkaEnv -> IO a) -> IO a
withApacheKafkaProcesses context spec workDir prefix action = do
  home <- requireDistribution
  version <- distributionVersion home workDir
  attempt home version (3 :: Int)
  where
    attempt home version retries = do
      layouts <- forM [0 .. spec.brokerCount - 1] \index -> do
        client <- freePort
        controller <- freePort
        pure NodeLayout {nodeId = index, clientPort = client, controllerPort = controller, dataDirectory = nodeDirectory workDir index </> "data"}
      cluster <- firstWord <$> runTool home workDir "kafka-storage.sh" ["random-uuid"]
      nodes <- forM layouts \layout -> do
        let directory = nodeDirectory workDir layout.nodeId
        createDirectoryIfMissing True (directory </> "logs")
        writeFile (directory </> "server.properties") (unlines [Text.unpack key <> "=" <> Text.unpack value | (key, value) <- serverProperties layouts spec.brokerProps layout])
        void (runTool home workDir "kafka-storage.sh" ["format", "-t", cluster, "-c", directory </> "server.properties"])
        Node layout directory <$> newIORef Nothing <*> newIORef 0 <*> newIORef Nothing
      let addresses = [BrokerAddress (loopbackAddress node.layout.clientPort) | node <- nodes]
          await = awaitBrokers workDir spec.readyTimeoutSeconds nodes nodes
          control =
            BrokerControl
              { kill = mapM_ killNode nodes,
                stop = stopNodes nodes,
                start = mapM_ (spawn home) nodes >> await,
                isRunning = and <$> mapM nodeRunning nodes,
                generation = Text.intercalate "," <$> mapM nodeGeneration nodes
              }
          brokerNode node =
            BrokerNode
              { nodeId = node.layout.nodeId,
                address = BrokerAddress (loopbackAddress node.layout.clientPort),
                control =
                  BrokerControl
                    { kill = killNode node,
                      stop = stopNodes [node],
                      -- One node is ready when the rest of the cluster lists it.
                      start = spawn home node >> awaitBrokers workDir spec.readyTimeoutSeconds nodes [node],
                      isRunning = nodeRunning node,
                      generation = nodeGeneration node
                    }
              }
          env = KafkaEnv ApacheKafkaProcess (BrokerLane addresses Nothing :| []) prefix (Just control) ("apache-kafka:" <> version) workDir addresses (fmap brokerNode nodes)
          teardown = do
            if spec.keepData then stopNodes nodes else mapM_ killNode nodes
            forM_ nodes \node -> do
              let name = if length nodes == 1 then "kafka-broker.log" else "kafka-broker-" <> show node.layout.nodeId <> ".log"
              void (try @IOException (copyFile (node.directory </> "stdout.log") (context.outDir </> "logs" </> name)))
      result <- bracket (pure ()) (const teardown) \_ -> do
        ready <- try (mapM_ (spawn home) nodes >> await)
        case ready of
          Right () -> Just <$> action env
          Left (StartFailure True _) | retries > 1 -> pure Nothing
          Left (StartFailure _ message) -> throwIO (InfrastructureError message)
      case result of
        Just value -> pure value
        Nothing -> do
          forM_ nodes \node -> removePathForcibly node.directory
          attempt home version (retries - 1)

nodeDirectory :: FilePath -> Int -> FilePath
nodeDirectory workDir index = workDir </> ("node-" <> show index)

-- | Check everything the backend needs before it starts anything. A missing
-- prerequisite is an infrastructure failure of the run, never a reason to
-- skip a scenario.
requireDistribution :: IO FilePath
requireDistribution = do
  home <- lookupEnv kafkaHomeVariable
  case home of
    Just directory | not (null directory) -> do
      forM_ ["kafka-storage.sh", "kafka-server-start.sh", "kafka-topics.sh"] \script -> do
        found <- doesFileExist (directory </> "bin" </> script)
        unless found (unavailable (Text.pack (kafkaHomeVariable <> " names " <> directory <> ", which has no bin/" <> script)))
      rpk <- findExecutable "rpk"
      when (isNothing rpk) (unavailable "rpk, which administers the brokers, is not on PATH")
      pure directory
    _ -> unavailable (Text.pack (kafkaHomeVariable <> " is not set; it must name an Apache Kafka distribution"))
  where
    unavailable message = throwIO (InfrastructureError ("the Apache Kafka process backend cannot start: " <> message))

-- | Run one of the distribution's command-line tools to completion. Its log
-- directory is the run's, because the distribution's own may be read-only.
runTool :: FilePath -> FilePath -> String -> [String] -> IO String
runTool home workDir script args = do
  environment <- toolEnvironment (workDir </> "tool-logs")
  (code, out, err) <- readCreateProcessWithExitCode (proc (home </> "bin" </> script) args) {Process.env = Just environment} ""
  case code of
    ExitSuccess -> pure out
    ExitFailure status -> throwIO (InfrastructureError (Text.pack (script <> " " <> unwords (take 1 args) <> " exited " <> show status <> ": " <> lastLines 5 (out <> err))))

toolEnvironment :: FilePath -> IO [(String, String)]
toolEnvironment logs = do
  createDirectoryIfMissing True logs
  environment <- getEnvironment
  -- A modest heap unless the caller chose one: three brokers share one host.
  let heap = maybe "-Xms256m -Xmx512m" id (lookup "KAFKA_HEAP_OPTS" environment)
      overrides = [("KAFKA_HEAP_OPTS", heap), ("LOG_DIR", logs)]
  pure (overrides <> [entry | entry <- environment, fst entry `notElem` fmap fst overrides])

distributionVersion :: FilePath -> FilePath -> IO Text
distributionVersion home workDir = Text.pack . firstWord <$> runTool home workDir "kafka-topics.sh" ["--version"]

-- | The first word of the last line that has one.
firstWord :: String -> String
firstWord output = case reverse (concatMap (take 1 . words) (lines output)) of
  word : _ -> word
  [] -> ""

lastLines :: Int -> String -> String
lastLines count text = intercalate " | " (reverse (take count (reverse (filter (not . all isSpace) (lines text)))))

-- | Start a node that is not running. The process leads a group of its own,
-- so that a kill reaches the broker even if the start script did not replace
-- itself with it.
spawn :: FilePath -> Node -> IO ()
spawn home node = mask_ do
  running <- nodeRunning node
  unless running do
    environment <- toolEnvironment (node.directory </> "logs")
    output <- openFile (node.directory </> "stdout.log") AppendMode
    (_, _, _, handle) <-
      createProcess
        (proc (home </> "bin" </> "kafka-server-start.sh") [node.directory </> "server.properties"])
          { Process.env = Just environment,
            Process.std_in = NoStream,
            Process.std_out = UseHandle output,
            Process.std_err = UseHandle output,
            Process.create_group = True
          }
    pid <- fmap fromIntegral <$> getPid handle
    writeIORef node.process (Just handle)
    writeIORef node.lastPid pid
    modifyIORef' node.starts (+ 1)
    forM_ pid \value -> writeFile (node.directory </> "pid") (show (value :: Int))

nodeRunning :: Node -> IO Bool
nodeRunning node = readIORef node.process >>= maybe (pure False) (fmap isNothing . getProcessExitCode)

-- | Changes each time the node is started: the start count and the process.
nodeGeneration :: Node -> IO Text
nodeGeneration node = do
  starts <- readIORef node.starts
  pid <- readIORef node.lastPid
  pure (Text.pack (show starts <> ":" <> maybe "none" show pid))

signalNode :: Signal -> ProcessHandle -> IO ()
signalNode signal handle =
  getPid handle >>= mapM_ \pid -> do
    group <- try @IOException (signalProcessGroup signal pid)
    case group of
      Right () -> pure ()
      Left _ -> void (try @IOException (signalProcess signal pid))

-- | End the broker at once, as a crash would.
killNode :: Node -> IO ()
killNode node =
  readIORef node.process >>= mapM_ \handle -> do
    signalNode sigKILL handle
    void (waitForProcess handle)

-- | Ask the brokers to shut down, all at once so that none waits for a peer
-- that is also leaving, and kill whichever is still running after 15 seconds.
stopNodes :: [Node] -> IO ()
stopNodes nodes = do
  handles <- concat <$> forM nodes \node -> maybe [] (\handle -> [(node, handle)]) <$> readIORef node.process
  forM_ handles \(_, handle) -> void (try @IOException (terminateProcess handle))
  wait (150 :: Int) handles
  where
    wait remaining handles = do
      running <- concat <$> forM handles \entry@(_, handle) -> maybe [entry] (const []) <$> getProcessExitCode handle
      case running of
        [] -> pure ()
        _ | remaining <= 0 -> forM_ running \(node, _) -> killNode node
        _ -> threadDelay 100000 >> wait (remaining - 1) running

-- | Wait until the cluster lists every one of the wanted brokers. It is asked
-- through all nodes, so this also serves a single broker that rejoins. A
-- wanted broker that exits while waiting ends the wait with its last output.
awaitBrokers :: FilePath -> Int -> [Node] -> [Node] -> IO ()
awaitBrokers workDir seconds cluster wanted = loop (seconds * 2)
  where
    seeds = intercalate "," [Text.unpack (loopbackAddress node.layout.clientPort) | node <- cluster]
    identifiers = sort [node.layout.nodeId | node <- wanted]
    loop :: Int -> IO ()
    loop remaining = do
      exited <- concat <$> forM wanted \node -> (\running -> [node | not running]) <$> nodeRunning node
      case exited of
        node : _ -> do
          output <- either (const "") id <$> try @IOException (readFile (node.directory </> "stdout.log"))
          let collision = "Address already in use" `isInfixOf` output
          throwIO (StartFailure collision (Text.pack ("Apache Kafka broker " <> show node.layout.nodeId <> " exited while starting: " <> lastLines 5 output)))
        [] -> do
          (code, out, _) <- readProcessWithExitCode "rpk" ["--config", workDir </> "rpk.yaml", "-X", "brokers=" <> seeds, "cluster", "info", "--format", "json"] ""
          let listed = case code of
                ExitSuccess -> maybe [] brokerIdsFromClusterInfo (decodeStrict' (ByteString.pack out))
                ExitFailure _ -> []
          if all (`elem` listed) identifiers
            then pure ()
            else
              if remaining <= 0
                then throwIO (StartFailure False (Text.pack ("Apache Kafka brokers " <> show identifiers <> " did not join the cluster within " <> show seconds <> " seconds")))
                else threadDelay 500000 >> loop (remaining - 1)

-- | The processes whose command line names the directory. A broker's does: it
-- is started with the path of its properties file. Only a run's own unique
-- directory is ever looked for, and nothing is signalled here.
ownedProcesses :: FilePath -> IO [Int]
ownedProcesses directory = do
  result <- try @IOException (readProcessWithExitCode "ps" ["-axww", "-o", "pid=,command="] "")
  pure case result of
    Right (ExitSuccess, out, _) -> [pid | line <- lines out, directory `isInfixOf` line, Just pid <- [readMaybe (takeWhile (not . isSpace) (dropWhile isSpace line))]]
    _ -> []

-- | The process identifiers the brokers of a work directory were started
-- with, read from the files the fixture wrote beside each node.
recordedProcesses :: FilePath -> IO [Int]
recordedProcesses workDir = do
  exists <- doesDirectoryExist workDir
  entries <- if exists then listDirectory workDir else pure []
  concat <$> forM (filter ("node-" `isPrefixOf`) entries) \entry -> do
    content <- try @IOException (readFile (workDir </> entry </> "pid"))
    pure [pid | Right text <- [content], Just pid <- [readMaybe text]]
