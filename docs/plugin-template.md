# Plugin: `<package-name>`

## Description

<Brief description of what this plugin does. Mention its purpose, key features, and any notable integrations it enables.>

Example:

> Enables GitHub integration for Backstage, including catalog ingestion and scaffolder support. Useful for teams managing software components in GitHub.

---

## How to Configure

You can configure this plugin either manually or automatically using the provided scripts.

### Manual Setup

<Outline the manual steps needed to enable this plugin. This may include:>
- Deploying a backing service (Helm chart or plain manifests)
- Patching `rhdh-secrets` with the plugin's secret keys
- Applying the dynamic plugin overlay

Example:

1. Deploy the backing service:

   ```bash
   helm upgrade --install <release> <repo>/<chart> --namespace rhdh
   ```

2. Patch `rhdh-secrets` with the required credentials:

   ```bash
   oc patch secret rhdh-secrets -n rhdh --type=merge -p '{
     "stringData": {
       "PLUGIN_URL": "<url>",
       "PLUGIN_TOKEN": "<token>"
     }
   }'
   ```

3. Apply the dynamic plugin overlay to the shared ConfigMap:

   ```bash
   oc create configmap dynamic-plugins-overrides \
     --from-file=dynamic-plugins.yaml=resources/<plugin-name>/dynamic-plugins.yaml \
     --namespace=rhdh \
     --dry-run=client -o yaml | oc apply -f - --namespace=rhdh
   ```

4. Add any required annotations to catalog components. See [Plugin Annotations](#demo) below.

---

### Automatic Setup

Automated setup is available in two levels depending on how much you want configured for you.

#### Everything

Requires `<package-name>` to be set to `disabled: false` in
`resources/<plugin-name>/dynamic-plugins.yaml`.

**Run:**

```bash
./deploy.sh
```

#### Just the Integration

Only deploys the backing service, configures secrets, and submits the initial data job.
Use this if you already have an RHDH instance running and just need to stand up the integration.

**Run:**

```bash
./scripts/plugins/config-<plugin-name>-plugin.sh
```

---

## Demo

<Describe or link to a demo flow that verifies the plugin is working. This can be a test entity, UI behavior, or CLI output.>

### Demo Catalog Entities

<List the demo components/resources registered in the catalog for this plugin. Include the entity name, kind, annotation used, and owner team. Example:>

- **demo-<plugin>-service** (Component) — The deployed backing service, annotated for the plugin to discover.
  - Annotation: `<plugin-annotation-key>: <value>`
  - Owner: `group:default/<keycloak-team>`

- **<plugin>-instance** (Resource) — Represents the backing service deployment in the cluster.

### Verification Steps

1. Visit the RHDH Catalog
2. Open the `demo-<plugin>-service` component
3. Verify the plugin card appears on the Overview or a dedicated tab

---

## Related Files

- `scripts/plugins/config-<plugin-name>-plugin.sh`
- `resources/<plugin-name>/dynamic-plugins.yaml`
- `resources/<plugin-name>/populate-demo-data-job.yaml`
- `resources/catalog-entities/components.yaml`

---

## Notes

<Optional section for warnings, caveats, known issues, or tips.>

- Make sure your cluster has internet access if pulling public Helm charts
- Some plugins require manual GitHub/GitLab setup prior to script execution
