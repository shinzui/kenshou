module Main (main) where

import Control.Concurrent (threadDelay)
import System.Environment (getArgs)
import System.Exit (ExitCode (..), exitWith)

-- Sleeps until it is signalled. With the arguments @exit N@ it ends at once
-- with the exit code N, as a worker that died on its own.
main :: IO ()
main =
  getArgs >>= \arguments -> case arguments of
    ["exit", code] -> exitWith (ExitFailure (read code))
    _ -> threadDelay maxBound
