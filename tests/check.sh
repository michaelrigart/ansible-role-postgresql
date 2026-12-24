#!/usr/bin/env bash
set -uo pipefail

allowed='\[DEPRECATION WARNING\]: (oneline|tree) has been deprecated|CryptographyDeprecationWarning:? DSA is deprecated'

log=$(mktemp "${TMPDIR:-/tmp}/check.XXXXXX") || exit 1
trap 'rm -f "$log"' EXIT

"$@" 2>&1 | tee "$log"
status=${PIPESTATUS[0]}

if grep -E '\[DEPRECATION WARNING\]|DeprecationWarning' "$log" | grep -vE "$allowed" >&2; then
  echo "check.sh: a deprecation warning outside the allowed ones" >&2
  exit 99
fi

exit "$status"
