#!/usr/bin/env bash
# Sourceable utility that provides SHA256 checksum verification for downloaded binaries.
#
# Usage:
#   source "$(dirname "$0")/verify-checksum.sh"
#   verify_checksum <file> <expected_sha256>
#   download_and_verify_checksum <file> <checksum_url> [binary_name]

# Verify a file's SHA256 checksum against an expected value.
# Arguments:
#   $1 - Path to the file to verify
#   $2 - Expected SHA256 hash
verify_checksum() {
  local file="$1"
  local expected="$2"
  local actual

  if [ ! -f "$file" ]; then
    echo "::error::Checksum verification failed: file not found: $file"
    return 1
  fi

  actual=$(sha256sum "$file" | awk '{print $1}')
  if [ "$actual" != "$expected" ]; then
    echo "::error::Checksum verification failed for $file"
    echo "  Expected: $expected"
    echo "  Actual:   $actual"
    return 1
  fi
  echo "Checksum verified for $file"
}

# Download a checksum file and verify against a local file.
# Supports multiple checksum file formats:
#   - Hash only (e.g., Minikube: just the hash)
#   - "hash  filename" (e.g., KinD, operator-sdk)
#   - "hash filename" (e.g., Istio)
# Fails hard when the checksum cannot be downloaded, the binary entry cannot
# be found, or the checksum cannot be parsed, so an attacker cannot suppress
# verification by blocking the checksum fetch. Set VERIFY_CHECKSUMS=false to
# explicitly opt out (not recommended).
# Arguments:
#   $1 - Path to the file to verify
#   $2 - URL to download the checksum from
#   $3 - (Optional) Binary name to grep for in multi-entry checksum files
download_and_verify_checksum() {
  local file="$1"
  local checksum_url="$2"
  local binary_name="${3:-}"
  local checksum_content
  local expected

  if [ "${VERIFY_CHECKSUMS:-true}" != "true" ]; then
    echo "::warning::Checksum verification disabled via VERIFY_CHECKSUMS=${VERIFY_CHECKSUMS} - skipping verification for $file"
    return 0
  fi

  echo "Downloading checksum from: $checksum_url"
  if ! checksum_content=$(curl -fsSL --retry 3 --retry-delay 5 --retry-all-errors "$checksum_url" 2>/dev/null); then
    echo "::error::Could not download checksum file from $checksum_url - refusing to install an unverified binary (set VERIFY_CHECKSUMS=false to override)"
    return 1
  fi

  # If a binary name is given, extract the matching line from a multi-entry file
  if [ -n "$binary_name" ]; then
    local matching_line
    matching_line=$(echo "$checksum_content" | grep -F "$binary_name" | head -1)
    if [ -z "$matching_line" ]; then
      echo "::error::No checksum entry found for $binary_name in $checksum_url - refusing to install an unverified binary (set VERIFY_CHECKSUMS=false to override)"
      return 1
    fi
    expected=$(echo "$matching_line" | awk '{print $1}')
  else
    # Single-entry file: extract just the hash (first field, or only content)
    expected=$(echo "$checksum_content" | awk '{print $1}' | head -1)
  fi

  if [ -z "$expected" ]; then
    echo "::error::Could not parse checksum from $checksum_url - refusing to install an unverified binary (set VERIFY_CHECKSUMS=false to override)"
    return 1
  fi

  verify_checksum "$file" "$expected"
}
