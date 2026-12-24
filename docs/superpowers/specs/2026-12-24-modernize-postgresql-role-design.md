# Modernize the PostgreSQL role

**Status:** In progress
**Sign-off:** Michael, 2026-12-24, asked to sign the spec and its mandate: "I follow your
recommendations"
**Size:** about 220 lines of non-test code, added plus deleted: `tasks/`, `defaults/`, `handlers/`,
`meta/`, `templates/` and one workflow, all small files that are mostly rewritten. Tests add about
130 lines.

## Summary

The role does not load on ansible-core 2.21, and its defaults do not start PostgreSQL on a clean
Ubuntu 24.04 or Debian 13. This change fixes both. Beyond syntax, Michael signs:
- default version 18 instead of 9.4, and a signed deb822 entry for the repository;
- a generated `postgresql_locale`, which the default `lc_*` settings follow;
- extra configuration files, cluster reset and client-only installs, broken today, start working;
- CI that lints, checks syntax and runs the role on both systems, with the dependencies listed below;
- an exception to "no deprecation warnings" for exactly three that any role gets: Ansible's own
  `oneline` and `tree` plugins, and the DSA import in its `cryptography` library.

## Mandate
- **Goal.** The role installs and configures a working PostgreSQL on Ubuntu 24.04 and Debian 13 with
  Ansible 14.2 / ansible-core 2.21, and keeps its public variables.
- **Done when.**
  1. `tests/run.sh ubuntu:24.04` and `tests/run.sh debian:13` pass every case under Tests.
  2. `ansible-playbook --syntax-check -i tests/inventory tests/test.yml` and `ansible-lint` exit 0,
     and neither they nor the runs of item 1 print a deprecation warning other than the three named in
     the Summary. CI fails on any other one, from any of these commands.
  3. A GitHub Actions workflow runs items 1 and 2 on every pull request, and is green on this one.
  4. The README names every change in behaviour listed below.
- **May touch.** Only `michaelrigart/ansible-role-postgresql`, on `feat/modernize`. No sibling role,
  no forge setting.
- **Increments.** One.
- **Dependencies.** CI and tests only; the role needs no collection. Each was looked up at its
  registry, is the intended project, and is more than seven days old.
  - `ansible-core` 2.21.3, https://pypi.org/project/ansible-core/2.21.3/
  - `ansible-lint` 26.11.1, https://pypi.org/project/ansible-lint/26.11.1/
  - `actions/checkout` v7.0.1, https://github.com/actions/checkout/releases/tag/v7.0.1, pinned to
    `3d3c42e5aac5ba805825da76410c181273ba90b1`
  - `actions/setup-python` v7.1.0, https://github.com/actions/setup-python/releases/tag/v7.1.0,
    pinned to `6d4fd22b20465ccc0f7354476588e8df7c9ca0e0`
  - Base images `ubuntu:24.04` and `debian:13` from Docker Hub's official images, by tag, so that the
    tests follow each system's updates.
- **Pre-authorised actions.** None. Pushing the branch and opening the PR are not stops.
- **Decisions I expect to make without you.**
  1. systemd does not start in a container on GitHub's runner: I change the container flags or how the
     job starts it. The runs on both systems stay in CI.
  2. PostgreSQL 18 rejects a default setting: I change that one default and name it in the README.
  3. `ansible-lint` wants a public variable or the handler topic renamed: I keep the name and
     silence that rule on that line.
  4. GitHub refuses the PR or Actions is off for the repository: I park that step with its command.

## Current state

Checked on 2026-12-24 with ansible-core 2.21.3 and in clean `ubuntu:24.04` and `debian:13`
containers:

- `include:` is gone from Ansible, `bocome_user` in the reset task is a parse error, and
  `iteritems()` does not exist in Python 3. A condition on an empty
  variable (`postgresql_cluster_reset:`) is an error.
- `apt-key` does not exist on Debian 13. `apt_key` and `apt_repository` are deprecated.
- PGDG (the PostgreSQL project's apt repository) publishes 9.1 to 19 for both systems, and still has
  the per-version component the role adds beside `main`.
- The default `lc_*` settings name `en_US.UTF-8`. Clean systems only have `C` and `C.UTF-8`, so the
  server refuses to start. `systemctl restart postgresql` still exits 0, so the role reports success.
- PostgreSQL reads only `*.conf` from `conf.d`. The role writes `<name>.j2`, which is never read.
- A cluster created by the `postgres` user, as the reset does, runs outside its systemd unit. The
  unit ends up `failed`, and later restarts do not reach the server. Created by root, the unit owns
  it.
- The Debian packages create a cluster only when the host has none. On a host with a 9.4 cluster,
  installing 18 adds no `/etc/postgresql/18/main`, and the role stops when it writes its configuration
  there. The old cluster keeps running.
- The default directories say `main` whatever `postgresql_cluster_name` is, so resetting another
  cluster would drop it and then recreate it in the directory of `main`.
- With `postgresql_server_install: false` the role still configures a server that is not there.
- `tests/test.yml` finds the role by the directory name `ansible-role-postgresql`. In a checkout with
  another name it silently tests a different copy, or none.

## Design

**Structure.** `tasks/main.yml` imports `package.yml` (tag `package`) and `configuration.yml` (tag
`configuration`) with `import_tasks`, then manages the service (tag `service`). Tags keep working as
they do now. All modules use their full `ansible.builtin` names. Flags go through `| bool`, so that
`-e postgresql_cluster_reset=true` and quoted values keep working.

**Packages** (`tasks/package.yml`), in this order:
1. When `postgresql_pgdg_repo`: install `ca-certificates` and `python3-debian` (the source module
   needs both), add the source with `deb822_repository` (name `pgdg`, URI
   `https://apt.postgresql.org/pub/repos/apt`, suite `<release>-pgdg`, components `main` and the
   version as now, key `https://www.postgresql.org/media/keys/ACCC4CF8.asc`), and delete
   `/etc/apt/sources.list.d/apt_postgresql_org_pub_repos_apt.list`, which older versions of this role
   wrote and which otherwise makes every `apt update` warn about duplicates.
2. Refresh the apt cache: always when the source changed, otherwise when older than an hour as now.
   `deb822_repository` does not refresh it itself, so without this a host with a fresh cache would
   not find `postgresql-18`.
3. Install the server, client and extensions as now; extensions in one transaction, not one by one.
4. When the server is installed: install `locales`, and when `locale -a` lacks `postgresql_locale`,
   uncomment it in `/etc/locale.gen` and run `locale-gen`. The comparison ignores case and the hyphen
   in the encoding, because `locale -a` prints `en_US.utf8` for `en_US.UTF-8`. An entry in that file survives upgrades of
   the `locales` package; one made with `localedef` does not.

**Configuration** (`tasks/configuration.yml`) and the service task run only when
`postgresql_server_install` is true.
- The reset runs as root, so that systemd owns the new cluster. It stays off by default. When on, it
  still drops and recreates the cluster on every run; the README says so in bold.
- An entry `foo.conf` in `postgresql_additional_confs` renders `foo.conf.j2` to `conf.d/foo.conf`.
  The README says that names end in `.conf`.
- `postgresql.conf.j2` sorts the settings with `dictsort`; the output is the same as before.

**Defaults.** `postgresql_pkg_version: '18'`, `postgresql_cluster_name: main` and
`postgresql_cluster_reset: false`. The default data and configuration directories, `data_directory`
and `external_pid_file` use `postgresql_cluster_name` where they said `main`, so a reset of another
cluster never touches the files of `main`. The restart handler still restarts every cluster that
starts automatically, as now. The four `lc_*` settings use `postgresql_locale`. Everything else keeps
its value, `md5` in `pg_hba.conf` included: it also accepts SCRAM passwords.

**Handler.** Renamed for the linter, with `listen: postgresql_restart`, so that playbooks that notify
the old name keep working.

**Metadata.** `galaxy_tags` replaces `categories`; platforms are Ubuntu `noble` and Debian `trixie`;
`min_ansible_version: '2.21'`, the only version tested. The role name and namespace are stated.

**CI** (`.github/workflows/ci.yml`): on pull requests and on pushes to `master`, with read-only
permissions. One job runs the syntax check and `ansible-lint`; a second runs `tests/run.sh` per
system. Package versions live in `tests/requirements.txt`, used by both.

## Changes in behaviour (also in the README)

1. The default version is 18. On a host that has a cluster of another version and never set
   `postgresql_pkg_version`, the play installs the packages of 18 and then fails, and the old cluster
   keeps running. Set the version to stay on it. To move, create or upgrade the cluster yourself, and
   do not leave two clusters on port 5432: which one starts is then a matter of chance.
2. The PGDG source is `/etc/apt/sources.list.d/pgdg.sources`, over https and with its own key. The old
   entry is removed. The old key in apt's global keyring stays.
3. The role generates `postgresql_locale`, and the default `lc_*` settings follow that variable.
4. Files in `postgresql_additional_confs` now take effect. Old `conf.d/*.j2` files stay, unread.
5. Cluster reset works, and wipes the cluster on every run while it is on. The default directories
   follow `postgresql_cluster_name`.
6. `postgresql_server_install: false` leaves server configuration and service alone.

## Tests

`tests/run.sh <image>` builds a systemd container from `tests/Dockerfile`, runs the playbooks inside
it against `localhost`, and removes it. It fails on a failed play, a failed assertion or a deprecation
warning outside the exception; CI applies the same filter to the syntax check and to `ansible-lint`. In one container, in order:

| Case | Passes when |
|---|---|
| Client only, no PGDG, the system's own version (16 or 17) | `psql` is there and no server package is |
| Defaults, with an old `.list` file in place | PostgreSQL 18 answers a query, `lc_messages` is `en_US.UTF-8`, the old file is gone and `apt-get update` prints no warning |
| Same playbook again | the recap says `changed=0` |
| `postgresql_additional_confs: [extra.conf]` | `SHOW work_mem` gives the value from that file |
| Reset of a second cluster `reporting` that holds a marker database, with `postgresql_locale: nl_BE.UTF-8`; the fixture first stops `main` and sets its `start.conf` to `manual`, so that a restart leaves port 5432 to `reporting` | the marker is gone, `main` is still down and its data directory unchanged, `lc_messages` and the collation are `nl_BE.UTF-8`, `postgresql@18-reporting` is active and runs the role's configuration |

`tests/test.yml` stays the default playbook and finds the role from its own location, so that it works
in any checkout directory.

## Approaches considered

- **Repository:** `deb822_repository` (chosen), or a downloaded key with `apt_repository`: fewer
  packages, but deprecated.
- **Locale:** generate it (chosen by Michael), or default to `C.UTF-8`: less code, but it changes
  messages, dates and number formats. `community.general.locale_gen` would add a collection.
- **Role tests:** a script with plain containers (chosen), or Molecule: more dependencies for the same
  five cases. Running on GitHub's own machine covers only Ubuntu, which ships its own PostgreSQL.

## Left alone

- `postgresql_conf.data_directory` does not follow `postgresql_data_directory`. Linking them would
  point a host that sets only the variable at an empty directory. The README says to set both.
- The role reports success when PostgreSQL fails to start, because the `postgresql` service is an
  umbrella that always succeeds. The tests check the server itself.
- `md5` stays the password method, and older Ubuntu or Debian versions are not tested or claimed.

## Risks

- **Existing hosts that relied on the 9.4 default** fail on their next run, before the role touches the
  old cluster. The README's first upgrade note says what to set.
- **`conf.d` files that never applied now do.** An invalid one stops the server at the next restart.
  This is the second upgrade note.
- **PGDG or Docker Hub is unreachable:** CI fails without a fault in the role; a rerun settles it.

## Decisions made without you

1. **One PR, although the change is larger than estimated.** It is 331 lines of non-test code (229 added,
   102 deleted) against an estimate of about 220, just past the half-again mark where a split is due.
   The options were to split off the workflow and README, or to keep one PR. I kept one: the role does
   not load until all its files have changed, so no part of it works or can be tested alone, and the
   workflow is 38 of those lines. The rest of the overrun is command arguments and locale steps written one per
   line. To reverse it, ask for the workflow and README in a PR of their own.
