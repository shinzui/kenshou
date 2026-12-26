module Kenshou.Core.Role.Dispatch (runWorker, workerSender) where

import Control.Concurrent.MVar (newMVar, withMVar)
import Control.Exception (SomeException, displayException, try)
import Data.Aeson qualified as Aeson
import Data.ByteString.Char8 qualified as ByteString
import Data.ByteString.Lazy.Char8 qualified as LazyByteString
import Data.IORef
import Data.Text qualified as Text
import GHC.IO.Handle (hDuplicate, hDuplicateTo)
import Kenshou.Core.Bundle (Registry, lookupRole)
import Kenshou.Core.Log (nullLogger)
import Kenshou.Core.Role
import System.Exit (ExitCode (..))
import System.IO (Handle, hFlush, hIsEOF, stderr, stdin, stdout)

runWorker :: Registry -> RoleName -> IO ExitCode
runWorker registry roleName = case lookupRole registry roleName of
  Nothing -> pure (ExitFailure 2)
  Just role -> do
    channel <- hDuplicate stdout
    hDuplicateTo stderr stdout
    send <- workerSender channel
    initial <- receiveControl stdin
    case initial of
      Just (CtlInit workerInit) | workerInit.role == roleName -> do
        parentGone <- newIORef False
        let receive = receiveControl stdin >>= \case Nothing -> writeIORef parentGone True >> pure Nothing; message -> pure message
        outcome <- try (role.run (RoleContext workerInit receive send nullLogger)) :: IO (Either SomeException ())
        case outcome of
          Left exception -> send (WrkError (Text.pack (displayException exception))) >> pure (ExitFailure 70)
          Right () -> do
            orphaned <- readIORef parentGone
            if orphaned then pure (ExitFailure 75) else send (WrkDone Nothing) >> pure ExitSuccess
      _ -> pure (ExitFailure 2)

receiveControl :: Handle -> IO (Maybe ControlMessage)
receiveControl handle = do
  atEnd <- hIsEOF handle
  if atEnd
    then pure Nothing
    else do
      line <- ByteString.hGetLine handle
      pure (either (const Nothing) Just (Aeson.eitherDecodeStrict' line))

-- | The function a role sends its messages with: each message is one line,
-- written whole and flushed. Threads of one worker may send at the same
-- time, for instance a callback thread beside the worker's own loop, and the
-- supervisor still reads one message a line.
workerSender :: Handle -> IO (WorkerMessage -> IO ())
workerSender handle = do
  lock <- newMVar ()
  pure \message -> withMVar lock \_ -> do
    ByteString.hPut handle (LazyByteString.toStrict (Aeson.encode message) <> "\n")
    hFlush handle
