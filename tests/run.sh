#!/usr/bin/env bash
set -euo pipefail

image=${1:?usage: tests/run.sh <image>}
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tag="ansible-role-postgresql-test:${image//[:\/]/-}"
log=$(mktemp "${TMPDIR:-/tmp}/run.XXXXXX")
container=

cleanup() {
  rm -f "$log"
  if [ -n "$container" ]; then docker rm --force "$container" >/dev/null; fi
}
trap cleanup EXIT

in_container() {
  docker exec --workdir /role "$container" "$@"
}

play() {
  in_container tests/check.sh /opt/ansible/bin/ansible-playbook \
    --inventory tests/inventory "tests/$1" "${@:2}" 2>&1 | tee "$log"
}

fail() {
  echo "run.sh: $1" >&2
  exit 1
}

unchanged() {
  grep -qE 'changed=0 +unreachable=0 +failed=0' "$log" || fail "the second run changed something"
}

pgdg_has_server() {
  in_container apt-cache policy postgresql-18 > "$log"
  grep -q 'apt\.postgresql\.org' "$log"
}

docker build --quiet --build-arg "BASE=$image" --tag "$tag" "$root/tests"
container=$(docker run --detach --privileged --cgroupns=private --tmpfs /run --tmpfs /tmp \
  --volume "$root:/role:ro" "$tag")

for _ in $(seq 30); do
  state=$(in_container systemctl is-system-running 2>/dev/null || true)
  case $state in running | degraded) break ;; esac
  sleep 1
done
case $state in running | degraded) ;; *) fail "systemd did not start: $state" ;; esac

echo "== Client only, without PGDG"
play client_only.yml

echo "== Defaults, on a host with the source file of an older version of the role"
in_container sh -c '. /etc/os-release
  echo "deb http://apt.postgresql.org/pub/repos/apt/ $VERSION_CODENAME-pgdg main 18" \
    > /etc/apt/sources.list.d/apt_postgresql_org_pub_repos_apt.list
  touch --date "2 hours ago" /var/lib/apt/lists
  if [ -e /var/lib/apt/periodic/update-success-stamp ]; then
    touch --date "2 hours ago" /var/lib/apt/periodic/update-success-stamp
  fi'
play test.yml
play verify.yml
in_container apt-get update > "$log" 2>&1 || fail "apt-get update fails: $(cat "$log")"
if grep '^W:' "$log"; then fail "apt-get update warns"; fi

echo "== Defaults again"
play test.yml
unchanged

echo "== String flag, unquoted version and a package index lost after a failed refresh"
in_container sh -c 'rm /var/lib/apt/lists/*-pgdg_*_Packages*'
if pgdg_has_server; then fail "the package index is still there"; fi
play test.yml --extra-vars '{"postgresql_pkg_version": 18, "postgresql_cluster_reset": "false"}'
unchanged
pgdg_has_server || fail "the package index was not restored"

echo "== Additional configuration file"
play extra_conf.yml

echo "== A locale that is always there"
play test.yml --tags package --extra-vars postgresql_locale=C.UTF-8
unchanged

echo "== Sources and locales that are not the role's, and another spelling of a locale"
in_container sh -c '. /etc/os-release
  printf "%s\n" "deb http://apt.postgresql.org/pub/repos/apt/ $VERSION_CODENAME-pgdg main 17" \
    "deb https://apt.postgresql.org/pub/repos/apt $VERSION_CODENAME-pgdg main 16 17" \
    > /etc/apt/sources.list.d/apt_postgresql_org_pub_repos_apt.list
  localedef --inputfile fr_FR --charmap UTF-8 fr_FR.UTF-8'
play test.yml --tags package --extra-vars postgresql_locale=de_DE.utf8
in_container cat /etc/apt/sources.list.d/apt_postgresql_org_pub_repos_apt.list > "$log"
if ! grep -q 'main 16 17$' "$log" || [ "$(wc -l < "$log")" -ne 1 ]; then
  fail "the old source file holds: $(cat "$log")"
fi
in_container rm /etc/apt/sources.list.d/apt_postgresql_org_pub_repos_apt.list
in_container locale -a > "$log"
for locale in fr_FR.utf8 de_DE.utf8; do
  grep -qx "$locale" "$log" || fail "the locale $locale is missing"
done

echo "== A locale the system does not know"
status=0
play test.yml --tags package --extra-vars postgresql_locale=xx_XX.UTF-8 || status=$?
[ "$status" -eq 2 ] || fail "expected the play to fail with status 2, got $status"
grep -q 'xx_XX\.UTF-8' "$log" || fail "the failure does not name the locale"

echo "== Reset of a second cluster"
play reset.yml

echo "run.sh: every case passed on $image"
