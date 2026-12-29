+++
title = "OCI Queue"
availability = "v2.22+"
maintainer = "Community"
category = "Messaging"
description = "Scale applications based on Oracle Cloud Infrastructure (OCI) Queue."
go_file = "oci_queue_scaler"
+++

### Trigger Specification

This specification describes the `oci-queue` trigger that scales based on the number of messages in an [Oracle Cloud Infrastructure (OCI) Queue](https://docs.oracle.com/en-us/iaas/Content/queue/overview.htm).

```yaml
triggers:
- type: oci-queue
  metadata:
    # Required
    queueId: ocid1.queue.oc1.ap-tokyo-1.<unique_id>
    region: ap-tokyo-1
    # Optional
    queueLength: "5"             # Default: "5"
    activationQueueLength: "0"   # Default: "0"
    includeInFlight: "false"     # Default: "false"
    channelId: ""
    messagesEndpoint: ""
```

**Parameter list:**

- `queueId` - [OCID](https://docs.oracle.com/en-us/iaas/Content/General/Concepts/identifiers.htm) of the queue.
- `region` - OCI region of the queue, for example `ap-tokyo-1`. (This value can also be provided through `TriggerAuthentication`)
- `queueLength` - Target number of messages per replica. Example: if one pod can handle 10 messages, set the queue length target to 10. If the queue has 30 messages, the scaler scales to 3 pods. (Default: `5`, Optional)
- `activationQueueLength` - Target value for activating the scaler. Learn more about activation [here](./../concepts/scaling-deployments.md#activating-and-scaling-thresholds). (Default: `0`, Optional)
- `includeInFlight` - Whether to include in-flight messages (messages that have been received by a consumer but not yet deleted) in the queue length. (Values: `true`, `false`, Default: `false`, Optional)
- `channelId` - ID of a [channel](https://docs.oracle.com/en-us/iaas/Content/queue/channels.htm) of the queue. When set, only the messages of this channel are counted. (Optional)
- `messagesEndpoint` - Messages endpoint of the queue, for example `https://cell-1.queue.messaging.ap-tokyo-1.oci.oraclecloud.com`. When it is not set, KEDA looks it up once with the `GetQueue` API when the scaler is created. (Optional)

> For the purposes of scaling, the queue length is the number of visible messages of the queue (or of the channel, when `channelId` is set). When `includeInFlight` is `true`, the number of in-flight messages is added to it.

> KEDA builds the endpoint for the `GetQueue` lookup from the list of regions known to the OCI Go SDK. If the SDK doesn't know your region (for example some OCI Dedicated Region or Alloy regions), the lookup is sent to the default `oraclecloud.com` domain and fails. In that case, set `messagesEndpoint`.

### Authentication Parameters

You can use `TriggerAuthentication` CRD to configure the authentication with an [OCI API signing key](https://docs.oracle.com/en-us/iaas/Content/API/Concepts/apisigningkey.htm). The credentials are read from the `TriggerAuthentication` only, they can't be set in the trigger metadata.

**API key based authentication:**

- `tenancyOcid` - OCID of the tenancy.
- `userOcid` - OCID of the user the API key belongs to.
- `fingerprint` - Fingerprint of the API key.
- `privateKey` - Private key of the API key, in PEM format.
- `privateKeyPassphrase` - Passphrase of the private key. (Optional, only required when the private key is encrypted)
- `region` - OCI region of the queue. (Optional, can be set in the trigger metadata instead)

> Pod identity providers (OKE Workload Identity, instance principal) are not supported yet.

The user needs the `read` permission on the queue, which allows the `GetQueue` and `GetStats` APIs. For example:

```text
allow group <group_name> to read queues in compartment <compartment_name>
```

To limit the permission to a single queue:

```text
allow group <group_name> to read queues in compartment <compartment_name> where target.queue.id = '<queue_ocid>'
```

See [Queue Policies](https://docs.oracle.com/en-us/iaas/Content/queue/policy-reference.htm) for more details.

### Example

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: oci-queue-secret
  namespace: keda-test
type: Opaque
stringData:
  tenancyOcid: <tenancy_ocid>
  userOcid: <user_ocid>
  fingerprint: <fingerprint>
  privateKey: |
    <private key in PEM format>
---
apiVersion: keda.sh/v1alpha1
kind: TriggerAuthentication
metadata:
  name: keda-trigger-auth-oci-queue
  namespace: keda-test
spec:
  secretTargetRef:
  - parameter: tenancyOcid
    name: oci-queue-secret
    key: tenancyOcid
  - parameter: userOcid
    name: oci-queue-secret
    key: userOcid
  - parameter: fingerprint
    name: oci-queue-secret
    key: fingerprint
  - parameter: privateKey
    name: oci-queue-secret
    key: privateKey
---
apiVersion: keda.sh/v1alpha1
kind: ScaledObject
metadata:
  name: oci-queue-scaledobject
  namespace: keda-test
spec:
  scaleTargetRef:
    name: consumer-deployment
  minReplicaCount: 0
  maxReplicaCount: 10
  triggers:
  - type: oci-queue
    authenticationRef:
      name: keda-trigger-auth-oci-queue
    metadata:
      queueId: ocid1.queue.oc1.ap-tokyo-1.<unique_id>
      region: ap-tokyo-1
      queueLength: "5"
```
