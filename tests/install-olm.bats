#!/usr/bin/env bats

SCRIPT="$BATS_TEST_DIRNAME/../scripts/install-olm.sh"

setup() {
  TEST_TMPDIR=$(mktemp -d)
  mkdir -p "$TEST_TMPDIR/bin"

  CURL_LOG="$TEST_TMPDIR/curl-calls"
  KUBECTL_LOG="$TEST_TMPDIR/kubectl-calls"
  : >"$CURL_LOG"
  : >"$KUBECTL_LOG"
  export CURL_LOG KUBECTL_LOG

  cat >"$TEST_TMPDIR/bin/curl" <<'EOF'
#!/usr/bin/env bash
url=""
out=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    -w) shift 2 ;;
    -*) shift ;;
    *) url="$1"; shift ;;
  esac
done
printf '%s\n' "$url" >>"$CURL_LOG"
case "$url" in
  *install.sh*) echo "install.sh must not be fetched" >&2; exit 22 ;;
esac
[ -n "$out" ] && printf 'kind: List\n' >"$out"
printf '200'
exit 0
EOF
  chmod +x "$TEST_TMPDIR/bin/curl"

  cat >"$TEST_TMPDIR/bin/kubectl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$KUBECTL_LOG"
case "$*" in
  "get deployment olm-operator -n openshift-operator-lifecycle-manager") exit 1 ;;
  "get deployment olm-operator -n olm") exit 1 ;;
  get\ csv*) echo "Succeeded"; exit 0 ;;
esac
exit 0
EOF
  chmod +x "$TEST_TMPDIR/bin/kubectl"

  cat >"$TEST_TMPDIR/bin/sleep" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
  chmod +x "$TEST_TMPDIR/bin/sleep"

  PATH="$TEST_TMPDIR/bin:$PATH"
  export PATH
}

teardown() {
  rm -rf "$TEST_TMPDIR"
}

@test "installs from release manifests without fetching or running install.sh" {
  run bash "$SCRIPT" v0.46.0

  [ "$status" -eq 0 ]
  run grep -c "install.sh" "$CURL_LOG"
  [ "$output" -eq 0 ]
  run grep -c "crds.yaml" "$CURL_LOG"
  [ "$output" -eq 1 ]
  run grep -c "olm.yaml" "$CURL_LOG"
  [ "$output" -eq 1 ]
  run grep -c "create -f .*crds.yaml" "$KUBECTL_LOG"
  [ "$output" -eq 1 ]
  run grep -c "create -f .*olm.yaml" "$KUBECTL_LOG"
  [ "$output" -eq 1 ]
}

@test "refuses to install over a non-vanilla OLM" {
  cat >"$TEST_TMPDIR/bin/kubectl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$KUBECTL_LOG"
case "$*" in
  "get deployment olm-operator -n openshift-operator-lifecycle-manager") exit 0 ;;
esac
exit 0
EOF
  chmod +x "$TEST_TMPDIR/bin/kubectl"

  run bash "$SCRIPT" v0.46.0

  [ "$status" -ne 0 ]
  [[ "$output" == *"different configuration"* ]]
}

@test "applies no manifests when OLM is already installed in the olm namespace" {
  cat >"$TEST_TMPDIR/bin/kubectl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$KUBECTL_LOG"
case "$*" in
  "get deployment olm-operator -n openshift-operator-lifecycle-manager") exit 1 ;;
  "get deployment olm-operator -n olm") exit 0 ;;
  get\ csv*) echo "Succeeded"; exit 0 ;;
esac
exit 0
EOF
  chmod +x "$TEST_TMPDIR/bin/kubectl"

  run bash "$SCRIPT" v0.46.0

  [ "$status" -eq 0 ]
  run grep -c "create -f" "$KUBECTL_LOG"
  [ "$output" -eq 0 ]
}
