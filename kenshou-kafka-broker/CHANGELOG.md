# Changelog

## 0.1.0.0 - 2026-12-25

### New Features

- First release of the private Kafka broker fixture. `withKafkaEnv` starts one Redpanda broker in a container for a run, or wraps external brokers, and `kafkaProvider` registers it as the named resource `kafka`.
- Up to four proxied lanes between clients and the broker for fault injection, and an unproxied control listener that keeps answering while a lane is faulted.
- Topic and group administration for oracles: `createTopics`, `describeGroup`, `awaitGroup`, `deleteRunTopics`, `deleteRunGroups`, `groupLag`, `topicLag`.
- `remainingRunResources` lists the container and work directory a run still holds after its broker has closed, so a scenario can assert that it left nothing behind.
- The package defines `BrokerAddress`, `TopicName`, `ConsumerGroupId` and `PartitionId` itself and depends on no Kafka client library.
- The JSON Schema `kenshou.kafka-env/v1` for the resource's specification ships in `schemas/`.

### Other Changes

- Extracted from `mori://shinzui/keiro-runtime-kenshou` at commit `62a56483ad594edb2a653f55d393a1cfcd26d0b6`, where it was part of the `kenshou-kafka` package. Module names (`Kenshou.Env.Kafka.*`) and the resource name are unchanged.
