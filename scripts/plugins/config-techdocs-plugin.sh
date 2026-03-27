#!/bin/bash

# =============================================================================
# TechDocs Plugin Configuration
# =============================================================================
# This script deploys and configures resources required for the TechDocs plugin.
# TechDocs uses MinIO as an S3-compatible backend for storing generated docs.
#
# Deployment method: plain Deployment/Service/PVC manifests
#
# Shared MinIO: If 3scale is also enabled, this script reuses the same MinIO
# instance rather than deploying a duplicate. The is_minio_deployed() helper
# checks whether MinIO is already running before attempting a new deployment.
#
# Functions are structured for round-robin execution:
#   1. deploy_techdocs                     — Deploy MinIO manifests + create Secret (quick)
#   2. config_secrets_for_techdocs_plugins — Wait for MinIO readiness, create bucket,
#                                            patch rhdh-secrets, append plugin overlay
#   3. apply_techdocs_labels               — Label MinIO resources for the K8s plugin
#   4. run_techdocs_initial_scan           — Submit the build-and-publish docs job
# =============================================================================

# =============================================================================
# MinIO shared-instance helpers
# =============================================================================

is_minio_deployed() {
  oc get deployment minio --namespace="${NAMESPACE}" &>/dev/null
}

get_minio_credentials() {
  MINIO_ROOT_USER=$(oc get secret minio --namespace="${NAMESPACE}" \
    -o jsonpath='{.data.minio_root_user}' 2>/dev/null | base64 -d)
  MINIO_ROOT_PASSWORD=$(oc get secret minio --namespace="${NAMESPACE}" \
    -o jsonpath='{.data.minio_root_password}' 2>/dev/null | base64 -d)

  if [[ -z "$MINIO_ROOT_USER" || -z "$MINIO_ROOT_PASSWORD" ]]; then
    echo "Error: Could not retrieve MinIO credentials from secret."
    return 1
  fi

  export MINIO_ROOT_USER
  export MINIO_ROOT_PASSWORD
}

# =============================================================================
# Step 1: Deploy MinIO (shared instance — only if not already running)
# =============================================================================
deploy_techdocs() {
  if is_minio_deployed; then
    echo "MinIO is already deployed — reusing existing instance for TechDocs."
    return 0
  fi

  echo "Deploying MinIO for TechDocs..."

  oc apply -f "$PWD/resources/minio/deployment.yaml"              --namespace="${NAMESPACE}"
  oc apply -f "$PWD/resources/minio/persistent-volume-claim.yaml" --namespace="${NAMESPACE}"
  oc apply -f "$PWD/resources/minio/service.yaml"                 --namespace="${NAMESPACE}"

  local minio_user minio_password
  minio_password=$(openssl rand -base64 16)
  minio_user=$(openssl rand -base64 16)

  oc create secret generic minio \
    --from-literal=minio_root_user="${minio_user}" \
    --from-literal=minio_root_password="${minio_password}" \
    --namespace="${NAMESPACE}" \
    --dry-run=client -o yaml | oc apply -f - --namespace="${NAMESPACE}"

  echo "MinIO deployed!"
}

# =============================================================================
# Step 2: Wait for MinIO readiness, create bucket, patch rhdh-secrets,
#         append plugin overlay
# =============================================================================
config_secrets_for_techdocs_plugins() {
  echo "Configuring secrets for TechDocs plugins..."

  # ---- Wait for MinIO ----
  echo "Waiting for MinIO to become ready..."
  SECONDS=0
  while true; do
    local ready
    ready=$(oc get deployment minio --namespace="${NAMESPACE}" \
      -o jsonpath='{.status.readyReplicas}' 2>/dev/null)

    if [[ "${ready:-0}" -ge 1 ]]; then
      echo "MinIO is ready!"
      break
    fi

    if [[ $SECONDS -ge ${TIMEOUT:-300} ]]; then
      echo "Warning: Timeout waiting for MinIO to become ready — continuing anyway."
      break
    fi

    echo "MinIO not ready yet (readyReplicas=${ready:-0}). Retrying in ${INTERVAL:-15}s..."
    sleep "${INTERVAL:-15}"
  done

  # ---- Create TechDocs bucket ----
  get_minio_credentials || return 1

  local minio_host="http://minio.${NAMESPACE}.svc.cluster.local:9000"
  local techdocs_bucket="techdocs"
  local techdocs_region="us-east-1"

  echo "Creating TechDocs bucket in MinIO..."
  oc delete job techdocs-bucket-init --namespace="${NAMESPACE}" 2>/dev/null || true
  envsubst '${NAMESPACE}' < "$PWD/resources/techdocs/create-bucket-job.yaml" \
    | oc apply -f - --namespace="${NAMESPACE}"

  oc wait --for=condition=complete --timeout=120s \
    job/techdocs-bucket-init --namespace="${NAMESPACE}" 2>/dev/null || \
    echo "Warning: TechDocs bucket init job did not complete in time — bucket may already exist."
  oc delete job techdocs-bucket-init --namespace="${NAMESPACE}" 2>/dev/null || true

  # ---- Patch rhdh-secrets ----
  oc patch secret rhdh-secrets -n "${NAMESPACE}" --type=merge -p \
    "$(jq -n \
      --arg bucket  "${techdocs_bucket}" \
      --arg endpoint "${minio_host}" \
      --arg key_id  "${MINIO_ROOT_USER}" \
      --arg secret  "${MINIO_ROOT_PASSWORD}" \
      --arg region  "${techdocs_region}" \
      '{
        "stringData": {
          "TECHDOCS_S3_BUCKET_NAME":    $bucket,
          "TECHDOCS_S3_ENDPOINT":       $endpoint,
          "TECHDOCS_S3_ACCESS_KEY_ID":  $key_id,
          "TECHDOCS_S3_SECRET_ACCESS_KEY": $secret,
          "TECHDOCS_S3_REGION":         $region
        }
      }')"

  _append_plugin_dynamic_config "${PWD}/resources/techdocs/dynamic-plugins.yaml" "TechDocs"

  echo "TechDocs secrets configured!"
}

# =============================================================================
# Step 3: Apply backstage.io/kubernetes-id labels to MinIO resources
# =============================================================================
apply_techdocs_labels() {
  echo "Applying Kubernetes labels for TechDocs/MinIO resources..."

  declare -A patterns=(
    ["minio"]="backstage.io/kubernetes-id=minio"
  )

  local resource_types=("pods" "deployments" "replicasets" "services" "persistentvolumeclaims")

  for resource in "${resource_types[@]}"; do
    for pattern in "${!patterns[@]}"; do
      local label="${patterns[$pattern]}"
      oc get "$resource" -n "${NAMESPACE}" --no-headers \
        -o custom-columns=":metadata.name" 2>/dev/null \
        | grep "$pattern" \
        | xargs -I {} oc label "$resource" {} "$label" --overwrite \
            -n "${NAMESPACE}" 2>/dev/null || true
    done
  done

  echo "Labels applied successfully!"
}

# =============================================================================
# Step 4: Build and publish demo docs (fire-and-forget)
# =============================================================================
run_techdocs_initial_scan() {
  if [[ "${POPULATE_DEMO_DATA:-true}" == "false" ]]; then
    echo "Demo data disabled — skipping TechDocs build."
    return 0
  fi

  echo "Submitting TechDocs build-and-publish job..."

  export TECHDOCS_REPO_URL="${TECHDOCS_REPO_URL:-https://github.com/redhat-developer/rhdh-test-instance.git}"
  export TECHDOCS_REPO_BRANCH="${TECHDOCS_REPO_BRANCH:-main}"

  # Delete any leftover job from a previous run so oc apply succeeds.
  oc delete job techdocs-build-and-publish \
    --namespace="${NAMESPACE}" 2>/dev/null || true

  envsubst '${TECHDOCS_REPO_URL} ${TECHDOCS_REPO_BRANCH}' \
    < "$PWD/resources/techdocs/build-and-publish-docs-job.yaml" \
    | oc apply -f - --namespace="${NAMESPACE}"

  echo "TechDocs build job submitted — docs will appear once the job completes."
}

# =============================================================================
# Teardown
# =============================================================================
uninstall_techdocs() {
  echo "Uninstalling TechDocs resources..."

  oc delete job techdocs-build-and-publish \
    --namespace="${NAMESPACE}" 2>/dev/null || true

  # Only remove MinIO if 3scale is NOT also enabled, to avoid breaking it.
  # We check whether the 3scale secret (which 3scale writes) still exists as a
  # proxy for "3scale is/was enabled and owns this MinIO instance".
  if ! oc get secret 3scale --namespace="${NAMESPACE}" &>/dev/null; then
    echo "3scale does not appear to be using MinIO — removing shared instance."
    oc delete secret minio                --namespace="${NAMESPACE}" 2>/dev/null || true
    oc delete service minio               --namespace="${NAMESPACE}" 2>/dev/null || true
    oc delete deployment minio            --namespace="${NAMESPACE}" 2>/dev/null || true
    oc delete persistentvolumeclaim minio --namespace="${NAMESPACE}" 2>/dev/null || true
  else
    echo "3scale is using the shared MinIO instance — leaving it in place."
  fi

  echo "TechDocs uninstalled!"
}

# =============================================================================
# Main (standalone execution)
# =============================================================================
main() {
  if [[ ! -f "${PWD}/.env" ]]; then
    echo "Error: .env file not found. Copy .env.example to .env and fill in your values."
    exit 1
  fi
  source "${PWD}/.env"

  echo "=============================================="
  echo "Configuring TechDocs Plugin"
  echo "=============================================="

  deploy_techdocs
  config_secrets_for_techdocs_plugins
  apply_techdocs_labels
  run_techdocs_initial_scan

  echo ""
  echo "=============================================="
  echo "TechDocs configuration complete!"
  echo "=============================================="

  exit "${OVERALL_RESULT:-0}"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main
fi
