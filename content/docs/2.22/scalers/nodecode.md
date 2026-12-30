+++
title = "Nodecode"
availability = "v2.22+"
maintainer = "Foresight Labs"
category = "Metrics"
description = "Scale applications based on the requests left on a Nodecode API account."
go_file = "nodecode_scaler"
+++

### Trigger Specification

This specification describes the `nodecode` trigger that scales based on the requests left on a [Nodecode](https://nodecode.ai/docs/pricing) API account. The scaler calls `GET /v1/usage` with the account's API key and reads `plan.left`, the number of requests left in the current plan period.

```yaml
triggers:
  - type: nodecode
    metadata:
      # Required: API key, made at https://nodecode.ai/account/keys
      apiKey: "sk-nc-..."
      # Optional: Target number of requests left per replica
      targetRequestsLeft: "1000"
      # Optional: Requests left above which the scaler is active
      activationRequestsLeft: "200"
```

**Parameter list:**

- `apiKey` - A Nodecode API key. Keys start with `sk-nc-` and are made at <https://nodecode.ai/account/keys>.
- `nodecodeAPIURL` - Base URL of the Nodecode API. (Default: `https://api.nodecode.ai/v1`, Optional)
- `targetRequestsLeft` - Target value for the number of requests left. The desired replica count is the requests left divided by this value, rounded up. (Default: `1000`, Optional)
- `activationRequestsLeft` - Number of requests left above which the scaler is active. Below it, KEDA scales the workload to zero. Learn more about activation [here](./../concepts/scaling-deployments.md#activating-and-scaling-thresholds). (Default: `0`, Optional)
- `unsafeSsl` - Skip TLS verification when the Nodecode API is served with a certificate the scaler does not trust. (Values: `true`, `false`, Default: `false`, Optional)

### Authentication Parameters

You can use `TriggerAuthentication` CRD to configure the authentication with an `apiKey`.

- `apiKey` - A Nodecode API key.

### Example

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: nodecode-secret
  namespace: my-project
type: Opaque
data:
  apiKey: c2stbmMtc2VjcmV0Cg== # base64 encoding of the Nodecode API key
---
apiVersion: keda.sh/v1alpha1
kind: TriggerAuthentication
metadata:
  name: keda-trigger-auth-nodecode
  namespace: my-project
spec:
  secretTargetRef:
    - parameter: apiKey
      name: nodecode-secret
      key: apiKey
---
apiVersion: keda.sh/v1alpha1
kind: ScaledObject
metadata:
  name: nodecode-scaledobject
  namespace: my-project
spec:
  maxReplicaCount: 10
  scaleTargetRef:
    name: worker
  triggers:
    - type: nodecode
      metadata:
        targetRequestsLeft: "1000"
      authenticationRef:
        name: keda-trigger-auth-nodecode
```
