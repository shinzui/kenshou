-- | A worker's messages from several threads at once: the supervisor reads
-- the channel a line at a time, so each message must arrive as one line.
module Kenshou.WorkerSendSpec (spec) where

import Control.Concurrent (forkIO)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Monad (forM_, replicateM_)
import Data.Aeson (eitherDecodeStrict', object, (.=))
import Data.ByteString.Char8 qualified as ByteString
import Data.Either (lefts, rights)
import Data.List (sort)
import Data.Text (Text)
import Data.Text qualified as Text
import Kenshou.Core.Role (WorkerMessage (..))
import Kenshou.Core.Role.Dispatch (workerSender)
import System.FilePath ((</>))
import System.IO (IOMode (WriteMode), withBinaryFile)
import System.IO.Temp (withSystemTempDirectory)
import Test.Hspec

spec :: Spec
spec = describe "Kenshou.Core.Role.Dispatch.workerSender" do
  it "writes each message whole when several threads send at once" do
    let threads = 8 :: Int
        each = 150 :: Int
        -- Longer than one chunk of the encoder's output, so that a write
        -- which is not whole has somewhere to be cut.
        filler = Text.replicate 9000 "x"
        message thread = WrkCustom (Text.pack ("thread-" <> show thread)) (object ["filler" .= filler])
    withSystemTempDirectory "kenshou-worker-send" \directory -> do
      let path = directory </> "channel.jsonl"
      withBinaryFile path WriteMode \handle -> do
        send <- workerSender handle
        done <- newEmptyMVar
        forM_ [1 .. threads] \thread -> forkIO do
          replicateM_ each (send (message thread))
          putMVar done ()
        replicateM_ threads (takeMVar done)
      written <- ByteString.lines <$> ByteString.readFile path
      let decoded = map eitherDecodeStrict' written :: [Either String WorkerMessage]
      length written `shouldBe` threads * each
      take 1 (lefts decoded) `shouldBe` []
      sort [name | WrkCustom name _ <- rights decoded] `shouldBe` sort (concat [replicate each (name thread) | thread <- [1 .. threads]])
  where
    name :: Int -> Text
    name thread = Text.pack ("thread-" <> show thread)
