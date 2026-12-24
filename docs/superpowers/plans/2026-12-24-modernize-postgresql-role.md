# Modernize the PostgreSQL role: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans, with the `plan-run` rules.
> The tasks are small and build on each other, so the line's session does them itself, in order.

**Goal:** the role installs and configures a working PostgreSQL on Ubuntu 24.04 and Debian 13 with
ansible-core 2.21, proven in containers and in CI.

**Architecture:** the role keeps its file layout and public variables. A shell script starts a
systemd container per system and runs small playbooks in it; CI calls the same script.

**Tech Stack:** Ansible (`ansible.builtin` only), Bash, Docker, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-12-24-modernize-postgresql-role-design.md`

## Global Constraints

- `ansible-core==2.21.3`, `ansible-lint==26.11.1`, `actions/checkout` at
  `3d3c42e5aac5ba805825da76410c181273ba90b1` (v7.0.1), `actions/setup-python` at
  `6d4fd22b20465ccc0f7354476588e8df7c9ca0e0` (v7.1.0). Images `ubuntu:24.04`, `debian:13`. Nothing else.
- Only `ansible.builtin` modules, by full name. Flags go through `| bool`.
- Public variable names, the tags `package`, `configuration`, `service` and the handler topic
  `postgresql_restart` stay.
- The only deprecation warnings allowed: Ansible's `oneline` and `tree` plugins, and the DSA import in
  `cryptography`.
- Commits: imperative mood, no attribution, no explanatory comments in code.

## Review Focus

1. A flag given as a string, `-e postgresql_cluster_reset=false`, must not reset the cluster. (Task 1)
2. An unquoted version, `postgresql_pkg_version: 18`, must behave like `'18'`. (Task 1)
3. The first refresh after adding the repository failed: the next run must still find the packages,
   although the source no longer changes and the cache looks fresh. (Task 1)
4. A locale the system does not know must fail the play, not leave a server that cannot start. (Task 2)
5. A locale that is always there, `C.UTF-8`, must not trigger a generation. (Task 2)

## Files

| File | Holds |
|---|---|
| `tasks/main.yml` | imports the two files below, manages the service |
| `tasks/package.yml` | repository, apt cache, packages, locale |
| `tasks/configuration.yml` | data directory, reset, configuration files |
| `defaults/`, `handlers/`, `meta/main.yml`, `templates/postgresql.conf.j2` | as the spec's Design says |
| `tests/check.sh` | runs a command; fails when it fails or prints a deprecation warning outside the three |
| `tests/run.sh`, `tests/Dockerfile`, `tests/requirements.txt` | the container runs |
| `tests/test.yml`, `tests/inventory` | the default playbook |
| `tests/client_only.yml`, `tests/verify.yml`, `tests/extra_conf.yml`, `tests/reset.yml` | the other cases |
| `.github/workflows/ci.yml`, `README.md` | CI and the documentation |

---

### Task 1: The role installs and runs PostgreSQL with its defaults

**Depends on:** nothing.

**Files:** create `tests/check.sh`, `tests/run.sh`, `tests/Dockerfile`, `tests/requirements.txt`,
`tests/client_only.yml`, `tests/verify.yml`; modify `tests/test.yml`, `tests/inventory`, `tasks/*.yml`,
`defaults/main.yml`, `handlers/main.yml`, `meta/main.yml`, `templates/postgresql.conf.j2`.

**Interfaces (used by tasks 2 and 3):**
- `tests/check.sh <command> [args…]`: prints the command's output and exits with its status, but with
  `99` on a deprecation warning outside the three, whatever that status was.
- `tests/run.sh <image>`: exits 0 when every case passes, and always removes its container. Inside it,
  `play <playbook> [args…]` runs `tests/<playbook>` in the container through `check.sh` and leaves the
  output in `$log`.
- Playbooks name the role as `role: "{{ playbook_dir | dirname }}"`.

- [ ] **Step 1: Write the harness.** `Dockerfile`: `ARG BASE`, then systemd, systemd-sysv, dbus, sudo,
  python3, python3-venv and a venv in `/opt/ansible` with `requirements.txt`; no `policy-rc.d`; command
  `/sbin/init`. Check `check.sh` on its own: a command that prints
  `[DEPRECATION WARNING]: x has been deprecated.` and exits 2 gives `99`; one that prints the three
  allowed warnings and exits 0 gives `0`; one that only exits 2 gives `2`. `run.sh` mounts the repository read-only at `/role` and waits for systemd. Try
  `--privileged --cgroupns=private --tmpfs /run --tmpfs /tmp` first.
- [ ] **Step 2: Write the cases**, in this order in `run.sh`:
  1. `client_only.yml`: `postgresql_pgdg_repo: false`, `postgresql_server_install: false`, version 16 on
     Ubuntu and 17 on Debian. Assert that `package_facts` has `postgresql-client-<version>` and no
     `postgresql-<version>`. A second play in the same file applies the role again with the same
     variables and asserts that `postgresql_apt_cache.cache_updated`, which the role registers on its
     refresh task, is `false`. Forcing `cache_valid_time: 0` once must break this assertion.
  2. Write the old source file `apt_postgresql_org_pub_repos_apt.list` with the line the old role wrote,
     then `test.yml` (defaults), then `verify.yml`: `psql` as `postgres` gives major version `18` and
     `lc_messages` `en_US.UTF-8`; the old file does not exist. `apt-get update` prints no `W:` line.
  3. `test.yml` again, unchanged: the recap has `changed=0`.
  4. Delete only the PGDG `*_Packages*` files from `/var/lib/apt/lists`, leaving `InRelease`, and check
     that `apt-cache policy postgresql-18` no longer names `apt.postgresql.org`. Then `test.yml` with
     `-e '{"postgresql_pkg_version": 18, "postgresql_cluster_reset": "false"}'`: the recap has
     `changed=0`, and `apt-cache policy postgresql-18` names `apt.postgresql.org` again.
- [ ] **Step 3: See it fail** on the current role: `tests/run.sh debian:13` stops at `client_only.yml`
  on the removed `include`.
- [ ] **Step 4: Write the role** as the spec's Design says, except the locale and the reset's cases,
  which task 2 proves. The cache refresh uses `cache_valid_time: 0` only when
  `postgresql_pgdg_repo` is true and either the source changed or `/var/lib/apt/lists` has no PGDG
  `main` package index for this release
  (`apt.postgresql.org_*_<release>-pgdg_main_binary-*_Packages*`); else `3600`. It never reports a
  change. `InRelease` alone does not count: a failed refresh can leave it behind.
- [ ] **Step 5: Run** `tests/run.sh` for both images, and
  `tests/check.sh ansible-playbook --syntax-check -i tests/inventory tests/test.yml` and
  `tests/check.sh ansible-lint`. All exit 0. `verify.yml` needs the locale, so write that part here
  too if the server does not start without it.
- [ ] **Step 6: Commit** `Bring the role up to date with ansible-core 2.21`.

### Task 2: Extra configuration, cluster reset and the locale

**Depends on:** task 1 (`run.sh`, `play`).

**Files:** create `tests/extra_conf.yml`, `tests/templates/extra.conf.j2`, `tests/reset.yml`; modify
`tests/run.sh`, `tasks/configuration.yml`, `tasks/package.yml`, `defaults/main.yml`.

- [ ] **Step 1: Write the cases:**
  1. `extra_conf.yml` with `postgresql_additional_confs: [extra.conf]`, whose template holds
     `work_mem = 8765kB`: `SHOW work_mem` gives `8765kB`.
  2. `reset.yml`: before the role, stop `postgresql@18-main`, set its `start.conf` to `manual`, record
     `pg_controldata` of its data directory, create and start a cluster `reporting` with
     `pg_createcluster`, and create a database `marker` in it. Role variables:
     `postgresql_cluster_name: reporting`, `postgresql_cluster_reset: true`,
     `postgresql_locale: nl_BE.UTF-8`. After it: `marker` is gone; `lc_messages` and the collation are
     `nl_BE.UTF-8`; the port is `5432` and `log_line_prefix` is `%t`; `postgresql@18-reporting.service`
     is running and `postgresql@18-main.service` is not; `pg_controldata` of `main` is unchanged.
  3. `test.yml --tags package -e postgresql_locale=C.UTF-8`: `changed=0`.
  4. `test.yml --tags package -e postgresql_locale=xx_XX.UTF-8`: `check.sh` exits exactly `2`, Ansible's
     status for a failed task, and the output names the locale. A `99` fails the case.
- [ ] **Step 2: See each fail for its own reason.** Put back, one at a time, the old target name
  `conf.d/<name>.j2`, the reset as `postgres`, `main` in the default directories, a fixed
  `en_US.UTF-8` in the `lc_*` settings, and no check on the generated locale. Each breaks its case.
- [ ] **Step 3: Finish the role** until every case passes on both images; lint and syntax check pass.
- [ ] **Step 4: Commit** `Fix extra configuration files, cluster reset and the locale`.

### Task 3: CI and the README

**Depends on:** task 1 (`check.sh`, `run.sh`).

**Files:** create `.github/workflows/ci.yml`; modify `README.md`.

- [ ] **Step 1: Workflow.** On `pull_request` and on `push` to `master`; `permissions: contents: read`.
  Job `lint` (ubuntu-24.04, Python 3.13): install `tests/requirements.txt`, then the two `check.sh`
  commands of task 1. Job `role`: matrix over `ubuntu:24.04` and `debian:13`, `fail-fast: false`,
  running `tests/run.sh ${{ matrix.image }}`.
- [ ] **Step 2: README.** Requirements (Ansible and system versions); every variable with its default;
  names in `postgresql_additional_confs` end in `.conf`; bold warning that a reset wipes the cluster on
  every run; set `postgresql_conf.data_directory` together with `postgresql_data_directory`; a section
  "Upgrading" with the six changes in behaviour, version first and `conf.d` second; how to run the
  tests. The example playbook uses current syntax.
- [ ] **Step 3: Check.** `tests/check.sh ansible-lint` passes with the workflow in place. A one-off
  script reads `ci.yml` and asserts both triggers, `contents: read`, both pinned action commits, the
  two `check.sh` commands and `tests/run.sh` for both images. For every key in `defaults/main.yml`, the
  README holds the key and its default. Read the "Upgrading" section against the spec's six changes and
  the reset warning, one by one. All of it fails on the commit before this task. The workflow itself is
  proven by its three jobs being green on the PR.
- [ ] **Step 4: Commit** `Run lint and the role in GitHub Actions` and `Document the upgrade`.

### Finish

Full run on the final commit: both `tests/run.sh`, syntax check, lint. Then the whole-branch review,
the pre-merge review, `**Status:** Implemented` in the spec, push, PR, and CI green on it.
