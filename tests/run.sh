#!/usr/bin/env bash
set -euo pipefail

image=${1:?usage: tests/run.sh <image>}
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tag="ansible-role-postgresql-test:${image//[:\/]/-}"
container=
allowed='\[DEPRECATION WARNING\]: (oneline|tree) has been deprecated|CryptographyDeprecationWarning:? DSA is deprecated'
log=$(mktemp "${TMPDIR:-/tmp}/run.XXXXXX")

cleanup() {
  rm -f "$log"
  if [ -n "$container" ]; then docker rm --force "$container" >/dev/null; fi
}
trap cleanup EXIT

fail() {
  echo "run.sh: $1" >&2
  exit 1
}

if [[ $image == debian:13 ]]; then
  (cd "$root" && ANSIBLE_DEPRECATION_WARNINGS=true ansible-lint --offline --config-file /dev/null) 2>&1 | tee "$log"
  if grep -Ei 'deprecat(ion ?warning|ed\])' "$log" | grep -vE "$allowed"; then
    fail "a deprecation warning from ansible-lint"
  fi
fi

docker build --quiet --build-arg "BASE=$image" --tag "$tag" "$root/tests"
container=$(docker run --detach --name "ansible-role-postgresql-test-$$" --privileged --cgroupns=private \
  --tmpfs /run --tmpfs /tmp --volume "$root:/role:ro" "$tag")

for _ in $(seq 30); do
  state=$(docker exec "$container" systemctl is-system-running 2>/dev/null || true)
  case $state in running | degraded) break ;; esac
  sleep 1
done
case $state in running | degraded) ;; *) fail "systemd did not start: $state" ;; esac

docker exec "$container" /role/tests/cases.sh
echo "run.sh: every case passed on $image"
