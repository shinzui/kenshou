-- | Reading a topic back without a Kafka client library.
--
-- A suite that verifies a Kafka client cannot judge what its producer wrote
-- with that client's consumer alone: a defect on both paths could cancel out.
-- 'readTopic' reads the log with @rpk@, which speaks the protocol through a
-- different implementation, on the fixture's administration addresses.
module Kenshou.Env.Kafka.Readback
  ( LogRecord (..),
    ReadIsolation (..),
    readTopic,
    readTopicWithin,
    parseLogRecords,
    readbackFormat,
  )
where

import Control.Exception (bracket)
import Data.ByteString (ByteString)
import Data.ByteString qualified as RawByteString
import Data.ByteString.Char8 qualified as ByteString
import Data.Char (digitToInt, isHexDigit)
import Data.Int (Int64)
import Data.List (intercalate, sortOn)
import Data.Text (Text)
import Data.Text qualified as Text
import Kenshou.Env.Kafka.Admin (adminAddresses)
import Kenshou.Env.Kafka.Identifiers (BrokerAddress (..), PartitionId (..), TopicName (..))
import Kenshou.Env.Kafka.Types (KafkaEnv (..))
import System.Directory (removeFile)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO (hClose, openTempFile)
import System.Process (CreateProcess (..), StdStream (..), proc, waitForProcess, withCreateProcess)
import System.Timeout (timeout)

-- | One record as the broker's log holds it.
--
-- An absent key and an empty key both read as empty bytes, and so do an
-- absent and an empty value: @rpk@ prints nothing for either. A check that
-- must tell them apart needs the client under test.
data LogRecord = LogRecord
  { partition :: !PartitionId,
    offset :: !Int64,
    key :: !ByteString,
    value :: !ByteString,
    -- | Header names and values, in the order the record carries them.
    headers :: ![(ByteString, ByteString)]
  }
  deriving stock (Eq, Show)

-- | Which records a read returns. 'ReadCommitted' leaves out the records of
-- aborted transactions. Use it once every transaction in the topic has
-- ended: while one is open the read does not finish, and fails at its bound.
data ReadIsolation = ReadUncommitted | ReadCommitted
  deriving stock (Eq, Show)

-- | Every record of the topic up to the end of its log when the read starts,
-- ordered by partition and offset. Waits at most 60 seconds.
readTopic :: KafkaEnv -> TopicName -> ReadIsolation -> IO [LogRecord]
readTopic = readTopicWithin 60

-- | 'readTopic' with its own bound in seconds. The read fails when @rpk@
-- fails, prints a line that is not a record, or has not finished in time. A
-- 'ReadCommitted' read does not finish while a transaction is open in the
-- topic: @rpk@ reads up to the end of the log, and the broker hands out
-- nothing past the open transaction's first record.
readTopicWithin :: Int -> KafkaEnv -> TopicName -> ReadIsolation -> IO [LogRecord]
readTopicWithin seconds env (TopicName topic) isolation = do
  let brokers = intercalate "," [Text.unpack address | BrokerAddress address <- adminAddresses env]
      arguments =
        ["--config", env.workDir </> "rpk.yaml", "-X", "brokers=" <> brokers, "topic", "consume", Text.unpack topic, "--offset", ":end", "--format", readbackFormat]
          <> ["--read-committed" | isolation == ReadCommitted]
      failed reason = ioError (userError ("rpk topic consume " <> Text.unpack topic <> ": " <> reason))
  finished <- timeout (seconds * 1000000) (capture arguments)
  case finished of
    Nothing -> failed ("not finished after " <> show seconds <> " s")
    Just (ExitFailure _, _, problem) -> failed (ByteString.unpack problem)
    Just (ExitSuccess, output, _) -> either (failed . Text.unpack) pure (parseLogRecords output)
  where
    -- Standard output is read as bytes: a topic can hold many megabytes.
    -- Standard error goes to a file of its own, so neither stream can block
    -- the other. An interrupted read terminates the process.
    capture arguments = bracket (openTempFile env.workDir "rpk-consume.stderr") (\(path, handle) -> hClose handle >> removeFile path) \(path, errorHandle) ->
      withCreateProcess (proc "rpk" arguments) {std_in = NoStream, std_out = CreatePipe, std_err = UseHandle errorHandle} \_ output _ process -> do
        printed <- maybe (pure RawByteString.empty) RawByteString.hGetContents output
        code <- waitForProcess process
        problem <- RawByteString.readFile path
        pure (code, printed, problem)

-- | The @rpk topic consume@ format 'parseLogRecords' reads: partition,
-- offset, key and value in hexadecimal, the number of headers, then each
-- header as @name=value@ in hexadecimal.
readbackFormat :: String
readbackFormat = "%p %o %k{hex} %v{hex} %H%h{ %k{hex}=%v{hex}}\\n"

-- | Parse what @rpk topic consume@ prints with 'readbackFormat'.
parseLogRecords :: ByteString -> Either Text [LogRecord]
parseLogRecords output = sortOn (\item -> (item.partition, item.offset)) <$> traverse parseLine (zip [1 :: Int ..] (ByteString.lines output))
  where
    parseLine (number, line) = maybe (Left ("line " <> Text.pack (show number) <> " is not a record: " <> Text.pack (take 120 (ByteString.unpack line)))) Right (record (ByteString.split ' ' line))
    record (partition : offset : key : value : count : rest) = do
      wanted <- natural count
      if length rest == wanted then pure () else Nothing
      LogRecord . PartitionId <$> natural partition <*> (fromIntegral <$> natural offset) <*> unhex key <*> unhex value <*> traverse header rest
    record _ = Nothing
    header field = case ByteString.break (== '=') field of
      (name, rest) | Just ('=', value) <- ByteString.uncons rest -> (,) <$> unhex name <*> unhex value
      _ -> Nothing
    natural :: ByteString -> Maybe Int
    natural digits = case ByteString.readInt digits of
      Just (number, rest) | ByteString.null rest, number >= 0 -> Just number
      _ -> Nothing

unhex :: ByteString -> Maybe ByteString
unhex encoded
  | odd (ByteString.length encoded) || not (ByteString.all isHexDigit encoded) = Nothing
  | otherwise = Just (RawByteString.pack (pairs (ByteString.unpack encoded)))
  where
    pairs (high : low : rest) = fromIntegral (digitToInt high * 16 + digitToInt low) : pairs rest
    pairs _ = []
