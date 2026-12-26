module Kenshou.Measure.SummarySpec (spec) where

import Data.Aeson
import Data.ByteString qualified as ByteString
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Kenshou.Measure.Clock (Origin (..))
import Kenshou.Measure.Histogram qualified as Histogram
import Kenshou.Measure.Histogram.Codec (encodeHistogram)
import Kenshou.Measure.Metrics (Metric (..))
import Kenshou.Measure.Samples
import Kenshou.Measure.Summary
import System.Directory (createDirectoryIfMissing)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Hspec

spec :: Spec
spec = describe "runtime cost in a measurement summary" do
  it "divides the processor time and the allocation of the steady window by its operations" do
    withSystemTempDirectory "kenshou-summary-cost" \directory -> do
      writeRun directory 1000
      summary <- summarizeRunDir directory >>= either (fail . show) pure
      summary `has` ("proc.cpu-ns-per-op", 6000, "ns/op")
      summary `has` ("rts.alloc-bytes-per-op", 400, "bytes/op")
  it "divides them by the units of work where an operation completes several" do
    withSystemTempDirectory "kenshou-summary-units" \directory -> do
      writeRun directory 50000
      summary <- summarizeRunDir directory >>= either (fail . show) pure
      summary `has` ("proc.cpu-ns-per-unit", 120, "ns/unit")
      summary `has` ("rts.alloc-bytes-per-unit", 8, "bytes/unit")
      summary `has` ("proc.cpu-ns-per-op", 6000, "ns/op")
  it "counts a counter up to the sample that closes the window, and reads a gauge inside it" do
    withSystemTempDirectory "kenshou-summary-window" \directory -> do
      writeRun directory 1000
      summary <- summarizeRunDir directory >>= either (fail . show) pure
      -- 6 ms of processor time in a window of 3,000 ns on one capability.
      summary `has` ("proc.cpu-utilisation", 2000, "ratio")
      summary `has` ("proc.rss-max", 300, "bytes")
  it "has no cost per unit for a run whose operations report no units" do
    withSystemTempDirectory "kenshou-summary-no-units" \directory -> do
      writeRun directory 0
      summary <- summarizeRunDir directory >>= either (fail . show) pure
      Map.member "proc.cpu-ns-per-unit" summary.metrics `shouldBe` False
      Map.member "rts.alloc-bytes-per-unit" summary.metrics `shouldBe` False
      Map.member "proc.cpu-ns-per-op" summary.metrics `shouldBe` True

-- | The metric is there, in that unit, and within a millionth of the value:
-- the window's length in seconds is a rounded figure.
has :: MeasurementSummary -> (Text, Double, Text) -> Expectation
has summary (name, expected, unit) = case Map.lookup name summary.metrics of
  Just metric -> do
    metric.unit `shouldBe` unit
    abs (metric.value - expected) `shouldSatisfy` (< expected / 1000000)
  Nothing -> expectationFailure ("no metric " <> show name)

-- | A run of 1,000 operations in a steady window, during which the process
-- used 6 ms of processor time and allocated 400,000 bytes. The series are
-- as the samplers write them: a sample as the window begins, one inside it,
-- and the one that closes it under the next phase's name. The rows before
-- and after carry other figures, which a summary must not count.
writeRun :: FilePath -> Int -> IO ()
writeRun directory units = do
  createDirectoryIfMissing True (directory </> "samples")
  createDirectoryIfMissing True (directory </> "series")
  ByteString.writeFile (directory </> "series/load.csv") "mono_ns,wall,phase\n1000,0,steady\n4000,0,drain\n"
  ByteString.writeFile (directory </> "series/proc.csv") "t_mono_ns,t_wall_ms,phase,rss_bytes,cpu_total_ns\n500,0,warm-up,100,1000000\n1000,0,steady,100,2000000\n3000,0,steady,300,7000000\n4000,0,drain,900,8000000\n5000,0,done,900,90000000\n"
  ByteString.writeFile (directory </> "series/rts.csv") "t_mono_ns,t_wall_ms,phase,allocated_bytes,capabilities\n500,0,warm-up,10,1\n1000,0,steady,100000,1\n3000,0,steady,400000,1\n4000,0,drain,500000,1\n5000,0,done,9000000,1\n"
  encodeFile (directory </> "run-spec.json") (object ["dimensions" .= object []])
  mutable <- Histogram.newHistogram Histogram.defaultHistogramConfig
  mapM_ (const (Histogram.recordValue mutable 10)) [1 :: Int .. 1000]
  histogram <- Histogram.freeze mutable
  let base = directory </> "samples/work"
  ByteString.writeFile (base <> ".hist") (encodeHistogram histogram)
  ByteString.writeFile (base <> ".service.hist") (encodeHistogram histogram)
  writer <- openSampleWriter (base <> ".raw") (SampleHeader (Origin 0 0) MonotonicClock "work" "fixture")
  writeSampleBlock writer 0 [SampleRecord (1000 + index) (1000 + index) (1010 + index) 0 1 | index <- [0 .. 999]]
  closeSampleWriter writer
  encodeFile
    (base <> ".meta.json")
    ( object
        [ "operation" .= ("work" :: Text),
          "latencyBasis" .= ("intended-start" :: Text),
          "rawSamples" .= ("full" :: Text),
          "phaseCounts" .= object ["steady" .= object ["successes" .= (1000 :: Int), "failures" .= (0 :: Int), "units" .= units]]
        ]
    )
