#!/usr/bin/env bats

source "$BATS_TEST_DIRNAME/../scripts/lib/retry.sh"
source "$BATS_TEST_DIRNAME/../scripts/lib/olm.sh"

setup() {
  TEST_TMPDIR=$(mktemp -d)
  mkdir -p "$TEST_TMPDIR/bin"

  CALL_LOG="$TEST_TMPDIR/calls"
  SLEEP_LOG="$TEST_TMPDIR/sleeps"
  CURL_SUCCEED_ON_CALL=1
  CURL_EMPTY=0
  CURL_BODY="kind: List"
  export CALL_LOG SLEEP_LOG CURL_SUCCEED_ON_CALL CURL_EMPTY CURL_BODY

  cat >"$TEST_TMPDIR/bin/curl" <<'EOF'
#!/usr/bin/env bash
dest=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -o) dest="$2"; shift 2 ;;
    -w) shift 2 ;;
    -*) shift ;;
    *) shift ;;
  esac
done

call=0
[ -f "$CALL_LOG" ] && read -r call <"$CALL_LOG"
call=$((call + 1))
printf '%s\n' "$call" >"$CALL_LOG"

if [ "$call" -lt "$CURL_SUCCEED_ON_CALL" ]; then
  printf '%s' 618
  exit 22
fi

if [ "$CURL_EMPTY" = "1" ]; then
  printf '%s' 200
  exit 0
fi

printf '%s' "$CURL_BODY" >"$dest"
printf '%s' 200
exit 0
EOF
  chmod +x "$TEST_TMPDIR/bin/curl"

  cat >"$TEST_TMPDIR/bin/sleep" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$1" >>"$SLEEP_LOG"
EOF
  chmod +x "$TEST_TMPDIR/bin/sleep"

  PATH="$TEST_TMPDIR/bin:$PATH"
  export PATH
}

teardown() {
  rm -rf "$TEST_TMPDIR"
}

@test "download_olm_asset retries a transient 618 and then succeeds" {
  export CURL_SUCCEED_ON_CALL=3
  dest="$TEST_TMPDIR/crds.yaml"

  run retry_with_backoff 5 5 download_olm_asset \
    "https://example.test/v0.46.0/crds.yaml" "$dest"

  [ "$status" -eq 0 ]
  [ "$(cat "$dest")" = "kind: List" ]
  # Two retries means two sleeps from retry_with_backoff (curl's own retries
  # are stubbed out; the shared wrapper is what backs off here).
  [ "$(wc -l <"$SLEEP_LOG" | tr -d ' ')" -eq 2 ]
}

@test "download_olm_asset reports the HTTP status when it ultimately fails" {
  export CURL_SUCCEED_ON_CALL=999
  dest="$TEST_TMPDIR/crds.yaml"

  run retry_with_backoff 2 1 download_olm_asset \
    "https://example.test/v0.46.0/crds.yaml" "$dest"

  [ "$status" -ne 0 ]
  [[ "$output" == *"HTTP status: 618"* ]]
}

@test "download_olm_asset fails when the body is empty" {
  export CURL_EMPTY=1
  dest="$TEST_TMPDIR/crds.yaml"

  run download_olm_asset "https://example.test/v0.46.0/crds.yaml" "$dest"

  [ "$status" -ne 0 ]
  [[ "$output" == *"empty"* ]]
}
