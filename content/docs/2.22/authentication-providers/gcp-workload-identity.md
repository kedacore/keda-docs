+++
title = "GCP Workload Identity"
+++

[**GCP Workload Identity**](https://cloud.google.com/kubernetes-engine/docs/concepts/workload-identity) allows workloads in your GKE clusters to impersonate Identity and Access Management (IAM) service accounts to access Google Cloud services.

You can tell KEDA to use GCP Workload Identity via `podIdentity.provider`.

```yaml
podIdentity:
  provider: gcp # Optional. Default: none
```

To authenticate as your workload's own Kubernetes service account through a Google IAM Workload Identity Pool or GKE Workload Identity Pool, see [Select a workload service account](#select-a-workload-service-account).

### Steps to set up Workload Identity for the operator

With `provider: gcp`, KEDA uses the operator's Google credentials. This provider does not accept `serviceAccountName`. For GKE Workload Identity, enable Workload Identity on your GKE cluster and configure the operator as follows.

* You need to create a GCP IAM service account with proper permissions to retrieve metrics for particular scalers.

  ```shell
  gcloud iam service-accounts create GSA_NAME \
  --project=GSA_PROJECT
  ```
    
  Replace the following: \
  GSA_NAME: the name of the new IAM service account.\
  GSA_PROJECT: the project ID of the Google Cloud project for your IAM service account.


* Ensure that your IAM service account has the [roles](https://cloud.google.com/iam/docs/understanding-roles) you need. You can grant additional roles using the following command:

  ```shell
  gcloud projects add-iam-policy-binding PROJECT_ID \
  --member "serviceAccount:GSA_NAME@GSA_PROJECT.iam.gserviceaccount.com" \
  --role "ROLE_NAME"
  ```

  Replace the following:

  PROJECT_ID: your Google Cloud project ID. \
  GSA_NAME: the name of your IAM service account. \
  GSA_PROJECT: the project ID of the Google Cloud project of your IAM service account. \
  ROLE_NAME: the IAM role to assign to your service account, like roles/monitoring.viewer.

* Allow the Kubernetes service account to impersonate the IAM service account by adding an IAM policy binding between the two service accounts. This binding allows the Kubernetes service account to act as the IAM service account.
  ```shell
  gcloud iam service-accounts add-iam-policy-binding GSA_NAME@GSA_PROJECT.iam.gserviceaccount.com \
      --role roles/iam.workloadIdentityUser \
      --member "serviceAccount:PROJECT_ID.svc.id.goog[NAMESPACE/KSA_NAME]"
  ```
  Replace the following:

  PROJECT_ID: your Google Cloud project ID. \
  GSA_NAME: the name of your IAM service account. \
  GSA_PROJECT: the project ID of the Google Cloud project of your IAM service account. \
  NAMESPACE: Namespace where keda operator is installed; defaults to `keda` . \
  KSA_NAME: Kubernetes service account name of the keda; defaults to `keda-operator` .
* Then you need to annotate the Kubernetes service account with the email address of the IAM service account.

  ```shell
  kubectl annotate serviceaccount keda-operator \
    --namespace keda \
    iam.gke.io/gcp-service-account=GSA_NAME@GSA_PROJECT.iam.gserviceaccount.com
  ```
  Replace the following: \

  GSA_NAME: the name of your IAM service account. \
  GSA_PROJECT: the project ID of the Google Cloud project of your IAM service account. 


  Refer to GCP official [documentation](https://cloud.google.com/kubernetes-engine/docs/how-to/workload-identity#authenticating_to) for more.


## Select a workload service account

Set `provider: gcp-workload-service-account` to authenticate a supported scaler as an administrator-approved Kubernetes service account in the consuming `ScaledObject` or `ScaledJob` namespace, through either an external Google IAM Workload Identity Pool provider or a GKE Workload Identity Pool. Complete the [administrator setup](../../concepts/workload-service-accounts/#administrator-setup) first.

When the scale target's Pods run as an approved service account, no other fields are needed. KEDA uses the pod template's service account and, for IAM service-account impersonation, its `iam.gke.io/gcp-service-account` annotation:

```yaml
apiVersion: keda.sh/v1alpha1
kind: ClusterTriggerAuthentication
metadata:
  name: gcp-workload
spec:
  podIdentity:
    provider: gcp-workload-service-account
```

You can also select the accounts explicitly:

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

**Parameter list:**

- `serviceAccountName` - Kubernetes service account in the consuming `ScaledObject` or `ScaledJob` namespace. Defaults to the scale target's pod template `serviceAccountName` (`default` when unset); required when the scale target has no pod template. The account must be approved for that exact namespace/account in `permissions.operator.restrict.cloudWorkloadIdentityTokenCreationRoles` (or `KEDA_CLOUD_WORKLOAD_IDENTITY_AUDIENCES`). (Optional)
- `identityId` - Google IAM service-account email to impersonate. Supports user-managed (`NAME@PROJECT.iam.gserviceaccount.com`), Compute Engine default (`PROJECT_NUMBER-compute@developer.gserviceaccount.com`), and App Engine default (`PROJECT_ID@appspot.gserviceaccount.com`) service accounts. When omitted, KEDA uses the `iam.gke.io/gcp-service-account` annotation on the resolved Kubernetes service account, or the federated identity directly if the annotation is absent. An invalid annotation value fails closed. (Optional, only supported for GCP with `provider: gcp-workload-service-account`)

Two administrator-approved Google audience formats are accepted:

- **External Google IAM Workload Identity Pool provider:** `https://iam.googleapis.com/projects/PROJECT_NUMBER/locations/global/workloadIdentityPools/POOL/providers/PROVIDER` (or the equivalent form beginning with `//iam.googleapis.com/`). Follow [Google's Kubernetes federation guide](https://cloud.google.com/iam/docs/workload-identity-federation-with-kubernetes) to configure the pool and OIDC provider for your cluster, map `google.subject` to `assertion.sub`, and grant access to `system:serviceaccount:payments:scaling-gcp` (directly on GCP resources, or via `roles/iam.workloadIdentityUser` on the IAM service account in `identityId`). KEDA preserves the configured audience on the Kubernetes token and normalizes the provider resource name for Google STS.
- **GKE Workload Identity Pool:** `identitynamespace:PROJECT_ID.svc.id.goog:https://container.googleapis.com/v1/projects/CLUSTER_PROJECT_ID/locations/LOCATION/clusters/CLUSTER`. KEDA requests the Kubernetes token with audience `PROJECT_ID.svc.id.goog` (matching the GKE metadata server) and sends the full `identitynamespace:...` audience to Google STS. Grant resource permissions directly to `principal://iam.googleapis.com/projects/PROJECT_NUMBER/locations/global/workloadIdentityPools/PROJECT_ID.svc.id.goog/subject/ns/NAMESPACE/sa/SERVICE_ACCOUNT`, or grant `serviceAccount:PROJECT_ID.svc.id.goog[NAMESPACE/SERVICE_ACCOUNT]` the `roles/iam.workloadIdentityUser` role on the IAM service account specified by `identityId`.

Custom audience strings are unsupported. The `iam.gke.io/gcp-service-account` annotation works with both audience formats, but GKE Workload Identity bindings (`serviceAccount:PROJECT_ID.svc.id.goog[NAMESPACE/SERVICE_ACCOUNT]`) only match the GKE Workload Identity Pool audience. The operator-based GKE configuration above remains available with `provider: gcp` and without `serviceAccountName`.

Supported scalers are `gcp-spanner`, `gcp-storage`, and `prometheus` (Google Managed Service for Prometheus at `https://monitoring.googleapis.com`). The deprecated `gcp-pubsub`, `gcp-stackdriver`, and `gcp-cloudtasks` scalers do not support this provider.

Cloud workload identity approvals are isolated from `KEDA_SERVICE_ACCOUNT_TOKEN_AUDIENCES` (Vault and generic `boundServiceAccountToken`). However, `identityId` (explicit or from the annotation) is user-selected configuration and does not limit which IAM service accounts the federated principal may impersonate. Restrict both direct resource grants and impersonation grants on the approved principal. See [delegation and credential handling](../../concepts/workload-service-accounts/#delegation-and-credential-handling) for the full security model and supported combinations, and [rollback](../../concepts/workload-service-accounts/#rollback) before downgrading to an earlier KEDA release.
