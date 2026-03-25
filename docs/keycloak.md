# Plugin: `backstage-community-plugin-catalog-backend-module-keycloak`

## Description

The `catalog-backend-module-keycloak` plugin enables integration between RHDH and a Keycloak
identity provider. It ingests users and groups from a configured Keycloak realm directly into the
Backstage catalog, allowing centralized identity management to power the software catalog's
ownership model and RBAC policies.

This integration deploys a self-hosted Keycloak instance via the
[Bitnami Helm chart](https://github.com/bitnami/charts/tree/main/bitnami/keycloak) and provisions
a dedicated `rhdh` realm with an OIDC client, test users, and groups. RHDH is configured to use
Keycloak for both authentication (OIDC sign-in) and catalog population (user/group ingestion).

---

## How to Configure

### Manual Setup

1. Deploy Keycloak via the Bitnami Helm chart:

   ```bash
   helm repo add bitnami https://charts.bitnami.com/bitnami
   helm upgrade --install keycloak bitnami/keycloak \
     --namespace rhdh \
     --values <(envsubst < resources/keycloak/keycloak-values.yaml)
   ```

2. Create an OpenShift Route for Keycloak (HTTP — no TLS, to avoid self-signed cert issues with RHDH's OIDC client):

   ```bash
   oc apply -f - --namespace=rhdh <<EOF
   apiVersion: route.openshift.io/v1
   kind: Route
   metadata:
     name: keycloak
   spec:
     to:
       kind: Service
       name: keycloak
     port:
       targetPort: http
   EOF
   ```

3. Create the `rhdh` realm and OIDC client, then provision users and groups via the Keycloak REST API.

4. Update the `rhdh-secrets` Secret to include:

   ```bash
   oc patch secret rhdh-secrets -n rhdh --type=merge -p '{
     "stringData": {
       "KEYCLOAK_BASE_URL": "<keycloak-http-url>",
       "KEYCLOAK_METADATA_URL": "<keycloak-http-url>/realms/rhdh",
       "KEYCLOAK_REALM": "rhdh",
       "KEYCLOAK_LOGIN_REALM": "rhdh",
       "KEYCLOAK_CLIENT_ID": "rhdh-client",
       "KEYCLOAK_CLIENT_SECRET": "<client-secret>"
     }
   }'
   ```

5. Apply the Keycloak catalog provider and OIDC auth configuration by adding the plugin overlay to
   your dynamic plugins ConfigMap. The full `pluginConfig` block is in
   `resources/keycloak/dynamic-plugins.yaml` — see that file for the complete and up-to-date
   configuration including the catalog provider schedule, OIDC prompt settings, and sign-in
   resolvers:

   ```bash
   oc create configmap dynamic-plugins-overrides \
     --from-file=dynamic-plugins.yaml=resources/keycloak/dynamic-plugins.yaml \
     --namespace=rhdh \
     --dry-run=client -o yaml | oc apply -f - --namespace=rhdh
   ```

---

### Automatic Setup

Automated setup is available in two levels depending on how much you want configured for you.

#### Everything

The plugin is already enabled (`disabled: false`) in `resources/keycloak/dynamic-plugins.yaml`.

**Run:**

```bash
./deploy.sh
```

This will:

- Deploy Keycloak via the Bitnami Helm chart
- Create an OpenShift Route (HTTP) for the Keycloak service
- Configure the `rhdh` realm, OIDC client (`rhdh-client`), and service account roles
- Provision all test users and groups
- Patch `rhdh-secrets` with Keycloak connection details
- Enable OIDC sign-in and the Keycloak catalog provider in RHDH

#### Just the Integration

Only deploys and configures Keycloak. Use this if you already have an RHDH instance running and
just need to stand up the Keycloak integration.

**Run:**

```bash
./scripts/plugins/config-keycloak-plugin.sh
```

This script:

- Deploys Keycloak via Bitnami Helm chart
- Creates an OpenShift Route (HTTP)
- Creates the `rhdh` realm, OIDC client, and service account role bindings
- Provisions all test users and groups from `resources/keycloak/users.json` and `groups.json`
- Patches `rhdh-secrets` with Keycloak connection details

---

## Demo

To verify the integration is working:

1. Navigate to your RHDH instance's **Catalog** page.
2. Filter by **Kind: User** and confirm that users from the `rhdh` Keycloak realm appear, for example:
   - `ant_man` (Scott Lang) — `fantastic-four`
   - `captain_america` (Steve Rogers) — `avengers`
   - `wolverine` (Logan Howlett) — `x-men`
   - `star_lord` (Peter Quill) — `guardians-of-the-galaxy`
3. Filter by **Kind: Group** and confirm the following groups are present:
   - `avengers`, `defenders`, `fantastic-four`, `guardians-of-the-galaxy`, `x-force`, `x-men`, `cluster-admins`
4. Sign in using any of the test users. Credentials are stored in the `keycloak-test-credentials`
   Secret in your deployment namespace:

   ```bash
   oc get secret keycloak-test-credentials -n rhdh \
     -o jsonpath='{.data.KEYCLOAK_USER_PASSWORD}' | base64 -d
   ```

---

## Related Files

- `scripts/plugins/config-keycloak-plugin.sh`
- `resources/keycloak/keycloak-values.yaml`
- `resources/keycloak/rhdh-client.json`
- `resources/keycloak/users.json`
- `resources/keycloak/groups.json`
- `resources/keycloak/dynamic-plugins.yaml`
- `resources/catalog-entities/operators.yaml`

---

## Notes

- **Helm chart deployment**: This integration uses the Bitnami Keycloak Helm chart, not the RHSSO
  Operator. The `rhsso-operator` and `keycloak` entries in the catalog (`resources/catalog-entities/operators.yaml`)
  represent the identity infrastructure conceptually. In a production deployment, RHSSO Operator
  would typically be used; for test instances, the Bitnami chart is simpler and faster to deploy.

- **HTTP Route (no TLS)**: The Keycloak OpenShift Route is created without TLS intentionally.
  RHDH's Node.js OIDC client would reject a self-signed certificate when fetching the OIDC
  discovery document, causing authentication to fail. Using plain HTTP avoids this entirely for
  disposable test clusters.

- **Internal registry images**: `resources/keycloak/keycloak-values.yaml` points to images in the
  OpenShift internal registry (`image-registry.openshift-image-registry.svc:5000`) via ImageStream
  imports. The `envsubst` call in the deploy script resolves `${NAMESPACE}` in the values file at
  install time.

- **Test credentials**: All test users share a single randomly generated password, created at
  deploy time and stored in the `keycloak-test-credentials` Secret. Usernames and group
  memberships are defined in `resources/keycloak/users.json` and `groups.json` and are never
  hardcoded in scripts.
