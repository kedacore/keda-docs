+++
title = "Configure TLS"
description = "TLS termination, certificates, cipher suites, and SNI configuration for the interceptor proxy"
+++

> **Note:** This page has not been fully verified against the current implementation.
> Configuration values, environment variable names, or default values may be inaccurate or incomplete.
> If you find an issue, please [open a GitHub issue](https://github.com/kedacore/keda-docs/issues/new) or submit a pull request.

The interceptor can terminate TLS for incoming connections.
All TLS settings are configured via Helm values and environment variables.

## Enable TLS termination

Enable TLS on the interceptor proxy:

```shell
helm upgrade http-add-on kedacore/keda-add-ons-http \
  --namespace keda \
  --set interceptor.tls.enabled=true \
  --set interceptor.tls.certSecret=<your-tls-secret>
```

The interceptor loads TLS certificates from a Kubernetes Secret mounted at `/certs`.
The Secret must contain `tls.crt` and `tls.key` entries.

## TLS settings

| Helm value | Env var | Default | Description |
| --- | --- | --- | --- |
| `interceptor.tls.enabled` | `KEDA_HTTP_PROXY_TLS_ENABLED` | `false` | Enable TLS on the proxy. |
| `interceptor.tls.port` | `KEDA_HTTP_PROXY_TLS_PORT` | `8443` | Port the TLS proxy listens on. |
| `interceptor.tls.certSecret` | — | `keda-tls-certs` | Name of the Kubernetes Secret containing the TLS certificate and key. |
| `interceptor.tls.certPath` | `KEDA_HTTP_PROXY_TLS_CERT_PATH` | `/certs/tls.crt` | Path to the certificate file. |
| `interceptor.tls.keyPath` | `KEDA_HTTP_PROXY_TLS_KEY_PATH` | `/certs/tls.key` | Path to the private key file. |
| — | `KEDA_HTTP_PROXY_TLS_CERT_STORE_PATHS` | `""` | Comma-separated list of directories with additional cert/key pairs for [SNI-based selection](#sni-based-certificate-selection). |
| `interceptor.tls.minVersion` | `KEDA_HTTP_TLS_MIN_VERSION` | Go default (TLS 1.2) | Minimum TLS version (`"1.2"` or `"1.3"`). |
| `interceptor.tls.maxVersion` | `KEDA_HTTP_TLS_MAX_VERSION` | Go default (highest supported) | Maximum TLS version (`"1.2"` or `"1.3"`). |
| `interceptor.tls.cipherSuites` | `KEDA_HTTP_TLS_CIPHER_SUITES` | Go defaults | Comma-separated list of cipher suite names. |
| `interceptor.tls.curvePreferences` | `KEDA_HTTP_TLS_CURVE_PREFERENCES` | Go defaults | Comma-separated list of elliptic curve names (e.g., `X25519,CurveP256`). |
| `interceptor.tls.caDirs` | `KEDA_HTTP_TLS_CA_DIRS` | `[]` | List of directories containing PEM CA certificates to trust for outbound backend connections (in addition to the system CA pool). |
| `interceptor.tls.skipVerify` | `KEDA_HTTP_TLS_SKIP_VERIFY` | `false` | Skip TLS verification for upstream (backend) connections. |

## Custom CA trust for backend connections

When backends use certificates signed by a private CA, the interceptor needs to trust that CA.
Mount the CA bundle as a ConfigMap or Secret volume and point `interceptor.tls.caDirs` at the mount path:

```yaml
interceptor:
  tls:
    caDirs:
      - /custom/ca
  extraVolumes:
    - name: ca-bundle
      configMap:
        name: my-ca-bundle
  extraVolumeMounts:
    - name: ca-bundle
      mountPath: /custom/ca
      readOnly: true
```

Multiple directories can be comma-separated.
The interceptor loads all PEM files from each directory and adds them to the system CA pool.

If proper CA trust is not possible, `interceptor.tls.skipVerify` disables certificate verification entirely.

## Backend certificates

When TLS is enabled on the interceptor, it also connects to backends over HTTPS.
It addresses a backend as `<service>.<namespace>.svc`, which is also the server name sent via SNI and the name the backend certificate is verified against.
Backend certificates must therefore include `<service>.<namespace>.svc` as a DNS name, as OpenShift service-serving certificates do.

For example, a cert-manager `Certificate` for the Service `my-app` in the namespace `my-ns`:

```yaml
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: my-app-tls
  namespace: my-ns
spec:
  secretName: my-app-tls
  dnsNames:
    - my-app.my-ns.svc
  issuerRef:
    name: my-issuer
    kind: Issuer
```

Keep the following in mind:

- With [direct pod routing](../configure-interceptor/#direct-pod-routing), the interceptor connects to a pod IP but still uses `<service>.<namespace>.svc` for SNI and certificate verification, unless the connection goes through an HTTP proxy, in which case the pod IP is used instead.
- Cold-start fallback services follow the same rule.
- If the interceptor uses an HTTP proxy (`HTTPS_PROXY`), `NO_PROXY` is matched against the pod IP when direct pod routing is active (the default), and against `<service>.<namespace>.svc` for Service-hostname connections (such as cold-start fallbacks or when `KEDA_HTTP_DIRECT_POD_ROUTING=false`).
  Include both `.svc` and the cluster pod CIDR in `NO_PROXY` to keep backend traffic off the proxy.
- Plain HTTP backends are addressed as `<service>.<namespace>`.

### Upgrading to 1.0

Before 1.0, the interceptor addressed HTTPS backends as `<service>.<namespace>`.
Before upgrading, make sure every HTTPS backend certificate includes `<service>.<namespace>.svc`.
Certificates that only list `<service>.<namespace>` fail verification after the upgrade, and requests to those backends return `502 Bad Gateway`.
A certificate can list both names during the transition.
If the interceptor uses an HTTP proxy and `NO_PROXY` lists `<service>.<namespace>` entries for HTTPS backends, add `.svc` or the matching `<service>.<namespace>.svc` names so that traffic to those backends keeps bypassing the proxy.

## SNI-based certificate selection

The interceptor supports serving different TLS certificates from a single TLS listener using Server Name Indication (SNI).
To enable this, set `KEDA_HTTP_PROXY_TLS_CERT_STORE_PATHS` to a comma-separated list of directories containing additional certificate/key pairs.

### Certificate selection flow

During the TLS handshake, the interceptor selects a certificate as follows:

1. It looks for an exact match between the client's SNI hostname and a certificate SAN (DNS name or IP address) from the certificates loaded from `KEDA_HTTP_PROXY_TLS_CERT_STORE_PATHS`.
2. If no SNI-specific certificate matches, it falls back to the default certificate from `KEDA_HTTP_PROXY_TLS_CERT_PATH` / `KEDA_HTTP_PROXY_TLS_KEY_PATH`.
3. If no default certificate is configured either, the handshake fails.

### Certificate store file naming

Each directory in `KEDA_HTTP_PROXY_TLS_CERT_STORE_PATHS` is walked recursively.
Certificate and key files are paired by matching their full file path after stripping the suffix.
The supported suffixes are `.crt` or `.pem` for certificates and `.key` or `-key.pem` for private keys:

| Suffixes | Example certificate | Example key |
| --- | --- | --- |
| `.crt`/`.key` | `app.crt` | `app.key` |
| `.pem`/`-key.pem` | `app.pem` | `app-key.pem` |

Every certificate file must have a corresponding key file — a missing key causes a startup error.

## What's Next

- [Environment Variables Reference](../../reference/environment-variables/) — all TLS-related environment variables.
