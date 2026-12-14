+++
title = "Workload service accounts"
weight = 510
+++

KEDA can authenticate supported scalers as an administrator-approved Kubernetes service account in the namespace of the consuming `ScaledObject` or `ScaledJob`. Set `spec.podIdentity.provider` to `gcp-workload-service-account` in a `TriggerAuthentication` or `ClusterTriggerAuthentication`. KEDA requests a short-lived Kubernetes token (10-minute TTL) for that service account, exchanges it with Google Security Token Service (STS), optionally impersonates a Google IAM service account, and refreshes the resulting Google credentials automatically.

By default, KEDA uses the same identity as your workload:

- **Kubernetes service account:** `spec.podIdentity.serviceAccountName`, or, when omitted, the scale target's pod template `serviceAccountName` (`default` when the pod template does not set one). Scale targets without a pod template require `serviceAccountName`.
- **Google IAM service account:** `spec.podIdentity.identityId`, or, when omitted, the `iam.gke.io/gcp-service-account` annotation on the resolved Kubernetes service account. Without either, KEDA uses the federated identity directly.

The existing `gcp`, `azure-workload`, `aws`, and `aws-eks` providers retain their existing behavior and reject `serviceAccountName`.

| Provider | Optional fields | Administrator-approved audience |
| --- | --- | --- |
| [GCP](../../authentication-providers/gcp-workload-identity/#select-a-workload-service-account) (`gcp-workload-service-account`) | `serviceAccountName`, `identityId` (Google IAM service-account email for impersonation) | Google IAM Workload Identity Pool provider or GKE `identitynamespace` pool |

## Administrator setup

Configure Google Cloud to trust your cluster's OIDC issuer, the Kubernetes subject `system:serviceaccount:NAMESPACE:SERVICE_ACCOUNT`, and the target audience. Use dedicated service accounts and grant only the least-privilege permissions required by the scaler. See the [GCP Workload Identity guide](../../authentication-providers/gcp-workload-identity/#select-a-workload-service-account) for both external Workload Identity Pool provider and GKE Workload Identity Pool trust setup.

Create the Kubernetes service account in the workload namespace, or use the account your workload already runs as. Optionally, annotate it with the Google IAM service account that KEDA should impersonate when the authentication resource does not set `identityId`:

```yaml
apiVersion: v1
kind: ServiceAccount
metadata:
  name: orders-api
  namespace: orders
  annotations:
    # Optional; used as identityId when the TriggerAuthentication does not set one:
    iam.gke.io/gcp-service-account: orders-reader@my-project.iam.gserviceaccount.com
```

Approve each exact namespace, service account, and Google audience in the KEDA Helm installation using `permissions.operator.restrict.cloudWorkloadIdentityTokenCreationRoles`:

```yaml
operator:
  serviceAccountTokens:
    mode: enforce-audience
permissions:
  operator:
    restrict:
      cloudWorkloadIdentityTokenCreationRoles:
        # External Google IAM Workload Identity Pool provider:
        - name: scaling-gcp
          namespace: payments
          audience: https://iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/kubernetes/providers/production-cluster
        # Or GKE project workload identity pool:
        - name: orders-api
          namespace: orders
          audience: identitynamespace:my-project.svc.id.goog:https://container.googleapis.com/v1/projects/my-project/locations/us-central1/clusters/prod-cluster
```

Replace the example Google project, pool, provider, location, and cluster values with your configuration. The chart creates a scoped namespaced `Role` and `RoleBinding` granting the operator `create` on `serviceaccounts/token` for each named service account, and serializes the audience mappings into `KEDA_CLOUD_WORKLOAD_IDENTITY_AUDIENCES`. When managing RBAC and runtime configuration separately, configure both as described under [cloud workload identity audiences](../../operate/security/#cloud-workload-identity-audiences).

`KEDA_CLOUD_WORKLOAD_IDENTITY_AUDIENCES` is **strictly isolated** from `KEDA_SERVICE_ACCOUNT_TOKEN_AUDIENCES` (Vault and generic `boundServiceAccountToken`). Approving an account for cloud workload service account federation does not permit generic BSAT or Vault authentication to mint or export its federation token, and mappings in `KEDA_SERVICE_ACCOUNT_TOKEN_AUDIENCES` do not authorize `gcp-workload-service-account`.

`operator.serviceAccountTokens.mode: legacy` is unsupported for workload service account providers and cannot be combined with cloud workload identity audiences. Wildcards are not supported, and each namespace/account pair accepts a single audience mapping. Choose audiences that **your Kubernetes API server does not accept**.

## Configure scaler authentication

When the scale target's Pods run as an approved service account, a single shared `ClusterTriggerAuthentication` is enough:

```yaml
apiVersion: keda.sh/v1alpha1
kind: ClusterTriggerAuthentication
metadata:
  name: gcp-workload
spec:
  podIdentity:
    provider: gcp-workload-service-account
```

Reference it from a supported trigger:

```yaml
authenticationRef:
  name: gcp-workload
  kind: ClusterTriggerAuthentication
```

To select a different service account or IAM service account, set them explicitly, for example in a `TriggerAuthentication`:

```yaml
apiVersion: keda.sh/v1alpha1
kind: TriggerAuthentication
metadata:
  name: google-scaling
  namespace: payments
spec:
  podIdentity:
    provider: gcp-workload-service-account
    serviceAccountName: scaling-gcp
    # Optional IAM service-account impersonation:
    identityId: scaling-reader@application-project.iam.gserviceaccount.com
```

The service-account namespace **always** comes from the consuming `ScaledObject` or `ScaledJob`, including when using a `ClusterTriggerAuthentication`. `KEDA_CLUSTER_OBJECT_NAMESPACE` does not change this selection. A `ClusterTriggerAuthentication` referenced in `payments` and `reports` therefore resolves the account in each respective namespace, and each account must be approved for its own namespace.

As with other authentication providers, changes to a referenced `TriggerAuthentication` or `ClusterTriggerAuthentication`, or to the `iam.gke.io/gcp-service-account` annotation, take effect when KEDA rebuilds the scaler: when the `ScaledObject` or `ScaledJob` changes, after a scaler error, or when the operator restarts. A change to the scale target's pod template `serviceAccountName` is only picked up when the `ScaledObject` or `ScaledJob` changes or the operator restarts; a scaler error reuses the previously resolved pod template. To stop KEDA from using an account, see [revocation](#delegation-and-credential-handling) below.

## Delegation and credential handling

**Approval delegates the account's cloud identities to the namespace.** Users who can configure scaling resources and their authentication in that namespace can select any service account approved for that namespace. KEDA does not check an individual authentication resource author's cloud entitlement or require the scale target's Pods to use the selected service account.

The authentication resource selects `serviceAccountName` and `identityId`, but cannot override the namespace or audience. `identityId`, whether set explicitly or read from the `iam.gke.io/gcp-service-account` annotation, is not an administrator-enforced restriction on which IAM service accounts the federated principal may impersonate; Google IAM decides. Review both the federated principal's direct IAM permissions and every Google IAM service account that grants it `roles/iam.workloadIdentityUser`.

Because `KEDA_CLOUD_WORKLOAD_IDENTITY_AUDIENCES` is isolated from `KEDA_SERVICE_ACCOUNT_TOKEN_AUDIENCES`, approving a service account only in `cloudWorkloadIdentityTokenCreationRoles` (or `KEDA_CLOUD_WORKLOAD_IDENTITY_AUDIENCES`) prevents generic `boundServiceAccountToken` and Vault authentication from minting tokens for it. Use dedicated service accounts for cloud federation and do not also approve them in `serviceAccountTokenCreationRoles` or `KEDA_SERVICE_ACCOUNT_TOKEN_AUDIENCES`.

During token exchange, KEDA sends Kubernetes assertions only to Google STS (`https://sts.googleapis.com/v1/token`), performs optional impersonation only against Google IAM Credentials, and rejects HTTP redirects on credential exchanges. When token minting or exchange fails, KEDA fails closed and does not fall back to operator credentials, metadata servers, or ambient `GOOGLE_APPLICATION_CREDENTIALS`.

For `prometheus`, `serverAddress` is restricted to `https://monitoring.googleapis.com` (with optional `:443`), TLS certificate verification is enforced (`unsafeSsl: "true"` is rejected), and HTTP redirects are rejected so the access token is never sent to another destination.

To revoke access:

- **Approval:** removing an entry from `cloudWorkloadIdentityTokenCreationRoles` or `KEDA_CLOUD_WORKLOAD_IDENTITY_AUDIENCES` takes effect once the updated configuration is rolled out to the operator.
- **RBAC or service account:** removing the operator's token-creation RBAC or deleting the service account blocks the next token request. Approvals are associated with the service account name and namespace, so recreating a service account with the same name restores its eligibility if the audience mapping and token-creation RBAC remain in place.

Revocation does not invalidate Kubernetes assertions (10-minute TTL) or exchanged Google access tokens (typically one hour) that were already issued. Follow Google Cloud's IAM revocation procedures when immediate revocation is required.

## Supported scalers and combinations

`gcp-workload-service-account` is supported on the following scalers:

- [`gcp-spanner`](../../scalers/gcp-spanner/): uses the Spanner data scope only, with SDK native metrics disabled.
- [`gcp-storage`](../../scalers/gcp-storage/): uses explicit credentials with SDK client metrics disabled.
- [`prometheus`](../../scalers/prometheus/#google-managed-service-for-prometheus): pinned to Google Cloud Managed Service for Prometheus (`https://monitoring.googleapis.com`) with TLS verification required and HTTP redirects rejected.

All other scalers reject `gcp-workload-service-account` and fail closed, including the deprecated `gcp-pubsub`, `gcp-stackdriver`, and `gcp-cloudtasks` scalers. To scale on Pub/Sub, Cloud Tasks, or other Cloud Monitoring metrics, query them through the `prometheus` scaler and Google Cloud Managed Service for Prometheus.

Workload service account selection is supported only in top-level `spec.podIdentity`. Nested secret-provider authentication blocks (`gcpSecretManager.podIdentity`, `azureKeyVault.podIdentity`, and `awsSecretManager.podIdentity`) reject both `serviceAccountName` and `gcp-workload-service-account`. It also cannot be combined with competing scaler authentication modes such as Prometheus `authModes`.

## Rollback

To roll back KEDA to a release that does not support workload service accounts, complete these steps in order:

1. **Migrate workloads first.** Find every `TriggerAuthentication` and `ClusterTriggerAuthentication` that uses `gcp-workload-service-account` or sets `spec.podIdentity.serviceAccountName`. Move the referencing `ScaledObject` and `ScaledJob` triggers to an authentication configuration supported by the target rollback version (do not only change `provider` to `gcp` while leaving `serviceAccountName` set). Editing a referenced `TriggerAuthentication` or `ClusterTriggerAuthentication` in place does not rebuild scalers, so make sure the `ScaledObject` or `ScaledJob` spec changed (or restart the KEDA operator) before verifying that the workloads still receive metrics. Then delete or clear the feature-specific authentication objects and references.
2. **Remove the feature's token grants.** While the current chart is still installed, remove `permissions.operator.restrict.cloudWorkloadIdentityTokenCreationRoles` (and `KEDA_CLOUD_WORKLOAD_IDENTITY_AUDIENCES`, if configured separately) from your Helm values and apply the update. Verify that the corresponding namespaced `Role` and `RoleBinding` resources are removed.
3. **Restore the previous release using the existing CRD ownership model.**

   | CRD ownership | Rollback procedure |
   | --- | --- |
   | Helm-managed (`crds.install: true`) | Keep `crds.install: true` and restore the previous chart and images so the earlier CRD schemas are restored in place. Switching `crds.install` to `false` during rollback can delete the managed CRDs and their custom resources. |
   | Externally managed (`crds.install: false`) | Keep `crds.install: false` and retain the additive CRDs installed by the external owner. Roll back the KEDA components using the previous release values. |

4. **Verify recovery.** Check that the operator, metrics API server, and admission webhooks are `Ready`. Confirm that the CRDs and unaffected custom resources retain their UIDs, and that existing workloads continue to receive fresh metrics and scale.
