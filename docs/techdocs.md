# Plugin: `backstage-plugin-techdocs-backend-dynamic` / `backstage-plugin-techdocs`

## Description

TechDocs is Backstage's built-in documentation system. It allows teams to write Markdown docs
alongside their code (using [MkDocs](https://www.mkdocs.org/)) and view them as a formatted,
searchable website from inside RHDH.

In this testbed, TechDocs is configured in **external** mode:

- A dedicated MinIO instance (S3-compatible) stores the pre-built HTML pages.
- The `techdocs-build-and-publish` Job clones this repo, builds the docs with the TechDocs CLI, and
  uploads the result to MinIO.
- When both TechDocs and 3scale are enabled, **the same MinIO instance is reused** — no duplicate
  deployments.

---

## How to Configure

### Manual Setup

1. **Deploy MinIO** (skip if already running for 3scale):

   ```bash
   oc apply -f resources/minio/deployment.yaml -n rhdh
   oc apply -f resources/minio/persistent-volume-claim.yaml -n rhdh
   oc apply -f resources/minio/service.yaml -n rhdh
   ```

2. **Create MinIO credentials secret**:

   ```bash
   MINIO_USER=$(openssl rand -base64 16)
   MINIO_PASSWORD=$(openssl rand -base64 16)
   oc create secret generic minio \
     --from-literal=minio_root_user="${MINIO_USER}" \
     --from-literal=minio_root_password="${MINIO_PASSWORD}" \
     -n rhdh
   ```

   You can also use `resources/minio/minio-secret.yaml` as a reference for the expected secret
   structure.

3. **Create the TechDocs bucket** by applying the bucket init job:

   ```bash
   NAMESPACE=rhdh envsubst '${NAMESPACE}' < resources/techdocs/create-bucket-job.yaml \
     | oc apply -f - -n rhdh
   oc wait --for=condition=complete --timeout=120s job/techdocs-bucket-init -n rhdh
   oc delete job techdocs-bucket-init -n rhdh
   ```

4. **Patch `rhdh-secrets`** with the TechDocs S3 connection values:

   ```bash
   oc patch secret rhdh-secrets -n rhdh --type=merge -p \
     '{"stringData":{
       "TECHDOCS_S3_BUCKET_NAME":"techdocs",
       "TECHDOCS_S3_ENDPOINT":"http://minio.rhdh.svc.cluster.local:9000",
       "TECHDOCS_S3_ACCESS_KEY_ID":"<minio-user>",
       "TECHDOCS_S3_SECRET_ACCESS_KEY":"<minio-password>",
       "TECHDOCS_S3_REGION":"us-east-1"
     }}'
   ```

5. **Build and publish docs**:

   ```bash
   oc apply -f resources/techdocs/build-and-publish-docs-job.yaml -n rhdh
   oc wait --for=condition=complete --timeout=600s job/techdocs-build-and-publish -n rhdh
   ```

6. **Enable the TechDocs plugins** in `config/dynamic-plugins.yaml` by setting `disabled: false`
   for all three techdocs packages, then redeploy RHDH.

   Catalog entities (`rhdh-test-instance`, `minio-object-storage`, `techdocs-sample-service`) are
   applied automatically by `setup-resources.sh` from `resources/catalog-entities/` — no manual
   step required.

### Automatic Setup

#### Everything

Run the full deploy script with `techdocs` in the plugins list:

```bash
./deploy.sh --plugins techdocs
```

#### Just the TechDocs Integration

```bash
./scripts/plugins/config-techdocs-plugin.sh
```

---

## Demo Data

### Demo Artifacts

The setup builds and publishes the docs from this repository's own `docs/` directory and renders
them for the `rhdh-test-instance` catalog entity.

### Demo Catalog Entities

The following entities are registered unconditionally by `setup-resources.sh`:

- **rhdh-test-instance** (Component) — the test instance repo itself, with a **Docs** tab that
  renders the published MkDocs site.
  - Annotation: `backstage.io/techdocs-ref: dir:.`
  - Owner: `group:default/guardians-of-the-galaxy`
- **minio-object-storage** (Resource) — the shared MinIO storage backend.
  - Owner: `group:default/x-men`
- **techdocs-sample-service** (Component) — example service showing how to wire up TechDocs
  annotations on any catalog entity.
  - Owner: `group:default/avengers`

### Configuration

Demo doc publishing is automatically triggered during setup. To disable:

```bash
export POPULATE_DEMO_DATA=false
./scripts/plugins/config-techdocs-plugin.sh
```

To manually rebuild and republish docs:

```bash
oc delete job techdocs-build-and-publish -n rhdh 2>/dev/null || true
oc apply -f resources/techdocs/build-and-publish-docs-job.yaml -n rhdh
oc wait --for=condition=complete --timeout=600s job/techdocs-build-and-publish -n rhdh
```

---

## Shared MinIO Instance

To avoid wasting cluster resources, TechDocs and 3scale **share a single MinIO deployment** when
both plugins are enabled.

The `deploy_techdocs` function checks whether MinIO is already running before attempting to deploy
it:

```text
MinIO deployed?  ──YES──► TechDocs reuses it
                 └──NO───► TechDocs deploys MinIO for itself
```

Teardown is symmetrical: MinIO is only removed when **neither** plugin needs it (checked by probing
for the `3scale` secret).

---

## Demo

1. Open RHDH and click **Docs** in the left sidebar.
2. You should see the **RHDH Test Instance** documentation site.
3. Navigate to the `rhdh-test-instance` component in the catalog and click the **Docs** tab to
   view the docs inline.
4. Use the search bar — TechDocs content is indexed and searchable.

---

## Related Files

- `scripts/plugins/config-techdocs-plugin.sh` — setup script
- `resources/techdocs/dynamic-plugins.yaml` — plugin overlay (bare list for `_append_plugin_dynamic_config`)
- `resources/techdocs/create-bucket-job.yaml` — short-lived Job that creates the `techdocs` MinIO bucket
- `resources/techdocs/build-and-publish-docs-job.yaml` — Job that builds and publishes the MkDocs site
- `resources/minio/` — shared MinIO deployment files
- `config/app-config-rhdh.yaml` — base RHDH app config
- `config/dynamic-plugins.yaml` — plugin enablement
- `mkdocs.yml` — MkDocs site config (root of repo)
- `docs/` — Markdown source for this documentation site
