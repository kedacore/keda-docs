+++
title = "Troubleshooting API Server Throttling"
description = "Learn how to troubleshoot and resolve KEDA API server throttling issues"
weight = 500
+++

# Troubleshooting KEDA API Server Throttling

If you are experiencing messages like "Waited for ... due to client-side throttling" in your KEDA operator logs, it indicates that the Kubernetes client inside the KEDA operator is limiting its own request rate (client-side throttling), which does not by itself mean the API server is overloaded. This can happen in environments with a large number of `ScaledObject` resources.

KEDA provides several command-line flags to control its interaction with the Kubernetes API server. Adjusting these flags can help alleviate client-side throttling.

## Key Configuration Parameters

The following flags are relevant for tuning KEDA's API server interaction:

*   `--kube-api-qps` (Default: `20.0`): This flag sets the maximum queries per second (QPS) that the KEDA operator can make to the Kubernetes API server.
*   `--kube-api-burst` (Default: `30`): This flag sets the maximum burst of requests that the KEDA operator can make to the Kubernetes API server.

The following env variable is relevant for tuning KEDA's API server interaction:

*   `KEDA_SCALEDOBJECT_CTRL_MAX_RECONCILES` (Default: `5`): This environment variable determines the maximum number of `ScaledObject` resources that the KEDA operator will reconcile concurrently.

## Recommendation for Adjusting Flags

In environments with a large number of `ScaledObject` resources (e.g., 400 or more), the default values for these parameters might be too low.

It is recommended to experiment with increasing the values of these parameters:

*   **`--kube-api-qps` and `--kube-api-burst`**: Increasing these values allows the KEDA operator to make more requests to the API server per unit of time.
    *   Consider starting by doubling the default values (e.g., set `--kube-api-qps=40` and `--kube-api-burst=60`).
    *   Monitor the impact on both KEDA's performance and the API server's load.
*   **`KEDA_SCALEDOBJECT_CTRL_MAX_RECONCILES`**: Increasing this value allows KEDA to process more `ScaledObject` resources in parallel. However, this will also increase the overall load on the API server.
    *   Consider a moderate increase (e.g., to `10`).
    *   Observe the performance and API server load.

## Important Considerations

*   **API Server Load:** Increasing these parameters will inevitably increase the load on the Kubernetes API server. It is crucial to monitor the API server's performance (CPU, memory, request latency) after making these changes to ensure it is not being overwhelmed.
*   **Gradual Adjustments:** Make adjustments to these parameters gradually. Monitor the system's behavior closely after each change. This iterative approach will help in finding the optimal values for your specific environment.
*   **Throttling vs. Server Overload:** While these adjustments can help with client-side throttling, if the API server itself is overloaded, these changes might exacerbate the problem. Ensure your Kubernetes API server has sufficient resources (CPU, memory) to handle the increased load.

## How to Apply Changes

These flags are typically set when deploying the KEDA operator. You will need to update the KEDA operator's deployment manifest (e.g., its `Deployment` YAML) to include these flags in the `args` section of the operator container.

**Example (partial Deployment YAML):**

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: keda-operator
  namespace: keda # Or your KEDA installation namespace
spec:
  template:
    spec:
      containers:
      - name: keda-operator # Or keda-metrics-apiserver, depending on which component is throttled
        args:
        - "--kube-api-qps=40"
        - "--kube-api-burst=60"
        env:
        - name: KEDA_SCALEDOBJECT_CTRL_MAX_RECONCILES
          value: "10"
        # ... other existing arguments for the KEDA operator
```

## Creating Hundreds of ScaledObjects at Once (KEDA 2.20.2 and later)

Since KEDA 2.20.2 the operator mirrors the HPA's `ScalingActive` condition into an `HPAActive` condition on each `ScaledObject`. A newly created `ScaledObject` therefore typically costs one extra status write, made when `HPAActive` is first set or changes, and it shares the `--kube-api-qps` budget with HPA creation. This is a one-time cost at creation: in steady state the operator skips status updates when nothing has changed. When many `ScaledObject` resources are created together, their HPAs appear later than on KEDA 2.20.1.

The table shows the time from `ScaledObject` creation to HPA creation (p95) on a kind cluster running Kubernetes 1.35. 500 `ScaledObject` resources were applied at once, each with an inactive trigger and a `Deployment` at zero replicas, with two runs per setting:

| Operator flags | KEDA 2.20.1 | KEDA 2.20.2 |
|---|---|---|
| default (`--kube-api-qps=20`, `--kube-api-burst=30`) | 210 s, 210 s | 231 s, 232 s |
| `--kube-api-qps=40`, `--kube-api-burst=60` | 95 s, 103 s | 108 s, 111 s |

Doubling both flags roughly halves the time on both versions and halves the extra delay of the new status write (about 21 s to about 11 s), but it does not remove it, because the extra requests still use the same budget. If you create hundreds of `ScaledObject` resources in one go, raise `--kube-api-qps` and `--kube-api-burst` as shown in the example under How to Apply Changes, and watch the API server load. Absolute times depend on your cluster and API server capacity.

## Status Update Optimization

KEDA releases that include this optimization reduce unnecessary ScaledObject status updates (check the CHANGELOG linked below for the release that introduced it, as it may not be in older versions). The operator:

- **Compares condition states**: Before updating status, KEDA compares the new conditions (Type, Status, Reason, and Message) with existing ones
- **Skips redundant updates**: Status updates are only performed when conditions have actually changed
- **Handles edge cases**: Properly distinguishes between empty condition sets and initialized conditions with 'Unknown' status

This optimization is particularly beneficial in environments with many ScaledObjects, as it can significantly reduce the number of API calls made by the KEDA operator, helping to prevent API server throttling issues described above.

For the most up-to-date information about this optimization, refer to the [KEDA CHANGELOG](https://github.com/kedacore/keda/blob/main/CHANGELOG.md).

## Expected Impact

With proper configuration and built-in optimizations, users typically experience:

- **Reduced throttling messages**: Fewer "client-side throttling" warnings in KEDA operator logs
- **Fewer redundant writes**: Fewer unchanged ScaledObject status updates sent to the Kubernetes API server. Raising the QPS, burst or reconcile limits allows more requests, so watch API server load after changing them
- **Improved performance**: Better responsiveness in environments with 100+ ScaledObjects
- **More stable scaling**: Consistent autoscaling behavior without throttling-related delays

## Additional Troubleshooting

By carefully tuning these parameters and leveraging KEDA's built-in optimizations, you should be able to reduce or eliminate the client-side throttling experienced by the KEDA operator. If throttling persists even after these adjustments, consider:

- Further investigation into the API server's capacity and resource allocation
- Reviewing your ScaledObject configurations for potential optimizations
- Consulting the KEDA community for environment-specific guidance

If issues continue, potential code-level optimizations within KEDA might be necessary, and feedback to the KEDA project maintainers would be valuable.