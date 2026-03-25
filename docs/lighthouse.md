# Plugin: `backstage-community-plugin-lighthouse`

## Description

The Lighthouse plugin integrates Google Lighthouse web performance and accessibility audits into
RHDH. It allows you to run audits against any website URL and view the results (performance,
accessibility, best-practices, SEO, and PWA scores) directly on a component's entity page and on
a dedicated `/lighthouse` catalog page.

This integration deploys a self-hosted instance of
[`lighthouse-audit-service`](https://github.com/backstage/lighthouse-audit-service) — a small
PostgreSQL-backed REST API that stores audit history — inside the cluster. A Kubernetes Job runs
an initial Lighthouse scan against the RHDH instance itself to populate the service with demo
audit data on first deployment.

The Lighthouse frontend plugin communicates with the audit service through the RHDH backend proxy
(`/api/proxy/lighthouse`), which routes to the in-cluster service over plain HTTP. This avoids
browser TLS trust issues that would occur if the frontend fetched the audit service directly on a
cluster with self-signed certificates.

---

## How to Configure

### Manual Setup

1. Deploy the Lighthouse audit service and its PostgreSQL database:

   ```bash
   oc apply -f resources/lighthouse/lighthouse-deployment.yaml -n rhdh
   ```

2. Wait for the deployment to become available:

   ```bash
   oc rollout status deployment/lighthouse -n rhdh
   ```

3. Patch the `rhdh-secrets` Secret with the Lighthouse URL variables:

   ```bash
   NAMESPACE=rhdh
   RHDH_BASE_URL=https://$(oc get route -n $NAMESPACE -l app.kubernetes.io/name=backstage \
     -o jsonpath='{.items[0].spec.host}')

   oc patch secret rhdh-secrets -n $NAMESPACE --type=merge -p "{
     \"stringData\": {
       \"LIGHTHOUSE_URL\": \"${RHDH_BASE_URL}/api/proxy/lighthouse\",
       \"LIGHTHOUSE_SVC_URL\": \"http://lighthouse.${NAMESPACE}.svc.cluster.local:3003\"
     }
   }"
   ```

4. Apply the dynamic plugin overlay to your shared ConfigMap:

   ```bash
   oc create configmap dynamic-plugins-overrides \
     --from-file=dynamic-plugins.yaml=resources/lighthouse/dynamic-plugins.yaml \
     --namespace=rhdh \
     --dry-run=client -o yaml | oc apply -f - --namespace=rhdh
   ```

5. Add the `lighthouse.io/website-url` annotation to any component whose website you want audited:

   ```yaml
   metadata:
     annotations:
       lighthouse.io/website-url: https://your-website.example.com
   ```

6. Run the initial scan job (optional — run automatically by the setup script):

   ```bash
   RHDH_URL=https://$(oc get route -n rhdh -l app.kubernetes.io/name=backstage \
     -o jsonpath='{.items[0].spec.host}')
   LIGHTHOUSE_SVC=http://lighthouse.rhdh.svc.cluster.local:3003

   sed \
     -e "s|<RHDH_URL>|${RHDH_URL}|g" \
     -e "s|<LIGHTHOUSE_SVC>|${LIGHTHOUSE_SVC}|g" \
     resources/lighthouse/lighthouse-scan-job.yaml \
     | oc apply -f - --namespace=rhdh
   ```

---

### Automatic Setup

Automated setup is available in two levels depending on how much you want configured for you.

#### Everything

Both plugins are already enabled (`disabled: false`) in `resources/lighthouse/dynamic-plugins.yaml`.

**Run:**

```bash
./deploy.sh
```

#### Just the Integration

Only deploys the Lighthouse audit service, configures secrets, and submits the initial scan job.
Use this if you already have an RHDH instance running and just need to stand up the audit service.

**Run:**

```bash
./scripts/plugins/config-lighthouse-plugin.sh
```

---

## Demo

This plugin includes demo resources to demonstrate functionality out of the box.

### Demo Scan

The setup automatically runs a Lighthouse audit against the RHDH instance itself. This gives an
immediate example of audit results without requiring an external website. The scan job passes
`--ignore-certificate-errors` to Chromium so the audit succeeds on clusters with self-signed
certificates.

### Demo Catalog Entities

Three demo components are registered in the RHDH catalog:

- **demo-lighthouse-rhdh** (Component) — The RHDH instance itself, annotated with its own URL.
  The Lighthouse audit card on the Overview page shows the latest performance, accessibility,
  best-practices, and SEO scores from the self-hosted audit service.
  - Annotation: `lighthouse.io/website-url: ${RHDH_BASE_URL}` (resolved at apply time)
  - Owner: `group:default/guardians-of-the-galaxy`

- **demo-lighthouse-website** (Component) — An external public website that demonstrates how to
  attach the Lighthouse audit card to any catalog component.
  - Annotation: `lighthouse.io/website-url: https://janus-idp.io`
  - Owner: `group:default/x-men`

- **demo-lighthouse-docs** (Component) — A second external website demonstrating auditing across
  multiple teams.
  - Annotation: `lighthouse.io/website-url: https://docs.redhat.com`
  - Owner: `group:default/avengers`

- **lighthouse-instance** (Resource) — Represents the self-hosted `lighthouse-audit-service`
  deployment in the cluster, linked to the plugin component via catalog relations.

These catalog entities showcase how to use the `lighthouse.io/website-url` annotation in your own
components and how ownership and dependency relations work across teams.

---

## Related Files

- `scripts/plugins/config-lighthouse-plugin.sh`
- `resources/lighthouse/lighthouse-deployment.yaml`
- `resources/lighthouse/lighthouse-scan-job.yaml`
- `resources/lighthouse/dynamic-plugins.yaml`
- `resources/catalog-entities/components.yaml`
- `resources/catalog-entities/operators.yaml`
- `resources/image-stream-imports/lighthouse-import.yaml`
- `resources/image-stream-imports/alpine-import.yaml`

---

## Notes

- **Proxy architecture**: The Lighthouse frontend plugin (`LighthouseRestApi`) uses a plain
  `fetch()` call with no Backstage identity token. The backend proxy endpoint is configured with
  `credentials: dangerously-allow-unauthenticated` to allow these unauthenticated requests through.
  The proxy target is the in-cluster HTTP service (`LIGHTHOUSE_SVC_URL`), so no TLS is required
  between RHDH and the audit service.

- **CSP `script-src`**: Lighthouse HTML reports contain inline `<script>` blocks. Because reports
  are served through the RHDH proxy (same origin), they are subject to RHDH's CSP. The plugin
  overlay adds `'unsafe-inline'` to `script-src` to allow these inline scripts to execute.

- **UI-triggered audits on self-signed clusters**: The scheduled scan job injects
  `chromeFlags: --ignore-certificate-errors` into the audit payload so that Chromium trusts the
  cluster's self-signed certificate. However, audits triggered from the RHDH UI do not support
  this flag — they will fail with `ERR_CERT_AUTHORITY_INVALID` when auditing the RHDH URL itself
  on clusters with self-signed certificates. Users can still audit external public URLs (HTTP or
  publicly trusted HTTPS) from the UI without issues.

- **Initial scan timing**: The scan job is submitted at deploy time but polls for RHDH to become
  reachable before submitting the audit (up to 6 minutes). Audit results will not appear in the UI
  until the scan completes and RHDH has finished its startup sequence — expect up to 6 minutes
  after deployment before the audit card on `demo-lighthouse-rhdh` shows results.

- **Lighthouse Route TLS**: The OpenShift Route for the Lighthouse service uses edge TLS
  termination with HTTP redirect. This is for external access only — RHDH communicates with
  Lighthouse over the in-cluster service URL (plain HTTP), not through the route.
