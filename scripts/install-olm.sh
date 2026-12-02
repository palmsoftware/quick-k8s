#!/usr/bin/env bash
set -euo pipefail

OLM_VERSION="${1:-v0.45.0}"
TIMEOUT="${COMPONENT_TIMEOUT:-300}"
OLM_BASE_URL="https://github.com/operator-framework/operator-lifecycle-manager/releases/download"

# shellcheck source=diagnose-failure.sh
source "$(dirname "$0")/diagnose-failure.sh"
# shellcheck source=lib/retry.sh
source "$(dirname "$0")/lib/retry.sh"
# shellcheck source=lib/olm.sh
source "$(dirname "$0")/lib/olm.sh"

echo "::group::Installing OLM $OLM_VERSION"
OLM_ASSETS_DIR=$(mktemp -d)
trap 'rm -rf "$OLM_ASSETS_DIR"; echo "::endgroup::"' EXIT

echo "Installing OLM version $OLM_VERSION"

for cmd in curl kubectl; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "::error::$cmd is not installed." >&2
    exit 1
  fi
done

# Install from the versioned release manifests directly rather than downloading
# and executing the upstream install.sh. OLM publishes no checksum for
# install.sh, so running it means trusting whatever the CDN serves. The two
# manifests it applies are fetched here with retries, and the install steps are
# performed locally so no third-party script is ever executed.
OLM_ASSETS_VERSION_DIR="$OLM_ASSETS_DIR/$OLM_VERSION"
mkdir -p "$OLM_ASSETS_VERSION_DIR"

for asset in crds.yaml olm.yaml; do
  if ! retry_with_backoff 5 5 download_olm_asset \
    "$OLM_BASE_URL/$OLM_VERSION/$asset" "$OLM_ASSETS_VERSION_DIR/$asset"; then
    echo "::error::Failed to download OLM asset $asset for version $OLM_VERSION. Check network connectivity or verify the OLM version exists."
    exit 1
  fi
done

CRDS_MANIFEST="$OLM_ASSETS_VERSION_DIR/crds.yaml"
OLM_MANIFEST="$OLM_ASSETS_VERSION_DIR/olm.yaml"

# Mirror the upstream installer's guard against clobbering a non-vanilla OLM
# (common on clusters that manage OLM themselves).
if kubectl get deployment olm-operator -n openshift-operator-lifecycle-manager >/dev/null 2>&1; then
  echo "::error::OLM is already installed in a different configuration (openshift-operator-lifecycle-manager). Exiting."
  exit 1
fi

if kubectl get deployment olm-operator -n olm >/dev/null 2>&1; then
  echo "OLM is already installed in the olm namespace; skipping creation."
else
  echo "Applying OLM CRDs from $CRDS_MANIFEST..."
  create_output=$(kubectl create -f "$CRDS_MANIFEST" 2>&1) || {
    echo "$create_output"
    diagnose_failure "OLM" "$create_output"
    exit 1
  }
  echo "$create_output"

  echo "Waiting for OLM CRDs to become Established..."
  wait_output=$(kubectl wait --for=condition=Established -f "$CRDS_MANIFEST" --timeout="${TIMEOUT}s" 2>&1) || {
    echo "$wait_output"
    diagnose_failure "OLM" "$wait_output"
    exit 1
  }
  echo "$wait_output"

  echo "Applying OLM manifests from $OLM_MANIFEST..."
  create_output=$(kubectl create -f "$OLM_MANIFEST" 2>&1) || {
    echo "$create_output"
    diagnose_failure "OLM" "$create_output"
    exit 1
  }
  echo "$create_output"
fi

echo "Waiting for OLM pods to be ready..."
wait_for_pods_ready "olm" "OLM" "$TIMEOUT" --all || exit 1

# The packageserver CSV reports Succeeded once the operator has reconciled it;
# its pod being Ready is necessary but not always sufficient.
echo "Waiting for packageserver CSV to reach Succeeded (timeout ${TIMEOUT}s)..."
deadline=$((SECONDS + TIMEOUT))
csv_phase=""
while [ "$SECONDS" -lt "$deadline" ]; do
  csv_phase=$(kubectl get csv -n olm packageserver -o jsonpath='{.status.phase}' 2>/dev/null || true)
  if [ "$csv_phase" = "Succeeded" ]; then
    break
  fi
  sleep 10
done
if [ "$csv_phase" != "Succeeded" ]; then
  echo "::error::packageserver CSV did not reach Succeeded (last phase: ${csv_phase:-unknown})"
  diagnose_failure "OLM" "packageserver CSV phase ${csv_phase:-unknown}"
  exit 1
fi
echo "packageserver CSV reached Succeeded"

pod_count=$(kubectl get pods --namespace=operators --no-headers 2>/dev/null | wc -l)
if [ "$pod_count" -gt 0 ]; then
  wait_for_pods_ready "operators" "OLM operators" "$TIMEOUT" --all || exit 1
else
  echo "No pods in operators namespace (expected — pods appear when operators are installed)"
fi
