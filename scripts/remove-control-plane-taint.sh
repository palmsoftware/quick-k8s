#!/usr/bin/env bash
set -euo pipefail

# Script to remove the control plane taint from the control-plane nodes

echo "::group::Removing control-plane taint"
trap 'echo "::endgroup::"' EXIT

# Command precheck
if ! command -v kubectl >/dev/null 2>&1; then
  echo "::error::kubectl is not installed." >&2
  exit 1
fi

# Get the list of control-plane nodes
CONTROL_PLANE_NODES=$(kubectl get nodes --selector=node-role.kubernetes.io/control-plane -o name)
MASTER_NODES=$(kubectl get nodes --selector=node-role.kubernetes.io/master -o name)

# Remove the control-plane taint from the control-plane nodes
for node in $CONTROL_PLANE_NODES; do
  kubectl taint nodes "$node" node-role.kubernetes.io/control-plane:NoSchedule- || true
done

# Remove the master taint from the master nodes (deprecated)
for node in $MASTER_NODES; do
  kubectl taint nodes "$node" node-role.kubernetes.io/master:NoSchedule- || true
done
