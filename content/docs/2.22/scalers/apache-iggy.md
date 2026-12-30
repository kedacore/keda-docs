+++
title = "Apache Iggy"
availability = "v2.22+"
maintainer = "Community"
category = "Messaging"
description = "Scale applications based on an Apache Iggy consumer group lag."
go_file = "apache_iggy_scaler"
+++

> **Notice:**
>
> - By default, the number of replicas will not exceed:
>   - The number of partitions on the topic, or the number selected by `partitionLimitation` if it is set;
>   - `maxReplicaCount` specified in `ScaledObject`/`ScaledJob`. If not specified, then the default value of `maxReplicaCount` is taken into account;
>   - The number of partitions with non-zero lag if `limitToPartitionsWithLag` is set to `true`
> - If `maxReplicaCount` is set to more than the number of partitions, the scaler won't scale up to it. See `allowIdleConsumers` below to disable this default behavior.
> - This is so because if there are more consumers than the number of partitions in a topic, then extra consumers will have to sit idle.
> - Requires Apache Iggy server 0.10.0 or later.

### Trigger Specification

This specification describes the `apache-iggy` trigger that scales based on consumer group lag for an Apache Iggy topic.

```yaml
triggers:
- type: apache-iggy
  metadata:
    serverAddress: iggy-server.default.svc.cluster.local:8090
    streamId: my-stream
    topicId: my-topic
    consumerGroupId: my-group
    lagThreshold: '5'
    activationLagThreshold: '3'
    allowIdleConsumers: 'false'
    scaleToZeroOnInvalidOffset: 'false'
    excludePersistentLag: 'false'
    limitToPartitionsWithLag: 'false'
    ensureEvenDistributionOfPartitions: 'false'
    partitionLimitation: '0,1,10-20,31'
    tls: enable
    unsafeSsl: 'false'
```

**Parameter list:**

- `serverAddress` - The TCP address of the Iggy server (e.g., `iggy-server.default.svc.cluster.local:8090`).
- `streamId` - Name or numeric ID of the Iggy stream.
- `topicId` - Name or numeric ID of the Iggy topic.
- `consumerGroupId` - Name or numeric ID of the consumer group used for checking the offset on the topic and processing the related lag.
- `lagThreshold` - Target value for the total lag (sum of all partition lags) to trigger scaling actions. (Default: `10`, Optional)
- `activationLagThreshold` - Target value for activating the scaler. Learn more about activation [here](./../concepts/scaling-deployments.md#activating-and-scaling-thresholds). (Default: `0`, Optional)
- `allowIdleConsumers` - When set to `true`, the number of replicas can exceed the number of partitions, allowing for idle consumers. Cannot be `true` when `limitToPartitionsWithLag` is `true`, and has no effect when `ensureEvenDistributionOfPartitions` is `true`. (Default: `false`, Optional)
- `scaleToZeroOnInvalidOffset` - This parameter controls what the scaler does when the consumer group has no committed offset for a partition. If `false` (the default), the partition counts as a lag of 1, so at least one consumer stays up when the number of partitions is higher than `activationLagThreshold`. If `partitionLimitation` is set, only the selected partitions are counted. If `true`, the lag is the number of messages in the partition, so an empty partition does not keep a consumer running. (Default: `false`, Optional)
- `excludePersistentLag` - When set to `true`, the scaler will exclude partition lag for partitions where the offset committed by the consumer group has not changed since the previous polling cycle. This parameter is useful to prevent scaling due to partitions where the next message cannot be consumed. The excluded lag still counts towards activation. If `false` (the default), the scaler will include all consumer lag in all partitions as per normal. (Default: `false`, Optional)
- `limitToPartitionsWithLag` - When set to `true`, the number of replicas will not exceed the number of partitions having non-zero lag. `allowIdleConsumers` and `ensureEvenDistributionOfPartitions` cannot be `true` when this parameter is `true`. (Default: `false`, Optional)
- `ensureEvenDistributionOfPartitions` - When set to `true`, the scaler will ensure that the number of replicas is a factor of the partition count for balanced assignment. If `partitionLimitation` is set, only the selected partitions are counted. Cannot be `true` when `limitToPartitionsWithLag` is `true`. (Default: `false`, Optional)
- `partitionLimitation` - Comma separated list of partition ids to scope the scaling on. Allowed patterns are `x,y` and/or ranges `x-y`. If set, the scaler only takes these ids into account when it calculates the lag, activation and the number of replicas. Partition ids start at 0. (Default: All partitions, Optional)
- `tls` - To connect to the Iggy server over TLS, set this to `enable`. (Values: `enable`, `disable`, Default: `disable`, Optional). This parameter could also be specified in `tls` in TriggerAuthentication. If specified in both ScaledObject and TriggerAuthentication, the value in ScaledObject takes precedence.
- `unsafeSsl` - Skip validation of the server certificate. Requires `tls` to be `enable`. (Values: `true`, `false`, Default: `false`, Optional)

### Authentication Parameters

You can use `TriggerAuthentication` CRD to configure the authentication. Apache Iggy supports two authentication methods: username/password and personal access token. You must provide exactly one of these methods.

**Username/Password authentication:**

- `username` - Username for authentication.
- `password` - Password for authentication.

**Personal Access Token authentication:**

- `accessToken` - Personal access token for authentication.

**TLS:**

- `tls` - To connect to the Iggy server over TLS, set this to `enable`. (Values: `enable`, `disable`, Default: `disable`, Optional)
- `ca` - Certificate authority, in PEM format, used to validate the server certificate. Requires `tls` to be `enable`. (Optional)

When `ca` is set, KEDA writes it to a file under `/tmp/iggy`, so the `keda-operator` container needs a writable volume mounted there. If you use YAML declarations to deploy KEDA, add these fields under `spec.template.spec` of the existing `keda-operator` Deployment. This is not a complete manifest:

```yaml
containers:
- name: keda-operator
  volumeMounts:
  - mountPath: /tmp/iggy
    name: temp-iggy-vol
volumes:
- name: temp-iggy-vol
  emptyDir: {}
```

If you use Helm Charts to deploy KEDA, set these values instead:

```yaml
volumes:
  keda:
    extraVolumeMounts:
    - mountPath: /tmp/iggy
      name: temp-iggy-vol
    extraVolumes:
    - name: temp-iggy-vol
      emptyDir: {}
```

### New Consumer Groups

When a new consumer group has no committed offsets, the scaler returns a lag of 1 per partition. This keeps at least one replica running as long as the number of partitions is higher than `activationLagThreshold`. With `activationLagThreshold: '3'`, for example, a topic with 3 partitions stays at 0 replicas. If `partitionLimitation` is set, only the selected partitions are counted, so a topic with 10 partitions and `partitionLimitation: '0,1'` also stays at 0. Set `scaleToZeroOnInvalidOffset` to `true` to count the messages in each partition instead. The deployment can then stay at 0 replicas while the topic is empty, and scales up when the number of waiting messages is higher than `activationLagThreshold`.

### The `ensureEvenDistributionOfPartitions` Property

When scaling consumers, you may want to ensure that all partitions are consumed equally. Without this parameter, the scaler only uses the number of partitions as an upper limit, which could lead to uneven partition distribution across consumers. When `ensureEvenDistributionOfPartitions` is enabled, the scaler ensures that the number of replicas it asks for is always a factor of the partition count.

Two other settings affect this:

- If `partitionLimitation` is set, only the selected partitions are counted. With 3 partitions selected from a topic with 10, the scaler asks for `1` or `3` consumers.
- `minReplicaCount` and `maxReplicaCount` still apply. If the scaler asks for 5 consumers and `maxReplicaCount` is 3, 3 consumers run and the partitions are not evenly distributed.

Consider for example a topic with `10` partitions. In this case the ideal consumer count should always be `1, 2, 5, 10`. Running any other number of consumers would cause an uneven distribution.

Below are some examples of what the scaling decision would look like. Consider `10` partitions and a lag threshold of `10` as the configuration default.

- For lag between `1 -> 10` we would be running `1` consumer
- For lag between `11 -> 20` we would be running `2` consumers
- For lag between `21 -> 50` we would be running `5` consumers
- For lag higher than `50` we would be running `10` consumers

### Example

These examples connect over TLS, so the Iggy server must have TLS enabled. Without `tls: enable`, the credentials are sent unencrypted.

#### Using username/password authentication

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: keda-iggy-secrets
  namespace: default
data:
  username: aWdneQ==       # base64 encoded
  password: aWdneQ==       # base64 encoded
---
apiVersion: keda.sh/v1alpha1
kind: TriggerAuthentication
metadata:
  name: keda-trigger-auth-iggy-credential
  namespace: default
spec:
  secretTargetRef:
  - parameter: username
    name: keda-iggy-secrets
    key: username
  - parameter: password
    name: keda-iggy-secrets
    key: password
---
apiVersion: keda.sh/v1alpha1
kind: ScaledObject
metadata:
  name: iggy-scaledobject
  namespace: default
spec:
  scaleTargetRef:
    name: my-deployment
  pollingInterval: 30
  triggers:
  - type: apache-iggy
    metadata:
      serverAddress: iggy-server.default.svc.cluster.local:8090
      streamId: my-stream
      topicId: my-topic
      consumerGroupId: my-group
      tls: enable
      # Optional
      lagThreshold: "50"
    authenticationRef:
      name: keda-trigger-auth-iggy-credential
```

#### Using personal access token authentication

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: keda-iggy-secrets
  namespace: default
data:
  accessToken: bXktdG9rZW4=   # base64 encoded
---
apiVersion: keda.sh/v1alpha1
kind: TriggerAuthentication
metadata:
  name: keda-trigger-auth-iggy-credential
  namespace: default
spec:
  secretTargetRef:
  - parameter: accessToken
    name: keda-iggy-secrets
    key: accessToken
---
apiVersion: keda.sh/v1alpha1
kind: ScaledObject
metadata:
  name: iggy-scaledobject
  namespace: default
spec:
  scaleTargetRef:
    name: my-deployment
  pollingInterval: 30
  triggers:
  - type: apache-iggy
    metadata:
      serverAddress: iggy-server.default.svc.cluster.local:8090
      streamId: my-stream
      topicId: my-topic
      consumerGroupId: my-group
      tls: enable
      # Optional
      lagThreshold: "50"
    authenticationRef:
      name: keda-trigger-auth-iggy-credential
```

#### Using TLS with a custom certificate authority

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: keda-iggy-secrets
  namespace: default
data:
  accessToken: bXktdG9rZW4=   # base64 encoded
  ca: <your base64 encoded CA certificate>
---
apiVersion: keda.sh/v1alpha1
kind: TriggerAuthentication
metadata:
  name: keda-trigger-auth-iggy-credential
  namespace: default
spec:
  secretTargetRef:
  - parameter: accessToken
    name: keda-iggy-secrets
    key: accessToken
  - parameter: ca
    name: keda-iggy-secrets
    key: ca
---
apiVersion: keda.sh/v1alpha1
kind: ScaledObject
metadata:
  name: iggy-scaledobject
  namespace: default
spec:
  scaleTargetRef:
    name: my-deployment
  pollingInterval: 30
  triggers:
  - type: apache-iggy
    metadata:
      serverAddress: iggy-server.default.svc.cluster.local:8090
      streamId: my-stream
      topicId: my-topic
      consumerGroupId: my-group
      tls: enable
      # Optional
      lagThreshold: "50"
    authenticationRef:
      name: keda-trigger-auth-iggy-credential
```
