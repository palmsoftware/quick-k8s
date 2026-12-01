#!/usr/bin/env bash
# Sourceable helpers for fetching OLM release assets.
#
# Requires lib/retry.sh to be sourced first (for retry_with_backoff).
#
# Usage:
#   source "$(dirname "$0")/lib/retry.sh"
#   source "$(dirname "$0")/lib/olm.sh"
#   retry_with_backoff 5 5 download_olm_asset "$url" "$dest"

# download_olm_asset <url> <dest>
#
# Downloads a single OLM release asset. Transient failures are retried by curl
# itself: `--retry` covers 408/429/5xx and connection errors, and
# `--retry-all-errors` extends that to every error, including GitHub's
# non-standard `618` under abuse/rate limiting. The HTTP status is captured
# with `--write-out` and surfaced on failure so flakes are recognizable.
#
# Returns non-zero if the download fails or the destination is empty.
download_olm_asset() {
  local url="${1:?Usage: download_olm_asset <url> <dest>}"
  local dest="${2:?Usage: download_olm_asset <url> <dest>}"
  local status rc=0

  status=$(curl -fSL --retry 3 --retry-delay 5 --retry-all-errors \
    -w '%{http_code}' -o "$dest" "$url") || rc=$?

  if [ "$rc" -ne 0 ]; then
    echo "::warning::Failed to download $url (HTTP status: ${status:-unknown}, curl exit: $rc)" >&2
    return "$rc"
  fi

  if [ ! -s "$dest" ]; then
    echo "::warning::Downloaded $url is empty (HTTP status: ${status:-unknown})" >&2
    return 1
  fi

  return 0
}
