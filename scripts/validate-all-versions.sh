#!/usr/bin/env bash
set -euo pipefail

# Validate every enabled component version in parallel.
#
# Each component is only validated when its feature is enabled, mirroring the
# per-step `if:` conditions that previously gated the individual validation
# steps in action.yml. Inputs are read from the environment:
#
#   GITHUB_TOKEN               token for the GitHub API
#   CLUSTER_PROVIDER           kind | minikube
#   DISABLE_DEFAULT_CNI        true | false
#   CNI_PLUGIN                 calico | cilium
#   INSTALL_CALICO             true | false
#   INSTALL_ISTIO              true | false
#   INSTALL_OLM                true | false
#   INSTALL_CERT_MANAGER       true | false
#   INSTALL_INGRESS_NGINX      true | false
#   INSTALL_METRICS_SERVER     true | false
#   INSTALL_METALLB            true | false
#   INSTALL_OPERATOR_SDK       true | false
#   ENABLE_CLUSTER_MONITORING  true | false
#   <COMPONENT>_VERSION        e.g. KIND_VERSION, CALICO_VERSION, ...

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
VALIDATOR="$SCRIPT_DIR/validate-github-version.sh"

pids=()
labels=()

is_true() { [ "${1:-}" = "true" ]; }

# validate <label> <component> <repo> <version> [tag-prefix]
validate() {
  local label="$1" component="$2" repo="$3" version="$4" prefix="${5:-}"
  echo "Validating ${label} version ${version} in the background..."
  if [ -n "$prefix" ]; then
    "$VALIDATOR" "$component" "$repo" "$version" "$prefix" &
  else
    "$VALIDATOR" "$component" "$repo" "$version" &
  fi
  pids+=("$!")
  labels+=("${label} (${version})")
}

if [ "${CLUSTER_PROVIDER:-}" = "kind" ]; then
  validate "KinD" "KinD" "kubernetes-sigs/kind" "${KIND_VERSION:-}"
elif [ "${CLUSTER_PROVIDER:-}" = "minikube" ]; then
  validate "Minikube" "Minikube" "kubernetes/minikube" "${MINIKUBE_VERSION:-}"
fi

if is_true "${DISABLE_DEFAULT_CNI:-}" && [ "${CNI_PLUGIN:-}" = "calico" ] && [ "${INSTALL_CALICO:-}" != "false" ]; then
  validate "Calico" "Calico" "projectcalico/calico" "${CALICO_VERSION:-}"
fi

if is_true "${DISABLE_DEFAULT_CNI:-}" && [ "${CNI_PLUGIN:-}" = "cilium" ]; then
  validate "Cilium CLI" "Cilium CLI" "cilium/cilium-cli" "${CILIUM_VERSION:-}"
fi

if is_true "${INSTALL_ISTIO:-}"; then
  validate "Istio" "Istio" "istio/istio" "${ISTIO_VERSION:-}"
fi

if is_true "${INSTALL_OLM:-}"; then
  validate "OLM" "OLM" "operator-framework/operator-lifecycle-manager" "${OLM_VERSION:-}"
fi

if is_true "${INSTALL_CERT_MANAGER:-}"; then
  validate "cert-manager" "cert-manager" "cert-manager/cert-manager" "${CERT_MANAGER_VERSION:-}"
fi

if is_true "${INSTALL_INGRESS_NGINX:-}"; then
  validate "ingress-nginx" "ingress-nginx" "kubernetes/ingress-nginx" "${INGRESS_NGINX_VERSION:-}" "controller-"
fi

if is_true "${INSTALL_METRICS_SERVER:-}"; then
  validate "metrics-server" "metrics-server" "kubernetes-sigs/metrics-server" "${METRICS_SERVER_VERSION:-}"
fi

if is_true "${INSTALL_METALLB:-}"; then
  validate "MetalLB" "MetalLB" "metallb/metallb" "${METALLB_VERSION:-}"
fi

if is_true "${INSTALL_OPERATOR_SDK:-}"; then
  validate "operator-sdk" "operator-sdk" "operator-framework/operator-sdk" "${OPERATOR_SDK_VERSION:-}"
fi

if is_true "${ENABLE_CLUSTER_MONITORING:-}"; then
  validate "kube-prometheus" "kube-prometheus" "prometheus-operator/kube-prometheus" "${KUBE_PROMETHEUS_VERSION:-}"
  validate "Thanos" "Thanos" "thanos-io/thanos" "${THANOS_VERSION:-}"
fi

if [ "${#pids[@]}" -eq 0 ]; then
  echo "No component versions to validate."
  exit 0
fi

echo "Validating ${#pids[@]} version(s) in parallel..."

failed=0
for index in "${!pids[@]}"; do
  if wait "${pids[$index]}"; then
    echo "✅ ${labels[$index]} validated"
  else
    echo "::error::Version validation failed for ${labels[$index]}"
    failed=$((failed + 1))
  fi
done

if [ "$failed" -ne 0 ]; then
  echo "::error::${failed} version validation(s) failed"
  exit 1
fi

echo "🎉 All ${#pids[@]} version(s) validated"
