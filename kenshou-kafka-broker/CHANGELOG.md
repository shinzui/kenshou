# Changelog

## 0.1.3.0 - 2026-12-26

### New Features

- `topicExtents` gives the log start offset and the high watermark of every partition of a topic, as the brokers tell them. A scenario can so count the records a topic holds without reading them, which a benchmark that stores millions of records needs to check its record set. `extentsFromTopicDescription` is the pure parser.

## 0.1.2.0 - 2026-12-26

### New Features

- `probeListener` and `probeLane` ask a broker listener the `ApiVersions` question of the Kafka protocol and say what came back: one whole answer and after how long, silence, a closed connection, a refused connection, or bytes that are no answer. A scenario that injects a fault on a lane can so see that the fault took effect without asking the client it verifies. The probe needs no Kafka client library.
- `groupCoordinator` and `transactionCoordinator` name the broker that coordinates a consumer group, or the transactions of a transactional identifier, right now. A scenario can so take away the coordinator a client depends on, and not a broker that happens to lead a partition. `coordinatorFromGroupDescription` and `coordinatorFromTransactionList` are the pure parsers.

## 0.1.1.0 - 2026-12-25

### New Features

- `readTopic` reads a whole topic back with `rpk`, on the administration addresses, and returns each record's partition, offset, key, value and headers. A suite that verifies a Kafka client can so check what its producer wrote without trusting the same client's consumer. `ReadCommitted` leaves out the records of aborted transactions, and fails at its bound while a transaction is still open. `readTopicWithin` takes its own bound in seconds, and `parseLogRecords` is the pure parser.

## 0.1.0.0 - 2026-12-25

### New Features

- First release of the private Kafka broker fixture. `withKafkaEnv` starts one Redpanda broker in a container for a run, or wraps external brokers, and `kafkaProvider` registers it as the named resource `kafka`.
- The backend `apache-kafka-process` starts one or three Apache Kafka processes, each a combined broker and controller, from the distribution `KENSHOU_KAFKA_HOME` names. `requestCluster` asks for it. A missing distribution or a missing `rpk` is an infrastructure failure, never a skip.
- `env.nodes`, `nodeAt` and `requireNodes` give a scenario each broker's own `kill`, `stop`, `start`, `isRunning` and `generation`.
- `describeLeadership`, `partitionLeader`, `awaitLeader` and `liveBrokerIds` read partition leadership and broker membership from cluster metadata, which a cluster with one broker down still answers.
- `createTopics` replicates a topic to every broker the fixture started.
- Up to four proxied lanes between clients and the broker for fault injection, and an unproxied control listener that keeps answering while a lane is faulted.
- Topic and group administration for oracles: `createTopics`, `describeGroup`, `awaitGroup`, `deleteRunTopics`, `deleteRunGroups`, `groupLag`, `topicLag`.
- `remainingRunResources` lists the container, broker processes and work directory a run still holds after its broker has closed, so a scenario can assert that it left nothing behind.
- A run sweeps what a killed run left behind, including broker processes that still run from a dead run's own directory.
- The package defines `BrokerAddress`, `TopicName`, `ConsumerGroupId` and `PartitionId` itself and depends on no Kafka client library.
- The JSON Schema `kenshou.kafka-env/v1` for the resource's specification ships in `schemas/`.

### Other Changes

- Extracted from `mori://shinzui/keiro-runtime-kenshou` at commit `62a56483ad594edb2a653f55d393a1cfcd26d0b6`, where it was part of the `kenshou-kafka` package. Module names (`Kenshou.Env.Kafka.*`) and the resource name are unchanged.
