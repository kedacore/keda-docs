+++
title = "Cluster"
description = "Guidance & requirements for running KEDA in your cluster"
weight = 100
+++

## Requirements

### Kubernetes Compatibility

KEDA is community-supported. For all support options, see the [Support](/support/) page.

The tested window of Kubernetes versions with KEDA follows an "N-2" approach, which means each KEDA release is generally tested against N-2 Kubernetes minor versions at minimum.

However, maintainers can decide to extend this by testing more minor versions based on the required CRDs in use, but there is no guarantee.

As a reference, this compatibility matrix shows the Kubernetes versions tested for each KEDA version:

| KEDA | Kubernetes |
| --- | --- |
| v2.22 | TBD |
| v2.21 | v1.34 - v1.36 |
| v2.20 | v1.33 - v1.35 |
| v2.19 | v1.32 - v1.34 |
| v2.18 | v1.31 - v1.33 |
| v2.17 | v1.30 - v1.32 |
| v2.16 | v1.29 - v1.31 |
| v2.15 | v1.28 - v1.30 |
| v2.14 | v1.27 - v1.29 |
| v2.13 | v1.27 - v1.29 |
| v2.12 | v1.26 - v1.28 |
| v2.11 | v1.25 - v1.27 |
| v2.10 | v1.24 - v1.26 |
| v2.9 | v1.23 - v1.25 |
| v2.8 | v1.17 - v1.25 |
| v2.7 | v1.17 - v1.25 |

### Cluster Capacity

The KEDA runtime require the following resources in a production-ready setup:

| Deployment | CPU | Memory |
| --- | --- | --- |
| Admission Webhooks | Limit: 1, Request: 100m | Limit: 1000Mi, Request: 100Mi |
| Metrics Server | Limit: 1, Request: 100m | Limit: 1000Mi, Request: 100Mi |
| Operator | Limit: 1, Request: 100m | Limit: 1000Mi, Request: 100Mi |

These are used by default when deploying through YAML.

> 💡 For more info on CPU and Memory resource units and their meaning, see [this](https://kubernetes.io/docs/concepts/configuration/manage-resources-containers/#resource-units-in-kubernetes) link.

### Firewall

KEDA requires to be accessible inside the cluster to be able to autoscale.

Here is an overview of the required ports that need to be accessible for KEDA to work:

| Port | Why? | Remarks |
| --- | --- | --- |
| `443` | Used by Kubernetes API server to get metrics | Required for all platforms because it uses Control Plane &#8594; port 443 on the Service IP range communication. This is not applicable for Google Cloud. |
| `6443` | Used by Kubernetes API server to get metrics | Only required for Google Cloud because it uses Control Plane &#8594; port 6443 on the Pod IP range for communication |

## High Availability

KEDA does not provide full support for high-availability due to upstream limitations.

Here is an overview of all KEDA deployments and the HA notes:

| Deployment | Support Replicas | Note |
| --- | --- | --- |
| Metrics Server | 1 | You can run multiple replicas of our metrics sever, and it is recommended to add the `--enable-aggregator-routing=true` CLI flag to the kube-apiserver so that requests sent to our metrics servers are load balanced. However, [you can only run one active metric server in a Kubernetes cluster serving external.metrics.k8s.io](https://github.com/kubernetes-sigs/custom-metrics-apiserver/issues/70) which has to be the KEDA metric server. |
| Operator | 2 | While you can run multiple replicas of our operator, only one operator instance will be active. The rest will be standing by, which may reduce downtime during a failure. Multiple replicas will not improve the performance of KEDA, it could only reduce a downtime during a failover. |

## Initial Polling Jitter

When many ScaledObjects or ScaledJobs are created together, or the operator restarts, their polling loops can query event sources at nearly the same time. Initial polling jitter spreads the first evaluation of each loop across a configurable time window to reduce these bursts.

Set `--scale-loop-jitter-max` on the KEDA Operator, or set the `KEDA_SCALE_LOOP_JITTER_MAX` environment variable on its Deployment. The value is a non-negative Go duration, such as `10s` or `1m`. The default is `0s`, which disables jitter. An explicitly supplied command-line flag takes precedence over the environment variable.

For example, these Helm values enable a maximum jitter window of one minute:

```yaml
extraArgs:
  keda:
    scale-loop-jitter-max: 1m
```

Each loop receives a deterministic delay based on the object's UID. The delay is less than the smaller of its `pollingInterval` and `scale-loop-jitter-max`. With a `30s` polling interval and a `1m` maximum, the first evaluation is delayed by less than `30s`; subsequent evaluations retain the `30s` polling interval.

The delay applies whenever a polling loop starts or restarts, including object creation, operator restarts, specification changes, and resuming a paused ScaledObject. It can delay the first scale-from-zero evaluation or ScaledJob evaluation by this amount. Subsequent polls use the configured polling interval, and the HPA controller's synchronization interval is unchanged. External push scaler notifications are handled independently of this polling delay.

## HTTP Timeouts

Some scalers issue HTTP requests to external servers (i.e. cloud services). Each applicable scaler uses an HTTP client with its own request timeout, and clients with the same TLS verification mode share a connection pool. By default, each client times out HTTP requests after 3 seconds.

You can override this default by setting the `KEDA_HTTP_DEFAULT_TIMEOUT` environment variable on the KEDA operator deployment to your desired timeout in milliseconds.

> ⚠️ All applicable scalers will use this timeout, although some scalers allow you to override this global setting via the `timeout` parameter in the trigger metadata.

## HTTP Connection Pool

The KEDA operator provides these command-line flags for tuning the shared HTTP connection pools:

| Operator Flag | Default Value | Description |
| --- | --- | --- |
| `http-max-idle-conns` | `0` | Maximum number of idle HTTP connections across all hosts. Zero means no limit. |
| `http-max-idle-conns-per-host` | `1000` | Maximum number of idle HTTP connections retained per host. Must be greater than zero. |
| `http-idle-conn-timeout` | `90s` | Maximum time an idle HTTP connection remains in the pool. Must be greater than zero. |

The connection-pool flags can be configured through `extraArgs.keda`, for example:

```yaml
extraArgs:
  keda:
    http-max-idle-conns: 5000
    http-max-idle-conns-per-host: 500
    http-idle-conn-timeout: 2m
```

All applicable scalers use these settings. Per-scaler connection-pool settings are unsupported.

## HTTP Connection: Disable Keep Alive

Keep alive behaviour is enabled by default for every HTTP connection.

You can disable keep alive for every HTTP connection by adding the relevant environment variable to both the KEDA Operator and KEDA Metrics Server deployments:

```yaml
- env:
    KEDA_HTTP_DISABLE_KEEP_ALIVE: true
```

All applicable scalers use this keep alive behaviour. Setting per-scaler keep alive behaviour is currently unsupported.

## HTTP Proxies

Some scalers issue HTTP requests to external servers (i.e. cloud services). As certain companies require external servers to be accessed by proxy servers, adding the relevant environment variables to both the KEDA Operator, and KEDA Metrics Server deployments (HTTP_PROXY, HTTPS_PROXY, NO_PROXY, etc.) would allow the scaler to connect via the desired proxy.

```yaml
- env:
    HTTP_PROXY: http://proxy.server:port
    HTTPS_PROXY: http://proxy.server:port
    NO_PROXY: 10.0.0.0/8
```

## HTTP TLS min version

Our industry has seen an evolution of TLS versions and some are more secure than another. For example, TLS1.0 and TLS1.1 have known vulnerabilities.

By default, KEDA uses TLS1.2 as a minimum TLS version given it is the lowest version without vulnerabilities. However, if you need to support another version you can configure it by using the environment variable `KEDA_HTTP_MIN_TLS_VERSION`.

For example:

```yaml
- env:
    KEDA_HTTP_MIN_TLS_VERSION: TLS13
```

The following values are allowed: `TLS13`, `TLS12`, `TLS11` and `TLS10`.

## HTTP TLS Ciphersuite List

Some organizations have very specific security requirements and only permit a subset of TLS cipher suites for secure communications. In such scenarios, KEDA can be configured with a list of allowed cipher suites. The TLS handshake will select only from the list of allowed cipher suites using the environment variable `KEDA_HTTP_TLS_CIPHER_LIST`.

For example:

```yaml
- env:
    KEDA_HTTP_TLS_CIPHER_LIST: TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256,TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384
```

Allowed values are the names of the cipher suites returned by the Go `crypto/tls` module's `CipherSuites()` function. Invalid cipher suite names will be ignored. If not specified or if only invalid names are specified, the default cipher suites list will be used. Note: the Go TLS library ignores cipher suites specified by this option if TLS13 is used for `KEDA_HTTP_MIN_TLS_VERSION`.

## Service TLS min version

By default, KEDA uses TLS1.3 as a minimum TLS version for TLS-enabled services (such as gRPC & the webhook). However, if you need to use another version you can configure it by using the environment variable `KEDA_SERVICE_MIN_TLS_VERSION`.

For example:

```yaml
- env:
    KEDA_SERVICE_MIN_TLS_VERSION: TLS12
```

The following values are allowed: `TLS13` and `TLS12`.

If not specified, defaults to the value of `KEDA_HTTP_MIN_TLS_VERSION`.

## Service TLS Ciphersuite List

When making a TLS connection to a KEDA TLS-enabled service, the TLS handshake will select only from the list of allowed cipher suites using the environment variable `KEDA_SERVICE_TLS_CIPHER_LIST`.

For example:

```yaml
- env:
    KEDA_SERVICE_TLS_CIPHER_LIST: TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256,TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384
```

Allowed values are the names of the cipher suites returned by the Go `crypto/tls` module's `CipherSuites()` function. Invalid cipher suite names will be ignored. If not specified, defaults to the value of `KEDA_HTTP_TLS_CIPHER_LIST`. Note: the Go TLS library ignores cipher suites specified by this option if TLS13 is used for `KEDA_SERVICE_MIN_TLS_VERSION` (which is the default).

## Service CA trust

The gRPC connection between the KEDA Operator and the KEDA Metrics Server uses mutual TLS. Since KEDA v2.21.2, both sides by default trust only the CA bundle in `ca.crt` from the KEDA certificates directory (by default the `kedaorg-certs` secret). Earlier versions also trusted every CA in the container's system certificate store.

If you [use your own TLS certificates](./security#use-your-own-tls-certificates), make sure `ca.crt` contains the CA that issued `tls.crt` before you upgrade.

The previous behavior can be restored with the environment variable `KEDA_SERVICE_TRUST_SYSTEM_CA_POOL`. It has to be set on the containers of both the KEDA Operator and the KEDA Metrics Server:

```yaml
env:
  - name: KEDA_SERVICE_TRUST_SYSTEM_CA_POOL
    value: "true"
```

With the Helm chart, put the same entry in the top-level `env` value, which is applied to all KEDA components.

This is not recommended: with it, a certificate issued by any CA in the system store is accepted on this connection. Allowed values are `true` and `false`. If not specified, defaults to `false`.

## Kubernetes Client Parameters

The Kubernetes client config used within KEDA Operator and KEDA Metrics Adapter can be adjusted by passing the following command-line flags to the binary:

| Adapter Flag | Client Config Setting | Default Value | Description |
| --- | --- | --- | --- |
| kube-api-qps | cfg.QPS | 20.0 | Set the QPS rate for throttling requests sent to the apiserver |
| kube-api-burst | cfg.Burst | 30 | Set the burst for throttling requests sent to the apiserver |
| disable-compression | cfg.DisableCompression | true | Disable compression for response in k8s restAPI in client-go, see [this Kubernetes issue](https://github.com/kubernetes/kubernetes/issues/112296) for details |

## Kubernetes API Timeout

Set the `KEDA_KUBERNETES_API_TIMEOUT` environment variable on the KEDA Operator deployment to limit how long KEDA waits for Kubernetes API operations used by scaling loops.
When the timeout is reached, the current operation fails and KEDA can retry it during a later polling cycle.
The effective timeout is the ScaledObject or ScaledJob `pollingInterval` plus the value of `KEDA_KUBERNETES_API_TIMEOUT`. The value uses the Go duration format, such as `5s` or `1m`. When the environment variable is not set, the additional duration is `0s` and `pollingInterval` is the effective timeout.

The timeout applies to the following scaling-loop Kubernetes API operations:

- **Status updates for ScaledObjects and ScaledJobs:** KEDA stops waiting for the status update and logs an error. A later polling cycle can try the operation again. A status timeout does not undo scaling operations that already completed, and the failure condition might not be stored while the API server is unavailable.
- **ScaledObject scale-subresource operations:** If reading or updating the target's scale subresource times out, the current scaling attempt fails. KEDA reports the error in the scaling result and attempts to set the ScaledObject `Ready` condition to `False`; persisting that condition requires a separate status update, which can also time out.
- **ScaledJob Job creation:** KEDA stops creating Jobs when the operation times out. Jobs created before the timeout remain and are not rolled back, so only part of a requested batch might be created. KEDA reports the creation error in the scaling result, emits a warning event, and attempts to set the ScaledJob `Ready` condition to `False` with reason `KEDAJobCreateFailed`. If the following status update also fails, the condition might not appear on the ScaledJob.
- **ScaledJob Job deletion:** When deleting completed Jobs to enforce history limits, KEDA stops the current cleanup attempt if a deletion times out. Jobs deleted before the timeout remain deleted, and KEDA can retry the remaining cleanup during a later polling cycle.

This setting is useful when a temporary Kubernetes API server or network outage would otherwise keep a scaling loop waiting long after the API server becomes available again.

## High-Cardinality Metric Labels

KEDA can add high-cardinality labels to scaler HTTP request duration and external scaler gRPC client metrics. These labels are disabled by default and can be enabled on the KEDA Operator by passing the following command-line flag:

| Deployment | Flag | Default Value | Description |
| --- | --- | --- | --- |
| KEDA Operator | enable-high-cardinality-metrics-labels | false | Adds `namespace`, `scaled_resource`, `trigger_name`, and `metric_name` labels to scaler HTTP request duration and external scaler gRPC client metrics. |

When this flag is disabled, these metrics are still emitted with low-cardinality labels such as `scaler` and, for HTTP request duration, `status_code`. The scaler HTTP request counters keep their existing labels, and internal Metrics Service gRPC metrics are not controlled by this flag.

## gRPC Metrics Service Parameters

The gRPC Metrics Service is part of the KEDA Operator deployment and serves scaling events and metrics from the scalers over gRPC to the Metrics API Service, that in turn serves them to the Kubernetes API Server. The gRPC Metrics Service config used by the KEDA Metrics Adapter to connect to the KEDA Operator can be adjusted by passing the following command-line flags to the Adapter binary:

| Adapter Flag | Default Value | Description |
| --- | --- | --- |
| metrics-service-address | keda-operator.keda.svc.cluster.local:9666 | The address of the gRPC Metrics Service Server |
| metrics-service-grpc-authority | "" | Host Authority override for the Metrics Service if the Host Authority is not the same as the address used for the gRPC Metrics Service Server. This is required for mutual TLS when the identity of the adapter server as presented in its TLS certificate is not the same as the metrics-service-address |

## Configure `MaxConcurrentReconciles` for Controllers

To implement internal controllers KEDA uses the [controller-runtime project](https://github.com/kubernetes-sigs/controller-runtime), that enables configuration of [MaxConcurrentReconciles property](https://pkg.go.dev/sigs.k8s.io/controller-runtime/pkg/controller#Options), ie. the maximum number of concurrent reconciles which can be run for a controller.

KEDA Operator exposes properties for specifying `MaxConcurrentReconciles` for following controllers/reconcilers:

- `ScaledObjectReconciler` - responsible for watching and managing `ScaledObjects`, ie. validates input trigger specification, starts scaling logic and manages dependent HPA.
- `ScaledJobReconciler` - responsible for watching and managing `ScaledJobs` and dependent Kubernetes Jobs

KEDA Metrics Server exposes property for specifying `MaxConcurrentReconciles` for `MetricsScaledObjectReconciler`, that manages Metrics Names exposes by KEDA and which are being consumed by Kubernetes server and HPA controller.

To modify this properties you can set environment variables on both KEDA Operator and Metrics Server Deployments:

| Environment variable name | Deployment | Default Value | Affected reconciler |
| --- | --- | --- | --- |
| KEDA_SCALEDOBJECT_CTRL_MAX_RECONCILES | Operator | 5 | ScaledObjectReconciler |
| KEDA_SCALEDJOB_CTRL_MAX_RECONCILES | Operator | 1 | ScaledJobReconciler |

## Configure Leader Election

Like reconciliation, KEDA Operator also uses the [controller-runtime project](https://github.com/kubernetes-sigs/controller-runtime) for electing the leader replica. The following properties can be configured for the Operator Deployment:

- [`LeaseDuration`](https://pkg.go.dev/sigs.k8s.io/controller-runtime/pkg/manager#Options.LeaseDuration)
- [`RenewDeadline`](https://pkg.go.dev/sigs.k8s.io/controller-runtime/pkg/manager#Options.RenewDeadline)
- [`RetryPeriod`](https://pkg.go.dev/sigs.k8s.io/controller-runtime/pkg/manager#Options.RetryPeriod)

To specify values other than their defaults, you can set the following environment variables:

| Environment variable name | Deployment | Default Value | Manager Property |
| --- | --- | --- | --- |
| KEDA_OPERATOR_LEADER_ELECTION_LEASE_DURATION | Operator | 15s | LeaseDuration |
| KEDA_OPERATOR_LEADER_ELECTION_RENEW_DEADLINE | Operator | 10s | RenewDeadline |
| KEDA_OPERATOR_LEADER_ELECTION_RETRY_PERIOD | Operator | 2s | RetryPeriod |

## Restrict the Namespaces KEDA is Watching

By default, KEDA controller watches for events in all namespaces in Kubernetes cluster. However, this can be restricted by environment variable `WATCH_NAMESPACE`.
It accepts either a single namespace, list of namespaces separated by comma or an empty string that denotes all namespaces.

When a certain namespace is configured, and then a `ScaledObject` or `ScaledJob` is created in a different namespaces, it will be ignored by the operator.

Example:

```yaml
- env:
    WATCH_NAMESPACE: keda,production
```

## Restrict the Objects KEDA Reconciles by Label

By default, the KEDA controller reconciles every `ScaledObject`, `ScaledJob`, `TriggerAuthentication` and `ClusterTriggerAuthentication` it can see. Two independent environment variables let you restrict the set of reconciled objects by label:

- `WATCH_LABEL_SELECTOR`: filters `ScaledObject` and `ScaledJob` (and their derived `HorizontalPodAutoscaler` objects).
- `WATCH_LABEL_SELECTOR_FOR_TRIGGERAUTH`: filters `TriggerAuthentication` and `ClusterTriggerAuthentication`.

Both accept a standard Kubernetes label selector. When set, only objects matching the selector are reconciled. Non-matching objects are filtered out at the informer cache level (so they never enter the operator's memory) and at the controller predicate level. When unset or empty, no label filter is applied on that resource type.

The variables mirror `WATCH_NAMESPACE`, but filter by label instead of by namespace, and accept the same syntax as `kubectl get -l`:

- equality: `environment=production`
- set notation: `tier in (gold,silver)`, `!canary`

The two selectors are decoupled so that a cluster-scoped `ClusterTriggerAuthentication` can still be referenced by `ScaledObjects` running under operators scoped to different `WATCH_LABEL_SELECTOR` values. In that case, set `WATCH_LABEL_SELECTOR` per operator but leave `WATCH_LABEL_SELECTOR_FOR_TRIGGERAUTH` empty so every operator can see the shared CTA.

Example:

```yaml
- env:
    WATCH_LABEL_SELECTOR: "environment=production"
    WATCH_LABEL_SELECTOR_FOR_TRIGGERAUTH: ""
```

## Certificates used by KEDA Metrics Server

To learn more please refer to [security section](./security#use-your-own-tls-certificates)

## Restrict Secret Access

By default, KEDA requires adding `secrets` to the cluster role as following:

```yaml
- apiGroups:
    - ""
  resources:
    - external
    - pods
    - secrets
    - services
  verbs:
    - get
    - list
    - watch
```

However, this might lead to security risk (especially in production environment) since it will grant permission to read `secrets` from all namespaces.

To restrict `secret` access and limited to KEDA namespace, you could add `KEDA_RESTRICT_SECRET_ACCESS` as environment variable to both KEDA Operator and KEDA Metrics Server:

```yaml
env:
  - name: KEDA_RESTRICT_SECRET_ACCESS
    value: "true"
```

This allows you to omit `secrets` from the cluster role, which will disallow `TriggerAuthentication` to be used for your triggers if the `TriggerAuthentication` is using secrets. You can, however, still use `ClusterTriggerAuthentication`.

## Restrict Custom Resources

As KEDA supports scaling any workload inside the cluster, there is a non restrictive RBAC rule applied to all the cluster

```yaml
- apiGroups:
    - *
  resources:
    - */scale
  verbs:
    - get
    - list
    - patch
    - update
    - watch
- apiGroups:
    - *
  resources:
    - *
  verbs:
    - get
```

However, this might lead to security risk (especially in production environment) since it will grant permission to read `secrets` from all namespaces as well as any workload type across all the cluster.

To limit this permissions, you can review and adapt the RBAC generated by KEDA based on your necessities to only grant those permissions that you intentionally want to grant.

> Note: If you are using KEDA's helm chart, you can totally disable Custom Resources via `rbac.enabledCustomScaledRefKinds` or limit the current `*` setting only your needed resources via `rbac.scaledRefKinds`.

> It is always recommended to review the final generated role for KEDA components to ensure no broad permissions are assigned if the Helm template was customized. To quickly verify typical cases like blocked access to secrets, any tool used to analyze K8s RBAC can be used (e.g. https://github.com/aquasecurity/kubectl-who-can).

## Restrict the Scalers That Can Be Used

By default, every built-in scaler can be used. You can restrict which scaler trigger types a KEDA installation accepts with one of two flags, which take a comma-separated list of trigger types (the value of `spec.triggers[].type`, for example `kafka` or `prometheus`):

| Flag | Behavior |
| --- | --- |
| `--enabled-scalers` | Allow-list. Only the listed scaler types can be used. |
| `--disabled-scalers` | Deny-list. Every scaler type can be used except the listed ones. |

Use the allow-list to harden a cluster that only relies on a few scalers, so that a problem in a scaler you do not use cannot affect you. Use the deny-list to switch off a single scaler quickly, for example while a security issue in that scaler is being fixed.

The flags are mutually exclusive, and KEDA refuses to start when both are set, when a flag is passed with an empty list, or when a list contains a trigger type that does not exist. This prevents a typo from silently leaving a scaler enabled.

Set the same flag on both the KEDA operator and the admission webhooks:

- The **operator** enforces the restriction. It does not build a restricted scaler, so it does not read the trigger's secrets or `TriggerAuthentication` and does not connect to the event source. The resource is marked as not ready and gets a warning event (`KEDAScalerFailed` for a `ScaledObject`, `ScaledJobCheckFailed` for a `ScaledJob`) with a message such as `scaler type "kafka" is disabled on this KEDA instance: it is listed in --disabled-scalers`.
- The **admission webhooks** reject a new `ScaledObject` or `ScaledJob` that uses a restricted scaler type, and an update that adds one, so users get the same message when they apply the resource. An existing resource that already uses the scaler type can still be updated, for example to pause or delete it. The webhooks are a convenience, not the enforcement point: they can be disabled and are registered with `failurePolicy: Ignore` by default.

If you use the Helm chart, set `enabledScalers` or `disabledScalers`. The chart passes the flag to both components:

```yaml
disabledScalers:
  - kafka
```

```yaml
enabledScalers:
  - cpu
  - memory
  - prometheus
```

If you install KEDA with the YAML manifests, add the flag to the container arguments of both the `keda-operator` and the `keda-admission-webhooks` Deployment:

```yaml
args:
  - --disabled-scalers=kafka
```

Keep the following in mind:

- **KEDA stops scaling existing resources.** A `ScaledObject` or `ScaledJob` that already uses a restricted scaler type is not deleted, but KEDA stops scaling it entirely, including its other triggers, and [fallback](../../reference/scaledobject-spec/#fallback) is not applied. Check which scaler types are in use before you restrict one, for example with `kubectl get scaledobjects,scaledjobs -A -o jsonpath='{range .items[*]}{range .spec.triggers[*]}{.type}{"\n"}{end}{end}' | sort | uniq -c`.
- **The existing HPA is left as it is.** KEDA does not remove or change the HPA of an affected `ScaledObject`. KEDA no longer serves the metrics of its triggers, but `cpu` and `memory` triggers are evaluated by Kubernetes itself, so the HPA keeps scaling on those, also when `cpu` or `memory` is the restricted type. Delete the `ScaledObject` if the workload must not be scaled at all. If it sets [`restoreToOriginalReplicaCount: true`](../../reference/scaledobject-spec/#restoretooriginalreplicacount), the workload is set back to its original replica count once when you delete it.
- **The `external` and `external-push` scalers are scaler types like any other.** Restrict them if users should not be able to point KEDA at arbitrary gRPC endpoints.
- **This is a runtime guard.** The code of a restricted scaler is still part of the KEDA images, so vulnerability scanners that inspect the image keep reporting findings in its dependencies.

## Harden Service Account Authentication and Vault Destinations

KEDA 2.21 requires operator-configured audiences for Vault Kubernetes authentication and generic `boundServiceAccountToken` authentication. Approve dedicated non-API audiences for mounted files and configure exact service-account mappings for token minting. Missing settings fail the affected authentication; the explicit operator-wide legacy mode restores the insecure behavior.

Vault destination filtering is separate and optional. It defaults to `off`, with an informational startup message. Select `warn` to report unlisted destinations or `enforce` to block them. This filter does not cover other scalers. See [service account token security](../security/#service-account-token-audiences) and the [2.21 migration guide](../../migration/#service-account-token-audiences).

## Logs

KEDA uses zap to emit logs. The following flags can be used to configure logging behavior in both the metrics-apiserver and operator:

- zap-encoder: Zap log encoding (one of `json` or `console`). Default is `console`
- zap-log-level: Zap Level to configure the verbosity of logging. Can be one of `debug`, `info`, `error`,
  or any integer value > 0 which corresponds to custom debug levels of increasing verbosity". Default is `info`.
- zap-time-encoding: Zap time encoding (one of `epoch`, `millis`, `nano`, `iso8601`, `rfc3339` or `rfc3339nano`),
  Defaults is `rfc3339`.
