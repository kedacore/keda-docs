+++
title = "Integrate with Prometheus"
description = "Overview of all Prometheus metrics that KEDA provides"
availability = "v2.0+"
project = "Prometheus"
+++

## Prometheus Exporter Metrics

The HTTP and gRPC duration histograms listed below expose `_bucket`, `_sum` and `_count` series. Each `_bucket` series has an additional `le` label specifying the inclusive upper bound of that bucket in seconds, including `+Inf` for the bucket containing all observations. The `_sum` and `_count` series retain the metric's other labels but do not have an `le` label.

When aggregating `_bucket` series for `histogram_quantile()`, keep `le` in the grouping labels so the bucket boundaries are preserved. This applies to both the Operator and Metrics Adapter histograms.

### Operator

The KEDA Operator exposes Prometheus metrics which can be scraped on port `8080` at `/metrics`. The following metrics are being gathered:

- `keda_build_info` - Info metric, with static information about KEDA build like: version, git commit and Golang runtime info. Labels: `version`, `git_commit`, `goversion`, `goos` and `goarch`.
- `keda_scaler_active` - This metric marks whether the particular scaler is active (value == 1) or in-active (value == 0). Labels: see [scaler metric labels](#scaler-metric-labels).
- `keda_scaled_object_paused` - This metric indicates whether a ScaledObject is paused (value == 1) or un-paused (value == 0). Labels: `namespace` and `scaledObject`.
- `keda_scaler_metrics_value` - The current value for each scaler's metric that would be used by the HPA in computing the target average. Labels: see [scaler metric labels](#scaler-metric-labels).
- `keda_scaler_metrics_latency_seconds` - The latency of retrieving current metric from each scaler. Labels: see [scaler metric labels](#scaler-metric-labels).
- `keda_scaler_detail_errors_total` - The number of errors encountered for each scaler. Labels: see [scaler metric labels](#scaler-metric-labels).
- `keda_scaler_empty_upstream_responses_total` - The number of times a scaler returned an empty response from its upstream source (e.g. a Prometheus query returning no results). Labels: `namespace`, `scaledResource`, `triggerName`, `metricName`, `resourceType` and `ignoreNullValues`.
- `keda_scaled_object_errors_total` - The number of errors that have occurred for each ScaledObject. Labels: `namespace` and `scaledObject`.
- `keda_scaled_job_errors_total` - The number of errors that have occurred for each ScaledJob. Labels: `namespace` and `scaledJob`.
- `keda_resource_registered_total` - Total number of KEDA custom resources per namespace for each custom resource type (CRD) handled by the operator. Labels: `type` (one of `scaled_object`, `scaled_job`, `trigger_authentication`, `cluster_trigger_authentication` or `cloudevent_source`) and `namespace`.
- `keda_trigger_registered_total` - Total number of triggers per trigger type handled by the operator. Labels: `type`, the trigger type, for example `prometheus`.
- `keda_internal_scale_loop_latency_seconds` - Total deviation (in seconds) between the expected execution time and the actual execution time for the scaling loop. This latency could be produced due to accumulated scalers latencies or high load. This is an internal metric. Labels: `namespace`, `type` (`scaledobject` or `scaledjob`) and `resource`, the name of the ScaledObject or ScaledJob.
- `keda_cloudeventsource_events_emitted_total` - Measured emitted cloudevents with destination of this emitted event (eventsink) and emitted state. Labels: `namespace`, `cloudeventsource`, `eventsink` and `state` (`emitted` or `failed`).
- `keda_cloudeventsource_events_queued` - The number of events that are in the emitting queue. Labels: `namespace`.
- `keda_scaler_http_requests_total` - Total number of outbound HTTP requests issued during scaler metric collection. Labels: `namespace`, `scaled_resource`, `scaler`, `trigger_name`, `metric_name` and `status_code` (the HTTP status code, or `error` when the request failed). These labels are always present, regardless of `--enable-high-cardinality-metrics-labels`.
- `keda_scaler_http_request_duration_seconds` - Histogram of the duration in seconds of outbound HTTP requests issued during scaler metric collection.
- `keda_grpc_client_started_total` - Total number of external scaler gRPC calls started by the client.
- `keda_grpc_client_handled_total` - Total number of external scaler gRPC calls completed by the client, regardless of success or failure.
- `keda_grpc_client_msg_received_total` - Total number of external scaler gRPC message receive attempts by the client.
- `keda_grpc_client_msg_sent_total` - Total number of external scaler gRPC message send attempts by the client.
- `keda_grpc_client_handling_seconds` - Histogram of external scaler gRPC call duration in seconds.
- `keda_internal_metricsservice_grpc_server_started_total` - Total number of RPCs started on the server.
- `keda_internal_metricsservice_grpc_server_handled_total` - Total number of RPCs completed on the server, regardless of success or failure.
- `keda_internal_metricsservice_grpc_server_msg_received_total` - Total number of RPC stream messages received on the server.
- `keda_internal_metricsservice_grpc_server_msg_sent_total` - Total number of gRPC stream messages sent by the server.
- `keda_internal_metricsservice_grpc_server_handling_seconds` - Histogram of response latency (seconds) of gRPC that had been application-level handled by the server.
- Metrics exposed by the `Operator SDK` framework as explained [here](https://sdk.operatorframework.io/docs/building-operators/golang/advanced-topics/#metrics).

> Note: When you deploy the KEDA Operator without any scalers deployed, the only metric you will see is `keda_build_info`. As you deploy scalers, you will start to see some of the metrics listed above but it is dependant on the types of scalers you have deployed.

By default, `keda_scaler_http_request_duration_seconds` is emitted with low-cardinality labels such as `scaler` and `status_code`. You can add the high-cardinality `namespace`, `scaled_resource`, `trigger_name`, and `metric_name` labels with `--enable-high-cardinality-metrics-labels=true` on the `keda-operator` deployment.

The external scaler gRPC client metrics include the `scaler`, `grpc_service`, `grpc_method`, and `grpc_type` labels. Completed calls also include `grpc_code`. When `--enable-high-cardinality-metrics-labels=true` is configured, they additionally include `namespace`, `scaled_resource`, `trigger_name`, and `metric_name`.

The message counters follow the upstream Prometheus gRPC middleware semantics: they include unary calls and count attempts, including errors and the final stream receive that returns EOF. For streaming calls, completion and duration are recorded when the stream ends; duration measures the full stream lifetime. The duration histogram uses the default Prometheus buckets (5 milliseconds through 10 seconds, plus the overflow bucket).

The `keda_internal_metricsservice_grpc_server_*` metrics have the `grpc_type`, `grpc_service` and `grpc_method` labels. `keda_internal_metricsservice_grpc_server_handled_total` also includes `grpc_code`.

#### Scaler metric labels

`keda_scaler_active`, `keda_scaler_metrics_value`, `keda_scaler_metrics_latency_seconds` and `keda_scaler_detail_errors_total` share the following labels:

- `namespace` - Namespace of the ScaledObject or ScaledJob.
- `scaledObject` - Name of the ScaledObject or ScaledJob that owns the trigger. Despite the label name, it also holds the name of a ScaledJob; use `type` to tell them apart.
- `scaler` - Name of the trigger, taken from the `name` field of the trigger. If the trigger has no name, it is derived from the scaler implementation, for example `prometheusScaler`.
- `triggerIndex` - Position of the trigger in the `triggers` list, starting at `0`.
- `metric` - Name of the metric exposed for the trigger.
- `type` - `scaledobject` or `scaledjob`.

When [scaling modifiers](../reference/scaledobject-spec.md#scalingmodifiers) are used, `keda_scaler_metrics_value` and `keda_scaler_active` also report the combined metric, with `scaler` set to `composite-metric`. For these samples `triggerIndex` is always `0` and does not identify a trigger, so filter on `scaler="composite-metric"` rather than on the index to tell them apart from the first trigger.

### Admission Webhooks

The KEDA Webhooks expose Prometheus metrics which can be scraped on port `8080` at `/metrics`. The following metrics are being gathered:

- `keda_webhook_scaled_object_validations_total` - The current value for scaled object validations. Labels: `namespace` and `action` (`create` or `update`).
- `keda_webhook_scaled_object_validation_errors_total` - The number of validation errors. Labels: `namespace`, `action` and `reason`, a short code for the validation that failed, for example `incorrect-replicas`, `incorrect-triggers` or `hpa-name-taken`.

### Metrics Server

The KEDA Metrics Adapter exposes Prometheus metrics which can be scraped on port `8080` at `/metrics`. The following metrics are being gathered:

- `keda_internal_metricsservice_grpc_client_started_total` - Total number of RPCs started on the client.
- `keda_internal_metricsservice_grpc_client_handled_total` - Total number of RPCs completed by the client, regardless of success or failure.
- `keda_internal_metricsservice_grpc_client_msg_received_total` - Total number of RPC stream messages received by the client.
- `keda_internal_metricsservice_grpc_client_msg_sent_total` - Total number of gRPC stream messages sent by the client.
- `keda_internal_metricsservice_grpc_client_handling_seconds` - Histogram of response latency (seconds) of the gRPC until it is finished by the application.
- Metrics exposed by the `Operator SDK` framework as explained [here](https://sdk.operatorframework.io/docs/building-operators/golang/advanced-topics/#metrics).
- Metrics exposed (prepended with `apiserver_`) by [Kubernetes API Server](https://kubernetes.io/docs/reference/instrumentation/metrics/)

The `keda_internal_metricsservice_grpc_client_*` metrics are emitted by the KEDA Metrics Adapter and are not controlled by `--enable-high-cardinality-metrics-labels`. They have the `grpc_type`, `grpc_service` and `grpc_method` labels, and `keda_internal_metricsservice_grpc_client_handled_total` also includes `grpc_code`.

## Premade Grafana dashboard

A premade [Grafana dashboard](https://github.com/kedacore/keda/tree/main/config/grafana/keda-dashboard.json) is available to visualize metrics exposed by the KEDA Metrics Adapter.

![KEDA Grafana dashboard](/img/grafana-dashboard.png)

The dashboard has two sections:

- Visualization of KEDA's metric server
- Visualization of the scale target and its changes in replicas scaled by KEDA

On top, the dashboard supports the following variables:

- datasource
- namespace
- scaledObject
- scaledJob
- scaler
- metric
