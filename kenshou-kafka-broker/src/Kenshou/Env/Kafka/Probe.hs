-- | Ask a broker listener one question of the Kafka protocol and time the
-- answer.
--
-- A scenario that injects a fault between a client and a broker must see
-- that the fault took effect, and must not take the word of the client it
-- verifies for it. The probe is a client of its own: it opens a connection,
-- sends an @ApiVersions@ request, the question every Kafka client asks
-- first, and waits for one whole response. It needs no Kafka client
-- library.
module Kenshou.Env.Kafka.Probe
  ( ListenerAnswer (..),
    probeListener,
    probeLane,
    apiVersionsRequest,
  )
where

import Control.Exception (IOException, bracket, try)
import Data.Bits (shiftL, shiftR, (.&.), (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as ByteString
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Word (Word32)
import GHC.Clock (getMonotonicTimeNSec)
import Kenshou.Env.Kafka.Access (KafkaEnvUnavailable (..), laneAt)
import Kenshou.Env.Kafka.Identifiers (BrokerAddress (..))
import Kenshou.Env.Kafka.Types (BrokerLane (..), KafkaEnv)
import Network.Socket (AddrInfo (..), Socket, SocketType (Stream), close, connect, defaultHints, getAddrInfo, socket)
import Network.Socket.ByteString qualified as Socket
import System.Timeout (timeout)

-- | What a listener did with the probe's question.
data ListenerAnswer
  = -- | One whole response to the question arrived: after how many
    -- milliseconds, counted from before the connection was opened, and how
    -- many bytes it had.
    Answered Int Int
  | -- | The connection was open and nothing whole arrived in the time given.
    Silent
  | -- | The listener took the connection and closed it before it had sent a
    -- whole response.
    HungUp
  | -- | No connection could be opened, and why.
    Refused Text
  | -- | Bytes arrived that are not a response to the question.
    Garbled
  deriving stock (Eq, Show)

-- | Probe the listener at an address, for at most the given number of
-- milliseconds.
probeListener :: BrokerAddress -> Int -> IO ListenerAnswer
probeListener (BrokerAddress address) withinMillis = do
  started <- getMonotonicTimeNSec
  let (hostWithColon, port) = Text.breakOnEnd ":" address
      host = Text.dropEnd 1 hostWithColon
      elapsed = do
        now <- getMonotonicTimeNSec
        pure (fromIntegral ((now - started) `div` 1000000))
  outcome <- timeout (withinMillis * 1000) do
    resolved <- try @IOException (getAddrInfo (Just defaultHints {addrSocketType = Stream}) (Just (Text.unpack host)) (Just (Text.unpack port)))
    case resolved of
      Left problem -> pure (Refused (Text.pack (show problem)))
      Right [] -> pure (Refused "the address did not resolve")
      Right (target : _) ->
        bracket (socket (addrFamily target) Stream (addrProtocol target)) close \connection ->
          try @IOException (connect connection (addrAddress target)) >>= \case
            Left problem -> pure (Refused (Text.pack (show problem)))
            Right () ->
              try @IOException (Socket.sendAll connection (apiVersionsRequest correlation) >> readResponse connection) >>= \case
                Left _ -> pure HungUp
                Right Nothing -> pure HungUp
                Right (Just response)
                  | ByteString.take 4 (ByteString.drop 4 response) == word32 correlation -> (`Answered` ByteString.length response) <$> elapsed
                  | otherwise -> pure Garbled
  pure (maybe Silent id outcome)
  where
    correlation = 0x6b656e73

-- | Probe the first broker of a lane, through the lane's fault proxy when it
-- has one.
probeLane :: KafkaEnv -> Int -> Int -> IO (Either KafkaEnvUnavailable ListenerAnswer)
probeLane env index withinMillis = case laneAt env index of
  Left unavailable -> pure (Left unavailable)
  Right lane -> case lane.laneBrokers of
    [] -> pure (Left (LanesUnavailable index 0))
    address : _ -> Right <$> probeListener address withinMillis

-- | An @ApiVersions@ request of version 0 with the given correlation
-- identifier: its size, the request header, and no body.
apiVersionsRequest :: Word32 -> ByteString
apiVersionsRequest correlation =
  let clientId = "kenshou-probe"
      header =
        ByteString.concat
          [ ByteString.pack [0, 18],
            ByteString.pack [0, 0],
            word32 correlation,
            ByteString.pack [0, fromIntegral (ByteString.length clientId)],
            clientId
          ]
   in word32 (fromIntegral (ByteString.length header)) <> header

-- | One whole response with its size prefix, or nothing when the connection
-- ended first.
readResponse :: Socket -> IO (Maybe ByteString)
readResponse connection = do
  prefix <- readExactly connection 4
  case prefix of
    Nothing -> pure Nothing
    Just sizeBytes -> do
      let size = ByteString.foldl' (\total byte -> (total `shiftL` 8) .|. fromIntegral byte) (0 :: Int) sizeBytes
      if size < 4 || size > 1048576
        then pure (Just sizeBytes)
        else fmap (sizeBytes <>) <$> readExactly connection size

-- | Exactly this many bytes, or nothing when the connection ended first.
readExactly :: Socket -> Int -> IO (Maybe ByteString)
readExactly connection wanted = go ByteString.empty
  where
    go got
      | ByteString.length got >= wanted = pure (Just got)
      | otherwise = do
          chunk <- Socket.recv connection (wanted - ByteString.length got)
          if ByteString.null chunk then pure Nothing else go (got <> chunk)

word32 :: Word32 -> ByteString
word32 value = ByteString.pack [fromIntegral ((value `shiftR` shift) .&. 0xff) | shift <- [24, 16, 8, 0]]
