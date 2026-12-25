{-# LANGUAGE FieldSelectors #-}

-- | The names a broker fixture hands to a suite: addresses, topics, groups and
-- partitions.
--
-- They are this package's own types, so the package depends on no Kafka client
-- library. Each wraps the same representation as the type of the same name in
-- @hw-kafka-client@ and @rdkafka-hs@, so a suite converts with
-- 'Data.Coerce.coerce' in either direction.
module Kenshou.Env.Kafka.Identifiers
  ( BrokerAddress (..),
    TopicName (..),
    ConsumerGroupId (..),
    PartitionId (..),
  )
where

import Data.Text (Text)

-- | One @host:port@ a client can bootstrap from.
newtype BrokerAddress = BrokerAddress {unBrokerAddress :: Text}
  deriving stock (Eq, Ord, Show)

newtype TopicName = TopicName {unTopicName :: Text}
  deriving stock (Eq, Ord, Show)

newtype ConsumerGroupId = ConsumerGroupId {unConsumerGroupId :: Text}
  deriving stock (Eq, Ord, Show)

newtype PartitionId = PartitionId {unPartitionId :: Int}
  deriving stock (Eq, Ord, Show)
