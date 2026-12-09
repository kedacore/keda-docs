+++
title = "KEDA Metrics Server"
description = "Details on KEDA Metrics Server"
weight = 100
+++

## Using plaintext gRPC with an explicit proxy

The metrics adapter uses mutual TLS by default when it calls the KEDA operator's internal gRPC Metrics Service. If your service mesh handles TLS between explicit proxies, you can configure KEDA to use cleartext HTTP/2 (h2c) on the application-facing hops.

For a Helm installation, use:

```yaml
metricsService:
  insecurePlaintext: true
```

For a manifest-based installation, add `--metrics-service-insecure-plaintext=true` to both the operator and metrics adapter. Configure the proxies to accept and forward gRPC over cleartext HTTP/2 on the KEDA-facing hops. If the adapter must dial a proxy directly, set `--metrics-service-address` to the proxy address. Use `--metrics-service-grpc-authority` if the proxy routes using a specific HTTP/2 authority.

This option removes encryption and peer authentication from the KEDA gRPC endpoints. Restrict direct access to the operator's gRPC port (9666 by default) to the trusted proxy or adapter as appropriate for your topology. The HTTPS connection from the Kubernetes API server to the adapter, admission webhook TLS, and certificate settings are unchanged.

Change both endpoints together when enabling or reverting this option. External metric requests can fail temporarily while the deployments are running in different modes.

## Querying metrics exposed by KEDA Metrics Server

The metrics exposed by KEDA Metrics Server can be queried directly using `kubectl`:

```bash
kubectl get --raw "/apis/external.metrics.k8s.io/v1beta1"
```

This will return a json with the list of metrics exposed by KEDA (external metrics only):

```json
{
  "kind": "APIResourceList",
  "apiVersion": "v1",
  "groupVersion": "external.metrics.k8s.io/v1beta1",
  "resources": [
    {
      "name": "externalmetrics",
      "singularName": "",
      "namespaced": true,
      "kind": "ExternalMetricValueList",
      "verbs": [
        "get"
      ]
    }
  ]
}
```

In order to query a specific metric value, you also can do it using `kubectl`:

```bash
kubectl get --raw "/apis/external.metrics.k8s.io/v1beta1/namespaces/YOUR_NAMESPACE/YOUR_METRIC_NAME?labelSelector=scaledobject.keda.sh%2Fname%3D{SCALED_OBJECT_NAME}"
```

At this point, you should take in consideration that KEDA metrics are namespaced, this means that you have to specify the namespace where the `ScaledObject` is placed inside.

For example, if you want to get the value of the metric named `s1-rabbitmq-queueName2`, that is used by ScaledObject named `my-scaled-object` in namespace `sample-ns`, the query will be like this:

```bash
kubectl get --raw "/apis/external.metrics.k8s.io/v1beta1/namespaces/sample-ns/s1-rabbitmq-queueName2?labelSelector=scaledobject.keda.sh%2Fname%3Dmy-scaled-object"
```

And it will show a json like this:

```json
{
  "kind": "ExternalMetricValueList",
  "apiVersion": "external.metrics.k8s.io/v1beta1",
  "metadata": {},
  "items": [
    {
      "metricName": "s1-rabbitmq-queueName2",
      "metricLabels": null,
      "timestamp": "2021-10-20T10:48:17Z",
      "value": "0"
    }
  ]
}
```

> **Note:** There are 2 exceptions in querying metrics and those are `cpu` and `memory` scalers. When KEDA creates the HPA object, it uses standard `cpu` and `memory` metrics from the Kubernetes Metrics Server. If you want to query these 2 specific values, you should do it using `/apis/metrics.k8s.io/v1beta1` instead of `/apis/external.metrics.k8s.io/v1beta1`.

## How to get metric names from ScaledObject

During its work, KEDA updates each ScaledObject with some relevant information which it needs to work. Part of that information is metric names generated from the triggers inside the own ScaledObject.

You can recover the metric names from a ScaledObject using `kubectl`:

```bash
 kubectl get scaledobject SCALEDOBJECT_NAME -n NAMESPACE -o jsonpath={.status.externalMetricNames}
```
