#!/usr/bin/env bash
set -euo pipefail

OLM_VERSION="${1:-v0.45.0}"
TIMEOUT="${COMPONENT_TIMEOUT:-300}"
OLM_BASE_URL="https://github.com/operator-framework/operator-lifecycle-manager/releases/download"

# shellcheck source=diagnose-failure.sh
source "$(dirname "$0")/diagnose-failure.sh"
# shellcheck source=lib/retry.sh
source "$(dirname "$0")/lib/retry.sh"

echo "::group::Installing OLM $OLM_VERSION"
OLM_ASSETS_DIR=$(mktemp -d)
trap 'rm -rf "$OLM_ASSETS_DIR" install.sh; echo "::endgroup::"' EXIT

echo "Installing OLM version $OLM_VERSION"

for cmd in curl kubectl; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "::error::$cmd is not installed." >&2
    exit 1
  fi
done

# The upstream installer fetches crds.yaml and olm.yaml itself via
# `kubectl create -f <url>` with no retry, so a transient CDN error (for
# example the non-standard 618 seen from GitHub's release-asset CDN) aborts
# the whole step. Prefetch both manifests here with retries, then hand the
# upstream installer a local base URL so it reads them from disk.
OLM_ASSETS_VERSION_DIR="$OLM_ASSETS_DIR/$OLM_VERSION"
mkdir -p "$OLM_ASSETS_VERSION_DIR"

download_olm_asset() {
  local asset="$1"
  curl -fSL --retry 3 --retry-delay 5 --retry-all-errors \
    "$OLM_BASE_URL/$OLM_VERSION/$asset" -o "$OLM_ASSETS_VERSION_DIR/$asset"
}

for asset in crds.yaml olm.yaml; do
  if ! retry_with_backoff 5 5 download_olm_asset "$asset" ||
    [ ! -s "$OLM_ASSETS_VERSION_DIR/$asset" ]; then
    echo "::error::Failed to download OLM asset $asset for version $OLM_VERSION. Check network connectivity or verify the OLM version exists."
    exit 1
  fi
done

download_olm_installer() {
  curl -fSL --retry 3 --retry-delay 5 --retry-all-errors \
    "$OLM_BASE_URL/$OLM_VERSION/install.sh" -o install.sh
}

if ! retry_with_backoff 5 5 download_olm_installer || [ ! -s install.sh ]; then
  echo "::error::Failed to download OLM install script for version $OLM_VERSION. Check network connectivity or verify the OLM version exists."
  exit 1
fi

echo "::warning::Checksum verification skipped for OLM install script - no checksum published for install.sh"

chmod +x install.sh
# The second argument makes upstream install.sh resolve crds.yaml/olm.yaml
# under the local prefetched directory instead of the release URL.
install_output=$(./install.sh "$OLM_VERSION" "$OLM_ASSETS_DIR" 2>&1) || {
  echo "$install_output"
  diagnose_failure "OLM" "$install_output"
  exit 1
}
echo "$install_output"

echo "Waiting for OLM pods to be ready..."
wait_for_pods_ready "olm" "OLM" "$TIMEOUT" --all || exit 1

pod_count=$(kubectl get pods --namespace=operators --no-headers 2>/dev/null | wc -l)
if [ "$pod_count" -gt 0 ]; then
  wait_for_pods_ready "operators" "OLM operators" "$TIMEOUT" --all || exit 1
else
  echo "No pods in operators namespace (expected — pods appear when operators are installed)"
fi
