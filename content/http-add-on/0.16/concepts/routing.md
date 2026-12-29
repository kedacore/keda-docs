+++
title = "Routing"
description = "Interceptor request matching using hostname, path, and header rules"
+++

The interceptor maintains an in-memory routing table that maps incoming HTTP requests to InterceptorRoute resources.
Each InterceptorRoute defines one or more routing rules, and each rule can match on three dimensions: hostname, path prefix, and headers.

## Routing Rules

An InterceptorRoute contains a list of routing rules in `spec.rules`.
Each rule specifies hosts, paths, and headers to match.
A request that matches any rule in the InterceptorRoute is forwarded to that InterceptorRoute's target service.

When a rule omits hosts, it matches any hostname (catch-all).
When it omits paths, it matches the root path `/`.
When it omits headers, no header matching is performed.

## Matching Dimensions

### Hostname Matching

The interceptor matches the `Host` header of the request against the hostnames declared in routing rules.
Three kinds of hostname values are supported:

- **Exact hostnames** (`api.example.com`)
  - Match the request hostname exactly.
  - Exact matches take priority over all wildcard forms.
- **Wildcard hostnames** (`*.example.com`)
  - The `*` replaces the first DNS label.
  - A wildcard matches any hostname that ends with the remaining labels: `*.example.com` matches `foo.example.com` and `foo.bar.example.com` (multi-level).
  - More specific wildcards take priority: `*.bar.example.com` wins over `*.example.com` for a request to `api.bar.example.com`.
- **Catch-all** (`*` or omitted)
  - Matches any hostname.
  - This is the lowest priority.

The interceptor evaluates hostnames in priority order: exact match first, then wildcards from most specific to least specific, then catch-all.

### Path Matching

The interceptor uses longest-prefix matching on the request path.
All paths are normalized by trimming leading and trailing slashes.

When multiple routes match on hostname, the route with the longest matching path prefix wins.
For example, a request to `/api/v1/users` matches a rule with path `/api/v1` over a rule with path `/api`.
The interceptor evaluates all rules at the longest matching path prefix in header-specificity order; if none of the rules at that prefix match the request headers, `0.16.1` and later fall back to shorter matching prefixes on the same host pattern (in `0.16.0`, it skips shorter prefixes on that host pattern and checks less-specific wildcard and catch-all host rules instead).

The routing table uses a radix tree internally, which makes longest-prefix lookups efficient regardless of the number of routes.

### Header Matching

Header matching adds a further dimension of specificity.
A routing rule can declare one or more headers that the request must carry:

- **Exact value match** — The rule specifies both a header name and a value (e.g., `name: X-Route, value: canary`). The request must contain the header with that exact value.
- **Presence-only match** — The rule specifies a header name without a value (e.g., `name: X-Route`). The request must contain the header, but any value is accepted.

All headers in a single rule must match for the rule to apply (AND semantics).
If a rule declares no headers, it matches regardless of what headers the request carries.

## Priority Order

When multiple InterceptorRoutes match a request, the interceptor selects the most specific one using the following tiebreaking order:

1. **Most specific hostname** — Exact hostname wins over wildcard, which wins over catch-all. Among wildcards, more specific patterns (more labels) take priority.
2. **Longest path prefix** — A longer matching prefix wins.
3. **Most specific headers** — Routes with more header matchers take priority. Among routes with the same number of headers, routes with more exact-value matches (as opposed to presence-only matches) take priority.
4. **Oldest creation timestamp** — When rules have identical hostname, path prefix, and header specificity, the InterceptorRoute created first wins (Kubernetes records creation timestamps with one-second precision; same-second ties fall through to step 5).
5. **Lexicographic namespace, then name** — Final tiebreaker comparing the resource's `namespace` in descending lexicographic order, then `name` in descending lexicographic order.

### Example

Consider three InterceptorRoutes:

| Route | Host              | Path      | Headers        |
| ----- | ----------------- | --------- | -------------- |
| A     | `api.example.com` | `/api`    | (none)         |
| B     | `*.example.com`   | `/api/v1` | `X-Version: 2` |
| C     | `api.example.com` | `/api/v1` | (none)         |

A request to `api.example.com` with path `/api/v1/users` and header `X-Version: 2`:

- Route A matches (exact host, path `/api` is a prefix).
- Route B matches (wildcard host, path `/api/v1` is a prefix, header matches).
- Route C matches (exact host, path `/api/v1` is a prefix).

Applying the priority rules: Routes A and C have an exact hostname, which beats B's wildcard.
Between A and C, C has the longer path prefix (`/api/v1` vs `/api`).
**Route C wins.**

## Multiple Rules per InterceptorRoute

A single InterceptorRoute can contain multiple routing rules.
Each rule independently specifies its own hosts, paths, and headers.
A request that matches any one of these rules is routed to the InterceptorRoute's target service.

This allows a single InterceptorRoute to serve traffic for multiple hostnames or path patterns without requiring separate resources for each.

## Multiple InterceptorRoutes

Similar to Kubernetes `Ingress` and Gateway API `HTTPRoute` resources, the interceptor merges rules from all `InterceptorRoute` resources across watched namespaces (all namespaces by default when `KEDA_HTTP_WATCH_NAMESPACE` is empty) into a shared routing table and evaluates matching rules using [Priority Order](#priority-order).

Splitting rules across separate `InterceptorRoute` resources is useful when routes target different backend `Service`s or need distinct route-level settings — for example, delegating `/api` and `/web` on a shared hostname to separate services, routing canary traffic via header matchers (such as `X-Canary: true`) to a separate deployment, or layering an exact subdomain route (`auth.example.com`) over a wildcard route (`*.example.com`).

Scaling metrics (`concurrency` and `requestRate`) and route-level settings (`timeouts`, `coldStart`, and `staticRoutes`) are scoped to each `InterceptorRoute` rather than aggregated across resources targeting the same `Service`.
When multiple hostnames or path prefixes serve the same autoscaled backend with shared settings, define them together in `spec.rules` on a single `InterceptorRoute` so their traffic is combined for each configured scaling metric (referencing multiple `InterceptorRoute` triggers in a single `ScaledObject` evaluates each trigger independently and, by default HPA behavior, scales to the highest individual replica recommendation unless combined explicitly with KEDA `scalingModifiers`).

Because an upstream Ingress or Gateway forwards traffic to the shared interceptor proxy service, the interceptor still evaluates routes across all watched namespaces (including legacy `HTTPScaledObject` resources, which feed the same routing table).
In multi-tenant clusters where untrusted namespaces should not claim arbitrary hostnames, scope the interceptor's watch to a single namespace (`KEDA_HTTP_WATCH_NAMESPACE`, or `interceptor.watchNamespace` in the Helm chart) or control who can register hostnames on `InterceptorRoute` and `HTTPScaledObject` resources through RBAC or admission policy (such as Kubernetes `ValidatingAdmissionPolicy` or a policy engine).

## Static Routes

An InterceptorRoute can define static routes — sub-routes that serve a static response without triggering autoscaling.
Matched requests are not counted toward scaling metrics and will not trigger autoscaling.
Static routes use the same matching dimensions (hosts, paths, headers) as regular routing rules.

A typical use case is a health check endpoint that should return `200 OK` when the backend is scaled to zero, without waking it up.

For configuration details, see [Configure Static Routes](../../user-guide/configure-static-routes/).

## What's Next

- [Configure Routing Rules](../../user-guide/configure-routing/) — YAML examples for host, path, and header matching.
- [Configure Static Routes](../../user-guide/configure-static-routes/) — Health checks, maintenance pages, and other non-scaling paths.
- [InterceptorRoute Reference](../../reference/interceptorroute/) — Complete field definitions for routing rules.
