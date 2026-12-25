module Kenshou.Env.Kafka.Types
  ( BrokerAddress (..),
    TopicName (..),
    ConsumerGroupId (..),
    PartitionId (..),
    BrokerLane (..),
    BrokerControl (..),
    BrokerNode (..),
    KafkaEnv (..),
  )
where

import Data.List.NonEmpty (NonEmpty)
import Data.Text (Text)
import Kenshou.Check.Fault.Network (TcpProxy)
import Kenshou.Env.Kafka.Identifiers (BrokerAddress (..), ConsumerGroupId (..), PartitionId (..), TopicName (..))
import Kenshou.Env.Kafka.Spec (BrokerBackend)

data BrokerLane = BrokerLane
  { laneBrokers :: [BrokerAddress],
    laneFaults :: Maybe TcpProxy
  }

data BrokerControl = BrokerControl
  { kill :: IO (),
    stop :: IO (),
    start :: IO (),
    isRunning :: IO Bool,
    generation :: IO Text
  }

-- | One broker the fixture started, with the controls of that broker alone.
-- A scenario stops the leader of a partition through the node whose 'nodeId'
-- the leader lookup returned.
data BrokerNode = BrokerNode
  { -- | The broker's identifier in the cluster, as partition metadata names it.
    nodeId :: Int,
    -- | The broker's own unproxied listener.
    address :: BrokerAddress,
    control :: BrokerControl
  }

data KafkaEnv = KafkaEnv
  { backend :: BrokerBackend,
    lanes :: NonEmpty BrokerLane,
    prefix :: Text,
    control :: Maybe BrokerControl,
    brokerVersion :: Text,
    workDir :: FilePath,
    -- | Unproxied addresses used by the fixture's own administration (topic,
    -- group and offset requests). Lane faults never apply to them, so an
    -- oracle can still sample offsets while a client lane is partitioned.
    adminBrokers :: [BrokerAddress],
    -- | The brokers the fixture started, in identifier order. Empty for
    -- external brokers, which the fixture did not start. 'control' acts on
    -- all of them at once.
    nodes :: [BrokerNode]
  }
