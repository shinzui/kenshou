# `kenshou-kafka-broker`

`kenshou-kafka-broker` gives a Kenshou scenario a Kafka-compatible broker that
belongs to one run. The scenario may kill it, restart it or cut clients off from
it without affecting any other project on the machine.

The package depends on no Kafka client library. A suite links it beside the one
client it verifies; two clients that export the same modules cannot be linked
together, so a client dependency here would exclude one of them.

## What a scenario gets

`withKafkaEnv context spec action` starts the broker, runs the action with a
`KafkaEnv`, and removes the broker afterwards. The environment has:

- **Lanes.** A lane is one route from a client to the broker through a TCP
  proxy owned by the run. `laneProxy env 0` returns the proxy, which
  `Kenshou.Check.Fault.Network` can stall, blackhole or reset. A run may ask
  for zero to four lanes, so one scenario can fault a producer's route and
  leave a consumer's alone.
- **A control listener.** Administration (`describeGroup`, `awaitGroup`,
  `createTopics`, the deletions) uses a listener that no proxy sits on. An
  oracle can read committed offsets and lag while every lane is faulted.
- **Broker control.** `requireControl env` returns `kill`, `stop`, `start`,
  `isRunning` and `generation` for the private broker. The data directory
  survives a restart. On a cluster these act on every broker at once.
- **Nodes.** `env.nodes` lists the brokers the fixture started, each with the
  same five controls for that broker alone. `nodeAt env identifier` finds the
  broker a leader lookup named, and `requireNodes env 3` checks that there are
  enough of them.
- **Leadership.** `describeLeadership env topic` returns each partition's
  leader, leader epoch, replicas and offline replicas. `partitionLeader` reads
  one, and `awaitLeader` waits for a leader that satisfies a predicate. They
  read cluster metadata only, so they still answer while one broker is down.
- **Readback.** `readTopic env topic ReadUncommitted` returns every record of
  a topic, read with `rpk` and not with a Kafka client library: partition,
  offset, key, value and headers in order. `ReadCommitted` leaves out aborted
  transactions; it fails at its bound while a transaction is still open, so
  read after the last one has ended. An absent key or value reads as an empty
  one, because `rpk` prints nothing for either; a check that must tell them
  apart needs the client under test.
- **Names.** `topicName env "orders"` and `groupName env "readers"` add the
  run's prefix, so repeated and concurrent runs never share a topic or group.

## Backends

| Backend | Specification | What it is |
| --- | --- | --- |
| Private Redpanda | `"backend": "redpanda-container"` (the default) | One Redpanda broker in a container. Uses Apple Container on macOS and Docker elsewhere; set `KENSHOU_KAFKA_RUNTIME` to `container` or `docker` to choose. |
| Apache Kafka processes | `"backend": "apache-kafka-process"` with `"brokerCount": 1` or `3` | One or three Apache Kafka processes, each a combined broker and controller, on free loopback ports. It has no proxied lanes. |
| External brokers | `"backend": "external"` with `brokers` | Brokers someone else runs, such as those of a verification cell. They have no lanes. Control exists only when the specification gives `control` commands. |

The specification is the value of the named resource `kafka` in a run
specification. `schemas/kenshou.kafka-env.v1.schema.json` describes it. An
absent value means one private Redpanda broker with one lane.

The fixture needs `rpk` on `PATH` for administration, and a container runtime
for the private Redpanda backend.

### The Apache Kafka process backend

Use this backend when a scenario must take one broker of several away: to move
the leader of a partition, or to restart the brokers in turn. A scenario asks
for it with `requestCluster`:

```haskell
run context = do
  spec <- either (ioError . userError . Text.unpack) pure (requestCluster 3 <$> kafkaEnvSpecFromRunSpec context)
  withKafkaEnv context spec \env -> do
    [topic] <- createTopics env [TopicSpec "orders" 3 (Map.singleton "min.insync.replicas" "2")]
    Just leader <- partitionLeader env topic (PartitionId 0)
    Right node <- pure (nodeAt env leader)
    node.control.stop
    moved <- awaitLeader env topic (PartitionId 0) 60 (/= leader)
    ...
    node.control.start
```

- **The distribution comes from `KENSHOU_KAFKA_HOME`.** The variable names a
  directory with `bin/kafka-storage.sh` and `bin/kafka-server-start.sh`, such
  as the nixpkgs `apacheKafka` package. If it is unset, or a script or `rpk`
  is missing, the run ends as an infrastructure failure with exit code 4. It
  is never skipped.
- **The run owns each process.** A broker is stopped, killed and started
  through the handle the run got when it started that process. `stop` asks the
  broker to shut down and kills it after 15 seconds; `kill` ends it at once,
  as a crash would. `start` returns when the cluster lists the broker again.
- **Topics are replicated to every broker.** `createTopics` gives a topic one
  replica per broker the fixture started. Internal topics are replicated the
  same way. A broker's defaults give way to `brokerProps`, which take Apache
  Kafka property names here.
- **A lost leader is replaced after the broker session times out.** With the
  default `broker.session.timeout.ms`, a killed leader is replaced after
  about ten seconds; a stopped one hands leadership over as it shuts down.
- **Each broker's output is kept.** It is copied to `logs/kafka-broker-N.log`
  in the run directory, or `logs/kafka-broker.log` for a single broker.

## Safety rules

- **The shared broker is refused.** A specification naming loopback port 9092
  (`127.0.0.1`, `localhost` or `[::1]`) is rejected, and the private backend
  never binds that port.
- **Cleanup is by exact name.** A run removes the container, processes and
  directory it created. Before starting, it also removes what a killed run
  left: only directories named `kenshou-kafka-*` whose recorded owner process
  is dead, only the container named in them, and only the broker processes
  recorded in them that still run from that same directory. No process is
  ever found by its name.
- **Acknowledged means durable.** Private topics are created with
  `write.caching=false`, so a broker kill cannot lose an acknowledged record.
- **Listener and identity properties are reserved.** `brokerProps` cannot
  override listeners, log directories or node identity.

`remainingRunResources context` lists what the run still holds after
`withKafkaEnv` returns: its directory, its container, and any process started
from that directory. It is empty after a clean exit.

## Using it

Register the provider on the bundle and require the resource in a scenario:

```haskell
import Kenshou.Core.Env (requiresResource)
import Kenshou.Core.Resource.Types (legacyKafkaName)
import Kenshou.Env.Kafka

bundle = (mkBundle layer scenarios roles) {resources = [kafkaProvider]}

scenario = Scenario {requires = requiresResource legacyKafkaName, ...}

run context = do
  spec <- either (ioError . userError . Text.unpack) pure (kafkaEnvSpecFromRunSpec context)
  withKafkaEnv context spec \env -> do
    [topic] <- createTopics env [TopicSpec "orders" 3 mempty]
    ...
```

`BrokerAddress`, `TopicName`, `ConsumerGroupId` and `PartitionId` wrap the
same representations as the types of the same names in `hw-kafka-client` and
`rdkafka-hs`. Convert with `Data.Coerce.coerce`:

```haskell
import Data.Coerce (coerce)
import Kafka.Types qualified as Client
import Kenshou.Env.Kafka qualified as Fixture

clientBrokers :: [Fixture.BrokerAddress] -> [Client.BrokerAddress]
clientBrokers = coerce
```

## Where it sits in the harness

This package is a *service fixture*: it starts one external service for the
suites that ask for it. It is not one of the generic harness packages, and
none of them depends on it. `just plan-check` enforces that. See
[ADR-25](../docs/adr/0025-ship-service-fixtures-as-packages-outside-the-generic-set.md).
