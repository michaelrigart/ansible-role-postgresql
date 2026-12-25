# Standard CI for the postgresql role

> **For agentic workers:** the line's own session does these tasks in order (superpowers:executing-plans);
> they are small and build on each other. Steps use checkboxes for tracking.

**Goal:** the postgresql role runs the standard CI, loses no system or check of today, and is ready to
publish from a version tag.

**Spec:** [One standard CI and Galaxy release for the 26 roles](https://github.com/michaelrigart/ansible-role-aliases/blob/609a894b6ab9e0be755699931f11b58093425dab/docs/superpowers/specs/2026-12-25-standard-ci-design.md)
in `michaelrigart/ansible-role-aliases`, signed in `609a894`; this is step 4, postgresql. Its decision 2, on
`feat/standard-ci-2` there, keeps the lint rules that the shared profile leaves out. The canonical files are
those of the aliases tag `v1.0.0`.

**Status:** Implemented by the pull request from `feat/standard-ci`; Task 4 runs on that pull request

## What is special here

- `tests/run.sh` already takes an image, but it mixes the host's work with the cases: it calls every case
  through `docker exec`. The host keeps the image build, the systemd container and the wait for systemd.
  The cases move to `tests/cases.sh`.
- `tests/check.sh` fails a command on a deprecation warning and lets two known warnings through. That check
  moves to `tests/lint.sh` for the syntax check and the linter, and to `tests/cases.sh` for every play,
  without the exceptions, because neither warning appears with the pinned versions.
- Today's `ansible-lint` runs without a profile. The shared profile switches off five rules that ran until
  now (`args`, `complexity`, `event-query`, `loop-var-prefix`, `run-once`). `tests/run.sh` therefore also
  runs today's command for `debian:13`, and keeps the two exceptions for that run only. That command has no
  `--strict`, so `args` and `complexity` only warn, and `loop-var-prefix` does nothing without its option,
  both as today. `event-query` and `run-once` fail.
- The five YAML files in `tests/` are all playbooks and stay where they are.
- The tests use no collections, so `ansible` is not added.
- `meta/main.yml` has the namespace and the README has the lower-case name already. The README's test section
  names `tests/requirements.txt`, because `run.sh` now needs the linter on the host.

## Global constraints

- `ci.yml`, `tests/lint.sh` and `.ansible-lint` equal those of aliases, byte for byte.
- `ansible-core==2.21.7`, `ansible-lint==26.11.1`, `cryptography==50.0.2`. No other dependency.
- `tasks`, `handlers`, `templates` and `defaults` do not change.
- Every case, assertion and message of today's `run.sh` stays.
- The role tests run only in GitHub's CI, on the pull request. Locally only checks without a container run.
- Nothing pushes a tag.

## Task 1: Lint with the shared settings

**Depends on:** nothing

**Files:** create `tests/lint.sh`, `.ansible-lint`; modify `tests/requirements.txt`

- [x] **Step 1:** Copy the three files from aliases.
- [x] **Step 2:** `tests/lint.sh` exits 0, with the profile of `.ansible-lint`.
- [x] **Step 3:** Run it with a stand-in `ansible-lint` first on the `PATH` that exits 0, so that only the
  syntax check can fail: exit 0 as it is, and non-zero with an unknown play key in `tests/verify.yml`,
  which today's syntax check does not read. Restore it.
- [x] **Step 4:** Commit: `Lint every test playbook with the shared settings`

## Task 2: Split the tests between host and container

**Depends on:** Task 1 (`tests/requirements.txt`, which the test image installs)

**Files:** modify `tests/run.sh`; create `tests/cases.sh`; delete `tests/check.sh`

**Interfaces:** `tests/run.sh <image>` runs on the host and exits 0 only when every case passes in a fresh
container of that image. Without an image it prints its usage and fails.

- [x] **Step 1:** Move the cases and their helpers to `tests/cases.sh`, without `docker exec`. `play` keeps
  the exit status of `ansible-playbook`. A `[DEPRECATION WARNING]` or `DeprecationWarning` ends the run
  as a failure whatever that status is, so also in the case that expects its play to fail.
- [x] **Step 2:** `run.sh` builds the image, starts the container under a name of its own, waits for
  systemd, runs `tests/cases.sh` in it and removes it, also after a failure.
- [x] **Step 3:** For `debian:13`, before it starts a container, `run.sh` runs
  `ansible-lint --offline --config-file /dev/null` with `ANSIBLE_DEPRECATION_WARNINGS=true`. A finding fails
  it, and so does a line with the pattern of `tests/lint.sh` that is not one of the two exceptions.
- [x] **Step 4:** `bash -n` and `shellcheck` pass for the three scripts, `tests/lint.sh` passes, and
  `run.sh` without an image prints its usage and fails. The cases in `cases.sh` differ from today's only
  by the dropped `in_container`. With a stand-in `docker` that only fails: a play with
  `strategy: free` in `tests/` (rule `run-once`) passes `tests/lint.sh`, and stops `run.sh debian:13` before
  it calls `docker`. Remove it.
- [x] **Step 5:** Commit: `Run the test cases inside the container`

## Task 3: The workflow

**Depends on:** Tasks 1 and 2 (it calls both scripts)

**Files:** modify `.github/workflows/ci.yml`

- [x] **Step 1:** Copy the file from aliases. `git hash-object` gives the same id in both repositories for
  each of the three canonical files.
- [x] **Step 2:** `tests/lint.sh` passes with it.
- [x] **Step 3:** Commit: `Run the standard CI and publish from a version tag`

## Task 4: On GitHub

**Depends on:** Tasks 1 to 3, the final review and Codex's approval

- [ ] **Step 1:** Compare the canonical files with aliases again. If they changed, copy them and review
  again.
- [ ] **Step 2:** Push the branch and open the PR with the table below. `lint`, both `role` jobs and `ci` are green; `publish` is skipped.
  Both `role` logs show `every case passed`.
- [ ] **Step 3:** Push one commit that expects a wrong locale in `cases.sh`: both `role` jobs and `ci` turn
  red on that case.
- [ ] **Step 4:** Push one commit in its place that makes only the play with the unknown locale print a
  deprecation warning: both `role` jobs turn red on the warning. Then put the branch back on the reviewed
  head with `--force-with-lease`, and wait for green.

## Old and new

| Today | Where it runs now |
|---|---|
| Syntax check of `tests/test.yml` | `tests/lint.sh`, every playbook in `tests/` |
| `ansible-lint` with its default settings | `tests/lint.sh`, profile `production`, `strict`, offline |
| The five rules of `ansible-lint` that `production` leaves out | `tests/run.sh` in the `debian:13` job, today's command, offline |
| No deprecation warning in the syntax check or the linter, apart from two known ones | `tests/lint.sh` without exceptions, and `tests/run.sh` with them for its own linter run |
| `ubuntu:24.04` and `debian:13` | the same |
| Client only, without PGDG, and no refresh of a fresh apt cache | `tests/cases.sh`, unchanged |
| Defaults over an older version's source file, the server's version and locale, a clean `apt-get update` | the same |
| A second run changes nothing | the same |
| String flag, unquoted version, and a lost package index that comes back | the same |
| Additional configuration file | the same |
| A locale that is always there | the same |
| Sources and locales that are not the role's, and another spelling of a locale | the same |
| An unknown locale fails and is named | the same |
| Reset of a second cluster, `main` untouched | the same |
| No deprecation warning in any play, apart from two known ones | the same, without exceptions |
| On pull requests and pushes to `main` | the same, and on version tags |
