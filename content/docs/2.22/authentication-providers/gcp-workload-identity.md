+++
title = "GCP Workload Identity"
+++

[**GCP Workload Identity**](https://cloud.google.com/kubernetes-engine/docs/concepts/workload-identity) allows workloads in your GKE clusters to impersonate Identity and Access Management (IAM) service accounts to access Google Cloud services.

You can tell KEDA to use GCP Workload Identity via `podIdentity.provider`.

```yaml
podIdentity:
  provider: gcp # Optional. Default: none
```

### Steps to set up Workload Identity on GKE

If you are running KEDA on GKE and using podIdentity provider as `gcp`, you need to set up workload identity as below and your GKE cluster must have Workload Identity enabled. For non-GKE clusters (EKS, AKS, on-prem), skip these GKE-specific service-account binding and annotation steps and see [Using Workload Identity Federation outside GKE (EKS, AKS, on-prem)](#using-workload-identity-federation-outside-gke-eks-aks-on-prem) below.

- You need to create a GCP IAM service account with proper permissions to retrieve metrics for particular scalers.

  ```shell
  gcloud iam service-accounts create GSA_NAME \
  --project=GSA_PROJECT
  ```

  Replace the following: \
  GSA_NAME: the name of the new IAM service account.\
  GSA_PROJECT: the project ID of the Google Cloud project for your IAM service account.

- Ensure that your IAM service account has the [roles](https://cloud.google.com/iam/docs/understanding-roles) you need. You can grant additional roles using the following command:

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

- Allow the Kubernetes service account to impersonate the IAM service account by adding an IAM policy binding between the two service accounts. This binding allows the Kubernetes service account to act as the IAM service account.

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

- Then you need to annotate the Kubernetes service account with the email address of the IAM service account.

  ```shell
  kubectl annotate serviceaccount keda-operator \
    --namespace keda \
    iam.gke.io/gcp-service-account=GSA_NAME@GSA_PROJECT.iam.gserviceaccount.com
  ```

  Replace the following: \

  GSA_NAME: the name of your IAM service account. \
  GSA_PROJECT: the project ID of the Google Cloud project of your IAM service account.

  Refer to GCP official [documentation](https://cloud.google.com/kubernetes-engine/docs/how-to/workload-identity#authenticating_to) for more.

### Using Workload Identity Federation outside GKE (EKS, AKS, on-prem)

`podIdentity: gcp` relies on Google Application Default Credentials (ADC), so it also works on Kubernetes clusters outside GKE (such as EKS, AKS, or on-premises clusters) using [Workload Identity Federation](https://cloud.google.com/iam/docs/workload-identity-federation). This enables keyless authentication for GCP scalers (such as `gcp-pubsub` and `gcp-stackdriver`) without creating service account keys.

> **Note:** Since KEDA v2.20, `GoogleApplicationCredentials` in a Kubernetes `Secret` only accepts `service_account` key JSON files; `external_account` (Workload Identity Federation) credential configurations are intentionally rejected for security. To use keyless Workload Identity Federation, configure ADC at the `keda-operator` level and reference `podIdentity.provider: gcp` in your `TriggerAuthentication`.

#### Steps to set up Workload Identity Federation

1. **Configure GCP Workload Identity Federation**:
   - Create a Workload Identity Pool and an OIDC provider configured with your cluster's OIDC issuer (for example, your EKS OIDC issuer URL).
   - Restrict the provider's attribute condition to the KEDA operator Kubernetes service account (`system:serviceaccount:keda:keda-operator`).
   - Grant `roles/iam.workloadIdentityUser` on your GCP service account (which has the required scaler permissions, such as `roles/monitoring.viewer`) to the federated principal.

2. **Create and store the credential configuration**:
   - Generate an `external_account` credential configuration file pointing to the projected service account token path:

```shell
gcloud iam workload-identity-pools create-cred-config \
  projects/<PROJECT_NUMBER>/locations/global/workloadIdentityPools/<POOL_ID>/providers/<PROVIDER_ID> \
  --service-account=<GSA_NAME>@<GSA_PROJECT>.iam.gserviceaccount.com \
  --credential-source-file=/var/run/secrets/gcp/token \
  --output-file=credential-config.json
```

   - Create a Kubernetes `ConfigMap` in the `keda` namespace containing `credential-config.json`:

```shell
kubectl create configmap gcp-wif-config \
  --namespace keda \
  --from-file=credential-config.json=credential-config.json
```


3. **Configure the KEDA Helm chart**:

   Mount the projected service account token (with the custom audience matching your Workload Identity Pool provider) and the `gcp-wif-config` `ConfigMap` into `keda-operator`. Set `GOOGLE_APPLICATION_CREDENTIALS` and `CLOUDSDK_CORE_PROJECT`:

   - `GOOGLE_APPLICATION_CREDENTIALS`: path to the mounted `credential-config.json`.
   - `CLOUDSDK_CORE_PROJECT`: your GCP project ID. Because there is no GKE metadata server outside GKE, clients such as the Stackdriver scaler read the target project from `CLOUDSDK_CORE_PROJECT`.

```yaml
env:
  - name: GOOGLE_APPLICATION_CREDENTIALS
    value: /etc/gcp/credential-config.json
  - name: CLOUDSDK_CORE_PROJECT
    value: <GCP_PROJECT_ID>

volumes:
  keda:
    extraVolumes:
      - name: gcp-token
        projected:
          sources:
            - serviceAccountToken:
                path: token
                expirationSeconds: 3600
                audience: https://iam.googleapis.com/projects/<PROJECT_NUMBER>/locations/global/workloadIdentityPools/<POOL_ID>/providers/<PROVIDER_ID>
      - name: gcp-wif-config
        configMap:
          name: gcp-wif-config
    extraVolumeMounts:
      - name: gcp-token
        mountPath: /var/run/secrets/gcp
        readOnly: true
      - name: gcp-wif-config
        mountPath: /etc/gcp
        readOnly: true
```

4. **Reference `gcp` in `TriggerAuthentication`**:

```yaml
apiVersion: keda.sh/v1alpha1
kind: TriggerAuthentication
metadata:
  name: keda-trigger-auth-gcp
spec:
  podIdentity:
    provider: gcp
```
