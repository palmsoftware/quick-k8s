#!/usr/bin/env bats

SCRIPT="$BATS_TEST_DIRNAME/../scripts/validate-all-versions.sh"

setup() {
  TEST_TMPDIR=$(mktemp -d)
  mkdir -p "$TEST_TMPDIR/bin"

  CURL_LOG="$TEST_TMPDIR/curl-calls"
  SLEEP_LOG="$TEST_TMPDIR/sleeps"
  : >"$CURL_LOG"
  : >"$SLEEP_LOG"
  export CURL_LOG SLEEP_LOG

  cat >"$TEST_TMPDIR/bin/curl" <<'EOF'
#!/usr/bin/env bash
last=""
for arg in "$@"; do
  last="$arg"
done
printf '%s\n' "$last" >>"$CURL_LOG"
if [[ "$last" == *"v9.9.9"* ]]; then
  printf '404'
  exit 0
fi
printf '200'
exit 0
EOF
  chmod +x "$TEST_TMPDIR/bin/curl"

  cat >"$TEST_TMPDIR/bin/sleep" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$1" >>"$SLEEP_LOG"
exit 0
EOF
  chmod +x "$TEST_TMPDIR/bin/sleep"

  PATH="$TEST_TMPDIR/bin:$PATH"
  export PATH
  export GITHUB_TOKEN="test-token"
}

teardown() {
  rm -rf "$TEST_TMPDIR"
}

@test "validates only the components whose features are enabled" {
  CLUSTER_PROVIDER=kind KIND_VERSION=v0.20.0 \
    INSTALL_ISTIO=false INSTALL_OLM=false \
    run bash "$SCRIPT"

  [ "$status" -eq 0 ]
  # Only the KinD version should have been checked.
  [ "$(wc -l <"$CURL_LOG" | tr -d ' ')" -eq 1 ]
  grep -q "repos/kubernetes-sigs/kind/releases/tags/v0.20.0" "$CURL_LOG"
}

@test "validates multiple enabled components and passes" {
  CLUSTER_PROVIDER=kind KIND_VERSION=v0.20.0 \
    INSTALL_ISTIO=true ISTIO_VERSION=v1.20.0 \
    INSTALL_OLM=true OLM_VERSION=v0.46.0 \
    run bash "$SCRIPT"

  [ "$status" -eq 0 ]
  [ "$(wc -l <"$CURL_LOG" | tr -d ' ')" -eq 3 ]
}

@test "fails when any enabled component version is invalid" {
  CLUSTER_PROVIDER=kind KIND_VERSION=v0.20.0 \
    DISABLE_DEFAULT_CNI=true CNI_PLUGIN=calico CALICO_VERSION=v9.9.9 \
    run bash "$SCRIPT"

  [ "$status" -eq 1 ]
  [[ "$output" == *"Version validation failed for Calico"* ]]
}

@test "uses the controller- prefix for ingress-nginx" {
  INSTALL_INGRESS_NGINX=true INGRESS_NGINX_VERSION=v1.11.0 \
    run bash "$SCRIPT"

  [ "$status" -eq 0 ]
  grep -q "releases/tags/controller-v1.11.0" "$CURL_LOG"
}
