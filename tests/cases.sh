#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
export ANSIBLE_DEPRECATION_WARNINGS=true

log=$(mktemp)
trap 'rm -f "$log"' EXIT

fail() {
  echo "cases.sh: $1" >&2
  exit 1
}

play() {
  local status=0
  /opt/ansible/bin/ansible-playbook --inventory tests/inventory "tests/$1" "${@:2}" 2>&1 \
    | tee "$log" || status=$?
  if grep -E '\[DEPRECATION WARNING\]|DeprecationWarning' "$log"; then fail "a deprecation warning"; fi
  return "$status"
}

unchanged() {
  grep -qE 'changed=0 +unreachable=0 +failed=0' "$log" || fail "the second run changed something"
}

pgdg_has_server() {
  apt-cache policy postgresql-18 > "$log"
  grep -q 'apt\.postgresql\.org' "$log"
}

echo "== Client only, without PGDG"
play client_only.yml

echo "== Defaults, on a host with the source file of an older version of the role"
sh -c '. /etc/os-release
  echo "deb http://apt.postgresql.org/pub/repos/apt/ $VERSION_CODENAME-pgdg main 18" \
    > /etc/apt/sources.list.d/apt_postgresql_org_pub_repos_apt.list
  touch --date "2 hours ago" /var/lib/apt/lists
  if [ -e /var/lib/apt/periodic/update-success-stamp ]; then
    touch --date "2 hours ago" /var/lib/apt/periodic/update-success-stamp
  fi'
play test.yml
play verify.yml
apt-get update > "$log" 2>&1 || fail "apt-get update fails: $(cat "$log")"
if grep '^W:' "$log"; then fail "apt-get update warns"; fi

echo "== Defaults again"
play test.yml
unchanged

echo "== String flag, unquoted version and a package index lost after a failed refresh"
sh -c 'rm /var/lib/apt/lists/*-pgdg_*_Packages*'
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
sh -c '. /etc/os-release
  printf "%s\n" "deb http://apt.postgresql.org/pub/repos/apt/ $VERSION_CODENAME-pgdg main 17" \
    "deb https://apt.postgresql.org/pub/repos/apt $VERSION_CODENAME-pgdg main 16 17" \
    > /etc/apt/sources.list.d/apt_postgresql_org_pub_repos_apt.list
  localedef --inputfile fr_FR --charmap UTF-8 fr_FR.UTF-8'
play test.yml --tags package --extra-vars postgresql_locale=de_DE.utf8
cat /etc/apt/sources.list.d/apt_postgresql_org_pub_repos_apt.list > "$log"
if ! grep -q 'main 16 17$' "$log" || [ "$(wc -l < "$log")" -ne 1 ]; then
  fail "the old source file holds: $(cat "$log")"
fi
rm /etc/apt/sources.list.d/apt_postgresql_org_pub_repos_apt.list
locale -a > "$log"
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
