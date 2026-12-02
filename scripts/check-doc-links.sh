#!/usr/bin/env bash
set -euo pipefail

# Check links in Markdown files.
#
# Relative links (including those with #anchors) must resolve to an existing
# file. External http(s) links must return a 2xx status; 401/403/429 are
# reported as warnings because many sites block automated requests.
#
# Environment:
#   DOC_ROOT        Directory to scan (default: repository root)
#   CHECK_EXTERNAL  Set to 0 to skip external URL checks (default: 1)
#   LINK_TIMEOUT    Per-request curl timeout in seconds (default: 20)

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
DOC_ROOT="${DOC_ROOT:-$(cd "$SCRIPT_DIR/.." && pwd)}"
CHECK_EXTERNAL="${CHECK_EXTERNAL:-1}"
LINK_TIMEOUT="${LINK_TIMEOUT:-20}"

errors=0
warnings=0
checked_external_file=$(mktemp)
trap 'rm -f "$checked_external_file"' EXIT

fail() {
  echo "::error::$1"
  errors=$((errors + 1))
}

warn() {
  echo "::warning::$1"
  warnings=$((warnings + 1))
}

check_relative() {
  local source_file="$1" target="$2"
  local dir
  dir=$(dirname "$source_file")

  # Strip any #fragment or ?query.
  local path="${target%%#*}"
  path="${path%%\?*}"
  [ -z "$path" ] && return 0 # pure anchor link like (#section)

  local resolved
  if [ "${path#/}" != "$path" ]; then
    resolved="$DOC_ROOT$path"
  else
    resolved="$dir/$path"
  fi

  if [ ! -e "$resolved" ]; then
    fail "$source_file: broken relative link '$target' (resolved to '$resolved')"
  fi
}

check_external() {
  local source_file="$1" url="$2"

  grep -qxF "$url" "$checked_external_file" && return 0
  printf '%s\n' "$url" >>"$checked_external_file"

  local code
  code=$(curl -sSL -o /dev/null --max-time "$LINK_TIMEOUT" \
    --retry 2 --retry-delay 2 -w '%{http_code}' "$url" 2>/dev/null) || code="000"

  case "$code" in
    2??) return 0 ;;
    401 | 403 | 429)
      warn "$source_file: external link '$url' returned $code (likely bot-blocking; not failing)"
      ;;
    *)
      fail "$source_file: external link '$url' returned HTTP $code"
      ;;
  esac
}

main() {
  local files found=0
  files=$(find "$DOC_ROOT" -name '*.md' -not -path '*/.git/*' | sort)

  while IFS= read -r file; do
    [ -z "$file" ] && continue
    found=$((found + 1))

    # Extract inline link targets: [text](target)
    while IFS= read -r target; do
      [ -z "$target" ] && continue
      # Trim surrounding whitespace and angle brackets.
      target=$(printf '%s' "$target" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e 's/^<//' -e 's/>$//')
      case "$target" in
        "" | "#"* | mailto:* | tel:*) continue ;;
        http://* | https://*)
          [ "$CHECK_EXTERNAL" = "1" ] && check_external "$file" "$target"
          ;;
        *)
          check_relative "$file" "$target"
          ;;
      esac
    done < <(grep -oE '\]\([^)]+\)' "$file" 2>/dev/null | sed -e 's/^](//' -e 's/)$//' || true)
  done <<<"$files"

  echo "Checked $found Markdown file(s): $errors error(s), $warnings warning(s)."
  [ "$errors" -eq 0 ]
}

main "$@"
