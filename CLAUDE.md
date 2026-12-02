# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

**quick-k8s** is a GitHub Action for deploying Kubernetes clusters on GitHub Actions runners. It's a composite action using shell scripts that supports KinD (Kubernetes in Docker) and Minikube as cluster providers, with optional CNI (Calico or Cilium), Istio service mesh, OLM (Operator Lifecycle Manager), and local Docker registry.

**Target Environment**: Linux (Ubuntu 22.04/24.04/26.04, x86 and ARM64).

## Commands

```bash
# Lint shell scripts (shellcheck + shfmt) and Python scripts
make lint

# Auto-format shell scripts with shfmt and fix Python lint
make fix-lint

# Run Docker-free tests for shell helpers (requires BATS)
make test

# Check lint/test tool installation
make tool-precheck

# Run actionlint on .github/workflows (if installed)
make lint-action

# Clean temporary files
make clean
```

Install the local tools with `brew install shellcheck shfmt bats` and
`pipx install ruff` on macOS, or `sudo apt-get install shellcheck bats` plus the
shfmt release binary and `pip install ruff` on Ubuntu.

## Architecture

### Composite Action Flow

The action executes in sequence via `action.yml`:
1. **Input validation** - Validates all inputs (versions, providers, ports, node counts)
2. **GitHub status check** - Verifies GitHub services are operational
3. **Disk optimization** - Uses `palmsoftware/quick-cleanup` for adaptive disk management
4. **Binary installation** - Installs KinD or Minikube (with caching)
5. **Cluster creation** - Creates cluster using generated or custom config
6. **CNI installation** - Installs Calico or Cilium (optional, can be skipped for bring-your-own-CNI)
7. **Optional features** - OLM, Istio, local registry
8. **Cleanup** - Removes temporary files

### Script Organization (`/scripts/`)

Each script handles a single responsibility:
- `install-kind.sh`, `install-minikube.sh` - Binary installation with fallback URLs
- `generate-kind-config.sh` - Creates KinD YAML config from action inputs
- `start-minikube.sh` - Starts Minikube with appropriate flags
- `install-{calico,cilium,istio,olm,metallb,cert-manager,ingress-nginx,metrics-server,prometheus,thanos,operator-sdk,telco-operators}.sh` - Component installers
- `install-oc-tools.sh` - Installs `kubectl`/`oc` at the requested OpenShift release level
- `wait-for-pods.sh`, `diagnose-failure.sh`, `log-timing.sh` - Readiness waiting and failure diagnostics
- `setup-local-registry.sh` - Docker registry setup with cluster connectivity
- `pre-cluster-optimization.sh`, `pre-flight-check.sh` - Disk space management
- `check-github-status.sh`, `validate-github-version.sh` - External service checks
- `update-docs-version.sh` - Keeps pinned-version snippets in docs/examples in sync
- `lib/` - Sourceable helpers (`retry.sh`, `cert-manager.sh`, shell utilities), covered by `tests/*.bats`

### Version Management

Nightly workflows auto-update dependency versions in `action.yml`:
- `version-updates.yml` - Calico, Cilium, KinD, Minikube, Istio, cert-manager, ingress-nginx, metrics-server, operator-sdk, kube-prometheus, Thanos, MetalLB
- `olm-update.yml` - Operator Lifecycle Manager
- `ocp-version-update.yml` - OpenShift release level for the oc/oc-tools bootstrap
- `kind-node-image-update.yml` - KinD default node image

Updates fetch latest versions from GitHub API, validate semver format, and create PRs via `peter-evans/create-pull-request`.

The pinned-version snippets in `docs/`, `README.md`, `COMPATIBILITY.md` and `examples/` are kept in step with `action.yml` by `scripts/update-docs-version.sh`, which the version-update job runs after bumping the default; the job fails rather than opening a PR if a stale occurrence of the previous version survives. A version that appears only in prose (not as `<field>: <version>`) cannot be rewritten, so the job fails on it by design — drop the literal version from the prose instead of pinning it twice.

## Key Patterns

### Shell Script Standards

- **Linting**: All scripts in `scripts/` must pass shellcheck, `shfmt -d -i 2 -ci`, and (for `.py`) the Python lint in `make lint`
- **Retry logic**: GitHub API calls use 3-attempt retry with exponential backoff
- **Architecture mapping**: Converts GitHub Actions arch (`x64`, `arm64`) to tool-specific names (`amd64`, `arm64`)
- **Fallback URLs**: Primary download + fallback for reliability
- **Binary caching**: Binaries cached in `/tmp/` for reuse across workflow runs

### Minikube CNI Constraint

When `disableDefaultCni: true`, Minikube **must** use Docker runtime (not containerd). This is enforced in `start-minikube.sh`:
```bash
if [ "$DISABLE_CNI" = "true" ]; then
  MINIKUBE_CMD="$MINIKUBE_CMD --container-runtime=docker"
fi
```

### Kubernetes Version Extraction

Minikube extracts K8s version from the node image tag:
```bash
K8S_VERSION=$(echo "$NODE_IMAGE" | sed -E 's/.*:([^@]+)@.*/\1/')
```

## CI Workflows

### `pre-main.yml` - Primary CI
- Triggers: Push to main, PRs, manual dispatch
- **Lint job blocks all other jobs** - Must pass before tests run
- Lint job installs pinned shellcheck and actionlint, then runs `make lint`, `make lint-action` and `make test`
- `run-quick-k8s`: the full matrix — 6 OS (ubuntu-{22,24,26}.04 × {x86,arm}) × 2 providers (KinD, Minikube) — with OLM, Istio (minimal) and cert-manager enabled
- Feature jobs (`ubuntu-24.04` only): local registry (both providers), CNI skip, Calico dual-stack, custom KinD config, input validation, cert-manager, ingress-nginx, cluster name, worker node labels, metrics-server, operator-sdk, cluster monitoring, MetalLB, Cilium

### `nightly.yml` - Extended Testing
- Triggers: Daily at midnight UTC
- Multi-node cluster tests
- Resource optimization verification

### Action pinning

Every `uses:` in `.github/workflows/` and `action.yml` must reference a full
40-character commit SHA with a trailing `# vX.Y.Z` comment, not a mutable tag.
A tag can be moved or a compromised release published under it without any
commit to this repo. `uses: ./` (the local action) is exempt. Dependabot's
`github-actions` ecosystem (`.github/dependabot.yml`) keeps the pins current.

## Important Implementation Details

### Disk Space Management

GitHub Actions free-tier runners have limited disk. The action:
1. Uses `palmsoftware/quick-cleanup@v0` for intelligent adaptive cleanup
2. Relocates Docker/containerd storage to larger `/mnt` partition
3. Validates minimum 8GB free before cluster creation
4. Runs `pre-cluster-optimization.sh` for final cleanup before cluster start

### Local Registry Setup

When `installLocalRegistry: true`:
- Starts the pinned `registry` image (`REGISTRY_IMAGE` — release + digest) on the specified port
- Connects to KinD network (for KinD provider)
- Creates ConfigMap in `kube-public` for discoverability
- Accessible at `localhost:<port>` from host and cluster

### Input Validation

All version inputs are validated:
- Semver format check via regex
- GitHub API validation to confirm release exists
- Retry logic for flaky API calls
- `scripts/validate-all-versions.sh` runs all enabled components' validations concurrently (one background job per component, failures collected) so the pre-cluster delay is the slowest single check

### Checksum verification

`scripts/verify-checksum.sh` fails the build when a checksum file cannot be
downloaded, the expected binary entry is missing, or the checksum cannot be
parsed — blocking the "suppress the checksum fetch" bypass. The checksum fetch
is retried for transient network errors before failing. Set
`VERIFY_CHECKSUMS=false` for an explicit (discouraged) opt-out. OLM is
installed from pinned release manifests rather than a downloaded `install.sh`,
so it needs no script checksum.

## Release Process

- Semantic versioning (v0.0.x)
- `update-major-tag.yml` maintains major version tags (v0)
- Pre-main tests must pass before release
