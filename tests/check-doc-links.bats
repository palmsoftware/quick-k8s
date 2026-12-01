#!/usr/bin/env bats

SCRIPT="$BATS_TEST_DIRNAME/../scripts/check-doc-links.sh"

setup() {
  TEST_TMPDIR=$(mktemp -d)
  mkdir -p "$TEST_TMPDIR/bin"

  CURL_CODE=200
  export CURL_CODE

  cat >"$TEST_TMPDIR/bin/curl" <<'EOF'
#!/usr/bin/env bash
# The script only cares about the -w '%{http_code}' output.
printf '%s' "$CURL_CODE"
EOF
  chmod +x "$TEST_TMPDIR/bin/curl"

  PATH="$TEST_TMPDIR/bin:$PATH"
  export PATH
}

teardown() {
  rm -rf "$TEST_TMPDIR"
}

@test "passes when relative links and anchors resolve" {
  cat >"$TEST_TMPDIR/README.md" <<'EOF'
# Docs
See [the guide](docs/guide.md) and [a section](#docs).
EOF
  mkdir -p "$TEST_TMPDIR/docs"
  printf '# Guide\n' >"$TEST_TMPDIR/docs/guide.md"

  DOC_ROOT="$TEST_TMPDIR" CHECK_EXTERNAL=0 run bash "$SCRIPT"

  [ "$status" -eq 0 ]
}

@test "fails and names the file when a relative link is broken" {
  cat >"$TEST_TMPDIR/README.md" <<'EOF'
See [missing](docs/nope.md).
EOF

  DOC_ROOT="$TEST_TMPDIR" CHECK_EXTERNAL=0 run bash "$SCRIPT"

  [ "$status" -ne 0 ]
  [[ "$output" == *"broken relative link"* ]]
  [[ "$output" == *"docs/nope.md"* ]]
}

@test "resolves parent-relative links" {
  mkdir -p "$TEST_TMPDIR/docs"
  printf '# Top\n' >"$TEST_TMPDIR/README.md"
  cat >"$TEST_TMPDIR/docs/page.md" <<'EOF'
Back to [top](../README.md)
EOF

  DOC_ROOT="$TEST_TMPDIR" CHECK_EXTERNAL=0 run bash "$SCRIPT"

  [ "$status" -eq 0 ]
}

@test "strips query strings and fragments before resolving" {
  printf '# Top\n' >"$TEST_TMPDIR/README.md"
  cat >"$TEST_TMPDIR/page.md" <<'EOF'
See [readme](README.md?raw=true#section).
EOF

  DOC_ROOT="$TEST_TMPDIR" CHECK_EXTERNAL=0 run bash "$SCRIPT"

  [ "$status" -eq 0 ]
}

@test "resolves leading-slash links from the doc root" {
  printf '# Top\n' >"$TEST_TMPDIR/README.md"
  cat >"$TEST_TMPDIR/page.md" <<'EOF'
See [root](/README.md).
EOF

  DOC_ROOT="$TEST_TMPDIR" CHECK_EXTERNAL=0 run bash "$SCRIPT"

  [ "$status" -eq 0 ]
}

@test "external 2xx links pass" {
  printf '[ok](https://example.test/fine)\n' >"$TEST_TMPDIR/README.md"

  DOC_ROOT="$TEST_TMPDIR" CHECK_EXTERNAL=1 run bash "$SCRIPT"

  [ "$status" -eq 0 ]
}

@test "a broken external link fails" {
  CURL_CODE=404
  printf '[gone](https://example.test/gone)\n' >"$TEST_TMPDIR/README.md"

  DOC_ROOT="$TEST_TMPDIR" CHECK_EXTERNAL=1 run bash "$SCRIPT"

  [ "$status" -ne 0 ]
  [[ "$output" == *"HTTP 404"* ]]
}

@test "bot-blocking external statuses warn but do not fail" {
  CURL_CODE=403
  printf '[blocked](https://example.test/blocked)\n' >"$TEST_TMPDIR/README.md"

  DOC_ROOT="$TEST_TMPDIR" CHECK_EXTERNAL=1 run bash "$SCRIPT"

  [ "$status" -eq 0 ]
  [[ "$output" == *"warning"* ]]
}
