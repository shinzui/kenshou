module Kenshou.Env.Kafka.Port (freePort, loopbackAddress) where

import Control.Exception (bracket)
import Data.Text (Text)
import Data.Text qualified as Text
import Network.Socket (Family (AF_INET), SockAddr (SockAddrInet), SocketType (Stream), bind, close, defaultProtocol, socket, socketPort, tupleToHostAddress)

-- | A loopback port that was free a moment ago. The socket is closed before
-- the port is used, so a backend must be ready for another process to take it
-- first, and try again with new ports.
freePort :: IO Int
freePort = bracket (socket AF_INET Stream defaultProtocol) close \socketValue -> do
  bind socketValue (SockAddrInet 0 (tupleToHostAddress (127, 0, 0, 1)))
  fromIntegral <$> socketPort socketValue

loopbackAddress :: Int -> Text
loopbackAddress port = "127.0.0.1:" <> Text.pack (show port)
